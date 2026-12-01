# ══════════════════════════════════════════════════════════════════
#  HOME - the start page
#  System at a glance, what needs attention (facts other tabs record with
#  Set-ScyHomeFact), pinned tools and recent activity (Add-ScyHomeRecent).
#  Only cheap local reads run on the UI thread; the stat strip is filled by
#  one background job, so the window paints immediately.
#  State lives in %APPDATA%\Scy\home.json: @{ Facts; Recent; Pins }.
# ══════════════════════════════════════════════════════════════════

$script:homeFile        = Join-Path $script:dataDir "home.json"
$script:homeBuilt       = $false
$script:homeStatsBusy   = $false
$script:homeLogonTime   = $null    # earliest explorer.exe of this session, from the stats job
$script:homeBootTime    = $null    # LastBootUpTime, from the stats job
$script:homeDot         = " $([char]0x00B7) "
$script:homeInv         = [System.Globalization.CultureInfo]::InvariantCulture
$script:homeIconFont    = New-Object System.Windows.Media.FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets")
# Pins are Global Search entries, keyed "Category|Name" (see Build-GlobalSearchIndex)
$script:homeDefaultPins = @("Network|Diagnostics", "Network|DNS", "Network|Hosts", "Tools|Passwords", "Tools|File hashing", "Apps|Store")
# Segoe Fluent Icons / MDL2 code points: specific entries first, then one per tab
$script:homeGlyphs = @{
    "Network|Diagnostics" = 0xE9D9; "Network|NSLookup" = 0xE721; "Network|DNS"   = 0xE774; "Network|Hosts" = 0xE8A5
    "Network|Wi-Fi"       = 0xE701; "Network|SSH"      = 0xE8D7
    "Tools|Passwords"     = 0xE72E; "Tools|File hashing" = 0xE8EC; "Tools|Notes" = 0xE70B; "Tools|QR code" = 0xED14
    "Apps|Store"          = 0xE719; "Apps|Updates"     = 0xE896; "System|Cleanup" = 0xE74D; "System|Battery" = 0xE83F
    "Home" = 0xE80F; "Apps" = 0xE71D; "Tweaks" = 0xE9E9; "System" = 0xE7F4; "Bookmarks" = 0xE8A4
    "Network" = 0xE968; "Active Directory" = 0xE716; "Tools" = 0xE90F; "Settings" = 0xE713
}

# ── Formatting (pure) ────────────────────────────────────────────
# Timestamps are stored as round-trip strings ("o"); $null if unreadable.
function ConvertFrom-ScyHomeTime {
    param($Value)
    if ($Value -is [datetime]) { return $Value }
    $d = [datetime]::MinValue
    if ($Value -and [datetime]::TryParse([string]$Value, [System.Globalization.CultureInfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$d)) {
        if ($d.Kind -eq [System.DateTimeKind]::Utc) { return $d.ToLocalTime() }
        return $d
    }
    return $null
}

function Format-ScyHomeDay {
    param([datetime]$When, [datetime]$Now = (Get-Date))
    $inv  = [System.Globalization.CultureInfo]::InvariantCulture
    $days = ($Now.Date - $When.Date).Days
    if ($days -le 0) { return "Today" }
    if ($days -eq 1) { return "Yesterday" }
    if ($days -lt 7) { return $When.ToString("ddd", $inv) }
    if ($When.Year -eq $Now.Year) { return $When.ToString("d MMM", $inv) }
    return $When.ToString("d MMM yyyy", $inv)
}

function Format-ScyHomeAgo {
    param([datetime]$When, [datetime]$Now = (Get-Date))
    $span = $Now - $When
    if ($span.TotalMinutes -lt 1) { return "just now" }
    if ($span.TotalHours -lt 1)   { return "$([int][math]::Floor($span.TotalMinutes)) min ago" }
    if ($span.TotalDays -lt 1)    { return "$([int][math]::Floor($span.TotalHours)) h ago" }
    return "$([int][math]::Floor($span.TotalDays)) d ago"
}

function Format-ScyUptime {
    param([timespan]$Span)
    if ($Span.TotalDays -ge 1)  { return "$([int][math]::Floor($Span.TotalDays)) d $($Span.Hours) h" }
    if ($Span.TotalHours -ge 1) { return "$($Span.Hours) h $($Span.Minutes) min" }
    return "$($Span.Minutes) min"
}

function Format-ScyHomeSize {
    param([long]$Bytes)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Bytes -ge 1GB) { return ($Bytes / 1GB).ToString("0.0", $inv) + " GB" }
    return ([math]::Round($Bytes / 1MB)).ToString($inv) + " MB"
}

