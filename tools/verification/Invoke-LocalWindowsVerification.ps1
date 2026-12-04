[CmdletBinding()]
param(
    [switch]$VerifyFailurePropagation,
    [switch]$WindowsCloudOnly,
    [switch]$IncludeRelease,
    [ValidateSet('full-regression','unit-widget','sqlite-integration','builder-integration','core','core-s034','analyze','format-check','test-file','test-directory','single-test','native-shard','core-quality','windows-integrations')]
    [string]$Operation = 'full-regression',
    [string]$TestPath,
    [string]$TestName,
    [string]$ShardManifest,
    [Alias('EvidenceRoot')]
    [string]$RequestedEvidenceRoot
)

if ($IncludeRelease -and ($Operation -ne 'full-regression' -or $VerifyFailurePropagation)) {
    throw 'Release is permitted only with an explicit full-regression request at final application completion.'
}
if ($WindowsCloudOnly -and $Operation -in @('core','core-s034','analyze','format-check')) {
    throw 'This operation requires the standard Windows gate, without WindowsCloudOnly.'
}

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$script:RepoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$script:NativeRoot = Join-Path $script:RepoRoot 'packages\ventio_native_client'
$script:CoreRoot = Join-Path $script:RepoRoot 'packages\ventio_core'
$script:EvidenceRoot = $null
$script:SummaryPath = $null
$script:Results = [System.Collections.Generic.List[object]]::new()
$script:Plan = [System.Collections.Generic.List[object]]::new()
$script:Summary = $null
$script:GateFailed = $false
$script:Isolation = $null

function Get-IsoNow {
    [DateTimeOffset]::Now.ToString('o')
}

function Get-PathLabel {
    param([Parameter(Mandatory)][string]$Path)

    $full = [System.IO.Path]::GetFullPath($Path)
    $prefix = $script:RepoRoot.TrimEnd('\') + '\'
    if ($full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        return $full.Substring($prefix.Length).Replace('\', '/')
    }
    return $full
}

function Write-Summary {
    if ($null -eq $script:SummaryPath -or $null -eq $script:Summary) {
        return
    }

    $script:Summary.updatedAt = Get-IsoNow
    $script:Summary.commands = $script:Results.ToArray()
    $script:Summary.plan = $script:Plan.ToArray()
    $json = ConvertTo-Json -InputObject $script:Summary -Depth 20
    $temporaryPath = $script:SummaryPath + '.tmp'
    [System.IO.File]::WriteAllText(
        $temporaryPath,
        $json + [Environment]::NewLine,
        [System.Text.UTF8Encoding]::new($false)
    )
    Move-Item -LiteralPath $temporaryPath -Destination $script:SummaryPath -Force
}

function Set-PlanStatus {
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Status
    )

    $entry = $script:Plan | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if ($null -eq $entry) {
        throw "Unknown verification plan item: $Id"
    }
    $entry.status = $Status
    $entry.updatedAt = Get-IsoNow
    Write-Summary
}

function New-Plan {
    $items = @(
        @('toolchain-preflight', 'Pinned Windows toolchain and Windows desktop device preflight'),
        @('dependency-resolution', 'Offline lockfile dependency resolution'),
        @('native-format', 'Native Client formatter'),
        @('native-analyze', 'Native Client analyzer'),
        @('core-dependency-resolution', 'Prepare Core formatter package metadata offline'),
        @('core-format', 'Core formatter'),
        @('core-contracts', 'Core unit harness'),
        @('core-wave2-contracts', 'Core declarative contract harness'),
        @('core-s034-contracts', 'Core S034 cross-application metadata contract harness'),
        @('native-tests', 'Native Client unit and widget suite'),
        @('windows-sqlite-integration', 'Windows platform SQLite integration'),
        @('windows-builder-integration', 'Windows declarative Builder integration'),
        @('windows-release-build', 'Windows Release package build'),
        @('windows-release-payload', 'Windows Release payload inspection')
    )

    foreach ($item in $items) {
        $script:Plan.Add([pscustomobject]@{
            id = $item[0]
            name = $item[1]
            status = 'PENDING'
            updatedAt = Get-IsoNow
        })
    }
}

function Initialize-Evidence {
    param([string]$RequestedRoot)

    $runId = [DateTimeOffset]::UtcNow.ToString("yyyyMMdd'T'HHmmssfff'Z'")
    if ([string]::IsNullOrWhiteSpace($RequestedRoot)) {
        $date = [DateTimeOffset]::Now.ToString('yyyy-MM-dd')
        $RequestedRoot = Join-Path $script:RepoRoot "docs\evidence\stage001\$date\run-$runId"
    }

    $script:EvidenceRoot = [System.IO.Path]::GetFullPath($RequestedRoot)
    New-Item -ItemType Directory -Path $script:EvidenceRoot -Force | Out-Null
    $script:SummaryPath = Join-Path $script:EvidenceRoot 'summary.json'
    $script:Summary = [pscustomobject][ordered]@{
        schemaVersion = 1
        project = 'Ventio'
        stage = '001'
        runId = $runId
        mode = if ($VerifyFailurePropagation) { 'failure-propagation-probe' } elseif ($WindowsCloudOnly) { 'windows-cloud-acceptance' } else { 'full-local-windows-gate' }
        status = 'RUNNING'
        startedAt = Get-IsoNow
        updatedAt = Get-IsoNow
        finishedAt = $null
        exitCode = $null
        evidenceRoot = Get-PathLabel $script:EvidenceRoot
        toolchain = $null
        scope = if ($WindowsCloudOnly) {
            @(
                'ventio_native_client SQLite, Flutter unit and widget tests',
                'Windows local SQLite and declarative Builder integration tests',
                'Windows-exclusive file locking and standalone offline execution through the Native Client suite',
                'Windows Release build and read-only payload inspection'
            )
        }
        else {
            @(
                'ventio_core contract/unit harnesses',
                'ventio_native_client SQLite, Flutter unit and widget tests',
                'Windows local SQLite and declarative Builder integration tests',
                'Windows Release build and read-only payload inspection'
            )
        }
        excludedScope = @(
            'ventio_host, ventio_host_api and ventio_postgres package suites',
            'live Host or PostgreSQL service tests',
            'Android and synchronization integration tests',
            'installer execution or changes to existing installations',
            'Core unit and declarative contract harnesses in Windows cloud mode',
            'formatting and static analysis already verified for unchanged source inputs in Windows cloud mode'
        )
        operation = $Operation
        testPath = $TestPath
        testName = $TestName
        releaseRequested = [bool]$IncludeRelease
        commands = @()
        plan = @()
        totals = [pscustomobject][ordered]@{
            passed = 0
            failed = 0
            skipped = 0
            total = 0
            artifactChecksPassed = 0
            artifactChecksFailed = 0
        }
        failedTests = @()
        skippedTests = @()
        unexpectedSkips = @()
        tempDataRoot = $null
        tempDataRetained = $false
        tempDataCleanup = $null
        environmentIsolation = $null
        failureProbe = $null
        error = $null
    }

    if (-not $WindowsCloudOnly) {
        $script:Summary.excludedScope = @($script:Summary.excludedScope | Where-Object { $_ -notlike '*Windows cloud mode*' })
    }
    if (-not $IncludeRelease) {
        $script:Summary.scope = @($script:Summary.scope | Where-Object { $_ -notlike '*Release*' })
        $script:Summary.excludedScope += 'Windows Release build and payload verification deferred'
    }
    if ($Operation -ne 'full-regression') {
        $script:Summary.scope = @("Selected verification operation: $Operation")
        $script:Summary.excludedScope += 'All verification operations not selected in this targeted run'
    }
    New-Plan
    Write-Summary
}

function Format-CommandText {
    param(
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][string[]]$Arguments
    )

    $parts = @($Executable)
    foreach ($argument in $Arguments) {
        if ($argument -match '[\s"]') {
            $parts += '"' + $argument.Replace('"', '\"') + '"'
        }
        else {
            $parts += $argument
        }
    }
    return $parts -join ' '
}

