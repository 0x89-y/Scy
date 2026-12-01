# -- QR Code Generator Tab -----------------------------------------------------

$qrInputBox         = Find "QRInputBox"
$qrInputPlaceholder = Find "QRInputPlaceholder"
$qrOutputPanel      = Find "QROutputPanel"
$btnQRGenerate      = Find "BtnQRGenerate"
$btnQRSave          = Find "BtnQRSave"
$btnQRCopy          = Find "BtnQRCopy"

$qrTemplateBox      = Find "QRTemplateBox"
$qrQuietZone        = Find "QRQuietZone"

# Data-type panels (one visible at a time)
$qrPanels = @{
    0 = (Find "QRPanel_Text")
    1 = (Find "QRPanel_Wifi")
    2 = (Find "QRPanel_Vcard")
    3 = (Find "QRPanel_Email")
    4 = (Find "QRPanel_Sms")
    5 = (Find "QRPanel_Phone")
    6 = (Find "QRPanel_Geo")
}

# Advanced options disclosure (collapsed by default)
$qrAdvancedHeader  = Find "QRAdvancedHeader"
$qrAdvancedContent = Find "QRAdvancedContent"
$qrAdvancedChevron = Find "QRAdvancedChevron"
$qrAdvancedHeader.Add_MouseLeftButtonUp({
    if ($qrAdvancedContent.Visibility -eq "Visible") {
        $qrAdvancedContent.Visibility = "Collapsed"
        $qrAdvancedChevron.Text       = [string][char]0x25B6   # ▶
    } else {
        $qrAdvancedContent.Visibility = "Visible"
        $qrAdvancedChevron.Text       = [string][char]0x25BC   # ▼
    }
})

# Color swatches / pickers
$qrSwatchFg = Find "QRSwatch_Fg"
$qrSwatchBg = Find "QRSwatch_Bg"

$script:qrFg = "#000000"
$script:qrBg = "#FFFFFF"

# Last generated state (for copy / re-export)
$script:lastQRBitmap  = $null
$script:lastQRPayload = $null
$script:lastQRLevel   = "M"
$script:lastQRFg      = "#000000"
$script:lastQRBg      = "#FFFFFF"
$script:lastQRQuiet   = 4

# ── Helpers ───────────────────────────────────────────────────────────────────

