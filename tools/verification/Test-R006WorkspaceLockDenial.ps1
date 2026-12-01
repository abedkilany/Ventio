[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Executable,
    [Parameter(Mandatory)][string]$RepositoryRoot,
    [Parameter(Mandatory)][string]$BackupDirectory,
    [Parameter(Mandatory)][string]$SourceRevision,
    [Parameter(Mandatory)][string]$ExpectedExecutableSha256,
    [Parameter(Mandatory)][string]$ExpectedGeneratedDiffSha256,
    [int]$StartupTimeoutSeconds = 30,
    [int]$DenialExitTimeoutSeconds = 10
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-FullPath([string]$Path) {
    return [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
}

function Test-SamePath([string]$Left, [string]$Right) {
    return [string]::Equals((Get-FullPath $Left), (Get-FullPath $Right), [StringComparison]::OrdinalIgnoreCase)
}

function Assert-NoReparsePoints([string]$Root) {
    $pending = [System.Collections.Generic.Stack[string]]::new()
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $path = $pending.Pop()
        $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw 'A fixture path contains a reparse point.'
        }
        if ($item.PSIsContainer) {
            foreach ($child in Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction Stop) {
                $pending.Push($child.FullName)
            }
        }
    }
}

if (-not $IsWindows -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or
    $PSVersionTable.PSVersion.Major -lt 7) {
    throw 'This probe requires PowerShell 7 on an actual Windows x64 desktop.'
}
if ($SourceRevision -notmatch '^[0-9a-f]{40}$' -or
    $ExpectedExecutableSha256 -notmatch '^[0-9A-Fa-f]{64}$' -or
    $ExpectedGeneratedDiffSha256 -notmatch '^[0-9A-Fa-f]{64}$') {
    throw 'Supply the exact reviewed source revision and independently reviewed SHA-256 values.'
}
if ($StartupTimeoutSeconds -lt 5 -or $StartupTimeoutSeconds -gt 60 -or
    $DenialExitTimeoutSeconds -lt 1 -or $DenialExitTimeoutSeconds -gt 10) {
    throw 'Timeouts must remain within the reviewed bounded process limits.'
}

$repoPath = Get-FullPath $RepositoryRoot
$tempRoot = Get-FullPath ([System.IO.Path]::GetTempPath())
$exePath = Get-FullPath $Executable
$backupPath = Get-FullPath $BackupDirectory
$backupParent = [System.IO.Path]::GetDirectoryName($backupPath)
$fixtureRoot = [System.IO.Path]::GetDirectoryName($backupParent)
$expectedExecutablePath = Get-FullPath (Join-Path $repoPath 'packages\ventio_native_client\build\windows\x64\runner\Debug\ventio_native_client.exe')
$expectedBackupRoot = Get-FullPath (Join-Path $fixtureRoot 'Backups')

if (-not (Test-SamePath $exePath $expectedExecutablePath) -or
    -not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw 'Executable must be the existing Debug binary inside the reviewed checkout.'
}
if (-not (Test-Path -LiteralPath (Join-Path $repoPath '.git'))) {
    throw 'RepositoryRoot is not a Git checkout.'
}
$revision = (& git -C $repoPath rev-parse HEAD 2>$null | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $revision -ne $SourceRevision) {
    throw 'Repository checkout does not match the independently reviewed source revision.'
}
$allowedGeneratedPaths = @(
    'packages/ventio_native_client/windows/flutter/generated_plugin_registrant.cc',
    'packages/ventio_native_client/windows/flutter/generated_plugin_registrant.h',
    'packages/ventio_native_client/windows/flutter/generated_plugins.cmake'
)
$changedPaths = @(& git -C $repoPath diff --name-only HEAD 2>$null)
if ($LASTEXITCODE -ne 0 -or @($changedPaths | Where-Object { $_ -notin $allowedGeneratedPaths }).Count -ne 0) {
    throw 'Checkout contains source changes outside the three reviewed generated Windows plugin files.'
}
$untrackedPaths = @(& git -C $repoPath ls-files --others --exclude-standard 2>$null)
if ($LASTEXITCODE -ne 0 -or $untrackedPaths.Count -ne 0) {
    throw 'Checkout contains untracked files.'
}
$diffPath = Join-Path $tempRoot ('Ventio-R006-reviewed-diff-' + [Guid]::NewGuid().ToString('N') + '.bin')
try {
    & git -C $repoPath diff --binary HEAD "--output=$diffPath" 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Could not fingerprint generated checkout changes.' }
    $generatedDiffSha256 = (Get-FileHash -LiteralPath $diffPath -Algorithm SHA256).Hash
}
finally {
    if (Test-Path -LiteralPath $diffPath) { Remove-Item -LiteralPath $diffPath -Force }
}
if ($generatedDiffSha256 -ne $ExpectedGeneratedDiffSha256.ToUpperInvariant()) {
    throw 'Generated Windows plugin diff does not match Lead-reviewed evidence.'
}

