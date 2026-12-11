Set-Location C:\
$Scripts = @(
    @{ Name = 'Disc report';      Path = 'disc_report\disc_report.py' } # Works
    @{ Name = 'Get user uid via email (file)';   Path = 'get_user_uid_by_email\script.ps1' } 
    @{ Name = 'Manage shared mailbox';   Path = 'add_users_to_shared_mailbox\add_users_to_shared_mailbox.py' }
    @{ Name = 'Get users AD membership';   Path = 'get_users_ad_membership\get_membership.ps1' } # Works
    @{ Name = 'Change room booking options';   Path = 'room_booking\booking_options_change.py' }
    @{ Name = 'Check object type';   Path = 'check_object_type\check_object.py' }
)
 
$line = '=' * 50
$thin = '-' * 50
 
while ($true) {
    Clear-Host
    Write-Host $line -ForegroundColor Cyan
    Write-Host "  ADMIN TOOLKIT  |  $env:COMPUTERNAME" -ForegroundColor Cyan
    Write-Host $line -ForegroundColor Cyan
    Write-Host ""
 
    for ($i = 0; $i -lt $Scripts.Count; $i++) {
        Write-Host "  [$($i + 1)] " -ForegroundColor Yellow -NoNewline
        Write-Host $Scripts[$i].Name
    }
 
    Write-Host ""
    Write-Host $thin -ForegroundColor DarkGray
    Write-Host "  [q] " -ForegroundColor Yellow -NoNewline
    Write-Host "Quit"
    Write-Host $thin -ForegroundColor DarkGray
    Write-Host ""
 
    $choice = Read-Host "  Select"
    if ($choice -eq 'q') { break }
 
    $item = $Scripts[[int]$choice - 1]
 
    Write-Host ""
    Write-Host $line -ForegroundColor Green
    Write-Host "  Running: $($item.Name)" -ForegroundColor Green
    Write-Host $line -ForegroundColor Green
    Write-Host ""
 
    # cmd /c "$PSScriptRoot\$($item.Path)"
    $full = Join-Path $PSScriptRoot $item.Path
 
    switch ([IO.Path]::GetExtension($full).ToLower()) {
        '.ps1' { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $full }
        '.bat' { & cmd.exe /c "`"$full`"" }
        '.py' { 
            $python = 'python.exe'

            & $python $full @($item.Arguments)
        }
    }
    
    Write-Host ""
    Write-Host $thin -ForegroundColor DarkGray
}
