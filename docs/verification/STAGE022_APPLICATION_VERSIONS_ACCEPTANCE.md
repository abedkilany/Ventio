# Stage 022 — Application Versions Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Roadmap contract:** S022, reference 81, Essential / Local; prerequisite S021.  
**Stage checkpoint:** `311337952850d22f2601904923db943f8e9802ae`.  
**Focused evidence:** `docs/evidence/stage022/2026-11-29/`.

## Stable assertions

- `S022-AC01`: accepted semantic versions use Ventio's strict `major.minor.patch` contract; invalid versions cannot be created or released; numeric version ordering is deterministic.
- `S022-AC02`: release ID is stable for `(moduleId, version)`; identical canonical bundle metadata yields the same SHA-256 digest independent of map key order.
- `S022-AC03`: releasing a draft persists an immutable, validated declarative bundle snapshot; attempting to alter an existing release through store APIs is rejected, and SQLite update protection blocks direct row replacement.
- `S022-AC04`: editing a draft after release leaves the prior snapshot and digest unchanged; the changed content requires a higher version to create a new release.
- `S022-AC05`: release history and snapshots survive close/reopen; list order is semantic rather than lexical.
- `S022-AC06`: corruption of persisted snapshot content is detected when read; the store fails closed instead of returning an unverified release.
- `S022-AC07`: SQLite v21 data upgrades to v22 without loss and creates an empty version-history table for historical databases.

## Baseline audit

Existing support validates stable `major.minor.patch` values, compares versions numerically, keeps editable extension rows separate from `installed_bundle_json`, and rejects same-version content changes during bundle installation. It does not retain local released history, a digest identity, a draft-release operation, or append-only protection. Implementation will preserve installed package behavior and add a separate local release history.

## Verification results

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage022_application_versions_test.dart --reporter expanded` | 0 | 5 passed, 0 failed, 0 skipped; real SQLite storage, triggers, corruption, reopen and v21→v22 upgrade. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; native Extension Studio release confirmation and draft/release labels. |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name 'fresh local store creates the combined v22 schema' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; only the fresh schema assertion was selected, not S010/S014 feature acceptance. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed <seven changed Dart paths>` | 0 | 7 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Total distinct focused tests:** 7 passed, 0 failed, 0 skipped. Exact outputs are in `docs/evidence/stage022/2026-11-29/`.

The first schema fixture attempt reused the fresh v22 database from test setup, so it did not create a v21 fixture and failed its row-preservation assertion. The test now uses a separate disposable v21 database. The first UI harness used the isolate-backed FFI factory, which locked while the widget pumped; using `databaseFactoryFfiNoIsolate` resolved it. The first analyzer pass identified one async-context guard and two test imports; both were corrected. Failure summaries and final commands are preserved in the evidence report. No S010/S014 feature tests were run; the only test in their combined fixture file was explicitly filtered to fresh v22 schema creation.

## Windows verification

`S022-WINDOWS_VERIFICATION_PENDING`: run on Windows x64 with Flutter 3.44.1 stable and Dart 3.12.1. Commands:

- `flutter test test/application_manager/stage022_application_versions_test.dart --reporter expanded`
- `flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded`
- `flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name "fresh local store creates the combined v22 schema" --reporter expanded`

Expected: 5 + 1 + 1 tests pass with no skips, including SQLite v21→v22 upgrade, release write protection/digest integrity and Extension Studio confirmation.

Windows request: [issue #8](https://github.com/abedkilany/Ventio/issues/8). The issue includes the checkpoint SHA, exact commands, prerequisites, source/test paths and expected assertions.

## Later obligations

- S019/S020 must back up, verify and restore version snapshots and immutable digests.
- S028/S029 must preserve release identity when applying updates or rolling them back.
- The version table cascades when its owning extension is removed; S030/S031 must explicitly preflight/protect/export this history before removal.
- S032/S033/S035/S036 must retain manifest entry points and deterministic snapshot identity when importing, inheriting, templating or cloning applications.
