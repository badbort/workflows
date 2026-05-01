BeforeAll {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    . "$PSScriptRoot/../scripts/Build-Attributes.ps1"
}

Describe 'Build-OtelResourceAttributes' {
    Context 'when no inputs are provided' {
        It 'returns empty attributes and HasAppSettings false' {
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false

            $result.Attributes     | Should -BeNullOrEmpty
            $result.Joined         | Should -Be ''
            $result.AppSetting     | Should -Be 'OTEL_RESOURCE_ATTRIBUTES='
            $result.HasAppSettings | Should -BeFalse
        }
    }

    Context 'additional attributes parsing' {
        It 'accepts a single attribute' {
            $result = Build-OtelResourceAttributes `
                -IncludeGithubAttributes $false `
                -AdditionalAttributes 'service.name=api'

            $result.Joined         | Should -Be 'service.name=api'
            $result.HasAppSettings | Should -BeTrue
        }

        It 'joins multiple newline-separated attributes with commas' {
            $attrs = "service.name=api`nservice.version=1.2.3`ndeployment.environment=prod"
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false -AdditionalAttributes $attrs

            $result.Joined | Should -Be 'service.name=api,service.version=1.2.3,deployment.environment=prod'
        }

        It 'trims whitespace around each attribute' {
            $attrs = "  service.name=api  `n`t service.version=1.0 `t"
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false -AdditionalAttributes $attrs

            $result.Joined | Should -Be 'service.name=api,service.version=1.0'
        }

        It 'skips empty lines' {
            $attrs = "service.name=api`n`n`nservice.version=1.0`n"
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false -AdditionalAttributes $attrs

            $result.Joined | Should -Be 'service.name=api,service.version=1.0'
        }

        It 'handles CRLF line endings' {
            $attrs = "a=1`r`nb=2"
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false -AdditionalAttributes $attrs

            $result.Joined | Should -Be 'a=1,b=2'
        }
    }

    Context 'github attributes' {
        It 'emits five github-derived attributes when enabled' {
            $result = Build-OtelResourceAttributes `
                -IncludeGithubAttributes $true `
                -GithubSha        'abc123' `
                -GithubRepository 'acme/widgets' `
                -GithubRunId      '42' `
                -GithubRef        'refs/heads/main'

            $result.Attributes | Should -HaveCount 5
            $result.Attributes | Should -Contain 'vcs.ref.head.revision=abc123'
            $result.Attributes | Should -Contain 'vcs.repository.url.full=https://github.com/acme/widgets'
            $result.Attributes | Should -Contain 'vcs.ref.head.name=refs/heads/main'
            $result.Attributes | Should -Contain 'cicd.pipeline.run.id=42'
            $result.Attributes | Should -Contain 'cicd.pipeline.run.url.full=https://github.com/acme/widgets/actions/runs/42'
        }

        It 'omits github-derived attributes when disabled' {
            $result = Build-OtelResourceAttributes `
                -IncludeGithubAttributes $false `
                -GithubSha        'abc123' `
                -GithubRepository 'acme/widgets' `
                -GithubRunId      '42' `
                -GithubRef        'refs/heads/main' `
                -AdditionalAttributes 'service.name=api'

            $result.Attributes | Should -HaveCount 1
            $result.Attributes[0] | Should -Be 'service.name=api'
        }

        It 'appends additional attributes after github attributes' {
            $result = Build-OtelResourceAttributes `
                -IncludeGithubAttributes $true `
                -GithubSha 'x' -GithubRepository 'o/r' -GithubRunId '1' -GithubRef 'refs/heads/main' `
                -AdditionalAttributes 'service.name=api'

            $result.Attributes | Should -HaveCount 6
            $result.Attributes[-1] | Should -Be 'service.name=api'
        }
    }

    Context 'AppSetting formatting' {
        It 'prefixes joined attributes with OTEL_RESOURCE_ATTRIBUTES=' {
            $result = Build-OtelResourceAttributes -IncludeGithubAttributes $false -AdditionalAttributes 'k=v'

            $result.AppSetting | Should -Be 'OTEL_RESOURCE_ATTRIBUTES=k=v'
        }
    }
}

Describe 'Save-OtelAttributesFile' {
    BeforeEach {
        $script:tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "pester-$(New-Guid)"
        New-Item -ItemType Directory -Path $script:tempDir | Out-Null
    }

    AfterEach {
        if ($script:tempDir -and (Test-Path $script:tempDir)) {
            Remove-Item -Path $script:tempDir -Recurse -Force
        }
    }

    It 'writes JSON with an OTEL_RESOURCE_ATTRIBUTES key' {
        $path = Save-OtelAttributesFile -Joined 'a=1,b=2' -WorkspacePath $script:tempDir

        Test-Path $path | Should -BeTrue
        $content = Get-Content -Path $path -Raw | ConvertFrom-Json
        $content.OTEL_RESOURCE_ATTRIBUTES | Should -Be 'a=1,b=2'
    }

    It 'returns the full path to the created file' {
        $path = Save-OtelAttributesFile -Joined 'x=y' -WorkspacePath $script:tempDir

        $path | Should -Be (Join-Path -Path $script:tempDir -ChildPath 'otel-resource-attributes.json')
    }

    It 'honors a custom OutputFileName' {
        $path = Save-OtelAttributesFile -Joined 'x=y' -WorkspacePath $script:tempDir -OutputFileName 'custom.json'

        $path | Should -Be (Join-Path -Path $script:tempDir -ChildPath 'custom.json')
        Test-Path $path | Should -BeTrue
    }

    It 'accepts an empty joined string' {
        $path = Save-OtelAttributesFile -Joined '' -WorkspacePath $script:tempDir

        $content = Get-Content -Path $path -Raw | ConvertFrom-Json
        $content.OTEL_RESOURCE_ATTRIBUTES | Should -Be ''
    }
}