function script:ConvertTo-QRColor([string]$hex) {
    return [System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString($hex)
}

function script:Get-QRLevel {
    foreach ($l in @("L", "Q", "H")) { if ((Find "QRLevel_$l").IsChecked) { return $l } }
    return "M"
}

# Module pixel size for preview and for the exported file, per size selection.
function script:Get-QRScale {
    if ((Find "QRSize_S").IsChecked) { return @{ Preview = 5; Export = 10 } }
    if ((Find "QRSize_L").IsChecked) { return @{ Preview = 8; Export = 30 } }
    return @{ Preview = 6; Export = 20 }
}

# Escape a value for inclusion in a WIFI: payload (\ ; , : " are special).
function script:Format-WifiValue([string]$v) {
    if ($null -eq $v) { return "" }
    $v = $v -replace '\\', '\\'
    $v = $v -replace ';',  '\;'
    $v = $v -replace ',',  '\,'
    $v = $v -replace ':',  '\:'
    $v = $v -replace '"',  '\"'
    return $v
}

# Escape a vCard text value (backslash, comma, semicolon, newline are special).
function script:Format-VcardValue([string]$v) {
    if ($null -eq $v) { return "" }
    $v = $v -replace '\\', '\\'
    $v = $v -replace ',',  '\,'
    $v = $v -replace ';',  '\;'
    $v = $v -replace "\r?\n", '\n'
    return $v
}

# WCAG contrast ratio between two colors (1 = identical, 21 = black on white).
function script:Get-QRContrast($a, $b) {
    $lum = {
        param($c)
        $ch = foreach ($x in @($c.R, $c.G, $c.B)) {
            $s = $x / 255.0
            if ($s -le 0.03928) { $s / 12.92 } else { [Math]::Pow(($s + 0.055) / 1.055, 2.4) }
        }
        0.2126 * $ch[0] + 0.7152 * $ch[1] + 0.0722 * $ch[2]
    }
    $la = & $lum $a; $lb = & $lum $b
    return ([Math]::Max($la, $lb) + 0.05) / ([Math]::Min($la, $lb) + 0.05)
}

# Build the encoded payload string from the currently selected data type.
function script:Build-QRPayload {
    switch ([int]$qrTemplateBox.SelectedIndex) {
        1 {  # Wi-Fi
            $ssid = $script:qrc["QRWifiSsid"].Text
            if ([string]::IsNullOrWhiteSpace($ssid)) { return "" }
            $wifiPwd = $script:qrc["QRWifiPassword"].Text
            $auth = if ($script:qrc["QRWifiAuthWep"].IsChecked) { "WEP" }
                    elseif ($script:qrc["QRWifiAuthNone"].IsChecked) { "nopass" }
                    else { "WPA" }
            $hidden = if ($script:qrc["QRWifiHidden"].IsChecked) { "true" } else { "false" }
            $sEsc = script:Format-WifiValue $ssid
            $pEsc = script:Format-WifiValue $wifiPwd
            if ($auth -eq "nopass") { $pEsc = "" }
            return "WIFI:T:$auth;S:$sEsc;P:$pEsc;H:$hidden;;"
        }
        2 {  # Contact (vCard)
            $name = $script:qrc["QRVcardName"].Text.Trim()
            $org  = $script:qrc["QRVcardOrg"].Text
            $tel  = $script:qrc["QRVcardPhone"].Text
            $mail = $script:qrc["QRVcardEmail"].Text
            $url  = $script:qrc["QRVcardUrl"].Text
            if ([string]::IsNullOrWhiteSpace($name) -and [string]::IsNullOrWhiteSpace($tel) -and
                [string]::IsNullOrWhiteSpace($mail)) { return "" }
            $lines = [System.Collections.Generic.List[string]]::new()
            $lines.Add("BEGIN:VCARD")
            $lines.Add("VERSION:3.0")
            if (-not [string]::IsNullOrWhiteSpace($name)) {
                # N is structured "Last;First": treat the final word as the family name
                $parts = @($name -split '\s+')
                $last  = $parts[-1]
                $first = if ($parts.Count -gt 1) { ($parts[0..($parts.Count - 2)]) -join ' ' } else { "" }
                $lines.Add("N:" + (script:Format-VcardValue $last) + ";" + (script:Format-VcardValue $first) + ";;;")
                $lines.Add("FN:" + (script:Format-VcardValue $name))
            }
            if (-not [string]::IsNullOrWhiteSpace($org))  { $lines.Add("ORG:" + (script:Format-VcardValue $org)) }
            if (-not [string]::IsNullOrWhiteSpace($tel))  { $lines.Add("TEL:$tel") }
            if (-not [string]::IsNullOrWhiteSpace($mail)) { $lines.Add("EMAIL:$mail") }
            if (-not [string]::IsNullOrWhiteSpace($url))  { $lines.Add("URL:$url") }
            $lines.Add("END:VCARD")
            return ($lines -join "`n")
        }
        3 {  # Email
            $to = $script:qrc["QREmailTo"].Text
            if ([string]::IsNullOrWhiteSpace($to)) { return "" }
            $subject = $script:qrc["QREmailSubject"].Text
            $body    = $script:qrc["QREmailBody"].Text
            $query = [System.Collections.Generic.List[string]]::new()
            if (-not [string]::IsNullOrWhiteSpace($subject)) { $query.Add("subject=" + [Uri]::EscapeDataString($subject)) }
            if (-not [string]::IsNullOrWhiteSpace($body))    { $query.Add("body=" + [Uri]::EscapeDataString($body)) }
            $q = if ($query.Count -gt 0) { "?" + ($query -join "&") } else { "" }
            return "mailto:$to$q"
        }
        4 {  # SMS
            $num = $script:qrc["QRSmsNumber"].Text
            if ([string]::IsNullOrWhiteSpace($num)) { return "" }
            $msg = $script:qrc["QRSmsMessage"].Text
            if (-not [string]::IsNullOrWhiteSpace($msg)) { return "SMSTO:${num}:$msg" }
            return "SMSTO:$num"
        }
        5 {  # Phone
            $num = $script:qrc["QRPhoneNumber"].Text
            if ([string]::IsNullOrWhiteSpace($num)) { return "" }
            return "tel:$num"
        }
        6 {  # Geo location
            $lat = $script:qrc["QRGeoLat"].Text
            $lon = $script:qrc["QRGeoLon"].Text
            if ([string]::IsNullOrWhiteSpace($lat) -or [string]::IsNullOrWhiteSpace($lon)) { return "" }
            return "geo:$($lat.Trim()),$($lon.Trim())"
        }
        default {  # Text / URL
            return $qrInputBox.Text.Trim()
        }
    }
}

# Resolve and cache the data-entry controls referenced by Build-QRPayload.
$script:qrc = @{}
foreach ($n in @("QRWifiSsid","QRWifiPassword","QRWifiAuthWep","QRWifiAuthNone","QRWifiHidden",
                 "QRVcardName","QRVcardOrg","QRVcardPhone","QRVcardEmail","QRVcardUrl",
                 "QREmailTo","QREmailSubject","QREmailBody",
                 "QRSmsNumber","QRSmsMessage","QRPhoneNumber",
                 "QRGeoLat","QRGeoLon")) {
    $script:qrc[$n] = Find $n
}

function script:Set-QRSwatch($swatch, [string]$hex) {
    $swatch.Background = ([System.Windows.Media.SolidColorBrush]::new((script:ConvertTo-QRColor $hex))).psobject.BaseObject
}

# ── Placeholder + template switching ──────────────────────────────────────────

$qrInputBox.Add_GotFocus({  $qrInputPlaceholder.Visibility = "Collapsed" })
$qrInputBox.Add_LostFocus({
    if ([string]::IsNullOrWhiteSpace($qrInputBox.Text)) {
        $qrInputPlaceholder.Visibility = "Visible"
    }
})

$qrTemplateBox.Add_SelectionChanged({
    [int]$idx = $qrTemplateBox.SelectedIndex
    foreach ($k in $qrPanels.Keys) {
        $qrPanels[$k].Visibility = if ($k -eq $idx) { "Visible" } else { "Collapsed" }
    }
})

# Generate on Ctrl+Enter from the text box
$qrInputBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Return -and
        [System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control) {
        Invoke-QRGenerate
    }
})

