# ── Updates Tab ──────────────────────────────────────────────────
$outputUpdates     = Find "OutputUpdates"
$updateStatusDot   = Find "UpdateStatusDot"
$updateStatusTitle = Find "UpdateStatusTitle"
$updateStatusSub   = Find "UpdateStatusSub"
$updatePkgPanel    = Find "UpdatePkgStackPanel"
$updatePkgCount    = Find "UpdatePkgCountLabel"
$updateTableHeader = Find "UpdateTableHeader"
$updateEmptyText   = Find "UpdateEmptyText"
$updateProgressBorder = Find "UpdateProgressBorder"
$updateProgressBar    = Find "UpdateProgressBar"
$updateProgressLabel  = Find "UpdateProgressLabel"

# Table rows: checkbox | name | id | installed | available | status pill.
# The header in Scy.xaml (UpdateTableHeader) uses the same widths.
$script:updateColumns   = @(25, "2*", "2*", "1*", "1*", 96)
$script:updateRowStatus = @{}   # package Id -> the row's status cell (holds the pill)
$script:updateFailText  = @{}   # package Id -> winget's failure text (pill tooltip)

# Rows present: show the column header. None: show $Empty in the card instead
# (muted, or DangerBrush for the error state).
function Set-UpdateListState {
    param([string]$Empty = "", [string]$Brush = "MutedText")
    $has = $updatePkgPanel.Children.Count -gt 0
    $updateTableHeader.Visibility = if ($has) { "Visible" } else { "Collapsed" }
    $updateEmptyText.Visibility   = if ($has) { "Collapsed" } else { "Visible" }
    if ($Empty) { $updateEmptyText.Text = $Empty }
    $updateEmptyText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

function New-UpdateRow {
    param($Pkg)
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style       = $window.Resources["CleanCheckBox"]
    $cb.HorizontalAlignment = "Left"
    $cb.IsChecked   = $true
    $cb.Tag         = [string]$Pkg.Id
    $cb.DataContext = $Pkg   # what's left after an update run is rebuilt from this
    $status = New-Object System.Windows.Controls.Border
    $row = New-AppsTableRow -Widths $script:updateColumns -Cells @(
        $cb, (New-AppsText $Pkg.Name), (New-AppsText $Pkg.Id "MutedText" -Mono),
        (New-AppsText $Pkg.Version "SubTextBrush" -Mono), (New-AppsText $Pkg.Available -Mono), $status)
    $row.Tag = $cb
    $script:updateRowStatus[[string]$Pkg.Id] = $status
    return $row
}

# Put a status pill on a package's row (no-op when the package has no row)
function Set-UpdateRowStatus {
    param([string]$Id, [string]$Text, [string]$Brush, [string]$Tip = "")
    $cell = $script:updateRowStatus[$Id]
    if (-not $cell) { return }
    $cell.Child   = New-AppsPill $Text $Brush
    $cell.ToolTip = if ($Tip) { $Tip } else { $null }
}

function Set-UpdateBadge {
    param([string]$State, [int]$Count = 0, [string]$Message = "")
    $dot = switch ($State) { "checking" { "WarningBrush" } "available" { "WarningBrush" } "error" { "DangerBrush" } default { "SuccessBrush" } }
    $updateStatusDot.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, $dot)
    switch ($State) {
        "checking" {
            $updateStatusTitle.Text = "Checking..."
            $updateStatusSub.Text   = "Looking for newer versions of your apps"
            $updatePkgCount.Text    = ""
            Set-UpdateListState "Checking for updates..."
        }
        "available" {
            $updateStatusTitle.Text = if ($Count -eq 1) { "1 update available" } else { "$Count updates available" }
            $updateStatusSub.Text   = "Check the ones you want and press Install selected, or use Update all"
        }
        "uptodate" {
            $updateStatusTitle.Text = "Up to date"
            $updateStatusSub.Text   = "All apps are up to date"
            $updatePkgCount.Text    = ""
            Set-UpdateListState "Nothing to update. All apps are up to date."
        }
        "updated" {
            $updateStatusTitle.Text = "Updated"
            $updateStatusSub.Text   = "Press Check for updates to confirm everything is current"
            $updatePkgCount.Text    = ""
            Set-UpdateListState "Nothing left to update."
        }
        "error" {
            $updateStatusTitle.Text = "Couldn't check for updates"
            $updateStatusSub.Text   = "Press Check for updates to try again"
            $updatePkgCount.Text    = ""
            $updatePkgPanel.Children.Clear()
            $script:updateRowStatus = @{}
            Set-UpdateListState $Message "DangerBrush"
        }
    }
}