function Get-FlutterTestCounts {
    param([Parameter(Mandatory)][string]$LogPath)

    $events = [System.Collections.Generic.List[object]]::new()
    foreach ($line in Get-Content -LiteralPath $LogPath) {
        $trimmed = $line.Trim()
        if (-not $trimmed.StartsWith('{')) {
            continue
        }
        try {
            $event = ConvertFrom-Json -InputObject $trimmed -ErrorAction Stop
            $events.Add($event)
        }
        catch {
            # Flutter JSON reporter output is line-oriented; non-event log lines
            # are retained in the transcript but never counted as test results.
        }
    }

    $starts = @{}
    foreach ($event in $events) {
        if ($event.type -eq 'testStart' -and $null -ne $event.test) {
            $starts[[string]$event.test.id] = $event.test
        }
    }

    $passed = 0
    $failed = 0
    $skipped = 0
    $failedTests = [System.Collections.Generic.List[object]]::new()
    $skippedTests = [System.Collections.Generic.List[object]]::new()
    $unexpectedSkips = [System.Collections.Generic.List[object]]::new()
    foreach ($event in $events) {
        if ($event.type -ne 'testDone') {
            continue
        }

        $test = $null
        $testId = [string]$event.testID
        if ($starts.ContainsKey($testId)) {
            $test = $starts[$testId]
        }
        $hidden = $false
        if ($null -ne $event.hidden) {
            $hidden = [bool]$event.hidden
        }
        $isSkipped = [bool]$event.skipped
        $result = [string]$event.result
        $testName = if ($null -ne $test) { [string]$test.name } else { "testID:$testId" }
        $relativePath = ''
        $skipReason = ''
        if ($null -ne $test) {
            $skipReason = [string]$test.metadata.skipReason
            $url = [string]$test.url
            if ($url.StartsWith('file:', [StringComparison]::OrdinalIgnoreCase)) {
                try {
                    $sourcePath = ([Uri]$url).LocalPath
                    $relativePath = [System.IO.Path]::GetRelativePath(
                        $script:NativeRoot,
                        $sourcePath
                    ).Replace('\', '/')
                }
                catch {
                    $relativePath = ''
                }
            }
        }

        if ($isSkipped) {
            $skipped++
            $allowed = $false
            if (
                $relativePath -eq 'test/application_runtime/host_backed_extension_flow_test.dart' -and
                $skipReason -like '*real Windows Host process integration runner*'
            ) {
                $allowed = $true
            }
            elseif (
                $relativePath -eq 'test/database/official_inventory_host_sqlite_integration_test.dart' -and
                $skipReason -like '*explicitly enabled disposable loopback PostgreSQL test database*'
            ) {
                $allowed = $true
            }
            $item = [pscustomobject]@{
                name = $testName
                path = $relativePath
                reason = $skipReason
                allowedOutOfScope = $allowed
            }
            $skippedTests.Add($item)
            if (-not $allowed) {
                $unexpectedSkips.Add($item)
            }
            continue
        }

        if ($result -eq 'success') {
            if (-not $hidden) {
                $passed++
            }
            continue
        }

        $failed++
        $failedTests.Add([pscustomobject]@{
            name = $testName
            path = $relativePath
            result = $result
            hidden = $hidden
        })
    }

    $doneEvents = @($events | Where-Object { $_.type -eq 'done' })
    $suiteSuccess = $doneEvents.Count -gt 0 -and [bool]$doneEvents[-1].success
    if (-not $suiteSuccess -and $failed -eq 0) {
        $failed++
        $failedTests.Add([pscustomobject]@{
            name = 'Flutter test suite did not report done.success=true'
            path = ''
            result = 'suite-failed'
            hidden = $false
        })
    }

    return [pscustomobject][ordered]@{
        passed = $passed
        failed = $failed
        skipped = $skipped
        total = $passed + $failed + $skipped
        suiteSuccess = $suiteSuccess
        failedTests = $failedTests.ToArray()
        skippedTests = $skippedTests.ToArray()
        unexpectedSkips = $unexpectedSkips.ToArray()
    }
}

function Invoke-LoggedCommand {
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [ValidateSet('None', 'Core', 'Wave2', 'S034', 'FlutterJson')]
        [string]$Parser = 'None',
        [bool]$IsTestSuite = $false,
        [int]$MinimumTests = 0
    )

    Set-PlanStatus -Id $Id -Status 'RUNNING'
    $logPath = Join-Path $script:EvidenceRoot ($Id + '.log')
    $commandText = Format-CommandText -Executable $Executable -Arguments $Arguments
    $step = [pscustomobject][ordered]@{
        id = $Id
        name = $Name
        command = $commandText
        workingDirectory = Get-PathLabel $WorkingDirectory
        status = 'RUNNING'
        startedAt = Get-IsoNow
        finishedAt = $null
        exitCode = $null
        passed = $null
        failed = $null
        skipped = $null
        total = $null
        log = Get-PathLabel $logPath
        failureDetails = @()
        skipDetails = @()
        artifactDetails = @()
        error = $null
    }
    $script:Results.Add($step)
    Write-Summary
    "Command: $commandText`r`nWorking directory: $WorkingDirectory`r`nStarted: $($step.startedAt)`r`n" |
        Set-Content -LiteralPath $logPath -Encoding utf8
    Write-Host "[RUNNING] $Name"

    $nativeExit = 1
    Push-Location -LiteralPath $WorkingDirectory
    try {
        $testNames = @{}
        $testSources = @{}
        $suiteSources = @{}
        & $Executable @Arguments 2>&1 |
            Tee-Object -FilePath $logPath -Append |
            ForEach-Object {
                $line = [string]$_
                $event = $null

                if ($Parser -eq 'FlutterJson') {
                    try {
                        $event = ConvertFrom-Json -InputObject $line -AsHashtable -ErrorAction Stop
                    } catch {}
                }

                if ($event -is [System.Collections.IDictionary]) {
                    switch ($event.type) {
                        'suite' {
                            $suiteSources[[string]$event.suite.id] = $event.suite.path
                        }
                        'testStart' {
                            $testId = [string]$event.test.id
                            $testNames[$testId] = $event.test.name
                            $testSources[$testId] = $suiteSources[[string]$event.test.suiteID]
                            Write-Host "[START] $($testNames[$testId]) | $($testSources[$testId])"
                        }
                        'print' {
                            $testId = [string]$event.testID
                            Write-Host "[TEST OUTPUT] $($testNames[$testId]) | $($testSources[$testId])"
                            Write-Host $event.message
                        }
                        'testDone' {
                            if (-not $event.hidden -or $event.skipped -or $event.result -ne 'success') {
                                $result = if ($event.skipped) {
                                    'SKIP'
                                } elseif ($event.result -eq 'success') {
                                    'PASS'
                                } else {
                                    'FAIL'
                                }
                                $testId = [string]$event.testID
                                Write-Host "[$result] $($testNames[$testId]) | $($testSources[$testId])"
                            }
                        }
                        'error' {
                            Write-Host "[ERROR] $($event.error)"
                            Write-Host $event.stackTrace
                        }
                    }
                } else {
                    Write-Host $line
                }
            }
        if ($null -ne $LASTEXITCODE) {
            $nativeExit = [int]$LASTEXITCODE
        }
    }
    catch {
        $step.error = $_.Exception.Message
        Add-Content -LiteralPath $logPath -Encoding utf8 -Value "PowerShell invocation error: $($_.Exception.Message)"
    }
    finally {
        Pop-Location
    }

    $step.exitCode = $nativeExit
    $step.finishedAt = Get-IsoNow
    if ($IsTestSuite) {
        try {
            if ($Parser -eq 'Core') {
                $text = Get-Content -LiteralPath $logPath -Raw
                $matches = [regex]::Matches($text, '(?m)^RESULT:\s*(\d+) passed,\s*(\d+) failed\s*$')
                if ($matches.Count -eq 0) {
                    throw 'Core harness result summary was not present in the command transcript.'
                }
                $step.passed = [int]$matches[-1].Groups[1].Value
                $step.failed = [int]$matches[-1].Groups[2].Value
                $step.skipped = 0
                $step.total = $step.passed + $step.failed
            }
            elseif ($Parser -eq 'Wave2') {
                $text = Get-Content -LiteralPath $logPath -Raw
                $step.passed = [regex]::Matches($text, '(?m)^PASS W2-').Count
                $step.failed = [regex]::Matches($text, '(?m)^FAIL W2-').Count
                $step.skipped = 0
                $step.total = $step.passed + $step.failed
                if ($step.total -eq 0) {
                    throw 'No Core declarative contract results were parsed.'
                }
            }
            elseif ($Parser -eq 'S034') {
                $text = Get-Content -LiteralPath $logPath -Raw
                $expectedIds = @(
                    'S034-CORE-REF-01', 'S034-CORE-REF-02', 'S034-CORE-REF-03', 'S034-CORE-REF-04',
                    'S034-CORE-OP-01', 'S034-CORE-OP-02', 'S034-CORE-OP-03', 'S034-CORE-OP-04'
                )
                $caseResults = [regex]::Matches($text, '(?m)^(PASS|FAIL) (S034-CORE-[A-Za-z0-9-]+) \[S034\]')
                $step.passed = @($caseResults | Where-Object { $_.Groups[1].Value -ceq 'PASS' }).Count
                $step.failed = @($caseResults | Where-Object { $_.Groups[1].Value -ceq 'FAIL' }).Count
                $step.skipped = 0
                $step.total = $step.passed + $step.failed
                $missingOrDuplicate = @($expectedIds | Where-Object {
                    $expectedId = $_
                    @($caseResults | Where-Object { $_.Groups[2].Value -ceq $expectedId }).Count -ne 1
                })
                $unexpectedIds = @($caseResults | Where-Object { $expectedIds -cnotcontains $_.Groups[2].Value })
                if ($missingOrDuplicate.Count -gt 0 -or $unexpectedIds.Count -gt 0) {
                    $step.error = "Incomplete or unexpected S034 Core evidence; missing/duplicate IDs: $($missingOrDuplicate -join ', '); unexpected result lines: $($unexpectedIds.Count)."
                }
            }
            elseif ($Parser -eq 'FlutterJson') {
                $counts = Get-FlutterTestCounts -LogPath $logPath
                $step.passed = $counts.passed
                $step.failed = $counts.failed
                $step.skipped = $counts.skipped
                $step.total = $counts.total
                $step.failureDetails = $counts.failedTests
                $step.skipDetails = $counts.skippedTests
                $script:Summary.failedTests = @($script:Summary.failedTests) + @($counts.failedTests)
                $script:Summary.skippedTests = @($script:Summary.skippedTests) + @($counts.skippedTests)
                $script:Summary.unexpectedSkips = @($script:Summary.unexpectedSkips) + @($counts.unexpectedSkips)
                if (-not $counts.suiteSuccess) {
                    $step.error = 'Flutter reporter did not emit a successful suite completion event.'
                }
                if ($counts.unexpectedSkips.Count -gt 0) {
                    $step.error = 'The suite skipped tests outside the documented out-of-scope allowlist.'
                }
            }

            if ($null -ne $step.total -and $step.total -lt $MinimumTests) {
                $step.error = "Observed $($step.total) tests, below the protected baseline of $MinimumTests."
            }
        }
        catch {
            $step.error = $_.Exception.Message
            if ($null -eq $step.failed) {
                $step.failed = 1
                $step.passed = 0
                $step.skipped = 0
                $step.total = 1
            }
        }
    }

    if ($nativeExit -ne 0 -or -not [string]::IsNullOrWhiteSpace($step.error) -or ($null -ne $step.failed -and $step.failed -gt 0)) {
        $step.status = 'FAILED'
        $script:GateFailed = $true
        Set-PlanStatus -Id $Id -Status 'FAILED'
    }
    elseif ($IsTestSuite -and $null -ne $step.skipped -and $step.skipped -gt 0) {
        $step.status = 'PASS_WITH_ALLOWED_SKIPS'
        Set-PlanStatus -Id $Id -Status 'PASS_WITH_ALLOWED_SKIPS'
    }
    else {
        $step.status = 'PASS'
        Set-PlanStatus -Id $Id -Status 'PASS'
    }

    Write-Summary
    Write-Host "[$($step.status)] $Name — exit $nativeExit; pass=$($step.passed) fail=$($step.failed) skip=$($step.skipped)"
    if ($step.error) { Write-Host "[ERROR] $($step.error)" }
    return $step
}

