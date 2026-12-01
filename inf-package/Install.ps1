#Requires -Version 5.1
<#
.SYNOPSIS
    Signs and installs the ST-LINK WinUSB INF package on Windows ARM64.

.DESCRIPTION
    1. Creates a one-time local root certificate and a code-signing certificate issued by it.
    2. Trusts their public parts (root -> LocalMachine Root, signer -> TrustedPublisher).
    3. Builds and signs a catalog for each INF.
    4. Adds the package to the driver store and installs it on present devices.
    5. Deletes both private keys, so the trusted certificates cannot sign anything else.

.PARAMETER IncludeVcp
    Also install the optional Virtual COM port INF (friendly name only).

.PARAMETER KeepPrivateKey
    Keep the private keys in LocalMachine\My instead of deleting it.
#>
[CmdletBinding()]
param(
    [switch]$IncludeVcp,
    [switch]$KeepPrivateKey
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')

Assert-Admin
Assert-Arm64

$packages = @('dbg')
if ($IncludeVcp) { $packages += 'vcp' }

$stage = Join-Path $env:ProgramData 'stlink-arm64-driver'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null

# --- certificate -----------------------------------------------------------
Write-Step 'Creating local root and signing certificates'
Remove-OurCertificates
$root = New-SelfSignedCertificate -Type Custom -Subject $CertRootSubject `
    -CertStoreLocation 'Cert:\LocalMachine\My' -KeyExportPolicy NonExportable `
    -KeyUsage CertSign, CRLSign, DigitalSignature -HashAlgorithm SHA256 `
    -TextExtension @('2.5.29.19={critical}{text}ca=1&pathlength=0') `
    -NotAfter (Get-Date).AddYears(10)
$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $CertSignerSubject `
    -Signer $root -CertStoreLocation 'Cert:\LocalMachine\My' -KeyExportPolicy NonExportable `
    -KeyUsage DigitalSignature -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(10)
Write-Host "  Root   : $($root.Thumbprint)"
Write-Host "  Signer : $($cert.Thumbprint)"

try {
    # Trust the public parts only. The X509Store API is used instead of
    # Import-Certificate, which fails with "Access is denied" on TrustedPublisher
    # when run from a non-interactive (service) session.
    $trust = @{ Root = $root; TrustedPublisher = $cert }
    foreach ($storeName in $trust.Keys) {
        $public = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 (, $trust[$storeName].RawData)
        $store = New-Object System.Security.Cryptography.X509Certificates.X509Store ($storeName, 'LocalMachine')
        $store.Open('ReadWrite')
        try { $store.Add($public) } finally { $store.Close() }
    }

    foreach ($pkg in $packages) {
        $src = Join-Path $PSScriptRoot "driver\$pkg"
        $dst = Join-Path $stage $pkg
        New-Item -ItemType Directory -Path $dst | Out-Null
        Copy-Item (Join-Path $src '*.inf') $dst
        $inf = Get-ChildItem $dst -Filter '*.inf' | Select-Object -First 1
        $cat = Join-Path $dst ($inf.BaseName + '.cat')

        # --- catalog -------------------------------------------------------
        Write-Step "Building and signing catalog for $($inf.Name)"
        New-FileCatalog -Path $dst -CatalogFilePath $cat -CatalogVersion 2 | Out-Null
        $sig = Set-AuthenticodeSignature -FilePath $cat -Certificate $cert -HashAlgorithm SHA256
        if ($sig.Status -ne 'Valid') {
            throw "Catalog signature is not valid: $($sig.Status) - $($sig.StatusMessage)"
        }

        # --- driver store --------------------------------------------------
        Write-Step "Removing older copies of $($inf.Name) from the driver store"
        Remove-OurDrivers -OriginalName $inf.Name

        Write-Step "Installing $($inf.Name)"
        $out = & pnputil.exe /add-driver $inf.FullName /install 2>&1
        $rc = $LASTEXITCODE
        $out | ForEach-Object { Write-Host "  $_" }
        # 0 = ok, 259 = added but no present device needed it, 3010 = reboot needed
        if ($rc -notin 0, 259, 3010) { throw "pnputil failed with exit code $rc" }
        if ($rc -eq 3010) { Write-Warning 'A reboot is required to finish the installation.' }
    }
}
finally {
    if (-not $KeepPrivateKey) {
        Write-Step 'Deleting the private keys'
        foreach ($c in $cert, $root) {
            Remove-Item "Cert:\LocalMachine\My\$($c.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue
        }
    }
}

Write-Step 'Rescanning devices'
& pnputil.exe /scan-devices | Out-Null

Write-Host ''
Write-Host 'Done. Plug in the ST-LINK and run Verify.ps1 to check the binding.' -ForegroundColor Green
