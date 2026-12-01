# Shared helpers for the scripts in this folder.

# Device interface GUIDs the STMicroelectronics tools enumerate (from STSW-LINK009 v2.02).
$GuidDebug  = '{DBCE1CD9-A320-4B51-A365-A0C3F3C5FB29}'
$GuidRW     = '{8326506F-7260-4854-9C03-26E416F04494}'
$GuidBridge = '{29184208-E12E-417F-89B0-D90B17BD96C6}'

# Hardware ID -> interface kind, mirroring stlink_dbg_winusb.inf and stlink_bridge_winusb.inf.
# Virtual COM port and mass-storage interfaces are deliberately absent: they must stay
# on the inbox usbser / USBSTOR drivers.
$StLinkInterfaces = @{
    'USB\VID_0483&PID_3748'       = 'debug'    # ST-LINK/V2 (also its firmware-update mode)
    'USB\VID_0483&PID_374A&MI_00' = 'debug'
    'USB\VID_0483&PID_374B&MI_00' = 'debug'    # ST-LINK/V2-1
    'USB\VID_0483&PID_374E&MI_00' = 'debug'    # STLINK-V3
    'USB\VID_0483&PID_374F&MI_00' = 'debug'
    'USB\VID_0483&PID_3752&MI_00' = 'debug'    # ST-LINK/V2-1 without mass storage
    'USB\VID_0483&PID_3753&MI_00' = 'debug'
    'USB\VID_0483&PID_3754&MI_00' = 'debug'
    'USB\VID_0483&PID_3757&MI_00' = 'debug'    # STLINK-V3PWR
    'USB\VID_0483&PID_374A&MI_01' = 'rw'
    'USB\VID_0483&PID_374D'       = 'loader'   # V3 firmware-update mode
    'USB\VID_0483&PID_3755'       = 'loader'
    'USB\VID_0483&PID_374F&MI_04' = 'bridge'
    'USB\VID_0483&PID_3753&MI_03' = 'bridge'
    'USB\VID_0483&PID_3757&MI_03' = 'bridge'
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
        throw "This is for Windows on ARM64 only (detected: $arch). On x86/x64 use ST's STSW-LINK009."
    }
}

# Present ST-LINK interfaces that should be on WinUSB, with the GUID each one needs.
function Get-StLinkTargets {
    foreach ($dev in (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceId -like 'USB\VID_0483&PID_37*' })) {
        # InstanceId is "<hardware id>\<serial or port path>"
        $hwid = $dev.InstanceId.Substring(0, $dev.InstanceId.LastIndexOf('\'))
        $kind = $StLinkInterfaces[$hwid.ToUpperInvariant()]
        if (-not $kind) { continue }
        $guid = switch ($kind) { 'rw' { $GuidRW } 'bridge' { $GuidBridge } default { $GuidDebug } }
        [pscustomobject]@{ InstanceId = $dev.InstanceId; Kind = $kind; Guid = $guid }
    }
}
