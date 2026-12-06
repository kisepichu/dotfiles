# Tests the decisions in bin/Watch-ObsGpuStall.ps1: reading the newest FPS
# line from the tail of VRChat's log, and when the watchdog kills OBS. Run by
# scripts/test-obs-gpu-watchdog.sh.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot '..\bin\Watch-ObsGpuStall.ps1')

$script:failed = 0
function Assert-Equal([string]$Name, $Expected, $Actual) {
    $e = @($Expected) -join ' | '
    $a = @($Actual) -join ' | '
    if ($e -ceq $a -and @($Expected).Count -eq @($Actual).Count) {
        "ok   $Name"
    } else {
        "FAIL $Name`n     expected: [$e]`n     actual:   [$a]"
        $script:failed = 1
    }
}

$fps = '[VRCTrackingSteam] [IK Debug Log] Selfie Expression --- DISABLED - FPS: {0} Quality: 2 Auto Quality: True'
$lines = @(
    "2026.12.04 23:48:03 Debug      -  $($fps -f '9.643017')",
    '2026.12.04 23:48:05 Debug      -  All 1 bunches for Player Data Object [149] collected, now restoring.',
    "2026.12.04 23:48:13 Debug      -  $($fps -f '10.26711')",
    '2026.12.04 23:49:11 Debug      -  [Behaviour] OnPlayerLeftRoom',
    'IsMaster False '
)
Assert-Equal 'fps: the newest FPS line wins' '2026-12-04 23:48:13' `
    ((Get-LastFpsTime $lines).ToString('yyyy-MM-dd HH:mm:ss'))
Assert-Equal 'fps: a log without FPS lines has none' $null (Get-LastFpsTime $lines[1, 3, 4])
Assert-Equal 'fps: an FPS line without the log timestamp does not count' $null `
    (Get-LastFpsTime @("someone said $($fps -f '1.0')"))

# VRChat keeps its log open for writing; the tail must still be readable and
# must drop the partial line it cut into.
$logPath = Join-Path $env:TEMP "obs-gpu-watchdog-test-$PID.txt"
$writer = New-Object IO.StreamWriter((New-Object IO.FileStream($logPath, 'Create', 'Write', 'ReadWrite')))
try {
    $writer.WriteLine('first line that the tail cuts into')
    $writer.WriteLine('second line')
    $writer.WriteLine('third line')
    $writer.Flush()
    Assert-Equal 'tail: a file open for writing is readable, minus the cut line' @('second line', 'third line') `
        (Read-LogTail $logPath 30)
    Assert-Equal 'tail: a budget larger than the file reads every line' 3 @(Read-LogTail $logPath 4096).Count
} finally {
    $writer.Dispose()
    Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
}

$now = [datetime]'2026-12-04 23:52:00'
# The default CPU is what VRChat used in the 2026-12-04 stalls while it waited
# on the GPU: 10.7 % of a core in the first, 12.9 % in the third.
function Test-Action($LastFpsAgo, $HungPolls, $ObsRunning, $LastKillAgo, $VrcCpu = 12) {
    $lastFps = if ($null -ne $LastFpsAgo) { $now.AddSeconds(-$LastFpsAgo) } else { $null }
    $lastKill = if ($null -ne $LastKillAgo) { $now.AddSeconds(-$LastKillAgo) } else { $null }
    Get-WatchdogAction -Now $now -LastFps $lastFps -HungPolls $HungPolls -ObsRunning $ObsRunning `
        -LastKill $lastKill -VrcCpuPercent $VrcCpu
}
Assert-Equal 'action: frozen frames, hung window, idle VRChat and OBS running kill OBS' 'KillObs' (Test-Action 180 3 $true $null)
Assert-Equal 'action: a responsive VRChat is left alone' 'None' (Test-Action 600 0 $true $null)
Assert-Equal 'action: a hung window under 3 polls is left alone' 'None' (Test-Action 600 2 $true $null)
Assert-Equal 'action: frames under 180 s old are a load, not a stall' 'None' (Test-Action 179 10 $true $null)
Assert-Equal 'action: no FPS line yet (VRChat starting) is left alone' 'None' (Test-Action $null 10 $true $null)
Assert-Equal 'action: nothing to kill without OBS' 'None' (Test-Action 600 10 $false $null)
Assert-Equal 'action: a kill under 15 min ago is not repeated' 'None' (Test-Action 600 10 $true 899)
Assert-Equal 'action: after the cooldown a new stall kills OBS again' 'KillObs' (Test-Action 600 10 $true 900)
# 2026-12-05 01:59: VRChat hung on its own after leaving an instance and kept
# a core busy. OBS had nothing to do with it.
Assert-Equal 'action: VRChat busy on a core is its own hang, not a GPU stall' 'None' (Test-Action 3524 10 $true $null 99)
Assert-Equal 'action: VRChat at 50 % of a core is not waiting on the GPU' 'None' (Test-Action 600 10 $true $null 50)
Assert-Equal 'action: VRChat just under 50 % of a core is waiting on the GPU' 'KillObs' (Test-Action 600 10 $true $null 49.9)
Assert-Equal 'action: unknown VRChat CPU is left alone' 'None' (Test-Action 600 10 $true $null $null)

exit $script:failed
