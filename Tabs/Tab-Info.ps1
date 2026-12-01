# ── System rail ───────────────────────────────────────────────
# Flat rail: Info's four blocks sit at the top level (they replace the old
# per-block load buttons), followed by the other sections.
$systemSectionInfo     = Find "SystemSection_Info"
$systemSectionCleanup  = Find "SystemSection_Cleanup"
$systemSectionBattery  = Find "SystemSection_Battery"
$systemSectionFirmware = Find "SystemSection_Firmware"
$systemSectionSfcDism  = Find "SystemSection_SfcDism"

$script:systemSections   = @($systemSectionInfo, $systemSectionCleanup, $systemSectionBattery, $systemSectionFirmware, $systemSectionSfcDism)
$script:systemNavLabels  = @("Info", "Cleanup", "Battery", "BIOS/UEFI", "SFC/DISM")

# Info blocks. Selecting one only shows it - it never gathers. The data comes
# from Populate-SysInfo, an async job started by each block's Load/refresh button.
# Body = the card's StackPanel, Icons = the refresh + copy icons (shown once loaded).
$script:sysInfoBlocks = @(
    @{ Label = "Operating system"; Block = "SysInfo_OS";       Body = "SysInfoBody_OS";       Icons = "SysInfoIcons_OS"       }
    @{ Label = "Hardware";         Block = "SysInfo_Hardware"; Body = "SysInfoBody_Hardware"; Icons = "SysInfoIcons_Hardware" }
    @{ Label = "Drives";           Block = "SysInfo_Drives";   Body = "SysInfoBody_Drives";   Icons = "SysInfoIcons_Drives"   }
    @{ Label = "Network adapters"; Block = "SysInfo_Network";  Body = "SysInfoBody_Network";  Icons = "SysInfoIcons_Network"  }
)

# ── Shared System-page builders ───────────────────────────────────
# Used by Info, Battery, Firmware, Cleanup and SFC/DISM (all load after this
# file). Every brush is a resource reference so theme switches carry through.
function New-SysText {
    param([string]$Text, [string]$Brush = "FgBrush", [double]$Size = 12, [switch]$Mono, [switch]$Bold, [switch]$Wrap)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text
    $tb.FontSize = $Size
    $tb.VerticalAlignment = "Center"
    if ($Wrap) { $tb.TextWrapping = "Wrap" } else { $tb.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis }
    if ($Bold) { $tb.FontWeight = [System.Windows.FontWeights]::SemiBold }
    if ($Mono) { $tb.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, "MonoFont") }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    return $tb
}

# Sets a status line / stat value and its colour in one go
function Set-SysText {
    param($Target, [string]$Text, [string]$Brush = "MutedText")
    $Target.Text = $Text
    $Target.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

# Label/value row in a card: muted label, value right-aligned, hairline under it.
# Tag holds the row as one text line for the copy buttons.
function New-SysRow {
    param([string]$Label, [string]$Value, [string]$Brush = "FgBrush", [switch]$Mono)
    if ([string]::IsNullOrWhiteSpace($Value)) { $Value = "(none)" }
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(14, 8, 14, 8)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $b.Tag = "{0,-14} {1}" -f $Label, $Value
    $g = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::Auto
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $lbl = New-SysText $Label "MutedText"
    $lbl.MinWidth = 110
    $lbl.Margin = [System.Windows.Thickness]::new(0, 0, 12, 0)
    $val = New-SysText $Value $Brush -Mono:$Mono -Wrap
    $val.HorizontalAlignment = "Right"
    $val.TextAlignment = "Right"
    [System.Windows.Controls.Grid]::SetColumn($val, 1)
    $g.Children.Add($lbl) | Out-Null; $g.Children.Add($val) | Out-Null
    $b.Child = $g
    return $b
}

# Table row (header rows too): one cell per column, hairline under it.
# $Widths: a number (pixels) or "*" per column.
function New-SysTableRow {
    param([object[]]$Cells, [object[]]$Widths)
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(14, 7, 14, 7)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $g = New-Object System.Windows.Controls.Grid
    for ($i = 0; $i -lt $Widths.Count; $i++) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = if ($Widths[$i] -eq "*") { [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) } else { [System.Windows.GridLength]::new([double]$Widths[$i]) }
        $g.ColumnDefinitions.Add($cd)
        if ($i -lt $Cells.Count -and $Cells[$i]) {
            if ($i -gt 0) { $Cells[$i].Margin = [System.Windows.Thickness]::new(8, 0, 0, 0) }
            [System.Windows.Controls.Grid]::SetColumn($Cells[$i], $i)
            $g.Children.Add($Cells[$i]) | Out-Null
        }
    }
    $b.Child = $g
    return $b
}

