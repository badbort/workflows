BeforeAll {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    . "$PSScriptRoot/../scripts/Redact-TerraformPlan.ps1"
    $script:fixturesDir = Join-Path -Path $PSScriptRoot -ChildPath 'fixtures'
}

# Snapshot tests verify the redaction end-to-end against realistic plan JSON
# fixtures shaped after the Terraform JSON plan format spec. The expected
# fixture is a checked-in golden file. Set $env:UPDATE_SNAPSHOTS = '1' (e.g.
# `$env:UPDATE_SNAPSHOTS='1'; Invoke-Pester ...`) to regenerate it after an
# intentional behavior change; otherwise the test fails on any drift.
Describe 'ConvertTo-RedactedPlan snapshot' {
    Context 'sample-plan fixture' {
        BeforeAll {
            $script:fixtureName  = 'sample-plan'
            $script:inputPath    = Join-Path -Path $script:fixturesDir -ChildPath "$script:fixtureName.json"
            $script:expectedPath = Join-Path -Path $script:fixturesDir -ChildPath "$script:fixtureName.expected.json"

            $plan = Get-Content -LiteralPath $script:inputPath -Raw |
                ConvertFrom-Json -AsHashtable -Depth 100

            $script:redacted   = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
            # Normalize line endings so the comparison is stable across platforms
            # (ConvertTo-Json uses Environment.NewLine for indented output).
            $script:actualJson = ($script:redacted | ConvertTo-Json -Depth 100) -replace "`r`n", "`n"
        }

        It 'matches the expected redacted JSON snapshot' {
            if ($env:UPDATE_SNAPSHOTS) {
                Set-Content -LiteralPath $script:expectedPath -Value $script:actualJson -Encoding UTF8
                Set-ItResult -Inconclusive -Because 'snapshot updated; rerun without UPDATE_SNAPSHOTS to verify'
                return
            }

            Test-Path -LiteralPath $script:expectedPath | Should -BeTrue -Because "expected snapshot must exist at $script:expectedPath"

            # Round-trip the expected file through ConvertFrom/To-Json with the same
            # settings so trailing whitespace or line endings on disk don't break the
            # comparison — the serialized form is the canonical surface we test.
            $expectedJson = (Get-Content -LiteralPath $script:expectedPath -Raw |
                ConvertFrom-Json -AsHashtable -Depth 100 |
                ConvertTo-Json -Depth 100) -replace "`r`n", "`n"

            $script:actualJson | Should -Be $expectedJson -Because 'redacted plan must match the checked-in golden snapshot'
        }

        It 'leaves no original sensitive value (<secret>) in the redacted output' -ForEach @(
            @{ secret = 'hunter2-the-real-password' }
            @{ secret = 'sk-live-VERY-SECRET-VALUE' }
            @{ secret = 'sk-test-OLD-SECRET-VALUE' }
            @{ secret = 'DefEndpoint=AccountKey=zzzzz-PRIMARY-KEY-zzzzz' }
            @{ secret = 'DefEndpoint=AccountKey=yyyyy-SECONDARY-KEY-yyyyy' }
        ) {
            $script:actualJson.Contains($secret) | Should -BeFalse -Because "secret '$secret' must be redacted"
        }

        It 'preserves non-sensitive value (<expected>) in the redacted output' -ForEach @(
            @{ expected = 'examplestg' }
            @{ expected = 'eastus' }
            @{ expected = 'https://api.example.com' }
            @{ expected = 'api-key' }
            @{ expected = 'managed_by' }
            @{ expected = '/subscriptions/xxx/resourceGroups/example/providers/Microsoft.KeyVault' }
        ) {
            $script:actualJson.Contains($expected) | Should -BeTrue -Because "non-sensitive value '$expected' must not be over-redacted"
        }
    }
}
