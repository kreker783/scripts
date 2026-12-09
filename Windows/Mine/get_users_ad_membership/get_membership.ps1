param(
    [Parameter(Mandatory=$true)]
    [string]$username
)

Write-Host "`n"

Get-ADUser $username -Properties MemberOf |
    Select-Object -ExpandProperty MemberOf |
    ForEach-Object { ($_ -split ",")[0] -replace "^CN=" } |
    Sort-Object

Write-Host "`n"

Read-Host "Press Enter to exit"