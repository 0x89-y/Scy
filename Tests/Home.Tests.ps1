# Pester 5 tests for the Home tab's pure logic (Tabs\Tab-Home.ps1).

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Home.ps1' -Variable '$script:homeDot' -Function @(
        'ConvertFrom-ScyHomeTime', 'Format-ScyHomeDay', 'Format-ScyHomeAgo', 'Format-ScyUptime',
        'Format-ScyHomeSize', 'Get-ScyHomeAttention', 'Read-ScyHomeFile'))))
    function Write-ScyLog { param($Message, $Level) }
    $Now = [datetime]'2026-12-01T12:00:00'
}

Describe 'Home formatting' {
    It 'names the day relative to now' {
        Format-ScyHomeDay $Now.AddHours(-2) $Now | Should -Be 'Today'
        Format-ScyHomeDay $Now.AddDays(-1) $Now  | Should -Be 'Yesterday'
        Format-ScyHomeDay ([datetime]'2026-11-27T09:00:00') $Now | Should -Be 'Fri'
        Format-ScyHomeDay ([datetime]'2026-10-03T09:00:00') $Now | Should -Be '3 Oct'
        Format-ScyHomeDay ([datetime]'2025-10-03T09:00:00') $Now | Should -Be '3 Oct 2025'
    }
    It 'formats elapsed time' {
        Format-ScyHomeAgo $Now.AddSeconds(-20) $Now | Should -Be 'just now'
        Format-ScyHomeAgo $Now.AddMinutes(-5) $Now  | Should -Be '5 min ago'
        Format-ScyHomeAgo $Now.AddHours(-2) $Now    | Should -Be '2 h ago'
        Format-ScyHomeAgo $Now.AddDays(-3) $Now     | Should -Be '3 d ago'
    }
    It 'formats uptime and sizes' {
        Format-ScyUptime ([timespan]::new(3, 4, 10, 0)) | Should -Be '3 d 4 h'
        Format-ScyUptime ([timespan]::new(0, 2, 5, 0))  | Should -Be '2 h 5 min'
        Format-ScyHomeSize 3650722201 | Should -Be '3.4 GB'
        Format-ScyHomeSize 524288000  | Should -Be '500 MB'
    }
    It 'reads back the round-trip timestamps it writes' {
        $t = Get-Date
        (ConvertFrom-ScyHomeTime $t.ToString('o')) | Should -Be $t
        ConvertFrom-ScyHomeTime 'garbage' | Should -BeNullOrEmpty
    }
}

Describe 'Get-ScyHomeAttention' {
    It 'shows nothing without facts' {
        @(Get-ScyHomeAttention -Facts @{} -Now $Now).Count | Should -Be 0
    }
    It 'hides zero facts' {
        $facts = @{ updates = @{ Count = 0; At = $Now.ToString('o') }; cleanup = @{ Bytes = 0; At = $Now.ToString('o') } }
        @(Get-ScyHomeAttention -Facts $facts -Now $Now).Count | Should -Be 0
    }
    It 'builds the updates and cleanup rows' {
        $facts = @{
            updates = @{ Count = 4; Names = @('Firefox', '7-Zip', 'VLC', 'PowerToys'); At = $Now.AddHours(-2).ToString('o') }
            cleanup = @{ Bytes = 3650722201; At = $Now.ToString('o') }
        }
        $rows = @(Get-ScyHomeAttention -Facts $facts -Now $Now)
        $rows.Count | Should -Be 2
        $rows[0].Title   | Should -Be '4 app updates available'
        $rows[0].Detail  | Should -Match '^Checked 2 h ago .+Firefox, 7-Zip, VLC, PowerToys$'
        $rows[0].Primary | Should -BeTrue
        $rows[1].Title   | Should -Be 'Cleanup could free about 3.4 GB'
        @($rows | Where-Object { $_.Primary }).Count | Should -Be 1
    }
    It 'holds back tweak rows until logon/boot times are known' {
        $facts = @{ tweaks = @{ PendingSignOut = @('Disable mouse acceleration'); At = $Now.ToString('o') } }
        @(Get-ScyHomeAttention -Facts $facts -Now $Now).Count | Should -Be 0
    }
    It 'shows pending tweaks recorded during this logon' {
        $facts = @{ tweaks = @{ PendingSignOut = @('Disable mouse acceleration'); At = $Now.AddMinutes(-10).ToString('o') } }
        $rows = @(Get-ScyHomeAttention -Facts $facts -Now $Now -LogonTime $Now.AddHours(-1) -BootTime $Now.AddHours(-2))
        $rows[0].Title  | Should -Be '1 tweak takes effect after you sign out'
        $rows[0].Detail | Should -Be 'Disable mouse acceleration'
    }
    It 'drops sign-out tweaks after a new logon but keeps reboot ones until a restart' {
        $at    = $Now.AddHours(-3).ToString('o')
        $facts = @{ tweaks = @{ PendingSignOut = @('A'); PendingReboot = @('B', 'C'); At = $at } }
        $rows = @(Get-ScyHomeAttention -Facts $facts -Now $Now -LogonTime $Now.AddHours(-1) -BootTime $Now.AddDays(-1))
        $rows[0].Title | Should -Be '2 tweaks take effect after you restart'
        @(Get-ScyHomeAttention -Facts $facts -Now $Now -LogonTime $Now.AddHours(-1) -BootTime $Now.AddHours(-1)).Count | Should -Be 0
    }
}

Describe 'Read-ScyHomeFile' {
    It 'returns defaults when the file is missing' {
        $s = Read-ScyHomeFile (Join-Path $TestDrive 'none.json')
        $s.Facts.Count  | Should -Be 0
        $s.Recent.Count | Should -Be 0
        $s.Pins         | Should -BeNullOrEmpty
    }
    It 'reads facts, recent entries and pins' {
        $p = Join-Path $TestDrive 'home.json'
        '{"Facts":{"cleanup":{"Bytes":1024,"At":"2026-12-01T10:00:00.0000000+01:00"}},"Recent":[{"Title":"SFC scan","Detail":"ok","Kind":"ok","At":"x"}],"Pins":[]}' | Set-Content $p
        $s = Read-ScyHomeFile $p
        $s.Facts['cleanup']['Bytes'] | Should -Be 1024
        $s.Recent[0].Title | Should -Be 'SFC scan'
        $s.Pins.Count      | Should -Be 0
        $null -eq $s.Pins  | Should -BeFalse
    }
    It 'keeps the default pins when they were saved as null (never edited)' {
        $p = Join-Path $TestDrive 'nullpins.json'
        '{"Facts":{},"Recent":[],"Pins":null}' | Set-Content $p
        $null -eq (Read-ScyHomeFile $p).Pins | Should -BeTrue
    }
    It 'moves a corrupt file aside and starts fresh' {
        $p = Join-Path $TestDrive 'bad.json'
        '{ not json' | Set-Content $p
        $s = Read-ScyHomeFile $p
        $s.Recent.Count | Should -Be 0
        Test-Path $p    | Should -BeFalse
        @(Get-ChildItem $TestDrive -Filter 'bad.json.corrupt-*').Count | Should -Be 1
    }
}
