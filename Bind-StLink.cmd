@echo off
rem Double-click launcher: asks for Administrator rights, then binds and verifies.
setlocal
title ST-LINK on Windows ARM64

net session >nul 2>&1
if errorlevel 1 (
    echo Requesting Administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"
echo.
echo === Binding ST-LINK to WinUSB ===
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Bind-StLink.ps1"
echo.
echo === Verifying ===
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Verify.ps1"
set RC=%ERRORLEVEL%
echo.
if "%RC%"=="0" (
    echo Done. You can now open STM32CubeProgrammer and press Connect.
) else (
    echo Not ready. Check that the ST-LINK is plugged in and attached to Windows, then run this again.
)
if /i not "%~1"=="/nopause" pause
exit /b %RC%
