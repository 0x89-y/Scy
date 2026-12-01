# ── Password Generator ────────────────────────────────────────────

$btnPwdGenerate   = Find "BtnPwdGenerate"
$btnPwdCopy       = Find "BtnPwdCopy"
$pwdLengthSlider  = Find "PwdLengthSlider"
$btnPwdCntMinus   = Find "BtnPwdCntMinus"
$btnPwdCntPlus    = Find "BtnPwdCntPlus"
$btnPwdModeChars  = Find "BtnPwdModeChars"
$btnPwdModePhrase = Find "BtnPwdModePhrase"
$pwdLengthBox     = Find "PwdLengthBox"
$pwdLengthLabel   = Find "PwdLengthLabel"
$pwdLengthHint    = Find "PwdLengthHint"
$pwdCountBox      = Find "PwdCountBox"
$pwdCharOptions   = Find "PwdCharOptions"
$pwdPhraseOptions = Find "PwdPhraseOptions"
$pwdPhraseSep     = Find "PwdPhraseSeparator"
$pwdPhraseCaps    = Find "PwdPhraseCapitalize"
$pwdPhraseNumber  = Find "PwdPhraseNumber"
$pwdUpper         = Find "PwdUpper"
$pwdLower         = Find "PwdLower"
$pwdDigits        = Find "PwdDigits"
$pwdSymbols       = Find "PwdSymbols"
$pwdAmbiguous     = Find "PwdAmbiguous"
$pwdResultRows    = Find "PwdResultRows"
$pwdEmpty         = Find "PwdEmpty"
$pwdStrengthPill  = Find "PwdStrengthPill"
$pwdStrengthLabel = Find "PwdStrengthLabel"
$pwdStatus        = Find "PwdStatus"
$script:pwdResults = @()   # the passwords currently shown