# Turns the stored facts into "Needs attention" rows (absent/zero facts give
# no row). Pure: the clock, logon and boot times come in as parameters.
# Tweak facts need a logon or boot time to be judged; until the stats job has
# delivered one, no tweak row is claimed.
function Get-ScyHomeAttention {
    param([hashtable]$Facts, [datetime]$Now, $LogonTime, $BootTime)
    if (-not $Facts) { return @() }
    $rows = @()

    $u = $Facts["updates"]
    if ($u -and [int]$u["Count"] -gt 0) {
        $n  = [int]$u["Count"]
        $at = ConvertFrom-ScyHomeTime $u["At"]
        $detail = if ($at) { "Checked " + (Format-ScyHomeAgo $at $Now) } else { "From the last check" }
        $names = @($u["Names"] | Where-Object { $_ })
        if ($names.Count) {
            $detail += $script:homeDot + (($names | Select-Object -First 5) -join ", ")
            if ($names.Count -gt 5) { $detail += ", +$($names.Count - 5) more" }
        }
        $rows += @{ Key = "updates"; Glyph = 0xE896; Tone = "acc"; Detail = $detail
                    Title = "$n app update$(if ($n -ne 1) { 's' }) available"
                    Button = "Review updates"; Primary = $true; Tab = "Apps"; SubNav = 2 }
    }

    $c = $Facts["cleanup"]
    if ($c -and [long]$c["Bytes"] -gt 0) {
        $at = ConvertFrom-ScyHomeTime $c["At"]
        $rows += @{ Key = "cleanup"; Glyph = 0xE74D; Tone = ""
                    Title  = "Cleanup could free about " + (Format-ScyHomeSize ([long]$c["Bytes"]))
                    Detail = $(if ($at) { "Scanned " + (Format-ScyHomeAgo $at $Now) } else { "" })
                    Button = "Open Cleanup"; Primary = $false; Tab = "System"; SubNav = 1 }
    }

    $t  = $Facts["tweaks"]
    $at = if ($t) { ConvertFrom-ScyHomeTime $t["At"] } else { $null }
    if ($at -and ($LogonTime -or $BootTime)) {
        $signOut = @($t["PendingSignOut"] | Where-Object { $_ })
        $reboot  = @($t["PendingReboot"]  | Where-Object { $_ })
        # A new logon settles sign-out tweaks; only a restart settles reboot ones
        if (($LogonTime -and $at -lt $LogonTime) -or ($BootTime -and $at -lt $BootTime)) { $signOut = @() }
        if ($BootTime -and $at -lt $BootTime) { $reboot = @() }
        $n = $signOut.Count + $reboot.Count
        if ($n -gt 0) {
            $after = if ($reboot.Count) { "restart" } else { "sign out" }
            $rows += @{ Key = "tweaks"; Glyph = 0xE7BA; Tone = "warn"
                        Title  = $(if ($n -eq 1) { "1 tweak takes effect after you $after" } else { "$n tweaks take effect after you $after" })
                        Detail = (@($signOut) + @($reboot)) -join ", "
                        Button = "Open Tweaks"; Primary = $false; Tab = "Tweaks"; SubNav = $null }
        }
    }
    return $rows
}

