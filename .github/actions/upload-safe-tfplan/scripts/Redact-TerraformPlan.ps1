[CmdletBinding()]
param(
    [string]$PlanFile        = '',
    [string]$OutputPath      = '',
    [string]$RedactionMarker = '[REDACTED]'
)

$Script:SupportedMajorVersion = '1'

function Assert-PlanFormatVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][string]$SupportedMajorVersion
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if (-not ($Plan -is [System.Collections.IDictionary]) -or -not $Plan.Contains('format_version')) {
        throw "Plan is missing 'format_version'; cannot verify compatibility."
    }

    $version = [string]$Plan['format_version']
    if ([string]::IsNullOrWhiteSpace($version)) {
        throw "Plan 'format_version' is empty; cannot verify compatibility."
    }

    $major = ($version -split '\.')[0]
    if ($major -ne $SupportedMajorVersion) {
        throw "Unsupported plan format_version '$version' (major '$major'); this action supports major version '$SupportedMajorVersion' only."
    }
}

function ConvertTo-RedactedValue {
    [CmdletBinding()]
    param(
        [AllowNull()]$Value,
        [AllowNull()]$Mask,
        [string]$Marker = '[REDACTED]'
    )

    if ($Mask -is [bool]) {
        if ($Mask) { return $Marker } else { return ,$Value }
    }

    if ($null -eq $Mask) { return ,$Value }

    if ($Mask -is [System.Collections.IDictionary]) {
        if (-not ($Value -is [System.Collections.IDictionary])) { return ,$Value }
        $result = [ordered]@{}
        foreach ($k in $Value.Keys) {
            if ($Mask.Contains($k)) {
                $result[$k] = ConvertTo-RedactedValue -Value $Value[$k] -Mask $Mask[$k] -Marker $Marker
            } else {
                $result[$k] = $Value[$k]
            }
        }
        return ,$result
    }

    if (($Mask -is [System.Collections.IList]) -and ($Mask -isnot [string])) {
        if (-not (($Value -is [System.Collections.IList]) -and ($Value -isnot [string]))) { return ,$Value }
        $valueList = @($Value)
        $maskList  = @($Mask)
        $result = [System.Collections.Generic.List[object]]::new()
        for ($i = 0; $i -lt $valueList.Count; $i++) {
            if ($i -lt $maskList.Count) {
                $result.Add((ConvertTo-RedactedValue -Value $valueList[$i] -Mask $maskList[$i] -Marker $Marker))
            } else {
                $result.Add($valueList[$i])
            }
        }
        return ,$result.ToArray()
    }

    return ,$Value
}

function ConvertTo-RedactedPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Plan,
        [string]$Marker = '[REDACTED]'
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ($Plan.Contains('resource_changes') -and $Plan['resource_changes']) {
        foreach ($rc in @($Plan['resource_changes'])) {
            if (-not ($rc -is [System.Collections.IDictionary])) { continue }
            if (-not $rc.Contains('change') -or -not ($rc['change'] -is [System.Collections.IDictionary])) { continue }
            $change = $rc['change']
            if ($change.Contains('before') -and $change.Contains('before_sensitive')) {
                $change['before'] = ConvertTo-RedactedValue -Value $change['before'] -Mask $change['before_sensitive'] -Marker $Marker
            }
            if ($change.Contains('after') -and $change.Contains('after_sensitive')) {
                $change['after'] = ConvertTo-RedactedValue -Value $change['after'] -Mask $change['after_sensitive'] -Marker $Marker
            }
        }
    }

    if ($Plan.Contains('output_changes') -and ($Plan['output_changes'] -is [System.Collections.IDictionary])) {
        $outputChanges = $Plan['output_changes']
        foreach ($name in @($outputChanges.Keys)) {
            $oc = $outputChanges[$name]
            if (-not ($oc -is [System.Collections.IDictionary])) { continue }
            $isSensitive = $oc.Contains('sensitive') -and [bool]$oc['sensitive']
            if ($isSensitive) {
                if ($oc.Contains('before')) { $oc['before'] = $Marker }
                if ($oc.Contains('after'))  { $oc['after']  = $Marker }
                continue
            }
            if ($oc.Contains('before') -and $oc.Contains('before_sensitive')) {
                $oc['before'] = ConvertTo-RedactedValue -Value $oc['before'] -Mask $oc['before_sensitive'] -Marker $Marker
            }
            if ($oc.Contains('after') -and $oc.Contains('after_sensitive')) {
                $oc['after'] = ConvertTo-RedactedValue -Value $oc['after'] -Mask $oc['after_sensitive'] -Marker $Marker
            }
        }
    }

    if ($Plan.Contains('planned_values') -and ($Plan['planned_values'] -is [System.Collections.IDictionary])) {
        Invoke-RedactPlannedValues -Container $Plan['planned_values'] -Marker $Marker
    }

    if ($Plan.Contains('prior_state') -and ($Plan['prior_state'] -is [System.Collections.IDictionary])) {
        $priorState = $Plan['prior_state']
        if ($priorState.Contains('values') -and ($priorState['values'] -is [System.Collections.IDictionary])) {
            Invoke-RedactPlannedValues -Container $priorState['values'] -Marker $Marker
        }
    }

    return $Plan
}

