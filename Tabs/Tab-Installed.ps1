# ── Apps > Installed ──────────────────────────────────────────────
# One scan feeds both jobs this pane does: list what's installed (for export
# or copy) and uninstall a selection. Scanning is async and the rows render in
# batches (Invoke-ExportRenderBatch) - ~4k rows at once froze the UI thread.
$exportResultsPanel  = Find "ExportResultsPanel"
$exportStatus        = Find "ExportStatus"
$exportSummary       = Find "ExportSummary"
$exportFilterCount   = Find "ExportFilterCount"
$exportFilterBox     = Find "ExportFilterBox"
$exportFilterPlaceholder = Find "ExportFilterPlaceholder"
$exportFilterClear   = Find "ExportFilterClear"
$btnExportScan       = Find "BtnExportScan"
$btnExport           = Find "BtnExport"
$btnExportCopy       = Find "BtnExportCopy"

# Row column widths; the header in Scy.xaml (PkgListBorder) uses the same
$script:installedColumns = @(25, "3*", "2*", "1.5*", "1*")

# Store scan results on the panel's Tag so they survive across runspace boundaries
# Tag = @{ Software = [array]; Rows = [arraylist] }
$exportResultsPanel.Tag = @{ Software = @(); Rows = @() }

# ── Filter placeholder ────────────────────────────────────────────
$exportFilterBox.Add_GotFocus({  $exportFilterPlaceholder.Visibility = "Collapsed" })
$exportFilterBox.Add_LostFocus({
    if ([string]::IsNullOrWhiteSpace($exportFilterBox.Text)) {
        $exportFilterPlaceholder.Visibility = "Visible"
    }
})

# ── Live filter ──────────────────────────────────────────────────
$exportFilterBox.Add_TextChanged({
    $tagData = $exportResultsPanel.Tag
    if (-not $tagData -or -not $tagData.Rows) { return }
    $q = $exportFilterBox.Text.ToLower()
    $exportFilterClear.Visibility = if ($q) { "Visible" } else { "Collapsed" }
    $visible = 0
    foreach ($item in $tagData.Rows) {
        $show = ($q -eq '' -or $item.Tag.ToLower().Contains($q))
        $item.Border.Visibility = if ($show) { "Visible" } else { "Collapsed" }
        if ($show) { $visible++ }
    }
    $total = $tagData.Rows.Count
    (Find "ExportFilterEmpty").Visibility = if ($total -gt 0 -and $visible -eq 0) { "Visible" } else { "Collapsed" }
    if ($total -gt 0 -and $q -ne '') {
        $exportFilterCount.Text = "$visible of $total shown"
    } else {
        $exportFilterCount.Text = ""
    }
})
$exportFilterClear.Add_Click({
    $exportFilterBox.Text = ""
    $exportFilterBox.Focus()
})

# ── Scan ─────────────────────────────────────────────────────────
# The merged Installed list drives both uninstall and export, so keep the count
# label + Uninstall button in sync with the checked winget rows.
function Update-UninstallSelectionCount {
    $sel   = @($script:uninstallItems | Where-Object { $_.CheckBox.IsChecked -eq $true })
    $total = @($script:uninstallItems).Count
    $lbl   = Find "PkgCountLabel"
    if ($lbl) {
        $lbl.Text = if ($sel.Count -gt 0) { "$($sel.Count) of $total selected" } else { "$total apps" }
    }
    $btn = Find "BtnUninstallSelected"
    if ($btn) { $btn.IsEnabled = ($sel.Count -gt 0) }
}