# Glyphs built from code points so this block stays ASCII-only.
$script:_uCheck   = [string][char]0x2714
$script:_uCross   = [string][char]0x2716
$script:_uRun     = [string][char]0x25B6
$script:_uRule    = ([string][char]0x2500) * 60
$script:_uSepPat  = '^[-' + [char]0x2500 + ']{5,}'
$script:_uBarPat  = '[' + [char]0x2588 + [char]0x2592 + ']'

# One winget operation at a time; the buttons ignore clicks while one runs.
$script:updatesBusy = $false

function Start-UpdatesOutput([string]$Title) {
    Write-Output-Box $outputUpdates ("`r`n" + $script:_uRun + " " + $Title + "`r`n" + $script:_uRule) -Clear
}

function Add-UpdatesOutput([string]$Text) {
    $outputUpdates.AppendText($Text + "`r`n")
    $outputUpdates.ScrollToEnd()
}

function Set-UpdatesStatus([string]$Text) {
    $footerStatus.Text          = "Scy - " + $Text
}

# Fill the selectable package list and the status badge from a check result.
function Show-UpdateResults {
    param([object[]]$Packages, [int]$Summary)
    $updatePkgPanel.Children.Clear()
    $script:updateRowStatus = @{}

    # Plain loops: this runs inside job callbacks, where pipelines are slow
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($pkg in $Packages) {
        $updatePkgPanel.Children.Add((New-UpdateRow $pkg)) | Out-Null
        $names.Add([string]$pkg.Name)
    }

    # winget's summary line can report updates the table parser couldn't read
    $count = if ($Packages.Count -gt 0) { $Packages.Count } else { $Summary }
    if (Get-Command Set-ScyHomeFact -ErrorAction SilentlyContinue) {
        Set-ScyHomeFact -Key "updates" -Value @{ Count = [int]$count; Names = [string[]]$names.ToArray() }
    }
    if ($count -eq 0) { Set-UpdateBadge "uptodate"; return }

    Set-UpdateBadge "available" $count
    $plural = if ($count -ne 1) { "s" } else { "" }
    $updatePkgCount.Text = "$count update$plural"
    Set-UpdateListState "winget lists $count update$plural that Scy couldn't read. Press Show output for details."
}

# Shared OnLine handler for the install/upgrade jobs. Messages are hashtables:
#   Kind 'line'  - a cleaned output line; Replace overwrites the previous progress bar line
#   Kind 'start' - package $Index of $Total is starting
#   Kind 'done'  - package finished; Ok / Code
$script:onUpdatesJobLine = {
    param($m, $ctx)
    switch ($m.Kind) {
        'line' {
            if ($m.Replace) {
                $txt   = $outputUpdates.Text
                $cutAt = $txt.LastIndexOf("`r`n", [Math]::Max(0, $txt.Length - 3))
                if ($cutAt -ge 0) { $outputUpdates.Text = $txt.Substring(0, $cutAt + 2) }
            }
            Add-UpdatesOutput $m.Text
        }
        'start' {
            Set-UpdatesStatus ("Installing " + $m.Id + "...")
            $updateProgressLabel.Text = "Installing $($m.Index) of $($m.Total): $($m.Id)"
            # "Update all" only learns the total once its listing is done
            $updateProgressBar.IsIndeterminate = $false
            $updateProgressBar.Maximum         = $m.Total
            Set-UpdateRowStatus ([string]$m.Id) "Installing" "WarningBrush"
        }
        'done' {
            $w = Get-WingetResult $m.Code
            if ($w.Ok) {
                if ($ctx -and $null -ne $ctx.Updated) { $ctx.Updated.Add([string]$m.Id) }
                Add-UpdatesOutput ("$($script:_uCheck) $($m.Id): $($w.Text)")
                Set-UpdateRowStatus ([string]$m.Id) "Updated" "SuccessBrush" $w.Text
            } else {
                if ($ctx -and $null -ne $ctx.Failed) { $ctx.Failed.Add([string]$m.Id) }
                Add-UpdatesOutput ("$($script:_uCross) $($m.Id) failed: $($w.Text)")
                $script:updateFailText[[string]$m.Id] = [string]$w.Text
                Set-UpdateRowStatus ([string]$m.Id) "Failed" "DangerBrush" $w.Text
            }
            $updateProgressBar.Value = $m.Index
        }
    }
}

