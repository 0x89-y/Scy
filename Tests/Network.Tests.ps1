# Pester 5 tests for the Network tab's pure helpers (hosts file encoding, SSH key
# file names). Run with Tests\Invoke-ScyChecks.ps1, like Scy.Tests.ps1.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
}

Describe 'Hosts file encoding' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Hosts.ps1' -Function 'Test-HostsIp', 'Get-HostsFileEncoding', 'Read-HostsFile', 'ConvertTo-HostsFileLines')))
        $hostsPath = Join-Path $TestDrive 'hosts'
        # "# caf<e-acute>" + CRLF + "127.0.0.1 a" + CRLF, in the encoding under test
        $text = "# caf$([char]0xE9)`r`n127.0.0.1 a`r`n"
    }

    It 'detects <Name>' -ForEach @(
        @{ Name = 'UTF-8 with BOM';    Bytes = [byte[]](0xEF, 0xBB, 0xBF, 0x41); Type = 'UTF8Encoding';    Preamble = 3 }
        @{ Name = 'UTF-16 LE BOM';     Bytes = [byte[]](0xFF, 0xFE, 0x41, 0x00); Type = 'UnicodeEncoding'; Preamble = 2 }
        @{ Name = 'UTF-8 without BOM'; Bytes = [byte[]](0x63, 0xC3, 0xA9);       Type = 'UTF8Encoding';    Preamble = 0 }
        @{ Name = 'plain ASCII';       Bytes = [byte[]](0x41, 0x42);             Type = 'UTF8Encoding';    Preamble = 0 }
    ) {
        $enc = Get-HostsFileEncoding $Bytes
        $enc.GetType().Name | Should -Be $Type
        $enc.GetPreamble().Length | Should -Be $Preamble
    }

    It 'falls back to the ANSI code page for bytes that are not valid UTF-8' {
        (Get-HostsFileEncoding ([byte[]](0x63, 0x61, 0x66, 0xE9))).CodePage | Should -Be ([System.Text.Encoding]::Default.CodePage)
    }

    It 'reads and writes back <Name> byte for byte' -ForEach @(
        @{ Name = 'ANSI';           Encoding = [System.Text.Encoding]::Default }
        @{ Name = 'UTF-8';          Encoding = (New-Object System.Text.UTF8Encoding($false)) }
        @{ Name = 'UTF-8 with BOM'; Encoding = (New-Object System.Text.UTF8Encoding($true)) }
        @{ Name = 'UTF-16 LE';      Encoding = (New-Object System.Text.UnicodeEncoding($false, $true)) }
    ) {
        $original = [byte[]]($Encoding.GetPreamble() + $Encoding.GetBytes($text))
        [System.IO.File]::WriteAllBytes($hostsPath, $original)

        $lines = Read-HostsFile
        $lines[0].Raw | Should -Be "# caf$([char]0xE9)"
        $lines[1].IsEntry | Should -BeTrue

        [System.IO.File]::WriteAllLines($hostsPath, [string[]]@(ConvertTo-HostsFileLines $lines), (Get-HostsFileEncoding $original))
        [System.IO.File]::ReadAllBytes($hostsPath) | Should -Be $original
    }
}

Describe 'SSH key file names' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-SSH.ps1' -Function 'Test-SSHKeyFileName')))
    }

    It '<Name> -> <Expected>' -ForEach @(
        @{ Name = 'id_ed25519';        Expected = $true }
        @{ Name = 'work.key';          Expected = $true }
        @{ Name = '..';                Expected = $false }
        @{ Name = '..\evil';           Expected = $false }
        @{ Name = 'a..b';              Expected = $false }
        @{ Name = 'sub/key';           Expected = $false }
        @{ Name = 'sub\key';           Expected = $false }
        @{ Name = 'C:key';             Expected = $false }
        @{ Name = ' leading';          Expected = $false }
        @{ Name = '';                  Expected = $false }
    ) {
        Test-SSHKeyFileName $Name | Should -Be $Expected
    }
}

Describe 'DNS switcher: current DNS text' {
    BeforeAll {
        . ([scriptblock]::Create((Get-ScySource 'Tabs\Tab-Network.ps1' -Function 'Split-DnsDisplay')))
    }

    It 'splits IPv4, IPv6 and the DoH marker' {
        $d = Split-DnsDisplay '1.1.1.1, 1.0.0.1, 2606:4700:4700::1111  [DoH]'
        $d.Kind | Should -Be 'Static'
        $d.V4   | Should -Be @('1.1.1.1', '1.0.0.1')
        $d.V6   | Should -Be @('2606:4700:4700::1111')
        $d.DoH  | Should -BeTrue
    }

    It 'plain servers have DoH off' {
        $d = Split-DnsDisplay '8.8.8.8'
        $d.V4 | Should -Be @('8.8.8.8'); $d.V6.Count | Should -Be 0; $d.DoH | Should -BeFalse
    }

    It '<Text> -> <Kind>' -ForEach @(
        @{ Text = 'DHCP (Automatic)'; Kind = 'Dhcp' }
        @{ Text = 'Unknown';          Kind = 'Unknown' }
        @{ Text = '';                 Kind = 'Unknown' }
    ) {
        (Split-DnsDisplay $Text).Kind | Should -Be $Kind
    }
}
