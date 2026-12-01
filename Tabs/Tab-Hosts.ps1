# ==================================================================
#  HOSTS FILE EDITOR TAB
#
#  Visual editor for C:\Windows\System32\drivers\etc\hosts
#  - Toggle entries on/off without deleting them (saved as # comment)
#  - Add / remove custom entries
#  - Save requires Administrator privileges
# ==================================================================

$hostsPath         = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
$hostsEntriesPanel = Find "HostsEntriesPanel"
$hostsStatusText   = Find "HostsStatusText"
$hostsNewIP        = Find "HostsNewIP"
$hostsNewHost      = Find "HostsNewHost"
$hostsNewComment   = Find "HostsNewComment"

# Every line of the file in order (comments, blanks and entries alike), plus the
# subset that are entries and get a row in the UI. Entries are the same
# hashtables in both lists, so a toggle or remove applies to both.
$script:hostsLines   = [System.Collections.Generic.List[hashtable]]::new()
$script:hostsEntries = [System.Collections.Generic.List[hashtable]]::new()
$script:hostsDirty   = $false   # unsaved toggles, adds or removes

function Test-HostsIp {
    param([string]$Value)
    $ip = $null
    # Require a dotted quad or an IPv6-looking token: TryParse alone accepts "1".
    return (($Value -match '^\d{1,3}(\.\d{1,3}){3}$' -or $Value.Contains(':')) -and
            [System.Net.IPAddress]::TryParse($Value, [ref]$ip))
}

# -- Encoding --------------------------------------------------------
# The hosts file is often ANSI; reading it as UTF-8 and writing it back corrupted
# non-ASCII comments. BOM -> that encoding; valid UTF-8 -> UTF-8 without BOM;
# otherwise the system ANSI code page. Save writes back in the same encoding.
function Get-HostsFileEncoding {
    param([byte[]]$Bytes)
    if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { return New-Object System.Text.UTF8Encoding($true) }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return New-Object System.Text.UnicodeEncoding($false, $true) }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return New-Object System.Text.UnicodeEncoding($true, $true) }
    try {
        (New-Object System.Text.UTF8Encoding($false, $true)).GetString($Bytes) | Out-Null   # throws on invalid UTF-8
        return New-Object System.Text.UTF8Encoding($false)
    } catch {
        return [System.Text.Encoding]::Default   # ANSI code page on Windows PowerShell
    }
}

# -- Parse the hosts file -----------------------------------------
# Each line keeps its Raw text so saving only rewrites entries the user changed;
# comments, blank lines and anything unparseable are written back untouched.
# Sets $script:hostsEncoding for the write-back.
function Read-HostsFile {
    $lines = [System.Collections.Generic.List[hashtable]]::new()
    $script:hostsEncoding = New-Object System.Text.UTF8Encoding($false)
    if (-not (Test-Path $hostsPath)) { return ,$lines }

    $bytes = [System.IO.File]::ReadAllBytes($hostsPath)
    $script:hostsEncoding = Get-HostsFileEncoding $bytes
    $skip   = $script:hostsEncoding.GetPreamble().Length   # non-zero only when the file has that BOM
    $reader = New-Object System.IO.StringReader($script:hostsEncoding.GetString($bytes, $skip, $bytes.Length - $skip))
    $fileLines = while ($null -ne ($l = $reader.ReadLine())) { $l }   # same line splitting as ReadAllLines

    foreach ($line in $fileLines) {
        $item     = @{ Raw = $line; IsEntry = $false }
        $content  = $line.Trim()
        $disabled = $false
        if ($content.StartsWith("#")) {
            # Could be a disabled entry: # 0.0.0.0 hostname
            $content  = $content.Substring(1).Trim()
            $disabled = $true
        }
        # IP, one or more hostnames, optional trailing comment
        if ($content -match '^(\S+)\s+([^#]+?)\s*(?:#\s*(.*))?$' -and (Test-HostsIp $Matches[1])) {
            $item.IsEntry     = $true
            $item.IP          = $Matches[1]
            $item.Host        = ($Matches[2].Trim() -split '\s+') -join ' '
            $item.Comment     = if ($Matches[3]) { $Matches[3].Trim() } else { "" }
            $item.Enabled     = -not $disabled
            $item.OrigEnabled = -not $disabled
        }
        $lines.Add($item)
    }
    return ,$lines
}