# ── Persistence ──────────────────────────────────────────────────
# A file that can't be read is renamed aside (kept for inspection) and
# replaced by defaults - it never stops the app from starting.
function Read-ScyHomeFile {
    param([string]$Path)
    $state = @{ Facts = @{}; Recent = [System.Collections.Generic.List[object]]::new(); Pins = $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $state }
    try {
        $obj = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
        if ($obj -isnot [System.Management.Automation.PSCustomObject]) { throw "not a JSON object" }
        if ($obj.Facts) {
            foreach ($f in $obj.Facts.PSObject.Properties) {
                $h = @{}
                foreach ($p in $f.Value.PSObject.Properties) { $h[$p.Name] = $p.Value }
                $state.Facts[$f.Name] = $h
            }
        }
        foreach ($r in @($obj.Recent)) {
            if ($r -and $r.Title) {
                $state.Recent.Add(@{ Title = [string]$r.Title; Detail = [string]$r.Detail; Kind = [string]$r.Kind; At = [string]$r.At })
            }
        }
        # No Pins key or null = never edited (defaults; saved as null); an empty list means "none"
        if ($obj.PSObject.Properties['Pins'] -and $null -ne $obj.Pins) {
            $state.Pins = [System.Collections.Generic.List[string]]::new()
            foreach ($k in @($obj.Pins)) { if ($k) { $state.Pins.Add([string]$k) } }
        }
        return $state
    } catch {
        $msg = $_.Exception.Message
        $bad = $Path + ".corrupt-" + (Get-Date -Format "yyyyMMdd-HHmmss")
        try { Move-Item -LiteralPath $Path -Destination $bad -Force -ErrorAction Stop } catch {}
        Write-ScyLog "home.json could not be read ($msg); moved to $(Split-Path $bad -Leaf) and reset" "WARN"
        return @{ Facts = @{}; Recent = [System.Collections.Generic.List[object]]::new(); Pins = $null }
    }
}

# Temp file + swap, like Save-Settings, so a crash mid-write can't truncate it.
function Save-ScyHome {
    try {
        $pins = $null
        if ($null -ne $script:scyHome.Pins) { $pins = $script:scyHome.Pins.ToArray() }
        $json = @{
            Facts  = $script:scyHome.Facts
            Recent = $script:scyHome.Recent.ToArray()
            Pins   = $pins
        } | ConvertTo-Json -Depth 6
        $tmp = $script:homeFile + ".tmp"
        [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $script:homeFile) {
            [System.IO.File]::Replace($tmp, $script:homeFile, $null)
        } else {
            [System.IO.File]::Move($tmp, $script:homeFile)
        }
    } catch {
        Write-ScyLog "Saving home.json failed: $($_.Exception.Message)" "ERROR"
    }
}

$script:scyHome = Read-ScyHomeFile $script:homeFile

# ── Public API (other tabs call these, guarded with Get-Command) ─
# Both are safe before Home has been visited and from Start-ScyJob callbacks.
function Add-ScyHomeRecent {
    param([Parameter(Mandatory)][string]$Title, [string]$Detail = "", [string]$Kind = "info")
    try {
        if ($Kind -notin @("info", "ok", "warn")) { $Kind = "info" }
        $script:scyHome.Recent.Insert(0, @{ Title = $Title; Detail = $Detail; Kind = $Kind; At = (Get-Date).ToString("o") })
        while ($script:scyHome.Recent.Count -gt 20) { $script:scyHome.Recent.RemoveAt(20) }
        Save-ScyHome
        Update-ScyHomeView
    } catch {
        Write-ScyLog "Add-ScyHomeRecent failed: $($_.Exception.Message)" "ERROR"
    }
}

# Keys: "updates" @{Count;Names}, "cleanup" @{Bytes}, "tweaks" @{PendingSignOut;PendingReboot}
function Set-ScyHomeFact {
    param([Parameter(Mandatory)][string]$Key, [hashtable]$Value = @{})
    try {
        $fact = $Value.Clone()
        $fact["At"] = (Get-Date).ToString("o")
        $script:scyHome.Facts[$Key] = $fact
        Save-ScyHome
        Update-ScyHomeView
    } catch {
        Write-ScyLog "Set-ScyHomeFact '$Key' failed: $($_.Exception.Message)" "ERROR"
    }
}

# ── UI building blocks ───────────────────────────────────────────
function New-HomeText {
    param([string]$Text, [double]$Size = 12, [string]$Brush = "SubTextBrush", [switch]$Strong, [switch]$Wrap)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text     = $Text
    $tb.FontSize = $Size
    if ($Strong) { $tb.FontWeight = [System.Windows.FontWeights]::Medium }
    if ($Wrap) { $tb.TextWrapping = "Wrap" } else { $tb.TextTrimming = "CharacterEllipsis" }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    return $tb
}

