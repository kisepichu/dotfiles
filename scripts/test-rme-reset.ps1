# Tests the decisions in bin/Reset-RME.ps1 that pick what a reset may touch:
# which processes count as audio hosts, live vs full mode, the Buffer Size
# step, and what a pnputil exit code means. Run by scripts/test-rme-reset.sh.
# Saved with a UTF-8 BOM: Windows PowerShell 5.1 reads BOM-less scripts in the
# ANSI code page and would mangle the Japanese tasklist line below.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot '..\bin\Reset-RME.ps1')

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

Assert-Equal 'tasklist: one ASIO host' @('Studio One.exe') `
    (ConvertFrom-TasklistCsv @('"Studio One.exe","230684","fireface_asio_amd.dll"'))
Assert-Equal 'tasklist: hosts keep their order' @('Studio One.exe', 'obs64.exe') `
    (ConvertFrom-TasklistCsv @('"Studio One.exe","230684","fireface_asio_amd.dll"',
                               '"obs64.exe","29844","fireface_asio_amd.dll"'))
Assert-Equal 'tasklist: two processes of one image count once' @('obs64.exe') `
    (ConvertFrom-TasklistCsv @('"obs64.exe","29844","fireface_asio_amd.dll"',
                               '"obs64.exe","30000","fireface_asio_amd.dll"'))
Assert-Equal 'tasklist: Japanese no-match line is not a host' @() `
    (ConvertFrom-TasklistCsv @('情報: 指定された条件に一致するタスクは実行されていません。'))
Assert-Equal 'tasklist: English no-match line is not a host' @() `
    (ConvertFrom-TasklistCsv @('INFO: No tasks are running which match the specified criteria.'))
Assert-Equal 'tasklist: empty output has no host' @() (ConvertFrom-TasklistCsv @(''))

Assert-Equal 'mode: nothing running resets fully' 'Full' (Get-ResetMode @() $false)
Assert-Equal 'mode: an ASIO host keeps the reset live' 'Live' (Get-ResetMode @('obs64.exe') $false)
Assert-Equal 'mode: Studio One without the RME driver keeps the reset live' 'Live' (Get-ResetMode @() $true)

Assert-Equal 'buffer: steps toward the larger buffer' 3 (Select-NeighborBufferIndex 4 8)
Assert-Equal 'buffer: the largest buffer steps to the next one' 1 (Select-NeighborBufferIndex 0 8)
Assert-Equal 'buffer: a single choice has no neighbour' $null (Select-NeighborBufferIndex 0 1)
Assert-Equal 'buffer: no selection has no neighbour' $null (Select-NeighborBufferIndex -1 8)

Assert-Equal 'pnputil: 0 restarted the device' 'Restarted' (Get-PnpRestartOutcome 0)
Assert-Equal 'pnputil: 3010 needs a replug' 'NeedsReplug' (Get-PnpRestartOutcome 3010)
Assert-Equal 'pnputil: any other code failed' 'Failed' (Get-PnpRestartOutcome 5)

exit $script:failed