$btnExportScan.Add_Click({
    Set-BusyStatus "Scanning installed apps..."
    $exportResultsPanel.Children.Clear()
    $exportResultsPanel.Children.Add((New-AppsEmptyText "Scanning winget and the registry...")) | Out-Null
    (Find "ExportFilterEmpty").Visibility = "Collapsed"
    $exportStatus.Text = "Scanning..."
    $exportSummary.Text = ""
    $exportResultsPanel.Tag = @{ Software = @(); Rows = @() }
    # Rows are rebuilt below; drop the old uninstall registrations
    $script:uninstallItems.Clear()
    (Find "BtnUninstallSelected").IsEnabled = $false

    # Disable buttons during scan
    $btnExport.IsEnabled = $false
    $btnExportCopy.IsEnabled = $false

    Start-ScyJob `
        -Work {
            param($emit)
            # Winget rows are keyed by Id (two apps can share a display name);
            # $byName lets registry entries merge into the matching winget row.
            $allSoftware = @{}
            $byName      = @{}

            # ── Winget list ──────────────────────────────────────
            # The CLI, not the WinGet PowerShell module: `winget list` shows the
            # installed display names, which the registry pass below merges on;
            # the module reports catalog names, so ~every app would show twice.
            try {
                $wingetOut = & winget list --accept-source-agreements 2>$null
                if ($wingetOut) {
                    $lines = @($wingetOut | ForEach-Object { ($_ -replace '\x1B\[[0-9;]*[mK]', '') -replace '\r', '' })

                    $sepIdx = -1
                    for ($i = 0; $i -lt $lines.Count; $i++) {
                        if ($lines[$i] -match '^-{10,}\s*$') { $sepIdx = $i; break }
                    }

                    if ($sepIdx -gt 0) {
                        $header    = $lines[$sepIdx - 1]
                        $colStarts = @(0)
                        for ($i = 1; $i -lt $header.Length; $i++) {
                            if ($header[$i] -ne ' ' -and $header[$i - 1] -eq ' ') { $colStarts += $i }
                        }

                        for ($r = $sepIdx + 1; $r -lt $lines.Count; $r++) {
                            $line = $lines[$r]
                            if ($line.Trim().Length -lt 2) { continue }

                            $vals = @()
                            for ($ci = 0; $ci -lt $colStarts.Count; $ci++) {
                                $cs = $colStarts[$ci]
                                if ($cs -ge $line.Length) { $vals += ''; continue }
                                $ce = if ($ci + 1 -lt $colStarts.Count) { $colStarts[$ci + 1] } else { $line.Length }
                                $ce = [Math]::Min($ce, $line.Length)
                                $vals += $line.Substring($cs, $ce - $cs).TrimEnd()
                            }

                            $name    = if ($vals.Count -ge 1) { $vals[0].Trim() } else { "" }
                            $id      = if ($vals.Count -ge 2) { $vals[1].Trim() } else { "" }
                            $version = if ($vals.Count -ge 3) { $vals[2].Trim() } else { "" }

                            if ($name -and $name -ne "Name" -and $name -notmatch '^-+$') {
                                $key = if ($id) { "id:" + $id.ToLower() } else { "name:" + $name.ToLower() }
                                if (-not $allSoftware.ContainsKey($key)) {
                                    $obj = [PSCustomObject]@{
                                        Name    = $name
                                        Id      = $id
                                        Version = $version
                                        Source  = "Winget"
                                    }
                                    $allSoftware[$key] = $obj
                                    if (-not $byName.ContainsKey($name.ToLower())) { $byName[$name.ToLower()] = $obj }
                                }
                            }
                        }
                    }
                }
            } catch { }

            # ── Registry (traditional installs) ──────────────────
            $regPaths = @(
                "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
            )
            foreach ($path in $regPaths) {
                try {
                    # Skip what Programs & Features hides too: system components and
                    # updates/patches that belong to a parent product.
                    $items = Get-ItemProperty $path -ErrorAction SilentlyContinue |
                             Where-Object { $_.DisplayName -and $_.DisplayName.Trim() -ne "" -and
                                            $_.SystemComponent -ne 1 -and -not $_.ParentKeyName -and
                                            $_.ReleaseType -notin @('Update', 'Hotfix', 'Security Update') }
                    foreach ($item in $items) {
                        $name    = $item.DisplayName.Trim()
                        $version = if ($item.DisplayVersion) { $item.DisplayVersion.Trim() } else { "" }
                        $pub     = if ($item.Publisher) { $item.Publisher.Trim() } else { "" }
                        $key     = $name.ToLower()

                        if (-not $byName.ContainsKey($key)) {
                            $byName[$key] = $allSoftware["name:" + $key] = [PSCustomObject]@{
                                Name      = $name
                                Id        = ""
                                Version   = $version
                                Source    = "Registry"
                                Publisher = $pub
                                InstallDate     = if ($item.InstallDate) { $item.InstallDate } else { "" }
                                InstallLocation = if ($item.InstallLocation) { $item.InstallLocation } else { "" }
                            }
                        } else {
                            $existing = $byName[$key]
                            if (-not $existing.Publisher -and $pub) {
                                $existing | Add-Member -NotePropertyName "Publisher" -NotePropertyValue $pub -Force
                            }
                            if (-not $existing.InstallDate -and $item.InstallDate) {
                                $existing | Add-Member -NotePropertyName "InstallDate" -NotePropertyValue $item.InstallDate -Force
                            }
                            if (-not $existing.InstallLocation -and $item.InstallLocation) {
                                $existing | Add-Member -NotePropertyName "InstallLocation" -NotePropertyValue $item.InstallLocation -Force
                            }
                        }
                    }
                } catch { }
            }

            $sorted      = @($allSoftware.Values | Sort-Object Name)
            $wingetCount = @($sorted | Where-Object { $_.Source -eq "Winget" }).Count
            $regCount    = @($sorted | Where-Object { $_.Source -eq "Registry" }).Count

            return @{ Sorted = $sorted; WingetCount = $wingetCount; RegCount = $regCount }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $exportResultsPanel.Children.Clear()
            if ($err) {
                $exportStatus.Text = "Scan failed"
                $exportResultsPanel.Children.Add((New-AppsEmptyText "Couldn't scan installed apps: $($err.Exception.Message)" "DangerBrush")) | Out-Null
                Set-ReadyStatus
                return
            }
            if (@($result.Sorted).Count -eq 0) {
                $exportResultsPanel.Children.Add((New-AppsEmptyText "No installed apps found.")) | Out-Null
            }
            # (The column header is static in Scy.xaml.)

            # Each row costs ~12 New-Object; with several hundred apps, building
            # them all in this one dispatcher callback locks the UI for seconds.
            # Hand the list to a batched renderer that yields between chunks.
            $script:exportRows = [System.Collections.Generic.Queue[object]]::new()
            foreach ($a in $result.Sorted) { $script:exportRows.Enqueue($a) }
            $script:exportRowTracker = [System.Collections.ArrayList]::new()
            $script:exportSorted     = $result.Sorted
            $script:exportCounts     = @{ Winget = $result.WingetCount; Reg = $result.RegCount }
            Invoke-ExportRenderBatch

            # Feed the store's Install/Uninstall + "Installed" pill state from this
            # user-initiated scan (the store never runs winget on its own).
            if (Get-Command Set-StoreInstalledFromScan -EA SilentlyContinue) {
                Set-StoreInstalledFromScan $result.Sorted
            }
        } | Out-Null
})

# Render the installed list in chunks, yielding to the dispatcher between each
# so input/painting get a turn. Building all rows at once froze the window.
function Invoke-ExportRenderBatch {
    $rowTracker = $script:exportRowTracker
    $batch = 0
    while ($script:exportRows.Count -gt 0 -and $batch -lt 40) {
                $app = $script:exportRows.Dequeue()
                $batch++

                # Only winget-sourced apps can be uninstalled via winget; registry
                # rows still appear (export needs them) but aren't selectable.
                $isWinget = ($app.Source -eq "Winget")
                # winget shortens long IDs with a trailing ellipsis; those can't be targeted with --id
                $isTruncated = $isWinget -and $app.Id -and $app.Id.EndsWith([string][char]0x2026)
                $chk = New-Object System.Windows.Controls.CheckBox
                $chk.Style             = $window.Resources["CleanCheckBox"]
                $chk.VerticalAlignment = "Center"
                $chk.HorizontalAlignment = "Left"
                $chk.IsEnabled         = $isWinget -and -not $isTruncated
                if (-not $isWinget) {
                    $chk.Opacity = 0.35
                    $chk.ToolTip = "Only winget apps can be uninstalled from here"
                } elseif ($isTruncated) {
                    $chk.Opacity = 0.35
                    $chk.ToolTip = "winget shortened this app's ID - uninstall it from Windows Settings > Apps"
                }
                $chk.Add_Click({ Update-UninstallSelectionCount })

                $pub = if ($app.PSObject.Properties["Publisher"]) { $app.Publisher } else { "" }
                $srcBrush = if ($app.Source -eq "Winget") { "AccentBrush" } else { "MutedText" }
                $tName = New-AppsText $app.Name
                if ($app.Id) { $tName.ToolTip = $app.Id }
                # Columns match the static header in Scy.xaml: checkbox | name | publisher | version | source
                $border = New-AppsTableRow -Widths $script:installedColumns -Cells @(
                    $chk, $tName, (New-AppsText $pub "MutedText"),
                    (New-AppsText $app.Version -Mono), (New-AppsText $app.Source $srcBrush))
                $exportResultsPanel.Children.Add($border) | Out-Null

                $searchTag = "$($app.Name) $pub $($app.Version) $($app.Source)"
                $rowTracker.Add(@{ Border = $border; Tag = $searchTag }) | Out-Null

                # Register winget rows so the shared uninstall handler can act on them
                if ($isWinget) {
                    $script:uninstallItems.Add(@{
                        CheckBox = $chk; Border = $border; Name = $app.Name; Id = $app.Id
                    }) | Out-Null
                }
    }

    # More to do? Queue the next chunk and let the UI breathe first.
    if ($script:exportRows.Count -gt 0) {
        $exportStatus.Text = "Listing... ($($script:exportRowTracker.Count)/$($script:exportSorted.Count))"
        $window.Dispatcher.BeginInvoke(
            [action]{ Invoke-ExportRenderBatch },
            [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
        return
    }

    # Done: finalise once every row is in
    $exportResultsPanel.Tag = @{ Software = $script:exportSorted; Rows = $script:exportRowTracker }
    Update-UninstallSelectionCount

    $exportSummary.Text = "$($script:exportSorted.Count) programs found  ($($script:exportCounts.Winget) Winget, $($script:exportCounts.Reg) Registry-only)"
    $exportStatus.Text  = "Done"

    $btnExport.IsEnabled = $true
    $btnExportCopy.IsEnabled = $true

    Set-ReadyStatus
}

# ── Helper: build export data from panel Tag ─────────────────────
function Get-ExportData {
    $tagData = $exportResultsPanel.Tag
    if (-not $tagData -or -not $tagData.Software) { return @() }
    $tagData.Software | ForEach-Object {
        $obj = [ordered]@{
            Name    = $_.Name
            Version = $_.Version
            Source  = $_.Source
        }
        if ($_.PSObject.Properties["Id"] -and $_.Id)    { $obj["Id"] = $_.Id }
        if ($_.PSObject.Properties["Publisher"])          { $obj["Publisher"] = $_.Publisher }
        if ($_.PSObject.Properties["InstallDate"])       { $obj["InstallDate"] = $_.InstallDate }
        if ($_.PSObject.Properties["InstallLocation"])   { $obj["InstallLocation"] = $_.InstallLocation }
        [PSCustomObject]$obj
    }
}

# ── Export (JSON or CSV) ─────────────────────────────────────────
# One Export button: the format comes from the save dialog's file-type picker
# (the standard Windows pattern) rather than one button per format.
$btnExport.Add_Click({
    $data = Get-ExportData
    if (-not $data -or @($data).Count -eq 0) { return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter      = "JSON files (*.json)|*.json|CSV files (*.csv)|*.csv"
    $dlg.FilterIndex = 1
    $dlg.FileName    = "$($env:COMPUTERNAME)-installed-apps.json"
    $dlg.Title       = "Export installed apps"
    if ($dlg.ShowDialog()) {
        try {
            # FilterIndex is 1-based: 1 = JSON, 2 = CSV. Fall back to the
            # extension the user actually typed if it disagrees.
            $isCsv = ($dlg.FilterIndex -eq 2)
            if ([System.IO.Path]::GetExtension($dlg.FileName) -ieq ".csv") { $isCsv = $true }
            if ([System.IO.Path]::GetExtension($dlg.FileName) -ieq ".json") { $isCsv = $false }

            if ($isCsv) {
                $data | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
            } else {
                $json = $data | ConvertTo-Json -Depth 4
                [System.IO.File]::WriteAllText($dlg.FileName, $json, [System.Text.Encoding]::UTF8)
            }
            $exportStatus.Text = "Saved to $($dlg.FileName)"
        } catch {
            $exportStatus.Text = "Export failed: $_"
        }
    }
})

# ── Copy to clipboard ───────────────────────────────────────────
$capturedCopyBtn = $btnExportCopy
$btnExportCopy.Add_Click({
    $tagData = $exportResultsPanel.Tag
    if (-not $tagData -or -not $tagData.Software -or @($tagData.Software).Count -eq 0) { return }
    $lines = [System.Collections.ArrayList]::new()
    $lines.Add("Name`tVersion`tSource`tPublisher") | Out-Null
    foreach ($app in $tagData.Software) {
        $pub = if ($app.PSObject.Properties["Publisher"]) { $app.Publisher } else { "" }
        $lines.Add("$($app.Name)`t$($app.Version)`t$($app.Source)`t$pub") | Out-Null
    }
    [System.Windows.Clipboard]::SetText($lines -join "`r`n")
    $capturedCopyBtn.Content = "Copied!"
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(1.5)
    $t.Tag = $capturedCopyBtn
    $t.Add_Tick({
        $args[0].Tag.Content = "Copy"
        $args[0].Stop()
    })
    $t.Start()
}.GetNewClosure())


