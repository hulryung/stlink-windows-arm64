# 사용 설명서

[English](USAGE.md) | **한국어**

Windows on ARM64(Snapdragon PC, Apple Silicon Mac의 Parallels/VMware VM 등)에서
ST-LINK를 인식시키는 절차다.

## 1. 준비

- Windows 11 ARM64
- 관리자 권한
- ST-LINK 프로브 또는 ST-LINK가 내장된 NUCLEO/DISCOVERY 보드

[이 저장소](https://github.com/hulryung/stlink-windows-arm64)를 아무 폴더에나 받는다. 예: `C:\stlink-windows-arm64`

```powershell
git clone https://github.com/hulryung/stlink-windows-arm64.git C:\stlink-windows-arm64
```

또는 [최신 릴리스](https://github.com/hulryung/stlink-windows-arm64/releases/latest)의 ZIP을 받아 푼다.

가상 머신이라면 ST-LINK를 Windows 쪽에 연결한다.
Parallels에서는 메뉴 **Devices > USB & Bluetooth**에서 장치를 선택한다.

이 시점에 장치 관리자를 열면 디버그 인터페이스가 "Other devices" 아래에 경고 표시로 보인다.

<img src="docs/images/01-device-manager-before.png" width="480" alt="바인딩 전 장치 관리자">


## 2. 바인딩

가장 간단한 방법은 **`Bind-StLink.cmd`**를 더블클릭하고 관리자 권한 요청을 수락하는 것이다.
이 단계와 다음 단계를 차례로 실행하므로 바로 4번으로 가면 된다.

직접 실행하려면 **시작 > "PowerShell" 검색 > 관리자 권한으로 실행** 후:

```powershell
cd C:\stlink-windows-arm64
powershell -ExecutionPolicy Bypass -File .\Bind-StLink.ps1
```

정상 출력:

```text
BOUND    debug  USB\VID_0483&PID_3752&MI_00\7&266D54E&0&0000

1 bound, 0 already correct, 0 failed.
```

| 출력 | 의미 |
|---|---|
| `BOUND` | 이번 실행에서 WinUSB에 연결하고 GUID를 등록했다 |
| `OK` | 이미 올바르게 되어 있어 건드리지 않았다 |
| `FAILED` | 실패. 뒤에 Windows 오류 메시지가 붙는다 |
| `No ST-LINK ... is connected.` | Windows가 ST-LINK를 보지 못한다. 케이블과 VM의 USB 연결을 확인한다 |

여러 번 실행해도 안전하다.

실행 후 장치 관리자에서는 같은 장치가 "Universal Serial Bus devices" 아래로 옮겨 간다.

<img src="docs/images/03-device-manager-after.png" width="480" alt="바인딩 후 장치 관리자">


## 3. 확인

```powershell
powershell -ExecutionPolicy Bypass -File .\Verify.ps1
```

정상 출력의 마지막 부분:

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

2번과 3번을 이어서 실행한 실제 화면:

![Bind-StLink.ps1과 Verify.ps1 실행 결과](docs/images/02-bind-and-verify.png)


`Probe` 줄은 스크립트가 WinUSB로 프로브에 버전을 물어 받은 답이다. 이 줄이 나오면
Windows에서 프로브까지 USB 통신이 된다는 뜻이다. STM32CubeProgrammer 등 다른 프로그램이
프로브를 열고 있으면 `no answer`가 나오는데, 이 경우는 정상이다.

## 4. STM32CubeProgrammer에서 접속

STM32CubeProgrammer를 열면 오른쪽 **ST-LINK configuration**의 Serial number에 프로브가
나타난다. **Connect**를 누르면 타깃 정보가 채워지고 플래시 내용이 표시된다.

![STM32CubeProgrammer 접속 화면](docs/images/04-cubeprogrammer-connected.png)

- Serial number가 비어 있으면 옆의 새로 고침 버튼을 누른다.
- `Error: Unable to get core ID`는 프로브는 정상인데 타깃 MCU와 SWD 통신이 안 된다는
  뜻이다. 타깃 보드의 전원과 SWDIO/SWCLK/GND 배선을 확인한다.

## 5. 새 프로브 자동 바인딩 (선택)

바인딩은 프로브마다(시리얼 번호 기준) 저장된다. 한 번 바인딩한 프로브는 다시 꽂아도
유지되지만, 처음 꽂는 프로브는 2번을 다시 해야 한다. 이를 자동으로 하려면:

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1
```

- 스크립트가 `C:\Program Files\stlink-arm64-bind`에 복사된다.
- 예약 작업 **ST-LINK ARM64 auto-bind**가 등록된다. Windows가 새 장치를 구성할 때마다
  SYSTEM 권한으로 `Bind-StLink.ps1`을 실행한다. ST-LINK가 아니면 아무 일도 하지 않고 끝난다.
- 마지막 실행 결과는 `C:\Program Files\stlink-arm64-bind\last-run.log`에 남는다.

새 프로브를 꽂으면 2~3초 뒤에 바인딩된다.

## 6. 되돌리기

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1 -Remove
powershell -ExecutionPolicy Bypass -File .\Unbind-StLink.ps1
```

첫 줄은 예약 작업과 복사된 스크립트를 지운다. 둘째 줄은 연결된 ST-LINK의 장치 노드를
지워 드라이버가 없는 원래 상태로 돌린다. 자동 바인딩 작업이 등록된 상태에서 둘째 줄만
실행하면 바로 다시 바인딩된다.

이 스크립트들은 그 밖에 시스템에 남기는 것이 없다. 인증서나 드라이버 패키지를 설치하지
않는다.

## 7. 문제 해결

**`Run this script from an elevated (Administrator) PowerShell.`**
관리자 권한으로 연 PowerShell이 아니다.

**`This is for Windows on ARM64 only`**
x86/x64 Windows다. ST의 공식 드라이버(STSW-LINK009)를 쓰면 된다.

**`... is bound to 'xxx', not touching it.`**
인터페이스가 이미 다른 드라이버(libusb-win32, libusbK 등)에 묶여 있다. 장치 관리자에서
해당 장치를 "디바이스 제거"(드라이버 삭제 체크)한 뒤 다시 꽂고 2번을 실행한다.

**`Verify.ps1`은 PASS인데 STM32CubeProgrammer에서 안 보인다**
ST-LINK 목록의 새로 고침 버튼을 누른다. 그래도 안 되면 프로그램을 다시 시작한다.

**STM32CubeIDE에서 "No ST-LINK detected!"**
CubeIDE가 디버그 직전에 하는 펌웨어 검증이 다른 경로로 장치를 찾기 때문이며, 드라이버
바인딩과는 별개의 문제다. 이 저장소로는 해결되지 않는다.
[karlyamashita의 저장소](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB)에
CubeIDE용 패치가 있다.

**Virtual COM Port가 "USB Serial Device"로 보인다**
정상이다. Windows 기본 `usbser` 드라이버가 맡고 있고 그대로 쓰면 된다. 이 인터페이스를
WinUSB로 바꾸면 COM 포트가 사라진다.
