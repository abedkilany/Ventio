# R006 D-006 — B4 completion preparation

**Status:** PREPARED / NOT_RUN. **Basis:** `7efa5afe208fc824715685ff1a8b903f8c4e7c77` (`lead/refactoring-r006-repairs`). **Branch:** `worker/r006-d006-b4-prep`. This preparation does not advance the repair branch. All tests, analyzers, format checks, builds, and Actions remain on HOLD pending Lead review and the separately required resume. No B1/B2/B3 execution is part of this preparation.

## Evidence reviewed

- `B4_LOCAL_WINDOWS_EVIDENCE.md` records a Debug executable build at revision 7efa5af and reported executable SHA-256 `E50A2557D80F2107B0B8E2A5E2DCDB8FCA71B609940FCB5EAB95FD97688E08FA`. The reported Windows restore replaced packages, records, and attachment bytes; backup owner reauthentication was required. The two-process attempt was rejected by the exclusive lock, but emitted an unhandled `PathAccessException` at `RandomAccessFile.lock`; the second process remained alive after five seconds. Existing Target listing showed no stage/rollback/journal residue, but did not contain a durable queue file. It had no seeded pending marker. Workspace/owner ID equivalence, actual startup recovery, and volume-space corroboration remain unproven. The final process inventory was not captured. The three generated plugin files left by the owner’s local build need Lead review before claiming clean executable provenance.
- `B3_LOCAL_WINDOWS_EVIDENCE.md` records one Windows pass (1/0/0) with checkpoints through repeated numbering preview, saved record/relationship, and reopen verification. The evidence associates a 7618283 checkout plus the reviewed scroll-only test change committed as 7efa5af; three generated Windows plugin files remained locally modified and the archive itself lacks Git provenance. Preserve this pass; do not repeat B3.
- Existing B2 PASS on run 46638414916 remains evidence on 299d92a; the later repair only changed the B3 test and its local UI navigation. Do not repeat B2.

## Lock-denial source diagnosis and proposed correction

`main()` in `packages/ventio_native_client/lib/main.dart` initializes Flutter and opens best-effort diagnostics, then awaits `LocalApplicationComposition.compose` before calling `runApp`. In `app_composition.dart`, composition opens the lock file and awaits `RandomAccessFile.lock(FileLock.exclusive)`. The catch closes the failed lock handle and rethrows the platform exception. There is no startup catch around `compose`, so Flutter has been initialized but no widget tree is mounted; the unhandled exception is printed while the Windows process/window stays alive. The evidence places denial before restore, workspace database opens, and business assertions.

Smallest proposed correction, **not implemented pending Lead review**:

1. Convert only exclusive-lock acquisition failure to a typed, path-free workspace-lock-denied startup exception after closing and clearing the failed handle. Keep unsafe lock-path failures and other startup errors distinct.
2. Catch that typed denial in `main()` before `runApp`; write a fixed actionable message to stderr, close the diagnostics handle, flush stderr, and terminate with a nonzero process exit. Do not weaken exclusive locking or move recovery/restore/store opening before lock acquisition. Do not log paths, credentials, or raw OS exception text.
3. Keep UI/other startup failures on their existing paths; the catch should be specific to lock denial. If Lead prefers a visible in-app dialog, it still needs a bounded close/exit path and must not leave an unmounted Flutter process running.

Regression assertions to retain with the implementation (NOT_RUN):

- First disposable app process reaches its window and owns the target lock.
- A second process targeting the same support directory exits nonzero within 10 seconds and emits the fixed remediation message; it does not hang with an unhandled exception or restore any file.
- The first process remains alive through denial; target/backup hashes and workspace state are unchanged; only the probe-created child processes are closed by cleanup.
- Once the first process closes, a fresh process can acquire the same disposable lock. Lock denial must not poison future startup.

This shutdown correction is separable from the already demonstrated successful restore and initial lock rejection, but it is required to close the B4 lock-denial process obligation. It does not expand product capability scope; if Lead declines the correction, record the denial-process liveness failure as an explicit B4 acceptance blocker rather than treating the earlier lock rejection as complete.

The unrun process test is `tools/verification/Test-R006WorkspaceLockDenial.ps1`. It creates a new uniquely named support fixture under Windows TEMP, requires the expected executable hash and exact source revision, checks the holder window before starting the denial process, imposes a bounded exit time, sanitizes paths in captured logs, and only closes processes it created. On failure it retains the fixture and evidence. It has not been parsed or executed because checks and runs are on HOLD.

