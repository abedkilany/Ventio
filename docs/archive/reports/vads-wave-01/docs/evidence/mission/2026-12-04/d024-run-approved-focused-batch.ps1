# D-024 focused evidence completion; generated from the exact 26-case unproven queue.
# Owner approved running the entire outstanding 26-selector queue locally. No comprehensive suite.
# No dependencies are updated. No full suite, no merge, no push.
$ErrorActionPreference = 'Stop'
$expected = '280907fe26ef944c4406c1ffa8d43c6d78513fb7'
$actual = (git rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $actual -ne $expected) { throw "Wrong candidate: $actual" }
if (-not (Test-Path 'pubspec.yaml') -or -not (Test-Path 'test/security/stage054_condition_authorization_refresh_test.dart')) { throw 'Run from packages/ventio_native_client in Ventio-D024' }
$dirty = @(git status --porcelain --untracked-files=no)
if ($dirty.Count -gt 0) { $dirty; throw 'Tracked files changed; do not run against a different tree. Send git status to Lead.' }
$logRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('Ventio-D024-focused-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $logRoot | Out-Null
$groups = @(
  @{ Path = 'test/security/stage044_direct_navigation_permissions_test.dart'; Names = @('S044-REVOKE01 clears an open saved report after same-member records.read revocation on resume', 'S044-NAV01 unknown or removed section IDs keep the safe route selected', 'S044-CACHE01 removing the selected section clears nested report state', 'S044-CACHE01 and S044-REVOKE01 logout clears an open report and page', 'S044-CACHE01 and S044-REVOKE01 idle expiry clears an open report and page', 'S044-CACHE01 and S044-REVOKE01 absolute expiry clears an open report and page', 'S044-CACHE01 and S044-REVOKE01 workspace transition clears prior state') }
  @{ Path = 'test/security/stage054_condition_authorization_refresh_test.dart'; Names = @('S054 stale condition refresh cannot overwrite a newer store projection', 'S054 disposed form ignores a pending condition refresh completion', 'S054 malformed non-null stored values fail generically for eq and ne', 'S054 static-required fields cannot declare conditional visibility', 'S054 trusted update preflights every condition expression generically', 'S054 malformed stored eq and ne values fail generically at form and trusted write boundaries', 'S054 numeric eq and ne dependencies fail before calculated create and update values', 'S054 row denial precedes condition-field denial on create and update', 'S054 candidate row denial precedes field-write denial on create and update', 'S054 later malformed condition precedes missing required value', 'S054 L-033 row-policy preflight handles malformed condition candidates safely', 'S054 L-033 update preflight denies UNKNOWN before condition authorization', 'S054 L-033 update definite row allow reaches generic condition failure', 'S054 L-033 create FALSE row denial precedes field-write denial', 'S054 L-033 update UNKNOWN row denial precedes field-write denial', 'S054 L-033 definite row allow precedes S043 supplied-field write denial', 'S054 L-033 create UNKNOWN row denial precedes field-write denial', 'S054 L-033 update FALSE row denial precedes field-write denial') }
  @{ Path = 'test/platform/onboarding/local_workspace_gate_page_test.dart'; Names = @('migrated owner sees one recovery code once, then later sign-in does not issue another') }
)
$results = @()
foreach ($g in $groups) {
  $pattern = '^(?:' + (($g.Names | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')$'
  $log = Join-Path $logRoot ((Split-Path $g.Path -Leaf) + '.log')
  Write-Host "FOCUSED: $($g.Path) — $($g.Names.Count) missing selectors"
  # A native test failure or stderr message must not abort the remaining groups.
  $priorPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    & flutter test --no-pub --reporter expanded $g.Path --name $pattern 2>&1 | Tee-Object -FilePath $log
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $priorPreference
  }
  $results += [pscustomobject]@{ Path = $g.Path; Expected = $g.Names.Count; Exit = $exitCode; Log = $log }
}
$results | Format-Table -AutoSize
$results | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $logRoot 'summary.json') -Encoding utf8
Write-Host "Evidence folder: $logRoot"
if (@($results | Where-Object Exit -ne 0).Count -gt 0) { Write-Host 'One or more groups failed. Do not rerun passing selectors.' }
Write-Host 'Lead must reconcile actual names/counts before acceptance.'
