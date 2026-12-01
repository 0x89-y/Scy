# ── SFC / DISM Runner Tab ────────────────────────────────────────

$sfcDismStatus      = Find "SfcDismStatus"
$sfcDismProgress    = Find "SfcDismProgress"
$sfcDismOutput      = Find "SfcDismOutput"
$sfcDismResultCard  = Find "SfcDismResultCard"
$sfcDismResultPanel = Find "SfcDismResultPanel"
$btnSfcDismStart    = Find "BtnSfcDismStart"
$sfcDismModeSfc     = Find "SfcDismModeSfc"
$sfcDismModeDism    = Find "SfcDismModeDism"
$sfcDismModeBoth    = Find "SfcDismModeBoth"
$btnToggleSfcDismLog = Find "BtnToggleSfcDismLog"

$script:sfcDismProcHolder = [System.Collections.ArrayList]::new()
# Shared with the worker: Stop sets Requested so the remaining steps don't start.
$script:sfcDismCancel = [hashtable]::Synchronized(@{ Requested = $false })
$script:sfcDismRunning = $false
# Pills of the step rows shown while running, in run order
$script:sfcDismStepPills = @()
$script:sfcDismToolNames = @{ sfc = "SFC /scannow"; dism = "DISM /RestoreHealth" }

# -- Toggle output log visibility -----------------------------------------------
$btnToggleSfcDismLog.Add_Click({
    if ($sfcDismOutput.Visibility -eq "Visible") {
        $sfcDismOutput.Visibility = "Collapsed"
        $btnToggleSfcDismLog.Content = "Show output"
    } else {
        $sfcDismOutput.Visibility = "Visible"
        $btnToggleSfcDismLog.Content = "Hide output"
    }
})

# -- UI state helpers --------------------------------------------------------
# While running, Start turns into Stop and the choice is locked. Each step gets
# a row with a Waiting pill that the worker's 'step' messages move to Running.
function Set-SfcDismBusy([string]$msg, [string[]]$Commands) {
    Set-SysText $sfcDismStatus $msg "SubTextBrush"
    $sfcDismProgress.Value      = 0
    $sfcDismProgress.Visibility = "Visible"
    $footerStatus.Text          = "Scy - $msg"
    $script:sfcDismRunning      = $true
    $btnSfcDismStart.Content    = "Stop"
    foreach ($rb in @($sfcDismModeSfc, $sfcDismModeDism, $sfcDismModeBoth)) { $rb.IsEnabled = $false }
    $sfcDismResultPanel.Children.Clear()
    $script:sfcDismStepPills = @()
    foreach ($c in $Commands) {
        $pill = New-SysPill "Waiting" "MutedText"
        $script:sfcDismStepPills += $pill
        $sfcDismResultPanel.Children.Add((New-SfcDismStepRow $script:sfcDismToolNames[$c] "" $pill)) | Out-Null
    }
    Close-SysRows $sfcDismResultPanel
    $sfcDismResultCard.Visibility = "Visible"
    $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
}

function Set-SfcDismReady {
    $script:sfcDismRunning      = $false
    $btnSfcDismStart.Content    = "Start"
    $btnSfcDismStart.IsEnabled  = $true
    $sfcDismProgress.Visibility = "Collapsed"
    foreach ($rb in @($sfcDismModeSfc, $sfcDismModeDism, $sfcDismModeBoth)) { $rb.IsEnabled = $true }
}

# Step row: command (mono) | details (muted) | status pill
function New-SfcDismStepRow {
    param([string]$Tool, [string]$Details, $Pill)
    $detail = New-SysText $Details "MutedText" -Wrap
    $Pill.HorizontalAlignment = "Right"
    return New-SysTableRow @((New-SysText $Tool -Mono), $detail, $Pill) @(170, "*", 96)
}