function New-HomeIcon {
    param([int]$Glyph, [string]$Tone = "")
    $box = New-Object System.Windows.Controls.Border
    $box.Width = 30; $box.Height = 30
    $box.CornerRadius      = [System.Windows.CornerRadius]::new(7)
    $box.VerticalAlignment = "Center"
    $box.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, $(if ($Tone -eq "acc") { "AccentContainerBrush" } else { "Surface2Brush" }))
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text       = [string][char]$Glyph
    $tb.FontFamily = $script:homeIconFont
    $tb.FontSize   = 15
    $tb.HorizontalAlignment = "Center"
    $tb.VerticalAlignment   = "Center"
    $fg = switch ($Tone) { "acc" { "AccentBrush" } "warn" { "WarningBrush" } "ok" { "SuccessBrush" } default { "SubTextBrush" } }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $fg)
    $box.Child = $tb
    return $box
}

# Card row: icon | title + detail | $Right (button or date). Hairline above all but the first.
function New-HomeRow {
    param([int]$Glyph, [string]$Tone, [string]$Title, [string]$Detail, $Right, [bool]$First, [double]$PadY = 11)
    $row = New-Object System.Windows.Controls.Border
    $row.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $row.BorderThickness = [System.Windows.Thickness]::new(0, $(if ($First) { 0 } else { 1 }), 0, 0)
    $row.Padding         = [System.Windows.Thickness]::new(14, $PadY, 14, $PadY)

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($w in @([System.Windows.GridLength]::Auto, [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star), [System.Windows.GridLength]::Auto)) {
        $col = New-Object System.Windows.Controls.ColumnDefinition; $col.Width = $w; $grid.ColumnDefinitions.Add($col)
    }
    $grid.Children.Add((New-HomeIcon $Glyph $Tone)) | Out-Null

    $text = New-Object System.Windows.Controls.StackPanel
    $text.Margin            = [System.Windows.Thickness]::new(12, 0, 12, 0)
    $text.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($text, 1)
    $text.Children.Add((New-HomeText $Title 13 "FgBrush" -Strong)) | Out-Null
    if ($Detail) {
        $d = New-HomeText $Detail 12
        $d.ToolTip = $Detail
        $text.Children.Add($d) | Out-Null
    }
    $grid.Children.Add($text) | Out-Null

    if ($Right) {
        $Right.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($Right, 2)
        $grid.Children.Add($Right) | Out-Null
    }
    $row.Child = $grid
    return $row
}

function New-HomeEmpty {
    param([string]$Title, [string]$Hint)
    $p = New-Object System.Windows.Controls.StackPanel
    $p.Margin = [System.Windows.Thickness]::new(14)
    if ($Title) { $p.Children.Add((New-HomeText $Title 13 "FgBrush" -Strong -Wrap)) | Out-Null }
    if ($Hint) {
        $h = New-HomeText $Hint 12 "MutedText" -Wrap
        if ($Title) { $h.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0) }
        $p.Children.Add($h) | Out-Null
    }
    return $p
}

# ── Header (cheap registry reads, synchronous) ───────────────────
function Set-HomeHeader {
    (Find "HomeComputerName").Text = $env:COMPUTERNAME
    (Find "HomeDiskLabel").Text    = "DISK " + ([string]$env:SystemDrive).ToUpper()
    $os = "Windows"; $build = ""
    try {
        $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $os = [string]$cv.ProductName
        # ProductName still says "Windows 10" on Windows 11
        if ([int]$cv.CurrentBuildNumber -ge 22000) { $os = $os -replace '^Windows 10', 'Windows 11' }
        $ver = if ($cv.DisplayVersion) { [string]$cv.DisplayVersion } else { [string]$cv.ReleaseId }
        if ($ver) { $os += " $ver" }
        $build = "$($cv.CurrentBuildNumber).$($cv.UBR)"
    } catch {
        Write-ScyLog "Home: reading the Windows version failed: $($_.Exception.Message)" "WARN"
    }

    $line = Find "HomeOsLine"
    $line.Inlines.Clear()
    $line.Inlines.Add((New-Object System.Windows.Documents.Run ($os + $script:homeDot)))
    if ($build) {
        $b = New-Object System.Windows.Documents.Run $build
        $b.SetResourceReference([System.Windows.Documents.TextElement]::FontFamilyProperty, "MonoFont")
        $line.Inlines.Add($b)
        $line.Inlines.Add((New-Object System.Windows.Documents.Run $script:homeDot))
    }
    $line.Inlines.Add((New-Object System.Windows.Documents.Run "signed in as "))
    $u = New-Object System.Windows.Documents.Run ([Environment]::UserName)
    $u.FontWeight = [System.Windows.FontWeights]::SemiBold
    $line.Inlines.Add($u)
}

