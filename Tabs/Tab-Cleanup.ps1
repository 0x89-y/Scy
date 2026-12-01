# ── Cleanup Tab ──────────────────────────────────────────────────

$cleanTempRows    = Find "CleanTempRows"
$cleanTempStatus  = Find "CleanTempStatus"
$cleanTempTotal   = Find "CleanTempTotal"
$recycleBinStatus = Find "RecycleBinStatus"
$recycleBinResult = Find "RecycleBinResult"
$recycleBinSize   = Find "RecycleBinSize"
$btnClean         = Find "BtnClean"
$cleanupProgressBorder = Find "CleanupProgressBorder"
$cleanupProgressBar    = Find "CleanupProgressBar"
$cleanupProgressLabel  = Find "CleanupProgressLabel"

$script:cleanScanData    = $null
$script:cleanCheckboxes  = @{}

function Format-Size {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return "{0:N1} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N0} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N0} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}


# Async so the recycle-bin walk (which can be slow) never blocks the UI thread.
# Triggered on demand by the Cleanup scan, not on tab entry.
function Update-RecycleBinSize {
    if (-not $recycleBinSize) { return }
    $recycleBinSize.Text       = "Checking..."
    $recycleBinSize.Visibility = "Visible"
    Start-ScyJob `
        -Work {
            param($emit)
            $size = 0L
            foreach ($drive in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
                $path = Join-Path $drive.Root '$Recycle.Bin'
                if (Test-Path $path) {
                    $sum = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
                             Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
                    if ($null -ne $sum) { $size += [long]$sum }
                }
            }
            return @{ Size = $size }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            if (-not $recycleBinSize) { return }
            if ($err -or $null -eq $result) { $recycleBinSize.Visibility = "Collapsed"; return }
            $recycleBinSize.Text       = if ([long]$result.Size -gt 0) { Format-Size ([long]$result.Size) } else { "Empty" }
            $recycleBinSize.Visibility = "Visible"
        } | Out-Null
}


# Cache folders of every Chromium profile (Default, Profile 1, Profile 2, ...)
function Get-ChromiumCachePaths {
    param([string]$UserData)
    if (-not (Test-Path -LiteralPath $UserData)) { return @() }
    @(Get-ChildItem -LiteralPath $UserData -Directory -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } |
      ForEach-Object {
          foreach ($sub in 'Cache', 'Code Cache', 'GPUCache') { Join-Path $_.FullName $sub }
      } | Where-Object { Test-Path -LiteralPath $_ })
}

function Get-CleanTargets {
    $ffPaths = @()
    $ffBase  = "$env:APPDATA\Mozilla\Firefox\Profiles"
    if (Test-Path $ffBase) {
        $ffPaths = @(Get-ChildItem $ffBase -Directory -ErrorAction SilentlyContinue |
                     ForEach-Object { Join-Path $_.FullName "cache2" } |
                     Where-Object { Test-Path $_ })
    }
    # Prefetch is deliberately absent: Windows rebuilds it, so clearing it only
    # slows the next boot and app launches.
    [ordered]@{
        "%TEMP%"              = @{ Paths = @($env:TEMP);                                                   DeleteSelf = $false }
        "%WINDIR%\Temp"       = @{ Paths = @("$env:WINDIR\Temp");                                          DeleteSelf = $false }
        "Windows Update"      = @{ Paths = @("$env:WINDIR\SoftwareDistribution\Download");                 DeleteSelf = $false }
        "Chrome Cache"        = @{ Paths = @(Get-ChromiumCachePaths "$env:LOCALAPPDATA\Google\Chrome\User Data"); DeleteSelf = $false }
        "Edge Cache"          = @{ Paths = @(Get-ChromiumCachePaths "$env:LOCALAPPDATA\Microsoft\Edge\User Data"); DeleteSelf = $false }
        "Firefox Cache"       = @{ Paths = $ffPaths;                                                       DeleteSelf = $true  }
        "Windows.old"         = @{ Paths = @("$env:SystemDrive\Windows.old");                              DeleteSelf = $true  }
    }
}

function Update-CleanTotal {
    if ($null -eq $script:cleanScanData) { return }
    $total = 0L
    foreach ($label in $script:cleanScanData.Keys) {
        $cb = $script:cleanCheckboxes[$label]
        if ($null -eq $cb -or $cb.IsChecked) {
            $total += $script:cleanScanData[$label].SizeBytes
        }
    }
    $cleanTempTotal.Text      = if ($total -gt 0) { Format-Size $total } else { "0 B" }
    $cleanTempStatus.Text     = "Found $(Format-Size $total) to free"
}

function New-PathRow {
    param([string]$Label, [long]$SizeBytes, [bool]$Alternate, [bool]$IsPreview, [bool]$ShowCheckbox = $false)

    $border              = New-Object System.Windows.Controls.Border
    $border.Background   = [System.Windows.Media.Brushes]::Transparent
    $border.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $border.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $border.CornerRadius = [System.Windows.CornerRadius]::new(0)
    $border.Padding      = [System.Windows.Thickness]::new(4, 9, 4, 9)
    $border.Margin       = [System.Windows.Thickness]::new(0)

    $grid = New-Object System.Windows.Controls.Grid

    $pathBlock              = New-Object System.Windows.Controls.TextBlock
    $pathBlock.Text         = $Label
    $pathBlock.FontSize     = 12
    $pathBlock.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
    $pathBlock.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $pathBlock.VerticalAlignment = [System.Windows.VerticalAlignment]::Center

    $sizeText  = if ($SizeBytes -gt 0) { Format-Size $SizeBytes } else { "-" }
    $sizeColorKey = if ($SizeBytes -gt 0) {
        if ($IsPreview) { "AccentBrush" } else { "FgBrush" }
    } else { "MutedText" }

    $sizeBlock            = New-Object System.Windows.Controls.TextBlock
    $sizeBlock.Text       = $sizeText
    $sizeBlock.FontSize   = 12
    $sizeBlock.FontWeight = [System.Windows.FontWeights]::SemiBold
    $sizeBlock.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $sizeColorKey)
    $sizeBlock.Margin     = [System.Windows.Thickness]::new(16, 0, 0, 0)
    $sizeBlock.VerticalAlignment = [System.Windows.VerticalAlignment]::Center

    if ($ShowCheckbox) {
        $col0 = New-Object System.Windows.Controls.ColumnDefinition; $col0.Width = [System.Windows.GridLength]::Auto
        $col1 = New-Object System.Windows.Controls.ColumnDefinition; $col1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
        $col2 = New-Object System.Windows.Controls.ColumnDefinition; $col2.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($col0)
        $grid.ColumnDefinitions.Add($col1)
        $grid.ColumnDefinitions.Add($col2)

        $cb               = New-Object System.Windows.Controls.CheckBox
        $cb.IsChecked     = $true
        $cb.Style         = $window.Resources["CleanCheckBox"]
        $cb.Margin        = [System.Windows.Thickness]::new(0, 0, 10, 0)
        $cb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $cb.Add_Click({ Update-CleanTotal; Save-CleanTargetSelection })
        [System.Windows.Controls.Grid]::SetColumn($cb,        0)
        [System.Windows.Controls.Grid]::SetColumn($pathBlock, 1)
        [System.Windows.Controls.Grid]::SetColumn($sizeBlock, 2)
        $script:cleanCheckboxes[$Label] = $cb
        $grid.Children.Add($cb) | Out-Null
    } else {
        $col0 = New-Object System.Windows.Controls.ColumnDefinition; $col0.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
        $col1 = New-Object System.Windows.Controls.ColumnDefinition; $col1.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($col0)
        $grid.ColumnDefinitions.Add($col1)
        [System.Windows.Controls.Grid]::SetColumn($pathBlock, 0)
        [System.Windows.Controls.Grid]::SetColumn($sizeBlock, 1)
    }

    $grid.Children.Add($pathBlock) | Out-Null
    $grid.Children.Add($sizeBlock) | Out-Null
    $border.Child = $grid
    return $border
}

function Save-CleanTargetSelection {
    if (-not $script:rememberCleanTargets) { return }
    $sel = @{}
    foreach ($label in $script:cleanCheckboxes.Keys) {
        $sel[$label] = [bool]$script:cleanCheckboxes[$label].IsChecked
    }
    $script:cleanTargetSelection = $sel
    Save-Settings
}

# Deferred to first System-tab visit (Invoke-ScyTabInit in Scy.ps1).
# Update-RecycleBinSize

$btnScan = Find "BtnScan"
$btnScan.Add_Click({
    # Recycle-bin size loads on demand with the scan (not on tab entry).
    Update-RecycleBinSize

    Set-BusyStatus "Scanning..."
    $cleanTempStatus.Text       = "Scanning..."
    $cleanTempStatus.Foreground = $window.Resources["MutedText"]
    $btnScan.IsEnabled = $false

    $targets = Get-CleanTargets
    $totalTargets = $targets.Keys.Count
    Show-ScyProgress -Border $cleanupProgressBorder -Bar $cleanupProgressBar -Label $cleanupProgressLabel `
                     -Text "Starting scan..." -Value 0 -Max $totalTargets

    $onDone = {
        param($scanData, $err)
        $btnScan.IsEnabled = $true
        Hide-ScyProgress $cleanupProgressBorder $cleanupProgressBar

        if ($err) {
            $cleanTempStatus.Text       = "Scan failed: $err"
            $cleanTempStatus.Foreground = $window.Resources["DangerBrush"]
            Set-ReadyStatus
            return
        }

        $script:cleanScanData   = $scanData
        $script:cleanCheckboxes = @{}

        $cleanTempRows.Children.Clear()
        $i = 0
        foreach ($label in $scanData.Keys) {
            $cleanTempRows.Children.Add((New-PathRow $label $scanData[$label].SizeBytes ($i % 2 -eq 0) $true $true)) | Out-Null
            $i++
        }

        if ($script:rememberCleanTargets -and $script:cleanTargetSelection.Count -gt 0) {
            foreach ($label in $script:cleanCheckboxes.Keys) {
                if ($script:cleanTargetSelection.ContainsKey($label)) {
                    $script:cleanCheckboxes[$label].IsChecked = $script:cleanTargetSelection[$label]
                }
            }
        }

        $cleanTempTotal.Visibility = "Visible"
        Update-CleanTotal

        if (Get-Command Set-ScyHomeFact -ErrorAction SilentlyContinue) {
            $found = 0L
            foreach ($label in $scanData.Keys) { $found += [long]$scanData[$label].SizeBytes }
            Set-ScyHomeFact -Key "cleanup" -Value @{ Bytes = $found }
        }

        $btnClean.IsEnabled = $true

        Set-ReadyStatus
    }

    $onLineCtx = {
        param($line, $ctx)
        if ($line -is [hashtable]) {
            $cleanupProgressBar.Value  = [double]$line.Index
            $cleanupProgressLabel.Text = "Scanning " + [string]$line.Index + " of " + [string]$ctx.Total + " - " + [string]$line.Label
            $cleanTempStatus.Text      = "Scanning " + [string]$line.Label + "..."
        } else {
            $cleanTempStatus.Text = [string]$line
        }
    }

    Start-ScyJob `
        -Variables @{ targets = $targets } `
        -Context   @{ Total = $totalTargets } `
        -Work {
            param($emit)
            function Get-DirSize {
                param([string]$Path)
                if (-not (Test-Path $Path)) { return 0L }
                $sum = (Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue |
                         Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
                if ($null -eq $sum) { return 0L }
                return [long]$sum
            }
            $scanData = [ordered]@{}
            $i = 0
            foreach ($label in $targets.Keys) {
                $i++
                & $emit @{ Index = $i; Label = $label }
                $t    = $targets[$label]
                $size = 0L
                foreach ($p in $t.Paths) { $size += Get-DirSize $p }
                $scanData[$label] = @{ Paths = $t.Paths; SizeBytes = $size; DeleteSelf = $t.DeleteSelf }
            }
            return $scanData
        } `
        -OnLine     $onLineCtx `
        -OnComplete $onDone | Out-Null
})

$btnClean.Add_Click({
    if ($null -eq $script:cleanScanData) { return }

    $selectedBytes = 0L
    foreach ($label in $script:cleanScanData.Keys) {
        $cb = $script:cleanCheckboxes[$label]
        if ($null -eq $cb -or $cb.IsChecked) { $selectedBytes += $script:cleanScanData[$label].SizeBytes }
    }

    $confirm = Show-ThemedDialog "This will free approximately $(Format-Size $selectedBytes). Proceed?" "Confirm cleanup" "YesNo" "Question"
    if ($confirm -ne "Yes") { return }

    # Warn if Windows.old is selected; deletion is irreversible
    $winOldCb = $script:cleanCheckboxes["Windows.old"]
    if (($null -eq $winOldCb -or $winOldCb.IsChecked) -and (Test-Path "$env:SystemDrive\Windows.old")) {
        $warnOld = Show-ThemedDialog "Deleting Windows.old is permanent. You will no longer be able to roll back to your previous Windows installation.`n`nTaking ownership of its files can take several minutes. Are you sure?" "Warning: irreversible" "YesNo" "Warning"
        if ($warnOld -ne "Yes") { return }
    }
    # Windows Update cache: the job stops wuauserv/BITS while deleting and restarts them.

    Set-BusyStatus "Cleaning..."
    $cleanTempStatus.Text       = "Cleaning..."
    $cleanTempStatus.Foreground = $window.Resources["MutedText"]
    $btnClean.IsEnabled = $false
    $btnScan.IsEnabled  = $false

    # Build worklist on UI thread (reads checkbox state, which is UI-bound)
    $worklist = @()
    $i = 0
    foreach ($label in $script:cleanScanData.Keys) {
        $cb    = $script:cleanCheckboxes[$label]
        $entry = $script:cleanScanData[$label]
        $worklist += @{
            Label      = $label
            Paths      = $entry.Paths
            DeleteSelf = $entry.DeleteSelf
            SizeBytes  = $entry.SizeBytes
            Alternate  = ($i % 2 -eq 0)
            Skip       = ($cb -and -not $cb.IsChecked)
        }
        $i++
    }

    $cleanTempRows.Children.Clear()

    $toCleanCount = @($worklist | Where-Object { -not $_.Skip }).Count
    Show-ScyProgress -Border $cleanupProgressBorder -Bar $cleanupProgressBar -Label $cleanupProgressLabel `
                     -Text "Starting cleanup..." -Value 0 -Max ([Math]::Max($toCleanCount, 1))

    $onLine = {
        param($line, $ctx)
        if ($line -is [hashtable]) {
            $cleanupProgressBar.Value  = [double]$line.Index
            $cleanupProgressLabel.Text = "Cleaning " + [string]$line.Index + " of " + [string]$ctx.Total + " - " + [string]$line.Label
            $cleanTempStatus.Text      = "Cleaning " + [string]$line.Label + "..."
        } else {
            $cleanTempStatus.Text = [string]$line
        }
    }

    $onDone = {
        param($result, $err)
        $btnScan.IsEnabled = $true
        Hide-ScyProgress $cleanupProgressBorder $cleanupProgressBar

        if ($err) {
            $cleanTempStatus.Text       = "Cleanup failed: $err"
            $cleanTempStatus.Foreground = $window.Resources["DangerBrush"]
            Set-ReadyStatus
            return
        }

        # Freed = measured after deleting (locked / protected files stay behind)
        $totalFreed = 0L
        $remaining  = 0L
        $needAdmin  = @()
        $inUse      = 0
        $notRemoved = @()
        foreach ($item in $result) {
            if ($item.Skip) {
                $cleanTempRows.Children.Add((New-PathRow $item.Label 0L $item.Alternate $false $false)) | Out-Null
            } else {
                $totalFreed += $item.Freed
                $remaining  += [Math]::Max(0L, [long]$item.SizeBytes - $item.Freed)
                $row = New-PathRow $item.Label $item.Freed $item.Alternate $false $false
                if ($item.Remained) {
                    $notRemoved += $item.Label
                    $row.ToolTip = "Could not be fully removed" + $(if ($item.Note) { " ($($item.Note))" } else { "" })
                    Write-ScyLog "Cleanup: $($item.Label) not fully removed. $($item.Note)" "WARN"
                } elseif ($item.Denied) {
                    $needAdmin += $item.Label
                    $row.ToolTip = "Some files here need administrator rights"
                } elseif ($item.InUse -gt 0) {
                    $row.ToolTip = "$($item.InUse) item(s) were in use and skipped"
                }
                $inUse += $item.InUse
                $cleanTempRows.Children.Add($row) | Out-Null
            }
        }

        $cleanTempTotal.Text        = Format-Size $totalFreed
        $cleanTempTotal.Visibility  = "Visible"
        $cleanTempStatus.Text       = "Freed $(Format-Size $totalFreed)" +
                                      $(if ($notRemoved.Count -gt 0) { " - $($notRemoved -join ', ') could not be fully removed" }
                                        elseif ($inUse -gt 0) { " - some files were in use and skipped" } else { "" })
        $cleanTempStatus.Foreground = $window.Resources[$(if ($notRemoved.Count -gt 0) { "WarningBrush" } else { "SuccessBrush" })]
        if (Get-Command Set-ScyHomeFact -ErrorAction SilentlyContinue) { Set-ScyHomeFact -Key "cleanup" -Value @{ Bytes = [long]$remaining } }
        if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
            Add-ScyHomeRecent -Title "Cleanup" -Detail "Freed $(Format-Size $totalFreed)" -Kind $(if ($notRemoved.Count -gt 0) { "warn" } else { "ok" })
        }
        if ($needAdmin.Count -gt 0) {
            Show-AdminRequiredError ("Cleaning " + ($needAdmin -join ", "))
        }

        $btnClean.IsEnabled     = $false
        $script:cleanScanData   = $null
        $script:cleanCheckboxes = @{}

        Set-ReadyStatus
    }

    Start-ScyJob `
        -Variables @{ worklist = $worklist } `
        -Context   @{ Total = $toCleanCount } `
        -Work {
            param($emit)
            function Get-DirSize {
                param([string]$Path)
                if (-not (Test-Path -LiteralPath $Path)) { return 0L }
                $sum = (Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
                         Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
                if ($null -eq $sum) { return 0L }
                return [long]$sum
            }
            # takeown's /D answer is localized (Y, J, O, S...); its own /? text quotes it.
            # shortcut: falls back to "Y" if the help text isn't in that shape; on such a locale
            # takeown rejects /D, little gets removed and the row says so. Upgrade if reported.
            function Get-TakeownYesAnswer {
                param([string[]]$HelpText)
                if (($HelpText -join "`n") -match '(?m)^\s+/D\s[\s\S]*?"(\p{L})"') { return $Matches[1] }
                return 'Y'
            }
            # Windows.old belongs to TrustedInstaller, so Remove-Item stops partway (and in
            # PS 5.1 follows junctions). Take ownership, grant Administrators, then rd, which
            # never follows links. Sets $Item.SizeBytes to the size measured just before rd.
            function Remove-WindowsOld {
                param([string]$Dir, [hashtable]$Item)
                & $emit "Taking ownership of Windows.old (this can take several minutes)..."
                $yes = Get-TakeownYesAnswer @(& takeown.exe /? 2>$null)
                $null = & takeown.exe /F $Dir /R /A /D $yes /SKIPSL 2>&1
                # icacls /T follows junctions (even with /L) into the live profile, so unlink
                # every reparse point first and skip the grant unless the whole tree was checked.
                & $emit "Removing junctions in Windows.old..."
                $safe  = $true
                $stack = [System.Collections.Generic.Stack[string]]::new()
                $stack.Push($Dir)
                while ($safe -and $stack.Count -gt 0) {
                    $d = $stack.Pop()
                    try { $entries = [System.IO.DirectoryInfo]::new($d).GetFileSystemInfos() }
                    catch {
                        $null = & takeown.exe /F $d /A 2>&1
                        $null = & icacls.exe $d /grant '*S-1-5-32-544:F' /C /Q 2>&1
                        try { $entries = [System.IO.DirectoryInfo]::new($d).GetFileSystemInfos() }
                        catch { $Item.Note = "couldn't read $d"; $safe = $false; break }
                    }
                    foreach ($en in $entries) {
                        if ($en.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                            try { $en.Delete() } catch { $Item.Note = "couldn't unlink $($en.FullName)"; $safe = $false; break }
                        } elseif ($en -is [System.IO.DirectoryInfo]) {
                            $stack.Push($en.FullName)
                        }
                    }
                }
                # Not elevated (or a folder stayed locked): delete nothing rather than leave
                # a half-removed Windows.old; Denied makes the UI show the admin-required error.
                if (-not $safe) { $Item.Denied = $true; return }
                & $emit "Granting Administrators access to Windows.old..."
                $null = & icacls.exe $Dir /grant '*S-1-5-32-544:F' /T /C /Q 2>&1
                $Item.SizeBytes = Get-DirSize $Dir
                & $emit "Deleting Windows.old..."
                $null = & cmd.exe /c rd /s /q $Dir 2>&1
                $Item.Remained = Test-Path -LiteralPath $Dir
            }
            $i = 0
            foreach ($item in $worklist) {
                $item.Freed = 0L; $item.Denied = $false; $item.InUse = 0; $item.Remained = $false; $item.Note = $null
                if ($item.Skip) { continue }
                $i++
                & $emit @{ Index = $i; Label = $item.Label }
                $errs = @()
                # Windows Update: stop the services that hold the download cache open,
                # and bring back only those that were running, even if deleting fails.
                $restart = @()
                try {
                    if ($item.Label -eq 'Windows Update') {
                        foreach ($svc in @(Get-Service -Name wuauserv, bits -ErrorAction SilentlyContinue)) {
                            if ($svc.Status -ne 'Running') { continue }
                            $restart += $svc.Name
                            Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
                        }
                    }
                    foreach ($p in $item.Paths) {
                        if (-not (Test-Path -LiteralPath $p)) { continue }
                        $e = @()
                        if ($item.Label -eq 'Windows.old') {
                            Remove-WindowsOld $p $item
                        } elseif ($item.DeleteSelf) {
                            Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable e
                        } else {
                            Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue |
                                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable e
                        }
                        $errs += @($e)
                    }
                } finally {
                    foreach ($n in $restart) { Start-Service -Name $n -ErrorAction SilentlyContinue }
                }
                # Classify by category/exception type, not (localized) message text
                foreach ($er in $errs) {
                    if ($er.CategoryInfo.Category -eq 'PermissionDenied' -or $er.Exception -is [System.UnauthorizedAccessException]) { $item.Denied = $true }
                    else { $item.InUse++ }
                }
                $after = 0L
                foreach ($p in $item.Paths) { $after += Get-DirSize $p }
                $item.Freed = [Math]::Max(0L, [long]$item.SizeBytes - $after)
            }
            return $worklist
        } `
        -OnLine     $onLine `
        -OnComplete $onDone | Out-Null
})

