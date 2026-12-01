# R006 D-007 — corrected B4 procedure and lock-denial shutdown

**Status:** D-007 CORRECTIONS IMPLEMENTED / NOT_RUN. **Implementation basis:** D-006 preparation commit `ad5d8dd25e5594f7401290e893a034101e82bfd9`, itself based on exact repair head `7efa5afe208fc824715685ff1a8b903f8c4e7c77`. **Branch:** `worker/r006-d007-lockfix`. All tests, builds, formatter/analyzer/parser checks, and Actions remain on HOLD. No B1/B2/B3 execution is part of this work.

## Evidence reviewed

- `B4_LOCAL_WINDOWS_EVIDENCE.md` records a Debug executable build at revision 7efa5af and reported executable SHA-256 `E50A2557D80F2107B0B8E2A5E2DCDB8FCA71B609940FCB5EAB95FD97688E08FA`. The reported Windows restore replaced packages, records, and attachment bytes; backup owner reauthentication was required. The two-process attempt was rejected by the exclusive lock, but emitted an unhandled `PathAccessException` at `RandomAccessFile.lock`; the second process remained alive after five seconds. Existing Target listing showed no stage/rollback/journal residue, but did not contain a durable queue file. It had no seeded pending marker. Workspace/owner ID equivalence, actual startup recovery, and volume-space corroboration remain unproven. The final process inventory was not captured. The three generated plugin files left by the owner’s local build need Lead review before claiming clean executable provenance.
- `B3_LOCAL_WINDOWS_EVIDENCE.md` records one Windows pass (1/0/0) with checkpoints through repeated numbering preview, saved record/relationship, and reopen verification. The evidence associates a 7618283 checkout plus the reviewed scroll-only test change committed as 7efa5af; three generated Windows plugin files remained locally modified and the archive itself lacks Git provenance. Preserve this pass; do not repeat B3.
- Existing B2 PASS on run 46638414916 remains evidence on 299d92a; the later repair only changed the B3 test and its local UI navigation. Do not repeat B2.

## Lock-denial source diagnosis and implemented correction

`main()` in `packages/ventio_native_client/lib/main.dart` initializes Flutter and opens best-effort diagnostics, then awaits `LocalApplicationComposition.compose` before calling `runApp`. In `app_composition.dart`, composition opens the lock file and awaits `RandomAccessFile.lock(FileLock.exclusive)`. The catch closes the failed lock handle and rethrows the platform exception. There is no startup catch around `compose`, so Flutter has been initialized but no widget tree is mounted; the unhandled exception is printed while the Windows process/window stays alive. The evidence places denial before restore, workspace database opens, and business assertions.

The narrowly authorized correction is implemented on the separate review branch:

1. `LocalApplicationComposition` converts only Windows `FileSystemException` lock error 33 after it clears the static handle and performs a two-second best-effort close. Open/path errors, other lock errors, and all other startup failures retain their original exception path and stack.
2. `main()` catches only the path-free `WorkspaceLockDeniedException` before `runApp`, writes `Close every Ventio window before restoring this workspace.`, bounds stderr flush and diagnostics close to two seconds each, then exits with code 1. Neither raw OS text nor a path is included. Failure to write or close diagnostics cannot prevent exit.
3. The exclusive lock still precedes interrupted recovery, restore, and both workspace stores. Normal startup and UI error handling retain their prior paths.

Regression assertions in the implementation (NOT_RUN):

- First disposable app process reaches its window and owns the target lock.
- A second process targeting the same support directory exits nonzero within 10 seconds and emits the fixed remediation message; it does not hang with an unhandled exception or restore any file.
- The first process remains alive through denial; target/backup hashes and workspace state are unchanged; only the probe-created child processes are closed by cleanup.
- Once the first process closes, a fresh process can acquire the same disposable lock. Lock denial must not poison future startup.

This shutdown correction is separable from the already demonstrated successful restore and initial lock rejection, but it is required to close the B4 lock-denial process obligation. It does not expand product capability scope; if Lead declines the correction, record the denial-process liveness failure as an explicit B4 acceptance blocker rather than treating the earlier lock rejection as complete.