# ── Stat strip (background job: CIM, network, process list) ──────
function Start-HomeStatsJob {
    if ($script:homeStatsBusy) { return }
    $script:homeStatsBusy = $true
    try {
        Start-ScyJob -Work {
            param($emit)
            $r = @{}
            try {
                $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
                $r.Boot     = $os.LastBootUpTime
                $r.MemTotal = [double]$os.TotalVisibleMemorySize * 1KB
                $r.MemFree  = [double]$os.FreePhysicalMemory * 1KB
            } catch {}
            try {
                $d = New-Object System.IO.DriveInfo ([string]$env:SystemDrive)
                if ($d.IsReady) { $r.DiskFree = [double]$d.AvailableFreeSpace; $r.DiskTotal = [double]$d.TotalSize }
            } catch {}
            try {
                $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
                         Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
                if ($route) {
                    $r.NetAlias = [string]$route.InterfaceAlias
                    $ip = Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                          Where-Object { $_.PrefixOrigin -ne 'WellKnown' } | Select-Object -First 1
                    if ($ip) { $r.NetIp = [string]$ip.IPAddress }
                    $dns = Get-DnsClientServerAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
                    $r.Dns = @($dns.ServerAddresses | Where-Object { $_ })
                }
            } catch {}
            try {
                # Earliest explorer.exe in this session approximates the logon time
                $sid = (Get-Process -Id $PID).SessionId
                $starts = @(Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sid } |
                            ForEach-Object { try { $_.StartTime } catch {} } | Where-Object { $_ } | Sort-Object)
                if ($starts.Count) { $r.Logon = $starts[0] }
            } catch {}
            return $r
        } -OnComplete {
            param($result, $err, $ctx)
            Update-HomeStats $result
        }
    } catch {
        $script:homeStatsBusy = $false
        Write-ScyLog "Home: starting the stats job failed: $($_.Exception.Message)" "ERROR"
    }
}

function Update-HomeStats {
    param($r)
    $script:homeStatsBusy = $false
    if (-not $r) { return }
    $inv = $script:homeInv
    $now = Get-Date
    if ($r.Boot) {
        $script:homeBootTime = $r.Boot
        (Find "HomeUptime").Text = Format-ScyUptime ($now - $r.Boot)
        $fmt = if (($now.Date - $r.Boot.Date).Days -lt 7) { "ddd HH:mm" } else { "d MMM HH:mm" }
        (Find "HomeUptimeSub").Text = "Last boot " + $r.Boot.ToString($fmt, $inv)
    }
    if ($r.Logon) { $script:homeLogonTime = $r.Logon }
    if ($r.DiskTotal) {
        $used = [math]::Min(1, [math]::Max(0, ($r.DiskTotal - $r.DiskFree) / $r.DiskTotal))
        (Find "HomeDiskFree").Text = [string]::Format($inv, "{0:0} GB free", $r.DiskFree / 1GB)
        (Find "HomeDiskUsedCol").Width = [System.Windows.GridLength]::new($used, [System.Windows.GridUnitType]::Star)
        (Find "HomeDiskFreeCol").Width = [System.Windows.GridLength]::new(1 - $used, [System.Windows.GridUnitType]::Star)
        (Find "HomeDiskBar").ToolTip   = [string]::Format($inv, "{0:0}% used of {1:0} GB", $used * 100, $r.DiskTotal / 1GB)
    }
    if ($r.MemTotal) {
        $usedMem = $r.MemTotal - $r.MemFree
        (Find "HomeMem").Text    = [string]::Format($inv, "{0:0.0} / {1:0} GB", $usedMem / 1GB, $r.MemTotal / 1GB)
        (Find "HomeMemSub").Text = [string]::Format($inv, "{0:0}% in use", 100 * $usedMem / $r.MemTotal)
    }
    if ($r.NetIp) {
        (Find "HomeNetIp").Text = $r.NetIp
        $sub = $r.NetAlias
        if (@($r.Dns).Count) { $sub += $script:homeDot + "DNS " + (@($r.Dns) -join ", ") }
        (Find "HomeNetSub").Text = $sub
    } else {
        (Find "HomeNetIp").Text  = "Offline"
        (Find "HomeNetSub").Text = "No default route"
    }
    (Find "HomeNetSub").ToolTip = (Find "HomeNetSub").Text
    # Logon/boot times decide whether pending tweak facts still apply
    Update-HomeAttention
}

