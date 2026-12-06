<#
    Watch-ObsGpuStall.ps1 -- kill OBS when the GPU stalls under VRChat.

    On this machine (RTX 2060 SUPER, 8 GB) crowded VRChat instances can freeze
    the desktop (black screen, VRChat at 0 FPS, one System thread at 100 %, no
    TDR), and each time it recovered only after the OBS process was gone. See
    docs/superpowers/specs/2026-12-05-obs-gpu-watchdog-design.md.

    Every PollSeconds the watchdog checks three signs, all seen in the
    2026-12-04 stalls:
      - VRChat's log (output_log_*.txt) has had no "FPS:" line for
        StaleSeconds. VRChat writes one every 10 s; the longest gap seen while
        loading was 90 s, while the stalls lasted 5 to 20 min.
      - VRChat's window has not answered for RequiredHungPolls polls in a row.
      - VRChat uses under MaxVrcCpuPercent of one core: in the stalls it
        waited on the GPU at 10.7 and 12.9 %. A VRChat that hangs on its own,
        as on 2026-12-05 after leaving an instance, keeps a core busy.
    With all three, it kills obs64.exe and then waits CooldownSeconds before
    it would kill again. VRAM in use is logged but not decisive: it read
    5.8 GB in the first stall and 7.7 GB in the third. Recordings are .mkv,
    which survive the kill; the replay buffer does not. Events go to
    %LOCALAPPDATA%\Watch-ObsGpuStall.log.

    The Startup shortcut that
    run_onchange_after_41-install-windows-obs-gpu-watchdog.sh.tmpl creates
    starts it at logon. -Once prints one poll's readings and the decision they
    would lead to, and acts on nothing.
#>
[CmdletBinding()]
param(
    [switch]$Once,
    [int]$PollSeconds = 10,
    [int]$StaleSeconds = 180,
    [int]$RequiredHungPolls = 3,
    [int]$MaxVrcCpuPercent = 50,
    [int]$CooldownSeconds = 900
)

# Time of the newest VRChat frame-rate line, or $null when there is none.
function Get-LastFpsTime([string[]]$Lines) {
    for ($i = $Lines.Count - 1; $i -ge 0; $i--) {
        $m = [regex]::Match($Lines[$i], '^(\d{4}\.\d{2}\.\d{2} \d{2}:\d{2}:\d{2}) .* FPS: [0-9.]+ Quality: ')
        if ($m.Success) {
            return [datetime]::ParseExact($m.Groups[1].Value, 'yyyy.MM.dd HH:mm:ss',
                [Globalization.CultureInfo]::InvariantCulture)
        }
    }
    $null
}

