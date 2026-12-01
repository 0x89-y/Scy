# Pester 5 tests for the System tab's pure helpers (Cleanup, Battery).
# Targets Windows PowerShell 5.1, like Scy itself.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
}

Describe 'Get-TakeownYesAnswer' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Cleanup.ps1' -Function 'Get-TakeownYesAnswer')))
    }

    It 'reads the yes answer from the /D help, not the /F wildcard or the "list folder" quote' {
        $help = @(
            'TAKEOWN [/S system [/U username [/P [password]]]]'
            '        /F filename [/A] [/R [/D prompt]]'
            '    /F           filename        Specifies the filename or directory'
            '                                 name pattern. Wildcard "*" can be used'
            '    /D           prompt          Default answer used when the current user'
            '                                 does not have the "list folder" permission'
            '                                 on a directory. Valid'
            '                                 values "Y" to take ownership or "N" to skip.'
        )
        Get-TakeownYesAnswer $help | Should -BeExactly 'Y'
    }

    It 'returns the localized letter (German)' {
        $help = @(
            '    /D           Eingabeaufforderung  Standardantwort, wenn der aktuelle Benutzer'
            '                                 nicht die Berechtigung "Ordner auflisten" hat.'
            '                                 Gültige Werte: "J" für Ja, "N" für Nein.'
        )
        Get-TakeownYesAnswer $help | Should -BeExactly 'J'
    }

    It 'falls back to Y when the help text has no /D entry' {
        Get-TakeownYesAnswer @('something else') | Should -BeExactly 'Y'
        Get-TakeownYesAnswer @() | Should -BeExactly 'Y'
    }
}

Describe 'Get-BatteryPowerSource' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Battery.ps1' -Function 'Get-BatteryPowerSource')))
    }

    It 'maps <Ac> to <Expected>' -ForEach @(
        @{ Ac = '1';     Expected = 'AC' }
        @{ Ac = 'true';  Expected = 'AC' }
        @{ Ac = 'True';  Expected = 'AC' }
        @{ Ac = '0';     Expected = 'Battery' }
        @{ Ac = 'false'; Expected = 'Battery' }
        @{ Ac = $null;   Expected = 'Battery' }
    ) {
        Get-BatteryPowerSource $Ac | Should -BeExactly $Expected
    }
}