# ── Cards ────────────────────────────────────────────────────────
function Update-HomeAttention {
    $panel = Find "HomeAttentionList"
    $panel.Children.Clear()
    $rows = @(Get-ScyHomeAttention -Facts $script:scyHome.Facts -Now (Get-Date) -LogonTime $script:homeLogonTime -BootTime $script:homeBootTime)
    if ($rows.Count -eq 0) {
        $panel.Children.Add((New-HomeEmpty "Nothing needs attention" "Run an update check or a cleanup scan and results show up here.")) | Out-Null
        return
    }
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $r   = $rows[$i]
        $btn = New-Object System.Windows.Controls.Button
        $btn.Content = $r.Button
        if ($r.Primary) {
            # The one primary action on Home
            $btn.Style    = $window.Resources["ActionButton"]
            $btn.FontSize = 12
            $btn.Padding  = [System.Windows.Thickness]::new(10, 5, 10, 5)
        } else {
            $btn.Style = $window.Resources["QuickAppButton"]
        }
        $btn.Tag = $r
        $btn.Add_Click({ param($s, $e) Select-ScyTab $s.Tag.Tab $s.Tag.SubNav })
        $panel.Children.Add((New-HomeRow -Glyph $r.Glyph -Tone $r.Tone -Title $r.Title -Detail $r.Detail -Right $btn -First ($i -eq 0))) | Out-Null
    }
}

function Update-HomeRecent {
    $panel = Find "HomeRecentList"
    $panel.Children.Clear()
    $items = @($script:scyHome.Recent | Select-Object -First 8)
    if ($items.Count -eq 0) {
        $panel.Children.Add((New-HomeEmpty "" "Nothing yet. Things you run in Scy show up here.")) | Out-Null
        return
    }
    $now = Get-Date
    for ($i = 0; $i -lt $items.Count; $i++) {
        $r     = $items[$i]
        $kind  = [string]$r["Kind"]
        $glyph = switch ($kind) { "ok" { 0xE73E } "warn" { 0xE7BA } default { 0xE946 } }
        $at    = ConvertFrom-ScyHomeTime $r["At"]
        $when  = New-HomeText $(if ($at) { Format-ScyHomeDay $at $now } else { "" }) 12 "MutedText"
        $panel.Children.Add((New-HomeRow -Glyph $glyph -Tone $kind -Title ([string]$r["Title"]) -Detail ([string]$r["Detail"]) -Right $when -First ($i -eq 0) -PadY 9)) | Out-Null
    }
}

# ── Pinned tools ─────────────────────────────────────────────────
function Get-HomePinKey {
    param([hashtable]$Item)
    return "$($Item.Category)|$($Item.Name)"
}

function Get-HomePins {
    if ($null -eq $script:scyHome.Pins) { return $script:homeDefaultPins }
    return $script:scyHome.Pins
}

function Set-HomePins {
    param([string[]]$Keys)
    $list = [System.Collections.Generic.List[string]]::new()
    foreach ($k in $Keys) { if ($k -and -not $list.Contains($k)) { $list.Add($k) } }
    $script:scyHome.Pins = $list
    Save-ScyHome
    Update-HomePins
}