# Status pill: rounded, InputBg fill, SemiBold 11 text in a status colour
function New-SysPill {
    param([string]$Text, [string]$Brush)
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $b.Padding = [System.Windows.Thickness]::new(7, 1, 7, 1)
    $b.HorizontalAlignment = "Left"
    $b.VerticalAlignment = "Center"
    $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $b.Child = New-SysText $Text $Brush -Size 11 -Bold
    return $b
}

# Replaces a card body with one sentence (empty, loading or error state)
function Set-SysPanelMessage {
    param($Panel, [string]$Text, [string]$Brush = "MutedText")
    $Panel.Children.Clear()
    $tb = New-SysText $Text $Brush -Wrap
    $tb.Margin = [System.Windows.Thickness]::new(14, 12, 14, 12)
    $Panel.Children.Add($tb) | Out-Null
}

# The card's own border closes the list, so the last row drops its hairline
function Close-SysRows {
    param($Panel)
    $n = $Panel.Children.Count
    if ($n -gt 0 -and $Panel.Children[$n - 1] -is [System.Windows.Controls.Border]) {
        $Panel.Children[$n - 1].BorderThickness = [System.Windows.Thickness]::new(0)
    }
}

# A drive: letter, free-space text over a usage bar, and its SMART health pill
function New-SysDriveRow {
    param($Drive)
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(14, 10, 14, 10)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $b.Tag = "{0,-6} {1}  (SMART: {2})" -f $Drive.Name, $Drive.Label, $Drive.SmartStatus

    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in @(56, -1, 0)) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = switch ($w) { -1 { [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) } 0 { [System.Windows.GridLength]::Auto } default { [System.Windows.GridLength]::new($w) } }
        $g.ColumnDefinitions.Add($cd)
    }
    $name = New-SysText $Drive.Name -Mono -Bold

    $mid = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($mid, 1)
    $mid.Children.Add((New-SysText $Drive.Label $Drive.ColorKey -Mono)) | Out-Null
    $bar = New-Object System.Windows.Controls.Grid
    $bar.Height = 4
    $bar.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
    $used = [math]::Max(0.0, [math]::Min(1.0, [double]$Drive.Used))
    $cu = New-Object System.Windows.Controls.ColumnDefinition; $cu.Width = [System.Windows.GridLength]::new($used, [System.Windows.GridUnitType]::Star)
    $cf = New-Object System.Windows.Controls.ColumnDefinition; $cf.Width = [System.Windows.GridLength]::new(1.0 - $used, [System.Windows.GridUnitType]::Star)
    $bar.ColumnDefinitions.Add($cu); $bar.ColumnDefinitions.Add($cf)
    $track = New-Object System.Windows.Controls.Border
    $track.CornerRadius = [System.Windows.CornerRadius]::new(2)
    $track.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "Surface2Brush")
    [System.Windows.Controls.Grid]::SetColumnSpan($track, 2)
    $fill = New-Object System.Windows.Controls.Border
    $fill.CornerRadius = [System.Windows.CornerRadius]::new(2)
    $fill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, $(if ($Drive.ColorKey -eq "FgBrush") { "AccentBrush" } else { $Drive.ColorKey }))
    $bar.Children.Add($track) | Out-Null; $bar.Children.Add($fill) | Out-Null
    $mid.Children.Add($bar) | Out-Null

    $pill = New-SysPill $Drive.SmartStatus $Drive.SmartColorKey
    $pill.Margin = [System.Windows.Thickness]::new(14, 0, 0, 0)
    $pill.ToolTip = "Drive health reported by the disk (SMART)"
    [System.Windows.Controls.Grid]::SetColumn($pill, 2)

    $g.Children.Add($name) | Out-Null; $g.Children.Add($mid) | Out-Null; $g.Children.Add($pill) | Out-Null
    $b.Child = $g
    return $b
}

