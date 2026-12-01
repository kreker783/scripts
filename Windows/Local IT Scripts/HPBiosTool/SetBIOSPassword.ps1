# SetBIOSPassword.ps1
$ErrorActionPreference = "Stop"

# Odblokuj wszystkie pliki w folderze skryptu i modulach (usuwa Mark of the Web)
Get-ChildItem -Path $PSScriptRoot -Recurse | Unblock-File -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.Windows.Forms

$scriptRoot  = $PSScriptRoot
$modulesPath = Join-Path $scriptRoot "Modules"

# Logi w podfolderze "logs" wewnatrz lokalizacji skryptu (dziala tez na UNC)
$logDir  = Join-Path $scriptRoot "logs"
$logPath = Join-Path $logDir "log.txt"

function Show-Popup($message, $title, $icon) {
    [System.Windows.Forms.MessageBox]::Show($message, $title, [System.Windows.Forms.MessageBoxButtons]::OK, $icon) | Out-Null
}

function Write-Log($status, $detail = "") {
    try {
        if (-not (Test-Path $logDir)) {
            New-Item -Path $logDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }
        $line = "$(Get-Date -Format u) | $env:COMPUTERNAME | $env:USERNAME | $serial | $status $detail"
        $line | Out-File $logPath -Append -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        Write-Host "Note: could not write to log path ($logPath) - $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

# Sprawdz uprawnienia admina
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "This script must be run as Administrator." -ForegroundColor Red
    Show-Popup "Script must be run as Administrator." "Error" ([System.Windows.Forms.MessageBoxIcon]::Error)
    exit 1
}

# Importuj moduly
$modulesToImport = @("HP.Private", "HP.Utility", "HP.ClientManagement")
foreach ($mod in $modulesToImport) {
    $modPath = Get-ChildItem -Path (Join-Path $modulesPath $mod) -Filter "*.psd1" -Recurse | Select-Object -First 1
    if ($modPath) {
        Import-Module $modPath.FullName -Force
        Write-Host "Imported: $mod"
    } else {
        Write-Host "ERROR: module not found - $mod in $modulesPath" -ForegroundColor Red
        Show-Popup "Module not found: $mod" "Error" ([System.Windows.Forms.MessageBoxIcon]::Error)
        exit 1
    }
}

if (-not (Get-Command Set-HPBIOSSetupPassword -ErrorAction SilentlyContinue)) {
    Write-Host "ERROR: cmdlet Set-HPBIOSSetupPassword not available." -ForegroundColor Red
    Show-Popup "Required cmdlet not available." "Error" ([System.Windows.Forms.MessageBoxIcon]::Error)
    exit 1
}

$serial = (Get-WmiObject Win32_BIOS).SerialNumber
Write-Host "Device serial number: $serial"

$isSet = Get-HPBIOSSetupPasswordIsSet
Write-Host "BIOS password currently set: $isSet"

Write-Log "STARTED"

# Petla dopoki nie podamy niepustego nowego hasla
$newPT = ""
while ([string]::IsNullOrWhiteSpace($newPT)) {
    $newPassword = Read-Host "Enter NEW BIOS password" -AsSecureString
    $newPT = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($newPassword))
    if ([string]::IsNullOrWhiteSpace($newPT)) {
        Write-Host "New password cannot be empty. Try again." -ForegroundColor Yellow
    }
}

$oldPT = $null
if ($isSet) {
    $oldPT = ""
    while ([string]::IsNullOrWhiteSpace($oldPT)) {
        $oldPassword = Read-Host "Enter CURRENT BIOS password" -AsSecureString
        $oldPT = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($oldPassword))
        if ([string]::IsNullOrWhiteSpace($oldPT)) {
            Write-Host "Current password cannot be empty. Try again." -ForegroundColor Yellow
        }
    }
}

try {
    if ($isSet) {
        Set-HPBIOSSetupPassword -NewPassword $newPT -Password $oldPT -ErrorAction Stop
    }
    else {
        Set-HPBIOSSetupPassword -NewPassword $newPT -ErrorAction Stop
    }

    Write-Host "BIOS password changed successfully on $serial" -ForegroundColor Green
    Write-Log "SUCCESS"
    Show-Popup "BIOS password changed successfully.`nDevice: $serial" "Success" ([System.Windows.Forms.MessageBoxIcon]::Information)
}
catch {
    Write-Host "ERROR: $_" -ForegroundColor Red
    Write-Log "FAILED" "$_"
    Show-Popup "BIOS password change FAILED.`nDevice: $serial`n`nError: $_" "Failed" ([System.Windows.Forms.MessageBoxIcon]::Error)
}
finally {
    Remove-Variable oldPT, newPT -ErrorAction SilentlyContinue
    [GC]::Collect()
}