# -- Turn the line list back into file text ------------------------
# Untouched lines go back byte-for-byte; only new or toggled entries are reformatted.
function ConvertTo-HostsFileLines {
    param($Lines)
    foreach ($l in @($Lines)) {
        if (-not $l.IsEntry -or ($null -ne $l.Raw -and $l.Enabled -eq $l.OrigEnabled)) { $l.Raw; continue }
        $line = "{0,-20}{1}" -f $l.IP, $l.Host
        if ($l.Comment) { $line += "  # $($l.Comment)" }
        if (-not $l.Enabled) { $line = "# $line" }
        $line
    }
}

# -- Build a single row for an entry ------------------------------
function New-HostsRow {
    param($Entry, [bool]$Alternate = $false)

    # Table row: hairline bottom divider, columns match the header in Scy.xaml
    $border = New-Object System.Windows.Controls.Border
    $border.Background      = [System.Windows.Media.Brushes]::Transparent
    $border.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $border.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $border.Padding         = [System.Windows.Thickness]::new(12, 7, 12, 7)

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($spec in @(60, 170, "star", "star", 36)) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = switch ($spec) {
            "star" { New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star) }
            default { [System.Windows.GridLength]::new([double]$spec) }
        }
        $grid.ColumnDefinitions.Add($cd)
    }
    $cellMargin = [System.Windows.Thickness]::new(8, 0, 0, 0)

    # Col 0 - toggle
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style             = $window.Resources["TweakToggle"]
    $cb.IsChecked         = $Entry.Enabled
    $cb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $cb.Tag               = $Entry
    [System.Windows.Controls.Grid]::SetColumn($cb, 0)
    $cb.Add_Checked({   param($s,$e); $s.Tag.Enabled = $true;  $script:hostsDirty = $true })
    $cb.Add_Unchecked({ param($s,$e); $s.Tag.Enabled = $false; $script:hostsDirty = $true })

    # Col 1 - IP address
    $ipText                   = New-Object System.Windows.Controls.TextBlock
    $ipText.Text              = $Entry.IP
    $ipText.FontSize          = 12
    $ipText.Margin            = $cellMargin
    $ipText.TextTrimming      = "CharacterEllipsis"
    $ipText.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $ipText.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, "MonoFont")
    $ipText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "FgBrush")
    [System.Windows.Controls.Grid]::SetColumn($ipText, 1)

    # Col 2 - host name(s)
    $hostText                   = New-Object System.Windows.Controls.TextBlock
    $hostText.Text              = $Entry.Host
    $hostText.FontSize          = 12
    $hostText.Margin            = $cellMargin
    $hostText.TextTrimming      = "CharacterEllipsis"
    $hostText.ToolTip           = $Entry.Host
    $hostText.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $hostText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "FgBrush")
    [System.Windows.Controls.Grid]::SetColumn($hostText, 2)

    # Col 3 - comment
    $commentText                   = New-Object System.Windows.Controls.TextBlock
    $commentText.Text              = $Entry.Comment
    $commentText.FontSize          = 12
    $commentText.Margin            = $cellMargin
    $commentText.TextTrimming      = "CharacterEllipsis"
    $commentText.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $commentText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
    [System.Windows.Controls.Grid]::SetColumn($commentText, 3)

    $rowRef = [PSCustomObject]@{ Entry = $Entry; Border = $border }

    # Col 4 - remove icon button (the right-click menu below does the same)
    $removeBtn            = New-Object System.Windows.Controls.Button
    $removeBtn.Content    = [string][char]0xE711
    $removeBtn.FontFamily = [System.Windows.Media.FontFamily]::new("Segoe MDL2 Assets")
    $removeBtn.Style      = $window.Resources["CopyButton"]
    $removeBtn.FontSize   = 11
    $removeBtn.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
    $removeBtn.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $removeBtn.ToolTip  = "Remove entry (takes effect when you save)"
    $removeBtn.Tag      = $rowRef
    $removeBtn.Add_Click({ param($s, $e); Remove-HostsEntry $s.Tag })
    [System.Windows.Controls.Grid]::SetColumn($removeBtn, 4)

    # Right-click context menu for Remove
    $ctxMenu        = New-Object System.Windows.Controls.ContextMenu
    $miRemove       = New-Object System.Windows.Controls.MenuItem
    $miRemove.Header = "Remove entry"
    $miRemove.Tag    = $rowRef
    $miRemove.Add_Click({ param($mi, $e); Remove-HostsEntry $mi.Tag })
    $ctxMenu.Items.Add($miRemove) | Out-Null
    $border.ContextMenu = $ctxMenu

    $grid.Children.Add($cb)          | Out-Null
    $grid.Children.Add($ipText)      | Out-Null
    $grid.Children.Add($hostText)    | Out-Null
    $grid.Children.Add($commentText) | Out-Null
    $grid.Children.Add($removeBtn)   | Out-Null
    $border.Child = $grid
    return $border
}