if (-not [string]::Equals([System.IO.Path]::GetFileName($backupParent), 'Backups', [StringComparison]::OrdinalIgnoreCase) -or
    -not (Test-SamePath $backupParent $expectedBackupRoot) -or
    -not (Test-SamePath ([System.IO.Path]::GetDirectoryName($fixtureRoot)) $tempRoot) -or
    [System.IO.Path]::GetFileName($fixtureRoot) -notmatch '(?i)^Ventio-R006-B4-followup-[0-9a-f]{32}$' -or
    -not (Test-Path -LiteralPath $backupPath -PathType Container)) {
    throw 'Backup must be inside a new D-007 fixture root directly under Windows TEMP.'
}
Assert-NoReparsePoints $fixtureRoot
$actualHash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash
if ($actualHash -ne $ExpectedExecutableSha256.ToUpperInvariant()) {
    throw 'Executable SHA-256 does not match the independently recorded reviewed binary.'
}

$probeId = [Guid]::NewGuid().ToString('N')
$probeRoot = Join-Path $tempRoot "Ventio-R006-lock-probe-$probeId"
$evidenceRoot = Join-Path $tempRoot "Ventio-R006-lock-evidence-$probeId"
if ((Test-Path -LiteralPath $probeRoot) -or (Test-Path -LiteralPath $evidenceRoot)) {
    throw 'Generated probe paths already exist; refusing reuse.'
}
$null = New-Item -ItemType Directory -Path $probeRoot
$null = New-Item -ItemType Directory -Path $evidenceRoot
$supportDirectory = Join-Path $probeRoot 'Support'
$null = New-Item -ItemType Directory -Path $supportDirectory

$holderRun = $null
$deniedRun = $null
$retryRun = $null
$beforeWorkspaceJson = $null
$afterWorkspaceJson = $null
$beforeBackupJson = $null
$afterBackupJson = $null
$holderStayedOpen = $false
$holderReleased = $false
$freshStartupSucceeded = $false
$passed = $false
$cleanupComplete = $false
$outputComplete = $true
$failureReason = $null
$cleanupError = $null
$startedAt = [DateTimeOffset]::Now

function Start-VentioProcess([string[]]$Arguments, [string]$Label) {
    $tracePath = Join-Path $evidenceRoot "$Label.startup-trace.jsonl"
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $exePath
    $startInfo.WorkingDirectory = [System.IO.Path]::GetDirectoryName($exePath)
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.Environment['VENTIO_APP_SUPPORT_DIRECTORY'] = $supportDirectory
    $startInfo.Environment['VENTIO_PERF_TRACE_PATH'] = $tracePath
    [void]$startInfo.Environment.Remove('GH_TOKEN')
    foreach ($argument in $Arguments) { $startInfo.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) { throw 'Could not start a probe-owned Ventio child process.' }
    return [pscustomobject]@{
        Process = $process
        Stdout = $process.StandardOutput.ReadToEndAsync()
        Stderr = $process.StandardError.ReadToEndAsync()
        TracePath = $tracePath
    }
}

