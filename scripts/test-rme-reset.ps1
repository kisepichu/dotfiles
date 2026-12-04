# Tests the decisions in bin/Reset-RME.ps1 that pick what a reset may touch:
# which processes count as audio hosts, live vs full mode, the Buffer Size
# step, and what a pnputil exit code means. Run by scripts/test-rme-reset.sh.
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

# Hosts are found by loaded module. Real processes load a renamed copy of
# version.dll: this one (64-bit) and a WOW64 child (32-bit), whose modules a
# 64-bit tasklist cannot see.
$probeDir = Join-Path $env:TEMP "rme-reset-test-$PID"
New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
$probe64 = Join-Path $probeDir 'rmereset_probe64.dll'
$probe32 = Join-Path $probeDir 'rmereset_probe32.dll'
$marker  = Join-Path $probeDir 'loaded32'
Copy-Item (Join-Path $env:windir 'System32\version.dll') $probe64
Copy-Item (Join-Path $env:windir 'SysWOW64\version.dll') $probe32
Add-Type -Namespace RmeResetTest -Name Kernel32 -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibrary(string path);
[DllImport("kernel32.dll")] public static extern bool FreeLibrary(IntPtr module);
'@
$child = Start-Process -PassThru -WindowStyle Hidden `
    -FilePath (Join-Path $env:windir 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe') `
    -ArgumentList '-NoProfile', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes(@"
Add-Type -Namespace P -Name K -MemberDefinition '[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibrary(string p);'
if ([P.K]::LoadLibrary('$probe32') -ne [IntPtr]::Zero) { Set-Content -LiteralPath '$marker' -Value ok }
Start-Sleep -Seconds 60
"@)))
$module = [RmeResetTest.Kernel32]::LoadLibrary($probe64)
try {
    $deadline = (Get-Date).AddSeconds(30)
    while (-not (Test-Path -LiteralPath $marker) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 250 }
    Assert-Equal 'modules: a 64-bit process with the module is a host' @('powershell.exe') (Find-ModuleHosts 'rmereset_probe64')
    Assert-Equal 'modules: a 32-bit process with the module is a host' @('powershell.exe') (Find-ModuleHosts 'rmereset_probe32')
    Assert-Equal 'modules: a prefix no process has finds no host' @() (Find-ModuleHosts 'rmereset_probe_absent')
} finally {
    [void][RmeResetTest.Kernel32]::FreeLibrary($module)
    Stop-Process -Id $child.Id -Force -ErrorAction SilentlyContinue
    $child.WaitForExit(5000) | Out-Null
    Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue
}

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