$btnEmptyRecycleBin = Find "BtnEmptyRecycleBin"
$btnEmptyRecycleBin.Add_Click({
    $confirm = Show-ThemedDialog "Empty the Recycle Bin?" "Confirm" "YesNo" "Question"
    if ($confirm -ne "Yes") { return }

    Set-BusyStatus "Emptying..."
    $recycleBinStatus.Text      = "Emptying..."
    $recycleBinStatus.Foreground = $window.Resources["MutedText"]
    $btnEmptyRecycleBin.IsEnabled = $false

    $onDone = {
        param($result, $err)
        $btnEmptyRecycleBin.IsEnabled = $true

        if ($err) {
            $recycleBinStatus.Text       = "Failed: $err"
            $recycleBinStatus.Foreground = $window.Resources["DangerBrush"]
            $recycleBinResult.Text       = [char]0x2716
            $recycleBinResult.Foreground = $window.Resources["DangerBrush"]
        } else {
            $recycleBinStatus.Text       = if ($result -eq "Empty") { "Already empty" } else { "Emptied successfully" }
            $recycleBinStatus.Foreground = $window.Resources["SuccessBrush"]
            $recycleBinResult.Text       = [char]0x2714
            $recycleBinResult.Foreground = $window.Resources["SuccessBrush"]
            $recycleBinSize.Text         = "0 B"
        }
        $recycleBinResult.Visibility = "Visible"

        Set-ReadyStatus
    }

    Start-ScyJob `
        -Work {
            param($emit)
            # Clear-RecycleBin throws on an empty bin with a localized message, so count
            # first (shell namespace 10 = the Recycle Bin of every drive).
            $count = -1
            try { $count = (New-Object -ComObject Shell.Application).Namespace(10).Items().Count } catch { }
            if ($count -eq 0) { return "Empty" }
            Clear-RecycleBin -Force -ErrorAction Stop
            return "Emptied"
        } `
        -OnComplete $onDone | Out-Null
})