function Invoke-ReleasePayloadCheck {
    Set-PlanStatus -Id 'windows-release-payload' -Status 'RUNNING'
    $releaseRoot = Join-Path $script:NativeRoot 'build\windows\x64\runner\Release'
    $required = @(
        'ventio_native_client.exe',
        'flutter_windows.dll',
        'sqlite3.dll',
        'pdfium.dll',
        'printing_plugin.dll',
        'flutter_secure_storage_windows_plugin.dll',
        'data/icudtl.dat',
        'data/flutter_assets/AssetManifest.bin'
    )
    $details = [System.Collections.Generic.List[object]]::new()
    $missing = 0
    foreach ($relative in $required) {
        $candidate = Join-Path $releaseRoot ($relative.Replace('/', '\'))
        $exists = Test-Path -LiteralPath $candidate -PathType Leaf
        $length = 0
        if ($exists) {
            $length = (Get-Item -LiteralPath $candidate).Length
        }
        if (-not $exists -or $length -le 0) {
            $missing++
        }
        $details.Add([pscustomobject]@{
            path = Get-PathLabel $candidate
            exists = $exists
            bytes = $length
        })
    }
    $step = [pscustomobject][ordered]@{
        id = 'windows-release-payload'
        name = 'Windows Release payload inspection'
        command = 'Read-only existence and nonzero-size checks under build/windows/x64/runner/Release'
        workingDirectory = Get-PathLabel $script:NativeRoot
        status = if ($missing -eq 0) { 'PASS' } else { 'FAILED' }
        startedAt = Get-IsoNow
        finishedAt = Get-IsoNow
        exitCode = if ($missing -eq 0) { 0 } else { 1 }
        passed = $null
        failed = $null
        skipped = $null
        total = $null
        log = $null
        failureDetails = @()
        skipDetails = @()
        artifactDetails = $details.ToArray()
        error = if ($missing -eq 0) { $null } else { "$missing required Release artifacts were missing or empty." }
    }
    $script:Results.Add($step)
    if ($missing -eq 0) {
        Set-PlanStatus -Id 'windows-release-payload' -Status 'PASS'
    }
    else {
        $script:GateFailed = $true
        Set-PlanStatus -Id 'windows-release-payload' -Status 'FAILED'
    }
    $script:Summary.totals.artifactChecksPassed = $required.Count - $missing
    $script:Summary.totals.artifactChecksFailed = $missing
    Write-Summary
    Write-Output "[$($step.status)] Windows Release payload — $($required.Count - $missing)/$($required.Count) required artifacts present"
    return $step
}

function Get-PinnedToolchain {
    $flutter = Get-Command flutter -ErrorAction Stop
    $dart = Get-Command dart -ErrorAction Stop
    $flutterPath = $flutter.Source
    $dartPath = $dart.Source

    $flutterOutput = & $flutterPath --version --machine 2>&1
    $flutterExit = $LASTEXITCODE
    $flutterText = ($flutterOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    if ($flutterExit -ne 0) {
        throw "flutter --version --machine exited $flutterExit."
    }
    $flutterVersion = $flutterText | ConvertFrom-Json -ErrorAction Stop

    $dartOutput = & $dartPath --version 2>&1
    $dartExit = $LASTEXITCODE
    $dartText = ($dartOutput | ForEach-Object { $_.ToString() }) -join ' '
    if ($dartExit -ne 0) {
        throw "dart --version exited $dartExit."
    }

    $expectedFlutter = '3.44.1'
    $expectedDart = '3.12.1'
    if ($flutterVersion.frameworkVersion -ne $expectedFlutter -or $flutterVersion.channel -ne 'stable') {
        throw "Expected Flutter $expectedFlutter stable; found $($flutterVersion.frameworkVersion) $($flutterVersion.channel)."
    }
    if ($flutterVersion.dartSdkVersion -ne $expectedDart -or $dartText -notmatch "Dart SDK version:\s+$([regex]::Escape($expectedDart))\b") {
        throw "Expected bundled Dart $expectedDart; found Flutter Dart $($flutterVersion.dartSdkVersion) and CLI output '$dartText'."
    }
    if ($PSVersionTable.PSVersion.Major -lt 7) {
        throw "PowerShell 7 or later is required; found $($PSVersionTable.PSVersion)."
    }
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
        throw "The verified Windows packaging target is x64; current architecture is $env:PROCESSOR_ARCHITECTURE."
    }

    $deviceOutput = & $flutterPath devices --machine 2>&1
    $deviceExit = $LASTEXITCODE
    $deviceText = ($deviceOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    if ($deviceExit -ne 0) {
        throw "flutter devices --machine exited $deviceExit."
    }
    $devices = $deviceText | ConvertFrom-Json -ErrorAction Stop
    $windowsDevice = @($devices | Where-Object { $_.targetPlatform -like 'windows-*' -and $_.id -eq 'windows' })
    if ($windowsDevice.Count -eq 0) {
        throw 'Flutter does not report a supported Windows desktop device.'
    }

    return [pscustomobject][ordered]@{
        flutterVersion = $flutterVersion.frameworkVersion
        flutterChannel = $flutterVersion.channel
        dartVersion = $flutterVersion.dartSdkVersion
        powerShellVersion = $PSVersionTable.PSVersion.ToString()
        architecture = $env:PROCESSOR_ARCHITECTURE
        flutterExecutable = $flutterPath
        dartExecutable = $dartPath
        windowsDevice = $windowsDevice[0]
    }
}

function Start-TestIsolation {
    $parentTemp = $env:TEMP
    if ([string]::IsNullOrWhiteSpace($parentTemp) -or -not (Test-Path -LiteralPath $parentTemp -PathType Container)) {
        $parentTemp = [System.IO.Path]::GetTempPath()
    }
    $parentTemp = [System.IO.Path]::GetFullPath($parentTemp)
    $runTemp = Join-Path $parentTemp ('ventio-stage001-' + $script:Summary.runId)
    if (Test-Path -LiteralPath $runTemp) {
        throw "Run-scoped temporary path already exists: $runTemp"
    }
    New-Item -ItemType Directory -Path $runTemp | Out-Null

    $protectedEnvironmentNames = @(
        'VENTIO_ALLOW_DATABASE_TESTS',
        'VENTIO_TEST_DATABASE_URL',
        'VENTIO_TEST_RUNTIME_DATABASE_URL',
        'VENTIO_TEST_ADMIN_DATABASE_URL',
        'VENTIO_TEST_API_ADMIN_DATABASE_URL',
        'VENTIO_CLIENT_HOST_ENDPOINT',
        'VENTIO_CLIENT_HOST_WRITER_TOKEN',
        'VENTIO_CLIENT_HOST_READER_TOKEN',
        'VENTIO_CLIENT_HOST_TENANT',
        'VENTIO_CLIENT_HOST_COMPANY',
        'VENTIO_CLIENT_HOST_BRANCH',
        'VENTIO_CLIENT_HOST_TRUSTED_CERTIFICATE',
        'VENTIO_DIAGNOSTICS_ENDPOINT',
        'VENTIO_DIAGNOSTICS_TOKEN',
        'VENTIO_DIAGNOSTICS_TENANT',
        'VENTIO_DIAGNOSTICS_COMPANY',
        'VENTIO_DIAGNOSTICS_BRANCH',
        'VENTIO_DIAGNOSTICS_EXPECTED_CORRELATION',
        'VENTIO_APP_SUPPORT_DIRECTORY'
    )
    $saved = @{}
    foreach ($name in @('TEMP', 'TMP', 'VENTIO_TEST_RUN_ID') + $protectedEnvironmentNames) {
        $path = 'Env:' + $name
        if (Test-Path $path) {
            $saved[$name] = [pscustomobject]@{ present = $true; value = (Get-Item $path).Value }
        }
        else {
            $saved[$name] = [pscustomobject]@{ present = $false; value = $null }
        }
    }
    Set-Item -Path 'Env:TEMP' -Value $runTemp
    Set-Item -Path 'Env:TMP' -Value $runTemp
    Set-Item -Path 'Env:VENTIO_TEST_RUN_ID' -Value $script:Summary.runId
    foreach ($name in $protectedEnvironmentNames) {
        Remove-Item -Path ('Env:' + $name) -ErrorAction SilentlyContinue
    }

    $script:Isolation = [pscustomobject]@{
        parentTemp = $parentTemp
        tempRoot = $runTemp
        savedEnvironment = $saved
        protectedEnvironmentNames = $protectedEnvironmentNames
    }
    $script:Summary.tempDataRoot = Get-PathLabel $runTemp
    $script:Summary.tempDataRetained = $false
    $script:Summary.environmentIsolation = [pscustomobject]@{
        redirectedTempVariables = @('TEMP', 'TMP')
        clearedOptInAndServiceVariables = $protectedEnvironmentNames
        valuesRecorded = $false
    }
    Write-Summary
}

function Restore-TestIsolation {
    if ($null -eq $script:Isolation) {
        return
    }

    foreach ($name in $script:Isolation.savedEnvironment.Keys) {
        $item = $script:Isolation.savedEnvironment[$name]
        $path = 'Env:' + $name
        if ($item.present) {
            Set-Item -Path $path -Value $item.value
        }
        else {
            Remove-Item -Path $path -ErrorAction SilentlyContinue
        }
    }
    $root = [System.IO.Path]::GetFullPath($script:Isolation.tempRoot)
    $parent = [System.IO.Path]::GetFullPath($script:Isolation.parentTemp).TrimEnd('\') + '\'
    $requiredPrefix = $parent + 'ventio-stage001-'
    if (-not $root.StartsWith($requiredPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove an unexpected test temp root: $root"
    }
    if (-not $script:GateFailed -and (Test-Path -LiteralPath $root -PathType Container)) {
        Remove-Item -LiteralPath $root -Recurse -Force
        $script:Summary.tempDataRetained = $false
        $script:Summary.tempDataCleanup = 'removed after successful run'
    }
    elseif (Test-Path -LiteralPath $root -PathType Container) {
        $script:Summary.tempDataRetained = $true
        $script:Summary.tempDataCleanup = 'retained under the unique system temp root for failure investigation'
    }
    Write-Summary
    $script:Isolation = $null
}

function Invoke-FailurePropagationProbe {
    $script:Plan.Clear()
    $script:Plan.Add([pscustomobject]@{
        id = 'failure-propagation-probe'
        name = 'Disposable worktree failure-propagation self-test'
        status = 'PENDING'
        updatedAt = Get-IsoNow
    })
    Set-PlanStatus -Id 'failure-propagation-probe' -Status 'RUNNING'

    $git = (Get-Command git -ErrorAction Stop).Source
    $powershell = (Get-Process -Id $PID).Path
    $status = & $git -C $script:RepoRoot status --porcelain=v1 --untracked-files=no 2>&1
    $statusExit = $LASTEXITCODE
    if ($statusExit -ne 0) {
        throw 'Could not verify the active source tree before the failure-propagation probe.'
    }
    if (-not [string]::IsNullOrWhiteSpace(($status | Out-String).Trim())) {
        throw 'Commit tracked Stage 001 source changes before the disposable-worktree failure probe.'
    }

    $gitHead = (& $git -C $script:RepoRoot rev-parse HEAD 2>&1 | Out-String).Trim()
    $headExit = $LASTEXITCODE
    if ($headExit -ne 0 -or $gitHead -notmatch '^[0-9a-f]{40}$') {
        throw 'Could not resolve a committed HEAD for the disposable failure-propagation probe.'
    }

    $tempParent = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
    # Keep the absolute checkout path below Windows' legacy path limit. The
    # repository contains older, deeply nested evidence files.
    $worktree = Join-Path $tempParent ('vwp-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $worktreeFull = [System.IO.Path]::GetFullPath($worktree)
    $tempPrefix = $tempParent.TrimEnd('\') + '\vwp-'
    if (-not $worktreeFull.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Refusing a disposable worktree path outside the system temp directory.'
    }
    if (Test-Path -LiteralPath $worktreeFull) {
        throw "Disposable worktree path already exists: $worktreeFull"
    }

    $probePath = Join-Path $worktreeFull 'packages\ventio_native_client\test\stage001_failure_propagation_probe_test.dart'
    $childEvidence = Join-Path $script:EvidenceRoot 'failure-probe-child'
    $childLog = Join-Path $script:EvidenceRoot 'failure-propagation-child.log'
    $createdWorktree = $false
    $injected = $false
    $childStarted = $false
    $childEvidenceArchived = $false
    $childExit = $null
    $childSummary = $null
    $expectedFailureObserved = $false
    $sourceUntouched = $false
    $cleanupSucceeded = $false
    $probeRecord = [pscustomobject][ordered]@{
        disposableWorktree = Get-PathLabel $worktreeFull
        baseCommit = $gitHead
        injectedTest = 'packages/ventio_native_client/test/stage001_failure_propagation_probe_test.dart'
        childEvidence = Get-PathLabel $childEvidence
        childSummary = $null
        childExitCode = $null
        expectedFailureObserved = $false
        sourceCheckoutUntouched = $null
        worktreeRemoved = $null
        outcome = $null
    }
    $script:Summary.failureProbe = $probeRecord
    Write-Summary

    try {
        & $git -C $script:RepoRoot worktree add --detach $worktreeFull $gitHead 2>&1 |
            Tee-Object -FilePath (Join-Path $script:EvidenceRoot 'failure-propagation-worktree.log') -Append |
            Out-Null
        $addExit = $LASTEXITCODE
        if ($addExit -ne 0) {
            throw "git worktree add failed with exit $addExit."
        }
        $createdWorktree = $true

        if (Test-Path -LiteralPath $probePath) {
            throw 'The exact seeded failure test already exists in the disposable worktree.'
        }
        $probeSource = @'
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Stage 001 failure propagation probe must fail deliberately', () {
    expect(
      false,
      isTrue,
      reason: 'Intentional probe in a disposable worktree.',
    );
  });
}
'@
        [System.IO.File]::WriteAllText(
            $probePath,
            $probeSource + "`n",
            [System.Text.UTF8Encoding]::new($false)
        )
        $injected = $true
        New-Item -ItemType Directory -Path $childEvidence -Force | Out-Null

        "Command: $powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $worktreeFull 'tools\verification\Invoke-LocalWindowsVerification.ps1')`"`r`n" |
            Set-Content -LiteralPath $childLog -Encoding utf8
        $childScript = Join-Path $worktreeFull 'tools\verification\Invoke-LocalWindowsVerification.ps1'
        $childStarted = $true
        & $powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $childScript 2>&1 |
            Tee-Object -FilePath $childLog -Append |
            Out-Null
        $childExit = $LASTEXITCODE
        $probeRecord.childExitCode = $childExit
        Add-Content -LiteralPath $childLog -Encoding utf8 -Value "`r`nChild exit: $childExit"

        $summaryLine = Get-Content -LiteralPath $childLog |
            Where-Object { $_ -like 'Verification summary: *' } |
            Select-Object -Last 1
        if ([string]::IsNullOrWhiteSpace($summaryLine)) {
            throw 'The child did not report the location of its machine-readable summary.'
        }
        $reportedSummaryPath = ($summaryLine -replace '^Verification summary:\s*', '').Trim()
        $reportedSummaryPath = [System.IO.Path]::GetFullPath($reportedSummaryPath)
        $worktreeEvidencePrefix = [System.IO.Path]::GetFullPath(
            (Join-Path $worktreeFull 'docs\evidence\stage001')
        ).TrimEnd('\') + '\'
        if (-not $reportedSummaryPath.StartsWith($worktreeEvidencePrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Child evidence escaped the disposable worktree: $reportedSummaryPath"
        }
        $sourceEvidenceRoot = [System.IO.Path]::GetDirectoryName($reportedSummaryPath)
        $archiveRunRoot = Join-Path $childEvidence ([System.IO.Path]::GetFileName($sourceEvidenceRoot))
        if (Test-Path -LiteralPath $archiveRunRoot) {
            throw "Child evidence archive already exists: $archiveRunRoot"
        }
        New-Item -ItemType Directory -Path $archiveRunRoot -Force | Out-Null
        Get-ChildItem -LiteralPath $sourceEvidenceRoot -Force |
            Copy-Item -Destination $archiveRunRoot -Recurse -Force
        $childEvidenceArchived = $true
        $childSummaryPath = Join-Path $archiveRunRoot 'summary.json'
        if (Test-Path -LiteralPath $childSummaryPath -PathType Leaf) {
            $childSummary = Get-Content -LiteralPath $childSummaryPath -Raw | ConvertFrom-Json -ErrorAction Stop
        }
        if ($null -eq $childSummary) {
            throw 'The disposable gate did not produce machine-readable child evidence.'
        }
        $probeRecord.childSummary = Get-PathLabel $childSummaryPath
        $probeFound = @($childSummary.failedTests | Where-Object {
            $_.name -eq 'Stage 001 failure propagation probe must fail deliberately' -and
            $_.result -ne 'success'
        }).Count -gt 0
        $expectedFailureObserved = $childExit -ne 0 -and $probeFound -and $childSummary.status -eq 'FAILED'
        $probeRecord.expectedFailureObserved = $expectedFailureObserved
        $sourceStatusAfter = & $git -C $script:RepoRoot status --porcelain=v1 --untracked-files=no 2>&1
        $sourceStatusExit = $LASTEXITCODE
        $activeProbeFile = Join-Path $script:RepoRoot 'packages\ventio_native_client\test\stage001_failure_propagation_probe_test.dart'
        $sourceUntouched = $sourceStatusExit -eq 0 -and [string]::IsNullOrWhiteSpace(($sourceStatusAfter | Out-String).Trim()) -and -not (Test-Path -LiteralPath $activeProbeFile)
        $probeRecord.sourceCheckoutUntouched = $sourceUntouched
        if (-not $expectedFailureObserved) {
            throw 'The child did not fail specifically on the seeded test with a nonzero exit.'
        }
        if (-not $sourceUntouched) {
            throw 'The active source checkout changed or the seeded test appeared outside the disposable worktree.'
        }
    }
    finally {
        if (-not $sourceUntouched) {
            $sourceStatusAfter = & $git -C $script:RepoRoot status --porcelain=v1 --untracked-files=no 2>&1
            $sourceStatusExit = $LASTEXITCODE
            $activeProbeFile = Join-Path $script:RepoRoot 'packages\ventio_native_client\test\stage001_failure_propagation_probe_test.dart'
            $sourceUntouched = $sourceStatusExit -eq 0 -and [string]::IsNullOrWhiteSpace(($sourceStatusAfter | Out-String).Trim()) -and -not (Test-Path -LiteralPath $activeProbeFile)
            $probeRecord.sourceCheckoutUntouched = $sourceUntouched
        }
        if ($injected -and (Test-Path -LiteralPath $probePath -PathType Leaf)) {
            Remove-Item -LiteralPath $probePath -Force
        }
        if ($createdWorktree -and (-not $childStarted -or $childEvidenceArchived)) {
            & $git -C $script:RepoRoot worktree remove --force -- $worktreeFull 2>&1 |
                Tee-Object -FilePath (Join-Path $script:EvidenceRoot 'failure-propagation-worktree.log') -Append |
                Out-Null
            $removeExit = $LASTEXITCODE
            $cleanupSucceeded = $removeExit -eq 0 -and -not (Test-Path -LiteralPath $worktreeFull)
            $probeRecord.worktreeRemoved = $cleanupSucceeded
            if (-not $cleanupSucceeded) {
                $script:GateFailed = $true
            }
        }
        elseif ($createdWorktree) {
            $probeRecord.worktreeRemoved = $false
            $script:GateFailed = $true
        }

        if ($null -ne $childSummary -and $childSummary.tempDataRetained -and $childSummary.tempDataRoot) {
            $childTempRoot = [System.IO.Path]::GetFullPath([string]$childSummary.tempDataRoot)
            $systemTemp = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\') + '\'
            if ($childTempRoot.StartsWith($systemTemp + 'ventio-stage001-', [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $childTempRoot)) {
                Remove-Item -LiteralPath $childTempRoot -Recurse -Force
            }
        }
    }

    if (-not $expectedFailureObserved -or -not $sourceUntouched -or -not $cleanupSucceeded) {
        throw 'The disposable failure-propagation probe did not satisfy every cleanup and isolation check.'
    }

    $step = [pscustomobject][ordered]@{
        id = 'failure-propagation-probe'
        name = 'Disposable worktree failure-propagation self-test'
        command = 'Create detached Git worktree, add a deliberate failing Flutter test, run the gate, verify nonzero exit and failed test identity, remove the probe and worktree'
        workingDirectory = Get-PathLabel $script:RepoRoot
        status = 'PASS'
        startedAt = $script:Summary.startedAt
        finishedAt = Get-IsoNow
        exitCode = 0
        passed = 0
        failed = 0
        skipped = 0
        total = 0
        log = Get-PathLabel $childLog
        failureDetails = @()
        skipDetails = @()
        artifactDetails = @()
        error = $null
        probe = $probeRecord
    }
    $script:Results.Add($step)
    Set-PlanStatus -Id 'failure-propagation-probe' -Status 'PASS'
    $probeRecord.outcome = 'The seeded test was reported failed, the child gate exited nonzero, the active checkout remained unchanged, and the disposable worktree was removed after archiving child evidence.'
    $script:Summary.failureProbe = $probeRecord
    Write-Summary
    Write-Output "[PASS] Seeded Flutter test failed with child exit $childExit; disposable worktree removed; active source remained unchanged."
}

function Update-FinalTotals {
    $passed = 0
    $failed = 0
    $skipped = 0
    foreach ($result in $script:Results) {
        if ($result.passed -is [int] -and $result.failed -is [int] -and $result.skipped -is [int]) {
            $passed += $result.passed
            $failed += $result.failed
            $skipped += $result.skipped
        }
    }
    $script:Summary.totals.passed = $passed
    $script:Summary.totals.failed = $failed
    $script:Summary.totals.skipped = $skipped
    $script:Summary.totals.total = $script:Summary.totals.passed + $script:Summary.totals.failed + $script:Summary.totals.skipped
    if ($script:GateFailed) {
        $script:Summary.status = 'FAILED'
        $script:Summary.exitCode = 1
    }
    elseif ($VerifyFailurePropagation) {
        $script:Summary.status = 'PASS'
        $script:Summary.exitCode = 0
    }
    elseif ($script:Summary.totals.skipped -gt 0) {
        $script:Summary.status = 'PASS_WITH_ALLOWED_SKIPS'
        $script:Summary.exitCode = 0
    }
    else {
        $script:Summary.status = 'PASS'
        $script:Summary.exitCode = 0
    }
    $script:Summary.finishedAt = Get-IsoNow
    Write-Summary
}

Initialize-Evidence -RequestedRoot $RequestedEvidenceRoot

try {
    if ($VerifyFailurePropagation) {
        Invoke-FailurePropagationProbe
    }
    else {
        $toolchain = Get-PinnedToolchain
        $script:Summary.toolchain = $toolchain
        $preflight = [pscustomobject][ordered]@{
            id = 'toolchain-preflight'
            name = 'Pinned Windows toolchain and Windows desktop device preflight'
            command = 'flutter --version --machine; dart --version; flutter devices --machine'
            status = 'PASS'
            startedAt = $script:Summary.startedAt
            finishedAt = Get-IsoNow
            exitCode = 0
            passed = $null
            failed = $null
            skipped = $null
            toolchain = $toolchain
            log = $null
        }
        $script:Results.Add($preflight)
        Set-PlanStatus -Id 'toolchain-preflight' -Status 'PASS'
        if ($WindowsCloudOnly) {
            foreach ($omittedId in @('native-format', 'native-analyze', 'core-dependency-resolution', 'core-format', 'core-contracts', 'core-wave2-contracts', 'core-s034-contracts')) {
                Set-PlanStatus -Id $omittedId -Status 'NOT-RUN'
            }
        }
        Write-Summary

        Start-TestIsolation
        try {
            $flutter = (Get-Command flutter -ErrorAction Stop).Source
            $dart = (Get-Command dart -ErrorAction Stop).Source
            $nativePackageConfig = Join-Path $script:NativeRoot '.dart_tool\package_config.json'
            $coreArgs = [System.Collections.Generic.List[string]]::new()
            $coreArgs.Add('--packages=' + $nativePackageConfig)
            $coreArgs.Add('test/all_tests.dart')
            $wave2Args = [System.Collections.Generic.List[string]]::new()
            $wave2Args.Add('--packages=' + $nativePackageConfig)
            $wave2Args.Add('test/wave2_contracts_test.dart')
            $s034Args = @(('--packages=' + $nativePackageConfig), 'test/stage034_cross_application_metadata_test.dart')

            $steps = @(
                @{ Id = 'dependency-resolution'; Name = 'Resolve the pinned dependency lockfile offline'; Exe = $flutter; Args = @('pub', 'get', '--enforce-lockfile', '--offline'); Cwd = $script:NativeRoot; Parser = 'None'; Test = $false; Min = 0 },
                @{ Id = 'native-tests'; Name = 'Native Client unit and widget suite, including Windows file-lock and offline acceptance'; Exe = $flutter; Args = @('test', '--no-pub', '--reporter=json', 'test'); Cwd = $script:NativeRoot; Parser = 'FlutterJson'; Test = $true; Min = 327 },
                @{ Id = 'windows-sqlite-integration'; Name = 'Windows platform SQLite integration'; Exe = $flutter; Args = @('test', '--no-pub', '--reporter=json', '-d', 'windows', 'integration_test/database/app_database_platform_test.dart'); Cwd = $script:NativeRoot; Parser = 'FlutterJson'; Test = $true; Min = 1 },
                @{ Id = 'windows-builder-integration'; Name = 'Windows declarative Builder integration'; Exe = $flutter; Args = @('test', '--no-pub', '--reporter=json', '-d', 'windows', 'integration_test/application_builder/extension_builder_app_test.dart'); Cwd = $script:NativeRoot; Parser = 'FlutterJson'; Test = $true; Min = 1 },
                @{ Id = 'windows-release-build'; Name = 'Build standalone Windows Release package'; Exe = $flutter; Args = @('build', 'windows', '--release', '--no-pub'); Cwd = $script:NativeRoot; Parser = 'None'; Test = $false; Min = 0 }
            )

            if (-not $WindowsCloudOnly) {
                $steps = @(
                    $steps[0],
                    @{ Id = 'native-format'; Name = 'Format check for Native Client'; Exe = $dart; Args = @('format', '--output=none', '--set-exit-if-changed', 'lib', 'test', 'integration_test'); Cwd = $script:NativeRoot; Parser = 'None'; Test = $false; Min = 0 },
                    @{ Id = 'native-analyze'; Name = 'Flutter static analysis for Native Client'; Exe = $flutter; Args = @('analyze', '--no-pub'); Cwd = $script:NativeRoot; Parser = 'None'; Test = $false; Min = 0 },
                    @{ Id = 'core-dependency-resolution'; Name = 'Prepare the Core formatter package configuration offline'; Exe = $dart; Args = @('pub', 'get', '--offline'); Cwd = $script:CoreRoot; Parser = 'None'; Test = $false; Min = 0 },
                    @{ Id = 'core-format'; Name = 'Format check for Core'; Exe = $dart; Args = @('format', '--output=none', '--set-exit-if-changed', 'lib', 'bin', 'test'); Cwd = $script:CoreRoot; Parser = 'None'; Test = $false; Min = 0 },
                    @{ Id = 'core-contracts'; Name = 'Core unit harness'; Exe = $dart; Args = $coreArgs.ToArray(); Cwd = $script:CoreRoot; Parser = 'Core'; Test = $true; Min = 81 },
                    @{ Id = 'core-wave2-contracts'; Name = 'Core declarative contract harness'; Exe = $dart; Args = $wave2Args.ToArray(); Cwd = $script:CoreRoot; Parser = 'Wave2'; Test = $true; Min = 31 },
                    @{ Id = 'core-s034-contracts'; Name = 'Core S034 cross-application metadata contract harness'; Exe = $dart; Args = $s034Args; Cwd = $script:CoreRoot; Parser = 'S034'; Test = $true; Min = 8 }
                ) + $steps[1..($steps.Count - 1)]
            }

            if ($Operation -ne 'full-regression') {
                $ids = switch ($Operation) {
                    'unit-widget' { 'native-tests' }
                    'native-shard' { 'native-tests' }
                    'core-quality' { 'native-format'; 'native-analyze'; 'core-dependency-resolution'; 'core-format'; 'core-contracts'; 'core-wave2-contracts'; 'core-s034-contracts' }
                    'windows-integrations' { 'windows-sqlite-integration'; 'windows-builder-integration' }
                    'sqlite-integration' { 'windows-sqlite-integration' }
                    'builder-integration' { 'windows-builder-integration' }
                    'core' { 'core-dependency-resolution'; 'core-contracts'; 'core-wave2-contracts'; 'core-s034-contracts' }
                    'core-s034' { 'core-dependency-resolution'; 'core-s034-contracts' }
                    'analyze' { 'native-analyze' }
                    'format-check' { 'native-format'; 'core-dependency-resolution'; 'core-format' }
                    default { 'native-tests' }
                }
                $steps = @($steps | Where-Object { $_.Id -eq 'dependency-resolution' -or $_.Id -in $ids })
                if ($Operation -eq 'native-shard') {
                    if ($WindowsCloudOnly -or [string]::IsNullOrWhiteSpace($ShardManifest)) {
                        throw 'A native shard requires a manifest and the standard Windows runner.'
                    }
                    $manifest = Get-Content -LiteralPath $ShardManifest -Raw | ConvertFrom-Json
                    $head = (& git -C $script:RepoRoot rev-parse HEAD | Out-String).Trim()
                    if ($LASTEXITCODE -ne 0 -or $manifest.commit -cne $head -or $manifest.schema -ne 1) {
                        throw 'Invalid or wrong-revision shard manifest.'
                    }
                    $paths = @($manifest.files)
                    if ($paths.Count -eq 0 -or @($paths | Sort-Object -Unique).Count -ne $paths.Count) {
                        throw 'Empty or duplicate shard targets.'
                    }
                    foreach ($path in $paths) {
                        if ($path -cnotmatch '^test/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+_test\.dart
                    if ([string]::IsNullOrWhiteSpace($TestPath) -or $TestPath -notmatch '^(test|integration_test)/[A-Za-z0-9_./-]+$' -or $TestPath -match '(^|/)\.\.(/|$)') {
                        throw 'Provide a relative path under test/ or integration_test/.'
                    }
                    $target = Join-Path $script:NativeRoot $TestPath
                    $kind = if ($Operation -eq 'test-directory') { 'Container' } else { 'Leaf' }
                    if (-not (Test-Path -LiteralPath $target -PathType $kind)) { throw 'Test target does not exist.' }
                    $argsForTest = @('test','--no-pub','--reporter=json')
                    if ($TestPath.StartsWith('integration_test/')) { $argsForTest += @('-d','windows') }
                    if ($Operation -eq 'single-test') {
                        if ([string]::IsNullOrWhiteSpace($TestName)) { throw 'Single test requires a test name.' }
                        $argsForTest += @('--plain-name',$TestName)
                    }
                    $argsForTest += $TestPath
                    if ($Operation -eq 'test-file' -and $TestPath -eq 'integration_test/application_builder/s010_s014_authenticated_numbering_windows_test.dart') {
                        $isolatedRoot = [System.IO.Path]::GetFullPath($script:Isolation.tempRoot).TrimEnd('\') + '\'
                        $supportLeaf = 'ventio-s010-s014-ui-' + [Guid]::NewGuid().ToString('N')
                        $supportPath = [System.IO.Path]::GetFullPath((Join-Path $script:Isolation.tempRoot $supportLeaf))
                        if (-not $supportPath.StartsWith($isolatedRoot, [StringComparison]::OrdinalIgnoreCase) -or
                            (Test-Path -LiteralPath $supportPath)) {
                            throw 'Refusing an invalid or pre-existing B3 app support fixture path.'
                        }
                        $env:VENTIO_APP_SUPPORT_DIRECTORY = $supportPath
                    }
                    $targetStep = $steps | Where-Object Id -eq 'native-tests'
                    $targetStep.Args = $argsForTest
                    $targetStep.Min = 1
                    $targetStep.Name = "Targeted test: $TestPath $TestName"
                }
            }
            if (-not $IncludeRelease) {
                $steps = @($steps | Where-Object Id -ne 'windows-release-build')
            }
            foreach ($item in $script:Plan) {
                if ($item.status -eq 'PENDING' -and $item.id -notin $steps.Id -and $item.id -ne 'windows-release-payload') {
                    Set-PlanStatus -Id $item.id -Status 'NOT-RUN'
                }
            }
            if (-not $IncludeRelease -or $Operation -ne 'full-regression') {
                Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
            }
            for ($stepIndex = 0; $stepIndex -lt $steps.Count; $stepIndex++) {
                $step = $steps[$stepIndex]
                $coreDependencyFailed = @($script:Results | Where-Object { $_.id -eq 'core-dependency-resolution' -and $_.status -eq 'FAILED' }).Count -gt 0
                if (($coreDependencyFailed -and $step.Id -in @('core-format','core-contracts','core-wave2-contracts','core-s034-contracts')) -or ($step.Id -eq 'windows-release-build' -and $script:GateFailed)) {
                    Set-PlanStatus -Id $step.Id -Status 'NOT-RUN'
                    Write-Host "[NOT-RUN] $($step.Name): prerequisite failed"
                    continue
                }
                if ($step.Id -eq 'windows-builder-integration' -or $step.Args -contains 'integration_test/application_builder/extension_builder_app_test.dart') {
                    $isolatedRoot = [System.IO.Path]::GetFullPath($script:Isolation.tempRoot).TrimEnd('\') + '\'
                    $supportLeaf = 'ventio-builder-ui-' + [Guid]::NewGuid().ToString('N')
                    $supportPath = [System.IO.Path]::GetFullPath((Join-Path $script:Isolation.tempRoot $supportLeaf))
                    if (-not $supportPath.StartsWith($isolatedRoot, [StringComparison]::OrdinalIgnoreCase) -or
                        (Test-Path -LiteralPath $supportPath)) {
                        throw 'Refusing an invalid or pre-existing Builder app support fixture path.'
                    }
                    $env:VENTIO_APP_SUPPORT_DIRECTORY = $supportPath
                }
                $null = Invoke-LoggedCommand -Id $step.Id -Name $step.Name -Executable $step.Exe -Arguments $step.Args -WorkingDirectory $step.Cwd -Parser $step.Parser -IsTestSuite $step.Test -MinimumTests $step.Min
                if ($script:GateFailed -and $step.Id -eq 'dependency-resolution') {
                    for ($remainingIndex = $stepIndex + 1; $remainingIndex -lt $steps.Count; $remainingIndex++) {
                        Set-PlanStatus -Id $steps[$remainingIndex].Id -Status 'NOT-RUN'
                    }
                    Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
                    break
                }
            }

            if (-not $script:GateFailed -and $IncludeRelease -and $Operation -eq 'full-regression') {
                $null = Invoke-ReleasePayloadCheck
            }
            elseif ($IncludeRelease) {
                Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
            }
        }
        finally {
            Restore-TestIsolation
        }
    }
}
catch {
    $script:GateFailed = $true
    $script:Summary.error = $_.Exception.Message
    foreach ($item in @($script:Plan)) {
        if ($item.status -eq 'RUNNING') {
            Set-PlanStatus -Id $item.id -Status 'FAILED'
        }
        elseif ($item.status -eq 'PENDING') {
            Set-PlanStatus -Id $item.id -Status 'NOT-RUN'
        }
    }
    if ($script:Summary.status -eq 'RUNNING') {
        $script:Summary.status = 'FAILED'
        $script:Summary.exitCode = 1
        $script:Summary.finishedAt = Get-IsoNow
        Write-Summary
    }
    Write-Error -Message "Local Windows verification failed: $($_.Exception.Message)" -ErrorAction Continue
}
finally {
    if ($null -ne $script:Isolation) {
        try { Restore-TestIsolation }
        catch { $script:Summary.error = ($script:Summary.error + ' Temp cleanup error: ' + $_.Exception.Message); $script:GateFailed = $true }
    }
    Update-FinalTotals
}

Write-Output "Verification summary: $script:SummaryPath"
Write-Output "Verification status: $($script:Summary.status); exit=$($script:Summary.exitCode); pass=$($script:Summary.totals.passed) fail=$($script:Summary.totals.failed) skip=$($script:Summary.totals.skipped)"
Write-Host ($script:Summary.failedTests | ConvertTo-Json -Depth 10)
exit [int]$script:Summary.exitCode
 -or
                            -not (Test-Path -LiteralPath (Join-Path $script:NativeRoot $path) -PathType Leaf)) {
                            throw "Invalid shard target: $path"
                        }
                    }
                    $targetStep = $steps | Where-Object Id -eq 'native-tests'
                    $targetStep.Args = @('test','--no-pub','--reporter=json') + $paths
                    $targetStep.Min = $paths.Count
                    $targetStep.Name = "Native Client shard $($manifest.id)"
                }
                if ($Operation -in @('test-file','test-directory','single-test')) {
                    if ([string]::IsNullOrWhiteSpace($TestPath) -or $TestPath -notmatch '^(test|integration_test)/[A-Za-z0-9_./-]+$' -or $TestPath -match '(^|/)\.\.(/|$)') {
                        throw 'Provide a relative path under test/ or integration_test/.'
                    }
                    $target = Join-Path $script:NativeRoot $TestPath
                    $kind = if ($Operation -eq 'test-directory') { 'Container' } else { 'Leaf' }
                    if (-not (Test-Path -LiteralPath $target -PathType $kind)) { throw 'Test target does not exist.' }
                    $argsForTest = @('test','--no-pub','--reporter=json')
                    if ($TestPath.StartsWith('integration_test/')) { $argsForTest += @('-d','windows') }
                    if ($Operation -eq 'single-test') {
                        if ([string]::IsNullOrWhiteSpace($TestName)) { throw 'Single test requires a test name.' }
                        $argsForTest += @('--plain-name',$TestName)
                    }
                    $argsForTest += $TestPath
                    if ($Operation -eq 'test-file' -and $TestPath -eq 'integration_test/application_builder/s010_s014_authenticated_numbering_windows_test.dart') {
                        $isolatedRoot = [System.IO.Path]::GetFullPath($script:Isolation.tempRoot).TrimEnd('\') + '\'
                        $supportLeaf = 'ventio-s010-s014-ui-' + [Guid]::NewGuid().ToString('N')
                        $supportPath = [System.IO.Path]::GetFullPath((Join-Path $script:Isolation.tempRoot $supportLeaf))
                        if (-not $supportPath.StartsWith($isolatedRoot, [StringComparison]::OrdinalIgnoreCase) -or
                            (Test-Path -LiteralPath $supportPath)) {
                            throw 'Refusing an invalid or pre-existing B3 app support fixture path.'
                        }
                        $env:VENTIO_APP_SUPPORT_DIRECTORY = $supportPath
                    }
                    $targetStep = $steps | Where-Object Id -eq 'native-tests'
                    $targetStep.Args = $argsForTest
                    $targetStep.Min = 1
                    $targetStep.Name = "Targeted test: $TestPath $TestName"
                }
            }
            if (-not $IncludeRelease) {
                $steps = @($steps | Where-Object Id -ne 'windows-release-build')
            }
            foreach ($item in $script:Plan) {
                if ($item.status -eq 'PENDING' -and $item.id -notin $steps.Id -and $item.id -ne 'windows-release-payload') {
                    Set-PlanStatus -Id $item.id -Status 'NOT-RUN'
                }
            }
            if (-not $IncludeRelease -or $Operation -ne 'full-regression') {
                Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
            }
            for ($stepIndex = 0; $stepIndex -lt $steps.Count; $stepIndex++) {
                $step = $steps[$stepIndex]
                $coreDependencyFailed = @($script:Results | Where-Object { $_.id -eq 'core-dependency-resolution' -and $_.status -eq 'FAILED' }).Count -gt 0
                if (($coreDependencyFailed -and $step.Id -in @('core-format','core-contracts','core-wave2-contracts','core-s034-contracts')) -or ($step.Id -eq 'windows-release-build' -and $script:GateFailed)) {
                    Set-PlanStatus -Id $step.Id -Status 'NOT-RUN'
                    Write-Host "[NOT-RUN] $($step.Name): prerequisite failed"
                    continue
                }
                if ($step.Id -eq 'windows-builder-integration' -or $step.Args -contains 'integration_test/application_builder/extension_builder_app_test.dart') {
                    $isolatedRoot = [System.IO.Path]::GetFullPath($script:Isolation.tempRoot).TrimEnd('\') + '\'
                    $supportLeaf = 'ventio-builder-ui-' + [Guid]::NewGuid().ToString('N')
                    $supportPath = [System.IO.Path]::GetFullPath((Join-Path $script:Isolation.tempRoot $supportLeaf))
                    if (-not $supportPath.StartsWith($isolatedRoot, [StringComparison]::OrdinalIgnoreCase) -or
                        (Test-Path -LiteralPath $supportPath)) {
                        throw 'Refusing an invalid or pre-existing Builder app support fixture path.'
                    }
                    $env:VENTIO_APP_SUPPORT_DIRECTORY = $supportPath
                }
                $null = Invoke-LoggedCommand -Id $step.Id -Name $step.Name -Executable $step.Exe -Arguments $step.Args -WorkingDirectory $step.Cwd -Parser $step.Parser -IsTestSuite $step.Test -MinimumTests $step.Min
                if ($script:GateFailed -and $step.Id -eq 'dependency-resolution') {
                    for ($remainingIndex = $stepIndex + 1; $remainingIndex -lt $steps.Count; $remainingIndex++) {
                        Set-PlanStatus -Id $steps[$remainingIndex].Id -Status 'NOT-RUN'
                    }
                    Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
                    break
                }
            }

            if (-not $script:GateFailed -and $IncludeRelease -and $Operation -eq 'full-regression') {
                $null = Invoke-ReleasePayloadCheck
            }
            elseif ($IncludeRelease) {
                Set-PlanStatus -Id 'windows-release-payload' -Status 'NOT-RUN'
            }
        }
        finally {
            Restore-TestIsolation
        }
    }
}
catch {
    $script:GateFailed = $true
    $script:Summary.error = $_.Exception.Message
    foreach ($item in @($script:Plan)) {
        if ($item.status -eq 'RUNNING') {
            Set-PlanStatus -Id $item.id -Status 'FAILED'
        }
        elseif ($item.status -eq 'PENDING') {
            Set-PlanStatus -Id $item.id -Status 'NOT-RUN'
        }
    }
    if ($script:Summary.status -eq 'RUNNING') {
        $script:Summary.status = 'FAILED'
        $script:Summary.exitCode = 1
        $script:Summary.finishedAt = Get-IsoNow
        Write-Summary
    }
    Write-Error -Message "Local Windows verification failed: $($_.Exception.Message)" -ErrorAction Continue
}
finally {
    if ($null -ne $script:Isolation) {
        try { Restore-TestIsolation }
        catch { $script:Summary.error = ($script:Summary.error + ' Temp cleanup error: ' + $_.Exception.Message); $script:GateFailed = $true }
    }
    Update-FinalTotals
}

Write-Output "Verification summary: $script:SummaryPath"
Write-Output "Verification status: $($script:Summary.status); exit=$($script:Summary.exitCode); pass=$($script:Summary.totals.passed) fail=$($script:Summary.totals.failed) skip=$($script:Summary.totals.skipped)"
Write-Host ($script:Summary.failedTests | ConvertTo-Json -Depth 10)
exit [int]$script:Summary.exitCode
