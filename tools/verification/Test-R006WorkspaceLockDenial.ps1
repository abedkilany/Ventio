[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Executable,
    [Parameter(Mandatory)][string]$RepositoryRoot,
    [Parameter(Mandatory)][string]$BackupDirectory,
    [Parameter(Mandatory)][string]$ExpectedExecutableSha256,
    [Parameter(Mandatory)][switch]$LeadReviewedGeneratedFiles,
    [string]$SourceRevision = '7efa5afe208fc824715685ff1a8b903f8c4e7c77',
    [int]$StartupTimeoutSeconds = 30,
    [int]$DenialExitTimeoutSeconds = 10
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $IsWindows -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'This probe requires an actual Windows x64 desktop.'
}
if ($SourceRevision -ne '7efa5afe208fc824715685ff1a8b903f8c4e7c77') {
    throw 'This prepared probe is pinned to the D-006 source revision; obtain Lead review before changing it.'
}
if ($ExpectedExecutableSha256 -notmatch '^[0-9A-Fa-f]{64}$') {
    throw 'Supply the independently recorded SHA-256 for the exact approved Debug executable.'
}

$exePath = [System.IO.Path]::GetFullPath($Executable)
$repoPath = [System.IO.Path]::GetFullPath($RepositoryRoot)
$backupPath = [System.IO.Path]::GetFullPath($BackupDirectory)
$tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
$existingBackupRoot = [System.IO.Path]::GetFullPath((Join-Path $tempRoot 'Ventio-R006-B4-2852d37d8902491eb5773566249da020\Backups')).TrimEnd('\')
$backupParent = [System.IO.Path]::GetDirectoryName($backupPath)
$backupFixtureRoot = [System.IO.Path]::GetDirectoryName($backupParent)
$expectedExecutablePath = [System.IO.Path]::GetFullPath((Join-Path $repoPath 'packages\ventio_native_client\build\windows\x64\runner\Debug\ventio_native_client.exe'))
if ($exePath -ne $expectedExecutablePath) {
    throw 'Executable must be the Debug binary inside the reviewed disposable source checkout.'
}
if (-not (Test-Path -LiteralPath (Join-Path $repoPath '.git')) -and
    -not (Test-Path -LiteralPath (Join-Path $repoPath '.git\HEAD'))) {
    throw 'RepositoryRoot is not a Git checkout.'
}
$revision = (& git -C $repoPath rev-parse HEAD 2>$null | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $revision -ne $SourceRevision) {
    throw 'Repository checkout does not match the D-006 source revision.'
}
if (-not $LeadReviewedGeneratedFiles) {
    throw 'Lead must review the owner’s generated Windows plugin diffs before this existing executable is used.'
}
$backupIsOriginal = $backupParent -eq $existingBackupRoot
$backupIsNewFixture = ([System.IO.Path]::GetFileName($backupParent) -eq 'Backups' -and
    [System.IO.Path]::GetDirectoryName($backupFixtureRoot) -eq $tempRoot -and
    [System.IO.Path]::GetFileName($backupFixtureRoot).StartsWith('Ventio-R006-B4-followup-'))
if (-not $backupIsOriginal -and -not $backupIsNewFixture) {
    throw 'BackupDirectory must be under the recorded synthetic B4 backup root or a new D-006 disposable fixture root.'
}
if ([System.IO.Path]::GetFileName($exePath) -ne 'ventio_native_client.exe' -or
    -not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw 'Executable must be an existing ventio_native_client.exe.'
}
if (-not (Test-Path -LiteralPath $backupPath -PathType Container)) {
    throw 'BackupDirectory must be an existing synthetic backup directory.'
}
$actualHash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash
if ($actualHash -ne $ExpectedExecutableSha256.ToUpperInvariant()) {
    throw 'Executable hash does not match the independently recorded expected hash.'
}

$runId = [Guid]::NewGuid().ToString('N')
$fixtureRoot = Join-Path $tempRoot "Ventio-R006-lock-probe-$runId"
$evidenceRoot = Join-Path $tempRoot "Ventio-R006-lock-evidence-$runId"
if ((Test-Path -LiteralPath $fixtureRoot) -or (Test-Path -LiteralPath $evidenceRoot)) {
    throw 'A generated run path already exists; refusing reuse.'
}
$null = New-Item -ItemType Directory -Path $fixtureRoot
$null = New-Item -ItemType Directory -Path $evidenceRoot
$supportDirectory = Join-Path $fixtureRoot 'Support'
$null = New-Item -ItemType Directory -Path $supportDirectory

$holder = $null
$denied = $null
$retry = $null
$holderRun = $null
$deniedRun = $null
$retryRun = $null
$holderOut = $null
$holderErr = $null
$deniedOut = $null
$deniedErr = $null
$passed = $false
$cleanupComplete = $false
$failureReason = $null
$beforeWorkspaceFiles = $null
$afterWorkspaceFiles = $null
$beforeBackupFiles = $null
$afterBackupFiles = $null
$holderReleased = $false
$holderStayedOpen = $false
$freshStartupSucceeded = $false
$startedAt = [DateTimeOffset]::Now

function Start-VentioProcess([string[]]$Arguments) {
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $exePath
    $startInfo.WorkingDirectory = [System.IO.Path]::GetDirectoryName($exePath)
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.Environment['VENTIO_APP_SUPPORT_DIRECTORY'] = $supportDirectory
    foreach ($argument in $Arguments) { $startInfo.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) { throw 'Could not start the prepared Ventio child process.' }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    return [pscustomobject]@{ Process = $process; Stdout = $stdoutTask; Stderr = $stderrTask }
}

function Get-SanitizedText([string]$Text) {
    $result = $Text
    foreach ($path in @($fixtureRoot, $backupPath, $exePath, $env:USERPROFILE)) {
        if (-not [string]::IsNullOrWhiteSpace($path)) {
            $result = $result.Replace($path, '<LOCAL_PATH>')
        }
    }
    return $result
}

function Get-WorkspaceSnapshot {
    $snapshot = [ordered]@{}
    if (-not (Test-Path -LiteralPath $supportDirectory -PathType Container)) {
        return $snapshot
    }
    foreach ($file in Get-ChildItem -LiteralPath $supportDirectory -File -Recurse -Force | Sort-Object FullName) {
        $relative = [System.IO.Path]::GetRelativePath($supportDirectory, $file.FullName)
        if ($relative -match '(^|[\\/])ventio_diagnostics\.sqlite3(-wal|-shm)?$' -or
            $relative -eq '.ventio-workspace.lock') {
            continue
        }
        $snapshot[$relative.Replace('\\', '/')] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return $snapshot
}

function Get-BackupSnapshot {
    $snapshot = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath $backupPath -File -Recurse -Force | Sort-Object FullName) {
        $relative = [System.IO.Path]::GetRelativePath($backupPath, $file.FullName)
        $snapshot[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return $snapshot
}

function Stop-Child([System.Diagnostics.Process]$Process) {
    if ($null -eq $Process) { return $true }
    $Process.Refresh()
    if ($Process.HasExited) { return $true }
    $null = $Process.CloseMainWindow()
    if ($Process.WaitForExit(5000)) { return $true }
    # This PID was created by this probe and is never selected by name or discovery.
    $Process.Kill($true)
    return $Process.WaitForExit(5000)
}

try {
    $holderRun = Start-VentioProcess @()
    $holder = $holderRun.Process
    $deadline = [DateTimeOffset]::Now.AddSeconds($StartupTimeoutSeconds)
    $windowReady = $false
    while ([DateTimeOffset]::Now -lt $deadline) {
        $holder.Refresh()
        if ($holder.HasExited) { break }
        if ($holder.MainWindowHandle -ne [IntPtr]::Zero) {
            $windowReady = $true
            break
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $windowReady) {
        throw 'Lock holder did not reach a visible running window; denial process was not started.'
    }

    $beforeWorkspaceFiles = Get-WorkspaceSnapshot
    $beforeBackupFiles = Get-BackupSnapshot
    $deniedRun = Start-VentioProcess @('--restore-local-backup', $backupPath)
    $denied = $deniedRun.Process
    $deadline = [DateTimeOffset]::Now.AddSeconds($DenialExitTimeoutSeconds)
    while ([DateTimeOffset]::Now -lt $deadline) {
        $denied.Refresh()
        if ($denied.HasExited) { break }
        Start-Sleep -Milliseconds 100
    }
    $denied.Refresh()
    if (-not $denied.HasExited) {
        throw "Lock-denial child did not exit within $DenialExitTimeoutSeconds seconds."
    }
    $holder.Refresh()
    if ($holder.HasExited) {
        throw 'The lock-holder process exited during the denial check.'
    }
    $holderStayedOpen = $true
    $afterWorkspaceFiles = Get-WorkspaceSnapshot
    $afterBackupFiles = Get-BackupSnapshot
    if ((ConvertTo-Json -InputObject $beforeWorkspaceFiles -Compress) -ne
        (ConvertTo-Json -InputObject $afterWorkspaceFiles -Compress)) {
        throw 'Workspace files changed during the denied restore attempt.'
    }
    if ((ConvertTo-Json -InputObject $beforeBackupFiles -Compress) -ne
        (ConvertTo-Json -InputObject $afterBackupFiles -Compress)) {
        throw 'Backup files changed during the denied restore attempt.'
    }
    if ($denied.ExitCode -eq 0) {
        throw 'A restore process unexpectedly succeeded while another process held the workspace lock.'
    }

    $holderOut = Get-SanitizedText $holderRun.Stdout.Result
    $holderErr = Get-SanitizedText $holderRun.Stderr.Result
    $deniedOut = Get-SanitizedText $deniedRun.Stdout.Result
    $deniedErr = Get-SanitizedText $deniedRun.Stderr.Result
    $diagnostic = 'Close every Ventio window before restoring this workspace.'
    if (($deniedOut + "`n" + $deniedErr) -notlike "*$diagnostic*") {
        throw 'The denial child exited, but did not emit the reviewed actionable lock-denial diagnostic.'
    }
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stdout.log') -Value $holderOut
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stderr.log') -Value $holderErr
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stdout.log') -Value $deniedOut
    Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stderr.log') -Value $deniedErr

    if (-not (Stop-Child $holder)) {
        throw 'The test-created lock holder could not be closed before the reacquisition check.'
    }
    $holderReleased = $true
    $retryRun = Start-VentioProcess @()
    $retry = $retryRun.Process
    $deadline = [DateTimeOffset]::Now.AddSeconds($StartupTimeoutSeconds)
    $retryWindowReady = $false
    while ([DateTimeOffset]::Now -lt $deadline) {
        $retry.Refresh()
        if ($retry.HasExited) { break }
        if ($retry.MainWindowHandle -ne [IntPtr]::Zero) {
            $retryWindowReady = $true
            break
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $retryWindowReady) {
        throw 'A new process could not acquire the workspace lock after the first process closed.'
    }
    $freshStartupSucceeded = $true
    $passed = $true
}
catch {
    $failureReason = Get-SanitizedText $_.Exception.Message
    throw
}
finally {
    $deniedClosed = Stop-Child $denied
    $retryClosed = Stop-Child $retry
    $holderClosed = Stop-Child $holder
    $cleanupComplete = $deniedClosed -and $retryClosed -and $holderClosed
    if ($null -ne $holderRun) {
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stdout.log') -Value (if ($holderRun.Stdout.Wait(0)) { Get-SanitizedText $holderRun.Stdout.Result } else { '<process output was not completed>' })
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'holder.stderr.log') -Value (if ($holderRun.Stderr.Wait(0)) { Get-SanitizedText $holderRun.Stderr.Result } else { '<process output was not completed>' })
    }
    if ($null -ne $deniedRun) {
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stdout.log') -Value (if ($deniedRun.Stdout.Wait(0)) { Get-SanitizedText $deniedRun.Stdout.Result } else { '<process output was not completed>' })
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'denied.stderr.log') -Value (if ($deniedRun.Stderr.Wait(0)) { Get-SanitizedText $deniedRun.Stderr.Result } else { '<process output was not completed>' })
    }
    if ($null -ne $retryRun) {
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'retry.stdout.log') -Value (if ($retryRun.Stdout.Wait(0)) { Get-SanitizedText $retryRun.Stdout.Result } else { '<process output was not completed>' })
        Set-Content -LiteralPath (Join-Path $evidenceRoot 'retry.stderr.log') -Value (if ($retryRun.Stderr.Wait(0)) { Get-SanitizedText $retryRun.Stderr.Result } else { '<process output was not completed>' })
    }
    if ($cleanupComplete -and $passed -and (Test-Path -LiteralPath $fixtureRoot)) {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
    $logHashes = [ordered]@{}
    foreach ($logFile in Get-ChildItem -LiteralPath $evidenceRoot -File | Sort-Object Name) {
        $logHashes[$logFile.Name] = (Get-FileHash -LiteralPath $logFile.FullName -Algorithm SHA256).Hash
    }
    $result = [ordered]@{
        operation = 'R006 disposable Windows workspace-lock denial process test'
        status = if ($passed) { 'PASS' } else { 'FAIL_OR_INCOMPLETE' }
        startedAt = $startedAt.ToString('o')
        finishedAt = [DateTimeOffset]::Now.ToString('o')
        sourceRevision = $SourceRevision
        leadReviewedGeneratedFiles = [bool]$LeadReviewedGeneratedFiles
        executableSha256 = $actualHash
        platform = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
        architecture = $env:PROCESSOR_ARCHITECTURE
        holderProcessId = if ($null -ne $holder) { $holder.Id } else { $null }
        denialProcessId = if ($null -ne $denied) { $denied.Id } else { $null }
        denialExitCode = if ($null -ne $denied -and $denied.HasExited) { $denied.ExitCode } else { $null }
        denialExitDeadlineSeconds = $DenialExitTimeoutSeconds
        holderStayedOpenThroughDenial = $holderStayedOpen
        workspaceFilesUnchanged = ($null -ne $beforeWorkspaceFiles -and
            $null -ne $afterWorkspaceFiles -and
            (ConvertTo-Json -InputObject $beforeWorkspaceFiles -Compress) -eq
            (ConvertTo-Json -InputObject $afterWorkspaceFiles -Compress))
        backupFilesUnchanged = ($null -ne $beforeBackupFiles -and
            $null -ne $afterBackupFiles -and
            (ConvertTo-Json -InputObject $beforeBackupFiles -Compress) -eq
            (ConvertTo-Json -InputObject $afterBackupFiles -Compress))
        firstLockReleased = $holderReleased
        freshProcessReacquiredLock = $freshStartupSucceeded
        onlyOwnedChildProcessesTerminated = $cleanupComplete
        fixtureDisposition = if ($passed -and $cleanupComplete) { 'removed' } else { 'retained for inspection' }
        fixtureLeaf = [System.IO.Path]::GetFileName($fixtureRoot)
        expectedDiagnostic = 'Close every Ventio window before restoring this workspace.'
        failureReason = $failureReason
        evidenceFileSha256 = $logHashes
    }
    $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $evidenceRoot 'summary.json')
    Write-Output "Result: $($result.status)"
    Write-Output "Evidence: $([System.IO.Path]::GetFileName($evidenceRoot)) under Windows TEMP"
}

if (-not $passed) { exit 1 }
