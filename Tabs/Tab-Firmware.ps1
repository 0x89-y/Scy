# ── BIOS / UEFI Info Panel ────────────────────────────────────────
$firmwareInfoPanel        = Find "FirmwareInfoPanel"
$firmwareSecurityPanel    = Find "FirmwareSecurityPanel"
$firmwareFeaturesPanel    = Find "FirmwareFeaturesPanel"
$firmwareMotherboardPanel = Find "FirmwareMotherboardPanel"
$firmwareStatusText       = Find "FirmwareStatusText"
$firmwareStats            = Find "FirmwareStats"
$btnFirmwareRefresh       = Find "BtnFirmwareRefresh"

# One sentence in every detail card: not loaded yet, loading, or failed.
function Set-FirmwarePanelsMessage {
    param([string]$Text, [string]$BrushKey = "MutedText")
    foreach ($p in @($firmwareInfoPanel, $firmwareSecurityPanel, $firmwareFeaturesPanel, $firmwareMotherboardPanel)) {
        Set-SysPanelMessage $p $Text $BrushKey
    }
}
Set-FirmwarePanelsMessage "Nothing loaded yet."

function Populate-FirmwareInfo {
    Set-BusyStatus "Gathering firmware info..."
    Set-SysText $firmwareStatusText "Reading firmware info..."
    $btnFirmwareRefresh.IsEnabled = $false

    Start-ScyJob `
        -Work {
            param($emit)

            $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
            $biosName  = if ($bios.Name) { $bios.Name.Trim() } else { "Unknown" }
            $biosVer   = if ($bios.SMBIOSBIOSVersion) { $bios.SMBIOSBIOSVersion } else { "Unknown" }
            $biosDate  = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString("yyyy-MM-dd") } else { "Unknown" }
            $biosMfr   = if ($bios.Manufacturer) { $bios.Manufacturer.Trim() } else { "Unknown" }
            $smbiosVer = if ($bios.SMBIOSMajorVersion) { "$($bios.SMBIOSMajorVersion).$($bios.SMBIOSMinorVersion)" } else { "Unknown" }
            $serialNum = if ($bios.SerialNumber) { $bios.SerialNumber.Trim() } else { "N/A" }

            try {
                Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -ErrorAction Stop | Out-Null
                $isUEFI = $true
            } catch {
                try {
                    $envFw  = [System.Environment]::GetEnvironmentVariable("firmware_type", "Machine")
                    $isUEFI = ($envFw -eq "UEFI")
                } catch {
                    $isUEFI = $null -ne (Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' })
                }
            }
            $fwTypeStr = if ($isUEFI) { "UEFI" } else { "Legacy BIOS" }

            $secureBoot = "Unknown"
            try {
                $sbState = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -ErrorAction Stop).UEFISecureBootEnabled
                $secureBoot = if ($sbState -eq 1) { "Enabled" } else { "Disabled" }
            } catch {
                try {
                    $sb = Confirm-SecureBootUEFI -ErrorAction Stop
                    $secureBoot = if ($sb) { "Enabled" } else { "Disabled" }
                } catch {
                    $secureBoot = "Not Supported / Unknown"
                }
            }

            $tpmVersion = "Not Detected"
            $tpmReady   = "Unknown"
            $tpmMfr     = "Unknown"
            try {
                $tpm = Get-CimInstance -Namespace "root\cimv2\Security\MicrosoftTpm" -ClassName Win32_Tpm -ErrorAction Stop
                if ($tpm) {
                    $specVer = $tpm.SpecVersion
                    if ($specVer) {
                        $tpmVersion = ($specVer -split ',')[0].Trim()
                        $tpmVersion = "TPM $tpmVersion"
                    }
                    $tpmReady = if ($tpm.IsActivated_InitialValue) { "Ready" } else { "Not Ready" }
                    $tpmMfr   = if ($tpm.ManufacturerIdTxt) { $tpm.ManufacturerIdTxt } else { "Unknown" }
                }
            } catch {
                # Win32_Tpm is only readable elevated; don't report that as "no TPM"
                if ($_.CategoryInfo.Category -eq 'PermissionDenied') {
                    $tpmVersion = "Requires administrator"
                    $tpmReady   = "Requires administrator"
                    $tpmMfr     = "Requires administrator"
                }
            }

            $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
            # With a hypervisor running (Hyper-V, WSL2, VBS), Windows reports
            # VirtualizationFirmwareEnabled = False even though it is on.
            $hypervisorPresent = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).HypervisorPresent
            $virtFirmware = if ($cpu.VirtualizationFirmwareEnabled -or $hypervisorPresent) { "Enabled" } else { "Disabled" }

            $hyperV = "Not Installed"
            try {
                # Filtered query: enumerating every optional feature takes seconds
                $hvFeature = Get-CimInstance Win32_OptionalFeature -Filter "Name='Microsoft-Hyper-V'" -ErrorAction SilentlyContinue
                if ($hvFeature) {
                    $hyperV = switch ($hvFeature.InstallState) {
                        1 { "Enabled" }; 2 { "Disabled" }; default { "Unknown" }
                    }
                }
            } catch { }

            $vbs = "Not Running"
            try {
                $dg = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace "root\Microsoft\Windows\DeviceGuard" -ErrorAction Stop
                if ($dg.VirtualizationBasedSecurityStatus -eq 2) { $vbs = "Running" }
                elseif ($dg.VirtualizationBasedSecurityStatus -eq 1) { $vbs = "Enabled (Not Running)" }
            } catch { }

            $wslStatus = "Not Installed"
            try {
                $wslFeature = Get-CimInstance Win32_OptionalFeature -Filter "Name='Microsoft-Windows-Subsystem-Linux'" -ErrorAction SilentlyContinue
                if ($wslFeature -and $wslFeature.InstallState -eq 1) { $wslStatus = "Enabled" }
            } catch { }

            $board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
            $mbMfr     = if ($board.Manufacturer) { $board.Manufacturer.Trim() } else { "Unknown" }
            $mbProduct = if ($board.Product) { $board.Product.Trim() } else { "Unknown" }
            $mbSerial  = if ($board.SerialNumber -and $board.SerialNumber.Trim() -ne "") { $board.SerialNumber.Trim() } else { "N/A" }
            $mbVersion = if ($board.Version -and $board.Version.Trim() -ne "") { $board.Version.Trim() } else { "N/A" }

            $sys = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
            $sysModel = if ($sys.Model) { $sys.Model.Trim() } else { "Unknown" }
            $sysMfr   = if ($sys.Manufacturer) { $sys.Manufacturer.Trim() } else { "Unknown" }

            return @{
                BiosName     = $biosName;    BiosVer      = $biosVer
                BiosDate     = $biosDate;    BiosMfr      = $biosMfr
                SmbiosVer    = $smbiosVer;   SerialNum    = $serialNum
                FwTypeStr    = $fwTypeStr
                SecureBoot   = $secureBoot
                TpmVersion   = $tpmVersion;  TpmReady     = $tpmReady;  TpmMfr = $tpmMfr
                VirtFirmware = $virtFirmware
                HyperV       = $hyperV
                Vbs          = $vbs
                WslStatus    = $wslStatus
                MbMfr        = $mbMfr;       MbProduct    = $mbProduct
                MbSerial     = $mbSerial;    MbVersion    = $mbVersion
                SysModel     = $sysModel;    SysMfr       = $sysMfr
            }
        } `
        -OnComplete {
            param($d, $err, $ctx)
            $btnFirmwareRefresh.IsEnabled = $true
            $btnFirmwareRefresh.Content   = "Refresh"
            if ($err) {
                Write-ScyLog "Firmware info failed: $err" "ERROR"
                Set-SysText $firmwareStatusText "Couldn't read firmware info: $($err.Exception.Message)" "DangerBrush"
                Set-FirmwarePanelsMessage "Nothing to show."
                $firmwareStats.Visibility = "Collapsed"
                Set-ReadyStatus
                return
            }

            $sbBrush       = if ($d.SecureBoot -eq "Enabled") { "SuccessBrush" } else { "WarningBrush" }
            $tpmBrush      = switch ($d.TpmVersion) { "Not Detected" { "DangerBrush" } "Requires administrator" { "MutedText" } default { "SuccessBrush" } }
            $tpmReadyBrush = switch ($d.TpmReady) { "Ready" { "SuccessBrush" } "Requires administrator" { "MutedText" } default { "WarningBrush" } }
            $vbsBrush      = if ($d.Vbs -eq "Running") { "SuccessBrush" } else { "MutedText" }
            $virtBrush     = if ($d.VirtFirmware -eq "Enabled") { "SuccessBrush" } else { "WarningBrush" }
            $hvBrush       = if ($d.HyperV -eq "Enabled") { "SuccessBrush" } elseif ($d.HyperV -eq "Disabled") { "WarningBrush" } else { "MutedText" }
            $wslBrush      = if ($d.WslStatus -eq "Enabled") { "SuccessBrush" } else { "MutedText" }

            # ── Stat strip ──
            $firmwareStats.Visibility = "Visible"
            Set-SysText (Find "FwStatType")       $d.FwTypeStr    "FgBrush"
            Set-SysText (Find "FwStatSecureBoot") $d.SecureBoot   $sbBrush
            Set-SysText (Find "FwStatTpm")        $d.TpmVersion   $tpmBrush
            Set-SysText (Find "FwStatVirt")       $d.VirtFirmware $virtBrush
            foreach ($n in @("FwStatType", "FwStatSecureBoot", "FwStatTpm", "FwStatVirt")) { (Find $n).ToolTip = (Find $n).Text }
            Set-SysText $firmwareStatusText ("Read at " + (Get-Date).ToString("HH:mm") + ".")

            # ── Detail cards ──
            $p = $firmwareInfoPanel; $p.Children.Clear()
            $p.Children.Add((New-SysRow "Firmware type"  $d.FwTypeStr)) | Out-Null
            $p.Children.Add((New-SysRow "BIOS version"   $d.BiosVer   -Mono)) | Out-Null
            $p.Children.Add((New-SysRow "BIOS name"      $d.BiosName)) | Out-Null
            $p.Children.Add((New-SysRow "Manufacturer"   $d.BiosMfr)) | Out-Null
            $p.Children.Add((New-SysRow "Release date"   $d.BiosDate  -Mono)) | Out-Null
            $p.Children.Add((New-SysRow "SMBIOS version" $d.SmbiosVer -Mono)) | Out-Null
            $p.Children.Add((New-SysRow "Serial number"  $d.SerialNum "MutedText" -Mono)) | Out-Null
            Close-SysRows $p

            $p = $firmwareSecurityPanel; $p.Children.Clear()
            $p.Children.Add((New-SysRow "Secure Boot"        $d.SecureBoot $sbBrush)) | Out-Null
            $p.Children.Add((New-SysRow "TPM"                $d.TpmVersion $tpmBrush)) | Out-Null
            $p.Children.Add((New-SysRow "TPM status"         $d.TpmReady   $tpmReadyBrush)) | Out-Null
            $p.Children.Add((New-SysRow "TPM manufacturer"   $d.TpmMfr)) | Out-Null
            $p.Children.Add((New-SysRow "VBS (Device Guard)" $d.Vbs        $vbsBrush)) | Out-Null
            Close-SysRows $p

            $p = $firmwareFeaturesPanel; $p.Children.Clear()
            $p.Children.Add((New-SysRow "CPU virtualization" $d.VirtFirmware $virtBrush)) | Out-Null
            $p.Children.Add((New-SysRow "Hyper-V"            $d.HyperV       $hvBrush)) | Out-Null
            $p.Children.Add((New-SysRow "WSL"                $d.WslStatus    $wslBrush)) | Out-Null
            Close-SysRows $p

            $p = $firmwareMotherboardPanel; $p.Children.Clear()
            $p.Children.Add((New-SysRow "System manufacturer" $d.SysMfr)) | Out-Null
            $p.Children.Add((New-SysRow "System model"        $d.SysModel)) | Out-Null
            $p.Children.Add((New-SysRow "Board manufacturer"  $d.MbMfr)) | Out-Null
            $p.Children.Add((New-SysRow "Board name"          $d.MbProduct)) | Out-Null
            $p.Children.Add((New-SysRow "Board version"       $d.MbVersion -Mono)) | Out-Null
            $p.Children.Add((New-SysRow "Board serial"        $d.MbSerial "MutedText" -Mono)) | Out-Null
            Close-SysRows $p

            Set-ReadyStatus
        } | Out-Null
}

$btnFirmwareRefresh.Add_Click({ Populate-FirmwareInfo })