# ─────────────────────────────────────────────────────────────────
# Uninstall actions for the Installed list scanned above.
# The scan registers its winget-sourced rows into $script:uninstallItems;
# registry-only rows are listed but carry a disabled checkbox.
# ─────────────────────────────────────────────────────────────────
$uninstallResultsCard   = Find "UninstallResultsCard"
$uninstallResultsPanel  = Find "UninstallResultsPanel"
$uninstallResultsStatus = Find "UninstallResultsStatus"

$script:uninstallItems = [System.Collections.Generic.List[hashtable]]::new()


# One uninstall result: name | id | status pill
function New-ResultRow {
    param([string]$Name, [string]$Id, [bool]$Success)
    $pill = if ($Success) { New-AppsPill "Removed" "SuccessBrush" } else { New-AppsPill "Failed" "DangerBrush" }
    return New-AppsTableRow -Widths @("2*", "2*", 96) -Cells @(
        (New-AppsText $Name), (New-AppsText $Id "MutedText" -Mono), $pill)
}

# Only winget-sourced rows are uninstallable, and only visible (unfiltered) ones
# should be affected - registry rows carry a disabled checkbox.
(Find "BtnSelectAll").Add_Click({
    foreach ($item in $script:uninstallItems) {
        if ($item.CheckBox.IsEnabled -and $item.Border.Visibility -eq "Visible") { $item.CheckBox.IsChecked = $true }
    }
    if (Get-Command Update-UninstallSelectionCount -ErrorAction SilentlyContinue) { Update-UninstallSelectionCount }
})

