Set-Location C:\
$Scripts = @(
    @{ Name = 'Create adm_local';      Path = 'create local account\create_adm_local.bat' }
    @{ Name = 'Set BIOS password';   Path = 'HPBiosTool\RunSetBIOSPassword.bat' }
    @{ Name = 'PowerSavingOff';   Path = 'PowerSavingOff\PowerSavingOff.bat' }
    @{ Name = 'Update system (Win, Store, HP)';   Path = 'Auto update\run.ps1' }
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
    }
    Write-Host ""
    Write-Host $thin -ForegroundColor DarkGray
}
 