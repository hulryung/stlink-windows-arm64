# stlink-windows-arm64

[English](README.md) | **한국어**

Windows on ARM64에서 ST-LINK를 쓰기 위한 바인딩 스크립트 (비공식).

Snapdragon PC나 Apple Silicon Mac의 Windows VM에서는 ST의 드라이버가 설치되지 않아
ST-LINK가 "드라이버 없음" 상태로 남는다. 이 저장소의 PowerShell 스크립트를 한 번
실행하면 STM32CubeProgrammer에서 프로브와 타깃이 잡힌다.

![STM32CubeProgrammer가 Windows ARM64에서 ST-LINK로 타깃에 접속한 화면](docs/images/04-cubeprogrammer-connected.png)

- 인증서나 드라이버 패키지를 설치하지 않는다. Windows에 들어 있는 Microsoft 서명 `winusb.inf`만 쓴다.
- Secure Boot를 끄거나 테스트 모드를 켤 필요가 없다.
- 장치 관리자에서 손으로 드라이버를 바꾸는 단계가 없다.

## 빠른 시작

1. 이 저장소를 아무 폴더에나 받는다. 예: `C:\stlink-windows-arm64`

   ```powershell
   git clone https://github.com/hulryung/stlink-windows-arm64.git C:\stlink-windows-arm64
   ```

   또는 [최신 릴리스](https://github.com/hulryung/stlink-windows-arm64/releases/latest)의 ZIP을 받아 푼다.

2. ST-LINK를 꽂는다. VM이라면 Windows 쪽에 USB를 연결한다.
3. **`Bind-StLink.cmd`**를 더블클릭하고 관리자 권한 요청을 수락한다. 바인딩과 확인을 차례로 실행한다.

   직접 실행하려면 **관리자 권한** PowerShell에서:

```powershell
cd C:\stlink-windows-arm64
powershell -ExecutionPolicy Bypass -File .\Bind-StLink.ps1
powershell -ExecutionPolicy Bypass -File .\Verify.ps1
```

![Bind-StLink.ps1과 Verify.ps1 실행 결과](docs/images/02-bind-and-verify.png)

`BOUND`는 바인딩이 됐다는 뜻이고, `Probe` 줄은 스크립트가 WinUSB로 프로브에 직접 버전을
물어 받은 답이다. `PASS`가 나오면 STM32CubeProgrammer를 열어 Connect를 누르면 된다.

단계별 설명, 출력의 의미, 문제 해결은 [사용 설명서](USAGE.ko.md)에 있다.

## 실행 전과 후

장치 관리자에서 보면 차이가 분명하다. 실행 전에는 디버그 인터페이스가 "Other devices"
아래에 경고 표시로 있고, 실행 후에는 "Universal Serial Bus devices" 아래로 옮겨 간다.

| 실행 전 | 실행 후 |
|---|---|
| ![바인딩 전 장치 관리자: Other devices 아래 경고 표시된 ST-Link Debug](docs/images/01-device-manager-before.png) | ![바인딩 후 장치 관리자: Universal Serial Bus devices 아래 ST-Link Debug](docs/images/03-device-manager-after.png) |

Virtual COM Port는 "Ports (COM & LPT)" 아래에 그대로 있다. 이 스크립트는 건드리지 않는다.

## 새 프로브 자동 바인딩

바인딩은 프로브마다(시리얼 번호 기준) Windows에 저장된다. 한 번 바인딩한 프로브는 뺐다
다시 꽂아도 그대로 인식된다. 처음 꽂는 프로브까지 자동으로 처리하려면 한 번만 실행한다.

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1
```

Windows가 새 장치를 구성할 때마다 `Bind-StLink.ps1`을 실행하는 예약 작업이 등록된다.
새 프로브를 꽂으면 2~3초 뒤에 바인딩된다.

## 되돌리기

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1 -Remove
powershell -ExecutionPolicy Bypass -File .\Unbind-StLink.ps1
```

## 검증한 환경

Parallels의 Windows 11 ARM64 (빌드 26300, Secure Boot 켜짐)에서 `0483:3752`
(ST-LINK/V2-1 호환 펌웨어) 프로브로 확인했다.

- 바인딩, USB 재연결 후 유지, 새 장치 노드 자동 바인딩
- `Verify.ps1`의 WinUSB 버전 질의 응답
- STM32CubeProgrammer v2.24.0이 프로브를 찾고 시리얼 번호, 펌웨어 버전(V2J48M35),
  타깃 전압을 읽음
- SWD로 타깃(STM32G47x, Device ID 0x469)에 접속해 플래시 메모리를 읽음 (GUI와 CLI 모두)

CLI 출력:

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

플래시 쓰기, 디버깅, ST 정품 프로브, V3, 펌웨어 업데이트 모드, 브리지 인터페이스는
확인하지 않았다. 하드웨어 ID는 ST의 INF에 있는 것을 모두 넣어 두었다.

## 동작 원리

ST의 드라이버 패키지(STSW-LINK009)는 x86/amd64용 INF만 있어서 ARM64에서 설치되지
않는다. 그런데 그 INF가 하는 일은 두 가지뿐이다.

1. ST-LINK 디버그 인터페이스를 Windows 기본 `winusb.sys`에 연결
2. ST 툴이 장치를 찾을 때 쓰는 디바이스 인터페이스 GUID
   `{DBCE1CD9-A320-4B51-A365-A0C3F3C5FB29}` 등록

`Bind-StLink.ps1`은 같은 일을 직접 한다. 장치의 `Device Parameters` 레지스트리 키에
GUID를 쓰고, SetupAPI로 기본 `winusb.inf`의 "WinUsb Device" 항목을 그 장치에 설치한다.
장치 관리자의 "드라이버 업데이트 > 목록에서 직접 선택 > WinUsb Device"와 같은 동작이다.

WinUSB와 GUID를 조합하는 방법 자체는
[karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB)에서
먼저 정리한 것이다. 여기서는 장치 관리자에서 손으로 하던 드라이버 변경까지 스크립트로
처리하고, 새 프로브 자동 적용과 통신 확인을 더했다.

### 왜 INF 패키지가 아닌가

ARM64용 INF를 직접 만들어 자체 서명으로 설치하는 방법을 먼저 시도했지만,
Windows ARM64는 Secure Boot 상태에서 자체 서명 드라이버 패키지를 거부한다
(`0x800B0109`, "Driver package catalog file certificate does not belong to Trusted
Root Certificates, and Code Integrity is enforced"). x64와 달리 인증서를 Root와
TrustedPublisher에 넣어도 통과하지 않는다. 그 INF와 설치 스크립트는 `inf-package/`에
참고용으로 남겨 두었고, 테스트 서명 모드에서만 쓸 수 있다.

## 파일

| 파일 | 내용 |
|---|---|
| `Bind-StLink.cmd` | 더블클릭 실행 파일. 관리자 권한을 얻은 뒤 `Bind-StLink.ps1`과 `Verify.ps1`을 실행 |
| `Bind-StLink.ps1` | 디버그/로더/브리지 인터페이스에 GUID를 쓰고 기본 WinUSB 드라이버를 설치 |
| `Verify.ps1` | 드라이버, GUID, 인터페이스 등록을 확인하고 WinUSB로 `GET_VERSION`을 보내 응답을 출력 |
| `Register-AutoBind.ps1` | 새 장치가 구성될 때(Kernel-PnP 이벤트 400) `Bind-StLink.ps1`을 SYSTEM으로 실행하는 예약 작업 |
| `Unbind-StLink.ps1` | 장치 노드를 지워 드라이버 없는 원래 상태로 되돌림 |
| `Common.ps1` | 하드웨어 ID 표와 GUID (STSW-LINK009 v2.02의 INF에서 옮김) |
| `inf-package/` | 자체 서명 INF 방식. ARM64 Secure Boot에서는 설치되지 않음 |

## 한계

- Virtual COM Port와 Mass Storage 인터페이스는 건드리지 않는다. 기본 `usbser`,
  `USBSTOR` 드라이버가 그대로 맡는다.
- 다른 드라이버(예: libusb 계열)에 이미 묶인 인터페이스는 경고만 내고 바꾸지 않는다.
- STM32CubeIDE의 "No ST-LINK detected" 사전 검증 문제는 드라이버와 별개라서 이것만으로
  해결되지 않을 수 있다. 위 karlyamashita 저장소에 CubeIDE용 패치가 있다.
- STMicroelectronics가 제공하거나 지원하는 것이 아니다.

## 라이선스

[MIT](LICENSE)

## 참고 자료

- [karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB): WinUSB + 디바이스 인터페이스 GUID 우회 방법을 처음 정리한 저장소. CubeIDE 패치 포함.
- [STSW-LINK009](https://www.st.com/en/development-tools/stsw-link009.html): ST 공식 ST-LINK 드라이버 패키지. 하드웨어 ID와 GUID를 이 패키지의 INF(v2.02)에서 가져왔다.
- [STM32CubeProgrammer](https://www.st.com/en/development-tools/stm32cubeprog.html): 검증에 쓴 툴.
- [WinUSB (Winusb.sys) installation for developers](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/winusb-installation): 장치를 WinUSB에 연결하는 방법과 `DeviceInterfaceGUIDs`에 대한 Microsoft 문서.
- [Automatic installation of WinUSB](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/automatic-installation-of-winusb): 기본 `winusb.inf`가 매칭되는 방식.
- [Windows 11 ARM64 driver install signature validation (Microsoft Q&A)](https://learn.microsoft.com/en-us/answers/questions/650810/windows-11-arm64-driver-install-signature-validati): 자체 서명 패키지가 같은 "Code Integrity is enforced" 오류로 거부된 사례.
- [Windows 11 on ARM64 Driver Signing Requirement (OSR)](https://community.osr.com/t/windows-11-on-arm64-driver-signing-requirement/58496): ARM64에서 자체 서명 패키지가 거부되는 이유에 대한 논의.
- [libwdi](https://github.com/pbatard/libwdi): Zadig의 기반 라이브러리. `inf-package/`가 재현한 자체 서명 방식의 원형.
- [ST-LINK / STM32CubeProgrammer support on Windows ARM64 (ST Community)](https://community.st.com/s/question/0D53W000011vaXZSAY/stlink-stcubeprogrammer-support-on-windows-arm64)
