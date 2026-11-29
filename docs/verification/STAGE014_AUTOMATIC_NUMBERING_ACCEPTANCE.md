# Stage S014 — Automatic numbering acceptance

Baseline: `aa625d1d23036e70e1be7afaacf2a56b79eda74f` (`codex/stage000-control-center`).
Delivery branch: `codex/cloud2-s014-numbering`.

Linux automated result: **PASS** — 164 tests passed across the S014 acceptance,
Core contracts, S003/S009 regressions, record-store regression and three
Builder cases; 0 failed and 0 skipped. Both analyzers and the no-change
formatter check passed. Windows execution was not available in this Linux
environment, so Windows-specific verification remains outstanding.

Prerequisites S003 and S009 are AUTO-VERIFIED at this baseline. Their current
acceptance reports are `STAGE003_SAFE_TRANSACTIONS_ACCEPTANCE.md` and
`STAGE009_CONSTRAINTS_ACCEPTANCE.md`, with preserved SQLite transaction,
rollback, uniqueness, collision and concurrent-writer evidence.

## Stable assertions

| ID | Assertion |
|---|---|
| S014-AC01 | Prefix, numeric padding, optional date components and date formatting produce the configured display number. |
| S014-AC02 | Counter keys isolate workspace, application, DocType, series, configured record scope and reset period. |
| S014-AC03 | Concurrent allocations through independent SQLite handles never duplicate a number. |
| S014-AC04 | Counter state survives closing and reopening the on-disk SQLite database. |
| S014-AC05 | Failed record creation rolls back the allocated number and record atomically. |
| S014-AC06 | Monthly/yearly period changes start the new period correctly; explicit safe reset is available. |
| S014-AC07 | Changed/duplicate configuration is rejected after allocation, and invalid definitions are rejected. |
| S014-AC08 | Numeric exhaustion fails with a stable error and does not wrap or duplicate. |
| S014-AC09 | Record updates cannot change an assigned number; ordinary field updates preserve it. |
| S014-AC10 | Preview returns the next formatted number without advancing the persistent counter. |
| S014-AC11 | Relevant S003 transaction and S009 uniqueness regressions pass without skips. |
| S014-AC12 | The explicit `reuse_latest` gap policy reclaims only the safely deleted last allocation; `preserve` leaves gaps. |
| S014-AC13 | Yearly and monthly resets require date components that distinguish all reset periods. |
| S014-AC14 | Changing a series ID cannot bypass allocation history or silently renumber an existing DocType. |
| S014-AC15 | `reuse_latest` checks the entire configured organization/company/branch/DocType scope. |
| S014-AC16 | Schema upgrades fail atomically when existing numbered records collide. |
| S014-AC17 | Legacy `LOCAL-…` provisional values remain intact and do not consume automatic display numbers. |

## Implementation and evidence

The local SQLite counter is transactional with record creation. Its key
includes the durable workspace UUID, application ID, DocType, series ID,
configured organization/company/branch partition and reset period. Numeric
padding is bounded to 1–12 digits; the padded width is also the exhaustion
limit. Date formatting accepts `yyyy`, `yy`, `MM`, and `dd` components with
`-`, `/`, or `.` separators. Period reset is independently configurable as
never, yearly or monthly. `preserve` is the default deletion-gap policy;
`reuse_latest` reclaims only the deleted most recent value when safe. Failed
record transactions roll the allocation back under either policy. Explicit
reset is allowed only when the DocType has no records.

The Native Builder saves these settings declaratively. Standalone generated
forms preview through `LocalApplicationService` without advancing the counter
and allocate on save. Host-backed forms retain their existing `LOCAL-…`
provisional names and do not consume local sequences; Host authority remains
outside S014.

### Final assertion results