# Rail entries: Section = index into $systemSections, Info = index into $sysInfoBlocks
$script:systemRailItems = @()
for ($i = 0; $i -lt $script:sysInfoBlocks.Count; $i++) {
    $script:systemRailItems += @{ Label = $script:sysInfoBlocks[$i].Label; Section = 0; Info = $i }
}
for ($i = 1; $i -lt $script:systemNavLabels.Count; $i++) {
    $script:systemRailItems += @{ Label = $script:systemNavLabels[$i]; Section = $i; Info = -1 }
}
$script:systemRailIndex = 0

function Build-SystemRail {
    $panel = Find "SystemRail"
    if (-not $panel) { return }
    $panel.Children.Clear()
    for ($i = 0; $i -lt $script:systemRailItems.Count; $i++) {
        $idx = $i
        $panel.Children.Add(
            (New-RailEntry -Label $script:systemRailItems[$idx].Label `
                           -IsActive ($script:systemRailIndex -eq $idx) `
                           -OnClick ({ Set-SystemRail $idx }).GetNewClosure())) | Out-Null
    }
}

# Show only the selected Info block. Deliberately does no gathering.
function Apply-SysInfoFilter {
    param([int]$InfoIndex)
    for ($i = 0; $i -lt $script:sysInfoBlocks.Count; $i++) {
        $el = Find $script:sysInfoBlocks[$i].Block
        if ($el) { $el.Visibility = if ($i -eq $InfoIndex) { "Visible" } else { "Collapsed" } }
    }
}

function Set-SystemRail {
    param([int]$Index)
    if ($Index -lt 0 -or $Index -ge $script:systemRailItems.Count) { $Index = 0 }
    $script:systemRailIndex = $Index
    $item = $script:systemRailItems[$Index]

    $script:systemSubNavIndex = $item.Section
    for ($i = 0; $i -lt $script:systemSections.Count; $i++) {
        $script:systemSections[$i].Visibility = if ($i -eq $item.Section) { "Visible" } else { "Collapsed" }
    }
    if ($item.Section -eq 0) { Apply-SysInfoFilter $item.Info }

    # Nothing gathers on section entry - Battery and BIOS/UEFI load on demand via
    # their Refresh buttons, like the rest of the System tab.

    Build-SystemRail
}

# Back-compat shim: Global Search addresses System by section index.
function Set-SystemSubNav {
    param([int]$Index)
    for ($i = 0; $i -lt $script:systemRailItems.Count; $i++) {
        if ($script:systemRailItems[$i].Section -eq $Index) { Set-SystemRail $i; return }
    }
    Set-SystemRail 0
}

Set-SystemRail 0

# -- System Info Tab ----------------------------------------------------------
$sysOS         = Find "SysOS"
$sysBuild      = Find "SysBuild"
$sysComputer   = Find "SysComputer"
$sysUser       = Find "SysUser"
$sysUptime     = Find "SysUptime"
$sysExecPolicy = Find "SysExecPolicy"
$hwCPU       = Find "HwCPU"
$hwCores     = Find "HwCores"
$hwRAM       = Find "HwRAM"
$hwGPU       = Find "HwGPU"
$diskPanel   = Find "DiskPanel"
$netPanel    = Find "NetAdapterPanel"

# Rows are built with the New-Sys* helpers at the top of this file.

