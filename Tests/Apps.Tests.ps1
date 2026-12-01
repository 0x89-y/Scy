# Pester 5 tests for the Apps tabs (updates, store). Targets Windows PowerShell 5.1.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
}

Describe 'Get-UpdateCheckOutcome' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Updates.ps1' -Function 'Get-UpdateCheckOutcome')))
        $table = New-WingetTable @(26, 28, 14, 14) @('Name', 'Id', 'Version', 'Available', 'Source') @(
            , @('Mozilla Firefox', 'Mozilla.Firefox', '120.0', '121.0', 'winget'))
    }

    It 'trusts a clean run, with or without updates' {
        (Get-UpdateCheckOutcome -ExitCode 0 -Lines ($table + '1 upgrades available.') -Found 1).State | Should -Be 'ok'
        (Get-UpdateCheckOutcome -ExitCode 0 -Lines @('No installed package found matching input criteria.') -Found 0).State | Should -Be 'ok'
        (Get-UpdateCheckOutcome -ExitCode -1978335212 -Lines @('No installed package found matching input criteria.') -Found 0).State | Should -Be 'ok'
    }

    It 'reports a failed run as an error with winget''s error line, never as up to date' {
        $r = Get-UpdateCheckOutcome -ExitCode -1978335217 -Lines @('   - ', 'An unexpected error occurred while executing the command:', '0x8a15000f : Data required by the source is missing', '') -Found 0
        $r.State   | Should -Be 'error'
        $r.Message | Should -Be '0x8a15000f : Data required by the source is missing'
    }

    It 'falls back to the first line, then to the exit code' {
        (Get-UpdateCheckOutcome -ExitCode -1 -Lines @('No sources match the given value: x', 'msstore') -Found 0).Message | Should -Be 'No sources match the given value: x'
        (Get-UpdateCheckOutcome -ExitCode -1 -Lines @() -Found 0).Message | Should -Be 'winget exit code 0xFFFFFFFF'
    }

    It 'treats a source failure as an error even when winget exits 0' {
        $r = Get-UpdateCheckOutcome -ExitCode 0 -Lines @('Failed when searching source: winget', 'No installed package found matching input criteria.') -Found 0
        $r.State   | Should -Be 'error'
        $r.Message | Should -Be 'Failed when searching source: winget'
    }

    It 'keeps the list but flags it when winget failed after listing updates' {
        $r = Get-UpdateCheckOutcome -ExitCode 0 -Lines (@('Failed when searching source: msstore') + $table) -Found 1
        $r.State | Should -Be 'partial'
    }
}