## B4 completion procedure for the authorized Windows operator

Do not execute this section until Lead has reviewed this preparation and explicitly released the execution HOLD. Do not remote into or inspect the Owner’s PC. Preserve `Ventio-R006-B4-2852d37d8902491eb5773566249da020` and the original Source, Target, Backups, and evidence exactly as supplied. Do not use production support folders or unrelated processes.

### 1. Provenance and isolation preflight

- On the actual Windows x64 desktop, identify the exact Debug executable, its SHA-256, source checkout revision, `flutter --version --machine`, `dart --version`, PowerShell version, OS build, and the generated Windows plugin diff. Require Lead review of the owner’s generated-file differences. The previously reported executable hash is `E50A2557D80F2107B0B8E2A5E2DCDB8FCA71B609940FCB5EAB95FD97688E08FA`; do not assume another binary is equivalent. No Release build.
- Confirm all Ventio processes are closed before read-only inspection. Record the existing synthetic paths and recursive relative-file hashes for Source, Target, and Backups. Inspect closed SQLite files read-only; never open them through the app or modify them. For workspace identity compare `local_workspace.workspace_id` and `local_workspace.owner_user_id`; for records compare logical keys/data, `pending_command_id`, `authority_state`, and schema version; compare attachment rows and each blob digest with the backup manifest. Record whether the existing durable queue exists and its full-file hash. A missing queue or marker is a GAP, not a pass.
- Keep new fixtures in a newly generated, unique child under Windows TEMP with a clear `Ventio-R006-B4-followup-<guid>` name. Keep backup input and evidence output outside the new target support directory. Write a manifest of fixture IDs, expected values and SHA-256 values; include no passwords, credential verifiers, Host tokens, or production paths.

### 2. Actual executable restore, identity, marker, queue, and volume path

For a new fully synthetic fixture, the unrun helper `packages/ventio_native_client/tool/r006_b4_fixture.dart` follows the existing S020 backup/restore services and creates distinct Source, Target, RecoveryTarget, and Backups directories. It seeds one active declarative package, a record with a pending marker, a valid pending queue command, and a separate interrupted-recovery journal. It writes fixture IDs and hashes to `fixture-manifest.json`; its three commands are `prepare`, `verify-restored`, and `verify-recovered`. The helper is test-only, bounded to a new direct child of Windows TEMP named `Ventio-R006-B4-followup-<guid>`, and has not been executed, formatted, or analyzed.

Future operator sequence after Lead review and explicit execution release (all commands below are NOT_RUN):

```powershell
Set-Location <reviewed-checkout>\packages\ventio_native_client
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('Ventio-R006-B4-followup-' + [guid]::NewGuid().ToString('N'))
$prepared = dart run tool/r006_b4_fixture.dart prepare $fixtureRoot | ConvertFrom-Json
$targetSupport = Join-Path $fixtureRoot 'Target'
$backupFolder = Join-Path (Join-Path $fixtureRoot 'Backups') $prepared.backupLeaf
$env:VENTIO_APP_SUPPORT_DIRECTORY = $targetSupport
& $candidateExe --restore-local-backup $backupFolder
# Complete the synthetic owner re-authentication gate in the visible app, then close only this process.
dart run tool/r006_b4_fixture.dart verify-restored $fixtureRoot

$recoverySupport = Join-Path $fixtureRoot 'RecoveryTarget'
$env:VENTIO_APP_SUPPORT_DIRECTORY = $recoverySupport
& $candidateExe
# Wait for actual startup recovery, then close only this process.
dart run tool/r006_b4_fixture.dart verify-recovered $fixtureRoot
```

Use the same verified executable, revision, and Debug artifact throughout. Preserve the generated fixture and evidence if any step fails; delete only this unique root after all postchecks pass and Lead approves cleanup.

