#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Unticks "Allow the computer to turn off this device to save power" on:
      1) every device exposing it through WMI (USB hubs, controllers, HID, Bluetooth, System...)
      2) every physical network adapter (Wi-Fi, Ethernet PCIe/USB) through the registry:
         - PnPCapabilities in the adapter's class key (NDIS adapters)
         - Device Parameters\WDF\IdleInWorkingState in the device's Enum key (WDF drivers,
           e.g. Intel Wi-Fi) - this is the value the Device Manager checkbox reads/writes
    Also disables USB selective suspend in the active power plan.

.NOTES
    Must run elevated.
    The log is written locally first (C:\ProgramData\PowerSavingOff\Logs) and, at the
    end, copied once to <script folder>\Logs on the server (with retries). The local copy
    is removed only after the copy on the server has been verified.
    Log name: <COMPUTERNAME>_<yyyyMMdd_HHmmss>.log

    Changed network adapters are restarted automatically, so the network drops for a few
    seconds (a remote session such as TeamViewer may disconnect). Use -NoRestart to skip that.
    At the end the script closes the terminal it was started from (the admin PowerShell),
    so no elevated prompt is left open. Use -KeepOpen to skip that.
#>

[CmdletBinding()]
param(
    # Do not restart changed network adapters (connection stays up; the setting then
    # takes full effect after a reboot or adapter restart).
    [switch]$NoRestart,

    # Do not close the terminal the script was started from.
    [switch]$KeepOpen
)

$ErrorActionPreference = 'Continue'

# --- Log setup: local file during the run, copied to the server at the end ----
$logName     = '{0}_{1}.log' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss')
$localLogDir = Join-Path $env:ProgramData 'PowerSavingOff\Logs'
if (-not (Test-Path $localLogDir)) { New-Item -ItemType Directory -Path $localLogDir -Force | Out-Null }
$logFile = Join-Path $localLogDir $logName

function Write-Log {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8
}

Write-Log "=== Start on $env:COMPUTERNAME (user: $env:USERNAME) ==="

# --- 1. Device-level power management (the Device Manager checkbox) ----------
# Every device whose driver exposes the checkbox through WMI has a
# MSPower_DeviceEnable instance (InstanceName = PnP InstanceId + "_0"), regardless of class.
$pnp = @{}
Get-PnpDevice -ErrorAction SilentlyContinue | ForEach-Object {
    $pnp[$_.InstanceId.ToUpper()] = $_
}

$results = foreach ($inst in (Get-WmiObject -Namespace 'root\wmi' -Class MSPower_DeviceEnable -ErrorAction SilentlyContinue)) {
    $key  = ($inst.InstanceName -replace '_\d+$', '').ToUpper()
    $dev  = $pnp[$key]
    $name = if ($dev -and $dev.FriendlyName) { $dev.FriendlyName } else { $key }
    $cls  = if ($dev -and $dev.Class)        { $dev.Class }        else { 'Unknown' }

    $status = 'AlreadyOff'
    if ($inst.Enable -eq $true) {
        try {
            $inst.Enable = $false
            $inst.Put() | Out-Null
            $status = 'Disabled'
        } catch {
            $status = "FAILED: $($_.Exception.Message)"
        }
    }
    [pscustomobject]@{ Class = $cls; Device = $name; Status = $status }
}

foreach ($grp in ($results | Group-Object Class | Sort-Object Name)) {
    Write-Log "--- Class: $($grp.Name) ($($grp.Count) devices) ---"
    foreach ($r in ($grp.Group | Sort-Object Device)) {
        Write-Log ("   [{0,-10}] {1}" -f ($r.Status -replace '^(FAILED).*', '$1'), $r.Device)
        if ($r.Status -like 'FAILED*') { Write-Log "              $($r.Status)" }
    }
}

$cDis  = @($results | Where-Object { $_.Status -eq 'Disabled' }).Count
$cOff  = @($results | Where-Object { $_.Status -eq 'AlreadyOff' }).Count
$cFail = @($results | Where-Object { $_.Status -like 'FAILED*' }).Count
Write-Log "SUMMARY (WMI devices): with the option: $(@($results).Count) | changed: $cDis | already off: $cOff | failed: $cFail"