# ── Generation ────────────────────────────────────────────────────────────────

function Invoke-QRGenerate {
    $payload = script:Build-QRPayload
    $qrOutputPanel.Children.Clear()

    if ([string]::IsNullOrWhiteSpace($payload)) {
        $tb          = [System.Windows.Controls.TextBlock]::new()
        $tb.Text     = "Fill in the fields first, then press Generate."
        $tb.FontSize = 12
        $tb.TextWrapping  = "Wrap"
        $tb.TextAlignment = "Center"
        $tb.MaxWidth = 210
        $tb.Margin   = [System.Windows.Thickness]::new(0, 24, 0, 24)
        $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
        $tb.HorizontalAlignment = "Center"
        $qrOutputPanel.Children.Add($tb) | Out-Null
        return
    }

    try {
        $level = script:Get-QRLevel
        $scale = script:Get-QRScale
        $quiet = if ($qrQuietZone.IsChecked) { 4 } else { 0 }
        $dark  = script:ConvertTo-QRColor $script:qrFg
        $light = script:ConvertTo-QRColor $script:qrBg

        $qrImage = New-QRCodeImage -Text $payload -ModuleSize $scale.Preview `
            -Dark $dark -Light $light -Level $level -QuietZone $quiet

        # Background border for contrast in dark theme (uses chosen bg color)
        $qrBorder = New-Object System.Windows.Controls.Border
        $qrBorder.Background   = ([System.Windows.Media.SolidColorBrush]::new($light)).psobject.BaseObject
        $qrBorder.CornerRadius = [System.Windows.CornerRadius]::new(10)
        $qrBorder.Padding      = [System.Windows.Thickness]::new(8)
        $qrBorder.HorizontalAlignment = "Center"
        $qrBorder.Margin       = [System.Windows.Thickness]::new(0, 0, 0, 10)

        $img = New-Object System.Windows.Controls.Image
        $img.Source = $qrImage
        $img.Width  = $qrImage.PixelWidth
        $img.Height = $qrImage.PixelHeight
        $img.SetValue([System.Windows.Media.RenderOptions]::BitmapScalingModeProperty,
            [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
        $qrBorder.Child = $img
        $qrOutputPanel.Children.Add($qrBorder) | Out-Null

        $script:lastQRBitmap  = $qrImage
        $script:lastQRPayload = $payload
        $script:lastQRLevel   = $level
        $script:lastQRFg      = $script:qrFg
        $script:lastQRBg      = $script:qrBg
        $script:lastQRQuiet   = $quiet

        $btnQRSave.Visibility = "Visible"
        $btnQRCopy.Visibility = "Visible"

        $byteLen = [System.Text.Encoding]::UTF8.GetByteCount($payload)
        $hint          = New-Object System.Windows.Controls.TextBlock
        $hint.Text     = "$byteLen bytes, error correction $level"
        $hint.FontSize = 12
        $hint.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
        $hint.HorizontalAlignment = "Center"
        $qrOutputPanel.Children.Add($hint) | Out-Null

        # Scanners need dark modules on a light background with clear contrast
        $contrastWarning = $null
        $darkLum  = (0.299 * $dark.R + 0.587 * $dark.G + 0.114 * $dark.B)
        $lightLum = (0.299 * $light.R + 0.587 * $light.G + 0.114 * $light.B)
        if ($darkLum -gt $lightLum) {
            $contrastWarning = "Light code on a dark background - many scanners can't read inverted QR codes."
        } elseif ((script:Get-QRContrast $dark $light) -lt 4) {
            $contrastWarning = "Low contrast between the colors - some scanners may not read this code."
        }
        if ($contrastWarning) {
            $warn              = New-Object System.Windows.Controls.TextBlock
            $warn.Text         = $contrastWarning
            $warn.FontSize     = 12
            $warn.TextWrapping = "Wrap"
            $warn.MaxWidth     = 240
            $warn.TextAlignment = "Center"
            $warn.Margin       = [System.Windows.Thickness]::new(0, 4, 0, 0)
            $warn.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "WarningBrush")
            $qrOutputPanel.Children.Add($warn) | Out-Null
        }
    } catch {
        $tb          = [System.Windows.Controls.TextBlock]::new()
        $tb.Text     = "Error: $_"
        $tb.FontSize = 12
        $tb.MaxWidth = 240
        $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        $tb.HorizontalAlignment = "Center"
        $tb.TextWrapping = "Wrap"
        $qrOutputPanel.Children.Add($tb) | Out-Null
    }
}

$btnQRGenerate.Add_Click({ Invoke-QRGenerate })

# ── Color pickers ─────────────────────────────────────────────────────────────

function script:Invoke-QRColorPick([string]$which) {
    $cur = if ($which -eq "Fg") { $script:qrFg } else { $script:qrBg }
    $r = [Convert]::ToInt32($cur.Substring(1,2), 16)
    $g = [Convert]::ToInt32($cur.Substring(3,2), 16)
    $b = [Convert]::ToInt32($cur.Substring(5,2), 16)
    $dlg          = New-Object System.Windows.Forms.ColorDialog
    $dlg.FullOpen = $true
    $dlg.Color    = [System.Drawing.Color]::FromArgb($r, $g, $b)
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $c   = $dlg.Color
        $hex = "#{0:X2}{1:X2}{2:X2}" -f $c.R, $c.G, $c.B
        if ($which -eq "Fg") { $script:qrFg = $hex; script:Set-QRSwatch $qrSwatchFg $hex }
        else                 { $script:qrBg = $hex; script:Set-QRSwatch $qrSwatchBg $hex }
    }
}

(Find "QRPick_Fg").Add_Click({  script:Invoke-QRColorPick "Fg" })
(Find "QRPick_Bg").Add_Click({  script:Invoke-QRColorPick "Bg" })
(Find "QRReset_Fg").Add_Click({ $script:qrFg = "#000000"; script:Set-QRSwatch $qrSwatchFg "#000000" })
(Find "QRReset_Bg").Add_Click({ $script:qrBg = "#FFFFFF"; script:Set-QRSwatch $qrSwatchBg "#FFFFFF" })

# ── Copy to clipboard ─────────────────────────────────────────────────────────

$btnQRCopy.Add_Click({
    if (-not $script:lastQRBitmap) { return }
    try {
        [System.Windows.Clipboard]::SetImage($script:lastQRBitmap)
        $orig = $btnQRCopy.Content
        $btnQRCopy.Content = [string][char]0xE73E   # check mark, same icon font
        $timer = New-Object System.Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromSeconds(2)
        $timer.Add_Tick({ $btnQRCopy.Content = $orig; $timer.Stop() }.GetNewClosure())
        $timer.Start()
    } catch {
        # Errors use a dialog: toasts are suppressed when notifications are off.
        Show-ThemedDialog "Could not copy image:`n$_" "QR code" "OK" "Error" | Out-Null
    }
})

