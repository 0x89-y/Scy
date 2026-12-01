# -- Active Directory Tab -------------------------------------------------------

# -- Banner --------------------------------------------------------------------
$adStatusBanner     = Find "AdStatusBanner"
$adStatusBannerText = Find "AdStatusBannerText"
$btnAdInstallRsat   = Find "BtnAdInstallRsat"
$btnAdRecheck       = Find "BtnAdRecheck"

# -- Rail navigation (replaces the old sub-nav pills) --------------------------
$adSectionUsers     = Find "AdSection_Users"
$adSectionGroups    = Find "AdSection_Groups"
$adSectionComputers = Find "AdSection_Computers"
$adSectionOUs       = Find "AdSection_OUs"
$adSectionDomain    = Find "AdSection_Domain"

$script:adSections  = @($adSectionUsers, $adSectionGroups, $adSectionComputers, $adSectionOUs, $adSectionDomain)
$script:adNavLabels = @("Users", "Groups", "Computers", "OUs", "Domain")

function Set-AdSubNav {
    param([int]$Index)
    if ($Index -lt 0 -or $Index -ge $script:adSections.Count) { $Index = 0 }
    $script:adSubNavIndex = $Index
    for ($i = 0; $i -lt $script:adSections.Count; $i++) {
        $script:adSections[$i].Visibility = if ($i -eq $Index) { "Visible" } else { "Collapsed" }
    }
    Build-Rail -Panel (Find "AdRail") -Labels $script:adNavLabels `
               -ActiveIndex $Index -OnSelect { param($i) Set-AdSubNav $i }
}

Set-AdSubNav 0

# -- Action controls -----------------------------------------------------------
$adUserSearchBox          = Find "AdUserSearchBox"
$adUserSearchPlaceholder  = Find "AdUserSearchPlaceholder"
$adUserPanel              = Find "AdUserPanel"
$btnAdUserLookup          = Find "BtnAdUserLookup"

$adGroupSearchBox         = Find "AdGroupSearchBox"
$adGroupSearchPlaceholder = Find "AdGroupSearchPlaceholder"
$adGroupPanel             = Find "AdGroupPanel"
$btnAdGroupLookup         = Find "BtnAdGroupLookup"
$btnAdGroupListMembers    = Find "BtnAdGroupListMembers"

$adComputerSearchBox         = Find "AdComputerSearchBox"
$adComputerSearchPlaceholder = Find "AdComputerSearchPlaceholder"
$adComputerPanel             = Find "AdComputerPanel"
$btnAdComputerLookup         = Find "BtnAdComputerLookup"

$adOuPanel       = Find "AdOuPanel"
$btnAdOuRefresh  = Find "BtnAdOuRefresh"

$adDomainPanel   = Find "AdDomainPanel"
$adShellOutput   = Find "AdShellOutput"
$btnAdDomainLoad = Find "BtnAdDomainLoad"

# Status line next to each page's primary button
$adUserStatus     = Find "AdUserStatus"
$adGroupStatus    = Find "AdGroupStatus"
$adComputerStatus = Find "AdComputerStatus"
$adOuStatus       = Find "AdOuStatus"
$adDomainStatus   = Find "AdDomainStatus"
$btnAdDomainInfo = Find "BtnAdDomainInfo"
$btnAdForestInfo = Find "BtnAdForestInfo"
$btnAdDcList     = Find "BtnAdDcList"
$btnAdFsmo       = Find "BtnAdFsmo"
$btnAdWhoami     = Find "BtnAdWhoami"

# Buttons that need the AD module + reachable DC. whoami stays enabled
# because it doesn't depend on the AD PowerShell module.
$script:adGatedButtons = @(
    $btnAdUserLookup,
    $btnAdGroupLookup, $btnAdGroupListMembers,
    $btnAdComputerLookup,
    $btnAdOuRefresh,
    $btnAdDomainInfo, $btnAdForestInfo, $btnAdDcList, $btnAdFsmo
)

# -- Placeholder behaviour -----------------------------------------------------
foreach ($pair in @(
    @{ Box = $adUserSearchBox;     Placeholder = $adUserSearchPlaceholder },
    @{ Box = $adGroupSearchBox;    Placeholder = $adGroupSearchPlaceholder },
    @{ Box = $adComputerSearchBox; Placeholder = $adComputerSearchPlaceholder }
)) {
    $box = $pair.Box
    $ph  = $pair.Placeholder
    $box.Tag = $ph
    $box.Add_GotFocus({ param($s,$e) $s.Tag.Visibility = "Collapsed" })
    $box.Add_LostFocus({
        param($s, $e)
        if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Tag.Visibility = "Visible" }
    })
    $box.Add_TextChanged({
        param($s, $e)
        $s.Tag.Visibility = if ([string]::IsNullOrWhiteSpace($s.Text)) { "Visible" } else { "Collapsed" }
    })
}

# -- Environment detection -----------------------------------------------------
# Probes the module / domain in a background job (module discovery plus a domain
# query can stall for seconds, e.g. off VPN) and refreshes the banner when done.
$script:adCheckRunning = $false
function Test-AdEnvironment {
    if ($script:adCheckRunning) { return }
    $script:adCheckRunning = $true
    $script:adModuleAvailable = $false
    $script:adDomainReachable = $false
    Update-AdBannerState -Checking

    Start-ScyJob `
        -Work {
            param($emit)
            $r = @{ ModuleAvailable = $false; DomainJoined = $false; DomainName = $null; DomainReachable = $false }
            try {
                $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
                $r.DomainJoined = [bool]$cs.PartOfDomain
                if ($r.DomainJoined) { $r.DomainName = $cs.Domain }
            } catch {}

            if (Get-Module -ListAvailable -Name ActiveDirectory -ErrorAction SilentlyContinue) {
                $r.ModuleAvailable = $true
                if ($r.DomainJoined) {
                    try {
                        Import-Module ActiveDirectory -ErrorAction Stop -WarningAction SilentlyContinue
                        Get-ADDomain -ErrorAction Stop | Out-Null
                        $r.DomainReachable = $true
                    } catch {}
                }
            }
            return $r
        } `
        -OnComplete {
            param($r, $err, $ctx)
            $script:adCheckRunning = $false
            if (-not $err -and $r) {
                $script:adModuleAvailable = $r.ModuleAvailable
                $script:adIsDomainJoined  = $r.DomainJoined
                $script:adDomainName      = $r.DomainName
                $script:adDomainReachable = $r.DomainReachable
            }
            Update-AdBannerState
        } | Out-Null
}

function Update-AdBannerState {
    param([switch]$Checking)
    if ($Checking) {
        foreach ($b in $script:adGatedButtons) { $b.IsEnabled = $false }
        $adStatusBannerText.Text     = "Checking the Active Directory environment..."
        $btnAdInstallRsat.Visibility = "Collapsed"
        $adStatusBanner.Visibility   = "Visible"
        return
    }
    $ready = $script:adModuleAvailable -and $script:adDomainReachable

    foreach ($b in $script:adGatedButtons) {
        $b.IsEnabled = $ready -and -not $script:adQueryRunning
    }

    if ($ready) {
        $adStatusBanner.Visibility = "Collapsed"
        return
    }

    if (-not $script:adModuleAvailable) {
        $adStatusBannerText.Text = "Active Directory PowerShell module not installed. Install RSAT to enable user, group, computer and OU lookups. whoami still works."
        $btnAdInstallRsat.Visibility = "Visible"
    } elseif (-not $script:adIsDomainJoined) {
        $adStatusBannerText.Text = "This computer is not joined to a domain. AD-module lookups need a reachable domain controller. whoami still works."
        $btnAdInstallRsat.Visibility = "Collapsed"
    } else {
        $adStatusBannerText.Text = "Could not reach a domain controller. Check connectivity, VPN, or credentials and click Recheck."
        $btnAdInstallRsat.Visibility = "Collapsed"
    }
    $adStatusBanner.Visibility = "Visible"
}

# Deferred to first Active Directory-tab visit (Invoke-ScyTabInit in Scy.ps1);
# the environment probe can query the domain and is slow.
# Test-AdEnvironment

# -- Job helpers ---------------------------------------------------------------
# One query at a time: the query buttons are disabled while one runs (Enter in
# the search boxes checks IsEnabled too).
$script:adQueryRunning = $false
function Set-AdQueryRunning {
    param([bool]$On)
    $script:adQueryRunning = $On
    $ready = $script:adModuleAvailable -and $script:adDomainReachable -and -not $script:adCheckRunning
    foreach ($b in $script:adGatedButtons) { $b.IsEnabled = $ready -and -not $On }
    $btnAdDomainLoad.IsEnabled = -not $On
}

# -- Result views ----------------------------------------------------------------
# Query output arrives as tagged lines (##SECTION, ##KV, ...) and is drawn as
# label/value Cards; ##OU lines become rows of the OU table.
function Set-AdStatus {
    param($TextBlock, [string]$Text, [string]$Brush = "MutedText")
    $TextBlock.Text = $Text
    $TextBlock.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
}

function New-AdText {
    param([string]$Text, [string]$Brush = "FgBrush", [double]$Size = 12, [switch]$Mono, [switch]$Bold)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text
    $tb.FontSize = $Size
    $tb.TextWrapping = "Wrap"
    $tb.VerticalAlignment = "Center"
    if ($Bold) { $tb.FontWeight = "SemiBold" }
    if ($Mono) { $tb.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, "MonoFont") }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    return $tb
}

function New-AdPill {
    param([string]$Text, [string]$Brush)
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $b.Padding = [System.Windows.Thickness]::new(7, 1, 7, 1)
    $b.Margin  = [System.Windows.Thickness]::new(6, 0, 0, 0)
    $b.VerticalAlignment = "Center"
    $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $b.Child = New-AdText $Text $Brush -Size 11 -Bold
    return $b
}

# New Card in $Ctx.Panel (title optional); later rows and pills go into it
function Add-AdCard {
    param($Ctx, [string]$Title)
    $card = New-Object System.Windows.Controls.Border
    $card.Style  = $window.Resources["Card"]
    $card.Margin = [System.Windows.Thickness]::new(0, 0, 0, 12)
    $stack = New-Object System.Windows.Controls.StackPanel
    $Ctx.Pills = $null
    if ($Title) {
        $hdr = New-Object System.Windows.Controls.Border
        $hdr.Style = $window.Resources["CardHeader"]
        $dock = New-Object System.Windows.Controls.DockPanel
        $pills = New-Object System.Windows.Controls.StackPanel
        $pills.Orientation = "Horizontal"
        [System.Windows.Controls.DockPanel]::SetDock($pills, "Right")
        $dock.Children.Add($pills) | Out-Null
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text  = $Title
        $t.Style = $window.Resources["CardTitle"]
        $t.TextTrimming = "CharacterEllipsis"
        $dock.Children.Add($t) | Out-Null
        $hdr.Child = $dock
        $stack.Children.Add($hdr) | Out-Null
        $Ctx.Pills = $pills
    }
    $card.Child = $stack
    $Ctx.Panel.Children.Add($card) | Out-Null
    $Ctx.Cur = $stack
}

# Values that are IDs, addresses or paths are shown in the mono font
$script:adMonoLabels = @("SAM", "UPN", "DN", "DNS", "IPv4", "IP", "Hostname", "Domain SID", "Distinguished name", "PDC emulator",
                         "RID master", "Infrastructure master", "Schema master", "Naming master", "Domain naming master")

function New-AdKvRow {
    param([string]$Label, [string]$Value, [string]$Brush = "FgBrush")
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(14, 7, 14, 7)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $g = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::new(170)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $l = New-AdText $Label "MutedText"
    $v = if ([string]::IsNullOrWhiteSpace($Value)) { New-AdText ([string][char]0x2014) "MutedText" }
         else { New-AdText $Value $Brush -Mono:($script:adMonoLabels -contains $Label) }
    $v.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0)
    [System.Windows.Controls.Grid]::SetColumn($v, 1)
    $g.Children.Add($l) | Out-Null
    $g.Children.Add($v) | Out-Null
    $b.Child = $g
    return $b
}

# One OU table row, indented by depth
function New-AdOuRow {
    param([int]$Depth, [string]$Name, [string]$Description, [string]$Dn)
    $b = New-Object System.Windows.Controls.Border
    $b.Padding = [System.Windows.Thickness]::new(12 + 16 * $Depth, 7, 12, 7)
    $b.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $s = New-Object System.Windows.Controls.StackPanel
    $top = New-Object System.Windows.Controls.TextBlock
    $top.FontSize = 12
    $top.TextWrapping = "Wrap"
    $top.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "FgBrush")
    $top.Inlines.Add([System.Windows.Documents.Run]::new($Name)) | Out-Null
    if ($Description) {
        $r = [System.Windows.Documents.Run]::new("   $Description")
        $r.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, "MutedText")
        $top.Inlines.Add($r) | Out-Null
    }
    $s.Children.Add($top) | Out-Null
    $dnText = New-AdText $Dn "MutedText" -Size 11 -Mono
    $dnText.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
    $s.Children.Add($dnText) | Out-Null
    $b.Child = $s
    return $b
}

# All AD-cmdlet work runs in a worker runspace via Start-ScyJob. The runspace
# does not inherit modules, so each Work block re-imports ActiveDirectory.
function Invoke-AdJob {
    # Lines the action emits:
    #   ##SECTION|title          new card with that title     ##DIV            next rows start a new card
    #   ##KV|label|value         label/value row              ##KVA|label|value|brush   same, coloured
    #   ##SUB|text               small heading inside a card  ##PILL|text|brush         status pill in the card header
    #   ##STATUS|text[|brush]    status line by the button    ##OU|depth|name|desc|dn   OU table row
    param(
        [string]$Action,
        [hashtable]$Vars = @{},
        [System.Windows.Controls.Panel]$OutputPanel,
        [System.Windows.Controls.TextBlock]$StatusText,
        [string]$Banner
    )

    $OutputPanel.Children.Clear()
    Set-AdStatus $StatusText $Banner

    $vars2 = @{} + $Vars
    $vars2['__adAction'] = $Action
    Set-AdQueryRunning $true

    Start-ScyJob `
        -Variables $vars2 `
        -Context @{ Panel = $OutputPanel; Status = $StatusText; StatusSet = $false; Cur = $null; Pills = $null } `
        -Work {
            param($emit)
            try {
                Import-Module ActiveDirectory -ErrorAction Stop -WarningAction SilentlyContinue | Out-Null
            } catch {
                & $emit "##STATUS|Couldn't load the ActiveDirectory module: $($_.Exception.Message)|DangerBrush"
                return
            }
            try {
                $sb  = [scriptblock]::Create($__adAction)
                $out = & $sb $emit 2>&1 | Out-String
                if ($out.Trim()) { & $emit ("##LINE|" + $out.TrimEnd()) }
            } catch {
                & $emit ("##STATUS|" + $_.Exception.Message + "|DangerBrush")
            }
        } `
        -OnLine {
            param($line, $ctx)
            # No pipelines in here: they are slow in job callbacks
            $tag = if ($line.StartsWith('##')) { $line.Substring(2).Split('|')[0] } else { '' }
            $rest = if ($line.Contains('|')) { $line.Substring($line.IndexOf('|') + 1) } else { '' }
            switch ($tag) {
                'CLEAR'   { $ctx.Panel.Children.Clear(); $ctx.Cur = $null; return }
                'DIV'     { $ctx.Cur = $null; return }
                'SECTION' { Add-AdCard $ctx $rest; return }
                'STATUS'  {
                    $p = $rest.Split('|')
                    Set-AdStatus $ctx.Status $p[0] $(if ($p.Count -ge 2 -and $p[1]) { $p[1] } else { "MutedText" })
                    $ctx.StatusSet = $true
                    return
                }
                'PILL'    {
                    $p = $rest.Split('|')
                    if ($ctx.Pills) { $ctx.Pills.Children.Add((New-AdPill $p[0] $p[1])) | Out-Null }
                    return
                }
                'OU'      {
                    $p = $rest.Split('|')
                    $ctx.Panel.Children.Add((New-AdOuRow ([int]$p[0]) $p[1] $p[2] $p[3])) | Out-Null
                    return
                }
            }
            if (-not $ctx.Cur) { Add-AdCard $ctx $null }
            switch ($tag) {
                'KV'  {
                    $p = $rest.Split([char[]]'|', 2)
                    $ctx.Cur.Children.Add((New-AdKvRow $p[0] $(if ($p.Count -ge 2) { $p[1] } else { '' }))) | Out-Null
                }
                'KVA' {
                    $p = $rest.Split([char[]]'|', 3)
                    $brush = if ($p.Count -ge 3 -and $p[2]) { $p[2] } else { 'FgBrush' }
                    $ctx.Cur.Children.Add((New-AdKvRow $p[0] $(if ($p.Count -ge 2) { $p[1] } else { '' }) $brush)) | Out-Null
                }
                'SUB' {
                    $t = New-AdText $rest.ToUpperInvariant() "MutedText" -Size 11
                    $t.Margin = [System.Windows.Thickness]::new(14, 12, 14, 4)
                    $ctx.Cur.Children.Add($t) | Out-Null
                }
                default {
                    $text = if ($tag -eq 'LINE') { $rest } else { $line }
                    $t = New-AdText $text -Size 11 -Mono
                    $t.Margin = [System.Windows.Thickness]::new(14, 8, 14, 8)
                    $ctx.Cur.Children.Add($t) | Out-Null
                }
            }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            Set-AdQueryRunning $false
            if ($err) { Set-AdStatus $ctx.Status "Failed: $err" "DangerBrush" }
            elseif (-not $ctx.StatusSet) { Set-AdStatus $ctx.Status "" }
        } | Out-Null
}

function Show-DomainOutput {
    param([ValidateSet('Cards','Shell')][string]$Mode)
    if ($Mode -eq 'Cards') {
        $adShellOutput.Visibility = 'Collapsed'
        $adDomainPanel.Visibility = 'Visible'
    } else {
        $adDomainPanel.Visibility = 'Collapsed'
        $adShellOutput.Visibility = 'Visible'
    }
}

function Invoke-AdShellJob {
    param(
        [string]$Exe,
        [string]$ArgString,
        [System.Windows.Controls.TextBox]$OutputBox,
        [string]$Banner
    )

    Write-Output-Box $OutputBox $Banner -Clear
    Write-Output-Box $OutputBox ('-' * 60)

    Start-ScyJob `
        -Variables @{ exe = $Exe; argStr = $ArgString } `
        -Context   @{ Box = $OutputBox } `
        -Work {
            param($emit)
            $psi = [System.Diagnostics.ProcessStartInfo]::new()
            $psi.FileName               = $exe
            $psi.Arguments              = $argStr
            $psi.UseShellExecute        = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError  = $true
            $psi.CreateNoWindow         = $true
            $p = [System.Diagnostics.Process]::new()
            $p.StartInfo = $psi
            try {
                $p.Start() | Out-Null
            } catch {
                & $emit "Failed to start ${exe}: $($_.Exception.Message)"
                return
            }
            while (-not $p.StandardOutput.EndOfStream) {
                & $emit $p.StandardOutput.ReadLine()
            }
            $errOut = $p.StandardError.ReadToEnd()
            if ($errOut) { & $emit $errOut.TrimEnd() }
            $p.WaitForExit()
        } `
        -OnLine {
            param($line, $ctx)
            $ctx.Box.AppendText("$line`r`n")
            $ctx.Box.ScrollToEnd()
        } | Out-Null
}

# -- Banner buttons ------------------------------------------------------------
$btnAdRecheck.Add_Click({
    Test-AdEnvironment
})

$btnAdInstallRsat.Add_Click({
    $confirm = Show-ThemedDialog `
        "Install the RSAT Active Directory tools? This downloads from Windows Update and may take several minutes. Requires administrator rights." `
        "Install RSAT" "YesNo" "Information"
    if ($confirm -ne "Yes") { return }

    $adStatusBannerText.Text     = "Installing RSAT Active Directory tools. This can take several minutes..."
    $btnAdInstallRsat.IsEnabled  = $false
    $btnAdRecheck.IsEnabled      = $false

    Start-ScyJob `
        -Context @{ Banner = $adStatusBannerText; Install = $btnAdInstallRsat; Recheck = $btnAdRecheck } `
        -Work {
            param($emit)
            try {
                $caps = Get-WindowsCapability -Online -Name "Rsat.ActiveDirectory.DS-LDS.Tools*" -ErrorAction Stop
                foreach ($c in $caps) {
                    if ($c.State -ne "Installed") {
                        & $emit "Installing $($c.Name)..."
                        Add-WindowsCapability -Online -Name $c.Name -ErrorAction Stop | Out-Null
                    } else {
                        & $emit "$($c.Name) already installed."
                    }
                }
                & $emit "Done."
                return "OK"
            } catch {
                & $emit "Error: $($_.Exception.Message)"
                throw
            }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $ctx.Install.IsEnabled = $true
            $ctx.Recheck.IsEnabled = $true
            Test-AdEnvironment
            if ($err) {
                Show-ThemedDialog "RSAT install failed: $err`r`n`r`nMake sure Scy is running as administrator." "Install RSAT" "OK" "Error"
            } else {
                Show-ThemedDialog "RSAT install finished." "Install RSAT" "OK" "Information"
            }
        } | Out-Null
})

# -- Users ---------------------------------------------------------------------
$adUserSearchBox.Add_KeyDown({
    param($s, $e)
    # RaiseEvent fires even on a disabled button
    if ($e.Key -eq [System.Windows.Input.Key]::Return -and $btnAdUserLookup.IsEnabled) { $btnAdUserLookup.RaiseEvent(
        [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)) }
})

$btnAdUserLookup.Add_Click({
    $q = $adUserSearchBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($q)) {
        Set-AdStatus $adUserStatus "Enter a logon name, UPN or display name first." "WarningBrush"
        return
    }
    $action = @'
param($emit)
$q  = $userQuery
$qe = $q.Replace("'", "''")
$filter = "SamAccountName -eq '$qe' -or UserPrincipalName -eq '$qe' -or Name -like '*$qe*'"
$users = Get-ADUser -Filter $filter -ResultSetSize 50 -Properties LockedOut,LastLogonDate,Enabled,AccountExpirationDate,Description,Title,EmailAddress,PasswordLastSet,PasswordNeverExpires,Department,MemberOf -ErrorAction Stop
if (-not $users) {
    & $emit "##STATUS|No users match '$q'."
    return
}
# Capped so a broad "*name*" match on a large domain stays fast
$n = @($users).Count
if ($n -ge 50) { & $emit "##STATUS|Showing the first 50 matches. Refine the search to narrow it down.|WarningBrush" }
else           { & $emit ("##STATUS|" + $(if ($n -eq 1) { "1 user found." } else { "$n users found." })) }
foreach ($u in $users) {
    & $emit ("##SECTION|" + $u.Name)
    if ($u.Enabled) { & $emit "##PILL|Enabled|SuccessBrush" } else { & $emit "##PILL|Disabled|DangerBrush" }
    if ($u.LockedOut) { & $emit "##PILL|Locked out|WarningBrush" }
    & $emit ("##KV|SAM|" + $u.SamAccountName)
    & $emit ("##KV|UPN|" + $u.UserPrincipalName)
    & $emit ("##KV|Last logon|" + $u.LastLogonDate)
    & $emit ("##KV|Password set|" + $u.PasswordLastSet)
    & $emit ("##KV|Pwd never expires|" + $u.PasswordNeverExpires)
    & $emit ("##KV|Account expires|" + $u.AccountExpirationDate)
    & $emit ("##KV|Title|" + $u.Title)
    & $emit ("##KV|Department|" + $u.Department)
    & $emit ("##KV|Email|" + $u.EmailAddress)
    & $emit ("##KV|Description|" + $u.Description)
    & $emit ("##KV|DN|" + $u.DistinguishedName)
    if ($u.MemberOf) {
        & $emit "##SUB|Member of"
        foreach ($g in ($u.MemberOf | Sort-Object)) {
            & $emit ("##KV|" + ($g -replace '^CN=((?:\\,|[^,])+),.*$', '$1') + "|" + $g)
        }
    }
}
'@
    Invoke-AdJob -Action $action -Vars @{ userQuery = $q } -OutputPanel $adUserPanel -StatusText $adUserStatus -Banner "Looking up users matching '$q'..."
})

# -- Groups --------------------------------------------------------------------
$adGroupSearchBox.Add_KeyDown({
    param($s, $e)
    # RaiseEvent fires even on a disabled button
    if ($e.Key -eq [System.Windows.Input.Key]::Return -and $btnAdGroupLookup.IsEnabled) { $btnAdGroupLookup.RaiseEvent(
        [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)) }
})

$btnAdGroupLookup.Add_Click({
    $q = $adGroupSearchBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($q)) {
        Set-AdStatus $adGroupStatus "Enter a group name first." "WarningBrush"
        return
    }
    $action = @'
param($emit)
$q  = $groupQuery
$qe = $q.Replace("'", "''")
$filter = "Name -eq '$qe' -or SamAccountName -eq '$qe' -or Name -like '*$qe*'"
$groups = Get-ADGroup -Filter $filter -ResultSetSize 50 -Properties Description,GroupScope,GroupCategory,ManagedBy,Members -ErrorAction Stop
if (-not $groups) {
    & $emit "##STATUS|No groups match '$q'."
    return
}
# Capped so a broad "*name*" match on a large domain stays fast
$n = @($groups).Count
if ($n -ge 50) { & $emit "##STATUS|Showing the first 50 matches. Refine the search to narrow it down.|WarningBrush" }
else           { & $emit ("##STATUS|" + $(if ($n -eq 1) { "1 group found." } else { "$n groups found." })) }
foreach ($g in $groups) {
    & $emit ("##SECTION|" + $g.Name)
    & $emit ("##KV|SAM|" + $g.SamAccountName)
    & $emit ("##KV|Scope|" + $g.GroupScope)
    & $emit ("##KV|Category|" + $g.GroupCategory)
    & $emit ("##KV|Description|" + $g.Description)
    & $emit ("##KV|Managed by|" + $g.ManagedBy)
    & $emit ("##KV|Members|" + (@($g.Members).Count))
    & $emit ("##KV|DN|" + $g.DistinguishedName)
}
'@
    Invoke-AdJob -Action $action -Vars @{ groupQuery = $q } -OutputPanel $adGroupPanel -StatusText $adGroupStatus -Banner "Looking up groups matching '$q'..."
})

$btnAdGroupListMembers.Add_Click({
    $q = $adGroupSearchBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($q)) {
        Set-AdStatus $adGroupStatus "Enter a group name first." "WarningBrush"
        return
    }
    $action = @'
param($emit)
$q  = $groupQuery
$qe = $q.Replace("'", "''")
$g  = Get-ADGroup -Filter "Name -eq '$qe' -or SamAccountName -eq '$qe'" -ErrorAction Stop | Select-Object -First 1
if (-not $g) { & $emit ("##STATUS|Group '$q' not found.|WarningBrush"); return }
$members = Get-ADGroupMember -Identity $g.SamAccountName -Recursive -ErrorAction Stop |
           Sort-Object objectClass, SamAccountName
if (-not $members) { & $emit ("##STATUS|" + $g.Name + " has no members."); return }
$n = @($members).Count
& $emit ("##STATUS|" + $g.Name + ": " + $(if ($n -eq 1) { "1 member" } else { "$n members" }) + ", including nested groups.")
& $emit ("##SECTION|Members of " + $g.Name)
foreach ($m in $members) {
    & $emit ("##KV|" + $m.SamAccountName + "|" + $m.Name + " (" + $m.objectClass + ")")
}
'@
    Invoke-AdJob -Action $action -Vars @{ groupQuery = $q } -OutputPanel $adGroupPanel -StatusText $adGroupStatus -Banner "Listing members of '$q'..."
})

# -- Computers -----------------------------------------------------------------
$adComputerSearchBox.Add_KeyDown({
    param($s, $e)
    # RaiseEvent fires even on a disabled button
    if ($e.Key -eq [System.Windows.Input.Key]::Return -and $btnAdComputerLookup.IsEnabled) { $btnAdComputerLookup.RaiseEvent(
        [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)) }
})

$btnAdComputerLookup.Add_Click({
    $q = $adComputerSearchBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($q)) {
        Set-AdStatus $adComputerStatus "Enter a computer name first." "WarningBrush"
        return
    }
    $action = @'
param($emit)
$q  = $computerQuery
$qe = $q.Replace("'", "''")
$filter = "Name -eq '$qe' -or DNSHostName -eq '$qe' -or Name -like '*$qe*'"
$comps = Get-ADComputer -Filter $filter -ResultSetSize 50 -Properties OperatingSystem,OperatingSystemVersion,LastLogonDate,Enabled,Description,IPv4Address,DNSHostName -ErrorAction Stop
if (-not $comps) {
    & $emit "##STATUS|No computers match '$q'."
    return
}
# Capped so a broad "*name*" match on a large domain stays fast
$n = @($comps).Count
if ($n -ge 50) { & $emit "##STATUS|Showing the first 50 matches. Refine the search to narrow it down.|WarningBrush" }
else           { & $emit ("##STATUS|" + $(if ($n -eq 1) { "1 computer found." } else { "$n computers found." })) }
foreach ($c in $comps) {
    & $emit ("##SECTION|" + $c.Name)
    if ($c.Enabled) { & $emit "##PILL|Enabled|SuccessBrush" } else { & $emit "##PILL|Disabled|DangerBrush" }
    & $emit ("##KV|DNS|" + $c.DNSHostName)
    & $emit ("##KV|IPv4|" + $c.IPv4Address)
    & $emit ("##KV|OS|" + $c.OperatingSystem)
    & $emit ("##KV|OS version|" + $c.OperatingSystemVersion)
    & $emit ("##KV|Last logon|" + $c.LastLogonDate)
    & $emit ("##KV|Description|" + $c.Description)
    & $emit ("##KV|DN|" + $c.DistinguishedName)
}
'@
    Invoke-AdJob -Action $action -Vars @{ computerQuery = $q } -OutputPanel $adComputerPanel -StatusText $adComputerStatus -Banner "Looking up computers matching '$q'..."
})

# -- OUs -----------------------------------------------------------------------
$btnAdOuRefresh.Add_Click({
    $action = @'
param($emit)
# Sorted by the DN read from the domain down, so each OU follows its parent
$ous = Get-ADOrganizationalUnit -Filter * -Properties Description -ErrorAction Stop |
       Sort-Object @{Expression={ $p = $_.DistinguishedName -split ',(?=OU=|DC=)'; [array]::Reverse($p); $p -join ',' }}
if (-not $ous) { & $emit "##STATUS|No organizational units found."; return }
$n = @($ous).Count
& $emit ("##STATUS|" + $(if ($n -eq 1) { "1 organizational unit." } else { "$n organizational units." }))
foreach ($o in $ous) {
    $depth = ([regex]::Matches($o.DistinguishedName, ',OU=')).Count
    # "|" separates the fields of the line
    & $emit ("##OU|$depth|" + ([string]$o.Name -replace '\|', '/') + "|" + ([string]$o.Description -replace '\|', '/') + "|" + ([string]$o.DistinguishedName -replace '\|', '/'))
}
'@
    Invoke-AdJob -Action $action -OutputPanel $adOuPanel -StatusText $adOuStatus -Banner "Loading organizational units..."
})

# -- Domain --------------------------------------------------------------------
$btnAdDomainInfo.Add_Click({
    Show-DomainOutput -Mode Cards
    $action = @'
param($emit)
$d = Get-ADDomain -ErrorAction Stop
& $emit "##SECTION|Domain"
& $emit ("##KV|DNS root|" + $d.DNSRoot)
& $emit ("##KV|NetBIOS name|" + $d.NetBIOSName)
& $emit ("##KV|Domain mode|" + $d.DomainMode)
& $emit ("##KV|PDC emulator|" + $d.PDCEmulator)
& $emit ("##KV|RID master|" + $d.RIDMaster)
& $emit ("##KV|Infrastructure master|" + $d.InfrastructureMaster)
& $emit ("##KV|Forest|" + $d.Forest)
& $emit ("##KV|Domain SID|" + $d.DomainSID)
& $emit ("##KV|Distinguished name|" + $d.DistinguishedName)
& $emit "##SECTION|Domain controllers"
foreach ($dc in (Get-ADDomainController -Filter * -ErrorAction Stop | Sort-Object Name)) {
    & $emit ("##KV|" + $dc.Name + "|" + $dc.Site)
}
'@
    Invoke-AdJob -Action $action -OutputPanel $adDomainPanel -StatusText $adDomainStatus -Banner "Loading the domain..."
})

$btnAdForestInfo.Add_Click({
    Show-DomainOutput -Mode Cards
    $action = @'
param($emit)
$f = Get-ADForest -ErrorAction Stop
& $emit "##SECTION|Forest"
& $emit ("##KV|Name|" + $f.Name)
& $emit ("##KV|Forest mode|" + $f.ForestMode)
& $emit ("##KV|Schema master|" + $f.SchemaMaster)
& $emit ("##KV|Naming master|" + $f.DomainNamingMaster)
& $emit ("##KV|Root domain|" + $f.RootDomain)
& $emit ("##KV|Domains|" + ($f.Domains -join ', '))
& $emit ("##KV|Sites|" + ($f.Sites -join ', '))
& $emit ("##KV|Global catalogs|" + ($f.GlobalCatalogs -join ', '))
& $emit ("##KV|UPN suffixes|" + ($f.UPNSuffixes -join ', '))
'@
    Invoke-AdJob -Action $action -OutputPanel $adDomainPanel -StatusText $adDomainStatus -Banner "Loading the forest..."
})

$btnAdDcList.Add_Click({
    Show-DomainOutput -Mode Cards
    $action = @'
param($emit)
$dcs = Get-ADDomainController -Filter * -ErrorAction Stop | Sort-Object Site, Name
& $emit ("##STATUS|" + @($dcs).Count + " domain controllers.")
$first = $true
foreach ($dc in $dcs) {
    if (-not $first) { & $emit '##DIV' }
    $first = $false
    & $emit ("##SECTION|" + $dc.Name)
    & $emit ("##KV|Hostname|" + $dc.HostName)
    & $emit ("##KV|IP|" + $dc.IPv4Address)
    & $emit ("##KV|Site|" + $dc.Site)
    & $emit ("##KV|OS|" + $dc.OperatingSystem)
    & $emit ("##KV|Global catalog|" + $dc.IsGlobalCatalog)
    & $emit ("##KV|Read only|" + $dc.IsReadOnly)
}
'@
    Invoke-AdJob -Action $action -OutputPanel $adDomainPanel -StatusText $adDomainStatus -Banner "Loading the domain controllers..."
})

$btnAdFsmo.Add_Click({
    Show-DomainOutput -Mode Cards
    $action = @'
param($emit)
$d = Get-ADDomain -ErrorAction Stop
$f = Get-ADForest -ErrorAction Stop
& $emit "##SECTION|Domain-level FSMO roles"
& $emit ("##KV|PDC emulator|" + $d.PDCEmulator)
& $emit ("##KV|RID master|" + $d.RIDMaster)
& $emit ("##KV|Infrastructure master|" + $d.InfrastructureMaster)
& $emit "##SECTION|Forest-level FSMO roles"
& $emit ("##KV|Schema master|" + $f.SchemaMaster)
& $emit ("##KV|Domain naming master|" + $f.DomainNamingMaster)
'@
    Invoke-AdJob -Action $action -OutputPanel $adDomainPanel -StatusText $adDomainStatus -Banner "Loading the FSMO roles..."
})

$btnAdWhoami.Add_Click({
    Show-DomainOutput -Mode Shell
    Set-AdStatus $adDomainStatus "Your account, groups and privileges (whoami /all)."
    Invoke-AdShellJob -Exe "whoami" -ArgString "/all" -OutputBox $adShellOutput -Banner "whoami /all"
})

# Load: (re)run the selected view. The segments load on click too; this is the
# page's one primary action and works for the preselected Domain view.
$btnAdDomainLoad.Add_Click({
    foreach ($rb in @($btnAdDomainInfo, $btnAdForestInfo, $btnAdDcList, $btnAdFsmo, $btnAdWhoami)) {
        if (-not $rb.IsChecked) { continue }
        if ($rb.IsEnabled) {
            $rb.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        } else {
            Set-AdStatus $adDomainStatus "This needs the Active Directory module and a reachable domain controller (see the note above)." "WarningBrush"
        }
        return
    }
})
