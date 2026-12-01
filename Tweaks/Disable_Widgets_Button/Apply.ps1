# Policy "Allow widgets" = off. Writing TaskbarDa directly is blocked on current
# Windows 11 (the UCPD driver denies it to scripts), the policy is not.
$path = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"
if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
Set-ItemProperty -Path $path -Name "AllowNewsAndInterests" -Value 0 -Type DWord
