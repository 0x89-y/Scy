$highPerf = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
# The plan active now, so Revert can switch back to it
$prev = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -ErrorAction SilentlyContinue).ActivePowerScheme

$out = powercfg /setactive $highPerf 2>&1
if ($LASTEXITCODE -ne 0) { throw "powercfg couldn't switch to High Performance (exit code $LASTEXITCODE): $out" }

if ($prev -and $prev -ne $highPerf) {
    $dir = Join-Path $env:APPDATA "Scy\tweak-backups"
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Set-Content -LiteralPath (Join-Path $dir "High_Performance_Power_Plan.previous") -Value $prev -Encoding ASCII
}
