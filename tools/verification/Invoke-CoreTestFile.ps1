[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $TestPath
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

# No dependency resolution or network access here. The caller prepares Core's
# independent package config and captures the resolved lockfile before execution.
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$target = $TestPath.Replace('\', '/')
if ($target -cnotmatch '^test/(?:(?:[A-Za-z0-9_-]+/)*stage[0-9]+[A-Za-z0-9_]*_test\.dart|all_tests\.dart|wave2_contracts_test\.dart)$') {
    throw 'Only a tracked Core stage test or legacy harness is allowed.'
}
$relative = "packages/ventio_core/$target"
$tracked = @(& git -C $repo ls-files --error-unmatch -- $relative)
if ($LASTEXITCODE -ne 0 -or $tracked.Count -ne 1 -or $tracked[0] -cne $relative) {
    throw 'The requested test is not a tracked Core file.'
}
$core = Join-Path $repo 'packages/ventio_core'
$config = Join-Path $core '.dart_tool/package_config.json'
if (-not (Test-Path -LiteralPath $config -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $core 'pubspec.lock') -PathType Leaf)) {
    throw 'Resolve Core dependencies before running this test.'
}

Push-Location $core
try {
    if (Select-String -LiteralPath $target -Pattern 'package:test/' -SimpleMatch -Quiet) {
        Write-Host "[CORE-RUNNER] package:test $target"
        & dart test --reporter expanded --concurrency=1 $target
    } else {
        Write-Host "[CORE-RUNNER] executable harness $target"
        & dart "--packages=$config" $target
    }
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $code