function Invoke-RedactPlannedValues {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Operates on the planned_values container, which is a plural by domain.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Container,
        [string]$Marker = '[REDACTED]'
    )

    if (-not ($Container -is [System.Collections.IDictionary])) { return }

    if ($Container.Contains('outputs') -and ($Container['outputs'] -is [System.Collections.IDictionary])) {
        $outputs = $Container['outputs']
        foreach ($name in @($outputs.Keys)) {
            $out = $outputs[$name]
            if (-not ($out -is [System.Collections.IDictionary])) { continue }
            if ($out.Contains('sensitive') -and [bool]$out['sensitive'] -and $out.Contains('value')) {
                $out['value'] = $Marker
            }
        }
    }

    if ($Container.Contains('root_module') -and ($Container['root_module'] -is [System.Collections.IDictionary])) {
        Invoke-RedactModule -Module $Container['root_module'] -Marker $Marker
    }
}

function Invoke-RedactModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Module,
        [string]$Marker = '[REDACTED]'
    )

    if (-not ($Module -is [System.Collections.IDictionary])) { return }

    if ($Module.Contains('resources') -and $Module['resources']) {
        foreach ($r in @($Module['resources'])) {
            if (-not ($r -is [System.Collections.IDictionary])) { continue }
            if ($r.Contains('values') -and $r.Contains('sensitive_values')) {
                $r['values'] = ConvertTo-RedactedValue -Value $r['values'] -Mask $r['sensitive_values'] -Marker $Marker
            }
        }
    }

    if ($Module.Contains('child_modules') -and $Module['child_modules']) {
        foreach ($cm in @($Module['child_modules'])) {
            Invoke-RedactModule -Module $cm -Marker $Marker
        }
    }
}

function Save-RedactedPlanJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][string]$OutputPath
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $json = $Plan | ConvertTo-Json -Depth 100 -Compress
    Set-Content -LiteralPath $OutputPath -Value $json -Encoding UTF8
    $OutputPath
}

# Entry point: runs when invoked as a script, skipped when dot-sourced from tests.
if ($MyInvocation.InvocationName -ne '.') {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ([string]::IsNullOrWhiteSpace($PlanFile)) {
        throw "Required parameter -PlanFile was not provided."
    }
    if (-not (Test-Path -LiteralPath $PlanFile)) {
        throw "Plan file not found: $PlanFile"
    }

    $resolvedPlanFile = (Resolve-Path -LiteralPath $PlanFile).Path

    $output = if ($OutputPath) {
        $OutputPath
    } else {
        $dir  = Split-Path -Parent $resolvedPlanFile
        $base = Split-Path -Leaf  $resolvedPlanFile
        Join-Path -Path $dir -ChildPath "$base.redacted.json"
    }

    $rawJson = & terraform show -json $resolvedPlanFile
    if ($LASTEXITCODE -ne 0) {
        throw "terraform show -json failed with exit code $LASTEXITCODE for plan file: $resolvedPlanFile"
    }

    $plan = $rawJson | ConvertFrom-Json -AsHashtable -Depth 100

    Assert-PlanFormatVersion -Plan $plan -SupportedMajorVersion $Script:SupportedMajorVersion
    $redacted = ConvertTo-RedactedPlan -Plan $plan -Marker $RedactionMarker

    $finalPath = Save-RedactedPlanJson -Plan $redacted -OutputPath $output

    [PSCustomObject]@{
        PlanJsonPath = $finalPath
    }
}
