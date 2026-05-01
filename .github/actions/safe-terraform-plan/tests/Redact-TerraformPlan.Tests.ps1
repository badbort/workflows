BeforeAll {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    . "$PSScriptRoot/../scripts/Redact-TerraformPlan.ps1"
}

Describe 'Assert-PlanFormatVersion' {
    It 'passes when major version matches 1.x' -ForEach @(
        @{ version = '1'     }
        @{ version = '1.0'   }
        @{ version = '1.2'   }
        @{ version = '1.999' }
    ) {
        $plan = [ordered]@{ format_version = $version }
        { Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion '1' } | Should -Not -Throw
    }

    It 'throws when major version differs from 1.x' -ForEach @(
        @{ version = '0'    }
        @{ version = '0.9'  }
        @{ version = '2'    }
        @{ version = '2.0'  }
        @{ version = '10.0' }
    ) {
        $plan = [ordered]@{ format_version = $version }
        { Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion '1' } | Should -Throw
    }

    It 'error message names both versions when major differs' {
        $plan = [ordered]@{ format_version = '2.0' }
        $err = $null
        try {
            Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion '1'
        } catch {
            $err = $_.Exception.Message
        }
        $err | Should -Not -BeNullOrEmpty
        $err | Should -Match '2\.0'
        $err | Should -Match "'1'"
    }

    It 'throws when format_version is missing' {
        $plan = [ordered]@{ terraform_version = '1.6.0' }
        { Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion '1' } | Should -Throw
    }

    It 'throws when format_version is empty' {
        $plan = [ordered]@{ format_version = '' }
        { Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion '1' } | Should -Throw
    }
}

Describe 'ConvertTo-RedactedValue' {
    Context 'scalars' {
        It 'redacts when mask is true' {
            ConvertTo-RedactedValue -Value 'secret' -Mask $true -Marker 'X' | Should -Be 'X'
        }

        It 'preserves value when mask is false' {
            ConvertTo-RedactedValue -Value 'public' -Mask $false -Marker 'X' | Should -Be 'public'
        }

        It 'preserves value when mask is null' {
            ConvertTo-RedactedValue -Value 'public' -Mask $null -Marker 'X' | Should -Be 'public'
        }
    }

    Context 'objects' {
        It 'redacts only flagged keys' {
            $value  = [ordered]@{ name = 'api'; password = 'p@ss' }
            $mask   = [ordered]@{ password = $true }
            $result = ConvertTo-RedactedValue -Value $value -Mask $mask -Marker '[REDACTED]'

            $result['name']     | Should -Be 'api'
            $result['password'] | Should -Be '[REDACTED]'
        }

        It 'recurses into nested objects' {
            $value = [ordered]@{
                meta = [ordered]@{ key = 'k1'; secret = 'sss' }
                tag  = 'public'
            }
            $mask   = [ordered]@{ meta = [ordered]@{ secret = $true } }
            $result = ConvertTo-RedactedValue -Value $value -Mask $mask -Marker '[REDACTED]'

            $result['tag']             | Should -Be 'public'
            $result['meta']['key']     | Should -Be 'k1'
            $result['meta']['secret']  | Should -Be '[REDACTED]'
        }

        It 'preserves keys not present in mask' {
            $value  = [ordered]@{ a = 1; b = 2; c = 3 }
            $mask   = [ordered]@{ b = $true }
            $result = ConvertTo-RedactedValue -Value $value -Mask $mask -Marker 'X'

            $result['a'] | Should -Be 1
            $result['b'] | Should -Be 'X'
            $result['c'] | Should -Be 3
        }

        It 'ignores mask keys not present in value' {
            $value  = [ordered]@{ a = 1 }
            $mask   = [ordered]@{ b = $true }
            $result = ConvertTo-RedactedValue -Value $value -Mask $mask -Marker 'X'

            $result['a']         | Should -Be 1
            $result.Contains('b') | Should -BeFalse
        }
    }

    Context 'arrays' {
        It 'redacts elements element-wise' {
            $result = ConvertTo-RedactedValue -Value @('a', 'b', 'c') -Mask @($true, $false, $true) -Marker 'X'

            $result            | Should -HaveCount 3
            $result[0]         | Should -Be 'X'
            $result[1]         | Should -Be 'b'
            $result[2]         | Should -Be 'X'
        }

        It 'recurses into objects within arrays' {
            $value = @(
                [ordered]@{ name = 'one'; secret = 's1' },
                [ordered]@{ name = 'two'; secret = 's2' }
            )
            $mask = @(
                [ordered]@{ secret = $true },
                [ordered]@{ secret = $false }
            )
            $result = ConvertTo-RedactedValue -Value $value -Mask $mask -Marker 'X'

            $result[0]['name']   | Should -Be 'one'
            $result[0]['secret'] | Should -Be 'X'
            $result[1]['name']   | Should -Be 'two'
            $result[1]['secret'] | Should -Be 's2'
        }
    }
}

