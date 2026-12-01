# Switch back to the plan that was active before Apply, or to Balanced
$balanced = "381b4222-f694-41f0-9685-ff5bb260df2e"
$prevFile = Join-Path $env:APPDATA "Scy\tweak-backups\High_Performance_Power_Plan.previous"
$prev = if (Test-Path -LiteralPath $prevFile) { (Get-Content -LiteralPath $prevFile -Raw).Trim() }

$switched = $false
if ($prev -match '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') {
    $null = powercfg /setactive $prev 2>&1
    $switched = ($LASTEXITCODE -eq 0)   # that plan may have been deleted since
}
if (-not $switched) {
    $out = powercfg /setactive $balanced 2>&1
    if ($LASTEXITCODE -ne 0) { throw "powercfg couldn't switch to the Balanced plan (exit code $LASTEXITCODE): $out" }
}
Remove-Item -LiteralPath $prevFile -Force -ErrorAction SilentlyContinue