function Set-PwdStatus([string]$Text, [string]$Brush = "MutedText") {
    $pwdStatus.Text = $Text
    $pwdStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

# ── Mode: random characters or a passphrase of random words ──────
# Each mode keeps its own length (characters vs words).
$script:pwdMode   = "Chars"
$script:pwdLength = @{ Chars = 16; Phrase = 5 }
$script:pwdRange  = @{ Chars = @(4, 128); Phrase = @(3, 12) }

# EFF large word list (7776 words, ~12.9 bits each) - see Assets\NOTICE.txt
$script:pwdWordListPath = Join-Path $PSScriptRoot "..\Assets\eff_large_wordlist.txt"
$script:pwdWordList     = $null

function Get-PwdWordList {
    if ($null -eq $script:pwdWordList) {
        $script:pwdWordList = @(Get-Content -LiteralPath $script:pwdWordListPath -Encoding UTF8 |
            ForEach-Object { ($_ -split "`t")[1] } | Where-Object { $_ })
    }
    return ,$script:pwdWordList
}

function Get-PwdLength {
    $v = 0
    $r = $script:pwdRange[$script:pwdMode]
    if ([int]::TryParse($pwdLengthBox.Text, [ref]$v)) { return [Math]::Max($r[0], [Math]::Min($r[1], $v)) }
    return $script:pwdLength[$script:pwdMode]
}

function Get-PwdCount {
    $v = 0
    if ([int]::TryParse($pwdCountBox.Text, [ref]$v)) { return [Math]::Max(1, [Math]::Min(20, $v)) }
    return 1
}

function Set-PwdMode {
    param([ValidateSet("Chars", "Phrase")][string]$Mode)
    $script:pwdLength[$script:pwdMode] = Get-PwdLength      # remember the length of the mode we leave
    $script:pwdMode = $Mode
    $isPhrase = ($Mode -eq "Phrase")

    # Range first: the slider clamps its value, which the box then follows
    $pwdLengthSlider.Minimum     = $script:pwdRange[$Mode][0]
    $pwdLengthSlider.Maximum     = $script:pwdRange[$Mode][1]
    $pwdLengthBox.Text           = $script:pwdLength[$Mode]
    $pwdLengthLabel.Text         = if ($isPhrase) { "Words" } else { "Length" }
    $pwdLengthHint.Text          = if ($isPhrase) { "words (3 to 12)" } else { "characters (4 to 128)" }
    $pwdCharOptions.Visibility   = if ($isPhrase) { "Collapsed" } else { "Visible" }
    $pwdPhraseOptions.Visibility = if ($isPhrase) { "Visible" } else { "Collapsed" }
    $btnPwdModeChars.IsChecked   = -not $isPhrase
    $btnPwdModePhrase.IsChecked  = $isPhrase
}

# Slider and box stay in step; the box also takes typed values (clamped on Generate)
$pwdLengthSlider.Add_ValueChanged({
    $v = [string][int]$pwdLengthSlider.Value
    if ($pwdLengthBox.Text -ne $v) { $pwdLengthBox.Text = $v }
})
$pwdLengthBox.Add_TextChanged({
    $v = 0
    if ([int]::TryParse($pwdLengthBox.Text, [ref]$v) -and $v -ge $pwdLengthSlider.Minimum -and
        $v -le $pwdLengthSlider.Maximum -and [int]$pwdLengthSlider.Value -ne $v) { $pwdLengthSlider.Value = $v }
})

$btnPwdModeChars.Add_Click({  Set-PwdMode "Chars" })
$btnPwdModePhrase.Add_Click({ Set-PwdMode "Phrase" })
Set-PwdMode "Chars"

$btnPwdCntMinus.Add_Click({ $pwdCountBox.Text = [Math]::Max(1,  (Get-PwdCount) - 1) })
$btnPwdCntPlus.Add_Click({  $pwdCountBox.Text = [Math]::Min(20, (Get-PwdCount) + 1) })

# ── Randomness ───────────────────────────────────────────────────
# Uniform integer in [0, Max) from the OS CSPRNG. Rejection sampling: values in
# the incomplete top slice of the 32-bit range are redrawn, so no index is
# favoured (plain modulo would bias toward small indices).
function Get-PwdRandomIndex {
    param([System.Security.Cryptography.RandomNumberGenerator]$Rng, [int]$Max)
    $range = [uint64]4294967296
    $limit = $range - ($range % [uint64]$Max)
    $buf   = New-Object byte[] 4
    do {
        $Rng.GetBytes($buf)
        $v = [uint64][BitConverter]::ToUInt32($buf, 0)
    } while ($v -ge $limit)
    return [int]($v % [uint64]$Max)
}

# Strength from entropy (bits), not from which character classes appear.
function Get-PasswordStrength {
    param([double]$Bits)
    if ($Bits -lt 40) { return @{ Label = "Weak";        Color = "DangerBrush"  } }
    if ($Bits -lt 60) { return @{ Label = "Fair";        Color = "WarningBrush" } }
    if ($Bits -lt 80) { return @{ Label = "Strong";      Color = "SuccessBrush" } }
    return                    @{ Label = "Very strong"; Color = "SuccessBrush" }
}

function New-RandomCharPassword {
    param($Rng, [int]$Length, [string]$Charset, [string[]]$RequiredSets)
    # Redraw until every selected character type appears at least once. Redrawing
    # (rather than patching characters in) keeps the result uniform among valid passwords.
    do {
        $sb = [System.Text.StringBuilder]::new($Length)
        for ($i = 0; $i -lt $Length; $i++) { [void]$sb.Append($Charset[(Get-PwdRandomIndex $Rng $Charset.Length)]) }
        $pw = $sb.ToString()
        $ok = $true
        if ($Length -ge $RequiredSets.Count) {
            foreach ($set in $RequiredSets) {
                if ($pw.IndexOfAny($set.ToCharArray()) -lt 0) { $ok = $false; break }
            }
        }
    } while (-not $ok)
    return $pw
}

function New-Passphrase {
    param($Rng, [int]$Words, [string[]]$WordList, [string]$Separator, [bool]$Capitalize, [bool]$AddNumber)
    $parts = for ($i = 0; $i -lt $Words; $i++) {
        $w = $WordList[(Get-PwdRandomIndex $Rng $WordList.Count)]
        if ($Capitalize) { $w = $w.Substring(0, 1).ToUpperInvariant() + $w.Substring(1) }
        $w
    }
    $parts = @($parts)
    if ($AddNumber) {
        # one random digit on the end of one random word
        $at = Get-PwdRandomIndex $Rng $parts.Count
        $parts[$at] = $parts[$at] + [string](Get-PwdRandomIndex $Rng 10)
    }
    return ($parts -join $Separator)
}

function Invoke-GeneratePasswords {
    $length = Get-PwdLength
    $count  = Get-PwdCount
    $pwdLengthBox.Text = $length

    $rng       = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $passwords = @()
    try {
        if ($script:pwdMode -eq "Phrase") {
            $words = Get-PwdWordList
            if ($words.Count -lt 1000) {
                Set-PwdStatus "Word list missing or damaged: $($script:pwdWordListPath)" "DangerBrush"
                return
            }
            $addNumber = [bool]$pwdPhraseNumber.IsChecked
            for ($p = 0; $p -lt $count; $p++) {
                $passwords += New-Passphrase -Rng $rng -Words $length -WordList $words -Separator $pwdPhraseSep.Text `
                                             -Capitalize ([bool]$pwdPhraseCaps.IsChecked) -AddNumber $addNumber
            }
            $bits = $length * [Math]::Log($words.Count, 2)
            if ($addNumber) { $bits += [Math]::Log(10, 2) + [Math]::Log($length, 2) }
            $unit = "words"
        } else {
            $sets = @()
            if ($pwdUpper.IsChecked)   { $sets += "ABCDEFGHIJKLMNOPQRSTUVWXYZ" }
            if ($pwdLower.IsChecked)   { $sets += "abcdefghijklmnopqrstuvwxyz" }
            if ($pwdDigits.IsChecked)  { $sets += "0123456789" }
            if ($pwdSymbols.IsChecked) { $sets += "!@#$%^&*()_+-=[]{}|;:,.<>?" }
            # -creplace: plain -replace is case-insensitive and would also strip o, i and L
            if ($pwdAmbiguous.IsChecked) { $sets = @($sets | ForEach-Object { $_ -creplace '[0OlI1]', '' }) }
            $charset = -join $sets

            if ($charset.Length -eq 0) {
                Set-PwdStatus "Select at least one character type." "DangerBrush"
                return
            }
            for ($p = 0; $p -lt $count; $p++) {
                $passwords += New-RandomCharPassword -Rng $rng -Length $length -Charset $charset -RequiredSets $sets
            }
            $bits = $length * [Math]::Log($charset.Length, 2)
            $unit = "characters"
        }
    } finally {
        $rng.Dispose()
    }

    $script:pwdResults = @($passwords)
    Show-PwdResults

    $strength = Get-PasswordStrength -Bits $bits
    $pwdStrengthLabel.Text = "$($strength.Label), $([Math]::Round($bits)) bits"
    $pwdStrengthLabel.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $strength.Color)
    $pwdStrengthPill.ToolTip    = "Entropy: how many guesses an attacker needs (2^bits)"
    $pwdStrengthPill.Visibility = "Visible"

    $what = if ($script:pwdMode -eq "Phrase") { "passphrase" } else { "password" }
    $countText = if ($count -eq 1) { "1 $what" } else { "$count $($what)s" }
    Set-PwdStatus "Generated $countText, $length $unit each."

    $btnPwdCopy.Visibility = "Visible"
}

# One row per password: the value (selectable, MonoFont) and a copy icon
function Show-PwdResults {
    $pwdResultRows.Children.Clear()
    $pwdEmpty.Visibility = if ($script:pwdResults.Count) { "Collapsed" } else { "Visible" }
    $first = $true
    foreach ($pw in $script:pwdResults) {
        $row = New-Object System.Windows.Controls.Border
        $row.Padding = [System.Windows.Thickness]::new(14, 7, 14, 7)
        $row.BorderThickness = [System.Windows.Thickness]::new(0, $(if ($first) { 0 } else { 1 }), 0, 0)
        $row.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $first = $false

        $grid = New-Object System.Windows.Controls.Grid
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($c0); $grid.ColumnDefinitions.Add($c1)

        $tb = New-Object System.Windows.Controls.TextBox
        $tb.Text = $pw
        $tb.IsReadOnly = $true
        $tb.BorderThickness = [System.Windows.Thickness]::new(0)
        $tb.Background = [System.Windows.Media.Brushes]::Transparent
        $tb.FontSize = 14
        $tb.TextWrapping = "Wrap"
        $tb.VerticalAlignment = "Center"
        $tb.SetResourceReference([System.Windows.Controls.Control]::FontFamilyProperty, "MonoFont")
        $tb.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "FgBrush")
        $tb.SetResourceReference([System.Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, "FgBrush")
        $tb.SetResourceReference([System.Windows.Controls.Primitives.TextBoxBase]::SelectionBrushProperty, "AccentBrush")

        $copy = New-Object System.Windows.Controls.Button
        $copy.Style = $window.Resources["CopyButton"]
        $copy.Content = [string][char]0xE8C8
        $copy.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
        $copy.FontSize = 11
        $copy.Margin = [System.Windows.Thickness]::new(10, 0, 0, 0)
        $copy.ToolTip = "Copy"
        $copy.Tag = $pw
        $copy.Add_Click({ param($s, $e) Copy-PwdSecret ([string]$s.Tag) })
        [System.Windows.Controls.Grid]::SetColumn($copy, 1)

        $grid.Children.Add($tb)   | Out-Null
        $grid.Children.Add($copy) | Out-Null
        $row.Child = $grid
        $pwdResultRows.Children.Add($row) | Out-Null
    }
}

$btnPwdGenerate.Add_Click({ Invoke-GeneratePasswords })

# ── Copy ─────────────────────────────────────────────────────────
# Copied secrets are marked so Windows keeps them out of clipboard history
# (Win+V) and doesn't sync them to other devices, and are cleared again after
# 30 seconds unless something else has been copied since.
function Set-SecretClipboard {
    param([string]$Text)
    $data = New-Object System.Windows.DataObject
    $data.SetData([System.Windows.DataFormats]::UnicodeText, $Text)
    $data.SetData("ExcludeClipboardContentFromMonitorProcessing", (New-Object System.IO.MemoryStream (, [byte[]](0))))
    $data.SetData("CanIncludeInClipboardHistory", (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
    $data.SetData("CanUploadToCloudClipboard",    (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
    [System.Windows.Clipboard]::SetDataObject($data, $true)
}

$script:pwdCopiedText  = $null
$script:pwdClearTimer  = New-Object System.Windows.Threading.DispatcherTimer
$script:pwdClearTimer.Interval = [TimeSpan]::FromSeconds(30)
$script:pwdClearTimer.Add_Tick({
    $script:pwdClearTimer.Stop()
    try {
        if ([System.Windows.Clipboard]::ContainsText() -and [System.Windows.Clipboard]::GetText() -eq $script:pwdCopiedText) {
            [System.Windows.Clipboard]::Clear()
            if ($pwdStatus.Text -like "Copied*") { $pwdStatus.Text = "Clipboard cleared." }
        }
    } catch {}
    $script:pwdCopiedText = $null
})

function Copy-PwdSecret([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return }
    try {
        Set-SecretClipboard $Text
    } catch {
        Set-PwdStatus "Could not copy: $($_.Exception.Message)" "DangerBrush"
        return
    }
    $script:pwdCopiedText = $Text
    $script:pwdClearTimer.Stop(); $script:pwdClearTimer.Start()
    Set-PwdStatus "Copied. Kept out of clipboard history and cleared from the clipboard in 30 seconds."
}

$btnPwdCopy.Add_Click({ Copy-PwdSecret ($script:pwdResults -join "`r`n") })

