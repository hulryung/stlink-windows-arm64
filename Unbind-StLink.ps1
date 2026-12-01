#Requires -Version 5.1
<#
.SYNOPSIS
    Undoes Bind-StLink.ps1 for every connected ST-LINK: removes the device node of each
    debug/loader/bridge interface (driver binding and GUID included) and lets Windows
    re-enumerate it in its original, driverless state.

.NOTES
    If the auto-bind task is registered it will bind the device again right away;
    run Register-AutoBind.ps1 -Remove first to really go back.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
Assert-Admin

$targets = @(Get-StLinkTargets)
if (-not $targets.Count) { Write-Host 'No ST-LINK debug/loader/bridge interface is connected.'; exit 0 }

foreach ($t in $targets) {
    & pnputil.exe /remove-device $t.InstanceId | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Host "REMOVED  $($t.Kind)  $($t.InstanceId)" }
    else { Write-Host "FAILED   $($t.Kind)  $($t.InstanceId) (pnputil exit code $LASTEXITCODE)" -ForegroundColor Red }
}
& pnputil.exe /scan-devices | Out-Null
