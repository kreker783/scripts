@echo off
:: Check for admin rights; if not elevated, relaunch elevated (triggers UAC)
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Requesting administrator privileges...
    powershell -Command "Start-Process cmd -ArgumentList '/c \"\"%~f0\"\"' -Verb RunAs"
    exit /b
)

:: === Dodaj serwer plikow do strefy Local Intranet (zapobiega blokowaniu skryptu z UNC) ===
:: Wartosc 1 = Local Intranet. Wpis jest w HKLM, wiec dotyczy maszyny, nie tylko konta z UAC.
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\ZoneMap\Domains\gdafile01" /v file /t REG_DWORD /d 1 /f >nul 2>&1

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0create_adm_local.ps1"
pause