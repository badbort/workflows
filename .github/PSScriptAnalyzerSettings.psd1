@{
    # Severities that are surfaced; lint job fails on Error or Warning.
    Severity = @('Error', 'Warning')

    # Rules excluded project-wide. Add here only with a clear justification.
    ExcludeRules = @(
        # Action and entry-point scripts use Write-Host intentionally to surface
        # output in CI logs; informational, not state-changing.
        'PSAvoidUsingWriteHost',

        # Legacy PS5-era rule. PowerShell 7 reads BOM-less UTF-8 fine, and our
        # toolchain (pwsh-only) is consistent. The rule fires on any file with
        # non-ASCII characters (e.g. an em-dash in a comment) and adds noise
        # without preventing real bugs.
        'PSUseBOMForUnicodeEncodedFile'
    )
}