# -- Core runner (background runspace) ---------------------------------------
function Start-SfcDismRunner {
    param(
        [string[]]$Commands,   # e.g. @("sfc","dism") or @("sfc") or @("dism")
        [string]$StatusLabel
    )

    Set-SfcDismBusy $StatusLabel $Commands
    $sfcDismOutput.Text = ""
    $script:sfcDismCancel.Requested = $false

    Start-ScyJob `
        -Variables @{ _commands = $Commands; _procHolder = $script:sfcDismProcHolder; _cancel = $script:sfcDismCancel } `
        -Work {
        param($emit)
        # UI updates travel back as messages, applied by the OnLine handler below.
        function AppendLine([string]$t) { & $emit @{ Kind = 'line';     Text  = $t } }
        function SetStatus([string]$t)  { & $emit @{ Kind = 'status';   Text  = $t } }
        function SetProgress([int]$v)   { & $emit @{ Kind = 'progress'; Value = $v } }

        # -- Helpers for parsing inside the runspace --
        function ParsePercent([string]$line) {
            # Strip null bytes (leftover from UTF-16 if encoding wasn't set)
            $line = $line -replace "`0", ''
            # DISM outputs normal text like "[====  29.3%  ]"
            if ($line -match '(\d+\.\d+)\s*%') {
                return [int][double]$Matches[1]
            }
            if ($line -match '(\d+)\s*%') {
                return [int]$Matches[1]
            }
            # SFC may still output wide-spaced: "1 0 0 %", "4 9 %", "5 %"
            # 3-digit spaced must come before 2-digit
            if ($line -match '(\d)\s+(\d)\s+(\d)\s+%') {
                return [int]("$($Matches[1])$($Matches[2])$($Matches[3])")
            }
            if ($line -match '(\d)\s+(\d)\s+%') {
                return [int]("$($Matches[1])$($Matches[2])")
            }
            if ($line -match '(\d)\s+%') {
                return [int]$Matches[1]
            }
            return -1
        }

        function RunTool([string]$tool) {
            $isSfc = ($tool -eq "sfc")
            if ($isSfc) {
                $exe     = "sfc.exe"
                $exeArgs = "/scannow"
                $label   = "SFC /scannow"
            } else {
                $exe     = "DISM.exe"
                $exeArgs = "/Online /Cleanup-Image /RestoreHealth"
                $label   = "DISM /RestoreHealth"
            }

            AppendLine "> $label"
            AppendLine ("-" * 60)
            SetStatus "Running $label..."
            SetProgress 0

            $psi = [System.Diagnostics.ProcessStartInfo]::new()
            $psi.FileName               = $exe
            $psi.Arguments              = $exeArgs
            $psi.UseShellExecute        = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError  = $true
            $psi.CreateNoWindow         = $true
            # SFC outputs UTF-16 LE; set encoding so we get clean text
            if ($isSfc) {
                $psi.StandardOutputEncoding = [System.Text.Encoding]::Unicode
                $psi.StandardErrorEncoding  = [System.Text.Encoding]::Unicode
            }

            $p = [System.Diagnostics.Process]::new()
            $p.StartInfo = $psi

            try {
                $p.Start() | Out-Null
            } catch {
                AppendLine "ERROR: Failed to start $exe -- $_"
                AppendLine "Make sure you are running Scy as Administrator."
                return $null
            }

            $_procHolder.Clear()
            $_procHolder.Add($p) | Out-Null
            # Stop pressed while this step was starting: the click saw the previous process.
            if ($_cancel.Requested) { try { $p.Kill() } catch {} }

            $output = [System.Text.StringBuilder]::new()

            # SFC uses carriage returns (\r) to overwrite progress on the same
            # line instead of printing newlines.  ReadLine() would block until
            # the process finishes.  Read char-by-char and split on \r or \n.
            $reader   = $p.StandardOutput
            $lineBuf  = [System.Text.StringBuilder]::new()
            $lastPct  = -1
            $sawProgress = $false   # no progress at all = the tool refused to start

            while (-not $reader.EndOfStream) {
                $ch = [char]$reader.Read()

                if ($ch -eq "`r" -or $ch -eq "`n") {
                    $raw = $lineBuf.ToString()
                    $lineBuf.Clear() | Out-Null

                    if ([string]::IsNullOrWhiteSpace($raw)) { continue }
                    # Strip null bytes and ANSI escape sequences
                    $clean = ($raw -replace "`0", '' -replace '\x1b\[[0-9;]*[A-Za-z]', '').Trim()
                    if ([string]::IsNullOrWhiteSpace($clean)) { continue }

                    [void]$output.AppendLine($clean)

                    $pct = ParsePercent $clean
                    if ($pct -ge 0 -and $pct -ne $lastPct) {
                        $lastPct = $pct
                        $sawProgress = $true
                        SetProgress $pct
                        SetStatus "$label -- $pct% complete"
                        # Only append distinct progress lines to the log
                        AppendLine "$label -- $pct% complete"
                    } elseif ($pct -lt 0) {
                        # Non-progress line: always show
                        AppendLine $clean
                    }
                } else {
                    $lineBuf.Append($ch) | Out-Null
                }
            }

            # Flush any remaining text in buffer
            $remaining = $lineBuf.ToString().Trim()
            if ($remaining) {
                $clean = ($remaining -replace '\x1b\[[0-9;]*[A-Za-z]', '').Trim()
                if ($clean) {
                    [void]$output.AppendLine($clean)
                    AppendLine $clean
                }
            }

            # Read any remaining stderr
            $stderr = $p.StandardError.ReadToEnd()
            if (-not [string]::IsNullOrWhiteSpace($stderr)) {
                $stderr.Split("`n") | ForEach-Object {
                    $l = $_.Trim()
                    if ($l) {
                        [void]$output.AppendLine($l)
                        AppendLine $l
                    }
                }
            }

            $p.WaitForExit()
            SetProgress 100
            AppendLine ""

            return @{ Output = $output.ToString(); ExitCode = $p.ExitCode; SawProgress = $sawProgress }
        }

        # == Run the requested commands ==========================================
        $allResults = @()
        $stepIndex  = -1

        foreach ($cmd in $_commands) {
            $stepIndex++
            $toolName = if ($cmd -eq "sfc") { "SFC /scannow" } else { "DISM RestoreHealth" }
            if ($_cancel.Requested) {
                $allResults += @{ Tool = $toolName; Status = "Cancelled"; Color = "MutedText"; Details = @("Not started: stopped by you.") }
                continue
            }
            & $emit @{ Kind = 'step'; Index = $stepIndex }
            $run = RunTool $cmd
            # A killed run exits with -1 and no result text; don't read that as a failure.
            if ($_cancel.Requested) {
                $allResults += @{ Tool = $toolName; Status = "Cancelled"; Color = "MutedText"; Details = @("Stopped before it finished.") }
                continue
            }

            if ($null -eq $run -or [string]::IsNullOrWhiteSpace($run.Output)) {
                $allResults += @{ Tool = $cmd.ToUpper(); Status = "Error"; Color = "DangerBrush"; Details = @("Failed to start. Run as Administrator.") }
                continue
            }
            $raw  = $run.Output
            $code = $run.ExitCode
            # The text matches below are English-only. On other UI languages fall
            # back to the exit code so the card still says something useful.
            $codeNote = "Exit code $code. The result text wasn't recognised (non-English Windows?) - see the output log."
            $adminNote = "Requires administrator rights - start Scy with 'Run as administrator'."

            # Parse results
            if ($cmd -eq "sfc") {
                $parsed = @{ Tool = "SFC /scannow"; Status = "Unknown"; Color = "MutedText"; Details = @() }
                if ($code -ne 0 -and -not $run.SawProgress) {
                    # SFC refuses to start without elevation (exit 1, no scan progress)
                    $parsed.Status = "Error"; $parsed.Color = "DangerBrush"; $parsed.NeedsAdmin = $true
                    $parsed.Details += "SFC did not start (exit code $code)."
                    $parsed.Details += $adminNote
                }
                elseif ($raw -match "did not find any integrity violations") {
                    $parsed.Status = "Healthy"; $parsed.Color = "SuccessBrush"
                    $parsed.Details += "No integrity violations found."
                }
                elseif ($raw -match "found corrupt files and successfully repaired") {
                    $parsed.Status = "Repaired"; $parsed.Color = "WarningBrush"
                    $parsed.Details += "Corrupt files were found and repaired."
                }
                elseif ($raw -match "found corrupt files but was unable to fix") {
                    $parsed.Status = "Failed"; $parsed.Color = "DangerBrush"
                    $parsed.Details += "Corrupt files found but could not be repaired."
                    $parsed.Details += "Try running DISM first, then SFC again."
                }
                elseif ($raw -match "could not perform the requested operation") {
                    $parsed.Status = "Error"; $parsed.Color = "DangerBrush"
                    $parsed.Details += "SFC could not run. Try booting into Safe Mode."
                }
                elseif ($code -ne 0) {
                    $parsed.Status = "Error"; $parsed.Color = "DangerBrush"
                    $parsed.Details += $codeNote
                }
                else {
                    $parsed.Status = "Finished"
                    $parsed.Details += $codeNote
                }
            } else {
                $parsed = @{ Tool = "DISM RestoreHealth"; Status = "Unknown"; Color = "MutedText"; Details = @() }
                if ($code -eq 740) {
                    # ERROR_ELEVATION_REQUIRED
                    $parsed.Status = "Error"; $parsed.Color = "DangerBrush"; $parsed.NeedsAdmin = $true
                    $parsed.Details += $adminNote
                }
                elseif ($raw -match "The restore operation completed successfully") {
                    $parsed.Status = "Healthy"; $parsed.Color = "SuccessBrush"
                    $parsed.Details += "Component store is healthy."
                }
                elseif ($raw -match "The component store corruption was repaired") {
                    $parsed.Status = "Repaired"; $parsed.Color = "WarningBrush"
                    $parsed.Details += "Corruption was found and repaired."
                }
                elseif ($code -ne 0) {
                    # DISM returns 0 on success and a non-zero code on failure in every language
                    $parsed.Status = "Failed"; $parsed.Color = "DangerBrush"
                    $parsed.Details += "DISM exited with code $code. Check the output log."
                }
                else {
                    $parsed.Status = "Healthy"; $parsed.Color = "SuccessBrush"
                    $parsed.Details += "DISM completed successfully (exit code 0)."
                }
            }
            $allResults += $parsed
        }

        return $allResults
    } `
    -OnLine {
        param($m, $ctx)
        switch ($m.Kind) {
            'line'     { $sfcDismOutput.AppendText($m.Text + "`r`n"); $sfcDismOutput.ScrollToEnd() }
            'status'   { $sfcDismStatus.Text = $m.Text; $footerStatus.Text = "Scy - " + $m.Text }
            'progress' { $sfcDismProgress.Value = $m.Value }
            'step'     {
                if ($m.Index -lt $script:sfcDismStepPills.Count) {
                    Set-SysText $script:sfcDismStepPills[$m.Index].Child "Running" "AccentBrush"
                }
            }
        }
    } `
    -OnComplete {
        param($results, $err, $ctx)
        $script:sfcDismProcHolder.Clear()
        $footerStatus.Text          = "Ready"
        Set-SfcDismReady

        if ($err) {
            Set-SysText $sfcDismStatus ("Failed: " + $err.Exception.Message) "DangerBrush"
            foreach ($p in $script:sfcDismStepPills) { Set-SysText $p.Child "Error" "DangerBrush" }
            return
        }

        $results = @($results)
        $sfcDismResultPanel.Children.Clear()
        $sfcDismResultCard.Visibility = "Visible"
        foreach ($r in $results) { Add-SfcDismResultRow $r }
        Close-SysRows $sfcDismResultPanel

        # Plain foreach loops: pipelines are slow inside job callbacks
        $statuses = foreach ($r in $results) { $r.Status }
        if ($statuses -contains "Cancelled") {
            $msg = "Cancelled"; $finalColor = "MutedText"
        } elseif ($statuses -contains "Failed" -or $statuses -contains "Error") {
            $msg = "Completed with issues"; $finalColor = "DangerBrush"
        } elseif ($statuses -contains "Repaired") {
            $msg = "Completed - repairs were made"; $finalColor = "WarningBrush"
        } elseif ($statuses -contains "Finished") {
            $msg = "Completed - see the result below"; $finalColor = "MutedText"
        } else {
            $msg = "Completed - system is healthy"; $finalColor = "SuccessBrush"
        }
        Set-SysText $sfcDismStatus $msg $finalColor

        if (Get-Command Add-ScyHomeRecent -ErrorAction SilentlyContinue) {
            foreach ($r in $results) {
                if ($r.Status -eq "Cancelled") { continue }
                $kind = switch ($r.Status) { "Healthy" { "ok" } "Repaired" { "ok" } "Finished" { "info" } default { "warn" } }
                Add-ScyHomeRecent -Title $(if ($r.Tool -like "SFC*") { "SFC scan" } else { "DISM repair" }) -Detail ([string]@($r.Details)[0]) -Kind $kind
            }
        }

        if ($results | Where-Object { $_.NeedsAdmin }) { Show-AdminRequiredError "Running SFC and DISM" }
    } | Out-Null
}