- The helper prepares a synthetic owner workspace with one active declarative package, a record and attachment; one record with a known pending marker; and a real, valid `LocalCommandQueue` database at `Target/ventio_native_client.sqlite3` containing a synthetic pending command. Keep source, backup, target, and evidence roots distinct. Capture the queue hash and source/backup manifest before restore. Do not substitute the historical plain-text queue sentinel for a valid queue database.
- Before restore, call the same Windows API used by S020 and record caller-available bytes. Compute the conservative requirement from backup payload bytes, prior target workspace bytes, and `backupBytes ~/ 10 + 1 MiB`. Never fill the volume or alter filesystem settings:

  ```powershell
  Add-Type @'
  using System;
  using System.Runtime.InteropServices;
  public static class R006VolumeSpace {
    [DllImport("kernel32.dll", EntryPoint="GetDiskFreeSpaceExW", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern bool GetDiskFreeSpaceEx(string path, out ulong callerAvailable, out ulong totalBytes, out ulong totalFree);
  }
  '@
  [UInt64]$callerAvailable = 0
  [UInt64]$totalBytes = 0
  [UInt64]$totalFree = 0
  if (-not [R006VolumeSpace]::GetDiskFreeSpaceEx($targetSupport, [ref]$callerAvailable, [ref]$totalBytes, [ref]$totalFree)) {
    throw "GetDiskFreeSpaceExW failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
  }
  [pscustomobject]@{ callerAvailableBytes = $callerAvailable; totalVolumeBytes = $totalBytes; totalFreeBytes = $totalFree }
  ```
- Set only the process-scoped support path and invoke the exact executable from its directory:

  ```powershell
  $env:VENTIO_APP_SUPPORT_DIRECTORY = $targetSupport
  & $candidateExe --restore-local-backup $backupFolder
  ```

  Complete the restored-owner reconfiguration gate with synthetic credentials, then close only that launched fixture process. Capture sanitized stdout/stderr, UI result, process exit/close result, pre/post hashes and relative file inventory. Successful actual restore exercises the app’s Windows `GetDiskFreeSpaceEx` and lock path. Record the independent `GetDiskFreeSpaceExW` measurement as corroboration; do not infer its returned bytes from UI success alone.
- After the process closes, read SQLite files read-only. Require original workspace ID and owner user ID, new verifier/re-auth gate completion without recording the verifier, equivalent active packages/schemas/records/attachments, unchanged pending marker, unchanged durable queue full-file hash and pending queue entry, and no Host transmission/replay. Require backup manifest hashes to match restored database and blob payloads. Require no journal, stage, rollback, or temp residue after success.

### 3. Actual interrupted-startup recovery and exclusive-lock denial

- Use a second, separate synthetic `RecoveryTarget`. Preserve its prior database/attachment hashes. Apply the existing S020 interruption fixture seam at `replaced:ventio_extensions.sqlite3` to produce a valid interrupted journal plus rollback copy, then close that fixture process. Start the actual Debug executable normally with this recovery support path (no restore argument). Startup must recover before opening the stores. Close only the launched process, then inspect the files read-only: prior workspace and attachment hashes/data must be restored; journal/stage/rollback/marker artifacts must be cleaned as specified by recovery. The interruption fixture itself is a setup step, not proof of actual executable recovery.
- Run the dedicated lock-denial process test after provenance review, substituting only verified values:

  ```powershell
  ./tools/verification/Test-R006WorkspaceLockDenial.ps1 `
    -Executable $candidateExe `
    -RepositoryRoot $reviewedCheckout `
    -BackupDirectory $backupFolder `
    -ExpectedExecutableSha256 $expectedExeSha256 `
    -SourceRevision 7efa5afe208fc824715685ff1a8b903f8c4e7c77 `
    -LeadReviewedGeneratedFiles
  ```

  Require first-window readiness; second-process nonzero exit within 10 seconds; exact actionable diagnostic; first process still alive through denial; unchanged target hashes; then release only these test-created processes. Preserve evidence on any failure. This script is test code only and is NOT_RUN.

### 4. Remaining automated Windows B1 gate (future, NOT_RUN)

- B1 is still on HOLD. After Lead review and an explicit RESUME, use the existing pinned local runner in the exact reviewed repair checkout and disposable Windows environment:

  ```powershell
  ./tools/verification/Invoke-LocalWindowsVerification.ps1 `
    -Operation full-regression `
    -EvidenceRoot $evidenceRoot
  ```

  Omit `-IncludeRelease`. Capture the exact Git SHA, dirty/generated-file status, toolchain, evidence directory, command exit, each suite’s pass/fail/skip totals and log hashes. B1 includes the comprehensive Native suite, formatter/analyzer, Core and Wave2 contracts, Windows SQLite and Builder integration. Do not dispatch or repeat B2/B3; preserve B2 remote PASS and the reviewed owner-operated B3 PASS separately. B1 completion does not by itself complete B4 or close S020.

## Current disposition

Preparation only. B4 remains PARTIAL; B1/B4 execution NOT_RUN under HOLD. B2/B3 evidence is preserved and no rerun is proposed. No production files changed, no build or test ran, no workflow was dispatched, and no acceptance claim is made. Lead review is the next step.
