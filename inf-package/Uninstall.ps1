#Requires -Version 5.1
<#
.SYNOPSIS
    Removes the ST-LINK ARM64 INF package and its self-signed certificate.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')

Assert-Admin

foreach ($name in $OurInfNames) {
    Write-Step "Removing $name from the driver store"
    Remove-OurDrivers -OriginalName $name
}

Write-Step 'Removing the self-signed certificate'
Remove-OurCertificates

$stage = Join-Path $env:ProgramData 'stlink-arm64-driver'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }

& pnputil.exe /scan-devices | Out-Null
Write-Host 'Done.' -ForegroundColor Green