# Streams one winget invocation's output through $emit. Defined as text so it
# can be handed to the worker runspace (functions don't cross runspaces).
$script:wingetStreamFn = @'
function Invoke-WingetStreamed {
    param([string[]]$WingetArgs, $Emit, [string]$BarPattern)
    $hasProgress = $false
    & winget @WingetArgs 2>&1 | ForEach-Object {
        $line = (([string]$_) -replace '\x1b\[[0-9;]*[A-Za-z]', '') -replace '\r', ''
        if ($line -match '^\s*[-\\|/]\s*$' -or $line.Trim() -eq '') { return }
        $isBar = $line -match $BarPattern
        $text  = if ($isBar) { "  " + $line.Trim() } else { $line }
        & $Emit @{ Kind = 'line'; Text = $text; Replace = ($isBar -and $hasProgress) }
        $hasProgress = $isBar
    }
    return $LASTEXITCODE
}
'@

# Parse `winget upgrade` output into packages, table by table: the main list and
# the "needs explicit targeting" list each get column positions from their own
# header. Column starts are where the header words begin; winget's upgrade tables
# are always Name, Id, Version, Available, Source in that order, so this works in
# any UI language and with single-space gaps in narrow tables.
# Runs inside the check job (its text is handed over), and is unit-tested.
function ConvertFrom-WingetUpgradeOutput {
    param([string[]]$Lines, [string]$SeparatorPattern)
    $raw          = @($Lines)
    $packages     = @()
    $seenIds      = @{}
    $summaryCount = 0
    $seenTable    = $false
    $i = 0
    while ($i -lt $raw.Count) {
        $line = ([string]$raw[$i]) -replace '\r', ''
        if ($i -gt 0 -and $line -match $SeparatorPattern) {
            $seenTable = $true
            $hdr  = ([string]$raw[$i - 1]) -replace '\r', ''
            $cols = @(0)
            for ($c = 1; $c -lt $hdr.Length; $c++) {
                if ($hdr[$c] -ne ' ' -and $hdr[$c - 1] -eq ' ') { $cols += $c }
            }
            $nameCol  = 0
            $idCol    = if ($cols.Count -gt 1) { $cols[1] } else { -1 }
            $verCol   = if ($cols.Count -gt 2) { $cols[2] } else { -1 }
            $availCol = if ($cols.Count -gt 3) { $cols[3] } else { -1 }

            # Rows run until a blank line, a summary line or another separator
            $i++
            while ($i -lt $raw.Count) {
                $row = (([string]$raw[$i]).TrimEnd()) -replace '\r', ''
                if ($row.Trim() -eq '' -or $row -match '^\s*\d+\s' -or $row -match $SeparatorPattern) { break }
                $i++

                if ($idCol -gt 0 -and $row.Length -gt $idCol) {
                    $name  = $row.Substring($nameCol, [Math]::Min($idCol, $row.Length) - $nameCol).Trim()
                    $idEnd = if ($verCol -gt 0) { [Math]::Min($verCol, $row.Length) } else { $row.Length }
                    $id    = $row.Substring($idCol, $idEnd - $idCol).Trim()
                    $ver   = if ($verCol -gt 0 -and $row.Length -gt $verCol) {
                        $vEnd = if ($availCol -gt 0) { [Math]::Min($availCol, $row.Length) } else { $row.Length }
                        $row.Substring($verCol, $vEnd - $verCol).Trim()
                    } else { '?' }
                    # First word only: version strings never contain spaces, and this
                    # stays right even if the Source column doesn't line up exactly
                    $avail = if ($availCol -gt 0 -and $row.Length -gt $availCol) {
                        $row.Substring($availCol).Trim() -replace '\s.*$', ''
                    } else { '?' }
                } else {
                    $parts = @($row -split '\s{2,}' | Where-Object { $_ -ne '' })
                    if ($parts.Count -lt 2) { continue }
                    $name = $parts[0]; $id = $parts[1]
                    $ver   = if ($parts.Count -gt 2) { $parts[2] } else { '?' }
                    $avail = if ($parts.Count -gt 3) { $parts[3] } else { '?' }
                }

                # Notice sentences that run straight into a table have spaces in the "Id" slice
                if ($name -ne '' -and $name -ne 'Name' -and $id -ne '' -and $id -notmatch '\s' -and -not $seenIds.ContainsKey($id)) {
                    $seenIds[$id] = $true
                    $packages += [PSCustomObject]@{ Name = $name; Id = $id; Version = $ver; Available = $avail }
                }
            }
            continue
        }
        # The first number-led line after a table is its count ("9 upgrades available.")
        if ($seenTable -and $summaryCount -eq 0 -and $line -match '^\s*(\d+)\s') { $summaryCount = [int]$Matches[1] }
        $i++
    }
    return @{ Packages = $packages; Summary = $summaryCount }
}

