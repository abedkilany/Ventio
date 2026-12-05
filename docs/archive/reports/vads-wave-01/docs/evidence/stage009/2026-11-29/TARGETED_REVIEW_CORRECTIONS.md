# S009 targeted review corrections

Review target: `cc8f84f205cff3499099d340f9da0269130fc6d5`
Branch: `codex/cloud1-s009-constraints`

## Corrections and regression coverage

- Reference resolution now requires `is_deleted = 0` in addition to the exact module, DocType, and organization/company/branch. Tests reject references to a soft-deleted target through both a parent field and a typed child row.
- Delete integrity walks `DocTypeDefinition.referencesIn` over each live record in the exact scope. That traversal includes typed child row references. A regression test verifies that deleting a target referenced from a child table fails with `REFERENCE_IN_USE`.
- The concurrent-create test uses two open SQLite handles. It captures only `ExtensionStoreException` as a domain rejection, requires the exact `UNIQUE_CONSTRAINT_VIOLATION` code, and verifies that exactly one matching row is persisted. SQLite BUSY/LOCKED at `BEGIN IMMEDIATE` is retried with bounded backoff in the existing local write transaction helper so the competing writer re-reads committed state and reaches the uniqueness check.
- Mutation-path audit: `main.dart` passes `enforceLocalIdentity: true` for standalone mode. The standalone dynamic form routes create/update through `LocalApplicationService`; record deletion routes through the same service. That service delegates to `LocalExtensionStore.createRecord`, `updateRecord`, and `deleteLocalRecord`, where S009 checks execute inside SQLite transactions. A new service-route test also asserts that duplicate creation preserves the S009 error code and does not persist a row. Host-only record writers (`markRecordPending`, `createAmendmentDraft`, `applyHostReceipt`, `applyHostFieldPermissions`, `applyHostRecord`, and `resolveConflictWithHostSnapshot`) remain unchanged; they are guarded by `_requireHostOperationsEnabled`, which rejects those operations in standalone mode.

No roadmap or progress dashboard files were changed. No Host operation or deferred Host source path was modified.

## Verification

Final commands and outcomes (all exit code 0):

- `dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_manager/parts/extension_store_constraints.part.dart packages/ventio_native_client/test/application_manager/stage009_constraints_test.dart` — 3 files, 0 changed. `review-format.txt`.
- `cd packages/ventio_native_client && flutter test --no-pub test/application_manager/stage009_constraints_test.dart --reporter expanded` — 7 passed, 0 failed, 0 skipped. `review-acceptance.txt`.
- `cd packages/ventio_native_client && flutter test --no-pub test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` — 1 passed, 0 failed, 0 skipped. `review-reference-regression.txt`.
- `cd packages/ventio_native_client && flutter test --no-pub test/application_manager/stage009_constraints_test.dart --plain-name 'conflicting updates and independent concurrent creates cannot both commit' --reporter expanded` — repeated 3 times; each run 1 passed, 0 failed, 0 skipped. `review-race-repeat.txt`.
- `cd packages/ventio_native_client && flutter analyze --no-pub` — no issues. `review-analyze.txt`.
- `git diff --check` — clean; recorded in `review-diff-check.txt`.

The focused S009 suite reports 7 passed, 0 failed, 0 skipped. The existing typed-child reference/restart regression reports 1 passed, 0 failed, 0 skipped. Flutter static analysis reports no issues. The race-only test was repeated three times; every run reported 1 passed.

The first strengthened race assertion run exposed an actual SQLite `BUSY` error at `BEGIN IMMEDIATE`; it was not counted as a uniqueness pass. The bounded retry correction was added, after which the suite and all three repeated race runs rejected the losing writer with `UNIQUE_CONSTRAINT_VIOLATION` and retained exactly one matching row.
