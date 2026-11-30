# Stage 002 — Local Diagnostics and Error Logs

**Roadmap stage:** S002 · reference 91 · local · prerequisite S001.
**Implementation status:** Automatically verified on 2026-11-28; all six acceptance criteria passed. This is engineering verification, not owner acceptance.
**Scope:** Native standalone workspace and application operations, local SQLite diagnostics, declarative local package operations, and the offline diagnostics view/export. Host diagnostics remain historical/distributed functionality and are not expanded here.

## Existing implementation reviewed

- `ManagementDiagnosticEvent` already validates a stable code, component, severity, UTC timestamp, correlation ID, safe explanation, and recommended action.
- `LocalDiagnosticsStore` already persists events in its own SQLite database, generates `cor_` IDs, keeps up to 500 rows, limits recent queries, removes credentials and common Windows paths, and omits protected exception fields from event JSON.
- `DiagnosticsCenterPage` already displays local events and copies a sanitized JSON snapshot without requiring Host access. Flutter render failures and several Host/pairing paths already attempt local capture.
- `LocalWorkspaceService` and `LocalApplicationService` currently pass persistence calls through without local failure capture. Local record/runtime and declarative bundle failures are commonly caught as generic UI errors. Current diagnostics tests cover event persistence, one legacy migration, redaction, protected-field omission, event categories, and a widget using an in-memory source; they do not exercise retention overflow, bounded export size, or diagnostic-storage failure during a business operation.

## Acceptance criteria

| Assertion | Measurable requirement | Verification trace |
|---|---|---|
| S002-AC01 | A captured failure is persisted and reopens with a stable error code, local component/category, severity, UTC timestamp, valid unique `cor_<32 lowercase hex>` correlation ID, safe English explanation, and a next action. | Inject one failure at each local operation boundary; close/reopen SQLite and assert every required field and correlation identity. |
| S002-AC02 | Failures from local workspace/database operations, record/runtime operations, and declarative package import/export/install are captured with distinct operation components/categories. The original operation error and stack remain observable when capture succeeds or fails. | Inject SQLite, runtime-contract, and bundle failures; assert the category/component, original exception type, and non-masking capture behavior. |
| S002-AC03 | Neither stored diagnostic exports nor diagnostics UI expose raw exception messages, stack paths/lines, SQL parameters, record values, package contents, credentials, usernames, or other fixture personal data. Only the documented allowlist is serialized; protected local context is bounded and omitted from export. | Seed each sensitive value in thrown errors, operation inputs and protected context; assert it is absent from persisted safe fields, UI, and exported JSON while the safe code/correlation remain present. |
| S002-AC04 | Event storage retains at most 500 newest entries atomically. Safe explanation/action are each limited to 1,000 UTF-8 bytes. Recent/export limits are enforced, and JSON export never exceeds 1 MiB. A failed retention write leaves the prior event set intact. | Write past the retention threshold, test exact oldest/newest IDs and input boundaries, request out-of-range limits, check encoded byte length, and inject a pruning failure. |
| S002-AC05 | The native diagnostics center displays a persisted SQLite event through its local `DiagnosticEventSource` contract and copies a bounded sanitized export with no Host client, credentials, or network dependency. | Persist/read the event using a temporary SQLite store outside Flutter fake-async, render that exact event through the local source contract, verify severity/time/code/correlation/action, exercise refresh and export, and assert the local-only envelope. |
| S002-AC06 | Diagnostic storage failure does not hide or replace a failed business operation, commit partial records, or change a successful/failed business result. Reopening the business database confirms its transactional outcome. | Force an SQLite operation failure and separately force the diagnostic store to reject writes; assert the original failure survives, no partial record exists after reopen, and a subsequent valid operation still works. |

## Baseline and implementation targets

