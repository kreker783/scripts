<#
.SYNOPSIS
    Creates local admin account "adm_local" if missing, or resets its password if it exists.
#>

#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$UserName   = "adm_local"
$scriptRoot = $PSScriptRoot

# Logs in a "logs" subfolder next to the script (also works over UNC)
$logDir  = Join-Path $scriptRoot "logs"
$logPath = Join-Path $logDir "log.txt"

function Write-Log($status, $detail = "") {
    try {
        if (-not (Test-Path $logDir)) {
            New-Item -Path $logDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }
        # NOTE: the password itself is NEVER written to the log - only the fact of the operation
        $line = "$(Get-Date -Format u) | $env:COMPUTERNAME | $env:USERNAME | $UserName | $status $detail"
        $line | Out-File $logPath -Append -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        Write-Host "Note: could not write to log path ($logPath) - $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

function New-RandomPassword {
    param([int]$Length = 12)

    $upper   = 'ABCDEFGHJKLMNPQRSTUVWXYZ'   # no I/O
    $lower   = 'abcdefghijkmnopqrstuvwxyz'   # no l
    $digits  = '23456789'                    # no 0/1
    $special = '!@#$%^&*-_=+'
    $all = $upper + $lower + $digits + $special

    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()

    function Get-RandomChar($set) {
        $bytes = New-Object byte[] 4
        $rng.GetBytes($bytes)
        $idx = [BitConverter]::ToUInt32($bytes,0) % $set.Length
        return $set[$idx]
    }

    $passwordChars = @(
        Get-RandomChar $upper
        Get-RandomChar $lower
        Get-RandomChar $digits
        Get-RandomChar $special
    )
    for ($i = $passwordChars.Count; $i -lt $Length; $i++) {
        $passwordChars += Get-RandomChar $all
    }
    $shuffled = $passwordChars | Sort-Object { Get-RandomChar '0123456789' }
    return -join $shuffled
}

function Show-PasswordPopup {
    param([string]$Action, [string]$User, [string]$Password)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "adm_local - $Action - SUCCESS"
    $form.Size = New-Object System.Drawing.Size(420,220)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.TopMost = $true

    $labelStatus = New-Object System.Windows.Forms.Label
    $labelStatus.Text = "SUCCESS - Account $Action"
    $labelStatus.ForeColor = "Green"
    $labelStatus.Font = New-Object System.Drawing.Font("Segoe UI",11,[System.Drawing.FontStyle]::Bold)
    $labelStatus.AutoSize = $true
    $labelStatus.Location = New-Object System.Drawing.Point(20,15)
    $form.Controls.Add($labelStatus)

    $labelUser = New-Object System.Windows.Forms.Label
    $labelUser.Text = "Username:"
    $labelUser.Location = New-Object System.Drawing.Point(20,55)
    $labelUser.AutoSize = $true
    $form.Controls.Add($labelUser)

    $textUser = New-Object System.Windows.Forms.TextBox
    $textUser.Text = $User
    $textUser.ReadOnly = $true
    $textUser.Location = New-Object System.Drawing.Point(120,52)
    $textUser.Width = 260
    $form.Controls.Add($textUser)

    $labelPass = New-Object System.Windows.Forms.Label
    $labelPass.Text = "Password:"
    $labelPass.Location = New-Object System.Drawing.Point(20,90)
    $labelPass.AutoSize = $true
    $form.Controls.Add($labelPass)

    $textPass = New-Object System.Windows.Forms.TextBox
    $textPass.Text = $Password
    $textPass.ReadOnly = $true
    $textPass.Font = New-Object System.Drawing.Font("Consolas",10)
    $textPass.Location = New-Object System.Drawing.Point(120,87)
    $textPass.Width = 260
    $form.Controls.Add($textPass)

    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = "Copy Password"
    $btnCopy.Location = New-Object System.Drawing.Point(120,130)
    $btnCopy.Add_Click({ [System.Windows.Forms.Clipboard]::SetText($Password) })
    $form.Controls.Add($btnCopy)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close"
    $btnClose.Location = New-Object System.Drawing.Point(240,130)
    $btnClose.Add_Click({ $form.Close() })
    $form.Controls.Add($btnClose)

    $form.Topmost = $true
    $form.Add_Shown({ $form.Activate() })
    [void]$form.ShowDialog()
}

function Show-PasswordRequirements {
    Write-Host ""
    Write-Host "Minimum password requirements (typical Windows complexity policy):" -ForegroundColor Cyan
    Write-Host "  - At least 8 characters (12+ recommended)"
    Write-Host "  - Must contain at least 3 of the following 4 categories:"
    Write-Host "      uppercase letter (A-Z), lowercase letter (a-z), digit (0-9), special character (!@#$%^&* etc.)"
    Write-Host "  - Must NOT contain the account name ($UserName)"
    Write-Host "  Note: actual enforcement depends on this computer's local security policy" -ForegroundColor DarkGray
    Write-Host "  and may be stricter or looser than the above." -ForegroundColor DarkGray
    Write-Host ""
}

function Read-CustomPassword {
    # Asks for the new password twice (confirmation), returns plain text
    Show-PasswordRequirements
    while ($true) {
        $sec1 = Read-Host "Enter NEW password for $UserName" -AsSecureString
        $sec2 = Read-Host "Confirm NEW password" -AsSecureString

        $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec1))
        $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec2))

        if ([string]::IsNullOrWhiteSpace($p1)) {
            Write-Host "Password cannot be empty. Please try again." -ForegroundColor Yellow
            continue
        }
        if ($p1 -ne $p2) {
            Write-Host "Passwords do not match. Please try again." -ForegroundColor Yellow
            continue
        }
        return $p1
    }
}