The regression coverage is `packages/ventio_native_client/test/architecture/app_composition_test.dart` plus the unrun actual Windows process test `tools/verification/Test-R006WorkspaceLockDenial.ps1`. The process harness requires PowerShell 7, the mandatory exact reviewed revision, executable SHA-256 and Lead-reviewed generated-diff SHA-256; it rejects untracked or unrelated dirty source. It accepts only the new synthetic D-007 backup fixture under Windows TEMP, never the Owner’s earlier fixture path. Each app child receives isolated process-scoped support/trace paths, with `GH_TOKEN` removed from that child only. Holder readiness requires the app’s opt-in `app.main_ui.ready` trace, a visible window, and three identical workspace database snapshots. Child output is collected only after exit and with a two-second bound; cleanup/output/evidence failures force FAIL_OR_INCOMPLETE. Failure artifacts are retained. The harness has not been executed or parsed because execution and parser checks are on HOLD.

## B4 completion procedure for the authorized Windows operator

Do not execute this section until Lead has reviewed this preparation and explicitly released the execution HOLD. Do not remote into or inspect the Owner’s PC. Preserve `Ventio-R006-B4-2852d37d8902491eb5773566249da020` and the original Source, Target, Backups, and evidence exactly as supplied. Do not use production support folders or unrelated processes.

### 1. Provenance and isolation preflight

- On the actual Windows x64 desktop, identify the exact Debug executable, its SHA-256, source checkout revision, `flutter --version --machine`, `dart --version`, PowerShell version, OS build, and the generated Windows plugin diff. Require Lead review of the owner’s generated-file differences. The previously reported executable hash is `E50A2557D80F2107B0B8E2A5E2DCDB8FCA71B609940FCB5EAB95FD97688E08FA`; do not assume another binary is equivalent. No Release build.
- On an isolated checkout of the Lead-reviewed D-007 commit, the future Debug build command is `flutter build windows --debug --no-pub --target lib/main.dart`. It is NOT_RUN. Record the revision and tool versions first. Inspect the three tracked generated plugin paths; if build dirties them, Lead reviews that exact diff and supplies its SHA-256. The fixture helper and lock harness reject every other changed/untracked file and require this reviewed generated-diff hash.
- For that future run, compute and retain `git diff --name-only HEAD`, then use `git diff --binary HEAD --output=<temporary-file>` and `Get-FileHash -Algorithm SHA256` on that file. Compare the exact patch against the three generated paths before Lead supplies `$expectedGeneratedDiffSha256`. Read the SHA from `git rev-parse HEAD` after the reviewed D-007 commit is available; neither the helper nor process script embeds a self-referential revision.
- Confirm all Ventio processes are closed before read-only inspection. Record the existing synthetic paths and recursive relative-file hashes for Source, Target, and Backups. Inspect closed SQLite files read-only; never open them through the app or modify them. For workspace identity compare `local_workspace.workspace_id` and `local_workspace.owner_user_id`; for records compare logical keys/data, `pending_command_id`, `authority_state`, and schema version; compare attachment rows and each blob digest with the backup manifest. Record whether the existing durable queue exists and its full-file hash. A missing queue or marker is a GAP, not a pass.
- Keep new fixtures in a newly generated, unique child under Windows TEMP with a clear `Ventio-R006-B4-followup-<guid>` name. Keep backup input and evidence output outside the new target support directory. Write a manifest of fixture IDs, expected values and SHA-256 values; include no passwords, credential verifiers, Host tokens, or production paths.

### 2. Actual executable restore, identity, marker, queue, and volume path

For a new fully synthetic fixture, the unrun helper `packages/ventio_native_client/tool/r006_b4_fixture.dart` follows the current S020 restore test ordering and creates distinct Source, Target, RecoveryTarget, and Backups directories. It seeds two active declarative packages and records, marks the first record pending, verifies exact `PENDING` authority state before attachment setup, then adds an attachment to the second record (matching the existing S020 fixture order). Before backup it authenticates the reopened synthetic source owner; attachment service creation and store closure are inside `try/finally`. The Target contains a valid pending queue database. A separate RecoveryTarget has a deliberately interrupted restore journal. The manifest records IDs and hashes, exact source revision, Lead-reviewed generated-diff hash/path list, protected target byte requirement and backup payload bytes. Every backup manifest row is validated; only the reauthenticated `local_users` table is excluded from logical comparison of the extension database, while all other tables/schema, workspace/owner IDs and physical backup/blob hashes are checked. The helper has `prepare`, `verify-restored`, and `verify-recovered` commands. Prepare and verify both enforce direct-child TEMP containment and PowerShell reparse-point checks. It has not been executed, formatted, or analyzed.

