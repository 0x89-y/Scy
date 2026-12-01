# Pester 5 tests for settings loading and the "Show hidden" bookmarks link.
# Targets Windows PowerShell 5.1, like Scy itself.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
}

Describe 'Import-ScySettingsFile' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Settings.ps1' -Function 'Import-ScySettingsFile')))
        function Write-ScyLog { param($Message, $Level) }
        function Import-ScySettingsObject { param($saved) $script:imported = $saved }
    }
    BeforeEach {
        $script:imported = $null
        $dir  = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $file = Join-Path $dir 'settings.json'
    }

    It 'loads a readable settings.json' {
        Set-Content -LiteralPath $file -Value '{"ThemeMode":"Dark"}'
        Import-ScySettingsFile $file | Should -BeNullOrEmpty
        $script:imported.ThemeMode | Should -Be 'Dark'
    }

    It 'falls back to the .bak when settings.json is damaged' {
        Set-Content -LiteralPath $file -Value '{ not json'
        Set-Content -LiteralPath ($file + '.bak') -Value '{"ThemeMode":"Light"}'
        Import-ScySettingsFile $file | Should -BeNullOrEmpty
        $script:imported.ThemeMode | Should -Be 'Light'
        $file | Should -Exist
    }

    It 'sets the damaged file aside when neither file can be read' {
        Set-Content -LiteralPath $file -Value '{ not json'
        Set-Content -LiteralPath ($file + '.bak') -Value ''
        $msg = Import-ScySettingsFile $file
        $msg | Should -Match 'default settings'
        $file | Should -Not -Exist
        @(Get-ChildItem -LiteralPath $dir -Filter 'settings.corrupt-*.json').Count | Should -Be 1
    }

    It 'says nothing when there is no settings file yet' {
        Import-ScySettingsFile $file | Should -BeNullOrEmpty
    }
}

Describe 'Get-ShowHiddenLabel' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Shortcuts.ps1' -Function 'Get-ShowHiddenLabel')))
    }

    It 'hides the link when nothing is hidden' {
        Get-ShowHiddenLabel 0 5 $false | Should -BeNullOrEmpty
        Get-ShowHiddenLabel 0 0 $true  | Should -BeNullOrEmpty
    }

    It 'offers to show hidden items' {
        Get-ShowHiddenLabel 2 5 $false | Should -Be 'Show hidden (2)'
    }

    It 'says when everything is hidden' {
        Get-ShowHiddenLabel 3 3 $false | Should -Match '^Everything here is hidden'
    }

    It 'offers to hide them again while shown' {
        Get-ShowHiddenLabel 3 3 $true | Should -Be 'Hide hidden (3)'
    }
}
