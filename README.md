# stlink-windows-arm64

**English** | [한국어](README.ko.md)

Unofficial PowerShell scripts that make ST-LINK work on Windows on ARM64.

On a Snapdragon PC or a Windows VM on an Apple Silicon Mac, ST's driver does not install
and the ST-LINK stays in a "no driver" state. Run one script from this repository and
STM32CubeProgrammer sees the probe and the target.

![STM32CubeProgrammer connected to a target through ST-LINK on Windows ARM64](docs/images/04-cubeprogrammer-connected.png)

- Installs no certificate and no driver package. It uses only the Microsoft-signed `winusb.inf` that ships with Windows.
- No need to turn off Secure Boot or enable test mode.
- No manual driver change in Device Manager.

## Quick start

1. Get the repository into any folder, for example `C:\stlink-windows-arm64`:

   ```powershell
   git clone https://github.com/hulryung/stlink-windows-arm64.git C:\stlink-windows-arm64
   ```

   Or download the ZIP from the [latest release](https://github.com/hulryung/stlink-windows-arm64/releases/latest) and extract it.

2. Plug in the ST-LINK. In a VM, attach the USB device to Windows.
3. Double-click **`Bind-StLink.cmd`** and accept the Administrator prompt. It binds the
   probe and then verifies it.

   Or run the two steps yourself from an **elevated (Administrator)** PowerShell:

   ```powershell
   cd C:\stlink-windows-arm64
   powershell -ExecutionPolicy Bypass -File .\Bind-StLink.ps1
   powershell -ExecutionPolicy Bypass -File .\Verify.ps1
   ```

![Output of Bind-StLink.ps1 and Verify.ps1](docs/images/02-bind-and-verify.png)

`BOUND` means the interface was bound. The `Probe` line is the probe's own answer to a
version query that the script sends over WinUSB. Once you see `PASS`, open
STM32CubeProgrammer and press Connect.

The [usage guide](USAGE.md) covers each step, what the output means, and troubleshooting.

## Before and after

Device Manager shows the difference. Before, the debug interface sits under
"Other devices" with a warning icon. After, it moves under "Universal Serial Bus devices".

| Before | After |
|---|---|
| ![Device Manager before binding: ST-Link Debug with a warning under Other devices](docs/images/01-device-manager-before.png) | ![Device Manager after binding: ST-Link Debug under Universal Serial Bus devices](docs/images/03-device-manager-after.png) |

The Virtual COM Port stays under "Ports (COM & LPT)". The scripts do not touch it.

## Auto-bind new probes

Windows stores the binding per probe (by serial number). A probe you have bound once is
recognized again after you unplug and replug it. To also handle probes that have never
been connected before, run this once:

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1
```

It registers a scheduled task that runs `Bind-StLink.ps1` whenever Windows configures a
new device. A new probe is bound two to three seconds after you plug it in.

## Undo

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1 -Remove
powershell -ExecutionPolicy Bypass -File .\Unbind-StLink.ps1
```

## Tested environment

Windows 11 ARM64 (build 26300, Secure Boot on) in Parallels, with a `0483:3752` probe
(ST-LINK/V2-1 compatible firmware).

- Binding, persistence across USB reconnect, automatic binding of a fresh device node
- The WinUSB version query in `Verify.ps1`
- STM32CubeProgrammer v2.24.0 finds the probe and reads its serial number, firmware
  version (V2J48M35), and target voltage
- Connecting to a target (STM32G47x, Device ID 0x469) over SWD and reading flash memory,
  from both the GUI and the CLI

CLI output:

```text
> STM32_Programmer_CLI.exe -c port=SWD -r32 0x08000000 0x40

ST-LINK SN  : 0663FF545685755067043931
ST-LINK FW  : V2J48M35
Voltage     : 3.01V
SWD freq    : 4000 KHz
Connect mode: Normal
Reset mode  : Software reset
Device ID   : 0x469
Device name : STM32G47x/G48x/G414
NVM size    : 512 KBytes
Device CPU  : Cortex-M4

0x08000000 : 20018000 08000641 080006C9 080006C9
0x08000010 : 080006C9 080006C9 080006C9 00000000
```

Not tested: flash programming, debugging, genuine ST probes, STLINK-V3, firmware-update
mode, and the bridge interface. Every hardware ID from ST's INF files is included.

## How it works

ST's driver package (STSW-LINK009) only has INF files for x86 and amd64, so it does not
install on ARM64. Those INF files do just two things:

1. bind the ST-LINK debug interface to the inbox `winusb.sys`
2. register the device interface GUID that the ST tools search for,
   `{DBCE1CD9-A320-4B51-A365-A0C3F3C5FB29}`

`Bind-StLink.ps1` does the same directly. It writes the GUID to the device's
`Device Parameters` registry key and uses SetupAPI to install the "WinUsb Device" entry
of the inbox `winusb.inf` on that device. This is what Device Manager does under
"Update driver > Let me pick from a list > WinUsb Device".

The WinUSB + GUID combination was first documented in
[karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB).
This repository scripts the manual Device Manager step as well, and adds automatic
binding of new probes and an end-to-end communication check.

### Why not an INF package

The first attempt was an ARM64 INF installed with a self-signed certificate. Windows on
ARM64 rejects self-signed driver packages while Secure Boot is on (`0x800B0109`, "Driver
package catalog file certificate does not belong to Trusted Root Certificates, and Code
Integrity is enforced"). Unlike x64, adding the certificate to Root and TrustedPublisher
does not help. The INF and its install scripts are kept in `inf-package/` for reference
and only work in test-signing mode.

## Files

| File | Purpose |
|---|---|
| `Bind-StLink.cmd` | Double-click launcher: elevates, then runs `Bind-StLink.ps1` and `Verify.ps1` |
| `Bind-StLink.ps1` | Writes the GUID and installs the inbox WinUSB driver on debug, loader, and bridge interfaces |
| `Verify.ps1` | Checks driver, GUID, and interface registration, then sends `GET_VERSION` over WinUSB and prints the answer |
| `Register-AutoBind.ps1` | Scheduled task that runs `Bind-StLink.ps1` as SYSTEM when a new device is configured (Kernel-PnP event 400) |
| `Unbind-StLink.ps1` | Removes the device node so the interface returns to its driverless state |
| `Common.ps1` | Hardware ID table and GUIDs (taken from the STSW-LINK009 v2.02 INF files) |
| `inf-package/` | The self-signed INF approach. Does not install on ARM64 with Secure Boot |

## Limitations

- Virtual COM Port and Mass Storage interfaces are left alone. The inbox `usbser` and
  `USBSTOR` drivers keep handling them.
- An interface already bound to another driver (for example a libusb one) is reported
  and not changed.
- The STM32CubeIDE "No ST-LINK detected" preflight failure is a separate problem and may
  remain. The karlyamashita repository linked above has a CubeIDE patch.
- Not provided or supported by STMicroelectronics.

## License

[MIT](LICENSE)

## References

- [karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB): the original write-up of the WinUSB + device interface GUID workaround, and a CubeIDE patch.
- [STSW-LINK009](https://www.st.com/en/development-tools/stsw-link009.html): ST's official ST-LINK driver package. The hardware IDs and GUIDs here come from its INF files (v2.02).
- [STM32CubeProgrammer](https://www.st.com/en/development-tools/stm32cubeprog.html): the tool used for verification.
- [WinUSB (Winusb.sys) installation for developers](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/winusb-installation): Microsoft's documentation on binding a device to WinUSB and on `DeviceInterfaceGUIDs`.
- [Automatic installation of WinUSB](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/automatic-installation-of-winusb): how the inbox `winusb.inf` is matched.
- [Windows 11 ARM64 driver install signature validation (Microsoft Q&A)](https://learn.microsoft.com/en-us/answers/questions/650810/windows-11-arm64-driver-install-signature-validati): the same "Code Integrity is enforced" rejection of a self-signed package.
- [Windows 11 on ARM64 Driver Signing Requirement (OSR)](https://community.osr.com/t/windows-11-on-arm64-driver-signing-requirement/58496): discussion of why self-signed packages are refused on ARM64.
- [libwdi](https://github.com/pbatard/libwdi): the library behind Zadig. Its self-signed approach is what `inf-package/` reproduces.
- [ST-LINK / STM32CubeProgrammer support on Windows ARM64 (ST Community)](https://community.st.com/s/question/0D53W000011vaXZSAY/stlink-stcubeprogrammer-support-on-windows-arm64)