Future operator sequence after Lead review and explicit execution release (all commands below are NOT_RUN):

```powershell
$reviewedCheckout = '<absolute path to isolated checkout of the reviewed D-007 commit>'
$reviewedSourceRevision = '<exact reviewed D-007 commit SHA from WRMP>'
$expectedGeneratedDiffSha256 = '<SHA-256 of the Lead-reviewed git diff --binary HEAD>'
$candidateExe = Join-Path $reviewedCheckout 'packages\ventio_native_client\build\windows\x64\runner\Debug\ventio_native_client.exe'
$expectedExeSha256 = '<independently recorded SHA-256 for this exact executable>'
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('Ventio-R006-B4-followup-' + [guid]::NewGuid().ToString('N'))
$evidenceRoot = Join-Path ([IO.Path]::GetTempPath()) ('Ventio-R006-B4-evidence-' + [guid]::NewGuid().ToString('N'))
if ((Test-Path -LiteralPath $fixtureRoot) -or (Test-Path -LiteralPath $evidenceRoot)) { throw 'Fixture/evidence path exists; refusing reuse.' }
New-Item -ItemType Directory -Path $evidenceRoot | Out-Null
Set-Location (Join-Path $reviewedCheckout 'packages\ventio_native_client')
$prepared = dart run tool/r006_b4_fixture.dart prepare $fixtureRoot $reviewedSourceRevision $expectedGeneratedDiffSha256 | ConvertFrom-Json
$targetSupport = Join-Path $fixtureRoot 'Target'
$recoverySupport = Join-Path $fixtureRoot 'RecoveryTarget'
$backupFolder = Join-Path (Join-Path $fixtureRoot 'Backups') $prepared.backupLeaf
# Stop here if the volume-space check below fails. Do not launch Ventio first.
```

Use PowerShell 7 from a clean, isolated checkout of the reviewed D-007 commit. The only permitted dirty paths are the three generated Windows plugin files; Lead must inspect their exact diff and supply its SHA-256. The helper checks the commit SHA and generated-diff SHA itself; the process harness repeats both checks and independently compares the executable SHA-256. There is no review bypass flag or SHA hardcoded into the code. Use the same verified executable, revision and generated diff throughout. Preserve the generated fixture and evidence if any step fails; delete only this unique root after all postchecks pass and Lead approves cleanup.

