# ── SSH Key Manager Tab ───────────────────────────────────────────

$sshKeyPanel       = Find "SSHKeyPanel"
$sshGenerateStatus = Find "SSHGenerateStatus"

$sshDir = Join-Path $env:USERPROFILE ".ssh"
$script:sshPreviewBlocks = @{}   # pub key path -> its preview TextBlock

# ── Build a row for one key pair ─────────────────────────────────
function New-SSHKeyRow {
    param([string]$PubKeyPath, [bool]$Alternate = $false)

    $keyName = [System.IO.Path]::GetFileNameWithoutExtension($PubKeyPath)
    $pubText = ""
    try { $pubText = (Get-Content $PubKeyPath -Raw -ErrorAction Stop).Trim() } catch {}

    # Table row: name | type | fingerprint | copy (columns match the header in Scy.xaml)
    $border = New-Object System.Windows.Controls.Border
    $border.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $border.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
    $border.Padding = [System.Windows.Thickness]::new(12, 7, 12, 7)

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($w in 180, 80, 0, 36) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = if ($w) { [System.Windows.GridLength]::new($w) } else { [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) }
        $grid.ColumnDefinitions.Add($cd)
    }

    # "ssh-ed25519 AAAA... comment" -> type "ed25519", key body
    $parts = if ($pubText) { $pubText -split '\s+' } else { @() }
    $type  = if ($parts.Count) { $parts[0] -replace '^ssh-', '' -replace '^ecdsa-sha2-.*', 'ecdsa' } else { [string][char]0x2014 }

    $cells = @(
        (New-SSHText $keyName "FgBrush" -Bold),
        (New-SSHText $type "MutedText" -Mono),
        # Key body for now; Populate-SSHKeys swaps in the fingerprint once its ssh-keygen job finishes
        (New-SSHText $(if ($parts.Count -ge 2) { $parts[1] } else { "(could not read key)" }) "MutedText" -Mono)
    )
    $cells[0].ToolTip = $PubKeyPath
    $cells[2].ToolTip = $pubText
    $script:sshPreviewBlocks[$PubKeyPath] = $cells[2]

    $copyBtn = New-Object System.Windows.Controls.Button
    $copyBtn.Style      = $window.Resources["CopyButton"]
    $copyBtn.Content    = [string][char]0xE8C8
    $copyBtn.FontFamily = [System.Windows.Media.FontFamily]::new("Segoe MDL2 Assets")
    $copyBtn.FontSize   = 12
    $copyBtn.ToolTip    = "Copy public key"
    $copyBtn.HorizontalAlignment = "Right"
    $copyBtn.IsEnabled  = [bool]$pubText
    $capturedPub = $pubText
    $copyBtn.Add_Click({ if ($capturedPub) { Invoke-CopyAllFlash -Button $this -Text $capturedPub } }.GetNewClosure())
    $cells += $copyBtn

    for ($i = 0; $i -lt $cells.Count; $i++) {
        if ($i -gt 0) { $cells[$i].Margin = [System.Windows.Thickness]::new(8, 0, 0, 0) }
        [System.Windows.Controls.Grid]::SetColumn($cells[$i], $i)
        $grid.Children.Add($cells[$i]) | Out-Null
    }
    $border.Child = $grid
    return $border
}

function New-SSHText {
    param([string]$Text, [string]$Brush = "FgBrush", [switch]$Mono, [switch]$Bold)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text
    $tb.FontSize = 12
    $tb.VerticalAlignment = "Center"
    $tb.TextTrimming = "CharacterEllipsis"
    if ($Bold) { $tb.FontWeight = "SemiBold" }
    if ($Mono) { $tb.SetResourceReference([System.Windows.Controls.TextBlock]::FontFamilyProperty, "MonoFont") }
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush)
    return $tb
}

# A muted sentence inside the key table
function Add-SSHMessage {
    param([string]$Text)
    $tb = New-SSHText $Text "MutedText"
    $tb.TextWrapping = "Wrap"
    $tb.Margin = [System.Windows.Thickness]::new(12, 10, 12, 10)
    $sshKeyPanel.Children.Add($tb) | Out-Null
}