# -- Remove an entry (from the list; the file changes on Save) ----
function Remove-HostsEntry {
    param($Row)
    $script:hostsEntries.Remove($Row.Entry) | Out-Null
    $script:hostsLines.Remove($Row.Entry)   | Out-Null
    $hostsEntriesPanel.Children.Remove($Row.Border)
    if ($script:hostsEntries.Count -eq 0) { Add-HostsEmptyRow }
    $script:hostsDirty = $true
    $hostsStatusText.Text = "$($script:hostsEntries.Count) entries  (unsaved)"
    $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "WarningBrush")
}

# -- Rebuild the entries panel ------------------------------------
function Add-HostsEmptyRow {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = "No entries yet. Add one above, then save."
    $tb.FontSize = 12
    $tb.Margin = [System.Windows.Thickness]::new(12, 10, 12, 10)
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
    $hostsEntriesPanel.Children.Add($tb) | Out-Null
}

function Refresh-HostsPanel {
    $hostsEntriesPanel.Children.Clear()
    $alt = $false
    foreach ($entry in $script:hostsEntries) {
        $hostsEntriesPanel.Children.Add((New-HostsRow -Entry $entry -Alternate $alt)) | Out-Null
        $alt = !$alt
    }
    if ($script:hostsEntries.Count -eq 0) { Add-HostsEmptyRow }
    $hostsStatusText.Text = "$($script:hostsEntries.Count) entries"
    $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
}

# -- Load from disk -----------------------------------------------
function Load-HostsEntries {
    try {
        $script:hostsLines   = Read-HostsFile
        $script:hostsEntries = [System.Collections.Generic.List[hashtable]]::new()
        foreach ($l in $script:hostsLines) { if ($l.IsEntry) { $script:hostsEntries.Add($l) } }
        $script:hostsDirty = $false
        Refresh-HostsPanel
    } catch {
        $hostsStatusText.Text = "Error loading: $_"
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
    }
}

# -- Write entries back to disk -----------------------------------
# Timestamped backup next to the file (hosts.scy-yyyyMMdd-HHmmss.bak), newest 5 kept.
function Save-HostsFile {
    try {
        $out    = ConvertTo-HostsFileLines $script:hostsLines
        $backup = $null
        if (Test-Path $hostsPath) {
            $backup = "hosts.scy-$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
            Copy-Item $hostsPath (Join-Path (Split-Path $hostsPath) $backup) -Force
            Get-ChildItem (Split-Path $hostsPath) -Filter 'hosts.scy-*.bak' -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending | Select-Object -Skip 5 | Remove-Item -Force -ErrorAction SilentlyContinue
        }
        # Same encoding as read (a UTF-8 file stays BOM-less unless it had one)
        $enc = if ($script:hostsEncoding) { $script:hostsEncoding } else { New-Object System.Text.UTF8Encoding($false) }
        [System.IO.File]::WriteAllLines($hostsPath, [string[]]@($out), $enc)
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        Load-HostsEntries
        $hostsStatusText.Text = if ($backup) { "Saved (backup: $backup)" } else { "Saved" }
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "SuccessBrush")
        if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
            Add-ScyHomeRecent -Title "Hosts file saved" -Detail "$($script:hostsEntries.Count) entries$(if ($backup) { " $([char]0x00B7) backup $backup" })" -Kind ok
        }
    } catch {
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        if (Test-ScyAccessDenied $_) {
            $hostsStatusText.Text = "Not saved - administrator rights required"
            Show-AdminRequiredError "Saving the hosts file"
        } else {
            $hostsStatusText.Text = "Save failed: $_"
            Write-ScyLog "Hosts file save failed: $_" "ERROR"
        }
    }
}

