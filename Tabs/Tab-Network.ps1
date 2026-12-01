# -- Network Tools Tab ----------------------------------------------------------

# -- Network rail --------------------------------------------------------------
# Flat rail: the three Diagnostics tools sit at the top level alongside the
# other sections (no "Diagnostics" parent entry).
$script:netNavLabels = @("Diagnostics", "Wi-Fi", "Hosts", "DNS", "SSH")

$netSectionDiagnostics = Find "NetSection_Diagnostics"
$netSectionWifi        = Find "NetSection_Wifi"
$netSectionHosts       = Find "NetSection_Hosts"
$netSectionDNS         = Find "NetSection_DNS"
$netSectionSSH         = Find "NetSection_SSH"

$script:netSections   = @($netSectionDiagnostics, $netSectionWifi, $netSectionHosts, $netSectionDNS, $netSectionSSH)

$script:netDiagLabels  = @("Ping & trace", "Speed test", "NSLookup")   # same order as Get-NetDiagSections
$script:netDiagFilter  = $script:netDiagLabels[0]

# Rail entries, in two groups: Section = index into $netSections, Tool = diagnostics tool (or $null)
$script:netRailItems = @(
    @{ Group = "Diagnose";  Label = "Ping & trace";    Section = 0; Tool = "Ping & trace" }
    @{ Group = "Diagnose";  Label = "NSLookup";        Section = 0; Tool = "NSLookup"     }
    @{ Group = "Diagnose";  Label = "Speed test";      Section = 0; Tool = "Speed test"   }
    @{ Group = "Configure"; Label = "DNS switcher";    Section = 3; Tool = $null          }
    @{ Group = "Configure"; Label = "Hosts file";      Section = 2; Tool = $null          }
    @{ Group = "Configure"; Label = "Wi-Fi passwords"; Section = 1; Tool = $null          }
    @{ Group = "Configure"; Label = "SSH keys";        Section = 4; Tool = $null          }
)
$script:netRailIndex = 0

function Get-NetDiagSections {
    return @((Find "NetDiag_Ping"), (Find "NetDiag_Speed"), (Find "NetDiag_NSLookup"))
}

# Show only the selected diagnostics tool.
function Apply-NetDiagFilter {
    $sections = Get-NetDiagSections
    for ($i = 0; $i -lt $sections.Count; $i++) {
        if (-not $sections[$i]) { continue }
        $sections[$i].Visibility =
            if ($script:netDiagLabels[$i] -eq $script:netDiagFilter) { "Visible" } else { "Collapsed" }
    }
}

# Rail with small uppercase group labels above each group's entries.
function Build-NetRail {
    $panel = Find "NetRail"
    if (-not $panel) { return }
    $panel.Children.Clear()

    $group = $null
    for ($i = 0; $i -lt $script:netRailItems.Count; $i++) {
        $idx  = $i
        $item = $script:netRailItems[$idx]
        if ($item.Group -ne $group) {
            $group = $item.Group
            $panel.Children.Add((New-RailGroupHeader -Text $group -First:($i -eq 0))) | Out-Null
        }
        $panel.Children.Add(
            (New-RailEntry -Label $item.Label `
                           -IsActive ($script:netRailIndex -eq $idx) `
                           -OnClick ({ Set-NetRail $idx }).GetNewClosure())) | Out-Null
    }
}

# Select a rail entry: show its section, and (for diagnostics) just its tool.
function Set-NetRail {
    param([int]$Index)
    if ($Index -lt 0 -or $Index -ge $script:netRailItems.Count) { $Index = 0 }
    $script:netRailIndex = $Index
    $item = $script:netRailItems[$Index]

    $script:netSubNavIndex = $item.Section
    for ($i = 0; $i -lt $script:netSections.Count; $i++) {
        $script:netSections[$i].Visibility = if ($i -eq $item.Section) { "Visible" } else { "Collapsed" }
    }
    if ($item.Tool) { $script:netDiagFilter = $item.Tool }

    Apply-NetDiagFilter
    Build-NetRail
}

# Back-compat shim: Global Search still addresses Network by section index
# (0 = Diagnostics, 1 = Wi-Fi, ...). Map that to the first matching rail entry.
function Set-NetSubNav {
    param([int]$Index)
    for ($i = 0; $i -lt $script:netRailItems.Count; $i++) {
        if ($script:netRailItems[$i].Section -eq $Index) { Set-NetRail $i; return }
    }
    Set-NetRail 0
}

$script:netSubNavIndex = 0
Set-NetRail 0

$netHostBox         = Find "NetHostBox"
$netHostPlaceholder = Find "NetHostPlaceholder"
$netWifiPanel       = Find "NetWifiPanel"
$btnNetSpeed        = Find "BtnNetSpeed"
$btnNetWifi         = Find "BtnNetWifi"

# -- Speed test server list --------------------------------------------------
# Automatic uses Cloudflare's speed-test service (nearest location, also measures
# upload); the others are plain test files, download only. Cloudflare has no
# Url: its endpoints are built in the test job. Streams is how many parallel
# downloads the host allows per IP - Hetzner answers more than 2 with HTTP 429,
# OVH more than 4.
$script:speedServers = [ordered]@{
    "Automatic (Cloudflare, nearest)" = @{ Cloudflare = $true;  Url = $null; Streams = 8 }
    "Hetzner FSN1 (DE)"               = @{ Cloudflare = $false; Url = "https://fsn1-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "Hetzner NBG1 (DE)"               = @{ Cloudflare = $false; Url = "https://nbg1-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "Hetzner HEL1 (FI)"               = @{ Cloudflare = $false; Url = "https://hel1-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "Hetzner ASH (USA)"               = @{ Cloudflare = $false; Url = "https://ash-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "Hetzner HIL (USA)"               = @{ Cloudflare = $false; Url = "https://hil-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "Hetzner SIN (Singapore)"         = @{ Cloudflare = $false; Url = "https://sin-speed.hetzner.com/1GB.bin"; Streams = 2 }
    "OVH RBX (France)"                = @{ Cloudflare = $false; Url = "https://proof.ovh.net/files/1Gb.dat"; Streams = 4 }
    "OVH BHS (Canada)"                = @{ Cloudflare = $false; Url = "https://proof.ovh.ca/files/1Gb.dat"; Streams = 4 }
}

# -- Server selector ComboBox -----------------------------------------------
$netSpeedServerBox = Find "NetSpeedServerBox"
$serverNames = @($script:speedServers.Keys)
foreach ($name in $serverNames) {
    $netSpeedServerBox.Items.Add($name) | Out-Null
}

# Select saved server or default to first
$savedName = $script:speedTestServer
if ($savedName -and $script:speedServers.Contains($savedName)) {
    $netSpeedServerBox.SelectedItem = $savedName
} else {
    $netSpeedServerBox.SelectedIndex = 0
}
$script:speedTestServer = $netSpeedServerBox.SelectedItem

$netSpeedServerBox.Add_SelectionChanged({
    $script:speedTestServer = $netSpeedServerBox.SelectedItem
    Save-Settings
})

# Stop flag for ping/trace/TCP: the Stop button sets it, the job checks it
# between probes (a synchronized hashtable is shared safely across runspaces)
$script:netCancel = [hashtable]::Synchronized(@{ Stop = $false })

# -- Placeholder behaviour ---------------------------------------------------
$netHostBox.Add_GotFocus({  $netHostPlaceholder.Visibility = "Collapsed" })
$netHostBox.Add_LostFocus({
    if ([string]::IsNullOrWhiteSpace($netHostBox.Text)) {
        $netHostPlaceholder.Visibility = "Visible"
    }
})
# -- Options: mode, count and IP version (segmented controls) ------------------
$netPortField  = Find "NetPortField"
$netPortBox    = Find "NetPortBox"
$netCountField = Find "NetCountField"
$script:netOpt = @{ Mode = "Ping"; Count = 4; Family = "Auto" }
$script:netOptRadios = @()
$script:netRunning   = $false

function Update-NetOptionFields {
    $netPortField.Visibility = if ($script:netOpt.Mode -eq "Tcp") { "Visible" } else { "Collapsed" }
    $netCountField.IsEnabled = (-not $script:netRunning) -and $script:netOpt.Mode -ne "Trace"   # a trace runs once
}
function Set-NetOption {
    param([string]$Key, $Value)
    $script:netOpt[$Key] = $Value
    Update-NetOptionFields
}
foreach ($o in @(
    @("NetModePing", "Mode", "Ping"), @("NetModeTrace", "Mode", "Trace"), @("NetModeTcp", "Mode", "Tcp"),
    @("NetCount4", "Count", 4), @("NetCount20", "Count", 20), @("NetCountInf", "Count", 0),
    @("NetFamilyAuto", "Family", "Auto"), @("NetFamily4", "Family", "V4"), @("NetFamily6", "Family", "V6"))) {
    $rb = Find $o[0]
    $script:netOptRadios += $rb
    $key = $o[1]; $val = $o[2]
    $rb.Add_Checked(({ Set-NetOption $key $val }).GetNewClosure())
}

# Enter starts a run with the chosen options; nothing while one is running
foreach ($box in @($netHostBox, $netPortBox)) {
    $box.Add_KeyDown({
        param($s, $e)
        if ($e.Key -ne [System.Windows.Input.Key]::Return -or $script:netRunning) { return }
        Invoke-NetProbe
    })
}

# -- Status helpers ----------------------------------------------------------
# While running, Start turns into Stop and the options are locked.
function Set-NetBusy([string]$msg) {
    $footerStatus.Text   = "Scy - $msg"
    $script:netRunning   = $true
    $btnNetRun.Content   = "Stop"
    foreach ($rb in $script:netOptRadios) { $rb.IsEnabled = $false }
    Update-NetOptionFields
}

function Set-NetReady {
    $footerStatus.Text   = "Ready"
    $script:netRunning   = $false
    $btnNetRun.Content   = "Start"
    foreach ($rb in $script:netOptRadios) { $rb.IsEnabled = $true }
    Update-NetOptionFields
}

# -- Ping / traceroute: text forms --------------------------------------------
# Both use .NET's Ping class instead of ping.exe / tracert.exe: those print
# localized text in the console code page, which came through garbled (umlauts
# in the German timeout message turned into replacement characters). The Ping
# class returns status codes and numbers, so the results view below is built
# from data, and these functions give the plain-text form used by Copy.
# They are unit-tested.

# "DestinationHostUnreachable" -> "Destination host unreachable"
function ConvertTo-PingStatusText {
    param([string]$Status)
    $words = ($Status -creplace '(?<=[a-z])(?=[A-Z])', ' ').ToLower()
    if (-not $words) { return "Unknown error" }
    return $words.Substring(0, 1).ToUpper() + $words.Substring(1)
}

function Format-PingReply {
    param([string]$Status, [string]$Address, [long]$Time, [int]$Ttl)
    switch ($Status) {
        "Success"  { return "Reply from ${Address}: $Time ms" + $(if ($Ttl -gt 0) { ", TTL $Ttl" } else { "" }) }
        "TimedOut" { return "Request timed out" }
        default {
            $text = ConvertTo-PingStatusText $Status
            if ($Address -and $Address -ne "0.0.0.0" -and $Address -ne "::") { return "Reply from ${Address}: $($text.ToLower())" }
            return $text
        }
    }
}

# Numbers for a ping run. $Times are the round-trip times of the replies.
function Get-PingStats {
    param([int]$Sent, [long[]]$Times = @())
    $times    = @($Times)
    $received = $times.Count
    $stats = @{
        Sent = $Sent; Received = $received; Lost = $Sent - $received
        Loss = if ($Sent -gt 0) { [int][math]::Round(100 * ($Sent - $received) / $Sent) } else { 0 }
        Min  = $null; Avg = $null; Max = $null
    }
    if ($received -gt 0) {
        $m = $times | Measure-Object -Minimum -Maximum -Average
        $stats.Min = [long]$m.Minimum; $stats.Avg = [long][math]::Round($m.Average); $stats.Max = [long]$m.Maximum
    }
    return $stats
}

# Summary lines after a ping run (text form)
function Get-PingSummary {
    param([int]$Sent, [long[]]$Times = @())
    $s     = Get-PingStats -Sent $Sent -Times $Times
    $lines = @("Sent $($s.Sent), received $($s.Received), lost $($s.Lost) ($($s.Loss)% loss)")
    if ($s.Received -gt 0) { $lines += "Min $($s.Min) ms, avg $($s.Avg) ms, max $($s.Max) ms" }
    return ,$lines
}

# One traceroute hop: "  3   12 ms       *   10 ms    79.127.195.209"
# $Times holds one entry per probe: a round-trip time, or $null for no answer.
function Format-TraceHop {
    param([int]$Hop, [object[]]$Times, [string]$Address)
    $cols = foreach ($t in @($Times)) { if ($null -eq $t) { "{0,8}" -f "*" } else { "{0,8}" -f "$t ms" } }
    $where = if ($Address) { $Address } else { "Request timed out" }
    return ("{0,3}" -f $Hop) + ($cols -join "") + "    " + $where
}

# -- Ping / traceroute: results view ------------------------------------------
# Stat strip and latency sparkline (ping / TCP), a table with one row per reply
# (newest first) or hop, and a footer. All state lives in $script:netProbe; the
# job callbacks only call these functions.
$netProbeTitle     = Find "NetProbeTitle"
$netProbeStats     = Find "NetProbeStats"
$netProbeCard      = Find "NetProbeCard"
$netProbeHeader    = Find "NetProbeHeader"
$netProbeRows      = Find "NetProbeRows"
$netProbeFooter    = Find "NetProbeFooter"
$btnNetProbeCopy   = Find "BtnNetProbeCopy"
$btnNetProbeExport = Find "BtnNetProbeExport"
$btnNetRun         = Find "BtnNetRun"
$netSpark          = Find "NetSpark"
$netSparkLabel     = Find "NetSparkLabel"
$netSparkCanvas    = Find "NetSparkCanvas"
$netStat = @{}
foreach ($k in "Sent", "Recv", "Loss", "Min", "Avg", "Max") { $netStat[$k] = Find "NetStat$k" }

$script:netSparkMax = 60      # replies shown in the sparkline
$script:netRowsMax  = 500     # table rows kept during a continuous run

function New-NetProbeState {
    return @{
        Mode = $null; Sent = 0; Hops = 0; LastTimes = @()
        Lines   = [System.Collections.Generic.List[string]]::new()
        Records = [System.Collections.Generic.List[object]]::new()   # CSV export
        Times   = [System.Collections.Generic.List[long]]::new()     # successful round trips
        Series  = [System.Collections.Generic.List[object]]::new()   # sparkline: ms or $null (timeout)
    }
}
$script:netProbe = New-NetProbeState

# Column widths per mode; "*" takes the rest
$script:netProbeColumns = @{
    Ping  = @(40, 84, "*", 80, 44, 120)    # #, time, reply from, latency, TTL, status
    Tcp   = @(40, 84, "*", 80, 44, 120)
    Trace = @(40, "*", 72, 72, 72)         # hop, address, three probes
}

function New-NetProbeText {
    param([string]$Text, [string]$Brush = "FgBrush", [string]$Align = "Left", [switch]$Bold, [double]$Size = 12, [switch]$Mono)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text
    $tb.FontSize = $Size
    $tb.TextAlignment = $Align
    $tb.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $tb.VerticalAlignment = "Center"
    if ($Bold) { $tb.FontWeight = [System.Windows.FontWeights]::SemiBold }
    if ($Mono) { $tb.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, "MonoFont") }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    return $tb
}

