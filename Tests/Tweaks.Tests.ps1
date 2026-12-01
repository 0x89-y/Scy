# Pester 5 tests for the tweak engine (Tabs\Tab-Tweaks.ps1) and tweak definitions.

BeforeDiscovery {
    $root      = Split-Path $PSScriptRoot -Parent
    $tweakDirs = @(Get-ChildItem (Join-Path $root 'Tweaks') -Directory | ForEach-Object { @{ Path = $_.FullName; Name = $_.Name } })
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $Root = Split-Path $PSScriptRoot -Parent
}

Describe 'Tweak definitions (rules)' {
    It '<Name>: scripts leave restarting Explorer to Scy ("restartExplorer")' -ForEach $tweakDirs {
        Get-ChildItem $Path -Filter *.ps1 | ForEach-Object { Get-Content $_.FullName -Raw } |
            Where-Object { $_ -match 'Stop-Process[^\r\n]*explorer' } | Should -BeNullOrEmpty
    }

    It '<Name>: takesEffect is signout or reboot when set' -ForEach $tweakDirs {
        $meta = Get-Content (Join-Path $Path 'tweak.json') -Raw | ConvertFrom-Json
        if ($meta.PSObject.Properties['takesEffect']) { $meta.takesEffect | Should -BeIn 'signout', 'reboot' }
    }

    It 'no two tweaks check the same registry value (reverting one would flip the other)' {
        $owners = @{}
        foreach ($d in Get-ChildItem (Join-Path $Root 'Tweaks') -Directory) {
            foreach ($c in @((Get-Content (Join-Path $d.FullName 'tweak.json') -Raw | ConvertFrom-Json).check)) {
                $k = "$($c.path)|$($c.name)"
                $owners[$k] = @($owners[$k]) + $d.Name | Where-Object { $_ }
            }
        }
        @($owners.Keys | Where-Object { @($owners[$_]).Count -gt 1 } | ForEach-Object { "$_ : $($owners[$_] -join ', ')" }) | Should -BeNullOrEmpty
    }
}

Describe 'Tweak engine' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Tweaks.ps1' -Function 'Get-TweakRegValue', 'Get-TweakState', 'Get-TweakBackupPath', 'Save-TweakBackup', 'ConvertTo-TweakFolderName')))
        $script:tweakBackupDir = Join-Path $TestDrive 'tweak-backups'
        $base = 'HKCU:\Software\ScyPesterTweaks'
    }
    BeforeEach {
        Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item $script:tweakBackupDir -Recurse -Force -ErrorAction SilentlyContinue
        New-Item "$base\A" -Force | Out-Null
        New-ItemProperty "$base\A" -Name List -Value 'hide:windowsupdate;aicomponents' -PropertyType String | Out-Null
        New-ItemProperty "$base\A" -Name X -Value 1 -PropertyType DWord | Out-Null
    }
    AfterAll { Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue }

    It 'matches "match": "regex" checks as a pattern' {
        $c = [pscustomobject]@{ path = "$base\A"; name = 'List'; value = '^hide:(.*;)?aicomponents(;|$)'; match = 'regex' }
        Get-TweakState @($c) | Should -Be 'Applied'
        Set-ItemProperty "$base\A" -Name List -Value 'hide:aicomponentsX'
        Get-TweakState @($c) | Should -Be 'NotApplied'
    }

    It 'skips an "optional" check whose key does not exist' {
        $x   = [pscustomobject]@{ path = "$base\A"; name = 'X'; value = 1 }
        $opt = [pscustomobject]@{ path = "$base\Missing"; name = 'Start'; value = 4; optional = $true }
        Get-TweakState @($x, $opt) | Should -Be 'Applied'
        Get-TweakState @($opt) | Should -BeNullOrEmpty
        New-Item "$base\Missing" -Force | Out-Null
        Get-TweakState @($x, $opt) | Should -Be 'Partial'
    }

    It 'rewrites a backup that lacks a value the tweak checks now' {
        $old = @{ FolderName = 'T'; Snapshot = $true; Checks = @([pscustomobject]@{ path = "$base\A"; name = 'X'; value = 0 }) }
        Save-TweakBackup $old | Should -BeTrue
        Save-TweakBackup $old | Should -BeFalse
        $new = @{ FolderName = 'T'; Snapshot = $true; Checks = @([pscustomobject]@{ path = "$base\A"; name = 'Y'; value = 0 }) }
        Save-TweakBackup $new | Should -BeTrue
        (Get-Content (Get-TweakBackupPath 'T') -Raw | ConvertFrom-Json | ForEach-Object { $_ }).Name | Should -Be 'Y'
    }

    It 'makes safe tweak folder names' -ForEach @(
        @{ In = 'My tweak';   Out = 'My_tweak' }
        @{ In = '..\x';       Out = 'x' }
        @{ In = 'a/b:c*d';    Out = 'a_b_c_d' }
        @{ In = '..';         Out = $null }
        @{ In = '  _ . _ ';   Out = $null }
    ) {
        ConvertTo-TweakFolderName $In | Should -Be $Out
    }
}

Describe 'Disable Windows AI: settings page list' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tweaks\Disable_Windows_AI\Apply.ps1' -Function 'Add-AiSettingsPageToken')))
        . ([scriptblock]::Create((Get-ScySource 'Tweaks\Disable_Windows_AI\Revert.ps1' -Function 'Remove-AiSettingsPageToken')))
    }

    It 'adds aicomponents to the hide: list, keeping other pages' -ForEach @(
        @{ In = $null;                            Out = 'hide:aicomponents' }
        @{ In = 'hide:windowsupdate';             Out = 'hide:windowsupdate;aicomponents' }
        @{ In = 'hide:aicomponents;windowsupdate'; Out = 'hide:aicomponents;windowsupdate' }
        @{ In = 'showonly:display';               Out = 'showonly:display' }
    ) {
        Add-AiSettingsPageToken $In | Should -Be $Out
    }

    It 'removes only aicomponents, and the value when nothing is left' -ForEach @(
        @{ In = 'hide:aicomponents';                Out = $null }
        @{ In = 'hide:windowsupdate;aicomponents'; Out = 'hide:windowsupdate' }
        @{ In = 'showonly:display';                 Out = 'showonly:display' }
    ) {
        Remove-AiSettingsPageToken $In | Should -Be $Out
    }
}
