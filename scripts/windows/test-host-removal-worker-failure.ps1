$ErrorActionPreference = 'Stop'
$sourcePath = Join-Path $PSScriptRoot 'remove-host-installation.ps1'
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($sourcePath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'HOST_REMOVAL_WORKER_SCRIPT_PARSE_FAILED' }
$definition = $ast.Find({
  param($node)
  $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -ceq 'Get-SystemWorkerCompletionFailureCode'
}, $true)
if ($null -eq $definition) { throw 'HOST_REMOVAL_WORKER_COMPLETION_CHECK_MISSING' }
. ([scriptblock]::Create($definition.Extent.Text))

foreach ($functionName in @('Write-SystemWorkerDiagnostic', 'Invoke-SystemRemovalWorker', 'ConvertTo-PowerShellSingleQuotedLiteral')) {
  $node = $ast.Find({
    param($candidate)
    $candidate -is [Management.Automation.Language.FunctionDefinitionAst] -and
      $candidate.Name -ceq $functionName
  }, $true)
  if ($null -eq $node) { throw ('HOST_REMOVAL_TEST_FUNCTION_MISSING_' + $functionName.ToUpperInvariant()) }
  . ([scriptblock]::Create($node.Extent.Text))
}

function Assert-WorkerResult([bool] $Condition, [string] $FailureCode) {
  if (-not $Condition) { throw $FailureCode }
}

$statusPath = Join-Path $env:TEMP ('remove-status-' + [guid]::NewGuid().ToString('N') + '.json')
Assert-WorkerResult (-not (Test-Path -LiteralPath $statusPath)) 'TEST_STATUS_FILE_MUST_BE_MISSING'

# Reproduce Task Scheduler's whole-second timestamp falling before the
# millisecond-precision parent start time in the same second.
$startedAt = [DateTime]::new(2026, 11, 28, 11, 31, 47, 800)
$lastRunTime = [DateTime]::new(2026, 11, 28, 11, 31, 47)
Assert-WorkerResult ($lastRunTime -lt $startedAt) 'TEST_MUST_REPRODUCE_SUBSECOND_TIMESTAMP_ROUNDING'
$failure = Get-SystemWorkerCompletionFailureCode 'Ready' $lastRunTime 1
Assert-WorkerResult ($failure -ceq 'HOST_REMOVAL_SYSTEM_WORKER_EXITED_1') 'NONZERO_EXIT_WITHOUT_STATUS_MUST_FAIL_PROMPTLY'
Assert-WorkerResult (-not (Test-Path -LiteralPath $statusPath)) 'FAILURE_TEST_MUST_NOT_CREATE_STATUS_FILE'

$successWithoutStatus = Get-SystemWorkerCompletionFailureCode 'Ready' $lastRunTime 0
Assert-WorkerResult ($successWithoutStatus -ceq 'HOST_REMOVAL_SYSTEM_WORKER_RESULT_MISSING') 'ZERO_EXIT_WITHOUT_STATUS_MUST_BE_CLASSIFIED'
$pending = Get-SystemWorkerCompletionFailureCode 'Ready' ([DateTime]::MinValue) 1
Assert-WorkerResult ($null -eq $pending) 'UNSTARTED_TASK_MUST_NOT_BE_MISTAKEN_FOR_A_COMPLETED_WORKER'
$otherFailure = Get-SystemWorkerCompletionFailureCode 'Ready' $lastRunTime 5
Assert-WorkerResult ($otherFailure -ceq 'HOST_REMOVAL_SYSTEM_WORKER_EXITED_00000005') 'OTHER_NONZERO_TASK_RESULTS_MUST_BE_PRESERVED'

