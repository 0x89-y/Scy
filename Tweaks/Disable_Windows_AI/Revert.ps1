# Best-effort revert. winutil ships no undo for this tweak: removed Copilot /
# CoreAI / Office Hub packages cannot be restored here and must be reinstalled
# from the Store or winget. This only undoes the policy + service changes.
# Recall is left as it is: it may have been off before Apply, so re-enable it in
# "Turn Windows features on or off" if you want it back.

# SettingsPageVisibility without the "aicomponents" token Apply added; $null when
# nothing else is left (the value is then deleted).
function Remove-AiSettingsPageToken {
    param([string]$Current)
    if ($Current -notmatch '^hide:') { return $Current }
    $pages = @($Current.Substring(5) -split ';' | Where-Object { $_ -and $_ -ne 'aicomponents' })
    if ($pages.Count -eq 0) { return $null }
    return "hide:" + ($pages -join ';')
}

$explorer = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"
$current = (Get-ItemProperty -Path $explorer -Name "SettingsPageVisibility" -ErrorAction SilentlyContinue).SettingsPageVisibility
if ($current) {
    $new = Remove-AiSettingsPageToken $current
    if (-not $new) { Remove-ItemProperty -Path $explorer -Name "SettingsPageVisibility" }
    elseif ($new -ne $current) { Set-ItemProperty -Path $explorer -Name "SettingsPageVisibility" -Value $new -Type String }
}

$notepad = "HKLM:\SOFTWARE\Policies\WindowsNotepad"
if (Test-Path $notepad) { Remove-ItemProperty -Path $notepad -Name "DisableAIFeatures" -ErrorAction SilentlyContinue }

# Apply marked the CoreAI package end-of-life; without this it can't be reinstalled
$Sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$eol = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\EndOfLife\$Sid"
Get-ChildItem -Path $eol -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -like 'MicrosoftWindows.Client.CoreAI_*' } |
    ForEach-Object { Remove-Item -LiteralPath $_.PSPath -Recurse -Force }

Set-Service -Name WSAIFabricSvc -StartupType Manual -ErrorAction SilentlyContinue

Write-Host "Windows AI policy reverted (removed packages must be reinstalled manually; Recall was left as it is)"