(Find "BtnDeselectAll").Add_Click({
    foreach ($item in $script:uninstallItems) { $item.CheckBox.IsChecked = $false }
    if (Get-Command Update-UninstallSelectionCount -ErrorAction SilentlyContinue) { Update-UninstallSelectionCount }
})

(Find "BtnUninstallSelected").Add_Click({
    $selected = @($script:uninstallItems | Where-Object { $_.CheckBox.IsChecked -eq $true })
    if ($selected.Count -eq 0) {
        Show-ThemedDialog "No apps selected. Click a row or check the box to select apps." "Nothing selected" "OK" "Information"
        return
    }

    # Settings > Apps & groups > App behavior > "Skip confirmation for single-app uninstalls"
    $needsConfirm = -not ($selected.Count -eq 1 -and $script:skipSingleUninstallConfirm)
    if ($needsConfirm) {
        $list    = ($selected | ForEach-Object { "  - " + $_.Id }) -join "`n"
        $confirm = Show-ThemedDialog ("Uninstall " + [string]$selected.Count + " app(s)?`n`n" + $list) "Confirm uninstall" "YesNo" "Warning"
        if ($confirm -ne "Yes") { return }
    }

    # Shares the store's guard so two winget operations never run at once
    if ($script:installInProgress) {
        Show-ThemedDialog "Another install or uninstall is still running. Try again when it finishes." "Busy" "OK" "Information" | Out-Null
        return
    }
    $script:installInProgress = $true
    (Find "BtnUninstallSelected").IsEnabled = $false
    Set-BusyStatus "Uninstalling..."

    $uninstallResultsPanel.Children.Clear()
    $uninstallResultsStatus.Text = "Working..."
    $uninstallResultsCard.Visibility = "Visible"

    # winget runs in a background job; each finished app streams back as a result row
    $work = @($selected | ForEach-Object { @{ Name = [string]$_.Name; Id = [string]$_.Id } })
    Start-ScyJob `
        -Variables @{ items = $work } `
        -Context   @{ Total = $work.Count; Succeeded = [ref]0; Failed = [ref]0
                      Names = @($work | ForEach-Object { $_.Name }); Ids = @($work | ForEach-Object { $_.Id }) } `
        -Work {
            param($emit)
            $i = 0
            foreach ($item in $items) {
                $i++
                & $emit @{ Kind = 'start'; Name = $item.Name; Index = $i }
                & winget uninstall --id $item.Id --exact --silent --accept-source-agreements 2>&1 | Out-Null
                & $emit @{ Kind = 'done'; Name = $item.Name; Id = $item.Id; Index = $i; Code = $LASTEXITCODE }
            }
        } `
        -OnLine {
            param($m, $ctx)
            if ($m.Kind -eq 'start') {
                $uninstallResultsStatus.Text = "Removing " + $m.Name + " (" + $m.Index + " of " + $ctx.Total + ")..."
                return
            }
            $w = Get-WingetResult $m.Code
            if ($w.Ok) { $ctx.Succeeded.Value++ } else { $ctx.Failed.Value++ }
            Write-ScyLog ("Uninstall " + $(if ($w.Ok) { "ok" } else { "FAILED (" + $w.Text + ")" }) + ": $($m.Name) ($($m.Id))") $(if ($w.Ok) { "INFO" } else { "ERROR" })
            $row = New-ResultRow $m.Name $m.Id $w.Ok
            if (-not $w.Ok) { $row.ToolTip = $w.Text }
            $uninstallResultsPanel.Children.Add($row) | Out-Null
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $script:installInProgress = $false
            Update-UninstallSelectionCount
            Set-ReadyStatus
            $succeeded = $ctx.Succeeded.Value; $failed = $ctx.Failed.Value
            if ($err) { $failed = $ctx.Total - $succeeded }

            if ($failed -gt 0) {
                $uninstallResultsStatus.Text = "$succeeded removed, $failed failed. Scan again to refresh the list."
            } else {
                $uninstallResultsStatus.Text = "$succeeded removed. Scan again to refresh the list."
            }
            if ($ctx.Total -gt 1) {
                Show-ScyToast -Title "Scy" -Body ("Uninstall complete: " + [string]$succeeded + " removed, " + [string]$failed + " failed.")
            }
            if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
                $title = if ($ctx.Total -gt 1) { "Uninstalled $succeeded of $($ctx.Total) apps" } elseif ($succeeded -eq 1) { "Uninstalled " + $ctx.Names[0] } else { "Couldn't uninstall " + $ctx.Names[0] }
                Add-ScyHomeRecent -Title $title -Detail ($ctx.Ids -join ", ") -Kind $(if ($failed -gt 0) { "warn" } else { "ok" })
            }
        } | Out-Null
})