# A grid row with one element per column: of the current ping/trace mode, or
# $Widths when given (NSLookup uses the same rows)
function New-NetProbeRow {
    param([object[]]$Cells, [double]$Padding = 4, [object[]]$Widths)
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Margin = [System.Windows.Thickness]::new(0, $Padding, 0, $Padding)
    $cols = if ($Widths) { $Widths } else { $script:netProbeColumns[$script:netProbe.Mode] }
    for ($i = 0; $i -lt $cols.Count; $i++) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = if ($cols[$i] -eq "*") { [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) } else { [System.Windows.GridLength]::new([double]$cols[$i]) }
        $grid.ColumnDefinitions.Add($cd)
        if ($i -lt $Cells.Count -and $Cells[$i]) {
            $cell = $Cells[$i]
            if ($i -gt 0) { $cell.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0) }
            [System.Windows.Controls.Grid]::SetColumn($cell, $i)
            $grid.Children.Add($cell) | Out-Null
        }
    }
    return $grid
}

# A table row: hairline under it, same padding as the header
function New-NetTableRow {
    param([object[]]$Cells)
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(12, 7, 12, 7)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $b.Child = New-NetProbeRow -Cells $Cells -Padding 0
    return $b
}

function New-NetStatusPill {
    param([string]$Text, [string]$Brush)
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $b.Padding = [System.Windows.Thickness]::new(7, 1, 7, 1)
    $b.HorizontalAlignment = "Left"
    $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $b.Child = New-NetProbeText $Text $Brush -Bold -Size 11
    return $b
}

# Back to the empty state, showing $Message
function Reset-NetProbe {
    param([string]$Message = "Enter a host and press Start.", [string]$Brush = "MutedText")
    $script:netProbe = New-NetProbeState
    $netProbeTitle.Text = $Message
    $netProbeTitle.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    $netProbeStats.Visibility  = "Collapsed"
    $netSpark.Visibility       = "Collapsed"
    $netProbeCard.Visibility   = "Collapsed"
    $netProbeHeader.Child      = $null
    $netProbeRows.Children.Clear()
    $netSparkCanvas.Children.Clear()
    $netProbeFooter.Visibility = "Collapsed"
    $btnNetProbeCopy.Visibility   = "Collapsed"
    $btnNetProbeExport.Visibility = "Collapsed"
}

function Start-NetProbeView {
    param([string]$Mode, [string]$Label)
    Reset-NetProbe
    $script:netProbe.Mode = $Mode
    $netProbeTitle.Text = switch ($Mode) {
        "Ping"  { "Pinging $Label" }
        "Tcp"   { "Connecting to $Label" }
        default { "Tracing route to $Label (max 30 hops)" }
    }
    $netProbeTitle.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "SubTextBrush")
    $script:netProbe.Lines.Add($(switch ($Mode) {
        "Ping"  { "Pinging $Label with 32 bytes of data:" }
        "Tcp"   { "Connecting to ${Label}:" }
        default { "Tracing route to $Label (max 30 hops):" }
    }))
    $script:netProbe.Lines.Add("")

    $labels = if ($Mode -eq "Trace") { @("Hop", "Address", "1", "2", "3") } else { @("#", "Time", "Reply from", "Latency", "TTL", "Status") }
    $hdr = foreach ($l in $labels) { New-NetProbeText $l "MutedText" -Size 11.5 }   # no pipeline: slow in job callbacks
    $netProbeHeader.Child = New-NetProbeRow -Padding 0 -Cells @($hdr)
    $netProbeCard.Visibility = "Visible"
    if ($Mode -ne "Trace") {
        $netProbeStats.Visibility = "Visible"
        $netSpark.Visibility      = "Visible"
        Update-NetPingStats
        Update-NetSpark
    }
}

# The stat strip; loss colored by how bad it is
function Update-NetPingStats {
    $s = Get-PingStats -Sent $script:netProbe.Sent -Times $script:netProbe.Times.ToArray()
    $netStat.Sent.Text = "$($s.Sent)"
    $netStat.Recv.Text = "$($s.Received)"
    $pct = if ($s.Sent -gt 0) { 100.0 * $s.Lost / $s.Sent } else { 0 }
    $netStat.Loss.Text = "{0:0.#}%" -f $pct
    $netStat.Loss.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty,
        $(if ($s.Lost -eq 0) { "FgBrush" } elseif ($s.Received -gt 0) { "WarningBrush" } else { "DangerBrush" }))
    $none = [string][char]0x2014
    $netStat.Min.Text = if ($s.Received) { "$($s.Min) ms" } else { $none }
    $netStat.Avg.Text = if ($s.Received) { "$($s.Avg) ms" } else { $none }
    $netStat.Max.Text = if ($s.Received) { "$($s.Max) ms" } else { $none }
}

# Sparkline of the last replies: a line per run of answers, a dashed red mark
# per timeout, a dot on the newest reply. Scaled to the min..max shown.
function Update-NetSpark {
    $c = $netSparkCanvas
    $c.Children.Clear()
    $vals = $script:netProbe.Series
    $n = $vals.Count
    $netSparkLabel.Text = if ($n) { "Latency, last $n " + $(if ($n -eq 1) { "reply" } else { "replies" }) } else { "Latency" }
    $w = $c.ActualWidth; $h = $c.Height
    if ($n -eq 0 -or $w -le 0) { return }
    # Plain loop: a Where-Object pipeline here took ~250 ms per value inside the dispatcher callback
    $min = [long]::MaxValue; $max = [long]::MinValue
    foreach ($v in $vals) { if ($null -ne $v) { if ($v -lt $min) { $min = $v }; if ($v -gt $max) { $max = $v } } }
    if ($min -gt $max) { $min = 0; $max = 1 }
    $range = [math]::Max(1, $max - $min)
    $line = $null; $lastPt = $null
    for ($i = 0; $i -lt $n; $i++) {
        $x = if ($n -gt 1) { 3 + $i * ($w - 6) / ($n - 1) } else { $w / 2 }
        $v = $vals[$i]
        if ($null -eq $v) {
            $line = $null
            $gap = New-Object System.Windows.Shapes.Line
            $gap.X1 = $x; $gap.X2 = $x; $gap.Y1 = 2; $gap.Y2 = $h - 2
            $gap.StrokeThickness = 1
            $gap.StrokeDashArray = [System.Windows.Media.DoubleCollection]::new([double[]](2, 3))
            $gap.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, "DangerBrush")
            $c.Children.Add($gap) | Out-Null
            continue
        }
        $y = ($h - 6) - (($v - $min) / $range) * ($h - 12)
        if (-not $line) {
            $line = New-Object System.Windows.Shapes.Polyline
            $line.StrokeThickness = 1.6
            $line.StrokeLineJoin  = [System.Windows.Media.PenLineJoin]::Round
            $line.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, "AccentBrush")
            $c.Children.Add($line) | Out-Null
        }
        $lastPt = [System.Windows.Point]::new($x, $y)
        $line.Points.Add($lastPt)
    }
    if ($lastPt -and $null -ne $vals[$n - 1]) {
        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 5; $dot.Height = 5
        $dot.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, "AccentBrush")
        [System.Windows.Controls.Canvas]::SetLeft($dot, $lastPt.X - 2.5)
        [System.Windows.Controls.Canvas]::SetTop($dot, $lastPt.Y - 2.5)
        $c.Children.Add($dot) | Out-Null
    }
}
$netSparkCanvas.Add_SizeChanged({ if ($netSpark.Visibility -eq "Visible") { Update-NetSpark } })

function Add-NetPingReply {
    param($m)
    $p = $script:netProbe
    $p.Sent++
    $ok = ($m.Status -eq "Success")
    if ($ok) { $p.Times.Add([long]$m.Time) }
    $p.Series.Add($(if ($ok) { [long]$m.Time } else { $null }))
    while ($p.Series.Count -gt $script:netSparkMax) { $p.Series.RemoveAt(0) }

    $none   = [string][char]0x2014
    $from   = if ($m.Address -and $m.Address -ne "0.0.0.0" -and $m.Address -ne "::") { $m.Address } else { $none }
    $status = if ($ok) { "OK" } elseif ($m.Status -eq "TimedOut") { "Timed out" } else { ConvertTo-PingStatusText $m.Status }
    $ttl    = if ($ok -and $m.Ttl -gt 0) { "$($m.Ttl)" } else { $none }
    $cells = @(
        (New-NetProbeText "$($m.Seq)" "MutedText" -Mono)
        (New-NetProbeText $m.Stamp -Mono)
        (New-NetProbeText $from -Mono)
        (New-NetProbeText $(if ($ok) { "$($m.Time) ms" } else { $none }) -Mono)
        (New-NetProbeText $ttl -Mono)
        (New-NetStatusPill $status $(if ($ok) { "SuccessBrush" } else { "DangerBrush" }))
    )
    $netProbeRows.Children.Insert(0, (New-NetTableRow $cells))
    while ($netProbeRows.Children.Count -gt $script:netRowsMax) { $netProbeRows.Children.RemoveAt($netProbeRows.Children.Count - 1) }

    $p.Records.Add([pscustomobject]@{
        Seq = $m.Seq; Time = $m.Stamp; ReplyFrom = $(if ($from -eq $none) { "" } else { $from })
        LatencyMs = $(if ($ok) { $m.Time } else { $null }); Ttl = $(if ($ttl -eq $none) { $null } else { $m.Ttl }); Status = $status
    })
    $p.Lines.Add((Format-PingReply -Status $m.Status -Address $m.Address -Time $m.Time -Ttl $m.Ttl))
    Update-NetPingStats
    Update-NetSpark
}