| Assertion | Result | Evidence |
|---|---|---|
| S014-AC01 | PASS | `acceptance-tests.log` |
| S014-AC02 | PASS | `acceptance-tests.log` |
| S014-AC03 | PASS — 24 concurrent creates, 24 unique values | `acceptance-tests.log` |
| S014-AC04 | PASS — on-disk close/reopen | `acceptance-tests.log` |
| S014-AC05 | PASS — failed create rolled the counter back | `acceptance-tests.log` |
| S014-AC06 | PASS — monthly/yearly period changes and safe reset | `acceptance-tests.log` |
| S014-AC07 | PASS — invalid and changed cross-period configuration rejected | `acceptance-tests.log` |
| S014-AC08 | PASS — one-digit sequence exhaustion | `acceptance-tests.log` |
| S014-AC09 | PASS — updates cannot change the assigned display number | `acceptance-tests.log` |
| S014-AC10 | PASS — repeat preview leaves the production counter unchanged | `acceptance-tests.log`, `builder-standalone-regression.log` |
| S014-AC11 | PASS — S003 5/5 and S009 7/7, no skips | `s003-transaction-regression.log`, `s009-uniqueness-regression.log` |
| S014-AC12 | PASS — preserve leaves a gap; reuse_latest reclaims the last safe value | `acceptance-tests.log` |
| S014-AC13 | PASS — reset-period date requirements reject colliding formats | `review-corrections/acceptance-final.log` |
| S014-AC14 | PASS — series ID change rejected after existing allocation | `review-corrections/acceptance-final.log` |
| S014-AC15 | PASS — organization-wide deleted-number reclamation sees the other branch | `review-corrections/acceptance-final.log` |
| S014-AC16 | PASS — imported duplicate numbers reject schema upgrade without changing stored schema or records | `review-corrections/acceptance-final.log` |
| S014-AC17 | PASS — legacy provisional number remains unchanged; next allocation is unique | `review-corrections/acceptance-final.log` |

### Independent review correction results

The post-review Linux correction run passed 16 S014 acceptance tests, S003 5/5,
S009 7/7, the affected extension store suite 52/52, three focused Builder
cases, and all 86 Core contract checks: 169 passed, 0 failed and 0 skipped.
Flutter and Dart analyzers reported no issues; the seven-file formatter check
reported no changed files; `git diff --check` was clean. Transcripts and check
output are preserved in
`docs/evidence/stage014/2026-11-29/review-corrections/`.

The reachable creation API no longer accepts an `assignAutomaticNumber`
override. Number allocation is controlled by the store's standalone local
identity mode, which the native standalone entry point already enables;
Host-backed/provisional stores retain their legacy `LOCAL-…` creation path.
Updates continue to enforce the declared read-only number field.

| Command (run in `packages/ventio_native_client`, unless stated) | Exit | Result |
|---|---:|---|
| `flutter test test/application_manager/stage014_numbering_test.dart --reporter expanded` | 0 | 16 passed, 0 failed, 0 skipped |
| `flutter test test/database/local_transaction_safety_test.dart --reporter expanded` | 0 | 5 passed, 0 failed, 0 skipped |
| `flutter test test/application_manager/stage009_constraints_test.dart --reporter expanded` | 0 | 7 passed, 0 failed, 0 skipped |
| `flutter test test/application_manager/extension_store_test.dart --reporter expanded` | 0 | 52 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Generated forms preview numbers without standalone identity enforcement' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Host-backed generated forms show provisional document names' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder saves declarative numbering settings' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter analyze --no-pub` | 0 | No issues found |
| `dart run test/all_tests.dart` (Core) | 0 | 86 passed, 0 failed |
| `dart analyze` (Core) | 0 | No issues found |
| `dart format --output=none --set-exit-if-changed` on the seven changed Dart files | 0 | 7 files, 0 changed |
| `git diff --check` | 0 | Clean |

One earlier Builder invocation still expected automatic assignment from a
store opened without standalone local identity, and failed with the expected
provisional `LOCAL-…` value. Its assertion was corrected to verify preview
without granting the store a public allocation override. Exploratory attempts
to create an authenticated local workspace inside the widget fake-async test
timed out; those transcripts are retained and excluded from passing counts.

### Exact verification commands

All Flutter commands below ran from `packages/ventio_native_client`; the Core
commands ran from `packages/ventio_core`.