function Update-HomePins {
    $grid = Find "HomePinGrid"
    $grid.Children.Clear()
    $byKey = @{}
    foreach ($it in @($script:globalSearchIndex)) {
        if (-not $it) { continue }
        $k = Get-HomePinKey $it
        if (-not $byKey.ContainsKey($k)) { $byKey[$k] = $it }
    }
    # Pins whose entry is gone for now (hidden tab, removed tweak) stay saved but aren't shown
    $items = @(foreach ($k in @(Get-HomePins)) { if ($byKey.ContainsKey($k)) { $byKey[$k] } })
    (Find "HomePinsEmpty").Visibility = if ($items.Count) { "Collapsed" } else { "Visible" }

    for ($i = 0; $i -lt $items.Count; $i++) {
        $it   = $items[$i]
        $tile = New-Object System.Windows.Controls.Button
        $tile.Style   = $window.Resources["ShortcutRowButton"]
        $tile.Margin  = [System.Windows.Thickness]::new(0)
        $tile.Padding = [System.Windows.Thickness]::new(14)
        # Hairlines between tiles only; the card draws the outer edge
        $tile.BorderThickness = [System.Windows.Thickness]::new($(if ($i % 3) { 1 } else { 0 }), $(if ($i -ge 3) { 1 } else { 0 }), 0, 0)
        $tile.ToolTip = $it.Description
        $tile.Tag     = $it

        $stack = New-Object System.Windows.Controls.StackPanel
        $icon  = New-Object System.Windows.Controls.TextBlock
        $code  = $script:homeGlyphs[(Get-HomePinKey $it)]
        if (-not $code) { $code = $script:homeGlyphs[[string]$it.Tab] }
        if (-not $code) { $code = 0xE90F }
        $icon.Text       = [string][char]$code
        $icon.FontFamily = $script:homeIconFont
        $icon.FontSize   = 18
        $icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "AccentBrush")
        $name = New-HomeText ([string]$it.Name) 13 "FgBrush" -Strong
        $name.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
        $stack.Children.Add($icon) | Out-Null
        $stack.Children.Add($name) | Out-Null
        $stack.Children.Add((New-HomeText ([string]$it.Tab) 11.5 "MutedText")) | Out-Null
        $tile.Content = $stack
        $tile.Add_Click({ param($s, $e) Navigate-ToResult $s.Tag })

        $menu  = New-Object System.Windows.Controls.ContextMenu
        $unpin = New-Object System.Windows.Controls.MenuItem
        $unpin.Header = "Unpin"
        $unpin.Tag    = Get-HomePinKey $it
        $unpin.Add_Click({ param($s, $e) Set-HomePins @(Get-HomePins | Where-Object { $_ -ne [string]$s.Tag }) })
        $menu.Items.Add($unpin) | Out-Null
        $tile.ContextMenu = $menu

        $grid.Children.Add($tile) | Out-Null
    }
}

