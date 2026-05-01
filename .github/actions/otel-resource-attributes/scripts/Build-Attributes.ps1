[CmdletBinding()]
param(
    [string]$AdditionalAttributes    = '',
    [bool]  $IncludeGithubAttributes = $true,
    [string]$WorkspacePath           = '',
    [string]$GithubSha               = "$env:GITHUB_SHA",
    [string]$GithubRepository        = "$env:GITHUB_REPOSITORY",
    [string]$GithubRunId             = "$env:GITHUB_RUN_ID",
    [string]$GithubRef               = "$env:GITHUB_REF",
    [string]$OutputFileName          = 'otel-resource-attributes.json'
)

function Build-OtelResourceAttributes {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Builds a collection of attributes; plural noun is the domain term.')]
    [CmdletBinding()]
    param(
        [string]$AdditionalAttributes    = '',
        [bool]  $IncludeGithubAttributes = $true,
        [string]$GithubSha               = '',
        [string]$GithubRepository        = '',
        [string]$GithubRunId             = '',
        [string]$GithubRef               = ''
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $attrs = @()

    if ($IncludeGithubAttributes) {
        $repoUrl = "https://github.com/$GithubRepository"
        $runUrl  = "https://github.com/$GithubRepository/actions/runs/$GithubRunId"

        $attrs += "vcs.ref.head.revision=$GithubSha"
        $attrs += "vcs.repository.url.full=$repoUrl"
        $attrs += "vcs.ref.head.name=$GithubRef"
        $attrs += "cicd.pipeline.run.id=$GithubRunId"
        $attrs += "cicd.pipeline.run.url.full=$runUrl"
    }

    if (-not [string]::IsNullOrWhiteSpace($AdditionalAttributes)) {
        $AdditionalAttributes -split "[\r\n]+" | ForEach-Object {
            $line = $_.Trim()
            if ($line) { $attrs += $line }
        }
    }

    $joined = $attrs -join ','

    [PSCustomObject]@{
        Attributes     = $attrs
        Joined         = $joined
        AppSetting     = "OTEL_RESOURCE_ATTRIBUTES=$joined"
        HasAppSettings = -not [string]::IsNullOrWhiteSpace($joined)
    }
}

function Save-OtelAttributesFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Joined,
        [Parameter(Mandatory)][string]$WorkspacePath,
        [string]$OutputFileName = 'otel-resource-attributes.json'
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $outputFilePath = Join-Path -Path $WorkspacePath -ChildPath $OutputFileName
    $json = @{ OTEL_RESOURCE_ATTRIBUTES = $Joined } | ConvertTo-Json -Compress
    Set-Content -Path $outputFilePath -Value $json -Encoding UTF8
    $outputFilePath
}

# Entry point: runs when invoked as a script, skipped when dot-sourced from tests.
if ($MyInvocation.InvocationName -ne '.') {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $workspace = if ($WorkspacePath) { $WorkspacePath } else { (Get-Location).Path }

    $result = Build-OtelResourceAttributes `
        -AdditionalAttributes    $AdditionalAttributes `
        -IncludeGithubAttributes $IncludeGithubAttributes `
        -GithubSha               $GithubSha `
        -GithubRepository        $GithubRepository `
        -GithubRunId             $GithubRunId `
        -GithubRef               $GithubRef

    $filePath = Save-OtelAttributesFile `
        -Joined         $result.Joined `
        -WorkspacePath  $workspace `
        -OutputFileName $OutputFileName

    [PSCustomObject]@{
        Joined          = $result.Joined
        AppSetting      = $result.AppSetting
        HasAppSettings  = $result.HasAppSettings
        AppSettingsFile = $filePath
    }
}
