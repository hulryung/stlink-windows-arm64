# stlink-windows-arm64

Windows on ARM64에서 ST-LINK를 쓰기 위한 바인딩 스크립트 (비공식).

ST의 드라이버 패키지(STSW-LINK009)는 x86/amd64용 INF만 있어서 ARM64에서 설치되지
않는다. 그 INF가 하는 일은 두 가지뿐이다.

1. ST-LINK 디버그 인터페이스를 Windows 기본 `winusb.sys`에 연결
2. ST 툴이 장치를 찾을 때 쓰는 디바이스 인터페이스 GUID 등록

이 저장소의 스크립트는 같은 일을 Microsoft 서명이 있는 기본 `winusb.inf`만으로 한다.
인증서나 드라이버 패키지를 설치하지 않고, Secure Boot를 끄거나 테스트 모드를 켤 필요도 없다.

WinUSB와 GUID를 조합하는 방법 자체는
[karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB](https://github.com/karlyamashita/ST-LINK-V2-on-Windows-11-ARM64-using-WinUSB)에서
먼저 정리한 것이다. 여기서는 장치 관리자에서 손으로 하던 드라이버 변경까지 스크립트로
처리하고, 새 프로브 자동 적용과 통신 확인을 더했다.

## 왜 INF 패키지가 아닌가

ARM64용 INF를 직접 만들어 자체 서명으로 설치하는 방법을 먼저 시도했지만,
Windows ARM64는 Secure Boot 상태에서 자체 서명 드라이버 패키지를 거부한다
(`0x800B0109`, "Driver package catalog file certificate does not belong to Trusted
Root Certificates, and Code Integrity is enforced"). x64와 달리 인증서를 Root와
TrustedPublisher에 넣어도 통과하지 않는다. 그 INF와 설치 스크립트는 `inf-package/`에
참고용으로 남겨 두었고, 테스트 서명 모드에서만 쓸 수 있다.

## 사용

자세한 절차와 문제 해결은 [사용 설명서](USAGE.md)에 있다. 관리자 PowerShell에서:

```powershell
powershell -ExecutionPolicy Bypass -File .\Bind-StLink.ps1        # 연결된 ST-LINK 바인딩
powershell -ExecutionPolicy Bypass -File .\Verify.ps1             # 상태 확인 + 프로브 버전 질의
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1  # 새 프로브 자동 바인딩 작업 등록
```

되돌리기:

```powershell
powershell -ExecutionPolicy Bypass -File .\Register-AutoBind.ps1 -Remove
powershell -ExecutionPolicy Bypass -File .\Unbind-StLink.ps1
```

## 파일

| 파일 | 내용 |
|---|---|
| `Bind-StLink.ps1` | 디버그/로더/브리지 인터페이스에 GUID를 쓰고 기본 WinUSB 드라이버를 강제 설치 |
| `Verify.ps1` | 드라이버, GUID, 인터페이스 등록을 확인하고 WinUSB로 `GET_VERSION`을 보내 응답을 출력 |
| `Register-AutoBind.ps1` | 새 장치가 구성될 때(Kernel-PnP 이벤트 400) `Bind-StLink.ps1`을 SYSTEM으로 실행하는 예약 작업 |
| `Unbind-StLink.ps1` | 장치 노드를 지워 드라이버 없는 원래 상태로 되돌림 |
| `Common.ps1` | 하드웨어 ID 표와 GUID (STSW-LINK009 v2.02의 INF에서 옮김) |
| `inf-package/` | 자체 서명 INF 방식. ARM64 Secure Boot에서는 설치되지 않음 |

## 동작 방식과 한계

- 바인딩은 장치 인스턴스(시리얼 번호, 시리얼이 없으면 USB 포트)마다 저장된다.
  한 번 바인딩한 프로브는 다시 꽂아도 유지된다. 처음 꽂는 프로브는 스크립트를
  다시 돌리거나 자동 바인딩 작업을 등록해 두면 된다.
- Virtual COM Port와 Mass Storage 인터페이스는 건드리지 않는다. 기본 `usbser`,
  `USBSTOR` 드라이버가 그대로 맡는다.
- 다른 드라이버(예: libusb 계열)에 이미 묶인 인터페이스는 경고만 내고 바꾸지 않는다.
- STM32CubeIDE의 "No ST-LINK detected" 사전 검증 문제는 드라이버와 별개라서 이것만으로
  해결되지 않을 수 있다.

## 검증한 환경

Parallels의 Windows 11 ARM64 (빌드 26300, Secure Boot 켜짐)에서 `0483:3752`
(ST-LINK/V2-1 호환 펌웨어) 프로브로 확인했다.

- 바인딩, 재연결 후 유지, 새 장치 노드 자동 바인딩
- `Verify.ps1`의 WinUSB 버전 질의 응답
- STM32CubeProgrammer v2.24.0이 프로브를 찾고 시리얼 번호, 펌웨어 버전(V2J48M35),
  타깃 전압을 읽음 (`STM32_Programmer_CLI -l stlink`)
- SWD로 타깃(STM32G47x, Device ID 0x469)에 접속해 플래시 메모리를 읽음
  (`STM32_Programmer_CLI -c port=SWD -r32 0x08000000 0x40`)

플래시 쓰기, 디버깅, ST 정품 프로브, V3, 펌웨어 업데이트 모드, 브리지 인터페이스는
확인하지 않았다.