# Lines in the last $Bytes of a file that another process keeps open for
# writing, without the line the cut lands in.
function Read-LogTail([string]$Path, [int]$Bytes = 262144) {
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read,
        ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        $start = [Math]::Max([int64]0, $stream.Length - $Bytes)
        [void]$stream.Seek($start, [IO.SeekOrigin]::Begin)
        $buffer = New-Object byte[] ($stream.Length - $start)
        $read = 0
        while ($read -lt $buffer.Length) {
            $n = $stream.Read($buffer, $read, $buffer.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
    } finally {
        $stream.Dispose()
    }
    $lines = [Text.Encoding]::UTF8.GetString($buffer, 0, $read) -split "`r?`n"
    if ($start -gt 0) { $lines = $lines | Select-Object -Skip 1 }
    $lines | Where-Object { $_ -ne '' }
}

function Get-WatchdogAction {
    param(
        [datetime]$Now,
        [Nullable[datetime]]$LastFps,
        [int]$HungPolls,
        [bool]$ObsRunning,
        [Nullable[datetime]]$LastKill,
        [Nullable[double]]$VrcCpuPercent,
        [int]$StaleSeconds = 180,
        [int]$RequiredHungPolls = 3,
        [int]$MaxVrcCpuPercent = 50,
        [int]$CooldownSeconds = 900
    )
    # No FPS line yet means VRChat is still starting, not stalled.
    if (-not $ObsRunning -or $null -eq $LastFps) { return 'None' }
    if (($Now - $LastFps).TotalSeconds -lt $StaleSeconds) { return 'None' }
    if ($HungPolls -lt $RequiredHungPolls) { return 'None' }
    # An unknown CPU reading counts against a kill: a wrong kill loses the
    # replay buffer and cuts the recording.
    if ($null -eq $VrcCpuPercent -or $VrcCpuPercent -ge $MaxVrcCpuPercent) { return 'None' }
    if ($null -ne $LastKill -and ($Now - $LastKill).TotalSeconds -lt $CooldownSeconds) { return 'None' }
    'KillObs'
}

# Dot-sourced by scripts/test-obs-gpu-watchdog.ps1: stop after the helpers.
if ($MyInvocation.InvocationName -eq '.') { return }

$ErrorActionPreference = 'Stop'
$VrcLogDir = Join-Path $env:USERPROFILE 'AppData\LocalLow\VRChat\VRChat'
$LogPath = Join-Path $env:LOCALAPPDATA 'Watch-ObsGpuStall.log'

function Read-State {
    $vrc = Get-Process -Name VRChat -ErrorAction SilentlyContinue | Select-Object -First 1
    $lastFps = $null
    if ($vrc) {
        # A log older than the process belongs to the previous session.
        $log = Get-ChildItem -LiteralPath $VrcLogDir -Filter 'output_log_*.txt' -ErrorAction SilentlyContinue |
               Where-Object { $_.CreationTime -ge $vrc.StartTime.AddSeconds(-5) } |
               Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($log) { $lastFps = Get-LastFpsTime @(Read-LogTail $log.FullName) }
    }
    [pscustomobject]@{
        At         = Get-Date
        VRChat     = $vrc
        Responding = if ($vrc) { $vrc.Responding } else { $true }
        CpuTime    = if ($vrc) { $vrc.TotalProcessorTime } else { $null }
        LastFps    = $lastFps
        ObsIds     = @(Get-Process -Name obs64 -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    }
}

# Share of one core the same VRChat process used between two states.
function Get-VrcCpuPercent($Before, $After) {
    if (-not $Before -or -not $Before.VRChat -or -not $After.VRChat -or
        $Before.VRChat.Id -ne $After.VRChat.Id) { return $null }
    $elapsed = ($After.At - $Before.At).TotalMilliseconds
    if ($elapsed -le 0) { return $null }
    ($After.CpuTime - $Before.CpuTime).TotalMilliseconds / $elapsed * 100
}

# Dedicated VRAM in use on the busiest adapter, in MB, or $null when the
# performance counter cannot be read. Logged to learn more about the stalls.
function Read-VramMB {
    try {
        $samples = (Get-Counter '\GPU Adapter Memory(*)\Dedicated Usage' -ErrorAction Stop).CounterSamples
        ($samples | Measure-Object CookedValue -Maximum).Maximum / 1MB
    } catch {
        $null
    }
}

function Get-Action($State, [int]$HungPolls, $LastKill, $VrcCpu) {
    Get-WatchdogAction -Now $State.At -LastFps $State.LastFps -HungPolls $HungPolls `
        -ObsRunning ($State.ObsIds.Count -gt 0) -LastKill $LastKill -VrcCpuPercent $VrcCpu `
        -StaleSeconds $StaleSeconds -RequiredHungPolls $RequiredHungPolls `
        -MaxVrcCpuPercent $MaxVrcCpuPercent -CooldownSeconds $CooldownSeconds
}

function Format-Reading($Value, [string]$Unit) {
    if ($null -eq $Value) { 'unknown' } else { '{0:N0} {1}' -f $Value, $Unit }
}

if ($Once) {
    $first = Read-State
    Start-Sleep -Seconds 2
    $s = Read-State
    $cpu = Get-VrcCpuPercent $first $s
    $vram = Read-VramMB
    if ($s.VRChat) {
        "VRChat: pid $($s.VRChat.Id), responding: $($s.Responding), CPU: $(Format-Reading $cpu '% of a core')"
    } else {
        'VRChat: not running'
    }
    if ($s.LastFps) {
        "last FPS line: $($s.LastFps.ToString('yyyy-MM-dd HH:mm:ss')) ($([int]($s.At - $s.LastFps).TotalSeconds) s ago)"
    } else {
        'last FPS line: none'
    }
    "VRAM in use: $(Format-Reading $vram 'MB')"
    if ($s.ObsIds.Count -gt 0) { "obs64: pid $($s.ObsIds -join ', ')" } else { 'obs64: not running' }
    $hung = if ($s.VRChat -and -not $s.Responding) { $RequiredHungPolls } else { 0 }
    "decision if this lasted $RequiredHungPolls polls: $(Get-Action $s $hung $null $cpu)"
    exit 0
}

function Write-Event([string]$Message) {
    Add-Content -LiteralPath $LogPath -Encoding UTF8 `
        -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
}

$created = $false
$mutex = New-Object Threading.Mutex($true, 'Local\Watch-ObsGpuStall', [ref]$created)
if (-not $created) { exit 0 }

Write-Event ("started (pid $PID; poll $PollSeconds s, stale $StaleSeconds s, hung polls $RequiredHungPolls, " +
    "VRChat CPU < $MaxVrcCpuPercent %, cooldown $CooldownSeconds s)")
$prev = $null
$hung = 0
$noted = $false
$lastKill = $null
$killedIds = @()
$awaitingFrames = $false
while ($true) {
    try {
        $s = Read-State
        $cpu = Get-VrcCpuPercent $prev $s
        $prev = $s
        if ($s.VRChat -and -not $s.Responding) { $hung++ } else { $hung = 0; $noted = $false }
        # The counter query takes seconds, so read VRAM only once the window hangs.
        $vram = if ($hung -ge $RequiredHungPolls) { Read-VramMB } else { $null }
        $readings = 'window hung for {0} polls, VRAM {1}, VRChat CPU {2}' -f $hung,
            (Format-Reading $vram 'MB'), (Format-Reading $cpu '% of a core')
        if ((Get-Action $s $hung $lastKill $cpu) -eq 'KillObs') {
            $age = [int]($s.At - $s.LastFps).TotalSeconds
            Write-Event "stall: no VRChat frame for $age s, $readings; killing obs64 (pid $($s.ObsIds -join ', '))"
            $lastKill = $s.At
            $killedIds = $s.ObsIds
            $awaitingFrames = $true
            Stop-Process -Id $killedIds -Force
        } elseif ($hung -ge $RequiredHungPolls -and -not $noted) {
            $age = if ($s.LastFps) { "$([int]($s.At - $s.LastFps).TotalSeconds) s" } else { 'ever' }
            Write-Event "VRChat not responding, no frame for $age, $readings; OBS left alone"
            $noted = $true
        }
        if ($killedIds.Count -gt 0 -and -not (Get-Process -Id $killedIds -ErrorAction SilentlyContinue)) {
            Write-Event "obs64 exited $([int]((Get-Date) - $lastKill).TotalSeconds) s after the kill"
            $killedIds = @()
        }
        if ($awaitingFrames -and $s.LastFps -and $s.LastFps -gt $lastKill) {
            Write-Event "VRChat rendering again $([int]($s.LastFps - $lastKill).TotalSeconds) s after the kill"
            $awaitingFrames = $false
        }
    } catch {
        Write-Event "error: $($_.Exception.Message)"
    }
    Start-Sleep -Seconds $PollSeconds
}