function Get-SanitizedText([string]$Text) {
    $result = $Text
    foreach ($path in @($probeRoot, $fixtureRoot, $repoPath, $exePath, $env:USERPROFILE)) {
        if (-not [string]::IsNullOrWhiteSpace($path)) {
            $result = [regex]::Replace($result, [regex]::Escape($path), '<LOCAL_PATH>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        }
    }
    return $result
}

function Get-WorkspaceSnapshotJson {
    $snapshot = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath $supportDirectory -File -Recurse -Force | Sort-Object FullName) {
        $relative = [System.IO.Path]::GetRelativePath($supportDirectory, $file.FullName).Replace('\', '/')
        if ($relative -match '(^|/)ventio_diagnostics\.sqlite3(-wal|-shm)?$' -or
            $relative -eq '.ventio-workspace.lock') { continue }
        $snapshot[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    if (-not $snapshot.Contains('ventio_extensions.sqlite3')) {
        throw 'Ready workspace snapshot is missing the local extensions database.'
    }
    if ($snapshot.Contains('ventio_native_client.sqlite3')) {
        throw 'Standalone startup unexpectedly created the durable Host command queue.'
    }
    return (ConvertTo-Json -InputObject $snapshot -Compress)
}

function Get-BackupSnapshotJson {
    $snapshot = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath $backupPath -File -Recurse -Force | Sort-Object FullName) {
        $relative = [System.IO.Path]::GetRelativePath($backupPath, $file.FullName).Replace('\', '/')
        $snapshot[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return (ConvertTo-Json -InputObject $snapshot -Compress)
}

function Test-StartupTrace([string]$TracePath) {
    if (-not (Test-Path -LiteralPath $TracePath -PathType Leaf)) { return $false }
    $events = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($line in Get-Content -LiteralPath $TracePath) {
        try {
            $eventName = (ConvertFrom-Json -InputObject $line).workflow
            if ($eventName -is [string]) { [void]$events.Add($eventName) }
        }
        catch { }
    }
    return ($events.Contains('startup.workspace_lock.acquired') -and
        $events.Contains('app.main_ui.ready'))
}

function Wait-VentioReady($Run, [int]$TimeoutSeconds) {
    $deadline = [DateTimeOffset]::Now.AddSeconds($TimeoutSeconds)
    $lastSnapshot = $null
    $stableCount = 0
    while ([DateTimeOffset]::Now -lt $deadline) {
        $Run.Process.Refresh()
        if ($Run.Process.HasExited) { throw 'Ventio exited before reaching the reviewed startup-ready trace.' }
        if ((Test-StartupTrace $Run.TracePath) -and $Run.Process.MainWindowHandle -ne [IntPtr]::Zero) {
            $snapshot = Get-WorkspaceSnapshotJson
            if ($snapshot -eq $lastSnapshot) { $stableCount++ } else { $lastSnapshot = $snapshot; $stableCount = 1 }
            if ($stableCount -ge 3) { return $snapshot }
        }
        else { $stableCount = 0; $lastSnapshot = $null }
        Start-Sleep -Milliseconds 250
    }
    throw 'Ventio did not reach ready trace plus three stable local workspace snapshots within the bound.'
}

function Stop-ProbeChild($Run) {
    if ($null -eq $Run) { return $true }
    $process = $Run.Process
    $process.Refresh()
    if ($process.HasExited) { return $true }
    [void]$process.CloseMainWindow()
    if ($process.WaitForExit(5000)) { return $true }
    $process.Kill($true)
    return $process.WaitForExit(5000)
}

function Stop-ProbeChildSafely($Run) {
    try { return Stop-ProbeChild $Run }
    catch {
        $script:cleanupError = 'A probe-owned child process could not be closed within the bound.'
        return $false
    }
}

function Get-CompletedChildText($Run, [string]$StreamName) {
    $task = if ($StreamName -eq 'stdout') { $Run.Stdout } else { $Run.Stderr }
    if (-not $Run.Process.HasExited -or -not $task.Wait(2000)) {
        $script:outputComplete = $false
        return '<bounded output collection incomplete>'
    }
    return Get-SanitizedText $task.Result
}

try {
    $holderRun = Start-VentioProcess @() 'holder'
    $null = Wait-VentioReady $holderRun $StartupTimeoutSeconds
    $beforeWorkspaceJson = Get-WorkspaceSnapshotJson
    $beforeBackupJson = Get-BackupSnapshotJson

    $deniedRun = Start-VentioProcess @('--restore-local-backup', $backupPath) 'denied'
    $deadline = [DateTimeOffset]::Now.AddSeconds($DenialExitTimeoutSeconds)
    while ([DateTimeOffset]::Now -lt $deadline) {
        $deniedRun.Process.Refresh()
        if ($deniedRun.Process.HasExited) { break }
        Start-Sleep -Milliseconds 100
    }
    $deniedRun.Process.Refresh()
    if (-not $deniedRun.Process.HasExited) { throw "Lock-denial child did not exit within $DenialExitTimeoutSeconds seconds." }
    $holderRun.Process.Refresh()
    if ($holderRun.Process.HasExited) { throw 'The lock holder exited during the denial attempt.' }
    $holderStayedOpen = $true
    $afterWorkspaceJson = Get-WorkspaceSnapshotJson
    $afterBackupJson = Get-BackupSnapshotJson
    if ($beforeWorkspaceJson -ne $afterWorkspaceJson) { throw 'Target workspace files changed during denied restore.' }
    if ($beforeBackupJson -ne $afterBackupJson) { throw 'Synthetic backup files changed during denied restore.' }
    if ($deniedRun.Process.ExitCode -eq 0) { throw 'Restore unexpectedly succeeded while another process held the lock.' }
    $deniedOutput = Get-CompletedChildText $deniedRun 'stdout'
    $deniedError = Get-CompletedChildText $deniedRun 'stderr'
    $diagnostic = 'Close every Ventio window before restoring this workspace.'
    if (($deniedOutput + "`n" + $deniedError) -notlike "*$diagnostic*") {
        throw 'Denial process did not emit the fixed actionable lock message.'
    }
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stdout.log') -Value $deniedOutput
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stderr.log') -Value $deniedError

    if (-not (Stop-ProbeChild $holderRun)) { throw 'Probe-owned lock holder did not close.' }
    $holderReleased = $true
    $holderOutput = Get-CompletedChildText $holderRun 'stdout'
    $holderError = Get-CompletedChildText $holderRun 'stderr'
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stdout.log') -Value $holderOutput
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stderr.log') -Value $holderError

    $retryRun = Start-VentioProcess @() 'retry'
    $null = Wait-VentioReady $retryRun $StartupTimeoutSeconds
    $freshStartupSucceeded = $true
    $passed = $true
}
catch {
    $failureReason = Get-SanitizedText $_.Exception.Message
}
finally {
    $deniedClosed = Stop-ProbeChildSafely $deniedRun
    $retryClosed = Stop-ProbeChildSafely $retryRun
    $holderClosed = Stop-ProbeChildSafely $holderRun
    $cleanupComplete = $deniedClosed -and $retryClosed -and $holderClosed
    if (-not $cleanupComplete -or -not $outputComplete) { $passed = $false }
    if ($null -ne $cleanupError -and $null -eq $failureReason) { $failureReason = $cleanupError }
    if (-not $cleanupComplete -and $null -eq $failureReason) { $failureReason = 'A probe-owned process did not close.' }
    if (-not $outputComplete -and $null -eq $failureReason) { $failureReason = 'Bounded child-output collection did not complete.' }

    foreach ($item in @(
        @{ Run = $holderRun; Prefix = 'holder' },
        @{ Run = $deniedRun; Prefix = 'denied' },
        @{ Run = $retryRun; Prefix = 'retry' }
    )) {
        if ($null -eq $item.Run) { continue }
        foreach ($streamName in @('stdout', 'stderr')) {
            $file = Join-Path $evidenceRoot "$($item.Prefix).$streamName.log"
            if (-not (Test-Path -LiteralPath $file)) {
                $content = Get-CompletedChildText $item.Run $streamName
                Set-Content -LiteralPath $file -Value $content
            }
        }
    }
    if (-not $outputComplete) { $passed = $false }
    if ($cleanupComplete -and $passed -and (Test-Path -LiteralPath $probeRoot)) {
        Remove-Item -LiteralPath $probeRoot -Recurse -Force
    }

    $logHashes = [ordered]@{}
    try {
        foreach ($logFile in Get-ChildItem -LiteralPath $evidenceRoot -File | Sort-Object Name) {
            if ($logFile.Name -eq 'summary.json') { continue }
            $logHashes[$logFile.Name] = (Get-FileHash -LiteralPath $logFile.FullName -Algorithm SHA256).Hash
        }
        $result = [ordered]@{
            operation = 'R006 disposable Windows workspace-lock denial process test'
            status = if ($passed) { 'PASS' } else { 'FAIL_OR_INCOMPLETE' }
            startedAt = $startedAt.ToString('o')
            finishedAt = [DateTimeOffset]::Now.ToString('o')
            sourceRevision = $SourceRevision
            generatedDiffSha256 = $generatedDiffSha256
            generatedDiffPaths = $changedPaths
            executableSha256 = $actualHash
            platform = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
            powershellVersion = $PSVersionTable.PSVersion.ToString()
            architecture = $env:PROCESSOR_ARCHITECTURE
            holderProcessId = if ($null -ne $holderRun) { $holderRun.Process.Id } else { $null }
            denialProcessId = if ($null -ne $deniedRun) { $deniedRun.Process.Id } else { $null }
            denialExitCode = if ($null -ne $deniedRun -and $deniedRun.Process.HasExited) { $deniedRun.Process.ExitCode } else { $null }
            denialExitDeadlineSeconds = $DenialExitTimeoutSeconds
            holderReachedReadyTraceAndStableSnapshot = ($null -ne $beforeWorkspaceJson)
            holderStayedOpenThroughDenial = $holderStayedOpen
            workspaceFilesUnchanged = ($null -ne $beforeWorkspaceJson -and $beforeWorkspaceJson -eq $afterWorkspaceJson)
            backupFilesUnchanged = ($null -ne $beforeBackupJson -and $beforeBackupJson -eq $afterBackupJson)
            firstLockReleased = $holderReleased
            freshProcessReacquiredLock = $freshStartupSucceeded
            onlyOwnedChildProcessesTerminated = $cleanupComplete
            outputCollectionComplete = $outputComplete
            fixtureDisposition = if ($passed -and $cleanupComplete) { 'probe removed; parent B4 fixture retained' } else { 'probe and parent B4 fixture retained' }
            probeFixtureLeaf = [System.IO.Path]::GetFileName($probeRoot)
            expectedDiagnostic = 'Close every Ventio window before restoring this workspace.'
            failureReason = $failureReason
            evidenceFileSha256 = $logHashes
        }
        $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $evidenceRoot 'summary.json')
    }
    catch {
        $passed = $false
        Write-Output 'Evidence summary could not be written; execution is not a pass.'
    }
}

Write-Output "Result: $(if ($passed) { 'PASS' } else { 'FAIL_OR_INCOMPLETE' })"
Write-Output "Evidence: $([System.IO.Path]::GetFileName($evidenceRoot)) under Windows TEMP"
if (-not $passed) { exit 1 }