# ── Refresh All (background job) ──────────────────────────────────
# Gathers OS, hardware, drives and network in one job and fills every Info block.
function Populate-SysInfo {
    Set-BusyStatus "Gathering system info..."
    Start-SysInfoLoad

    Start-ScyJob `
        -Work {
            param($emit)
            $os  = Get-CimInstance Win32_OperatingSystem
            $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
            # Every adapter (laptops often have an integrated + a dedicated GPU)
            $gpu = (@(Get-CimInstance Win32_VideoController | ForEach-Object { ([string]$_.Name).Trim() } | Where-Object { $_ }) -join ", ")

            $uptime = (Get-Date) - $os.LastBootUpTime
            # Installed RAM (sum of the modules); "visible" is lower by what the
            # firmware/GPU reserves, so only fall back to it.
            $installed = (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object -Property Capacity -Sum).Sum
            $ram    = if ($installed) { [math]::Round($installed / 1GB, 1) } else { [math]::Round($os.TotalVisibleMemorySize / 1MB, 1) }
            $drives = Get-PSDrive -PSProvider FileSystem | Where-Object { $null -ne $_.Used }

            $smartMap = @{}
            try {
                $partitions = Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter }
                foreach ($p in $partitions) {
                    try {
                        $disk = $p | Get-Disk -ErrorAction Stop
                        $phys = Get-PhysicalDisk -DeviceNumber $disk.Number -ErrorAction Stop
                        $smartMap[[string]$p.DriveLetter] = $phys.HealthStatus
                    } catch { }
                }
            } catch { }

            $adapters  = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }
            $addresses = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                         Where-Object { $_.IPAddress -ne '127.0.0.1' -and $_.PrefixOrigin -ne 'WellKnown' }
            $routes    = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue
            $dnsAll    = Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue

            $netData = @(foreach ($a in $adapters) {
                $ipv4 = $addresses | Where-Object { $_.InterfaceIndex -eq $a.InterfaceIndex } | Select-Object -First 1
                if (-not $ipv4) { continue }
                [PSCustomObject]@{
                    Alias   = $a.Name
                    IP      = $ipv4.IPAddress + "/" + $ipv4.PrefixLength
                    Gateway = $(($routes | Where-Object { $_.InterfaceIndex -eq $a.InterfaceIndex } | Select-Object -First 1).NextHop)
                    DNS     = $(($dnsAll | Where-Object { $_.InterfaceIndex -eq $a.InterfaceIndex }).ServerAddresses -join ", ")
                }
            })

            $driveData = @(foreach ($d in $drives) {
                $total = $d.Used + $d.Free
                $free  = [math]::Round($d.Free / 1GB, 1)
                $tot   = [math]::Round($total / 1GB, 1)
                $pct   = if ($total -gt 0) { $d.Free / $total } else { 1 }

                $status = $smartMap[[string]$d.Name]
                $smartColor = switch ([string]$status) {
                    'Healthy'   { 'SuccessBrush' }
                    'Warning'   { 'WarningBrush' }
                    'Unhealthy' { 'DangerBrush' }
                    default     { 'MutedText' }
                }
                $smartText = if ($status) { [string]$status } else { 'Unknown' }

                [PSCustomObject]@{
                    Name          = $d.Name + ":\"
                    Label         = [string]$free + " GB free of " + [string]$tot + " GB"
                    ColorKey      = if ($pct -lt 0.10) { "DangerBrush" } elseif ($pct -lt 0.20) { "WarningBrush" } else { "FgBrush" }
                    Used          = 1 - $pct
                    SmartStatus   = $smartText
                    SmartColorKey = $smartColor
                }
            })

            return @{
                OsCaption    = $os.Caption
                OsArch       = $os.OSArchitecture
                OsBuild      = $os.BuildNumber
                OsVersion    = $os.Version
                Uptime       = $uptime
                CpuName      = $cpu.Name.Trim()
                CpuCores     = $cpu.NumberOfCores
                CpuThreads   = $cpu.NumberOfLogicalProcessors
                Ram          = $ram
                GpuName      = $gpu.Trim()
                DriveData    = $driveData
                NetData      = $netData
            }
        } `
        -OnComplete {
            param($d, $err, $ctx)
            if ($err) {
                Complete-SysInfoLoad $false
                Set-ReadyStatus
                return
            }

            # OS card
            $sysOS.Text       = $d.OsCaption + " " + $d.OsArch
            $sysBuild.Text    = $d.OsBuild + "  (" + $d.OsVersion + ")"
            $sysComputer.Text = $env:COMPUTERNAME
            $sysUser.Text     = $env:USERNAME
            $sysUptime.Text   = [string]$d.Uptime.Days + "d " + [string]$d.Uptime.Hours + "h " + [string]$d.Uptime.Minutes + "m"

            # Hardware card
            $hwCPU.Text   = $d.CpuName
            $hwCores.Text = [string]$d.CpuCores + " cores / " + [string]$d.CpuThreads + " threads"
            $hwRAM.Text   = [string]$d.Ram + " GB"
            $hwGPU.Text   = $d.GpuName

            # Drives card: one row per drive with a usage bar
            if ($d.DriveData.Count -eq 0) {
                Set-SysPanelMessage $diskPanel "No drives found."
            } else {
                $diskPanel.Children.Clear()
                foreach ($dd in $d.DriveData) { $diskPanel.Children.Add((New-SysDriveRow $dd)) | Out-Null }
                Close-SysRows $diskPanel
            }

            # Network card: adapter name, then its address rows
            if ($d.NetData.Count -eq 0) {
                Set-SysPanelMessage $netPanel "No connected network adapters found."
            } else {
                $netPanel.Children.Clear()
                foreach ($cfg in $d.NetData) {
                    $hdr = New-Object System.Windows.Controls.Border
                    $hdr.Padding = [System.Windows.Thickness]::new(14, 10, 14, 2)
                    $hdr.Tag = $cfg.Alias
                    $hdr.Child = New-SysText $cfg.Alias -Bold
                    $netPanel.Children.Add($hdr) | Out-Null
                    $gw  = if ($cfg.Gateway) { $cfg.Gateway } else { "N/A" }
                    $dns = if ($cfg.DNS) { $cfg.DNS } else { "N/A" }
                    $netPanel.Children.Add((New-SysRow "IP address" $cfg.IP -Mono)) | Out-Null
                    $netPanel.Children.Add((New-SysRow "Gateway" $gw -Mono)) | Out-Null
                    $netPanel.Children.Add((New-SysRow "DNS" $dns -Mono)) | Out-Null
                }
                Close-SysRows $netPanel
            }

            Complete-SysInfoLoad $true
            Set-ReadyStatus
        } | Out-Null
}

