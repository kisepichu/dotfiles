<#
    Reset-RME.ps1 -- recover the RME Babyface Pro without breaking a running DAW.

    Run from WSL through `rme-reset`. A UAC prompt appears on the Windows
    desktop; accept it. The script picks one of two modes:

    Live -- an audio host is running: a process with the RME ASIO driver
            loaded, or Studio One (it holds MIDI through midisrv even on
            another audio device).
        1. Fireface USB Settings: Buffer Size one step toward a larger buffer
           and back. The driver rebuilds its USB isochronous stream and asks
           ASIO hosts to reset, which a DAW survives.
        2. Restart Audiosrv. audiodg and every WDM stream (browser, Discord)
           start over; endpoints, MIDI and ASIO stay up.
        AudioEndpointBuilder is never restarted here: midisrv depends on it,
        and restarting it kills Studio One's MIDI ports for good. Restarting
        it while Studio One held the ASIO driver also left ASIO playback dead
        until a USB replug.

    Full -- no audio host:
        1. Close TotalMix FX and the Fireface USB Settings tray app.
        2. Stop AudioEndpointBuilder (Audiosrv, audiodg and midisrv follow),
           then pnputil /restart-device the Babyface and the UM-ONE: the same
           as a USB replug. Start the services again.
        3. Reopen the RME apps at normal integrity.
        pnputil needs every handle holder gone. If one survives, PnP answers
        3010 and parks the devnode until a replug or reboot, so a devnode that
        is already pending a restart, or a 3010, stops all PnP work.

    Exit codes: 0 done, 1 failed, 2 unplug and replug the USB cable.
#>
[CmdletBinding()]
param(
    # Internal: marks the elevated worker process. Never pass these by hand.
    [switch]$Worker,
    [ValidateSet('Live', 'Full')][string]$Mode = 'Live'
)

