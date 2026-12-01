@echo off
:: Launches PowerSavingOff.ps1 (same folder as this .bat) with admin rights.
:: Works from a UNC path - no drive mapping needed.
:: Optional switches are passed through to the script: -NoRestart  -KeepOpen

set "PS1=%~dp0PowerSavingOff.ps1"

:: Check for admin rights; if missing, relaunch this bat elevated
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator rights...
    powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

:: Everything below is one block, so cmd reads it fully before running it
:: (the network drops briefly while adapters restart).
:: -ExecutionPolicy Bypass applies ONLY to this one PowerShell process.
(
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
    if errorlevel 1 pause
    exit /b
)