# Shows the persistent PS execution policy (skips the Process scope, which is whatever Scy was launched with).
# Tooltip lists all scopes for full context.
function Populate-ExecPolicy {
    try {
        $list = Get-ExecutionPolicy -List
        $persistent      = $null
        $persistentScope = $null
        foreach ($entry in $list) {
            $scopeStr = [string]$entry.Scope
            if ($scopeStr -eq 'Process') { continue }
            $polStr = [string]$entry.ExecutionPolicy
            if ($polStr -ne 'Undefined') {
                $persistent      = $polStr
                $persistentScope = $scopeStr
                break
            }
        }
        if (-not $persistent) {
            $persistent      = 'Restricted'   # implicit default when every persistent scope is Undefined
            $persistentScope = 'default'
        }
        $sysExecPolicy.Text    = "$persistent ($persistentScope)"
        $sysExecPolicy.ToolTip = ($list | ForEach-Object { '{0,-15} {1}' -f $_.Scope, $_.ExecutionPolicy }) -join "`n"
        $brushKey = switch ($persistent) {
            'Restricted'    { 'SuccessBrush' }
            'AllSigned'     { 'SuccessBrush' }
            'RemoteSigned'  { 'FgBrush' }
            'Unrestricted'  { 'WarningBrush' }
            'Bypass'        { 'DangerBrush' }
            default         { 'FgBrush' }
        }
        $sysExecPolicy.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $brushKey)
    } catch {
        $sysExecPolicy.Text = 'Error'
        $sysExecPolicy.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'DangerBrush')
    }
}

# Each Info block's header has a refresh icon next to its copy icon. They all
# force the same async re-gather (Populate-SysInfo fills every block in one job).
foreach ($__refreshBtn in @("BtnRefreshOS", "BtnRefreshHardware", "BtnRefreshDrives", "BtnRefreshNetwork")) {
    $__b = Find $__refreshBtn
    if ($__b) { $__b.Add_Click({ Populate-SysInfo; Populate-ExecPolicy }) }
}

# ── "Not loaded yet" state ───────────────────────────────────────
# Info only gathers when asked. Until the first load, each card shows an empty
# state (Load as the page's primary button + one sentence) in place of its rows.
$script:sysInfoNotLoadedText = "Nothing loaded yet. Load reads this from Windows and changes nothing."
$script:sysInfoHints = @()
foreach ($__blk in $script:sysInfoBlocks) {
    $__hint = New-Object System.Windows.Controls.DockPanel
    $__hint.Tag = "SysInfoNotLoaded"
    $__hint.Margin = [System.Windows.Thickness]::new(14, 14, 14, 14)
    $__load = New-Object System.Windows.Controls.Button
    $__load.Content = "Load"
    $__load.Style = $window.Resources["ActionButton"]
    $__load.MinWidth = 72
    $__load.Add_Click({ Populate-SysInfo; Populate-ExecPolicy })
    [System.Windows.Controls.DockPanel]::SetDock($__load, "Left")
    $__text = New-SysText $script:sysInfoNotLoadedText "MutedText" -Wrap
    $__text.Margin = [System.Windows.Thickness]::new(14, 0, 0, 0)
    $__hint.Children.Add($__load) | Out-Null
    $__hint.Children.Add($__text) | Out-Null
    (Find $__blk.Body).Children.Insert(0, $__hint)
    $script:sysInfoHints += @{ Text = $__text; Button = $__load }
}