# --- Main logic ---
Write-Log "STARTED"

try {
    $existing = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue

    if ($existing) {
        Write-Host "Account '$UserName' already exists." -ForegroundColor Cyan
    }
    else {
        Write-Host "Account '$UserName' does not exist - it will be created." -ForegroundColor Cyan
    }

    $success = $false
    while (-not $success) {
        Write-Host ""
        Write-Host "Choose an option:"
        Write-Host "  1) Generate a random password"
        Write-Host "  2) Enter a custom password"
        Write-Host ""

        do {
            $choice = Read-Host "Your choice (1/2)"
        } while ($choice -ne "1" -and $choice -ne "2")

        if ($choice -eq "1") {
            $plainPassword = New-RandomPassword -Length 12
            $passwordMode  = "random"
        }
        else {
            $plainPassword = Read-CustomPassword
            $passwordMode  = "custom"
        }
        $securePassword = ConvertTo-SecureString $plainPassword -AsPlainText -Force

        try {
            if ($existing) {
                Set-LocalUser -Name $UserName -Password $securePassword
                # Make sure it's still in Administrators (in case it was removed)
                $isMember = Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue |
                            Where-Object { $_.Name -like "*\$UserName" }
                if (-not $isMember) {
                    Add-LocalGroupMember -Group "Administrators" -Member $UserName
                }
                $action = "password reset"
            }
            else {
                New-LocalUser -Name $UserName `
                    -Password $securePassword `
                    -FullName "Local Admin Account" `
                    -Description "Provisioned for onboarding - local admin" `
                    -AccountNeverExpires `
                    -PasswordNeverExpires

                Add-LocalGroupMember -Group "Administrators" -Member $UserName
                $action = "created"
            }
            $success = $true
        }
        catch {
            # Most common cause: the password does not meet the local complexity policy.
            Write-Host ""
            Write-Host "ERROR: $_" -ForegroundColor Red
            Write-Log "FAILED (attempt)" "$_"
            Write-Host "This is most likely because the password does not meet complexity requirements" -ForegroundColor Yellow
            Write-Host "(length, uppercase/lowercase letters, digits, special characters)." -ForegroundColor Yellow
            Write-Host ""
            $retry = Read-Host "Try again with a different password? (Enter = yes / q = abort)"
            if ($retry -eq 'q') {
                throw
            }
            # otherwise the loop goes back to the password menu
        }
    }

    Write-Host ""
    Write-Host "Username: $UserName"
    Write-Host "Password: $plainPassword"
    Write-Host ""
    Write-Host "SUCCESS" -ForegroundColor Green

    Write-Log "SUCCESS" "($action, $passwordMode)"

    # Show-PasswordPopup -Action $action -User $UserName -Password $plainPassword
}
catch {
    Write-Host "ERROR: $_" -ForegroundColor Red
    Write-Log "FAILED" "$_"
    [System.Windows.Forms.MessageBox]::Show("Operation FAILED.`n`nError: $_", "adm_local - Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
}