# Image names of the processes with a module whose name starts with $Prefix.
# Toolhelp with TH32CS_SNAPMODULE32 also lists the 32-bit modules of WOW64
# processes, which a 64-bit tasklist /m cannot see (and the 32-bit tasklist
# hangs). Processes this token cannot open, such as elevated ones from a
# non-elevated shell, are skipped.
function Find-ModuleHosts([string]$Prefix) {
    if (-not ('RmeReset.ModuleScan' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
namespace RmeReset {
public static class ModuleScan {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct MODULEENTRY32W {
        public uint dwSize; public uint th32ModuleID; public uint th32ProcessID;
        public uint GlblcntUsage; public uint ProccntUsage; public IntPtr modBaseAddr;
        public uint modBaseSize; public IntPtr hModule;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szModule;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szExePath;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Module32FirstW(IntPtr snap, ref MODULEENTRY32W entry);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Module32NextW(IntPtr snap, ref MODULEENTRY32W entry);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    const uint SnapModule = 0x8, SnapModule32 = 0x10;
    const int ErrorBadLength = 24;

    public static string[] HostsOf(string prefix) {
        var hosts = new List<string>();
        foreach (var p in Process.GetProcesses()) {
            using (p) {
                if (p.Id <= 4) continue;
                IntPtr snap = new IntPtr(-1);
                // A snapshot taken while the target loads modules can fail with ERROR_BAD_LENGTH.
                for (int tries = 0; tries < 3; tries++) {
                    snap = CreateToolhelp32Snapshot(SnapModule | SnapModule32, (uint)p.Id);
                    if (snap != new IntPtr(-1) || Marshal.GetLastWin32Error() != ErrorBadLength) break;
                }
                if (snap == new IntPtr(-1)) continue;
                try {
                    var e = new MODULEENTRY32W { dwSize = (uint)Marshal.SizeOf(typeof(MODULEENTRY32W)) };
                    for (bool ok = Module32FirstW(snap, ref e); ok; ok = Module32NextW(snap, ref e)) {
                        if (e.szModule.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) {
                            string image = p.ProcessName + ".exe";
                            if (!hosts.Contains(image)) hosts.Add(image);
                            break;
                        }
                    }
                } finally { CloseHandle(snap); }
            }
        }
        return hosts.ToArray();
    }
}
}
'@
    }
    , [RmeReset.ModuleScan]::HostsOf($Prefix)
}

function Get-ResetMode([string[]]$AsioHosts, [bool]$StudioOneRunning) {
    if (@($AsioHosts).Count -gt 0 -or $StudioOneRunning) { 'Live' } else { 'Full' }
}

# The Buffer Size list runs from the largest buffer (index 0) down, so the
# larger neighbour is the previous index. A larger buffer is the safer detour.
function Select-NeighborBufferIndex([int]$Current, [int]$Count) {
    if ($Current -lt 0 -or $Count -lt 2) { return $null }
    if ($Current -gt 0) { $Current - 1 } else { 1 }
}

function Get-PnpRestartOutcome([int]$ExitCode) {
    switch ($ExitCode) {
        0       { 'Restarted' }
        3010    { 'NeedsReplug' }
        default { 'Failed' }
    }
}

function Find-AudioHosts {
    # fireface_asio_amd.dll in 64-bit hosts, fireface_asio_x86.dll in 32-bit ones.
    $asio = Find-ModuleHosts 'fireface_asio'
    $studioOne = [bool](Get-Process -Name 'Studio One' -ErrorAction SilentlyContinue)
    $names = @($asio)
    if ($studioOne -and $names -notcontains 'Studio One.exe') { $names += 'Studio One.exe' }
    [pscustomobject]@{ Mode = Get-ResetMode $asio $studioOne; Names = $names }
}

# Dot-sourced by scripts/test-rme-reset.ps1: stop after the helpers.
if ($MyInvocation.InvocationName -eq '.') { return }

$ErrorActionPreference = 'Stop'

$BabyfaceId = 'USB\VID_2A39&PID_3FC0'
$UmOneId    = 'USB\VID_0582&PID_012A'
$RmeDir     = Join-Path $env:ProgramFiles 'RME\Fireface'
$TrayApp    = Join-Path $RmeDir 'firefaceusb_x64.exe'
$RmeApps    = @((Join-Path $RmeDir 'TotalMixFX_x64.exe'), $TrayApp)
$LogPath    = Join-Path $env:TEMP 'Reset-RME.log'

$principal = New-Object Security.Principal.WindowsPrincipal(
                [Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Get-BabyfaceEndpoints([int]$TimeoutSeconds) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $eps = @(Get-PnpDevice -Class AudioEndpoint -PresentOnly -ErrorAction SilentlyContinue |
                 Where-Object { $_.FriendlyName -like '*Babyface*' -and $_.Status -eq 'OK' })
        if ($eps.Count -gt 0) { break }
        Start-Sleep -Milliseconds 500
    } until ((Get-Date) -gt $deadline)
    , $eps
}

# ============================================================= worker ========
if ($Worker) {
    if (-not $isAdmin) { throw 'worker must run elevated' }

    # A predecessor whose hidden console entered QuickEdit selection blocks on
    # stdout forever and may hold the log open. Match -Worker only: the
    # parent's command line also names this script.
    $reaped = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
                Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*Reset-RME.ps1*' -and
                               $_.CommandLine -like '*-Worker*' })
    foreach ($p in $reaped) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($reaped.Count -gt 0) { Start-Sleep -Seconds 1 }

    Set-Content -LiteralPath $LogPath -Value '' -Encoding UTF8 -Force
    function Log([Parameter(ValueFromPipeline)][string]$Message) {
        process { Add-Content -LiteralPath $LogPath -Value $Message -Encoding UTF8 }
    }
    if ($reaped.Count -gt 0) { "==> reaped stale worker(s): $(($reaped.ProcessId) -join ', ')" | Log }

    $exitCode = 0
    try {
        if ($Mode -eq 'Live') {
            "==> Restart-Service Audiosrv -Force (audiodg and WDM streams restart; MIDI and ASIO stay up)" | Log
            Restart-Service -Name Audiosrv -Force
        } else {
            # Elevated, the scan also opens elevated ASIO hosts the parent could not.
            $hosts = Find-AudioHosts
            if ($hosts.Mode -eq 'Live') {
                throw "audio host started meanwhile: $($hosts.Names -join ', '); run rme-reset again"
            }
            $replug = $false
            try {
                "==> Stop-Service AudioEndpointBuilder -Force (Audiosrv, audiodg and midisrv follow)" | Log
                Stop-Service -Name AudioEndpointBuilder -Force
                $deadline = (Get-Date).AddSeconds(10)
                while ((Get-Process -Name audiodg -ErrorAction SilentlyContinue) -and (Get-Date) -lt $deadline) {
                    Start-Sleep -Milliseconds 500
                }
                if (Get-Process -Name audiodg -ErrorAction SilentlyContinue) {
                    throw 'audiodg is still running; skipped the device restart'
                }
                foreach ($hwid in $BabyfaceId, $UmOneId) {
                    $dev = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
                           Where-Object { $_.InstanceId -like "$hwid\*" } | Select-Object -First 1
                    if (-not $dev) {
                        "==> $hwid is not connected" | Log
                        if ($hwid -eq $BabyfaceId) { $replug = $true; break }
                        continue
                    }
                    if ([int]$dev.Problem -eq 14) {
                        "==> $($dev.FriendlyName) is already waiting for a restart" | Log
                        $replug = $true; break
                    }
                    "==> pnputil /restart-device $($dev.InstanceId)  [$($dev.FriendlyName)]" | Log
                    $out = & { $ErrorActionPreference = 'Continue'; pnputil.exe /restart-device $dev.InstanceId 2>&1 }
                    $code = $LASTEXITCODE
                    $out | ForEach-Object { "    $_" } | Log
                    switch (Get-PnpRestartOutcome $code) {
                        'NeedsReplug' { $replug = $true }
                        'Failed'      { throw "pnputil exited with $code for $($dev.FriendlyName)" }
                    }
                    if ($replug) { break }
                    $deadline = (Get-Date).AddSeconds(20)
                    do {
                        Start-Sleep -Milliseconds 500
                        $now = Get-PnpDevice -InstanceId $dev.InstanceId -ErrorAction SilentlyContinue
                    } until (($now -and $now.Status -eq 'OK') -or (Get-Date) -gt $deadline)
                    "    status: $(if ($now) { $now.Status } else { 'absent' })" | Log
                }
            } finally {
                "==> Start-Service AudioEndpointBuilder, Audiosrv, midisrv" | Log
                Start-Service -Name AudioEndpointBuilder, Audiosrv, midisrv
            }
            if ($replug) {
                "==> unplug the USB cable of the device above, wait 3 s, plug it back in" | Log
                $exitCode = 2
            }
        }
        ((Get-Service -Name AudioEndpointBuilder, Audiosrv, midisrv |
            ForEach-Object { "    $($_.Name) = $($_.Status)" }) -join "`n") | Log
        $eps = Get-BabyfaceEndpoints 20
        "==> $($eps.Count) Babyface endpoint(s) OK" | Log
        if ($eps.Count -eq 0 -and $exitCode -eq 0) { throw 'no Babyface endpoints came back' }
    } catch {
        "==> ERROR: $($_.Exception.Message)" | Log
        if ($exitCode -eq 0) { $exitCode = 1 }
    }
    exit $exitCode
}