# Loaded: show the rows and the refresh/copy icons, hide the empty state. Not
# loaded: the reverse. $Message replaces the empty-state text (loading, failure).
function Set-SysInfoLoaded {
    param([bool]$Loaded, [string]$Message = $script:sysInfoNotLoadedText, [bool]$Busy = $false, [string]$Brush = "MutedText")
    foreach ($blk in $script:sysInfoBlocks) {
        $body = Find $blk.Body
        foreach ($child in $body.Children) {
            $isHint = ($child.Tag -eq "SysInfoNotLoaded")
            $child.Visibility = if ($isHint -ne $Loaded) { "Visible" } else { "Collapsed" }
        }
        (Find $blk.Icons).Visibility = if ($Loaded) { "Visible" } else { "Collapsed" }
    }
    foreach ($h in $script:sysInfoHints) {
        Set-SysText $h.Text $Message $Brush
        $h.Button.IsEnabled = -not $Busy
    }
    $script:sysInfoLoaded = $Loaded
}
Set-SysInfoLoaded $false

# Called by Populate-SysInfo. A refresh after the first load keeps showing the
# old values while it runs; only the very first load shows "Loading...".
function Start-SysInfoLoad {
    if (-not $script:sysInfoLoaded) { Set-SysInfoLoaded $false "Loading..." $true }
}
function Complete-SysInfoLoad {
    param([bool]$Ok)
    if ($Ok) { Set-SysInfoLoaded $true }
    elseif (-not $script:sysInfoLoaded) { Set-SysInfoLoaded $false "Couldn't load system info. Try Load again." -Brush "DangerBrush" }
}

# ── Copy-all buttons (OS, Hardware, Drives, Network) ─────────────
function Invoke-CopyAllFlash {
    param([System.Windows.Controls.Button]$Button, [string]$Text)
    [System.Windows.Clipboard]::SetText($Text)
    # Briefly show a checkmark, then put back what the button showed. The copy
    # buttons use the Segoe MDL2 icon font, which has its own checkmark glyph.
    $check = if ($Button.FontFamily.Source -eq "Segoe MDL2 Assets") { [string][char]0xE73E } else { [string][char]0x2713 }
    if ([string]$Button.Content -eq $check) { return }   # already flashing
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(1.5)
    $t.Tag = @{ Button = $Button; Content = $Button.Content }
    $Button.Content = $check
    $t.Add_Tick({
        $args[0].Tag.Button.Content = $args[0].Tag.Content
        $args[0].Stop()
    })
    $t.Start()
}

(Find "BtnCopyOS").Add_Click({
    $lines = @(
        "OS: "        + (Find "SysOS").Text
        "Build: "     + (Find "SysBuild").Text
        "Computer: "  + (Find "SysComputer").Text
        "User: "      + (Find "SysUser").Text
        "Uptime: "    + (Find "SysUptime").Text
        "PS policy: " + (Find "SysExecPolicy").Text
    )
    Invoke-CopyAllFlash -Button $this -Text ($lines -join "`n")
})

(Find "BtnCopyHardware").Add_Click({
    $lines = @(
        "CPU: "   + (Find "HwCPU").Text
        "Cores: " + (Find "HwCores").Text
        "RAM: "   + (Find "HwRAM").Text
        "GPU: "   + (Find "HwGPU").Text
    )
    Invoke-CopyAllFlash -Button $this -Text ($lines -join "`n")
})

# Drive and adapter rows carry their copy text in Tag (see New-SysDriveRow / New-SysRow)
function Get-SysPanelCopyText {
    param($Panel, [string]$Empty)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($child in $Panel.Children) {
        if ($child.Tag -is [string] -and $child.Tag) { $lines.Add($child.Tag) }
    }
    if ($lines.Count -eq 0) { $lines.Add($Empty) }
    return ($lines -join "`n")
}

(Find "BtnCopyDrives").Add_Click({
    Invoke-CopyAllFlash -Button $this -Text (Get-SysPanelCopyText (Find "DiskPanel") "(no drive info loaded)")
})

(Find "BtnCopyNetwork").Add_Click({
    Invoke-CopyAllFlash -Button $this -Text (Get-SysPanelCopyText (Find "NetAdapterPanel") "(no network info loaded)")
})
