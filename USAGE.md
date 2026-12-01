# Usage guide

**English** | [한국어](USAGE.ko.md)

How to get an ST-LINK recognized on Windows on ARM64 (Snapdragon PCs, Parallels or
VMware VMs on Apple Silicon Macs, and so on).

## 1. Prerequisites

- Windows 11 ARM64
- Administrator rights
- An ST-LINK probe, or a NUCLEO/DISCOVERY board with ST-LINK on board

Get [the repository](https://github.com/hulryung/stlink-windows-arm64) into any folder,
for example `C:\stlink-windows-arm64`:

```powershell
git clone https://github.com/hulryung/stlink-windows-arm64.git C:\stlink-windows-arm64
```

Or download the ZIP from the [latest release](https://github.com/hulryung/stlink-windows-arm64/releases/latest)
and extract it.

In a virtual machine, attach the ST-LINK to Windows. In Parallels, pick the device under
**Devices > USB & Bluetooth**.

At this point Device Manager shows the debug interface under "Other devices" with a
warning icon.

<img src="docs/images/01-device-manager-before.png" width="480" alt="Device Manager before binding">

## 2. Bind

The quick way is to double-click **`Bind-StLink.cmd`** and accept the Administrator
prompt. It runs this step and the next one, and you can skip to step 4.

To run it yourself, open **Start > search "PowerShell" > Run as administrator**, then:

```powershell
cd C:\stlink-windows-arm64
powershell -ExecutionPolicy Bypass -File .\Bind-StLink.ps1
```

Expected output:

```text
BOUND    debug  USB\VID_0483&PID_3752&MI_00\7&266D54E&0&0000

1 bound, 0 already correct, 0 failed.
```

| Output | Meaning |
|---|---|
| `BOUND` | This run bound the interface to WinUSB and registered the GUID |
| `OK` | Already correct, nothing was changed |
| `FAILED` | It failed. The Windows error message follows |
| `No ST-LINK ... is connected.` | Windows does not see an ST-LINK. Check the cable and the VM's USB connection |

Running it more than once is safe.

Afterwards the same device appears under "Universal Serial Bus devices" in Device Manager.

<img src="docs/images/03-device-manager-after.png" width="480" alt="Device Manager after binding">

## 3. Verify

```powershell
powershell -ExecutionPolicy Bypass -File .\Verify.ps1
```

The last part of a good result:

```text
ST-Link Debug
  Instance : USB\VID_0483&PID_3752&MI_00\7&266D54E&0&0000
  Status   : OK (problem code 0)
  Driver   : WINUSB (winusb.inf)
  GUIDs    : {DBCE1CD9-A320-4B51-A365-A0C3F3C5FB29}
  Result   : OK - debug interface is visible to the ST tools
  Probe    : ST-LINK V2 J48 M35, USB 0483:3752

PASS: 1 interface(s) ready.
```

Steps 2 and 3 run one after the other:

![Output of Bind-StLink.ps1 and Verify.ps1](docs/images/02-bind-and-verify.png)

The `Probe` line is the answer the script got when it asked the probe for its version
over WinUSB. If it is there, USB communication from Windows to the probe works. If
another program such as STM32CubeProgrammer has the probe open you get `no answer`
instead, which is normal.

## 4. Connect from STM32CubeProgrammer

Open STM32CubeProgrammer. The probe shows up in the Serial number field of
**ST-LINK configuration** on the right. Press **Connect** and the target information and
flash contents appear.

![STM32CubeProgrammer connected](docs/images/04-cubeprogrammer-connected.png)

- If Serial number is empty, press the refresh button next to it.
- `Error: Unable to get core ID` means the probe is fine but SWD communication with the
  target MCU is not. Check the target's power and the SWDIO/SWCLK/GND wiring.

## 5. Auto-bind new probes (optional)

The binding is stored per probe, by serial number. A probe you have bound once stays
bound when you replug it, but a probe that has never been connected needs step 2 again.
To automate that:

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1
```

- The scripts are copied to `C:\Program Files\stlink-arm64-bind`.
- A scheduled task named **ST-LINK ARM64 auto-bind** is registered. It runs
  `Bind-StLink.ps1` as SYSTEM each time Windows configures a new device, and exits
  without doing anything when the device is not an ST-LINK.
- The output of the last run is kept in `C:\Program Files\stlink-arm64-bind\last-run.log`.

A new probe is bound two to three seconds after you plug it in.

## 6. Undo

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1 -Remove
powershell -ExecutionPolicy Bypass -File .\Unbind-StLink.ps1
```

The first line removes the scheduled task and the copied scripts. The second removes the
device node of each connected ST-LINK, which returns it to the original driverless state.
If you run only the second line while the auto-bind task is registered, the probe is
bound again right away.

The scripts leave nothing else on the system. They install no certificate and no driver
package.

## 7. Troubleshooting

**`Run this script from an elevated (Administrator) PowerShell.`**
The PowerShell window was not opened as administrator.

**`This is for Windows on ARM64 only`**
This is x86/x64 Windows. Use ST's official driver
([STSW-LINK009](https://www.st.com/en/development-tools/stsw-link009.html)) instead.

**`... is bound to 'xxx', not touching it.`**
The interface is already bound to another driver (libusb-win32, libusbK, and so on). In
Device Manager choose "Uninstall device" for it (tick the option to delete the driver),
replug the probe, and run step 2.

**`Verify.ps1` passes but STM32CubeProgrammer does not show the probe**
Press the refresh button next to the ST-LINK list. If that does not help, restart the
program.

**STM32CubeIDE says "No ST-LINK detected!"**
CubeIDE runs a firmware check before debugging that looks for the probe through a
different path. It is unrelated to the driver binding and this repository does not fix it.
[karlyamashita's repository](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB)
has a patch for CubeIDE.

**The Virtual COM Port shows as "USB Serial Device"**
That is expected. The inbox `usbser` driver handles it and it works as is. Switching this
interface to WinUSB would make the COM port disappear.
