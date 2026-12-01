# Shared helpers for Install.ps1 / Uninstall.ps1 / Verify.ps1

# Two certificates: a local root (goes to Root) and a signer issued by it (goes to
# TrustedPublisher). A single self-signed leaf is rejected by the driver signature
# policy with 0x800B0109 even when it is in the Root store.
$CertRootSubject   = 'CN=ST-LINK ARM64 WinUSB INF Local Root'
$CertSignerSubject = 'CN=ST-LINK ARM64 WinUSB INF Signer'
$CertSubjectLike   = 'CN=ST-LINK ARM64 WinUSB INF*'
$OurInfNames = @('stlink_winusb_arm64.inf', 'stlink_vcp_arm64.inf')

function Write-Step([string]$Text) {
    Write-Host "==> $Text" -ForegroundColor Cyan
}

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this script from an elevated (Administrator) PowerShell.'
    }
}

function Assert-Arm64 {
    $arch = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
    if ($arch -ne 'ARM64') {
        throw "This package is for Windows on ARM64 only (detected: $arch). On x86/x64 use ST's STSW-LINK009."
    }
}

function Remove-OurCertificates {
    foreach ($store in 'My', 'Root', 'TrustedPublisher') {
        Get-ChildItem "Cert:\LocalMachine\$store" |
            Where-Object { $_.Subject -like $CertSubjectLike } |
            ForEach-Object {
                if ($store -eq 'My') { Remove-Item $_.PSPath -DeleteKey -ErrorAction SilentlyContinue }
                else { Remove-Item $_.PSPath -ErrorAction SilentlyContinue }
            }
    }
}

# Published name (oemNN.inf) of every driver-store entry whose original INF name matches.
function Get-OurDrivers([string]$OriginalName) {
    Get-WindowsDriver -Online |
        Where-Object { (Split-Path $_.OriginalFileName -Leaf) -ieq $OriginalName } |
        ForEach-Object { $_.Driver }
}

function Remove-OurDrivers([string]$OriginalName) {
    foreach ($oem in (Get-OurDrivers $OriginalName)) {
        $out = & pnputil.exe /delete-driver $oem /uninstall /force 2>&1
        $out | ForEach-Object { Write-Host "  $_" }
    }
}
