# Ventio final regression repair — D-DEC10-FINAL-REPAIR

## Delivery

- Repository: `abedkilany/Ventio`
- Branch: `integration/dec09-ab-repair` (no merge to `main`)
- Starting SHA: `9bd66ec5529a6f44698435bbc449fc451e72c565`
- Final implementation SHA: `a28c89e31a59ab675ad41a3c1412bccc2ef06882`
- Toolchain: Flutter 3.44.1, Dart 3.12.1
- Actual execution duration: approximately 75 minutes from the first recorded
  mission timestamp (2026-12-10 00:10:22 UTC) through report and evidence push
  at about 01:25 UTC.

The complete test inventory and outcome are below. Two authorization cases
remain blocked because their intended member permissions are not supported by
the current fail-closed permission contract. No role grants, test skips or
weaker authorization checks were introduced to force them through.

## Work distribution and deliveries

- **Manager — quality and integration:** integrated all three deliveries;
  fixed the S010/S014 Windows fixture key; formatted Native Client and Core;
  resolved analyzer findings; reviewed Host printing and draft authorization;
  recorded targeted evidence and reconciled the inventory.
- **Worker 1 — printing, reporting and export:** S069, S083, S089, S092, S093,
  Extension Studio printing and saved print formats. Worker commit
  `e99651657681481040ef97af64e8ba4ddb641366`; integrated as `2dc73c5d`.
- **Worker 2 — business rules, automation and authorization:** S070, S071,
  S072 draft safety and receipt identity. Worker commits `06a72773` and
  `c05efb1a`; integrated as `289a35ee` and `d99cf133`.
- **Worker 3 — database and Windows integration:** S022 installed identity,
  authenticated independent writers, S066 tree fixture and S010/S014 Windows
  fixture. Worker commits `3e62b80f` and `7d3a8245`; integrated as
  `feaa553b` and `36f3b0bd`.

Manager commits include `04e38c27` (formatting and analysis repairs) and
`f016597b` (correct S010/S014 record-card key). The initial Windows rerun found
the worker’s new key did not match the grid’s actual `s050-grid-open-record:`
key; the manager corrected it and the next targeted Windows run passed.

## Root causes repaired

- **CSV and atomic report publication:** Windows extended-path aliases and
  normal path strings did not compare equal after string normalization. Staging
  now captures directory identity once and verifies it with
  `FileSystemEntity.identical`, while retaining no-follow type checks, exclusive
  creation and no-replace publication.
- **Scheduled reports:** an unavailable or version-changed installed report was
  terminal even though it could become available on a later retry. These job
  failures are now retryable; schedule retention and due-time rules remain in
  force.
- **Report previews:** the fake report service did not apply its readable-field
  snapshot, so projection cases lacked the expected authorized fields. The
  fixture now implements the field authorization contract.
- **Host printing:** accepted Host records entered a cleanup-only page that
  returned before normal print actions, and the empty local projection also
  dropped Host revision metadata needed to admit printing. The cleanup page now
  offers a guarded print action, keeps route values empty, checks exact tenant,
  company and branch plus HTTPS/credentials/package identity, and renders from a
  fresh Host query.
- **Draft print metadata:** installed packages can remain in DRAFT state. The
  old gate rejected such drafts based on `isInstalled`; the authoring check now
  uses draft state and still requires identity enforcement, owner authority,
  `platform.extensions.manage`, `platform.records.read` and a stable session.
- **Installed bundle identity:** a DRAFT-state installed package was treated as
  editable local metadata. Snapshot fallback now applies only when there is no
  installed bundle or the extension is not installed.
- **SQLite writer and S066 fixtures:** independent writers used unauthenticated
  stores, and S066 mutated the database while the application connection was
  open inside fake time. Writers now authenticate the owner; the S066 fixture
  closes, mutates, reopens and authenticates in separate real-async phases.
- **S071/S070 fixtures:** tests attempted unsupported extension role grants.
  Fixtures now use supported platform permissions and owner-controlled field
  read policies; lifecycle transition authority remains denied.
- **Formatting and analysis:** corrected the Extension Studio closure type,
  applied 361 Dart-supported fixes, manually resolved remaining Native analyzer
  findings, migrated the business-rule radio selector to `RadioGroup`, and
  cleared nine Core analyzer findings. Public Core exports replace internal
  `src` imports for the analytics runtime.

## Verification results

