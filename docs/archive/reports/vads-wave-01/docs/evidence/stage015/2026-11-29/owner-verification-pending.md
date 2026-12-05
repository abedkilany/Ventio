# S015 implementation handoff — owner verification pending

> Historical handoff, superseded by Local Lead integration and verification on 2026-11-29. Owner-run verification is no longer pending. See `docs/verification/STAGE015_ATTACHMENTS_ACCEPTANCE.md` and `lead-windows-acceptance-summary.json` for final results. This original record is retained to preserve the contributor's scope and initial test history.

Base: 9c72b69a749fc5ed9260b18c918bb9a6a512af1b
Dedicated branch: codex/chatgpt-s015-local-attachments
Implementation and focused test files are present on the dedicated branch. No Dart/Flutter executable was available in the contributor's runtime. No automated Dart/Flutter test, formatter, analyzer, Windows build, or git diff --check command has been executed by the contributor. Source review is not runtime evidence. All S015-AC01–AC07 remain PENDING.

## Proposed targeted owner verification

Run from a separate, disposable Git worktree at the dedicated branch's delivered commit; do not switch or clean the lead's active checkout. From packages/ventio_native_client:

```powershell
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib/src/platform/attachments test/platform/attachments
flutter test --no-pub test/platform/attachments/local_attachment_store_test.dart --reporter expanded --timeout 180s
flutter analyze --no-pub
```

From the isolated worktree root:

```powershell
git diff --check 9c72b69a749fc5ed9260b18c918bb9a6a512af1b
```

Target: 15 focused tests including three fault-injection points, all passing, no skips; clean analysis and formatter, exit 0 for each command. These are targets only, not measured results. Save actual output and exit codes. If formatting changes are required, retain and return the formatting patch for review; never silently test a different source revision. No full regression gate or Release build is requested.

## Evidence mapping (tests authored, not executed)

- AC01: on-disk upload, hash, scope and reopen.
- AC02: filenames, MIME recognition, binary executable rejection, exact quota boundaries, competing uploads.
- AC03: deny/throw policy, independent export/read permissions, cross-scope access.
- AC04: staged/published/metadata failure injection, actual SQLite INSERT abort trigger, startup crash remnants.
- AC05: missing/truncated/expanded/same-length modified file checks.
- AC06: explicit and scoped record removal, idempotent cascade, reopen.
- AC07: explicit new-file export; overwrite, storage, missing/relative and UNC paths rejected. No process or network API in the module. Caller must select an actual local destination; generic filesystem APIs do not distinguish all mapped or mounted network volumes.

## Integration and limitations

The service and default application-support factory are implemented, but the authorized path scope does not include application composition, record deletion, or UI files. The lead must wire the service into authenticated standalone record actions without trusting caller-supplied owner/record identity, and verify record-level cleanup and actual UI integration. No Host state or business schema was changed. S042 must verify real operation/record permission policy including later multiple owners; S019/S020 must include consistent metadata/byte snapshots and verification; application removal must preserve or explicitly remove data according to its policy. The file-type signature allowlist is not malware scanning, and no automatic external viewer or executable launch is provided. OS-level local account permissions remain the filesystem security boundary. File and SQLite writes are not a single OS transaction; reconciliation plus hash verification are the designed recovery controls, not a guarantee of power-loss atomicity.

GitHub branch comparison and LF/trailing-whitespace inspection were performed through repository tooling. Actual git diff --check, formatting, analyzer and test results remain owner-run obligations. Never count pending tests as successful or mark S015 AUTO-VERIFIED until integration and evidence are reviewed by the Local Lead.