# -- Placeholder text ---------------------------------------------
$hostsNewIP.Add_GotFocus({       (Find "HostsNewIPPlaceholder").Visibility      = "Collapsed" })
$hostsNewIP.Add_LostFocus({      if (-not $hostsNewIP.Text)      { (Find "HostsNewIPPlaceholder").Visibility      = "Visible" } })
$hostsNewHost.Add_GotFocus({     (Find "HostsNewHostPlaceholder").Visibility    = "Collapsed" })
$hostsNewHost.Add_LostFocus({    if (-not $hostsNewHost.Text)    { (Find "HostsNewHostPlaceholder").Visibility    = "Visible" } })
$hostsNewComment.Add_GotFocus({  (Find "HostsNewCommentPlaceholder").Visibility = "Collapsed" })
$hostsNewComment.Add_LostFocus({ if (-not $hostsNewComment.Text) { (Find "HostsNewCommentPlaceholder").Visibility = "Visible" } })

# -- Button handlers ----------------------------------------------
(Find "BtnHostsReload").Add_Click({
    if ($script:hostsDirty -and (Show-ThemedDialog "Discard your unsaved changes and reload the hosts file from disk?" "Reload hosts file" "YesNo" "Warning") -ne "Yes") { return }
    Load-HostsEntries
})
(Find "BtnHostsSave").Add_Click({   Save-HostsFile    })

# Notepad opens read-only in effect unless Scy (and so Notepad) runs as administrator
(Find "BtnHostsNotepad").Add_Click({
    try { Start-Process notepad.exe -ArgumentList "`"$hostsPath`"" -ErrorAction Stop }
    catch {
        $hostsStatusText.Text = "Couldn't open Notepad: $($_.Exception.Message)"
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
    }
})

(Find "BtnHostsConfirmAdd").Add_Click({
    $ip       = $hostsNewIP.Text.Trim()
    $hostname = $hostsNewHost.Text.Trim()
    $comment  = $hostsNewComment.Text.Trim()

    if (-not $ip -or -not $hostname) {
        $hostsStatusText.Text = "IP address and hostname are required"
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }
    if (-not (Test-HostsIp $ip) -or $hostname.Contains('#')) {
        $hostsStatusText.Text = "Enter a valid IPv4/IPv6 address and hostname"
        $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }

    # Raw = $null marks it as new, so Save formats it instead of copying a line.
    $newEntry = @{ Raw = $null; IsEntry = $true; IP = $ip; Host = (($hostname -split '\s+') -join ' ')
                   Comment = $comment; Enabled = $true; OrigEnabled = $true }
    $script:hostsEntries.Add($newEntry) | Out-Null
    $script:hostsLines.Add($newEntry)   | Out-Null
    $script:hostsDirty = $true

    $hostsNewIP.Text      = ""
    $hostsNewHost.Text    = ""
    $hostsNewComment.Text = ""
    (Find "HostsNewIPPlaceholder").Visibility      = "Visible"
    (Find "HostsNewHostPlaceholder").Visibility    = "Visible"
    (Find "HostsNewCommentPlaceholder").Visibility = "Visible"

    Refresh-HostsPanel
    $hostsStatusText.Text = "$($script:hostsEntries.Count) entries  (unsaved)"
    $hostsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "WarningBrush")
})

# Enter in any add field adds the entry
foreach ($box in @($hostsNewIP, $hostsNewHost, $hostsNewComment)) {
    $box.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Return) {
            (Find "BtnHostsConfirmAdd").RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        }
    })
}

# -- Initial load -------------------------------------------------
# Deferred to first Network-tab visit (Invoke-ScyTabInit in Scy.ps1).
# Load-HostsEntries
