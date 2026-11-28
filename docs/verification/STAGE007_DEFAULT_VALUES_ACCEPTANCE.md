# Stage 007 — Default Values Acceptance

**Status:** AUTOMATICALLY VERIFIED AND PUSHED
**Roadmap:** Local capability 007, reference 8, Essential. Prerequisites S005 and S006 are automatically verified.
**Scope:** Core field metadata contract as consumed by the standalone Builder, generated record UI and authoritative local SQLite. No Host behavior or network service is added.
**Specification:** \`VENTIO_ROADMAP.md\` § Stage 007.
**Verification policy:** \`docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md\`.

## Implementation audit

- Core already parses and validates typed scalar literal defaults, and preserves explicit \`null\` when a payload contains that key.
- The local Store applies defaults during record creation and amendment; its injected clock can make contextual evaluation deterministic.
- The current Builder edits literal defaults but has no contextual-default control.
- Core does not support contextual defaults.
- The generated form currently falls back to a field default even when editing an older record whose saved payload omits that field. The edit path can then submit the displayed default and change the historical payload.
- S005 already has a bounded explicit \`setDefault\` migration operation. S007 must not implicitly backfill existing records when a default is added.

## Measurable acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| S007-AC01 | Typed literal defaults retain their JSON scalar type and are validated against the field type, bounds, precision and enum domain before a definition is saved. Invalid, non-finite, null, compound and incompatible defaults fail safely. | Core table-driven metadata tests and Builder validation tests; assert accepted type/value and exact rejection outcomes. |
| S007-AC02 | Contextual default metadata uses the bounded allowlist value \`{"context":"currentDate"}\`, accepted only for date fields. Unknown contexts, extra context keys and incompatible field types are rejected. The resulting ISO date is derived deterministically from the supplied local Store clock. | Core contract tests cover valid and malformed declarations; Store tests inject a fixed clock and assert the exact resolved date. |
| S007-AC03 | On a new record or new child row, a missing field receives its literal/contextual default. An explicit valid value takes precedence, and an explicit optional \`null\` remains present as \`null\`. Defaults are not recomputed during ordinary edits. | Core normalization cases and disposable SQLite create/update tests cover missing, valid value and explicit-null inputs, including a contextual child date. |
| S007-AC04 | Adding a default to an existing optional field does not populate historical rows on reads, restart, or unrelated edits. Backfill occurs only through an explicit migration such as the existing \`setDefault\` operation. | Save a historical row, add a defaulted optional field with a schema version change and no data step, read/reopen/edit it, and assert the key remains absent; separately verify an explicit migration fills only its declared target. |
| S007-AC05 | The Builder can author and save a literal or \`currentDate\` default, and the generated new-record form displays the value resolved from the same injected clock. Editing a historical row with a missing defaulted key shows no synthesized value and does not add the key when another field is edited. | Flutter widget tests drive the Builder and generated forms against disposable local SQLite; assert displayed values and exact saved payloads. |
| S007-AC06 | Core, Store and Builder acceptance plus affected regressions, static analysis and formatting pass without unreported skips. | Run the Core contract runner and focused Store/Builder suites, \`flutter analyze --no-pub\`, and formatter checks for changed Dart files. Comprehensive platform regression and Windows Release build are not routine for this stage. |

## Verification record

Implementation and reproducible results will be recorded here. Automated verification does not constitute owner human acceptance.

### Core verification

- Command: `dart run test/all_tests.dart` from `packages/ventio_core`
- Exit: 0; 83 passed, 0 failed, 0 skipped (the dependency-free runner reports pass/fail; no tests were skipped).
- Transcript: `docs/evidence/stage007/2026-11-28/core-contract-tests-1.log`.
- S007-AC01 and S007-AC02 passed their Core contract assertions.

### SQLite Store verification

- Command: `flutter test --no-pub test/application_manager/extension_store_test.dart` from `packages/ventio_native_client`
- Exit: 0; 51 passed, 0 failed, 0 skipped.
- Transcript: `docs/evidence/stage007/2026-11-28/store-tests-1.log`.
- S007-AC03 and S007-AC04 passed for record/child creation, explicit value/null precedence, restart persistence and historical omission after schema upgrade, reads and unrelated edits.

### Builder/form suite attempt 1

- Command: `flutter test --no-pub test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Outcome: no final result or exit code. Output stopped at the new generated-form test and remained unchanged for over 30 seconds; the idle Dart runner was terminated. This attempt is not counted as passing.
- Partial transcript: `docs/evidence/stage007/2026-11-28/builder-form-tests-1.log`.
- Recovery: isolate the new widget test with an explicit timeout and diagnose the blocking await.

### Isolated widget attempt 1

