$path = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"
if (Test-Path $path) { Remove-ItemProperty -Path $path -Name "AllowNewsAndInterests" -ErrorAction SilentlyContinue }
