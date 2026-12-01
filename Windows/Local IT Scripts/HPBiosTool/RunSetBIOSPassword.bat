@echo off
setlocal

rem === Sciezka do skryptu PS1 wzgledem lokalizacji tego pliku .bat ===
rem Dzieki temu wystarczy, ze .bat lezy w tym samym folderze co SetBIOSPassword.ps1
rem (na sieciowym share) - nie trzeba nic wpisywac na twardo.
set "SCRIPT_DIR=%~dp0"
set "SCRIPT_PATH=%SCRIPT_DIR%SetBIOSPassword.ps1"

rem === Sprawdz czy uruchomiono jako Administrator, jesli nie - podnies uprawnienia (UAC) ===
net session >nul 2>&1
if %errorlevel% NEQ 0 (
    echo Wymagane uprawnienia administratora - podnoszenie uprawnien...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

rem === Dodaj serwer plikow do strefy Local Intranet (zapobiega blokowaniu skryptu z UNC) ===
rem Wartosc 1 = Local Intranet. Wpis jest w HKLM, wiec dotyczy maszyny, nie tylko konta z UAC.
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\ZoneMap\Domains\gdafile01" /v file /t REG_DWORD /d 1 /f >nul 2>&1

echo Uruchamiam SetBIOSPassword.ps1 z bypass execution policy (tylko dla tego procesu)...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_PATH%"

echo.
pause
