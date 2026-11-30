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

# Image names from `tasklist /m <dll> /fo csv /nh`. Only CSV rows count, so
# the "no tasks" line, in any display language, yields nothing.
function ConvertFrom-TasklistCsv([string[]]$Lines) {
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($line in $Lines) {
        if ($line -match '^"([^"]+)","\d+"' -and -not $names.Contains($Matches[1])) {
            $names.Add($Matches[1])
        }
    }
    , $names.ToArray()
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

# Dot-sourced by scripts/test-rme-reset.ps1: stop after the helpers.
if ($MyInvocation.InvocationName -eq '.') { return }