- Command: `flutter test --no-pub --timeout 30s --plain-name "Generated forms display creation defaults and preserve historical omissions" test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Exit: 1 before test execution; 0 tests executed. Flutter could not delete the locked `build/native_assets/windows/sqlite3.dll`. The lock was held by an orphan `flutter_tester.exe` left after stopping the stalled full suite.
- Console transcript: `docs/evidence/stage007/2026-11-28/form-isolated-1.log`; Flutter crash report: `docs/evidence/stage007/2026-11-28/flutter-crash-1.log` (SHA-256 `C16F53C718916AA1CD449CFC4E202CAC5423E6BC8ADDD5C2897B29BFB422C61D`).
- Recovery: orphan tester stopped; generated crash report copied into evidence and removed from the package root.

### Isolated widget attempt 2

- Command: `flutter test --no-pub --timeout 45s --plain-name "Generated forms display creation defaults and preserve historical omissions" test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Outcome: the named test began but produced no assertions for 60 seconds; it was interrupted with exit 1. No final counts exist.
- Partial transcript: `docs/evidence/stage007/2026-11-28/form-isolated-2.log`.
- Diagnosis: the first test-body operation closes and reopens the fixture Store directly in the widget test zone. Existing widget restart tests use `tester.runAsync` for this file I/O. Change the fixture boundary and rerun; root cause is not yet confirmed.

### Isolated widget attempt 3

- Command: `flutter test --no-pub --timeout 45s --plain-name "Generated forms display creation defaults and preserve historical omissions" test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Exit: 1; 0 passed, 1 failed, 0 skipped. The widget test confirmed the historical field stayed blank and absent after an unrelated edit. It then replaced a popped root `MaterialApp` with another unkeyed instance, reusing an empty Navigator history.
- Transcript: `docs/evidence/stage007/2026-11-28/form-isolated-3.log`.
- Recovery: assign a fresh `UniqueKey` to the replacement `MaterialApp` and rerun the complete test.

### Generated form verification

- Command: `flutter test --no-pub --timeout 45s --plain-name "Generated forms display creation defaults and preserve historical omissions" test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Exit: 0; 1 passed, 0 failed, 0 skipped.
- Transcript: `docs/evidence/stage007/2026-11-28/form-isolated-4.log`.
- Verified historical date input blank and key absent after unrelated edit; new form displays the injected date `2034-07-08`.

### Builder authoring verification

- Command: `flutter test --no-pub --timeout 45s --plain-name "Builder requires and saves decimal precision for new fields" test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Exit: 0; 1 passed, 0 failed, 0 skipped.
- Transcript: `docs/evidence/stage007/2026-11-28/builder-authoring-isolated-1.log`.
- Verified Builder field editor authors and saves `{"context":"currentDate"}` for a date field while preserving literal typed-default editing. S007-AC05 passes jointly with generated form verification above.

### Extension Studio component regression

- Command: `flutter test --no-pub test/application_builder/extension_studio_test.dart` from `packages/ventio_native_client`.
- Exit: 0; 44 passed, 0 failed, 0 skipped.
- Transcript: `docs/evidence/stage007/2026-11-28/builder-form-tests-2.log`.
- Includes Builder authoring, generated-form behavior and affected Stage 006 regression tests.

### Native static analysis

- Command: `flutter analyze --no-pub` from `packages/ventio_native_client`.
- Exit: 0; no analyzer issues.
- Transcript: `docs/evidence/stage007/2026-11-28/native-analyze-1.log`.

### Core static analysis

- Command: `dart analyze` from `packages/ventio_core`.
- Exit: 0; no analyzer issues.
- Transcript: `docs/evidence/stage007/2026-11-28/core-analyze-1.log`.

### Final Store integration rerun

- Command: `flutter test --no-pub test/application_manager/extension_store_test.dart` from `packages/ventio_native_client`.
- Exit: 0; 51 passed, 0 failed, 0 skipped.
- Transcript: `docs/evidence/stage007/2026-11-28/store-tests-2.log`.
- Additional assertion: extension package export preserves the typed `currentDate` metadata. Existing SQLite creation, child rows, precedence, restart, explicit migration and historical-row tests still pass.

### Final Native static analysis

- Command: `flutter analyze --no-pub` from `packages/ventio_native_client`.
- Exit: 0; no issues found after the final Store test addition.
- Transcript: `docs/evidence/stage007/2026-11-28/native-analyze-2.log`.

### Final formatter check

- Command: `dart format --output=none --set-exit-if-changed` over the eight changed Dart source/test files from the repository root.
- Exit: 0; 8 files checked, 0 changed.
- Transcript: `docs/evidence/stage007/2026-11-28/format-check-2.log`.

All S007 acceptance criteria are verified. Automated results do not constitute owner human acceptance.

### Post-normalization formatter verification

- Command: `dart format --output=none --set-exit-if-changed` over all eight changed Dart files after LF normalization.
- Exit: 0; 8 files, none changed.
- Transcript: `docs/evidence/stage007/2026-11-28/format-check-3.log`.


### Git checkpoint

- Branch: `codex/stage000-control-center`
- Local and remote Stage007 commit: `30968ce526a8715437315877654062c251dd5b33`
- Prior checkpoint/base: `dfa94e9bc477f5069857cd4a3152ef70404dfd7b`
- `origin/main` remained `10479eb7b017b91b0952b43dc7a95bd1031457ee`; no force-push or branch protection bypass.
- Remote identity transcript: `docs/evidence/stage007/2026-11-28/git-remote-checkpoint.log`.