| Command | Exit | Result |
|---|---:|---|
| `flutter test test/application_manager/stage014_numbering_test.dart --reporter expanded` | 0 | 11 passed, 0 failed, 0 skipped |
| `dart run test/all_tests.dart` | 0 | 86 passed, 0 failed |
| `flutter test test/database/local_transaction_safety_test.dart --reporter expanded` | 0 | 5 passed, 0 failed, 0 skipped |
| `flutter test test/application_manager/stage009_constraints_test.dart --reporter expanded` | 0 | 7 passed, 0 failed, 0 skipped |
| `flutter test test/application_manager/extension_store_test.dart --reporter expanded` | 0 | 52 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Standalone generated forms preview and assign automatic numbers' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Host-backed generated forms show provisional document names' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder saves declarative numbering settings' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `flutter analyze --no-pub` | 0 | No issues found |
| `dart analyze` | 0 | No issues found |
| Exact 11-path `dart format --output=none --set-exit-if-changed` command in `verification-summary.json` | 0 | 11 files, 0 changed |
| `git diff --check` | 0 | Clean |
| `dart pub get --offline` | 0 | Dependencies resolved |
| `flutter pub get --offline` | 0 | Dependencies resolved |

Machine-readable totals and individual command logs are in
`docs/evidence/stage014/2026-11-29/verification-summary.json` and adjacent
transcripts. Initial corrected failures are recorded in
`initial-review-failures.md`.

### Windows verification still required

Run these from PowerShell 7+ on Windows x64 with Flutter 3.44.1 and Dart 3.12.1.
First change to the repository root, then run the Flutter commands from the
Native Client directory and the Core commands from the Core directory:

```powershell
Push-Location .\packages\ventio_native_client
flutter test test\application_manager\stage014_numbering_test.dart --reporter expanded
flutter test test\database\local_transaction_safety_test.dart --reporter expanded
flutter test test\application_manager\stage009_constraints_test.dart --reporter expanded
flutter test test\application_manager\extension_store_test.dart --reporter expanded
flutter test test\application_builder\extension_studio_test.dart --plain-name 'Generated forms preview numbers without standalone identity enforcement' --reporter expanded
flutter test test\application_builder\extension_studio_test.dart --plain-name 'Host-backed generated forms show provisional document names' --reporter expanded
flutter test test\application_builder\extension_studio_test.dart --plain-name 'DocType Builder saves declarative numbering settings' --reporter expanded
flutter analyze --no-pub
Pop-Location
Push-Location .\packages\ventio_core
dart run test\all_tests.dart
dart analyze
Pop-Location
dart format --output=none --set-exit-if-changed .\packages\ventio_core\lib\src\metadata.dart .\packages\ventio_native_client\lib\src\application_builder\parts\doctype_builder.part.dart .\packages\ventio_native_client\lib\src\application_manager\local_extension_store.dart .\packages\ventio_native_client\lib\src\application_manager\parts\local_numbering.part.dart .\packages\ventio_native_client\lib\src\platform\applications\local_application_service.dart .\packages\ventio_native_client\lib\src\platform\localization\native_english_messages.dart .\packages\ventio_native_client\lib\src\application_runtime\parts\dynamic_record_pages.part.dart .\packages\ventio_native_client\test\application_manager\stage014_numbering_test.dart .\packages\ventio_native_client\test\application_manager\extension_store_test.dart .\packages\ventio_native_client\test\application_builder\extension_studio_test.dart .\packages\ventio_native_client\test\database\local_transaction_safety_test.dart
```

### Integration notes and limitations

No Windows build, Release build, Host service, PostgreSQL or synchronization
verification was run. The required Windows command set above is outstanding.
Host-backed forms deliberately continue using provisional names, because Host
number assignment is not part of S014.

S010 may touch shared `metadata.dart` validation, `local_extension_store.dart`
schema/migration and transaction paths, and `doctype_builder.part.dart`. S014
keeps the allocator isolated in `parts/local_numbering.part.dart`; shared
integration points are the schema version 17 counter table, transactional
create/delete hooks, DocType metadata contract, LocalApplicationService preview
method and the Builder/generated form surfaces. S010 must preserve the version
17 migration and call the allocator only for local automatic-number creation.