- The helper prepares a synthetic owner workspace with two active declarative packages and records, an attachment on the second record, and one record with a known pending marker; and a real, valid `LocalCommandQueue` database at `Target/ventio_native_client.sqlite3` containing a synthetic pending command. Keep source, backup, target, and evidence roots distinct. Capture the queue hash and source/backup manifest before restore. Do not substitute the historical plain-text queue sentinel for a valid queue database.
- Before restore, call the same Windows API used by S020 and record caller-available bytes. The helper manifest provides `backupPayloadBytes`, `priorTargetProtectedBytes` (the extension DB plus its SQLite sidecars and attachment tree, matching the service’s protected-byte calculation), `safetyMarginBytes`, and `requiredRestoreBytes = backupPayloadBytes + priorTargetProtectedBytes + backupPayloadBytes ~/ 10 + 1 MiB`. Compare `callerAvailableBytes` against `requiredRestoreBytes`; if insufficient, record the values and stop without attempting restore or changing the volume. Save the measured values under the new fixture’s evidence root:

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
  $fixtureManifest = Get-Content -LiteralPath (Join-Path $fixtureRoot 'fixture-manifest.json') -Raw | ConvertFrom-Json
  $requiredBytes = [UInt64]$fixtureManifest.requiredRestoreBytes
  $spaceEvidence = [pscustomobject]@{
    callerAvailableBytes = $callerAvailable
    totalVolumeBytes = $totalBytes
    totalFreeBytes = $totalFree
    backupPayloadBytes = $fixtureManifest.backupPayloadBytes
    priorTargetProtectedBytes = $fixtureManifest.priorTargetProtectedBytes
    safetyMarginBytes = $fixtureManifest.safetyMarginBytes
    requiredRestoreBytes = $requiredBytes
    sufficient = ($callerAvailable -ge $requiredBytes)
  }
  $spaceEvidence | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $evidenceRoot 'volume-space.json')
  if (-not $spaceEvidence.sufficient) { throw 'Available volume space is below the safe restore requirement.' }
  ```
- Only after the recorded volume measurement is sufficient, launch the actual restore executable once against the synthetic Target, then launch the actual app once against RecoveryTarget for startup recovery. For each launch, save and restore inherited `VENTIO_APP_SUPPORT_DIRECTORY` and `GH_TOKEN` in `try/finally`; clear `GH_TOKEN` in the child environment. Capture stdout/stderr to temporary raw files, redact repository, fixture, evidence, and profile paths into retained sanitized logs, and delete raw logs. Capture exit/close result, UI checkpoint, pre/post hashes, and relative file inventory. Stop if any child fails or cleanup fails. The volume measurement above is recorded under the unique evidence root; actual restore also exercises the app’s Windows disk-space and lock path. Do not repeat either executable case.
- After the process closes, read SQLite files read-only. Require original workspace ID and owner user ID, new verifier/re-auth gate completion without recording the verifier, equivalent active packages/schemas/records/attachments, unchanged pending marker, unchanged durable queue full-file hash and pending queue entry, and no Host transmission/replay. Require backup manifest hashes to match restored database and blob payloads. Require no journal, stage, rollback, or temp residue after success.

### 3. Actual interrupted-startup recovery and exclusive-lock denial

- Use a second, separate synthetic `RecoveryTarget`. Preserve its prior database/attachment hashes. Use the helper-prepared interrupted journal and rollback copy in the separate synthetic RecoveryTarget; do not repeat fixture setup. Start the actual Debug executable normally with this recovery support path (no restore argument). Startup must recover before opening the stores. Close only the launched process, then inspect the files read-only: prior workspace and attachment hashes/data must be restored; journal/stage/rollback/marker artifacts must be cleaned as specified by recovery. The interruption fixture itself is a setup step, not proof of actual executable recovery.
- Run the dedicated lock-denial process test after provenance review, substituting only verified values:

  ```powershell
  Set-Location $reviewedCheckout
  ./tools/verification/Test-R006WorkspaceLockDenial.ps1 `
    -Executable $candidateExe `
    -RepositoryRoot $reviewedCheckout `
    -BackupDirectory $backupFolder `
    -SourceRevision $reviewedSourceRevision `
    -ExpectedExecutableSha256 $expectedExeSha256 `
    -ExpectedGeneratedDiffSha256 $expectedGeneratedDiffSha256
  ```

  Require `app.main_ui.ready` trace plus visible window and three stable workspace snapshots for the holder; second-process nonzero exit within 10 seconds; exact actionable diagnostic; first process still alive through denial; unchanged target and backup hashes; then release only these test-created processes. Output is collected only after process exit with bounded waits. The script changes environment only in its child processes, clears `GH_TOKEN` in the child, and never selects or terminates unrelated processes. Preserve evidence on any failure. This script is test code only and is NOT_RUN.

### 4. Remaining automated Windows B1 gate (future, NOT_RUN)

- B1 is still on HOLD. After Lead review and an explicit RESUME, use the existing pinned local runner in the exact reviewed repair checkout and disposable Windows environment:

  ```powershell
  ./tools/verification/Invoke-LocalWindowsVerification.ps1 `
    -Operation full-regression `
    -EvidenceRoot $evidenceRoot
  ```

  Omit `-IncludeRelease`. Capture the exact Git SHA, dirty/generated-file status, toolchain, evidence directory, command exit, each suite’s pass/fail/skip totals and log hashes. B1 includes the comprehensive Native suite, formatter/analyzer, Core and Wave2 contracts, Windows SQLite and Builder integration. Do not dispatch or repeat B2/B3; preserve B2 remote PASS and the reviewed owner-operated B3 PASS separately. B1 completion does not by itself complete B4 or close S020.

## Current disposition

Preparation and narrowly authorized source correction only. B4 remains PARTIAL; B1/B4 execution NOT_RUN under HOLD. B2/B3 evidence is preserved and no rerun is proposed. Changed production paths are limited to startup handling and lock composition; a focused unit test and process harness were added, all NOT_RUN. No build, test, formatter/analyzer/parser check, or workflow was run or dispatched. No acceptance claim is made. Lead review is the next step.
