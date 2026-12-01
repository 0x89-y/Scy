# ── Battery Health Report ─────────────────────────────────────────
$batteryStatusPanel   = Find "BatteryStatusPanel"
$batteryHistoryPanel  = Find "BatteryHistoryPanel"
$batteryStatusText    = Find "BatteryStatusText"
$batteryStats         = Find "BatteryStats"
$btnBatteryRefresh    = Find "BtnBatteryRefresh"

# One sentence in both battery cards: not loaded yet, loading, or failed.
function Set-BatteryPanelsMessage {
    param([string]$Text, [string]$BrushKey = "MutedText")
    foreach ($p in @($batteryStatusPanel, $batteryHistoryPanel)) { Set-SysPanelMessage $p $Text $BrushKey }
}
Set-BatteryPanelsMessage "Nothing loaded yet. Load reads the Windows battery report."

function Populate-BatteryInfo {
    Set-BusyStatus "Generating battery report..."
    Set-SysText $batteryStatusText "Generating the battery report..."
    $btnBatteryRefresh.IsEnabled = $false
    Set-BatteryPanelsMessage "Loading..."

    Start-ScyJob `
        -Work {
            param($emit)

            # Report rows carry Ac="1"/"0" (older builds: "true"/"false").
            function Get-BatteryPowerSource {
                param($Ac)
                if ([string]$Ac -in '1', 'true') { return "AC" }
                return "Battery"
            }

            $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
            if (-not $battery) {
                return @{ HasBattery = $false }
            }

            $bat        = $battery | Select-Object -First 1
            $statusCode = $bat.BatteryStatus
            $statusText = switch ($statusCode) {
                1 { "Discharging" }
                2 { "AC Power" }
                3 { "Fully Charged" }
                4 { "Low" }
                5 { "Critical" }
                6 { "Charging" }
                7 { "Charging (High)" }
                8 { "Charging (Low)" }
                9 { "Charging (Critical)" }
                10 { "Undefined" }
                11 { "Partially Charged" }
                default { "Unknown ($statusCode)" }
            }
            $chargePercent = $bat.EstimatedChargeRemaining
            $runtime       = $bat.EstimatedRunTime
            $runtimeText   = if ($runtime -and $runtime -lt 71582788) {
                $h = [math]::Floor($runtime / 60); $m = $runtime % 60
                if ($h -gt 0) { "${h}h ${m}m" } else { "${m}m" }
            } else { "Plugged in / Calculating" }
            $chemistry = switch ($bat.Chemistry) {
                1 { "Other" } 2 { "Unknown" } 3 { "Lead Acid" } 4 { "Nickel Cadmium" }
                5 { "Nickel Metal Hydride" } 6 { "Lithium-ion" } 7 { "Zinc Air" }
                8 { "Lithium Polymer" } default { "Unknown" }
            }
            $deviceID = $bat.DeviceID

            # Unique per run so two quick refreshes can't delete each other's report.
            $reportPath = Join-Path $env:TEMP ("scy_battery_report_{0}.xml" -f [guid]::NewGuid().ToString("N"))
            $pcOut = & powercfg /batteryreport /xml /output $reportPath 2>&1

            $designCap     = $null
            $fullChargeCap = $null
            $cycleCount    = $null
            $healthPct     = $null
            $historyData   = @()
            $reportError   = $null
            if (-not (Test-Path $reportPath)) { $reportError = "powercfg: " + ($pcOut | Out-String).Trim() }

            if (Test-Path $reportPath) {
                try {
                    [xml]$report = Get-Content $reportPath -Raw -Encoding UTF8
                    $ns = New-Object System.Xml.XmlNamespaceManager($report.NameTable)
                    $ns.AddNamespace("br", "http://schemas.microsoft.com/battery/2012")

                    $batteries = $report.SelectNodes("//br:Battery", $ns)
                    if ($batteries -and $batteries.Count -gt 0) {
                        $b = $batteries[0]
                        $designCap     = [int]$b.DesignCapacity
                        $fullChargeCap = [int]$b.FullChargeCapacity
                        $cycleCount    = $b.CycleCount
                    }

                    if ($designCap -and $designCap -gt 0 -and $fullChargeCap) {
                        $healthPct = [math]::Round(($fullChargeCap / $designCap) * 100, 1)
                    }

                    $usageEntries = $report.SelectNodes("//br:RecentUsage/br:UsageEntry", $ns)
                    if ($usageEntries) {
                        $recentEntries = @($usageEntries) | Select-Object -Last 15
                        foreach ($entry in $recentEntries) {
                            $ts     = $entry.Timestamp
                            $acStr  = Get-BatteryPowerSource $entry.Ac
                            $charge = $entry.ChargeCapacity
                            $full   = $entry.FullChargeCapacity
                            $pct    = if ($full -and [int]$full -gt 0) {
                                [math]::Round(([int]$charge / [int]$full) * 100, 0)
                            } else { "?" }

                            $historyData += [PSCustomObject]@{
                                Time   = $ts
                                Source = $acStr
                                Pct    = $pct
                                Charge = $charge
                                Full   = $full
                            }
                        }
                    }
                } catch { $reportError = $_.Exception.Message }
                Remove-Item $reportPath -Force -ErrorAction SilentlyContinue
            }

            return @{
                HasBattery     = $true
                StatusCode     = $statusCode
                StatusText     = $statusText
                ChargePercent  = $chargePercent
                RuntimeText    = $runtimeText
                Chemistry      = $chemistry
                DeviceID       = $deviceID
                DesignCap      = $designCap
                FullChargeCap  = $fullChargeCap
                CycleCount     = $cycleCount
                HealthPct      = $healthPct
                HistoryData    = $historyData
                ReportError    = $reportError
            }
        } `
        -OnComplete {
            param($d, $err, $ctx)
            $btnBatteryRefresh.IsEnabled = $true
            $btnBatteryRefresh.Content   = "Refresh"
            if ($err) {
                Write-ScyLog "Battery info failed: $err" "ERROR"
                $batteryStats.Visibility = "Collapsed"
                Set-SysText $batteryStatusText "Couldn't read battery info: $($err.Exception.Message)" "DangerBrush"
                Set-BatteryPanelsMessage "Nothing to show."
                Set-ReadyStatus
                return
            }
            if ($d.ReportError) { Write-ScyLog "Battery report: $($d.ReportError)" "WARN" }
            $reportNote = if ($d.ReportError) { "Couldn't read the battery report: $($d.ReportError)" } else { $null }

            if (-not $d.HasBattery) {
                $batteryStats.Visibility = "Collapsed"
                Set-SysText $batteryStatusText "No battery detected."
                Set-SysPanelMessage $batteryStatusPanel "No battery detected. This page is for laptops." "WarningBrush"
                Set-SysPanelMessage $batteryHistoryPanel "Nothing to show."
                Set-ReadyStatus
                return
            }

            $healthColor = if (-not $d.HealthPct) { "FgBrush" }
                           elseif ($d.HealthPct -ge 80) { "SuccessBrush" }
                           elseif ($d.HealthPct -ge 50) { "WarningBrush" }
                           else { "DangerBrush" }

            # ── Stat strip ──
            $batteryStats.Visibility = "Visible"
            Set-SysText (Find "BatStatCharge") "$($d.ChargePercent)%" "FgBrush"
            $wearCell = Find "BatStatWear"
            if ($d.DesignCap) {
                Set-SysText (Find "BatStatDesign") "$([math]::Round($d.DesignCap / 1000, 2)) Wh" "FgBrush"
                Set-SysText (Find "BatStatFull")   "$([math]::Round($d.FullChargeCap / 1000, 2)) Wh" "FgBrush"
                $wearPct = if ($d.HealthPct) { "$([math]::Round(100 - $d.HealthPct, 1))%" } else { [string][char]0x2014 }
                Set-SysText $wearCell $wearPct $healthColor
                $wearCell.ToolTip = "$([math]::Round(($d.DesignCap - $d.FullChargeCap) / 1000, 2)) Wh less than when new"
            } else {
                foreach ($n in @("BatStatDesign", "BatStatFull")) { Set-SysText (Find $n) ([string][char]0x2014) "MutedText" }
                Set-SysText $wearCell ([string][char]0x2014) "MutedText"
                $wearCell.ToolTip = $null
            }
            Set-SysText (Find "BatStatCycles") $(if ($d.CycleCount) { [string]$d.CycleCount } else { [string][char]0x2014 }) "FgBrush"

            if ($reportNote) { Set-SysText $batteryStatusText $reportNote "DangerBrush" }
            elseif (-not $d.DesignCap) { Set-SysText $batteryStatusText "Capacity and history need the full report: run Scy as administrator." "WarningBrush" }
            else { Set-SysText $batteryStatusText ("Battery report read at " + (Get-Date).ToString("HH:mm") + ".") }

            # ── Status card ──
            $batteryStatusPanel.Children.Clear()
            $statusBrush = switch ($d.StatusCode) {
                5 { "DangerBrush" }; 4 { "WarningBrush" }
                3 { "SuccessBrush" }; 6 { "AccentBrush" }; 7 { "AccentBrush" }; 8 { "AccentBrush" }; 9 { "AccentBrush" }
                default { "FgBrush" }
            }
            $batteryStatusPanel.Children.Add((New-SysRow "Status"         $d.StatusText  $statusBrush)) | Out-Null
            $batteryStatusPanel.Children.Add((New-SysRow "Time remaining" $d.RuntimeText -Mono)) | Out-Null
            if ($d.HealthPct) {
                $ratingText = if ($d.HealthPct -ge 90) { "Excellent" }
                              elseif ($d.HealthPct -ge 80) { "Good" }
                              elseif ($d.HealthPct -ge 60) { "Fair" }
                              elseif ($d.HealthPct -ge 40) { "Poor" }
                              else { "Replace soon" }
                $batteryStatusPanel.Children.Add((New-SysRow "Health" "$ratingText ($($d.HealthPct)% of original capacity)" $healthColor)) | Out-Null
            }
            $batteryStatusPanel.Children.Add((New-SysRow "Chemistry"      $d.Chemistry)) | Out-Null
            if ($d.DeviceID) {
                $batteryStatusPanel.Children.Add((New-SysRow "Device ID"  $d.DeviceID "MutedText" -Mono)) | Out-Null
            }
            Close-SysRows $batteryStatusPanel

            # ── History table ──
            if ($d.HistoryData.Count -gt 0) {
                $batteryHistoryPanel.Children.Clear()
                $widths = @("*", 110, 80)
                $hCharge = New-SysText "Charge" "MutedText" -Size 11.5
                $hCharge.TextAlignment = "Right"
                $batteryHistoryPanel.Children.Add((New-SysTableRow @((New-SysText "Time" "MutedText" -Size 11.5), (New-SysText "Source" "MutedText" -Size 11.5), $hCharge) $widths)) | Out-Null
                foreach ($entry in $d.HistoryData) {
                    $timeStr = $entry.Time
                    try { $timeStr = ([datetime]::Parse($entry.Time)).ToString("yyyy-MM-dd HH:mm") } catch { }
                    $pill   = New-SysPill $entry.Source $(if ($entry.Source -eq "AC") { "SuccessBrush" } else { "WarningBrush" })
                    $charge = New-SysText "$($entry.Pct)%" -Mono
                    $charge.TextAlignment = "Right"
                    $batteryHistoryPanel.Children.Add((New-SysTableRow @((New-SysText $timeStr -Mono), $pill, $charge) $widths)) | Out-Null
                }
                Close-SysRows $batteryHistoryPanel
            } else {
                Set-SysPanelMessage $batteryHistoryPanel $(if ($reportNote) { $reportNote } else { "No usage history available (run Scy as administrator for the full report)." }) $(if ($reportNote) { "DangerBrush" } else { "MutedText" })
            }

            Set-ReadyStatus
        } | Out-Null
}

(Find "BtnBatteryRefresh").Add_Click({ Populate-BatteryInfo })