The following are targeted passes only. Local logs are preserved in the
[`targeted-local-logs.tar.gz`](evidence/verification/2026-12-10-final-regression-repair/targeted-local-logs.tar.gz)
evidence archive.

- **Worker 1:** S069 CSV roundtrip/formula/paging; S083 PAGE01/PAGE03/PAGE08;
  S089 atomic workflow; S092 draft authorization, local-only print, revision,
  scope and session drift; S093 due boundary, pause, version change and
  retention; Extension Studio builder and exact-scope Host printing; saved
  print formats.
- **Worker 2:** S070-UI02, S071-RUNUI04, S072-DRAFT03 and S072-NATIVE-EXEC02.
- **Worker 3:** S022, independent writers and targeted S066 orphan-tree case.
- **Manager:** S071-RUNUI04 after the radio API migration and the exact-scope
  Host print case after final analyzer fixes.
- **Windows GitHub Actions:** S010/S014 authenticated numbering, all three
  S069 failures and S089 atomic publication each passed independently. The
  Windows Native Client analyzer also passed with no issues.
- **Formatting:** Native Client final check: 464 files, 0 changed. Core final
  check: 68 files, 0 changed. The Run 37 formatter artifact recorded 196
  Native plus 43 Core changes; the pinned Cloud SDK initially found 196 Native
  plus 65 Core. After resolving Core’s package configuration offline, the
  Core formatter changed 55 files and the final check was clean. This 12-file
  Core count discrepancy with Run 37 is recorded rather than hidden.
- **Analysis:** final Flutter Native Client analyzer passed with no issues on
  both Cloud Linux and Windows GitHub Actions; `dart analyze` for Core passed
  with no issues after resolving its declared dependencies offline. The Run 37
  Native analyzer artifact contained 361 issues (one compile error and 360
  diagnostics). The local post-compile scan surfaced 409 findings; 361 were
  auto-fixed and 48 remaining findings were manually resolved. Final analyzer
  outputs report zero findings.

## Remaining failures, skips and coverage limits

- **S072-NATIVE-EXEC07 remains failed/blocked.** The targeted member receipt
  isolation case reports `Expected true, Actual false`; the member is rejected
  by the owner-only declared-extension permission preflight before a receipt is
  created. Per-user receipt isolation is therefore not verified. The existing
  model does not support local role grants for declared extension permissions.
- **S075-NATIVE15 remains failed/blocked.** The targeted test stops at
  `Unknown local operation permission key` when its fixture tries to grant
  `extension.*` permissions through a role API that only accepts the documented
  platform permission keys. The transaction rollback assertion is not reached.
  Adding unsupported grants or weakening the permission boundary would violate
  the mission constraints.
- **Four Run 37 skips remain:** the Host-backed extension flow, official
  Inventory/Postgres Host integration, and two POSIX-only publication tests.
  The two POSIX cases are platform-specific; Host integrations require their
  external service setup. They were not rerun.
- Run 37 had 1,391 Native passes, 27 failures, four skips, and incomplete
  coverage on shard `native-08`. S084-DATETIME later passed in Run 38; therefore
  26 recorded Native failures remained at mission start. Run 38’s isolated
  quick batch had five failures and two passes; its S069/S089 failures are now
  covered by targeted passing runs. The incomplete shard was not rerun.
- No full regression was run. Unrelated previously passing cases were not
  rerun.

## Programmatic change statistics

Measured against the starting SHA with `git diff --numstat`:

- 267 changed Dart files across Native Client and Core.
- 30,528 insertions and 21,958 deletions, including repository-wide formatting.
- No dependency or lockfile changes were committed.

The task ran for approximately 75 minutes and stayed within the 90-minute
limit.

## Next targeted verification batch

After a supported extension-level local role permission mechanism exists, run
these separately through the Windows Cloud verification workflow on
`integration/dec09-ab-repair`:

```powershell
gh workflow run windows-cloud-verification.yml --ref integration/dec09-ab-repair `
  -f operation=single-test `
  -f test_path=test/records/stage072_native_execution_test.dart `
  -f test_name='S072-NATIVE-EXEC07 receipt identity is isolated per authenticated user'

gh workflow run windows-cloud-verification.yml --ref integration/dec09-ab-repair `
  -f operation=single-test `
  -f test_path=test/events/stage075_native_execution_safety_test.dart `
  -f test_name='S075-NATIVE15 later field denial rolls back earlier automatic effects and records a terminal delivery failure'
```

Do not run the full regression as part of that batch.