Describe 'ConvertTo-RedactedPlan' {
    It 'redacts sensitive values in resource_changes.change.after' {
        $plan = [ordered]@{
            format_version   = '1.2'
            resource_changes = @(
                [ordered]@{
                    address = 'azurerm_key_vault_secret.example'
                    change  = [ordered]@{
                        before           = $null
                        before_sensitive = $false
                        after            = [ordered]@{ name = 'my-secret'; value = 'super-secret-password' }
                        after_sensitive  = [ordered]@{ value = $true }
                    }
                }
            )
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
        $change = $result['resource_changes'][0]['change']

        $change['after']['name']  | Should -Be 'my-secret'
        $change['after']['value'] | Should -Be '[REDACTED]'
    }

    It 'redacts sensitive values in resource_changes.change.before' {
        $plan = [ordered]@{
            format_version   = '1.2'
            resource_changes = @(
                [ordered]@{
                    change = [ordered]@{
                        before           = [ordered]@{ name = 'foo'; password = 'p@ss' }
                        before_sensitive = [ordered]@{ password = $true }
                        after            = $null
                        after_sensitive  = $false
                    }
                }
            )
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
        $before = $result['resource_changes'][0]['change']['before']

        $before['name']     | Should -Be 'foo'
        $before['password'] | Should -Be '[REDACTED]'
    }

    It 'redacts before and after when output_changes.sensitive is true' {
        $plan = [ordered]@{
            format_version = '1.2'
            output_changes = [ordered]@{
                connection_string = [ordered]@{
                    sensitive = $true
                    before    = 'old-connection-string'
                    after     = 'new-connection-string'
                }
            }
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
        $oc = $result['output_changes']['connection_string']

        $oc['before'] | Should -Be '[REDACTED]'
        $oc['after']  | Should -Be '[REDACTED]'
    }

    It 'leaves non-sensitive output_changes untouched' {
        $plan = [ordered]@{
            format_version = '1.2'
            output_changes = [ordered]@{
                public_url = [ordered]@{
                    sensitive = $false
                    before    = $null
                    after     = 'https://example.com'
                }
            }
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'

        $result['output_changes']['public_url']['after'] | Should -Be 'https://example.com'
    }

    It 'redacts sensitive values in planned_values.root_module.resources' {
        $plan = [ordered]@{
            format_version = '1.2'
            planned_values = [ordered]@{
                root_module = [ordered]@{
                    resources = @(
                        [ordered]@{
                            address          = 'azurerm_key_vault_secret.foo'
                            values           = [ordered]@{ name = 'foo'; value = 'super-secret' }
                            sensitive_values = [ordered]@{ value = $true }
                        }
                    )
                }
            }
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
        $resource = $result['planned_values']['root_module']['resources'][0]

        $resource['values']['name']  | Should -Be 'foo'
        $resource['values']['value'] | Should -Be '[REDACTED]'
    }

    It 'recurses into planned_values.root_module.child_modules' {
        $plan = [ordered]@{
            format_version = '1.2'
            planned_values = [ordered]@{
                root_module = [ordered]@{
                    child_modules = @(
                        [ordered]@{
                            address   = 'module.kv'
                            resources = @(
                                [ordered]@{
                                    values           = [ordered]@{ name = 'inner'; value = 's' }
                                    sensitive_values = [ordered]@{ value = $true }
                                }
                            )
                        }
                    )
                }
            }
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'
        $inner  = $result['planned_values']['root_module']['child_modules'][0]['resources'][0]

        $inner['values']['name']  | Should -Be 'inner'
        $inner['values']['value'] | Should -Be '[REDACTED]'
    }

    It 'redacts planned_values.outputs.value when sensitive is true' {
        $plan = [ordered]@{
            format_version = '1.2'
            planned_values = [ordered]@{
                outputs = [ordered]@{
                    api_key = [ordered]@{ sensitive = $true;  value = 'sk-live-1234' }
                    region  = [ordered]@{ sensitive = $false; value = 'eastus' }
                }
            }
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'

        $result['planned_values']['outputs']['api_key']['value'] | Should -Be '[REDACTED]'
        $result['planned_values']['outputs']['region']['value']  | Should -Be 'eastus'
    }

    It 'leaves a plan with no sensitive flags untouched' {
        $plan = [ordered]@{
            format_version   = '1.2'
            resource_changes = @(
                [ordered]@{
                    change = [ordered]@{
                        before           = $null
                        before_sensitive = $false
                        after            = [ordered]@{ name = 'public' }
                        after_sensitive  = $false
                    }
                }
            )
        }

        $result = ConvertTo-RedactedPlan -Plan $plan -Marker '[REDACTED]'

        $result['resource_changes'][0]['change']['after']['name'] | Should -Be 'public'
    }
}

Describe 'Save-RedactedPlanJson' {
    BeforeEach {
        $script:tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "pester-$(New-Guid)"
        New-Item -ItemType Directory -Path $script:tempDir | Out-Null
    }

    AfterEach {
        if ($script:tempDir -and (Test-Path $script:tempDir)) {
            Remove-Item -Path $script:tempDir -Recurse -Force
        }
    }

    It 'writes JSON to the given path' {
        $plan   = [ordered]@{ format_version = '1.2'; data = 'x' }
        $output = Join-Path -Path $script:tempDir -ChildPath 'plan.json'

        Save-RedactedPlanJson -Plan $plan -OutputPath $output | Out-Null

        Test-Path $output | Should -BeTrue
    }

    It 'returns the output path' {
        $plan   = [ordered]@{ format_version = '1.2' }
        $output = Join-Path -Path $script:tempDir -ChildPath 'plan.json'

        $result = Save-RedactedPlanJson -Plan $plan -OutputPath $output
        $result | Should -Be $output
    }

    It 'round-trips through JSON' {
        $plan   = [ordered]@{ format_version = '1.2'; key = 'value'; nested = [ordered]@{ inner = 42 } }
        $output = Join-Path -Path $script:tempDir -ChildPath 'plan.json'

        Save-RedactedPlanJson -Plan $plan -OutputPath $output | Out-Null
        $loaded = Get-Content -LiteralPath $output -Raw | ConvertFrom-Json -AsHashtable -Depth 100

        $loaded['format_version']    | Should -Be '1.2'
        $loaded['key']               | Should -Be 'value'
        $loaded['nested']['inner']   | Should -Be 42
    }
}