# ============================================================= parent ========
function Invoke-Worker([string]$WorkerMode) {
    $launchedAt = Get-Date
    $psExe  = (Get-Process -Id $PID).Path
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
                '-File', "`"$PSCommandPath`"", '-Worker', '-Mode', $WorkerMode)
    try {
        $proc = if ($isAdmin) {
            Start-Process -FilePath $psExe -WindowStyle Hidden -ArgumentList $psArgs -PassThru
        } else {
            Start-Process -FilePath $psExe -Verb RunAs -WindowStyle Hidden -ArgumentList $psArgs -PassThru
        }
    } catch {
        Write-Warning "elevation failed or was cancelled: $($_.Exception.Message)"
        return 1
    }
    $code = if ($proc.WaitForExit(180000)) { $proc.ExitCode } else {
        Write-Warning "elevated worker (pid $($proc.Id)) still running after 180 s"; 258
    }
    $log = Get-Item -LiteralPath $LogPath -ErrorAction SilentlyContinue
    if ($log -and $log.LastWriteTime -ge $launchedAt) {
        Get-Content -LiteralPath $LogPath | Where-Object { $_ } | Write-Host
    } else {
        Write-Warning "no fresh log at $LogPath -- the worker produced nothing"
        if ($code -eq 0) { $code = 1 }
    }
    $code
}

function Invoke-BufferSizeToggle {
    if (-not ('RmeReset.User32' -as [type])) {
        Add-Type -Namespace RmeReset -Name User32 -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
[DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr dlg, int id);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, System.Text.StringBuilder l);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
'@
    }
    $u = [RmeReset.User32]
    $zero = [IntPtr]::Zero
    function Read-Text([IntPtr]$h) { $s = New-Object Text.StringBuilder 256; [void]$u::GetWindowText($h, $s, 256); $s.ToString().Trim() }
    function Read-Item([IntPtr]$combo, [int]$i) {
        $s = New-Object Text.StringBuilder 64
        [void]$u::SendMessage($combo, 0x0148, [IntPtr]$i, $s)   # CB_GETLBTEXT
        $s.ToString().Trim()
    }
    # The driver stores the chosen list index as ASIO Latency once it has
    # taken a Buffer Size, about 0.3 s after a pick.
    $dev = Get-PnpDevice -Class MEDIA -PresentOnly -ErrorAction SilentlyContinue |
           Where-Object { $_.InstanceId -like "$BabyfaceId\*" } | Select-Object -First 1
    if (-not $dev) { throw 'the Babyface Pro is not connected' }
    $latencyKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($dev.InstanceId)\Device Parameters"
    function Read-AsioLatency { [int](Get-ItemProperty $latencyKey -ErrorAction SilentlyContinue).'ASIO Latency' }
    function Set-BufferIndex([int]$index) {
        [void]$u::SendMessage($combo, 0x014E, [IntPtr]$index, $zero)                    # CB_SETCURSEL
        # The app applies a finished pick (CBN_SELENDOK); it ignores CBN_SELCHANGE.
        [void]$u::SendMessage($page, 0x0111, [IntPtr]((9 -shl 16) -bor 1536), $combo)  # WM_COMMAND
        $deadline = (Get-Date).AddSeconds(5)
        while ((Read-AsioLatency) -ne $index -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 250 }
        (Read-AsioLatency) -eq $index
    }

    if (-not (Get-Process -Name firefaceusb_x64 -ErrorAction SilentlyContinue)) {
        Start-Process -FilePath $TrayApp -WorkingDirectory $RmeDir
        Start-Sleep -Seconds 2
    }
    # A second launch of the tray app opens the running instance's dialog.
    $dlg = $u::FindWindow('#32770', 'Fireface USB Settings')
    $opened = $false
    if ($dlg -eq $zero) {
        Start-Process -FilePath $TrayApp -WorkingDirectory $RmeDir
        $opened = $true
        $deadline = (Get-Date).AddSeconds(5)
        do {
            Start-Sleep -Milliseconds 250
            $dlg = $u::FindWindow('#32770', 'Fireface USB Settings')
        } until ($dlg -ne $zero -or (Get-Date) -gt $deadline)
        if ($dlg -eq $zero) { throw 'the Fireface USB Settings dialog did not open' }
    }
    $cur = $null
    try {
        [void]$u::SendMessage($dlg, 0x0465, $zero, $zero)        # PSM_SETCURSEL: first page
        $page   = $u::FindWindowEx($dlg, $zero, '#32770', 'Fireface Settings')
        $combo  = $u::GetDlgItem($page, 1536)
        $errors = $u::GetDlgItem($page, 1541)
        if ($page -eq $zero -or $combo -eq $zero) { throw 'Buffer Size control not found in the settings dialog' }

        $count = [int]$u::SendMessage($combo, 0x0146, $zero, $zero)   # CB_GETCOUNT
        $cur   = [int]$u::SendMessage($combo, 0x0147, $zero, $zero)   # CB_GETCURSEL
        $next  = Select-NeighborBufferIndex $cur $count
        if ($null -eq $next) { throw "no Buffer Size step from index $cur of $count" }

        Write-Host "==> Buffer Size $(Read-Item $combo $cur) -> $(Read-Item $combo $next) -> back  ($(Read-Text $errors))"
        foreach ($index in $next, $cur) {
            if (-not (Set-BufferIndex $index)) { throw "the driver did not take Buffer Size $(Read-Item $combo $index)" }
            Write-Host "    $(Read-Item $combo $index): taken by the driver"
            Start-Sleep -Seconds 2   # let the driver rebuild its USB stream
        }
        Write-Host "    after: $(Read-Text $errors)"
    } finally {
        # OK applies what the dialog shows, so never leave it on the detour.
        if ($null -ne $cur) {
            if ((Read-AsioLatency) -eq $cur) {
                [void]$u::SendMessage($combo, 0x014E, [IntPtr]$cur, $zero)   # display only
            } elseif (-not (Set-BufferIndex $cur)) {
                Write-Warning "Buffer Size is left at index $(Read-AsioLatency); set it back to $(Read-Item $combo $cur) in Fireface USB Settings"
            }
        }
        if ($opened) { [void]$u::SendMessage($u::GetDlgItem($dlg, 1), 0x00F5, $zero, $zero) }  # BM_CLICK OK
    }
}

$hosts = Find-AudioHosts
$exitCode = 0
if ($hosts.Mode -eq 'Live') {
    Write-Host "==> mode: Live -- audio host running: $($hosts.Names -join ', ')"
    try { Invoke-BufferSizeToggle } catch {
        Write-Warning "Buffer Size toggle failed: $($_.Exception.Message)"
        $exitCode = 1
    }
    $code = Invoke-Worker 'Live'
    if ($code -ne 0) { $exitCode = $code }
    Write-Host '==> Studio One MIDI that is already dead does not come back from outside:'
    Write-Host '    save, close Studio One, and run rme-reset again for a full reset.'
} else {
    Write-Host '==> mode: Full -- no audio host running'
    $toRestore = @()
    foreach ($app in $RmeApps) {
        $running = Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($app)) -ErrorAction SilentlyContinue
        if ($running) {
            $toRestore += $app
            Write-Host "==> stopping $([IO.Path]::GetFileName($app))"
            $running | Stop-Process -Force -ErrorAction SilentlyContinue
        }
    }
    try {
        $exitCode = Invoke-Worker 'Full'
    } finally {
        foreach ($app in $toRestore) {
            Write-Host "==> restarting $([IO.Path]::GetFileName($app))"
            Start-Process -FilePath $app -WorkingDirectory $RmeDir | Out-Null
        }
    }
}
exit $exitCode