function Add-NetTraceHop {
    param($m)
    $where = New-Object System.Windows.Controls.StackPanel
    $where.VerticalAlignment = "Center"
    if ($m.Address) {
        $where.Children.Add((New-NetProbeText $m.Address -Mono)) | Out-Null
        if ($m.HostName) { $where.Children.Add((New-NetProbeText $m.HostName "MutedText" -Size 11)) | Out-Null }
    } else {
        $where.Children.Add((New-NetProbeText "No reply" "MutedText")) | Out-Null
    }
    $cells = @((New-NetProbeText "$($m.Hop)" "MutedText" -Mono), $where)
    foreach ($t in @($m.Times)) {
        $cells += if ($null -eq $t) { New-NetProbeText "*" "MutedText" -Mono } else { New-NetProbeText "$t ms" -Mono }
    }
    $netProbeRows.Children.Add((New-NetTableRow $cells)) | Out-Null
    $times = @($m.Times)
    $script:netProbe.Records.Add([pscustomobject]@{
        Hop = $m.Hop; Address = $m.Address; HostName = $m.HostName
        Probe1Ms = $times[0]; Probe2Ms = $times[1]; Probe3Ms = $times[2]
    })
    $addr = if ($m.HostName) { "$($m.HostName) [$($m.Address)]" } else { $m.Address }
    $script:netProbe.Lines.Add((Format-TraceHop -Hop $m.Hop -Times $m.Times -Address $addr))
    $script:netProbe.LastTimes = $times
    $script:netProbe.Hops++
}

# $Text: closing line ("Trace complete.", "Stopped.", ...) or $null
function Complete-NetProbe {
    param([string]$Text, [string]$Brush = "MutedText")
    $p = $script:netProbe
    if ($p.Mode -ne "Trace" -and $p.Sent -gt 0) {
        $p.Lines.Add("")
        foreach ($l in (Get-PingSummary -Sent $p.Sent -Times $p.Times.ToArray())) { $p.Lines.Add($l) }
    }
    if ($Text) {
        $netProbeFooter.Text = $Text
        $netProbeFooter.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
        $netProbeFooter.Visibility = "Visible"
        $p.Lines.Add("")
        $p.Lines.Add($Text)
    }
    if ($p.Records.Count -gt 0) {
        $btnNetProbeCopy.Visibility   = "Visible"
        $btnNetProbeExport.Visibility = "Visible"
    }
}

$btnNetProbeCopy.Add_Click({
    Invoke-CopyAllFlash -Button $this -Text ($script:netProbe.Lines -join "`r`n").Trim()
})

$btnNetProbeExport.Add_Click({
    if ($script:netProbe.Records.Count -eq 0) { return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter   = "CSV file (*.csv)|*.csv"
    $dlg.FileName = "scy-$("$($script:netProbe.Mode)".ToLowerInvariant())-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
    if (-not $dlg.ShowDialog($window)) { return }
    try {
        $script:netProbe.Records | Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
        $footerStatus.Text = "Exported $($script:netProbe.Records.Count) rows to $([System.IO.Path]::GetFileName($dlg.FileName))"
    } catch {
        Write-ScyLog "Ping/trace CSV export failed: $($_.Exception.Message)" "ERROR"
        Show-ThemedDialog "Couldn't save the file:`n`n$($_.Exception.Message)" "Export failed" "OK" "Error" | Out-Null
    }
})

# -- Ping / traceroute / TCP job ---------------------------------------------
# Resolves the host (IPv4 preferred on Auto), then pings it, connects to a TCP
# port, or probes it hop by hop with rising TTLs. $Count 0 = until Stop.
# Sends plain data back; the view above draws it.
function Start-NetProbe {
    param(
        [ValidateSet("Ping", "Trace", "Tcp")][string]$Mode,
        [string]$Target,
        [int]$Count = 4,
        [ValidateSet("Auto", "V4", "V6")][string]$Family = "Auto",
        [int]$Port = 0
    )

    $script:netCancel.Stop = $false
    $what = switch ($Mode) { "Ping" { "Pinging $Target..." } "Tcp" { "Connecting to ${Target}:$Port..." } default { "Tracing route to $Target..." } }
    Set-NetBusy $what
    Reset-NetProbe $what "SubTextBrush"

    Start-ScyJob `
        -Variables @{ mode = $Mode; target = $Target; count = $Count; family = $Family; port = $Port; cancel = $script:netCancel } `
        -Context   @{ Mode = $Mode; Target = $Target; Port = $Port } `
        -Work {
            param($emit)
            $want = switch ($family) { "V4" { "InterNetwork" } "V6" { "InterNetworkV6" } default { $null } }
            $wantName = if ($want -eq "InterNetwork") { "IPv4" } else { "IPv6" }
            $ip = $null
            if ([System.Net.IPAddress]::TryParse($target, [ref]$ip)) {
                if ($want -and [string]$ip.AddressFamily -ne $want) {
                    & $emit @{ Kind = 'error'; Text = "$target isn't an $wantName address. Pick Auto or the matching IP version." }; return
                }
            } else {
                $all = @()
                try { $all = @([System.Net.Dns]::GetHostAddresses($target)) } catch { }
                $ip = if ($want) { @($all | Where-Object { [string]$_.AddressFamily -eq $want }) | Select-Object -First 1 }
                      else { @($all | Where-Object { $_.AddressFamily -eq 'InterNetwork' }) + $all | Select-Object -First 1 }
                if (-not $ip) {
                    $msg = if ($want -and $all.Count) { "'$target' has no $wantName address." } else { "Could not find host '$target'. Check the name and try again." }
                    & $emit @{ Kind = 'error'; Text = $msg }; return
                }
            }
            $label = if ($ip.ToString() -eq $target) { $target } else { "$target [$ip]" }
            if ($mode -eq "Tcp") { $label += " port $port" }
            & $emit @{ Kind = 'start'; Label = $label }
            $inv = [System.Globalization.CultureInfo]::InvariantCulture

            $pinger = [System.Net.NetworkInformation.Ping]::new()
            $buffer = [byte[]]::new(32)
            try {
                if ($mode -ne "Trace") {
                    for ($i = 0; ($count -le 0 -or $i -lt $count) -and -not $cancel.Stop; $i++) {
                        $started = [DateTime]::UtcNow
                        $stamp   = [DateTime]::Now.ToString("HH:mm:ss", $inv)
                        if ($mode -eq "Ping") {
                            $r = $pinger.Send($ip, 2000, $buffer)
                            $ttl = if ($r.Options) { $r.Options.Ttl } else { 0 }
                            & $emit @{ Kind = 'reply'; Seq = $i + 1; Stamp = $stamp; Status = [string]$r.Status; Address = [string]$r.Address; Time = $r.RoundtripTime; Ttl = $ttl }
                        } else {
                            # TCP "ping": time the connect, 2 s timeout
                            $status = "TimedOut"; $ms = 0
                            $tc = [System.Net.Sockets.TcpClient]::new($ip.AddressFamily)
                            $sw = [Diagnostics.Stopwatch]::StartNew()
                            try {
                                $ar = $tc.BeginConnect($ip, $port, $null, $null)
                                if ($ar.AsyncWaitHandle.WaitOne(2000)) { $tc.EndConnect($ar); $status = "Success"; $ms = $sw.ElapsedMilliseconds }
                            } catch {
                                $se = $_.Exception
                                while ($se -and $se -isnot [System.Net.Sockets.SocketException]) { $se = $se.InnerException }
                                $status = if ($se) { [string]$se.SocketErrorCode } else { "Failed" }
                            } finally { $tc.Close() }
                            $addr = if ($status -ne "Success") { "" } elseif ($ip.AddressFamily -eq 'InterNetworkV6') { "[$ip]:$port" } else { "${ip}:$port" }
                            & $emit @{ Kind = 'reply'; Seq = $i + 1; Stamp = $stamp; Status = $status; Address = $addr; Time = $ms; Ttl = 0 }
                        }
                        # One probe per second, like ping.exe; wake early on Stop
                        $last = ($count -gt 0 -and $i -ge $count - 1)
                        while (-not $last -and -not $cancel.Stop -and ([DateTime]::UtcNow - $started).TotalMilliseconds -lt 1000) { Start-Sleep -Milliseconds 50 }
                    }
                    & $emit @{ Kind = 'end'; Text = $(if ($cancel.Stop) { "Stopped." } else { $null }) }
                } else {
                    $reached = $false
                    $names = @{}
                    for ($ttl = 1; $ttl -le 30 -and -not $reached -and -not $cancel.Stop; $ttl++) {
                        $opts  = [System.Net.NetworkInformation.PingOptions]::new($ttl, $true)
                        $times = @(); $from = $null
                        for ($probe = 0; $probe -lt 3 -and -not $cancel.Stop; $probe++) {
                            $sw = [Diagnostics.Stopwatch]::StartNew()
                            $r  = $pinger.Send($ip, 1000, $buffer, $opts)
                            if ($r.Status -eq 'Success' -or $r.Status -eq 'TtlExpired') {
                                # RoundtripTime is 0 for TtlExpired replies; time it ourselves
                                $times += $sw.ElapsedMilliseconds
                                $from = [string]$r.Address
                                if ($r.Status -eq 'Success') { $reached = $true }
                            } else {
                                $times += $null
                            }
                        }
                        if ($cancel.Stop -and $times.Count -lt 3) { break }   # don't show a half-probed hop
                        # Reverse lookup, capped so a slow DNS server can't stall the trace
                        $hostName = $null
                        if ($from) {
                            if (-not $names.ContainsKey($from)) {
                                $names[$from] = $null
                                try {
                                    $task = [System.Net.Dns]::GetHostEntryAsync($from)
                                    if ($task.Wait(700) -and $task.Result.HostName -ne $from) { $names[$from] = $task.Result.HostName }
                                } catch { }
                            }
                            $hostName = $names[$from]
                        }
                        & $emit @{ Kind = 'hop'; Hop = $ttl; Times = $times; Address = $from; HostName = $hostName }
                    }
                    $end = if ($reached) { "Trace complete." } elseif ($cancel.Stop) { "Stopped." } else { "Target not reached within 30 hops." }
                    & $emit @{ Kind = 'end'; Text = $end }
                }
            } finally {
                $pinger.Dispose()
            }
        } `
        -OnLine {
            param($m, $ctx)
            switch ($m.Kind) {
                'start' { Start-NetProbeView -Mode $ctx.Mode -Label $m.Label }
                'reply' { Add-NetPingReply $m }
                'hop'   { Add-NetTraceHop $m }
                'end'   { Complete-NetProbe $m.Text }
                'error' { Reset-NetProbe $m.Text "DangerBrush" }
            }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            if ($err) { Complete-NetProbe "Error: $($err.Exception.Message)" "DangerBrush" }
            Set-NetReady
            if (-not $err -and $script:netProbe.Mode -and (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue)) {
                if ($ctx.Mode -eq "Trace") {
                    $t = @(foreach ($x in $script:netProbe.LastTimes) { if ($null -ne $x) { $x } })
                    $detail = "$($script:netProbe.Hops) hops" + $(if ($t.Count) { " · $(($t | Measure-Object -Minimum).Minimum) ms" } else { "" })
                    Add-ScyHomeRecent -Title "Traceroute to $($ctx.Target)" -Detail $detail -Kind info
                } else {
                    $s = Get-PingStats -Sent $script:netProbe.Sent -Times $script:netProbe.Times.ToArray()
                    $detail = "$($s.Received)/$($s.Sent) replies" + $(if ($s.Received) { " · avg $($s.Avg) ms" } else { "" })
                    $title  = if ($ctx.Mode -eq "Tcp") { "TCP $($ctx.Target):$($ctx.Port)" } else { "Ping to $($ctx.Target)" }
                    Add-ScyHomeRecent -Title $title -Detail $detail -Kind $(if ($s.Lost) { "warn" } else { "ok" })
                }
            }
        } | Out-Null
}

# -- Target host -------------------------------------------------------------
# Returns the host to probe, or $null if the box holds something that isn't
# a hostname / IP (spaces, a leading dash and other stray characters are rejected).
function Get-NetTargetHost {
    $h = $netHostBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($h)) { return "8.8.8.8" }
    if ($h -match '^[A-Za-z0-9_][A-Za-z0-9.\-_:%]*$') { return $h }
    Reset-NetProbe "Enter a hostname or IP address (e.g. example.com or 1.1.1.1)." "WarningBrush"
    return $null
}

