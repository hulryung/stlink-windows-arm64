#Requires -Version 5.1
<#
.SYNOPSIS
    Reports how each connected ST-LINK interface is bound.
    Exit code 0 = every debug/loader/bridge interface is ready for the ST tools, 1 = not.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'Common.ps1')

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class StLinkProbe
{
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
    static extern int CM_Get_Device_Interface_List_Size(out uint len, ref Guid g, string deviceId, uint flags);
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
    static extern int CM_Get_Device_Interface_List(ref Guid g, string deviceId, char[] buf, uint len, uint flags);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
    [DllImport("winusb.dll", SetLastError = true)] static extern bool WinUsb_Initialize(SafeFileHandle dev, out IntPtr h);
    [DllImport("winusb.dll", SetLastError = true)] static extern bool WinUsb_Free(IntPtr h);
    [DllImport("winusb.dll", SetLastError = true)] static extern bool WinUsb_SetPipePolicy(IntPtr h, byte pipe, uint policy, uint len, ref uint value);
    [DllImport("winusb.dll", SetLastError = true)] static extern bool WinUsb_WritePipe(IntPtr h, byte pipe, byte[] buf, uint len, out uint done, IntPtr ov);
    [DllImport("winusb.dll", SetLastError = true)] static extern bool WinUsb_ReadPipe(IntPtr h, byte pipe, byte[] buf, uint len, out uint done, IntPtr ov);

    /// Path of the present (enabled) device interface of class `guid` on `instanceId`, or null.
    public static string InterfacePath(string guid, string instanceId)
    {
        Guid g = new Guid(guid); uint len;
        if (CM_Get_Device_Interface_List_Size(out len, ref g, instanceId, 0) != 0 || len < 2) return null;
        char[] buf = new char[len];
        if (CM_Get_Device_Interface_List(ref g, instanceId, buf, len, 0) != 0) return null;
        string s = new string(buf); int z = s.IndexOf('\0');
        return z > 0 ? s.Substring(0, z) : null;
    }

    /// Sends STLINK_GET_VERSION (0xF1) and decodes the 6-byte answer.
    public static string GetVersion(string path)
    {
        using (SafeFileHandle f = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero))
        {
            if (f.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), "open");
            IntPtr h;
            if (!WinUsb_Initialize(f, out h)) throw new Win32Exception(Marshal.GetLastWin32Error(), "WinUsb_Initialize");
            try
            {
                uint ms = 1000, n;
                WinUsb_SetPipePolicy(h, 0x01, 3, 4, ref ms); WinUsb_SetPipePolicy(h, 0x81, 3, 4, ref ms);
                byte[] cmd = new byte[16]; cmd[0] = 0xF1;
                if (!WinUsb_WritePipe(h, 0x01, cmd, 16, out n, IntPtr.Zero)) throw new Win32Exception(Marshal.GetLastWin32Error(), "write");
                byte[] r = new byte[64];
                if (!WinUsb_ReadPipe(h, 0x81, r, 64, out n, IntPtr.Zero)) throw new Win32Exception(Marshal.GetLastWin32Error(), "read");
                if (n < 6) throw new InvalidOperationException("short answer (" + n + " bytes)");
                int v = (r[0] << 8) | r[1];
                return string.Format("ST-LINK V{0} J{1} M{2}, USB {3:X4}:{4:X4}", (v >> 12) & 0xF, (v >> 6) & 0x3F, v & 0x3F, r[2] | (r[3] << 8), r[4] | (r[5] << 8));
            }
            finally { WinUsb_Free(h); }
        }
    }
}
'@

$all = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
    Where-Object { $_.InstanceId -like 'USB\VID_0483&PID_37*' })
if (-not $all.Count) {
    Write-Host 'No ST-LINK is connected (in Parallels: Devices > USB > connect it to Windows).'
    exit 1
}

$targets = @{}
Get-StLinkTargets | ForEach-Object { $targets[$_.InstanceId] = $_ }
$good = 0; $bad = 0

foreach ($d in $all) {
    $prop = { param($k) (Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName $k -ErrorAction SilentlyContinue).Data }
    $service = & $prop 'DEVPKEY_Device_Service'
    $inf     = & $prop 'DEVPKEY_Device_DriverInfPath'
    $prob    = & $prop 'DEVPKEY_Device_ProblemCode'

    Write-Host ''
    Write-Host "$($d.FriendlyName)"
    Write-Host "  Instance : $($d.InstanceId)"
    Write-Host "  Status   : $($d.Status) (problem code $prob)"
    Write-Host "  Driver   : $service ($inf)"

    $t = $targets[$d.InstanceId]
    if (-not $t) { continue }   # composite parent, VCP, mass storage: nothing to check

    $reg   = "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
    $guids = @((Get-ItemProperty -Path $reg -Name DeviceInterfaceGUIDs -ErrorAction SilentlyContinue).DeviceInterfaceGUIDs | Where-Object { $_ })
    Write-Host "  GUIDs    : $($guids -join ', ')"

    # What the ST tools actually do: find the interface by GUID, open it through WinUSB.
    $path = [StLinkProbe]::InterfacePath($t.Guid, $d.InstanceId)
    $ready = ($service -eq 'WinUSB' -and $d.Status -eq 'OK' -and $guids -contains $t.Guid -and $path)
    if ($ready) {
        Write-Host "  Result   : OK - $($t.Kind) interface is visible to the ST tools" -ForegroundColor Green
        $good++
        if ($t.Kind -eq 'debug') {
            # End-to-end check: ask the probe for its version over the bulk endpoints.
            try { Write-Host "  Probe    : $([StLinkProbe]::GetVersion($path))" -ForegroundColor Green }
            catch { Write-Host "  Probe    : no answer ($($_.Exception.InnerException.Message)) - normal if another tool has it open" -ForegroundColor Yellow }
        }
    } else {
        Write-Host "  Result   : NOT READY (WinUSB=$($service -eq 'WinUSB'), GUID=$($guids -contains $t.Guid), interface present=$([bool]$path))" -ForegroundColor Yellow
        $bad++
    }
}

Write-Host ''
if ($good -and -not $bad) { Write-Host "PASS: $good interface(s) ready." -ForegroundColor Green; exit 0 }
Write-Host "FAIL: $good ready, $bad not ready. Run Bind-StLink.ps1 as Administrator." -ForegroundColor Red
exit 1