# --- 2. Network adapters (registry) ------------------------------------------
# NICs normally do not expose MSPower_DeviceEnable. Two registry values are handled:
#  a) PnPCapabilities in the adapter's class key; 24 (0x18) = box unticked (NDIS adapters).
#  b) Enum\<PnPDeviceID>\Device Parameters\WDF\IdleInWorkingState; 0 = box unticked.
#     Drivers built on WDF (e.g. Intel Wi-Fi) use this value for the Device Manager checkbox.
# (b) is only changed if the value already exists on the device.
Write-Log '--- Network adapters (registry: PnPCapabilities + WDF IdleInWorkingState) ---'
$netClass  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
$classKeys = @(Get-ChildItem -Path $netClass -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })
$toRestart = @()
$nChanged = 0; $nOff = 0; $nFail = 0

# Adapters that are not present (leftovers of old installations) are skipped.
foreach ($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Not Present' })) {
    $changes = @()
    $errors  = @()
    $handled = $false

    # (a) PnPCapabilities in the class key
    $keyPath = $null
    foreach ($k in $classKeys) {
        $id = (Get-ItemProperty -Path $k.PSPath -Name NetCfgInstanceId -ErrorAction SilentlyContinue).NetCfgInstanceId
        if ($id -and $id -eq $ad.InterfaceGuid) { $keyPath = $k.PSPath; break }
    }
    if ($keyPath) {
        $handled = $true
        $cur = (Get-ItemProperty -Path $keyPath -Name PnPCapabilities -ErrorAction SilentlyContinue).PnPCapabilities
        if ($null -eq $cur) { $cur = 0 }
        if (($cur -band 24) -ne 24) {
            try {
                Set-ItemProperty -Path $keyPath -Name PnPCapabilities -Value ($cur -bor 24) -Type DWord -ErrorAction Stop
                $changes += "PnPCapabilities $cur -> $($cur -bor 24)"
            } catch {
                $errors += "PnPCapabilities: $($_.Exception.Message)"
            }
        }
    }

    # (b) WDF IdleInWorkingState in the device's Enum key
    if ($ad.PnPDeviceID) {
        $wdfKey = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($ad.PnPDeviceID)\Device Parameters\WDF"
        if (Test-Path -LiteralPath $wdfKey) {
            $idle = (Get-ItemProperty -LiteralPath $wdfKey -Name IdleInWorkingState -ErrorAction SilentlyContinue).IdleInWorkingState
            if ($null -ne $idle) {
                $handled = $true
                if ($idle -ne 0) {
                    try {
                        Set-ItemProperty -LiteralPath $wdfKey -Name IdleInWorkingState -Value 0 -Type DWord -ErrorAction Stop
                        $changes += "IdleInWorkingState $idle -> 0"
                    } catch {
                        $errors += "IdleInWorkingState: $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    if (-not $handled) {
        Write-Log ("   [{0,-10}] {1} (no registry value found to change)" -f 'NoRegKey', $ad.InterfaceDescription)
        $nFail++
    } elseif ($errors.Count -gt 0) {
        Write-Log ("   [{0,-10}] {1}" -f 'FAILED', $ad.InterfaceDescription)
        foreach ($e in $errors) { Write-Log "              $e" }
        $nFail++
    } elseif ($changes.Count -gt 0) {
        Write-Log ("   [{0,-10}] {1} ({2})" -f 'Disabled', $ad.InterfaceDescription, ($changes -join '; '))
        $nChanged++
        $toRestart += $ad
    } else {
        Write-Log ("   [{0,-10}] {1}" -f 'AlreadyOff', $ad.InterfaceDescription)
        $nOff++
    }
}
Write-Log "SUMMARY (network adapters): changed: $nChanged | already off: $nOff | failed/not found: $nFail"

# --- 3. USB selective suspend (power plan, AC + battery) ---------------------
$usbSub = '2a737441-1930-4402-8d77-b2bebba308a3'
$usbSet = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
try {
    powercfg /SETACVALUEINDEX SCHEME_CURRENT $usbSub $usbSet 0 | Out-Null
    powercfg /SETDCVALUEINDEX SCHEME_CURRENT $usbSub $usbSet 0 | Out-Null
    powercfg /SETACTIVE SCHEME_CURRENT | Out-Null
    Write-Log 'USB selective suspend disabled in active power plan (AC + DC).'
} catch {
    Write-Log "USB selective suspend change failed: $($_.Exception.Message)"
}

# --- 4. Restart changed network adapters (skipped with -NoRestart) ------------
if ($toRestart.Count -gt 0) {
    if (-not $NoRestart) {
        foreach ($ad in $toRestart) {
            try {
                Write-Log "Restarting adapter: $($ad.Name) ($($ad.InterfaceDescription)) - network may drop briefly"
                Restart-NetAdapter -Name $ad.Name -Confirm:$false -ErrorAction Stop
            } catch {
                Write-Log "Restart failed for $($ad.Name): $($_.Exception.Message) (reboot may be needed)"
            }
        }
    } else {
        Write-Log "NOTE: $($toRestart.Count) adapter(s) changed in the registry but NOT restarted (connection kept up)."
        Write-Log '      Setting takes full effect after reboot or adapter restart. Re-run without -NoRestart to restart now.'
    }
}

Write-Log '=== Done ==='

# --- 5. Copy the finished log to the server (Logs folder next to the script) --
# Network may still be reconnecting after the adapter restart, so retry for a while.
$serverLogDir = Join-Path $PSScriptRoot 'Logs'
$copied = $false
for ($i = 1; $i -le 12 -and -not $copied; $i++) {
    try {
        if (-not (Test-Path -LiteralPath $serverLogDir)) {
            New-Item -ItemType Directory -Path $serverLogDir -Force -ErrorAction Stop | Out-Null
        }
        $serverLogFile = Join-Path $serverLogDir $logName
        Copy-Item -LiteralPath $logFile -Destination $serverLogFile -Force -ErrorAction Stop

        # Count the copy as successful only if the file really exists on the server
        # and has the same size as the local one.
        if (-not (Test-Path -LiteralPath $serverLogFile) -or
            (Get-Item -LiteralPath $serverLogFile).Length -ne (Get-Item -LiteralPath $logFile).Length) {
            throw 'Copy verification failed (file missing or size differs).'
        }
        $copied = $true
    } catch {
        Start-Sleep -Seconds 5
    }
}
if ($copied) {
    # Local copy is removed ONLY after the copy on the server has been verified.
    try {
        Remove-Item -LiteralPath $logFile -Force -ErrorAction Stop
        Write-Host "Log copied to: $serverLogFile (local copy removed)" -ForegroundColor Green
    } catch {
        Write-Host "Log copied to: $serverLogFile (could not remove local copy: $logFile)" -ForegroundColor Yellow
    }
} else {
    Write-Host "Could not copy log to server. Local copy: $logFile" -ForegroundColor Yellow
}

# --- 6. Close the terminal this script was started from -----------------------
# Process tree: this script <- (cmd.exe running the .bat) <- interactive shell.
# The interactive admin shell is stopped, so no elevated prompt is left open
# (e.g. if the remote session dropped while the network adapters restarted).
if (-not $KeepOpen) {
    try {
        $shellNames = 'powershell.exe', 'pwsh.exe', 'cmd.exe'
        $me     = Get-CimInstance Win32_Process -Filter "ProcessId=$PID" -ErrorAction Stop
        $target = Get-CimInstance Win32_Process -Filter "ProcessId=$($me.ParentProcessId)" -ErrorAction SilentlyContinue

        # Parent is the cmd.exe that runs the .bat -> the terminal is one level higher
        if ($target -and $target.Name -ieq 'cmd.exe' -and $target.CommandLine -match '\.(bat|cmd)') {
            $target = Get-CimInstance Win32_Process -Filter "ProcessId=$($target.ParentProcessId)" -ErrorAction SilentlyContinue
        }

        if ($target -and ($shellNames -contains $target.Name.ToLower()) -and $target.ProcessId -ne $PID) {
            Write-Host "Closing the terminal ($($target.Name), PID $($target.ProcessId)) in 10 seconds. Use -KeepOpen to prevent this." -ForegroundColor Cyan
            Start-Sleep -Seconds 10
            Stop-Process -Id $target.ProcessId -Force -ErrorAction Stop
        } else {
            Write-Host 'No parent terminal to close; the window ends with the script.'
        }
    } catch {
        Write-Host "Could not close the parent terminal: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}