# -- Step result row (UI thread) ---------------------------------------------
# $Result.Color is a theme resource key (SuccessBrush, ...), not a hex value.
function Add-SfcDismResultRow {
    param([hashtable]$Result)
    $pillText = switch ($Result.Status) {
        "Healthy"  { "OK" }
        "Finished" { "Done" }
        default    { [string]$Result.Status }
    }
    $pill = New-SysPill $pillText $Result.Color
    $sfcDismResultPanel.Children.Add((New-SfcDismStepRow $Result.Tool (@($Result.Details) -join " ") $pill)) | Out-Null
}

# -- Start / Stop --------------------------------------------------------------
function Stop-SfcDism {
    $script:sfcDismCancel.Requested = $true
    $btnSfcDismStart.IsEnabled = $false   # back on when the run finishes
    Set-SysText $sfcDismStatus "Stopping..." "SubTextBrush"
    if ($script:sfcDismProcHolder.Count -gt 0) {
        $p = $script:sfcDismProcHolder[0]
        if ($p -and -not $p.HasExited) {
            try { $p.Kill() } catch {}
        }
    }
}

$btnSfcDismStart.Add_Click({
    if ($script:sfcDismRunning) { Stop-SfcDism; return }
    if ($sfcDismModeSfc.IsChecked) {
        Start-SfcDismRunner -Commands @("sfc") -StatusLabel "Running SFC /scannow..."
    } elseif ($sfcDismModeDism.IsChecked) {
        Start-SfcDismRunner -Commands @("dism") -StatusLabel "Running DISM RestoreHealth..."
    } else {
        Start-SfcDismRunner -Commands @("dism","sfc") -StatusLabel "Running DISM + SFC..."
    }
})