- Existing baseline regression evidence: `docs/evidence/stage001/2026-11-28/run-20261128T173524782Z/summary.json` (complete Native Client suite, including the current local diagnostics tests).
- Primary code: `packages/ventio_native_client/lib/src/diagnostics/local_diagnostics.dart`, `packages/ventio_native_client/lib/src/administration/diagnostics_center_page.dart`, `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_service.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, and the standalone app/service wiring in `packages/ventio_native_client/lib/main.dart`.
- Focused tests: `packages/ventio_native_client/test/diagnostics/local_diagnostics_test.dart` plus new local service/diagnostic integration tests using disposable SQLite stores.
- Do not add raw exception text, user-entered values, record payloads, package JSON, paths, or network behavior to the diagnostic contract. Preserve all Host and PostgreSQL implementation boundaries.

## Verification record

- `dart format --output=none --set-exit-if-changed` over four changed Dart files: exit 0, zero formatting changes after the initial analyzer findings were corrected.
- `flutter analyze --no-pub` in `packages/ventio_native_client`: exit 0, no issues. Captured at `docs/evidence/stage002/2026-11-28/flutter-analyze-rerun.log`.
- These checks are static/format gates only; all six S002 acceptance criteria remain pending focused runtime tests.

- First focused test attempt: interrupted with exit 1 after no progress at the platform Clipboard export. The output showed 9 passing and 3 failing assertions. Investigation identified test fixture defects (exception expectation mismatch, SQLite single-instance handles closed by trigger setup, and an unmocked Clipboard call); this attempt does not satisfy any acceptance criterion. Log: `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests.log`.

- Test-fixture corrections before rerun: use `singleInstance: false` for independent SQLite trigger handles to avoid closing the store under test; expect the observed `StateError` for a missing active DocType; inject an export handler in the offline widget test so it verifies exported JSON without invoking native clipboard services.

- Second focused attempt: interrupted (exit 1) at the SQLite-backed widget test after 12 passes and one remaining assertion failure. The assertion still expected protected failure type `ExtensionStoreException` while the observed runtime exception is `StateError`. The prior closed-database errors did not recur. The UI wait is being isolated; no acceptance criterion is passed by this partial run. Log: `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests-rerun.log`.

- Widget isolation: `pumpWidget` did not return when a real sqflite FFI query was launched from page `initState` within Flutter fake-async. The revised widget test first verifies the persisted event through the real temporary SQLite store, then renders and exports that exact event through the page's `DiagnosticEventSource` contract. This keeps persistence and UI/export assertions real while avoiding native FFI I/O from the fake frame scheduler. Isolated diagnostic log: `docs/evidence/stage002/2026-11-28/sqlite-diagnostics-widget-isolation.log`.

- A follow-up isolated run showed the FFI call must execute outside Flutter's fake-async zone even when performed before the first widget frame. The fixture now wraps temporary SQLite record/read work in `tester.runAsync` before rendering the persisted event. This hypothesis is pending rerun evidence.

- Isolated SQLite-event widget run passed 1/1, exit 0: `docs/evidence/stage002/2026-11-28/sqlite-diagnostics-widget-test-runasync.log`. It persisted/read the event from disposable SQLite under `tester.runAsync`, then rendered/exported that persisted event through the local `DiagnosticEventSource` contract. Follow-up assertions for severity, timestamp, refresh calls, and export envelope were added after this run and are awaiting rerun.

- Expanded offline widget verification passed 1/1, exit 0: `docs/evidence/stage002/2026-11-28/sqlite-diagnostics-widget-test-expanded.log`. The test writes and reads a real disposable SQLite event under `tester.runAsync`, then supplies that exact persisted event through the diagnostics page source contract. It verifies code, severity, timestamp, safe explanation, correlation, action, local refresh, offline envelope, and export size. This boundary avoids launching native SQLite FFI work inside Flutter fake-async; separate direct store tests cover persistence, reopen, export bounds, and retention.

- Complete focused diagnostics test pair passed 14/14, 0 skipped, exit 0: `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests-final.log`. Coverage review found the workspace service boundary lacked an injected failure assertion, so AC02 remains pending that addition and rerun.

- Focused pair after workspace-boundary additions passed 15/15, 0 failed/skipped: `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests-workspace.log`. Verified criteria so far: AC01, AC03, AC04, AC05, AC06. AC02 remains pending explicit observable-stack assertion; full regression and analyzer rerun remain pending.

- Added explicit caller-visible error-stack assertions for the injected application write failure under both successful diagnostic persistence and diagnostic-store failure. Each assertion checks the original `LocalExtensionStore.createExtension` frame alongside the exception type. These assertions await focused-suite rerun.

- Focused pair with original-stack assertions passed 15/15, 0 failed/skipped: `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests-stack.log`. AC02 passes: injected workspace/application/runtime/package failures produce operation-specific events; tests capture the original exception and assert the `LocalExtensionStore.createExtension` stack frame remains caller-visible with both a working and an unavailable diagnostic store. All six S002 criteria have focused passing evidence. Static analysis and full local regression remain pending before stage verification.

## Final verification

- Focused diagnostics and operation tests: 15 passed, 0 failed, 0 skipped; `docs/evidence/stage002/2026-11-28/focused-diagnostics-tests-stack.log`.
- Final `flutter analyze --no-pub`: exit 0, no issues; `docs/evidence/stage002/2026-11-28/flutter-analyze-final.log`.
- Full local Windows regression executed after S002 changes: `PASS_WITH_ALLOWED_SKIPS`, exit 0, 446 passed, 0 failed, 2 explicit out-of-scope skips; Release build passed and all 8 required payload entries were present and nonempty. Temporary test data was removed. Summary: `docs/evidence/stage001/2026-11-28/run-20261128T181646195Z/summary.json`.
- The two allowed skips are the real Windows Host process integration and explicitly enabled disposable loopback PostgreSQL integration; neither is included in passes. Host/PostgreSQL remain outside this standalone mission.
- Owner human acceptance and usability evaluation have not been performed.
- The diagnostics widget test reads a temporary SQLite event with `tester.runAsync`, then exercises display/refresh/export against the exact persisted event through the page's local event-source contract; direct SQLite reopen, export bounds and retention are tested separately.