# Checklist of every Global Search entry, grouped by category.
function Show-HomePinEditor {
    $current = @(Get-HomePins)

    $dlg = New-Object System.Windows.Window
    # Share the window's resources so styles and theme brushes resolve here too
    try { $dlg.Resources.MergedDictionaries.Add($window.Resources) } catch { Write-ScyLog "Home: pin editor could not share theme resources: $($_.Exception.Message)" "WARN" }
    $dlg.Title                 = "Edit pinned tools"
    $dlg.WindowStyle           = "None"
    $dlg.ResizeMode            = "NoResize"
    $dlg.Width                 = 380
    $dlg.Height                = 500
    $dlg.ShowInTaskbar         = $false
    $dlg.WindowStartupLocation = "CenterOwner"
    $dlg.Owner                 = $window
    $dlg.SetResourceReference([System.Windows.Window]::BackgroundProperty, "WindowBgBrush")
    $dlg.SetResourceReference([System.Windows.Window]::FontFamilyProperty, "SansFont")

    $outer = New-Object System.Windows.Controls.Border
    $outer.BorderThickness = [System.Windows.Thickness]::new(1)
    $outer.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $dock = New-Object System.Windows.Controls.DockPanel

    $titleBar = New-Object System.Windows.Controls.Border
    $titleBar.Padding = [System.Windows.Thickness]::new(16, 10, 16, 10)
    $titleBar.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SurfaceBrush")
    $titleText = New-HomeText "Edit pinned tools" 13 "FgBrush"
    $titleText.FontWeight = [System.Windows.FontWeights]::SemiBold
    $titleBar.Child = $titleText
    $titleBar.Add_MouseLeftButtonDown({ try { $dlg.DragMove() } catch {} })
    [System.Windows.Controls.DockPanel]::SetDock($titleBar, "Top")

    $btnRow = New-Object System.Windows.Controls.StackPanel
    $btnRow.Orientation         = "Horizontal"
    $btnRow.HorizontalAlignment = "Right"
    $btnRow.Margin              = [System.Windows.Thickness]::new(16, 10, 16, 14)
    [System.Windows.Controls.DockPanel]::SetDock($btnRow, "Bottom")
    $save = New-Object System.Windows.Controls.Button
    $save.Content   = "Save"
    $save.Style     = $window.Resources["ActionButton"]
    $save.Padding   = [System.Windows.Thickness]::new(20, 7, 20, 7)
    $save.Margin    = [System.Windows.Thickness]::new(0, 0, 8, 0)
    $save.IsDefault = $true
    $save.Add_Click({ $dlg.Tag = "save"; $dlg.Close() })
    $cancel = New-Object System.Windows.Controls.Button
    $cancel.Content  = "Cancel"
    $cancel.Style    = $window.Resources["SecondaryButton"]
    $cancel.Padding  = [System.Windows.Thickness]::new(20, 7, 20, 7)
    $cancel.IsCancel = $true
    $cancel.Add_Click({ $dlg.Close() })
    $btnRow.Children.Add($save)   | Out-Null
    $btnRow.Children.Add($cancel) | Out-Null

    $list = New-Object System.Windows.Controls.StackPanel
    $list.Margin = [System.Windows.Thickness]::new(16, 4, 16, 8)
    $boxes = [System.Collections.Generic.List[object]]::new()
    $seen  = @{}
    foreach ($group in (@($script:globalSearchIndex) | Where-Object { $_ } | Group-Object { $_.Category })) {
        $hdr = New-HomeText ([string]$group.Name).ToUpper() 10 "MutedText"
        $hdr.FontWeight = [System.Windows.FontWeights]::Bold
        $hdr.Margin     = [System.Windows.Thickness]::new(0, 10, 0, 4)
        $list.Children.Add($hdr) | Out-Null
        foreach ($it in $group.Group) {
            $key = Get-HomePinKey $it
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $row = New-Object System.Windows.Controls.StackPanel
            $row.Orientation = "Horizontal"
            $row.Margin      = [System.Windows.Thickness]::new(0, 3, 0, 3)
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.Style     = $window.Resources["CleanCheckBox"]
            $cb.Tag       = $key
            $cb.IsChecked = ($current -contains $key)
            $lbl = New-HomeText ([string]$it.Name) 12 "FgBrush"
            $lbl.Margin = [System.Windows.Thickness]::new(10, 0, 0, 0)
            $lbl.Cursor = [System.Windows.Input.Cursors]::Hand
            $lbl.Tag    = $cb
            $lbl.Add_MouseLeftButtonUp({ $this.Tag.IsChecked = -not $this.Tag.IsChecked })
            $row.Children.Add($cb)  | Out-Null
            $row.Children.Add($lbl) | Out-Null
            $list.Children.Add($row) | Out-Null
            $boxes.Add($cb)
        }
    }
    $scroll = New-Object System.Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = "Auto"
    $scroll.Content = $list

    $dock.Children.Add($titleBar) | Out-Null
    $dock.Children.Add($btnRow)   | Out-Null
    $dock.Children.Add($scroll)   | Out-Null
    $outer.Child = $dock
    $dlg.Content = $outer
    $dlg.ShowDialog() | Out-Null
    if ($dlg.Tag -ne "save") { return }

    $shown   = @($boxes | ForEach-Object { [string]$_.Tag })
    $checked = @($boxes | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag })
    # Keep the existing order (and pins not listed right now); new pins go last
    $keys = @($current | Where-Object { ($shown -notcontains $_) -or ($checked -contains $_) }) +
            @($checked | Where-Object { $current -notcontains $_ })
    Set-HomePins $keys
}

# ── Entry points ─────────────────────────────────────────────────
function Update-ScyHomeView {
    if (-not $script:homeBuilt) { return }
    Update-HomeAttention
    Update-HomePins
    Update-HomeRecent
}

# First visit (Init in $script:scyTabs)
function Initialize-HomeView {
    $script:homeBuilt = $true
    Set-HomeHeader
    Update-ScyHomeView
    Start-HomeStatsJob
}

(Find "HomeBtnSystemInfo").Add_Click({ Select-ScyTab "System" 0 })
(Find "HomeBtnEditPins").Add_Click({ Show-HomePinEditor })

# Coming back to Home: refresh relative times, pins (tabs may have been hidden) and the stats
(Find "MainTabControl").Add_SelectionChanged({
    param($s, $e)
    if ($e.OriginalSource -ne $s -or -not $script:homeBuilt) { return }
    if ($s.SelectedItem -and [string]$s.SelectedItem.Header -eq "Home") {
        Update-ScyHomeView
        Start-HomeStatsJob
    }
})