# What a `winget upgrade` listing means, so a failed run (unreachable source,
# broken winget) never reads as "up to date". $Found = updates the parser read.
#   ok      - trust the list (empty = up to date)
#   partial - winget reported a problem but still listed updates
#   error   - nothing usable; Message is winget's own error line
# Runs inside the "Update all" job too (its text is handed over), and is unit-tested.
function Get-UpdateCheckOutcome {
    param([int]$ExitCode, [string[]]$Lines, [int]$Found)
    $text = @($Lines | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' -and $_ -notmatch '^[-\\|/]$' })
    # shortcut: English text only; localized winget is judged on its exit code alone
    $sourceFailed = @($text | Where-Object { $_ -match 'Failed when searching source' })
    # 0x8A150014 "no installed package found" is one way winget says there's nothing to upgrade
    $clean = $ExitCode -eq 0 -or ('{0:X8}' -f $ExitCode) -eq '8A150014'
    if ($clean -and $sourceFailed.Count -eq 0) { return @{ State = 'ok'; Message = '' } }
    # Best line: the source failure, else winget's "0x8a15... : reason" line, else its first line
    $hexLine = @($text | Where-Object { $_ -match '^0x[0-9a-f]{8}\b' })
    $msg = if ($sourceFailed.Count) { $sourceFailed[0] } elseif ($hexLine.Count) { $hexLine[-1] } elseif ($text.Count) { $text[0] } else { 'winget exit code 0x' + ('{0:X8}' -f $ExitCode) }
    return @{ State = $(if ($Found -gt 0) { 'partial' } else { 'error' }); Message = $msg }
}

(Find "BtnCheckUpdates").Add_Click({
    if ($script:updatesBusy) { return }
    $script:updatesBusy = $true
    Set-UpdatesStatus "Checking for updates..."
    $updatePkgPanel.Children.Clear()
    $script:updateRowStatus = @{}
    Set-UpdateBadge "checking"
    Start-UpdatesOutput "Running: winget upgrade"

    Start-ScyJob `
        -Variables @{ sepPat = $script:_uSepPat; parseFn = "function ConvertFrom-WingetUpgradeOutput {${function:ConvertFrom-WingetUpgradeOutput}}" } `
        -Work {
            param($emit)
            # (The WinGet PowerShell module was tried here, but its IsUpdateAvailable
            # flag skipped real updates, so the CLI stays the source.)
            . ([scriptblock]::Create($parseFn))
            $raw = @(winget upgrade --accept-source-agreements 2>&1 | ForEach-Object {
                ([string]$_) -replace '\x1b\[[0-9;]*[A-Za-z]', ''
            })
            $code   = $LASTEXITCODE
            $parsed = ConvertFrom-WingetUpgradeOutput -Lines $raw -SeparatorPattern $sepPat
            return @{ Raw = $raw; ExitCode = $code; Packages = $parsed.Packages; Summary = $parsed.Summary }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $script:updatesBusy = $false
            Set-ReadyStatus
            if ($err) {
                Add-UpdatesOutput ("$($script:_uCross) " + $err.Exception.Message)
                Set-UpdateBadge "error" -Message "winget could not be run. Is App Installer installed?"
                return
            }
            Add-UpdatesOutput ($result.Raw -join "`r`n")
            $found = [Math]::Max(@($result.Packages).Count, [int]$result.Summary)
            $check = Get-UpdateCheckOutcome -ExitCode $result.ExitCode -Lines @($result.Raw) -Found $found
            if ($check.State -eq 'error') {
                Add-UpdatesOutput "`r`n$($script:_uCross) $($check.Message)"
                Set-UpdateBadge "error" -Message $check.Message
                return
            }
            Add-UpdatesOutput "`r`n$($script:_uCheck) Done."
            Show-UpdateResults -Packages @($result.Packages) -Summary $result.Summary
            if ($check.State -eq 'partial') {
                $updateStatusSub.Text = "winget reported a problem, so this list may be incomplete: " + $check.Message
            }
        } | Out-Null
})

# Each row's Tag is its CheckBox (see New-UpdateRow)
(Find "BtnSelectAllUpdates").Add_Click({
    foreach ($row in $updatePkgPanel.Children) {
        if ($row.Tag -is [System.Windows.Controls.CheckBox]) { $row.Tag.IsChecked = $true }
    }
})

(Find "BtnDeselectAllUpdates").Add_Click({
    foreach ($row in $updatePkgPanel.Children) {
        if ($row.Tag -is [System.Windows.Controls.CheckBox]) { $row.Tag.IsChecked = $false }
    }
})

(Find "BtnInstallUpdates").Add_Click({
    if ($script:updatesBusy) { return }
    $selected = @(foreach ($row in $updatePkgPanel.Children) { if ($row.Tag -is [System.Windows.Controls.CheckBox] -and $row.Tag.IsChecked) { $row.Tag } })
    if ($selected.Count -eq 0) {
        Show-ThemedDialog "No updates selected." "Info" "OK" "Information"
        return
    }
    $confirm = Show-ThemedDialog "Install $($selected.Count) update$(if($selected.Count -ne 1){'s'})? This may take a while." "Confirm" "YesNo" "Question"
    if ($confirm -ne "Yes") { return }

    $pkgIds = @($selected | ForEach-Object { [string]$_.Tag })
    Start-UpdatesOutput "Installing $($pkgIds.Count) selected update(s)..."
    Start-UpdatesRun -PkgIds $pkgIds
})

(Find "BtnUpdateAll").Add_Click({
    if ($script:updatesBusy) { return }
    Start-UpdatesOutput "Updating all packages, one by one..."
    Start-UpdatesRun
})

# Upgrade packages one at a time by exact ID so every result is checked:
# `winget upgrade --all` silently skips the packages that "require explicit
# targeting" (which the list shows) and still exits 0. With no IDs ("Update
# all") the job lists the available updates first, like "Check for updates".
function Start-UpdatesRun {
    param([string[]]$PkgIds = @())
    $script:updatesBusy = $true
    $script:updateFailText = @{}
    Set-UpdatesStatus "Installing updates..."
    Show-ScyProgress -Border $updateProgressBorder -Bar $updateProgressBar -Label $updateProgressLabel `
                     -Text "Installing updates..." -Value $null

    Start-ScyJob `
        -Variables @{ pkgIds = $PkgIds; barPat = $script:_uBarPat; sepPat = $script:_uSepPat; streamFn = $script:wingetStreamFn
                      parseFn   = "function ConvertFrom-WingetUpgradeOutput {${function:ConvertFrom-WingetUpgradeOutput}}"
                      outcomeFn = "function Get-UpdateCheckOutcome {${function:Get-UpdateCheckOutcome}}" } `
        -Context   @{ Updated = [System.Collections.Generic.List[string]]::new(); Failed = [System.Collections.Generic.List[string]]::new() } `
        -Work {
            param($emit)
            . ([scriptblock]::Create($streamFn))
            $all = $pkgIds.Count -eq 0
            $listed = @()
            if ($all) {
                . ([scriptblock]::Create($parseFn))
                . ([scriptblock]::Create($outcomeFn))
                & $emit @{ Kind = 'line'; Text = 'Running: winget upgrade' }
                $raw = @(winget upgrade --accept-source-agreements 2>&1 | ForEach-Object {
                    ([string]$_) -replace '\x1b\[[0-9;]*[A-Za-z]', ''
                })
                $code   = $LASTEXITCODE
                $parsed = ConvertFrom-WingetUpgradeOutput -Lines $raw -SeparatorPattern $sepPat
                $listed = @($parsed.Packages)
                $check  = Get-UpdateCheckOutcome -ExitCode $code -Lines $raw -Found ([Math]::Max($listed.Count, [int]$parsed.Summary))
                if ($check.State -eq 'error') { return @{ CheckError = $check.Message } }
                if ($listed.Count -eq 0 -and $parsed.Summary -gt 0) {
                    return @{ CheckError = "winget lists $($parsed.Summary) update(s) Scy couldn't read. Press Show output for details." }
                }
                if ($check.State -eq 'partial') {
                    & $emit @{ Kind = 'line'; Text = "! winget reported a problem, so the list may be incomplete: $($check.Message)" }
                }
                $pkgIds = @($listed | ForEach-Object { $_.Id })
            }
            $total = $pkgIds.Count; $i = 0
            foreach ($pkgId in $pkgIds) {
                $i++
                & $emit @{ Kind = 'start'; Id = $pkgId; Index = $i; Total = $total }
                $code = Invoke-WingetStreamed -Emit $emit -BarPattern $barPat -WingetArgs @(
                    'upgrade', '--id', $pkgId, '--exact', '--accept-package-agreements', '--accept-source-agreements')
                # Success is judged on the UI side (Get-WingetResult): "already up to date" isn't a failure
                & $emit @{ Kind = 'done'; Id = $pkgId; Index = $i; Code = $code }
            }
            return @{ Total = $total; All = $all; Listed = $listed }
        } `
        -OnLine $script:onUpdatesJobLine `
        -OnComplete {
            param($result, $err, $ctx)
            $script:updatesBusy = $false
            Hide-ScyProgress $updateProgressBorder $updateProgressBar
            Set-ReadyStatus
            $hasRecent = [bool](Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue)
            if ($err -or $result.CheckError) {
                $msg = if ($err) { $err.Exception.Message } else { $result.CheckError }
                Add-UpdatesOutput ("$($script:_uCross) " + $msg)
                if ($result.CheckError) { Set-UpdateBadge "error" -Message $msg }
                if ($hasRecent) { Add-ScyHomeRecent -Title "Updates failed" -Detail $msg -Kind warn }
                return
            }

            if ($result.Total -eq 0) {   # "Update all" found nothing to update
                Add-UpdatesOutput "`r`n$($script:_uCheck) Nothing to update."
                Show-UpdateResults -Packages @() -Summary 0
                return
            }

            # Only what winget confirmed leaves the list; failed and unselected updates stay
            $updated   = @($ctx.Updated)
            # Plain loops: pipelines are slow inside job callbacks
            $pending   = if ($result.All) { @($result.Listed) } else { @(foreach ($row in $updatePkgPanel.Children) { if ($row.Tag) { $row.Tag.DataContext } }) }
            $remaining = @(foreach ($p in $pending) { if ($p -and $updated -notcontains [string]$p.Id) { $p } })
            $failed    = $ctx.Failed.Count
            $summary   = "Updated $($updated.Count)" + $(if ($failed -gt 0) { ", $failed failed" } else { "" })
            Add-UpdatesOutput ("`r`n" + $(if ($failed -gt 0) { $script:_uCross } else { $script:_uCheck }) + " $summary.")
            Show-UpdateResults -Packages $remaining -Summary 0
            # The rebuilt list keeps failed updates; keep their Failed pill (tooltip = winget's reason)
            foreach ($id in $ctx.Failed) { Set-UpdateRowStatus $id "Failed" "DangerBrush" $script:updateFailText[$id] }
            if ($remaining.Count -gt 0) {
                $updateStatusSub.Text = "$summary. The rest are still listed."
            } else {
                Set-UpdateBadge "updated"
                $updateStatusSub.Text = "$summary. Press Check for updates to confirm."
            }
            Show-ScyToast -Title "Scy" -Body "Updates finished: $summary."
            if ($hasRecent) {
                $detail = if ($failed -gt 0) { "Not updated: " + (@($ctx.Failed) -join ", ") } else { $updated -join ", " }
                Add-ScyHomeRecent -Title $summary -Detail $detail -Kind $(if ($failed -gt 0) { "warn" } else { "ok" })
            }
        } | Out-Null
}