# ── Save (PNG / SVG / JPEG) ───────────────────────────────────────────────────

$btnQRSave.Add_Click({
    if (-not $script:lastQRPayload) { return }

    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter   = "PNG image (*.png)|*.png|SVG vector (*.svg)|*.svg|JPEG image (*.jpg)|*.jpg"
    $dlg.FileName = "qrcode.png"
    if (-not $dlg.ShowDialog($window)) { return }

    $path = $dlg.FileName
    $ext  = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
    $scale = script:Get-QRScale
    $dark  = script:ConvertTo-QRColor $script:lastQRFg
    $light = script:ConvertTo-QRColor $script:lastQRBg

    try {
        if ($ext -eq ".svg") {
            $svg = New-QRCodeSvg -Text $script:lastQRPayload -Level $script:lastQRLevel `
                -Dark $dark -Light $light -ModuleSize $scale.Export -QuietZone $script:lastQRQuiet
            [System.IO.File]::WriteAllText($path, $svg, [System.Text.Encoding]::UTF8)
        } else {
            $hiRes = New-QRCodeImage -Text $script:lastQRPayload -ModuleSize $scale.Export `
                -Dark $dark -Light $light -Level $script:lastQRLevel -QuietZone $script:lastQRQuiet

            if ($ext -eq ".jpg" -or $ext -eq ".jpeg") {
                $encoder = [System.Windows.Media.Imaging.JpegBitmapEncoder]::new()
                $encoder.QualityLevel = 95
            } else {
                $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
            }
            $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($hiRes))
            $stream = [System.IO.File]::Create($path)
            try { $encoder.Save($stream) } finally { $stream.Close() }
        }
        $footerStatus.Text = "Scy - QR code saved to $path"
        Show-ScyToast "QR code" "Saved to $([System.IO.Path]::GetFileName($path))"
    } catch {
        Show-ThemedDialog "Save failed:`n$_" "QR code" "OK" "Error" | Out-Null
    }
})
