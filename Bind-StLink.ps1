#Requires -Version 5.1
<#
.SYNOPSIS
    Binds every connected ST-LINK debug / loader / bridge interface to the inbox
    WinUSB driver and registers the device interface GUID the ST tools look for.

.DESCRIPTION
    Windows on ARM64 refuses self-signed driver packages, so a custom INF cannot be
    installed. This script does what that INF would do, using only Microsoft-signed
    inbox files:

      1. writes DeviceInterfaceGUIDs into the device's "Device Parameters" key
      2. force-installs the "WinUsb Device" entry of C:\Windows\INF\winusb.inf on it
         (the same thing as Device Manager > Update driver > Let me pick > WinUsb Device)
      3. restarts the device if it was already on WinUSB without the GUID

    The binding is stored per device instance (serial number, or USB port for
    devices without one). Run the script again for a new probe, or register the
    automatic task with Register-AutoBind.ps1.

.PARAMETER Quiet
    Print only changes and errors (used by the scheduled task).
#>
[CmdletBinding()]
param([switch]$Quiet)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')

Assert-Admin
Assert-Arm64

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class StLinkWinUsbBinder
{
    const uint DI_ENUMSINGLEINF = 0x00010000;
    const uint DI_FLAGSEX_ALLOWEXCLUDEDDRVS = 0x00000800;
    const uint SPDIT_CLASSDRIVER = 1;
    const uint DIIDFLAG_NOFINISHINSTALLUI = 0x00000002;
    const int ERROR_NO_MORE_ITEMS = 259;
    const int ERROR_INSUFFICIENT_BUFFER = 122;

    [StructLayout(LayoutKind.Sequential)]
    struct SP_DEVINFO_DATA { public uint cbSize; public Guid ClassGuid; public uint DevInst; public IntPtr Reserved; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct SP_DEVINSTALL_PARAMS
    {
        public uint cbSize; public uint Flags; public uint FlagsEx; public IntPtr hwndParent;
        public IntPtr InstallMsgHandler; public IntPtr InstallMsgHandlerContext; public IntPtr FileQueue;
        public UIntPtr ClassInstallReserved; public uint Reserved;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string DriverPath;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct SP_DRVINFO_DATA
    {
        public uint cbSize; public uint DriverType; public UIntPtr Reserved;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Description;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string MfgName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string ProviderName;
        public System.Runtime.InteropServices.ComTypes.FILETIME DriverDate; public ulong DriverVersion;
    }

    [DllImport("setupapi.dll", SetLastError = true)]
    static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr ClassGuid, IntPtr hwndParent);
    [DllImport("setupapi.dll", SetLastError = true)]
    static extern bool SetupDiDestroyDeviceInfoList(IntPtr h);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiOpenDeviceInfo(IntPtr h, string DeviceInstanceId, IntPtr hwndParent, uint OpenFlags, ref SP_DEVINFO_DATA did);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiGetDeviceInstallParams(IntPtr h, ref SP_DEVINFO_DATA did, ref SP_DEVINSTALL_PARAMS p);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiSetDeviceInstallParams(IntPtr h, ref SP_DEVINFO_DATA did, ref SP_DEVINSTALL_PARAMS p);
    [DllImport("setupapi.dll", SetLastError = true)]
    static extern bool SetupDiBuildDriverInfoList(IntPtr h, ref SP_DEVINFO_DATA did, uint DriverType);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiEnumDriverInfo(IntPtr h, ref SP_DEVINFO_DATA did, uint DriverType, uint MemberIndex, ref SP_DRVINFO_DATA drv);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiGetDriverInfoDetail(IntPtr h, ref SP_DEVINFO_DATA did, ref SP_DRVINFO_DATA drv, IntPtr detail, uint size, out uint required);
    [DllImport("newdev.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool DiInstallDevice(IntPtr hwndParent, IntPtr h, ref SP_DEVINFO_DATA did, ref SP_DRVINFO_DATA drv, uint Flags, out bool NeedReboot);

    static Exception Fail(string what) { return new Win32Exception(Marshal.GetLastWin32Error(), what + " failed"); }

    // Offsets inside SP_DRVINFO_DETAIL_DATA_W on 64-bit Windows.
    const int DetailFixedSize = 1584, SectionNameOffset = 32, SectionNameChars = 256;

    /// Installs the driver whose DDInstall section is `section` from `infPath` on the device.
    public static bool Install(string instanceId, string infPath, string section)
    {
        if (IntPtr.Size != 8) throw new InvalidOperationException("Run from 64-bit PowerShell.");
        IntPtr h = SetupDiCreateDeviceInfoList(IntPtr.Zero, IntPtr.Zero);
        if (h == new IntPtr(-1)) throw Fail("SetupDiCreateDeviceInfoList");
        try
        {
            var did = new SP_DEVINFO_DATA(); did.cbSize = (uint)Marshal.SizeOf(typeof(SP_DEVINFO_DATA));
            if (!SetupDiOpenDeviceInfo(h, instanceId, IntPtr.Zero, 0, ref did)) throw Fail("SetupDiOpenDeviceInfo");

            var p = new SP_DEVINSTALL_PARAMS(); p.cbSize = (uint)Marshal.SizeOf(typeof(SP_DEVINSTALL_PARAMS));
            if (!SetupDiGetDeviceInstallParams(h, ref did, ref p)) throw Fail("SetupDiGetDeviceInstallParams");
            p.Flags |= DI_ENUMSINGLEINF; p.FlagsEx |= DI_FLAGSEX_ALLOWEXCLUDEDDRVS; p.DriverPath = infPath;
            if (!SetupDiSetDeviceInstallParams(h, ref did, ref p)) throw Fail("SetupDiSetDeviceInstallParams");
            if (!SetupDiBuildDriverInfoList(h, ref did, SPDIT_CLASSDRIVER)) throw Fail("SetupDiBuildDriverInfoList");

            IntPtr buf = Marshal.AllocHGlobal(16384);
            try
            {
                for (uint i = 0; ; i++)
                {
                    var drv = new SP_DRVINFO_DATA(); drv.cbSize = (uint)Marshal.SizeOf(typeof(SP_DRVINFO_DATA));
                    if (!SetupDiEnumDriverInfo(h, ref did, SPDIT_CLASSDRIVER, i, ref drv))
                    {
                        if (Marshal.GetLastWin32Error() == ERROR_NO_MORE_ITEMS) break;
                        throw Fail("SetupDiEnumDriverInfo");
                    }
                    Marshal.WriteInt32(buf, DetailFixedSize);
                    uint need;
                    if (!SetupDiGetDriverInfoDetail(h, ref did, ref drv, buf, 16384, out need) &&
                        Marshal.GetLastWin32Error() != ERROR_INSUFFICIENT_BUFFER) throw Fail("SetupDiGetDriverInfoDetail");
                    string sec = Marshal.PtrToStringUni(IntPtr.Add(buf, SectionNameOffset));
                    if (sec != null && sec.Length > SectionNameChars) sec = sec.Substring(0, SectionNameChars);
                    if (!string.Equals(sec, section, StringComparison.OrdinalIgnoreCase)) continue;

                    bool reboot;
                    if (!DiInstallDevice(IntPtr.Zero, h, ref did, ref drv, DIIDFLAG_NOFINISHINSTALLUI, out reboot)) throw Fail("DiInstallDevice");
                    return reboot;
                }
            }
            finally { Marshal.FreeHGlobal(buf); }
            throw new InvalidOperationException("No driver with install section '" + section + "' found in " + infPath);
        }
        finally { SetupDiDestroyDeviceInfoList(h); }
    }
}
'@

$winusbInf = Join-Path $env:windir 'INF\winusb.inf'
$changed = 0; $ok = 0; $failed = 0

$targets = @(Get-StLinkTargets)
if (-not $targets.Count) {
    if (-not $Quiet) { Write-Host 'No ST-LINK debug/loader/bridge interface is connected.' }
    exit 0
}

foreach ($t in $targets) {
    $id = $t.InstanceId
    try {
        $service = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Service' -ErrorAction SilentlyContinue).Data
        $reg = "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Enum\$id\Device Parameters"
        if (-not (Test-Path $reg)) { New-Item -Path $reg -Force | Out-Null }
        $guids = @((Get-ItemProperty -Path $reg -Name DeviceInterfaceGUIDs -ErrorAction SilentlyContinue).DeviceInterfaceGUIDs | Where-Object { $_ })
        $hasGuid = $guids -contains $t.Guid

        if ($service -eq 'WinUSB' -and $hasGuid) {
            if (-not $Quiet) { Write-Host "OK       $($t.Kind)  $id" }
            $ok++; continue
        }
        if ($service -and $service -ne 'WinUSB') {
            # Bound to something else (for example a libusb driver). Leave it alone.
            Write-Warning "$id is bound to '$service', not touching it."
            $failed++; continue
        }

        # The GUID must be in place before WinUSB starts the device.
        if (-not $hasGuid) {
            New-ItemProperty -Path $reg -Name DeviceInterfaceGUIDs -PropertyType MultiString -Value ($guids + $t.Guid) -Force | Out-Null
        }
        if ($service -eq 'WinUSB') {
            & pnputil.exe /restart-device $id | Out-Null
        } else {
            $reboot = [StLinkWinUsbBinder]::Install($id, $winusbInf, 'WINUSB')
            if ($reboot) { Write-Warning "$id : Windows asks for a reboot to finish." }
        }
        Write-Host "BOUND    $($t.Kind)  $id" -ForegroundColor Green
        $changed++
    }
    catch {
        Write-Host "FAILED   $($t.Kind)  $id : $($_.Exception.Message)" -ForegroundColor Red
        $failed++
    }
}

if (-not $Quiet) { Write-Host "`n$changed bound, $ok already correct, $failed failed." }
if ($failed) { exit 1 }
exit 0