# ── Populate key list ─────────────────────────────────────────────
function Populate-SSHKeys {
    $sshKeyPanel.Children.Clear()

    if (-not (Test-Path $sshDir)) {
        Add-SSHMessage "No .ssh folder yet. Create a key below and it will be made."
        return
    }

    $pubKeys = @(Get-ChildItem -Path $sshDir -Filter "*.pub" -ErrorAction SilentlyContinue)

    if ($pubKeys.Count -eq 0) {
        Add-SSHMessage "No keys yet. Create one below."
        return
    }

    $script:sshPreviewBlocks = @{}
    $alt = $false
    foreach ($pub in $pubKeys) {
        $row = New-SSHKeyRow $pub.FullName $alt
        $sshKeyPanel.Children.Add($row) | Out-Null
        $alt = -not $alt
    }

    # Fingerprints: one ssh-keygen per key, all in a single background job
    $keygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue
    if (-not $keygen) { return }
    Start-ScyJob `
        -Variables @{ paths = @($pubKeys | ForEach-Object { $_.FullName }); exe = $keygen.Source } `
        -Work {
            param($emit)
            $out = @{}
            foreach ($p in $paths) {
                $fp = & $exe -lf $p 2>$null
                if ($LASTEXITCODE -eq 0 -and $fp) { $out[$p] = [string]$fp }
            }
            return $out
        } `
        -OnComplete {
            param($fingerprints, $err, $ctx)
            if ($err -or -not $fingerprints) { return }
            # "256 SHA256:abc... comment (ED25519)" -> "SHA256:abc..."; the full line in the tooltip
            foreach ($p in $fingerprints.Keys) {
                if (-not $script:sshPreviewBlocks.ContainsKey($p)) { continue }
                $fp = [string]$fingerprints[$p]
                $tokens = $fp -split ' '
                $script:sshPreviewBlocks[$p].Text    = if ($tokens.Count -ge 2) { $tokens[1] } else { $fp }
                $script:sshPreviewBlocks[$p].ToolTip = $fp
            }
        } | Out-Null
}

# A plain file name that stays inside ~/.ssh: no "..", separators or other
# characters Windows rejects in file names (unit-tested)
function Test-SSHKeyFileName {
    param([string]$Name)
    return ([bool]$Name -and -not $Name.Contains('..') -and $Name.Trim() -eq $Name -and
            $Name.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -lt 0)
}

# ── Generate panel defaults ───────────────────────────────────────
# Panel is always visible in two-column layout; set default values
(Find "SSHKeyComment").Text  = $env:USERNAME + "@" + $env:COMPUTERNAME
(Find "SSHKeyFilename").Text = "id_ed25519"

# ── Create key ────────────────────────────────────────────────────
(Find "BtnSSHCreate").Add_Click({
    $keyType  = if ((Find "SSHKeyTypeRsa").IsChecked) { "rsa" } elseif ((Find "SSHKeyTypeEcdsa").IsChecked) { "ecdsa" } else { "ed25519" }
    $comment  = (Find "SSHKeyComment").Text.Trim()
    $filename = (Find "SSHKeyFilename").Text.Trim()

    if (-not $filename) {
        $sshGenerateStatus.Text = "Please enter a filename."
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }
    if (-not (Test-SSHKeyFileName $filename)) {
        $sshGenerateStatus.Text = "Enter a plain file name (no folders, '..' or \ / : * ? `" < > |)."
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }

    $passphrase = (Find "SSHKeyPassphrase").Password
    if ($passphrase -ne (Find "SSHKeyPassphrase2").Password) {
        $sshGenerateStatus.Text = "The passphrases don't match."
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }
    if ($passphrase.Length -gt 0 -and $passphrase.Length -lt 5) {
        $sshGenerateStatus.Text = "The passphrase must be at least 5 characters (or leave it empty)."
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }

    if (-not (Get-Command ssh-keygen -ErrorAction SilentlyContinue)) {
        $sshGenerateStatus.Text = "ssh-keygen not found. Install OpenSSH (Settings > Optional features)."
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }

    if (-not (Test-Path $sshDir)) {
        New-Item -ItemType Directory -Path $sshDir | Out-Null
    }

    $outPath = Join-Path $sshDir $filename

    if (Test-Path $outPath) {
        $sshGenerateStatus.Text = "File already exists: $outPath"
        $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
        return
    }

    $sshGenerateStatus.Text = "Generating..."
    $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "MutedText")
    $btnSSHCreate = Find "BtnSSHCreate"
    $btnSSHCreate.IsEnabled = $false

    # Windows PowerShell 5.1 silently drops empty-string arguments to native
    # commands, so `-N ""` reached ssh-keygen as a bare -N and it bailed out.
    # Build the command line ourselves (MSVCRT quoting) so it works on 5.1 and 7.
    $quote = {
        param([string]$s)
        if ($s -eq '') { return '""' }
        if ($s -notmatch '[\s"]') { return $s }
        '"' + (($s -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
    }
    $argList = @("-t", $keyType, "-C", $comment, "-f", $outPath)
    if (-not $passphrase) { $argList += @("-N", "") }

    Start-ScyJob `
        -Variables @{ exe = (Get-Command ssh-keygen).Source; argStr = (($argList | ForEach-Object { & $quote $_ }) -join ' '); pass = $passphrase } `
        -Context   @{ OutPath = $outPath; HasPass = [bool]$passphrase; Button = $btnSSHCreate } `
        -Work {
            param($emit)
            $psi = [System.Diagnostics.ProcessStartInfo]::new()
            $psi.FileName  = $exe
            $psi.Arguments = $argStr
            $psi.UseShellExecute        = $false
            $psi.CreateNoWindow         = $true
            $psi.RedirectStandardInput  = $true   # never block on an interactive prompt
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError  = $true
            $askpass = $null
            if ($pass) {
                # Passphrase via SSH_ASKPASS (forced, OpenSSH 8.4+), not -N: command lines can be logged by process-creation auditing
                $askpass = Join-Path $env:TEMP "scy-askpass-$([guid]::NewGuid().ToString('N')).cmd"
                [System.IO.File]::WriteAllText($askpass, "@powershell.exe -NoProfile -NonInteractive -Command `"[Console]::Out.Write(`$env:SCY_SSH_PASS)`"`r`n")
                $psi.EnvironmentVariables['SSH_ASKPASS']         = $askpass
                $psi.EnvironmentVariables['SSH_ASKPASS_REQUIRE'] = 'force'
                $psi.EnvironmentVariables['SCY_SSH_PASS']        = $pass
            }
            try {
                $proc = [System.Diagnostics.Process]::Start($psi)
                $proc.StandardInput.Close()
                $stderrTask = $proc.StandardError.ReadToEndAsync()
                $result = $proc.StandardOutput.ReadToEnd() + $stderrTask.Result
                $proc.WaitForExit()
                return $result
            } finally {
                if ($askpass) { Remove-Item $askpass -Force -ErrorAction SilentlyContinue }
            }
        } `
        -OnComplete {
            param($result, $err, $ctx)
            $ctx.Button.IsEnabled = $true
            if (-not $err -and (Test-Path "$($ctx.OutPath).pub")) {
                (Find "SSHKeyPassphrase").Clear()
                (Find "SSHKeyPassphrase2").Clear()
                $sshGenerateStatus.Text = "Key created: $($ctx.OutPath)" + $(if ($ctx.HasPass) { " (passphrase protected)" } else { "" })
                $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "SuccessBrush")
                Populate-SSHKeys
                if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
                    Add-ScyHomeRecent -Title "SSH key generated" -Detail ("$(Split-Path $ctx.OutPath -Leaf)" + $(if ($ctx.HasPass) { " · passphrase protected" } else { "" })) -Kind ok
                }
            } else {
                $sshGenerateStatus.Text = if ($err) { "Error: $err" } else { "Generation failed: $result" }
                $sshGenerateStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "DangerBrush")
                if ($err) { Write-ScyLog "SSH key generation failed: $err" "ERROR" }
            }
        } | Out-Null
})

# ── Refresh button ────────────────────────────────────────────────
(Find "BtnSSHRefresh").Add_Click({ Populate-SSHKeys })

# ── Load on startup ───────────────────────────────────────────────
# Deferred to first Network-tab visit (Invoke-ScyTabInit in Scy.ps1); key
# enumeration + fingerprinting is slow and not needed until the tab is shown.