# Exercise the actual parent worker lifecycle with Task Scheduler cmdlets
# mocked. The task is reported Ready with exit code 1 and no status JSON.
$script:MockRemovalTaskRegistered = $false
$script:MockRemovalTaskName = ''
$script:MockRemovalTaskInfo = $null
$script:MockActionArguments = ''
$script:MockSystemPowerShell = ''
function New-ScheduledTaskAction([string] $Execute, [string] $Argument) {
  $script:MockActionArguments = $Argument
  return [pscustomobject]@{}
}
function New-ScheduledTaskPrincipal { return [pscustomobject]@{} }
function New-ScheduledTaskSettingsSet { return [pscustomobject]@{} }
function Register-ScheduledTask([string] $TaskName) {
  $script:MockRemovalTaskRegistered = $true
  $script:MockRemovalTaskName = $TaskName
}
function Start-ScheduledTask([string] $TaskName) {
  $encodedMatch = [regex]::Match($script:MockActionArguments, '-EncodedCommand\s+(\S+)')
  if (-not $encodedMatch.Success) { throw 'TEST_WORKER_ACTION_MUST_USE_ENCODED_BOOTSTRAP' }
  & $script:MockSystemPowerShell -NoLogo -NoProfile -NonInteractive -EncodedCommand $encodedMatch.Groups[1].Value | Out-Null
  $processExitCode = $LASTEXITCODE
  $now = [DateTime]::Now
  $script:MockRemovalTaskInfo = [pscustomobject]@{
    LastRunTime = [DateTime]::new($now.Year, $now.Month, $now.Day, $now.Hour, $now.Minute, $now.Second)
    LastTaskResult = $processExitCode
  }
}
function Get-ScheduledTask([string] $TaskName) {
  if ($script:MockRemovalTaskRegistered -and $TaskName -ceq $script:MockRemovalTaskName) {
    return [pscustomobject]@{ State = 'Ready' }
  }
  return $null
}
function Get-ScheduledTaskInfo([string] $TaskName) { return $script:MockRemovalTaskInfo }
function Unregister-ScheduledTask([string] $TaskName, [switch] $Confirm) {
  $script:MockRemovalTaskRegistered = $false
}
function Stop-ScheduledTask([string] $TaskName) { }
function ConvertTo-WindowsCommandLineArgument([string] $Value) { return '"' + $Value + '"' }
function Assert-TrustedRemovalScript { }

$mockRoot = Join-Path $env:TEMP ('VentioWorkerFailureTest-' + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $mockRoot 'host-payload'
$setupDirectory = Join-Path $payload 'setup'
[void](New-Item -ItemType Directory -Path $setupDirectory -Force)
$windowsPowerShell51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$systemPowerShell = if (Test-Path -LiteralPath $windowsPowerShell51 -PathType Leaf) {
  $windowsPowerShell51
} else {
  (Get-Process -Id $PID).Path
}
$script:MockSystemPowerShell = $systemPowerShell
$removalScriptPath = Join-Path $setupDirectory 'remove-host-installation.ps1'
$scriptParseFailure = 'function {'
Set-Content -LiteralPath $removalScriptPath -Value $scriptParseFailure -Encoding ascii
$Phase = 'remove-data'
$SystemWorkerDiagnosticPath = ''
try {
  $lifecycleFailure = $null
  try {
    Invoke-SystemRemovalWorker 'remove-data'
  } catch {
    $lifecycleFailure = [string]$_.Exception.Message
  }
  Assert-WorkerResult ($lifecycleFailure -ceq 'HOST_REMOVAL_SYSTEM_WORKER_EXITED_1') ('PARENT_MUST_REPORT_MISSING_STATUS_AND_NONZERO_TASK_RESULT_PROMPTLY_' + [string]$lifecycleFailure)
  Assert-WorkerResult (-not $script:MockRemovalTaskRegistered) 'FAILED_WORKER_TASK_MUST_BE_REMOVED'
  $workerLogs = @(Get-ChildItem -LiteralPath $setupDirectory -Filter 'remove-worker-*.log' -File)
  Assert-WorkerResult ($workerLogs.Count -eq 1) 'FAILED_WORKER_MUST_LEAVE_ONE_DIAGNOSTIC_LOG'
  $logText = Get-Content -LiteralPath $workerLogs[0].FullName -Raw
  Assert-WorkerResult ($logText.Contains('worker-bootstrap-failed') -and $logText.Contains('HOST_REMOVAL_SYSTEM_WORKER_BOOTSTRAP_FAILED')) 'BOOTSTRAP_FAILURE_MUST_BE_WRITTEN_TO_DURABLE_WORKER_LOG'
  Assert-WorkerResult ($logText.Contains('worker-exited-without-status') -and $logText.Contains('LastTaskResult=1')) 'PARENT_DIAGNOSTIC_MUST_PRESERVE_TASK_EXIT_RESULT'
  Assert-WorkerResult (@(Get-ChildItem -LiteralPath $setupDirectory -Filter 'remove-status-*.json' -File).Count -eq 0) 'FAILURE_TEST_MUST_NOT_LEAVE_STATUS_JSON'
} finally {
  if (Test-Path -LiteralPath $mockRoot) {
    Remove-Item -LiteralPath $mockRoot -Recurse -Force
  }
}

Write-Output 'HOST_REMOVAL_WORKER_FAILURE_WITHOUT_STATUS_PASS'
Write-Output 'HOST_REMOVAL_SUBSECOND_LASTRUNTIME_ROUNDING_PASS'
Write-Output 'HOST_REMOVAL_WORKER_FAILURE_CLEANUP_AND_DIAGNOSTICS_PASS'