# -- Start / Stop ------------------------------------------------------------
function Invoke-NetProbe {
    $h = Get-NetTargetHost
    if (-not $h) { return }
    $port = 0
    if ($script:netOpt.Mode -eq "Tcp" -and
        (-not [int]::TryParse($netPortBox.Text.Trim(), [ref]$port) -or $port -lt 1 -or $port -gt 65535)) {
        Reset-NetProbe "Enter a port between 1 and 65535." "WarningBrush"
        return
    }
    Start-NetProbe -Mode $script:netOpt.Mode -Target $h -Count $script:netOpt.Count -Family $script:netOpt.Family -Port $port
}

$btnNetRun.Add_Click({
    if ($script:netRunning) { $script:netCancel.Stop = $true } else { Invoke-NetProbe }
})

# -- Speed test --------------------------------------------------------------
# Latency (median of small requests on one kept-alive connection), then download
# over parallel streams (as many as the server allows), then upload over 4
# (Cloudflare only - the test-file servers can't receive). Each phase warms up,
# then measures for a fixed time with live numbers. Stream errors are collected
# and reported: a dead server, a moved test file or a rate limit (HTTP 429) used
# to show up as a silent "0 Mbps".
$netSpeedStatus  = Find "NetSpeedStatus"
$netSpeedMetrics = Find "NetSpeedMetrics"
$netSpeedDown    = Find "NetSpeedDown"
$netSpeedUp      = Find "NetSpeedUp"
$netSpeedUpUnit  = Find "NetSpeedUpUnit"
$netSpeedPing    = Find "NetSpeedPing"
$netSpeedDetails = Find "NetSpeedDetails"
$netSpeedDetailsCard = Find "NetSpeedDetailsCard"
$script:speedCancel  = [hashtable]::Synchronized(@{ Stop = $false })
$script:speedRunning = $false

# A stream's error code ("Timeout", "HTTP 404", ...) -> readable text (unit-tested)
function ConvertTo-SpeedErrorText {
    param([string]$Code)
    if ($Code -match '^HTTP (\d+)$') {
        switch ([int]$Matches[1]) {
            403     { return "the server refused the request (HTTP 403)" }
            404     { return "the test file wasn't found (HTTP 404)" }
            429     { return "too many requests, try again later (HTTP 429)" }
            default { return "the server answered with HTTP $($Matches[1])" }
        }
    }
    switch ($Code) {
        "Timeout"               { return "the connection timed out" }
        "NameResolutionFailure" { return "the server name couldn't be found" }
        "ConnectFailure"        { return "couldn't connect to the server" }
        "SecureChannelFailure"  { return "the secure (TLS) connection failed" }
        "ConnectionClosed"      { return "the server closed the connection" }
        "ReceiveFailure"        { return "the connection broke off" }
        "SendFailure"           { return "sending to the server failed" }
        default { if ($Code) { return (ConvertTo-PingStatusText $Code).ToLower() } else { return "unknown error" } }
    }
}

# 8.4 / 95 / 940: one decimal below 10 Mbps, whole numbers above (unit-tested)
function Format-SpeedMbps {
    param([double]$Mbps)
    $fmt = if ($Mbps -lt 10) { "{0:0.0}" } else { "{0:0}" }
    return [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, $fmt, $Mbps)
}

function Set-SpeedRunning {
    param([bool]$On)
    $script:speedRunning = $On
    $btnNetSpeed.Content   = if ($On) { "Stop" } else { "Start" }   # stays the primary, like Ping & trace
    $btnNetSpeed.IsEnabled = $true
    $netSpeedServerBox.IsEnabled = -not $On
    if ($On) { Set-BusyStatus "Speed test running..." } else { Set-ReadyStatus }
}

function Set-SpeedStatus {
    param([string]$Text, [string]$Brush = "MutedText")
    $netSpeedStatus.Text = $Text
    $netSpeedStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

function Start-SpeedTest {
    $name   = [string]$netSpeedServerBox.SelectedItem
    $server = $script:speedServers[$name]
    if (-not $server) { return }
    $script:speedCancel.Stop = $false
    Set-SpeedRunning $true
    Set-SpeedStatus "Connecting to $name..."
    $none = [string][char]0x2014
    $netSpeedDown.Text = $none; $netSpeedUp.Text = $none; $netSpeedPing.Text = $none
    $netSpeedUpUnit.Visibility = "Visible"
    $netSpeedUp.ToolTip = $null
    $netSpeedMetrics.Visibility = "Visible"
    $netSpeedDetailsCard.Visibility = "Collapsed"

    Start-ScyJob `
        -Variables @{ isCf = $server.Cloudflare; url = $server.Url; streams = $server.Streams; cancel = $script:speedCancel } `
        -Context   @{ Server = $name; Cloudflare = $server.Cloudflare } `
        -Work {
            param($emit)
            [System.Net.ServicePointManager]::DefaultConnectionLimit = [Math]::Max([System.Net.ServicePointManager]::DefaultConnectionLimit, 32)
            $cfBase  = "https://speed.cloudflare.com"
            $downUrl = if ($isCf) { "$cfBase/__down?bytes=90000000" } else { $url }   # Cloudflare refuses 100 MB+
            $pingUrl = if ($isCf) { "$cfBase/__down?bytes=0" } else { $url }

            # WebException -> short code ("HTTP 404", "Timeout", ...); the workers get its text
            $errCodeText = {
                param($ex)
                while ($ex -and -not ($ex -is [System.Net.WebException]) -and $ex.InnerException) { $ex = $ex.InnerException }
                if ($ex -is [System.Net.WebException]) {
                    if ($ex.Response -and $ex.Response.StatusCode) { return "HTTP " + [int]$ex.Response.StatusCode }
                    return [string]$ex.Status
                }
                return $ex.GetType().Name
            }.ToString()
            $errCode = [scriptblock]::Create($errCodeText)

            # -- Latency: the first request includes the TLS handshake, so it's dropped
            & $emit @{ Kind = 'status'; Text = "Measuring latency..." }
            $times = @(); $colo = $null; $pingErr = $null
            for ($i = 0; $i -lt 6 -and -not $cancel.Stop; $i++) {
                try {
                    $req = [System.Net.HttpWebRequest]::Create($pingUrl)
                    $req.UserAgent = "Scy"; $req.Timeout = 10000; $req.KeepAlive = $true
                    if (-not $isCf) { $req.AddRange(0, 0) }
                    $sw   = [Diagnostics.Stopwatch]::StartNew()
                    $resp = $req.GetResponse()
                    $ms   = $sw.Elapsed.TotalMilliseconds
                    # CF-RAY ends in the answering location's airport code, e.g. "-VIE"
                    if ($isCf -and -not $colo -and ([string]$resp.Headers["CF-RAY"]) -match '-([A-Z]{3})$') { $colo = $Matches[1] }
                    $s = $resp.GetResponseStream(); $b = [byte[]]::new(4096)
                    while ($s.Read($b, 0, $b.Length) -gt 0) { }
                    $resp.Close()
                    if ($i -gt 0) { $times += $ms }
                } catch { $pingErr = & $errCode $_.Exception; break }
            }
            if ($cancel.Stop) { return @{ Cancelled = $true } }
            if ($times.Count -eq 0) { return @{ Error = $(if ($pingErr) { $pingErr } else { "unknown" }) } }
            $ping = [math]::Round(@($times | Sort-Object)[[int][math]::Floor($times.Count / 2)])
            & $emit @{ Kind = 'ping'; Value = $ping; Colo = $colo }

            # -- One measured phase: $Streams workers run $Worker; bytes count only
            # while measuring (after the warm-up). Live Mbps every half second.
            function Measure-SpeedPhase {
                param([scriptblock]$Worker, [string]$Target, [int]$Streams, [string]$Name, [int]$WarmMs, [int]$MeasureMs)
                $phase = [int[]]::new(1); $total = [long[]]::new(1); $lk = [object]::new()
                $errs  = [System.Collections.ArrayList]::Synchronized([System.Collections.ArrayList]::new())
                $pool  = [runspacefactory]::CreateRunspacePool($Streams, $Streams)
                $pool.Open()
                $jobs = for ($i = 0; $i -lt $Streams; $i++) {
                    $ps = [powershell]::Create()
                    $ps.RunspacePool = $pool
                    [void]$ps.AddScript($Worker)
                    foreach ($a in @($Target, $phase, $total, $lk, $errs, $cancel, $errCodeText)) { [void]$ps.AddArgument($a) }
                    @{ PS = $ps; Handle = $ps.BeginInvoke() }
                }
                $sw = [Diagnostics.Stopwatch]::StartNew()
                while ($sw.ElapsedMilliseconds -lt $WarmMs -and -not $cancel.Stop) { Start-Sleep -Milliseconds 100 }
                $phase[0] = 1
                $sw.Restart(); $nextLive = 500
                while ($sw.ElapsedMilliseconds -lt $MeasureMs -and -not $cancel.Stop) {
                    Start-Sleep -Milliseconds 100
                    # every stream already failed: nothing left to measure
                    if ($errs.Count -ge $Streams) { break }
                    if ($sw.ElapsedMilliseconds -ge $nextLive) {
                        & $emit @{ Kind = 'live'; Phase = $Name; Mbps = $total[0] * 8 / $sw.Elapsed.TotalSeconds / 1e6 }
                        $nextLive += 500
                    }
                }
                $seconds = $sw.Elapsed.TotalSeconds
                $phase[0] = 2
                foreach ($j in $jobs) { try { [void]$j.PS.EndInvoke($j.Handle) } catch { }; $j.PS.Dispose() }
                $pool.Close(); $pool.Dispose()
                return @{ Bytes = $total[0]; Seconds = $seconds; Mbps = $total[0] * 8 / [math]::Max($seconds, 0.001) / 1e6
                          Errors = @($errs); Streams = $Streams }
            }

            $downloadWorker = {
                param($u, $phase, $total, $lk, $errs, $cancel, $errCodeText)
                $errCode = [scriptblock]::Create($errCodeText)
                $buf = [byte[]]::new(262144)
                while ($phase[0] -lt 2 -and -not $cancel.Stop) {
                    $req = $null
                    try {
                        $req = [System.Net.HttpWebRequest]::Create($u)
                        $req.UserAgent = "Scy"; $req.Timeout = 15000; $req.ReadWriteTimeout = 15000
                        $str = $req.GetResponse().GetResponseStream()
                        while ($phase[0] -lt 2 -and -not $cancel.Stop) {
                            $r = $str.Read($buf, 0, $buf.Length)
                            if ($r -le 0) { break }   # file done: the outer loop asks again
                            if ($phase[0] -eq 1) { [Threading.Monitor]::Enter($lk); $total[0] += $r; [Threading.Monitor]::Exit($lk) }
                        }
                        # Abort, not Close: closing a half-read response drains the rest of the file
                        $req.Abort()
                    } catch {
                        if ($phase[0] -lt 2 -and -not $cancel.Stop) { [void]$errs.Add((& $errCode $_.Exception)) }
                        if ($req) { try { $req.Abort() } catch { } }
                        break
                    }
                }
            }

            $uploadWorker = {
                param($u, $phase, $total, $lk, $errs, $cancel, $errCodeText)
                $errCode = [scriptblock]::Create($errCodeText)
                $chunk = [byte[]]::new(65536)
                $size  = 25000000
                while ($phase[0] -lt 2 -and -not $cancel.Stop) {
                    $req = $null
                    try {
                        $req = [System.Net.HttpWebRequest]::Create($u)
                        $req.Method = "POST"; $req.ContentType = "application/octet-stream"; $req.UserAgent = "Scy"
                        $req.ContentLength = $size; $req.AllowWriteStreamBuffering = $false
                        $req.Timeout = 15000; $req.ReadWriteTimeout = 15000
                        $s = $req.GetRequestStream(); $sent = 0
                        while ($sent -lt $size -and $phase[0] -lt 2 -and -not $cancel.Stop) {
                            $n = [Math]::Min($chunk.Length, $size - $sent)
                            $s.Write($chunk, 0, $n); $sent += $n
                            if ($phase[0] -eq 1) { [Threading.Monitor]::Enter($lk); $total[0] += $n; [Threading.Monitor]::Exit($lk) }
                        }
                        if ($sent -ge $size) { $s.Close(); $req.GetResponse().Close() } else { $req.Abort() }
                    } catch {
                        if ($phase[0] -lt 2 -and -not $cancel.Stop) { [void]$errs.Add((& $errCode $_.Exception)) }
                        if ($req) { try { $req.Abort() } catch { } }
                        break
                    }
                }
            }

            & $emit @{ Kind = 'status'; Text = "Measuring download..." }
            $down = Measure-SpeedPhase -Worker $downloadWorker -Target $downUrl -Streams $streams -Name 'down' -WarmMs 1500 -MeasureMs 4000
            if ($cancel.Stop) { return @{ Cancelled = $true; Ping = $ping; Colo = $colo; Down = $down } }
            if ($down.Bytes -eq 0) {
                return @{ Error = $(if ($down.Errors.Count) { $down.Errors[0] } else { "Timeout" }); Ping = $ping; Colo = $colo }
            }
            & $emit @{ Kind = 'live'; Phase = 'down'; Mbps = $down.Mbps }

            $up = $null
            if ($isCf) {
                & $emit @{ Kind = 'status'; Text = "Measuring upload..." }
                $up = Measure-SpeedPhase -Worker $uploadWorker -Target "$cfBase/__up" -Streams 4 -Name 'up' -WarmMs 1000 -MeasureMs 4000
                if (-not $cancel.Stop) { & $emit @{ Kind = 'live'; Phase = 'up'; Mbps = $up.Mbps } }
            }
            return @{ Ping = $ping; Colo = $colo; Down = $down; Up = $up; Cancelled = [bool]$cancel.Stop }
        } `
        -OnLine {
            param($m, $ctx)
            Show-SpeedProgress $m
        } `
        -OnComplete {
            param($result, $err, $ctx)
            Complete-SpeedTest $result $err $ctx
        } | Out-Null
}

function Show-SpeedProgress {
    param($m)
    switch ($m.Kind) {
        'status' { Set-SpeedStatus $m.Text }
        'ping'   { $netSpeedPing.Text = "$($m.Value)" }
        'live'   {
            $target = if ($m.Phase -eq 'down') { $netSpeedDown } else { $netSpeedUp }
            $target.Text = Format-SpeedMbps $m.Mbps
        }
    }
}

function Complete-SpeedTest {
    param($Result, $Err, $Ctx)
    Set-SpeedRunning $false
    if ($Err) { Set-SpeedStatus "The speed test failed: $($Err.Exception.Message)" "DangerBrush"; return }
    $where = if ($Ctx.Cloudflare -and $Result.Colo) { "Cloudflare ($($Result.Colo))" } else { $Ctx.Server }

    if ($Result.Error) {
        Set-SpeedStatus "Couldn't test against ${where}: $(ConvertTo-SpeedErrorText $Result.Error). Try another server." "DangerBrush"
        if (-not $Result.Ping) { $netSpeedMetrics.Visibility = "Collapsed" }
        return
    }
    if (-not $Ctx.Cloudflare) {
        $netSpeedUp.Text = "n/a"
        $netSpeedUpUnit.Visibility = "Collapsed"
        $netSpeedUp.ToolTip = "Upload is only measured with Automatic (Cloudflare)"
    }

    # Details: what was measured, and any streams that failed along the way
    $parts = @()
    foreach ($p in @(@{ Name = "download"; R = $Result.Down }, @{ Name = "upload"; R = $Result.Up })) {
        if (-not $p.R) { continue }
        $mb = [math]::Round($p.R.Bytes / 1MB)
        $parts += "$($p.R.Streams) $($p.Name) streams, $mb MB in $([math]::Round($p.R.Seconds, 1)) s"
        $failed = @($p.R.Errors).Count
        if ($failed -gt 0) {
            $parts += "$failed of $($p.R.Streams) $($p.Name) streams failed: $(ConvertTo-SpeedErrorText @($p.R.Errors)[0])"
        }
    }
    $netSpeedDetails.Text = $parts -join "  |  "
    $netSpeedDetailsCard.Visibility = if ($parts.Count) { "Visible" } else { "Collapsed" }

    if ($Result.Cancelled) { Set-SpeedStatus "Stopped. Partial results via $where." }
    else { Set-SpeedStatus "Tested via $where." "FgBrush" }
}

$btnNetSpeed.Add_Click({
    if ($script:speedRunning) {
        # Stop: the job notices within ~0.1 s and finishes its current phase early
        $script:speedCancel.Stop = $true
        $btnNetSpeed.IsEnabled = $false
        Set-SpeedStatus "Stopping..."
        return
    }
    Start-SpeedTest
})

# -- NSLookup -----------------------------------------------------------------
$netNSBox          = Find "NetNSBox"
$netNSPlaceholder  = Find "NetNSPlaceholder"
$netNSStatus       = Find "NetNSStatus"
$netNSHeader       = Find "NetNSHeader"
$netNSResultsPanel = Find "NetNSResultsPanel"
$netNSTypeBox      = Find "NetNSTypeBox"
$btnNetNSLookup    = Find "BtnNetNSLookup"
$btnNetNSCopy      = Find "BtnNetNSCopy"
$netNSCard         = Find "NetNSCard"

# Record type selector; "All" queries the common types
$script:nsRecordTypes = @("All", "A", "AAAA", "MX", "NS", "CNAME", "TXT", "SOA", "SRV", "PTR")
foreach ($rt in $script:nsRecordTypes) {
    $netNSTypeBox.Items.Add($rt) | Out-Null
}
$netNSTypeBox.SelectedIndex = 0
$script:nsAllTypes = @("A", "AAAA", "MX", "NS", "CNAME", "TXT")
$script:nsColumns  = @(56, "*", 150, 70)   # type, value, details, TTL (set per lookup)
$script:nsLines    = @()                   # text form for Copy

# Placeholder behavior
$netNSBox.Add_GotFocus({  $netNSPlaceholder.Visibility = "Collapsed" })
$netNSBox.Add_LostFocus({
    if ([string]::IsNullOrWhiteSpace($netNSBox.Text)) {
        $netNSPlaceholder.Visibility = "Visible"
    }
})

# One DNS record from Resolve-DnsName -> @{ Value; Detail; Ttl } (pure; also
# runs inside the lookup job, and is unit-tested)
function ConvertTo-NSRecordRow {
    param($Record, [string]$Type)
    $r = $Record
    $value, $detail = switch ($Type) {
        "A"     { $r.IPAddress, "" }
        "AAAA"  { $r.IPAddress, "" }
        "MX"    { $r.NameExchange, "Priority $($r.Preference)" }
        "NS"    { $r.NameHost, "" }
        "CNAME" { $r.NameHost, "" }
        "PTR"   { $r.NameHost, "" }
        "TXT"   { (@($r.Strings) -join ""), "" }
        "SOA"   { $r.PrimaryServer, "Admin $($r.NameAdministrator), serial $($r.SerialNumber)" }
        "SRV"   { "$($r.NameTarget):$($r.Port)", "Priority $($r.Priority), weight $($r.Weight)" }
        default { [string]$r.Name, "" }
    }
    return @{ Value = [string]$value; Detail = [string]$detail; Ttl = [int]$r.TTL }
}

function Reset-NSView {
    param([string]$Message, [string]$Brush = "MutedText")
    $netNSStatus.Text = $Message
    $netNSStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    $netNSHeader.Child = $null
    $netNSCard.Visibility = "Collapsed"
    $netNSResultsPanel.Children.Clear()
    $btnNetNSCopy.Visibility = "Collapsed"
}

# One block per record type in the results table: the type in the first column
# of its first row, a hairline under each block
function Add-NSTypeGroup {
    param([string]$Type, [object[]]$Rows)
    if (-not $netNSHeader.Child) {
        $labels = @("Type", "Value", "Details", "TTL")
        $cells = for ($i = 0; $i -lt 4; $i++) { New-NetProbeText $labels[$i] "MutedText" $(if ($i -eq 3) { "Right" } else { "Left" }) -Size 11.5 }
        $netNSHeader.Child = New-NetProbeRow -Cells $cells -Padding 0 -Widths $script:nsColumns
        $netNSCard.Visibility = "Visible"
    }
    $block = New-Object System.Windows.Controls.Border
    $block.Padding = [System.Windows.Thickness]::new(12, 5, 12, 5)
    $block.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $block.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $group = New-Object System.Windows.Controls.StackPanel
    $block.Child = $group
    $script:nsLines += "[$Type]"
    $rows = @($Rows)
    if ($rows.Count -eq 0) {
        $group.Children.Add((New-NetProbeRow -Padding 2 -Widths $script:nsColumns -Cells @(
            (New-NetProbeText $Type "FgBrush" -Bold), (New-NetProbeText "No records" "MutedText")))) | Out-Null
        $script:nsLines += "  (no records)"
    }
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $row   = $rows[$i]
        $err   = [bool]$row.Error
        $value = if ($err) { New-NetProbeText $row.Value "DangerBrush" } else { New-NetProbeText $row.Value -Mono }
        $value.TextWrapping = "Wrap"           # long TXT records wrap instead of trimming
        $value.TextTrimming = "None"
        $label = if ($i -eq 0) { New-NetProbeText $Type "FgBrush" -Bold } else { $null }
        $ttl   = if ($err) { $null } else { New-NetProbeText "$($row.Ttl)s" "MutedText" -Align Right -Mono }
        $group.Children.Add((New-NetProbeRow -Padding 2 -Widths $script:nsColumns -Cells @(
            $label, $value, (New-NetProbeText $row.Detail "MutedText"), $ttl))) | Out-Null
        # Plain loop: a Where-Object pipeline is slow in job callbacks
        $parts = @(); foreach ($p in @($row.Value, $row.Detail, $(if (-not $err) { "TTL $($row.Ttl)s" }))) { if ($p) { $parts += $p } }
        $script:nsLines += "  " + ($parts -join "  ")
    }
    $netNSResultsPanel.Children.Add($block) | Out-Null
}

# -- Lookup (background job) --------------------------------------------------
# Only answer records of the asked type count: for a type the domain doesn't
# have, DNS servers send the zone's SOA in the authority section instead, which
# used to be listed as if it were an MX/AAAA/... record.
function Invoke-NSLookup {
    $domain = $netNSBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($domain)) { return }
    if ($domain -notmatch '^[A-Za-z0-9_][A-Za-z0-9.\-_:]*$') {
        Reset-NSView "Enter a domain name or IP address (e.g. example.com)." "DangerBrush"
        return
    }
    $selected = [string]$netNSTypeBox.SelectedItem
    $types = if ($selected -eq "All") { $script:nsAllTypes } else { @($selected) }
    # Only MX, SOA and SRV have details; without them the column gives its room to the values
    $script:nsColumns = @(56, "*", $(if (@($types | Where-Object { $_ -in "MX", "SOA", "SRV" }).Count) { 150 } else { 0 }), 70)

    Reset-NSView "Looking up $domain..."
    $script:nsLines = @("NSLookup: $domain", "")
    $btnNetNSLookup.IsEnabled = $false

    Start-ScyJob `
        -Variables @{ domain = $domain; types = $types; rowFn = "function ConvertTo-NSRecordRow {${function:ConvertTo-NSRecordRow}}" } `
        -Context   @{ Domain = $domain; Total = [ref]0 } `
        -Work {
            param($emit)
            . ([scriptblock]::Create($rowFn))
            foreach ($type in $types) {
                try {
                    $answers = @(Resolve-DnsName -Name $domain -Type $type -DnsOnly -ErrorAction Stop |
                                 Where-Object { [string]$_.Section -eq "Answer" -and [string]$_.Type -eq $type })
                    if ($type -eq "MX") { $answers = @($answers | Sort-Object Preference) }
                    & $emit @{ Kind = 'type'; Type = $type; Rows = @($answers | ForEach-Object { ConvertTo-NSRecordRow $_ $type }) }
                } catch {
                    # Win32 error codes, the same in every Windows language
                    $code = $_.Exception.NativeErrorCode
                    if ($code -eq 9003) { & $emit @{ Kind = 'nxdomain' }; return }
                    if ($code -eq 9501) { & $emit @{ Kind = 'type'; Type = $type; Rows = @() }; continue }
                    & $emit @{ Kind = 'error'; Type = $type; Text = $_.Exception.Message }
                }
            }
        } `
        -OnLine {
            param($m, $ctx)
            switch ($m.Kind) {
                'type'     { Add-NSTypeGroup $m.Type $m.Rows; $ctx.Total.Value += @($m.Rows).Count }
                'nxdomain' { Reset-NSView "$($ctx.Domain) doesn't exist (no such domain)." "DangerBrush"; $ctx.Total.Value = -1 }
                'error'    { Add-NSTypeGroup $m.Type @(@{ Value = "Lookup failed: $($m.Text)"; Detail = ""; Ttl = 0; Error = $true }) }
            }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $btnNetNSLookup.IsEnabled = $true
            if ($err) { Reset-NSView "Lookup failed: $($err.Exception.Message)" "DangerBrush"; return }
            if ($ctx.Total.Value -lt 0) { return }   # no such domain, already shown
            $n = $ctx.Total.Value
            $netNSStatus.Text = "$($ctx.Domain): " + $(if ($n -eq 1) { "1 record" } else { "$n records" })
            $netNSStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "FgBrush")
            if ($netNSResultsPanel.Children.Count -gt 0) { $btnNetNSCopy.Visibility = "Visible" }
        } | Out-Null
}

$btnNetNSLookup.Add_Click({ Invoke-NSLookup })

$netNSBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Return -and $btnNetNSLookup.IsEnabled) { Invoke-NSLookup }
})

$btnNetNSCopy.Add_Click({
    Invoke-CopyAllFlash -Button $this -Text ($script:nsLines -join "`r`n")
})

# -- Wi-Fi QR code dialog ----------------------------------------------------
function Show-WifiQRDialog([string]$ssid, [string]$NetworkKey, [string]$authType) {
    # Escape special chars for WiFi QR format
    $escSsid = $ssid -replace '([\\;,:""])', '\$1'
    $escPwd  = $NetworkKey -replace '([\\;,:""])', '\$1'

    $wifiString = if ($authType -eq "nopass") {
        "WIFI:T:nopass;S:$escSsid;;"
    } else {
        "WIFI:T:$authType;S:$escSsid;P:$escPwd;;"
    }

    # Generate QR code -- always use black-on-white for best scanner compatibility
    $qrImage = New-QRCodeImage -Text $wifiString -ModuleSize 6 `
        -Dark ([System.Windows.Media.Colors]::Black) `
        -Light ([System.Windows.Media.Colors]::White)

    # Build themed dialog (matches Show-ThemedDialog style)
    $dlg = New-Object System.Windows.Window
    $dlg.Title               = "Wi-Fi QR Code"
    $dlg.WindowStyle         = "None"
    $dlg.ResizeMode          = "NoResize"
    $dlg.SizeToContent       = "WidthAndHeight"
    $dlg.WindowStartupLocation = "CenterOwner"
    $dlg.Owner               = $window
    $dlg.Background          = $window.Resources["WindowBgBrush"]
    $dlg.Foreground          = $window.Resources["FgBrush"]
    $dlg.Add_MouseLeftButtonDown({ $this.DragMove() })

    $outerBorder = New-Object System.Windows.Controls.Border
    $outerBorder.BorderBrush     = $window.Resources["BorderBrush"]
    $outerBorder.BorderThickness = [System.Windows.Thickness]::new(1)
    $outerBorder.CornerRadius    = [System.Windows.CornerRadius]::new(16)   # cy dialog radius
    $outerBorder.Background      = $window.Resources["WindowBgBrush"]

    $root = New-Object System.Windows.Controls.StackPanel

    # ── Title bar ──
    $titleBar = New-Object System.Windows.Controls.Border
    $titleBar.Background = $window.Resources["SurfaceBrush"]
    $titleBar.Padding    = [System.Windows.Thickness]::new(16, 10, 16, 10)

    $titleGrid = New-Object System.Windows.Controls.Grid
    $tc0 = New-Object System.Windows.Controls.ColumnDefinition
    $tc0.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $tc1 = New-Object System.Windows.Controls.ColumnDefinition
    $tc1.Width = [System.Windows.GridLength]::Auto
    $titleGrid.ColumnDefinitions.Add($tc0)
    $titleGrid.ColumnDefinitions.Add($tc1)

    $titleText            = New-Object System.Windows.Controls.TextBlock
    $titleText.Text       = "Wi-Fi QR Code"
    $titleText.FontSize   = 13
    $titleText.FontWeight = [System.Windows.FontWeights]::SemiBold
    $titleText.Foreground = $window.Resources["FgBrush"]
    $titleText.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    [System.Windows.Controls.Grid]::SetColumn($titleText, 0)

    $closeBtn = New-Object System.Windows.Controls.Button
    $closeBtn.Content     = [char]0x2715
    $closeBtn.FontSize    = 12
    $closeBtn.FontWeight  = [System.Windows.FontWeights]::Bold
    $closeBtn.Padding     = [System.Windows.Thickness]::new(6, 2, 6, 2)
    $closeBtn.Cursor      = [System.Windows.Input.Cursors]::Hand
    $closeBtn.Style       = $window.Resources["DangerButton"]
    $closeBtn.Foreground  = $window.Resources["DangerBrush"]
    $closeBtn.BorderThickness = [System.Windows.Thickness]::new(0)
    [System.Windows.Controls.Grid]::SetColumn($closeBtn, 1)
    $closeBtn.Add_Click({ $dlg.Close() })

    $titleGrid.Children.Add($titleText) | Out-Null
    $titleGrid.Children.Add($closeBtn)  | Out-Null
    $titleBar.Child = $titleGrid

    # ── Body ──
    $body = New-Object System.Windows.Controls.StackPanel
    $body.HorizontalAlignment = "Center"
    $body.Margin = [System.Windows.Thickness]::new(24, 16, 24, 8)

    # Network name
    $ssidBlock            = New-Object System.Windows.Controls.TextBlock
    $ssidBlock.Text       = $ssid
    $ssidBlock.FontSize   = 15
    $ssidBlock.FontWeight = [System.Windows.FontWeights]::SemiBold
    $ssidBlock.Foreground = $window.Resources["FgBrush"]
    $ssidBlock.HorizontalAlignment = "Center"
    $ssidBlock.Margin     = [System.Windows.Thickness]::new(0, 0, 0, 12)
    $body.Children.Add($ssidBlock) | Out-Null

    # QR code image (white background border for contrast in dark theme)
    $qrBorder = New-Object System.Windows.Controls.Border
    $qrBorder.Background   = [System.Windows.Media.Brushes]::White
    $qrBorder.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $qrBorder.Padding      = [System.Windows.Thickness]::new(8)
    $qrBorder.HorizontalAlignment = "Center"

    $img = New-Object System.Windows.Controls.Image
    $img.Source = $qrImage
    $img.Width  = $qrImage.PixelWidth
    $img.Height = $qrImage.PixelHeight
    $img.SetValue([System.Windows.Media.RenderOptions]::BitmapScalingModeProperty,
        [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
    $qrBorder.Child = $img
    $body.Children.Add($qrBorder) | Out-Null

    # Hint text
    $hint            = New-Object System.Windows.Controls.TextBlock
    $hint.Text       = "Scan with your phone camera to connect"
    $hint.FontSize   = 11
    $hint.Foreground = $window.Resources["MutedText"]
    $hint.HorizontalAlignment = "Center"
    $hint.Margin     = [System.Windows.Thickness]::new(0, 10, 0, 0)
    $body.Children.Add($hint) | Out-Null

    # ── Close button row ──
    $btnPanel = New-Object System.Windows.Controls.StackPanel
    $btnPanel.HorizontalAlignment = "Center"
    $btnPanel.Margin = [System.Windows.Thickness]::new(0, 12, 0, 16)

    $dlgCloseBtn         = New-Object System.Windows.Controls.Button
    $dlgCloseBtn.Content = "Close"
    $dlgCloseBtn.Style   = $window.Resources["SecondaryButton"]
    $dlgCloseBtn.Padding = [System.Windows.Thickness]::new(24, 7, 24, 7)
    $dlgCloseBtn.Add_Click({ $dlg.Close() })
    $btnPanel.Children.Add($dlgCloseBtn) | Out-Null

    $root.Children.Add($titleBar) | Out-Null
    $root.Children.Add($body)     | Out-Null
    $root.Children.Add($btnPanel) | Out-Null
    $outerBorder.Child = $root
    $dlg.Content = $outerBorder

    $dlg.ShowDialog() | Out-Null
}

# -- Wi-Fi passwords ---------------------------------------------------------
$netWifiStatus = Find "NetWifiStatus"

$btnNetWifi.Add_Click({
    $netWifiPanel.Children.Clear()
    $btnNetWifi.IsEnabled       = $false
    Set-NetText $netWifiStatus "Reading saved networks..."

    # netsh export + parsing run in a background job; rows are built on completion
    Start-ScyJob `
        -Work {
            param($emit)
            # Use XML export to avoid locale-dependent text parsing (netsh text
            # output is translated on non-English Windows, but XML element names
            # like <name>, <keyMaterial>, <authentication> are always English).
            $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "scy_wifi_$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
            $profiles = @()
            try {
                try { netsh wlan export profile folder="$tempDir" key=clear 2>&1 | Out-Null } catch {}
                foreach ($xf in (Get-ChildItem -Path $tempDir -Filter "*.xml" -ErrorAction SilentlyContinue)) {
                    try {
                        $xml  = [xml](Get-Content $xf.FullName -Raw)
                        $key  = $xml.WLANProfile.MSM.security.sharedKey
                        # Without elevation netsh ignores key=clear and exports the key
                        # encrypted (<protected>true</protected>); that blob is not the password.
                        $isProtected = $key -and [string]$key.protected -eq 'true'
                        $profiles += [PSCustomObject]@{
                            Name      = $xml.WLANProfile.name
                            Auth      = [string]$xml.WLANProfile.MSM.security.authEncryption.authentication
                            Protected = $isProtected
                            Password  = if ($isProtected) { "(hidden - run Scy as administrator)" }
                                        elseif ($key.keyMaterial) { $key.keyMaterial }
                                        else { "(open / no password)" }
                            AuthType = switch -Wildcard ($xml.WLANProfile.MSM.security.authEncryption.authentication) {
                                           "*SAE*"  { "SAE" }
                                           "*WPA2*" { "WPA" }
                                           "*WPA*"  { "WPA" }
                                           "open"   { "nopass" }
                                           default  { "WPA" }
                                       }
                        }
                    } catch {}
                }
            } finally {
                # The export holds cleartext keys - never leave it behind
                Remove-Item $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            return ,@($profiles)
        } `
        -OnComplete {
            param($profiles, $err, $ctx)
            $btnNetWifi.IsEnabled = $true
            Show-WifiProfiles -Profiles @($profiles) -ErrorRecord $err
        } | Out-Null
})

# Text + colour of a status line or message
function Set-NetText {
    param($TextBlock, [string]$Text, [string]$Brush = "MutedText")
    $TextBlock.Text = $Text
    $TextBlock.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

# A small icon button (Segoe MDL2 glyph) in the CopyButton style
function New-NetIconButton {
    param([int]$Glyph, [string]$ToolTip)
    $b = New-Object System.Windows.Controls.Button
    $b.Style      = $window.Resources["CopyButton"]
    $b.Content    = [string][char]$Glyph
    $b.FontFamily = [System.Windows.Media.FontFamily]::new("Segoe MDL2 Assets")
    $b.FontSize   = 12
    $b.ToolTip    = $ToolTip
    return $b
}

# A muted (or error) sentence inside a table card
function New-NetCardMessage {
    param([string]$Text, [string]$Brush = "MutedText")
    $tb = New-NetProbeText $Text $Brush
    $tb.TextWrapping = "Wrap"
    $tb.TextTrimming = "None"
    $tb.Margin = [System.Windows.Thickness]::new(12, 10, 12, 10)
    return $tb
}

# Wi-Fi authentication from the profile XML -> plain label
function Get-WifiAuthLabel {
    param([string]$Auth)
    switch ($Auth) {
        "open"     { "Open" }
        "WPA3SAE"  { "WPA3" }
        "WPA3"     { "WPA3 Enterprise" }
        "WPA2PSK"  { "WPA2" }
        "WPA2"     { "WPA2 Enterprise" }
        "WPAPSK"   { "WPA" }
        "WPA"      { "WPA Enterprise" }
        default    { if ($Auth) { $Auth } else { [string][char]0x2014 } }
    }
}

function Show-WifiProfiles {
    param([object[]]$Profiles, $ErrorRecord)
    # Plain loop: a Where-Object pipeline is slow in job callbacks
    $profiles = @(); foreach ($p in @($Profiles)) { if ($p) { $profiles += $p } }
    try {
        if ($ErrorRecord) { throw $ErrorRecord }

        if (-not $profiles) {
            $netWifiPanel.Children.Add((New-NetCardMessage "No saved Wi-Fi networks (or no Wi-Fi adapter).")) | Out-Null
            Set-NetText $netWifiStatus "No saved networks."
        } else {
            $hidden = 0
            foreach ($prof in $profiles) {
                if ($prof.Protected) { $hidden++ }
                $readable = -not $prof.Protected -and $prof.Password -ne "(open / no password)"

                $copyBtn = New-NetIconButton 0xE8C8 "Copy password"
                $qrBtn   = New-NetIconButton 0xED14 "Show a QR code to join from a phone"
                $qrBtn.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0)
                if ($prof.Protected) {
                    $copyBtn.IsEnabled = $false; $qrBtn.IsEnabled = $false
                    $qrBtn.ToolTip = "Run Scy as administrator to read this password"
                } elseif (-not $readable) {
                    $copyBtn.IsEnabled = $false
                }
                $copyBtn.Opacity = if ($copyBtn.IsEnabled) { 1 } else { 0.35 }
                $qrBtn.Opacity   = if ($qrBtn.IsEnabled)   { 1 } else { 0.35 }

                $capturedName     = $prof.Name
                $capturedPassword = $prof.Password
                $capturedAuth     = $prof.AuthType
                $qrBtn.Add_Click({
                    Show-WifiQRDialog $capturedName $capturedPassword $capturedAuth
                }.GetNewClosure())
                $copyBtn.Add_Click({ Invoke-CopyAllFlash -Button $this -Text $capturedPassword }.GetNewClosure())

                $actions = New-Object System.Windows.Controls.StackPanel
                $actions.Orientation = "Horizontal"
                $actions.HorizontalAlignment = "Right"
                $actions.Children.Add($copyBtn) | Out-Null
                $actions.Children.Add($qrBtn)   | Out-Null

                $pw = if ($readable) { New-NetProbeText $prof.Password -Mono } else { New-NetProbeText $prof.Password "MutedText" }
                $row = New-Object System.Windows.Controls.Border
                $row.Padding = [System.Windows.Thickness]::new(12, 7, 12, 7)
                $row.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
                $row.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
                $row.Child = New-NetProbeRow -Padding 0 -Widths @("*", 120, "*", 64) -Cells @(
                    (New-NetProbeText $prof.Name), (New-NetProbeText (Get-WifiAuthLabel $prof.Auth) "MutedText"), $pw, $actions)
                $netWifiPanel.Children.Add($row) | Out-Null
            }
            $n = $profiles.Count
            Set-NetText $netWifiStatus ("$n saved " + $(if ($n -eq 1) { "network" } else { "networks" }) +
                $(if ($hidden) { ". Run Scy as administrator to see the hidden passwords." } else { "." }))
        }
    } catch {
        $netWifiPanel.Children.Add((New-NetCardMessage "Couldn't read the saved networks: $_" "DangerBrush")) | Out-Null
        Set-NetText $netWifiStatus "Failed." "DangerBrush"
    }

    $footerStatus.Text          = "Ready"
}

# -- DNS Switcher ---------------------------------------------------------------
$dnsAdapterBox          = Find "DnsAdapterBox"
$dnsCurIPv4             = Find "DnsCurIPv4"
$dnsCurIPv6             = Find "DnsCurIPv6"
$dnsCurDoH              = Find "DnsCurDoH"
$dnsStatusText          = Find "DnsStatusText"
$dnsPrimaryBox          = Find "DnsPrimaryBox"
$dnsSecondaryBox        = Find "DnsSecondaryBox"
$dnsPrimaryPlaceholder  = Find "DnsPrimaryPlaceholder"
$dnsSecondaryPlaceholder = Find "DnsSecondaryPlaceholder"
$btnDnsRefreshAdapters  = Find "BtnDnsRefreshAdapters"
$btnDnsApplyCustom      = Find "BtnDnsApplyCustom"   # Apply: the selected preset or the custom servers
$btnDnsDHCP             = Find "BtnDnsDHCP"
$dnsPresetCustom        = Find "DnsPresetCustom"

# Preset rows (radio + "In use" pill), in display order
$script:dnsPresets = foreach ($n in "Cloudflare", "Google", "Quad9", "OpenDNS") {
    @{ Name = $n; Radio = (Find "DnsPreset$n"); Pill = (Find "DnsPresetCur$n") }
}

function Set-DnsStatus {
    param([string]$Text, [string]$Brush = "MutedText")
    $dnsStatusText.Text = $Text
    $dnsStatusText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}
$dnsDoHCheckbox         = Find "DnsDoHCheckbox"
$dnsDoHStatus           = Find "DnsDoHStatus"
$dnsDoHUnsupportedBanner = Find "DnsDoHUnsupportedBanner"

# Check DoH support (requires Windows 10 Build 19628+ or Windows 11).
# Deferred to first Network-tab visit (Invoke-ScyTabInit in Scy.ps1): the first
# Get-Command call triggers PowerShell module discovery (~hundreds of ms), which
# we keep off the startup critical path.
$script:dohSupported = $false
function Initialize-DnsDohStatus {
    try {
        $null = Get-Command Set-DnsClientDohServerAddress -ErrorAction Stop
        $script:dohSupported = $true
        $dnsDoHStatus.Text   = ""
    } catch {
        $dnsDoHCheckbox.IsEnabled = $false
        $dnsDoHUnsupportedBanner.Visibility = "Visible"
        $dnsDoHStatus.Text   = "Not available"
    }
}

# Placeholder toggle helpers
# Typing a custom server picks the Custom row
$dnsPrimaryBox.Add_GotFocus({   $dnsPrimaryPlaceholder.Visibility   = "Collapsed"; $dnsPresetCustom.IsChecked = $true })
$dnsPrimaryBox.Add_LostFocus({  if ($dnsPrimaryBox.Text -eq "")   { $dnsPrimaryPlaceholder.Visibility   = "Visible" } })
$dnsSecondaryBox.Add_GotFocus({ $dnsSecondaryPlaceholder.Visibility = "Collapsed"; $dnsPresetCustom.IsChecked = $true })
$dnsSecondaryBox.Add_LostFocus({ if ($dnsSecondaryBox.Text -eq "") { $dnsSecondaryPlaceholder.Visibility = "Visible" } })

# DNS profiles: Name -> @{ Primary; Secondary; DohTemplate }
# IPv6 servers are set too: with only IPv4 changed, the router's IPv6 DNS
# (handed out via DHCPv6/RA) kept answering queries on dual-stack networks.
$script:dnsProfiles = @{
    "Cloudflare" = @{
        Primary     = "1.1.1.1"
        Secondary   = "1.0.0.1"
        IPv6        = @("2606:4700:4700::1111", "2606:4700:4700::1001")
        DohTemplate = "https://cloudflare-dns.com/dns-query"
    }
    "Google" = @{
        Primary     = "8.8.8.8"
        Secondary   = "8.8.4.4"
        IPv6        = @("2001:4860:4860::8888", "2001:4860:4860::8844")
        DohTemplate = "https://dns.google/dns-query"
    }
    "Quad9" = @{
        Primary     = "9.9.9.9"
        Secondary   = "149.112.112.112"
        IPv6        = @("2620:fe::fe", "2620:fe::9")
        DohTemplate = "https://dns.quad9.net/dns-query"
    }
    "OpenDNS" = @{
        Primary     = "208.67.222.222"
        Secondary   = "208.67.220.220"
        IPv6        = @("2620:119:35::35", "2620:119:53::53")
        DohTemplate = "https://doh.opendns.com/dns-query"
    }
}

# A valid IPv4 (each octet 0-255) or IPv6 address.
function Test-DnsServerAddress {
    param([string]$Value)
    if ($Value -match '^((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)$') { return $true }
    $ip = $null
    return ($Value.Contains(':') -and [System.Net.IPAddress]::TryParse($Value, [ref]$ip))
}

function Get-DnsAdapters {
    Get-NetAdapter | Where-Object { $_.Status -eq "Up" } |
        Select-Object -Property Name, InterfaceIndex, InterfaceDescription |
        Sort-Object Name
}

function Update-DnsAdapterList {
    $dnsAdapterBox.Items.Clear()
    $script:dnsAdapters = @(Get-DnsAdapters)
    foreach ($a in $script:dnsAdapters) {
        $dnsAdapterBox.Items.Add($a.Name) | Out-Null
    }
    if ($dnsAdapterBox.Items.Count -gt 0) {
        $dnsAdapterBox.SelectedIndex = 0
    }
}

# -- DoH state ------------------------------------------------------------------
# Windows 11 keeps two DoH switches: the global server table (AutoUpgrade, which it
# ships pre-filled for 1.1.1.1, 8.8.8.8, 9.9.9.9 ... with AutoUpgrade off) and a
# per-interface entry (what Settings > DNS over HTTPS shows):
#   ...\InterfaceSpecificParameters\<GUID>\DohInterfaceSettings\Doh|Doh6\<server>
# with DohFlags 1 = on, automatic (known) template; 2 = manual template. Scy sets both.
function Get-DnsDohKeyPath {
    param([string]$InterfaceGuid, [string]$Address)
    $family = if ($Address.Contains(':')) { 'Doh6' } else { 'Doh' }
    return "SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$InterfaceGuid\DohInterfaceSettings\$family\$Address"
}

# Either switch on = DoH; -Strict: both (the read-back after Scy turns it on)
function Test-DnsDohActive {
    param([string]$InterfaceGuid, [string]$Address, [switch]$Strict)
    $known = Get-DnsClientDohServerAddress -ServerAddress $Address -ErrorAction SilentlyContinue
    $key   = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey((Get-DnsDohKeyPath $InterfaceGuid $Address))
    $flags = if ($key) { $key.GetValue('DohFlags'); $key.Close() }
    $auto  = [bool]($known -and $known.AutoUpgrade)
    if ($Strict) { return ($auto -and [bool]$flags) }
    return ($auto -or [bool]$flags)
}

function Set-DnsDohForServer {
    param([string]$InterfaceGuid, [string]$Address, [string]$Template, [bool]$Enable)
    $known = Get-DnsClientDohServerAddress -ServerAddress $Address -ErrorAction SilentlyContinue
    $path  = Get-DnsDohKeyPath $InterfaceGuid $Address
    if ($Enable) {
        # Pre-registered servers have to be updated, not skipped
        if ($known) {
            Set-DnsClientDohServerAddress -ServerAddress $Address -DohTemplate $Template -AutoUpgrade $true -AllowFallbackToUdp $true -ErrorAction Stop | Out-Null
        } else {
            Add-DnsClientDohServerAddress -ServerAddress $Address -DohTemplate $Template -AutoUpgrade $true -AllowFallbackToUdp $true -ErrorAction Stop | Out-Null
        }
        $key = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($path)
        try { $key.SetValue('DohFlags', [long]1, [Microsoft.Win32.RegistryValueKind]::QWord) } finally { $key.Close() }
    } else {
        if ($known -and $known.AutoUpgrade) {
            Set-DnsClientDohServerAddress -ServerAddress $Address -AutoUpgrade $false -ErrorAction Stop | Out-Null
        }
        # Only the automatic-template flag Scy sets; a manual template (2) is the user's own
        $key   = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($path)
        $flags = if ($key) { $key.GetValue('DohFlags'); $key.Close() }
        if ($flags -eq 1) { [Microsoft.Win32.Registry]::LocalMachine.DeleteSubKeyTree($path, $false) }
    }
}

function Get-CurrentDnsForAdapter {
    param([string]$AdapterName, [bool]$DohSupported)
    try {
        $v4 = @((Get-DnsClientServerAddress -InterfaceAlias $AdapterName -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses | Where-Object { $_ })
        # fec0:0:0:ffff::1-3 are Windows' placeholders when IPv6 has no DNS server
        $v6 = @((Get-DnsClientServerAddress -InterfaceAlias $AdapterName -AddressFamily IPv6 -ErrorAction SilentlyContinue).ServerAddresses |
                Where-Object { $_ -and $_ -notlike 'fec0:0:0:ffff::*' })
        $all = @($v4) + @($v6)
        if ($all.Count -eq 0) { return "DHCP (Automatic)" }
        $display = $all -join ", "
        if ($DohSupported) {
            $guid = (Get-NetAdapter -Name $AdapterName -ErrorAction Stop).InterfaceGuid
            if (@($all | Where-Object { Test-DnsDohActive $guid $_ }).Count) { $display += "  [DoH]" }
        }
        return $display
    } catch {
        return "Unknown"
    }
}

# The DNS cmdlets are CIM calls that can take seconds, so reads and changes run
# in a background job; it gets the functions above as text.
function Get-DnsJobFunctions {
    return (@('Get-DnsDohKeyPath', 'Test-DnsDohActive', 'Set-DnsDohForServer', 'Get-CurrentDnsForAdapter') |
            ForEach-Object { "function $_ {$((Get-Item "function:$_").Definition)}" }) -join "`n"
}

# Get-CurrentDnsForAdapter's text ("1.1.1.1, 2606:4700:4700::1111  [DoH]",
# "DHCP (Automatic)", "Unknown") -> Kind (Static/Dhcp/Unknown), V4, V6, DoH (unit-tested)
function Split-DnsDisplay {
    param([string]$Display)
    $r = @{ Kind = "Static"; V4 = @(); V6 = @(); DoH = $false }
    if (-not $Display -or $Display -eq "Unknown") { $r.Kind = "Unknown"; return $r }
    if ($Display -like "DHCP*") { $r.Kind = "Dhcp"; return $r }
    if ($Display -match '\s*\[DoH\]$') { $r.DoH = $true; $Display = $Display -replace '\s*\[DoH\]$', '' }
    foreach ($a in ($Display -split ',')) {
        $a = $a.Trim()
        if (-not $a) { continue }
        if ($a.Contains(':')) { $r.V6 += $a } else { $r.V4 += $a }
    }
    return $r
}

# The "current DNS" strip: IPv4, IPv6 and a DoH pill
function Show-DnsCurrent {
    param([string]$Alias, [string]$Display)
    if ([string]$dnsAdapterBox.SelectedItem -ne $Alias) { return }   # adapter changed meanwhile
    $d    = Split-DnsDisplay $Display
    $none = [string][char]0x2014
    switch ($d.Kind) {
        "Unknown" { $dnsCurIPv4.Text = $none; $dnsCurIPv6.Text = $none; Set-NetText $dnsCurDoH $none }
        "Dhcp"    { $dnsCurIPv4.Text = "Automatic"; $dnsCurIPv6.Text = "Automatic"; Set-NetText $dnsCurDoH "Off" }
        default {
            $dnsCurIPv4.Text = if ($d.V4.Count) { $d.V4 -join "`n" } else { "None" }
            $dnsCurIPv6.Text = if ($d.V6.Count) { $d.V6 -join "`n" } else { "None" }
            if ($d.DoH) { Set-NetText $dnsCurDoH "On" "SuccessBrush" } else { Set-NetText $dnsCurDoH "Off" }
        }
    }
    if (-not $script:dohSupported -and $d.Kind -ne "Unknown") { Set-NetText $dnsCurDoH "Not available" }
    Update-DnsActiveProfile -CurrentDisplay $Display
}

function Update-DnsCurrentDisplay {
    $alias = [string]$dnsAdapterBox.SelectedItem
    if (-not $alias) { return }
    Start-ScyJob `
        -Variables @{ alias = $alias; dohSupported = $script:dohSupported; fns = (Get-DnsJobFunctions) } `
        -Context   @{ Alias = $alias } `
        -Work {
            param($emit)
            . ([scriptblock]::Create($fns))
            Get-CurrentDnsForAdapter $alias $dohSupported
        } `
        -OnComplete {
            param($dns, $err, $ctx)
            Show-DnsCurrent $ctx.Alias $(if ($err) { "Unknown" } else { [string]$dns })
        } | Out-Null
}

# "In use" pill on the preset whose primary IPv4 server is the adapter's first one
function Update-DnsActiveProfile {
    param([string]$CurrentDisplay)
    $first = @((Split-DnsDisplay $CurrentDisplay).V4)[0]
    foreach ($p in $script:dnsPresets) {
        $p.Pill.Visibility = if ($first -and $first -eq $script:dnsProfiles[$p.Name].Primary) { "Visible" } else { "Collapsed" }
    }
}

# Shared failure handling for DNS changes: missing admin rights get the standard
# dialog; anything else is shown in the status line.
function Show-DnsError {
    param($ErrorRecord)
    if (Test-ScyAccessDenied $ErrorRecord) {
        Set-DnsStatus "Not changed - administrator rights required" "DangerBrush"
        Show-AdminRequiredError "Changing DNS servers"
    } else {
        Set-DnsStatus "Error: $ErrorRecord" "DangerBrush"
        Write-ScyLog "DNS change failed: $ErrorRecord" "ERROR"
    }
}

# $Addresses empty = back to DHCP. $DohTemplate: the provider's, $null for custom servers.
$script:dnsBusy = $false
function Start-DnsChange {
    param([string]$AdapterName, [string[]]$Addresses = @(), [string]$DohTemplate, [string]$Label)
    if ($script:dnsBusy -or -not $AdapterName) { return }
    $script:dnsBusy = $true
    $btnDnsApplyCustom.IsEnabled = $false; $btnDnsDHCP.IsEnabled = $false
    $useDoH  = [bool]$dnsDoHCheckbox.IsChecked -and $script:dohSupported
    $isReset = @($Addresses).Count -eq 0
    Set-DnsStatus $(if ($isReset) { "Resetting..." } elseif ($useDoH -and $DohTemplate) { "Applying with DoH..." } else { "Applying..." })

    Start-ScyJob `
        -Variables @{ alias = $AdapterName; addresses = @($Addresses); template = $DohTemplate; useDoH = $useDoH
                      dohSupported = $script:dohSupported; fns = (Get-DnsJobFunctions) } `
        -Context   @{ Alias = $AdapterName; Label = $Label; Reset = $isReset
                      WantDoH = ($useDoH -and [bool]$DohTemplate); NoTemplate = ($useDoH -and -not $DohTemplate) } `
        -Work {
            param($emit)
            . ([scriptblock]::Create($fns))
            $dohOk = $false
            if ($addresses.Count -and $dohSupported) {
                $guid = (Get-NetAdapter -Name $alias -ErrorAction Stop).InterfaceGuid
                # DoH first, so the first queries to the new servers are already encrypted.
                # Unchecked turns it off for these servers; custom ones (no template) are left alone.
                foreach ($a in $addresses) {
                    if ($useDoH -and $template) { Set-DnsDohForServer $guid $a $template $true }
                    elseif (-not $useDoH)       { Set-DnsDohForServer $guid $a $null $false }
                }
            }
            # Reset first: setting only IPv4 servers left a previous preset's IPv6 servers active
            Set-DnsClientServerAddress -InterfaceAlias $alias -ResetServerAddresses -ErrorAction Stop
            if ($addresses.Count) { Set-DnsClientServerAddress -InterfaceAlias $alias -ServerAddresses $addresses -ErrorAction Stop }
            Clear-DnsClientCache -ErrorAction SilentlyContinue
            # Read back: report DoH only if every server has both switches on
            if ($useDoH -and $template) { $dohOk = -not @($addresses | Where-Object { -not (Test-DnsDohActive $guid $_ -Strict) }).Count }
            return @{ Display = (Get-CurrentDnsForAdapter $alias $dohSupported); DohOk = $dohOk }
        } `
        -OnComplete {
            param($r, $err, $ctx)
            $script:dnsBusy = $false
            $btnDnsApplyCustom.IsEnabled = $true; $btnDnsDHCP.IsEnabled = $true
            if ($err) { Show-DnsError $err; return }
            $warn = ($ctx.WantDoH -and -not $r.DohOk) -or $ctx.NoTemplate
            $text = if ($ctx.Reset)       { "Reset to automatic (DHCP)." }
                    elseif ($ctx.WantDoH) { if ($r.DohOk) { "Applied with DNS over HTTPS." } else { "Applied, but DNS over HTTPS could not be turned on." } }
                    elseif ($ctx.NoTemplate) { "Applied. DNS over HTTPS isn't available for custom servers." }
                    else { "Applied." }
            Set-DnsStatus $text $(if ($warn) { "WarningBrush" } else { "SuccessBrush" })
            Show-DnsCurrent $ctx.Alias $r.Display
            if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
                $title = if ($ctx.Reset) { "DNS reset to DHCP" } else { "DNS set to $($ctx.Label)" }
                Add-ScyHomeRecent -Title $title -Detail "$($ctx.Alias) · $($r.Display)" -Kind $(if ($warn) { "warn" } else { "ok" })
            }
        } | Out-Null
}

# Load adapters on init (deferred for faster startup)
$window.Dispatcher.BeginInvoke([action]{ Update-DnsAdapterList }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle) | Out-Null

# Update current DNS display when adapter selection changes
$dnsAdapterBox.Add_SelectionChanged({ Update-DnsCurrentDisplay })

# Refresh button
$btnDnsRefreshAdapters.Add_Click({
    Update-DnsAdapterList
    Set-DnsStatus "Adapter list refreshed."
})

function Set-DnsProfile {
    param([string]$Name)
    $p = $script:dnsProfiles[$Name]
    Start-DnsChange -AdapterName $dnsAdapterBox.SelectedItem -Addresses (@($p.Primary, $p.Secondary) + $p.IPv6) -DohTemplate $p.DohTemplate -Label $Name
}
$btnDnsDHCP.Add_Click({ Start-DnsChange -AdapterName $dnsAdapterBox.SelectedItem -Label "DHCP" })

# Apply: the selected preset, or the custom servers
$btnDnsApplyCustom.Add_Click({
    if (-not $dnsAdapterBox.SelectedItem) { Set-DnsStatus "Pick an adapter first." "WarningBrush"; return }
    if (-not $dnsPresetCustom.IsChecked) {
        foreach ($p in $script:dnsPresets) { if ($p.Radio.IsChecked) { Set-DnsProfile $p.Name; return } }
        return
    }
    $primary = $dnsPrimaryBox.Text.Trim()
    if ($primary -eq "") { Set-DnsStatus "Enter a primary server." "WarningBrush"; return }
    # IPv4 (octets 0-255) or IPv6
    if (-not (Test-DnsServerAddress $primary)) { Set-DnsStatus "The primary server isn't a valid IP address." "DangerBrush"; return }
    $secondary = $dnsSecondaryBox.Text.Trim()
    if ($secondary -ne "" -and -not (Test-DnsServerAddress $secondary)) {
        Set-DnsStatus "The secondary server isn't a valid IP address." "DangerBrush"
        return
    }
    Start-DnsChange -AdapterName $dnsAdapterBox.SelectedItem -Addresses @(@($primary, $secondary) | Where-Object { $_ }) -Label "custom servers"
})

