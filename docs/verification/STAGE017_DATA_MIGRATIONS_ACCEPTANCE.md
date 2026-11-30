# Stage 017 — Data Migrations Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Versioned declarative DocType migrations in local SQLite; schema transaction/history persisted locally.  
**Acceptance source:** `VENTIO_ROADMAP.md`, Stage 017; migration operations remain the bounded Core DSL (`renameField`, scalar `setDefault`) from S016.

## Acceptance results

| ID | Assertion | Result |
|---|---|---|
| S017-AC01 | A populated schema upgrade uses a deterministic, versioned migration plan and records migration history/checksums. | PASS — each consecutive version step stores SHA-256 of canonical migration JSON, record count and application time; deterministic empty steps are recorded for safe one-version additions with no data transformation. |
| S017-AC02 | Migration data, active schema and history commit or roll back atomically. | PASS — injected SQLite failure after one row update leaves all records, schema and history unchanged; removing the injected failure allows the same plan to retry successfully. |
| S017-AC03 | Duplicate application, checksum tampering and skipped version paths are rejected or idempotently prevented. | PASS — re-saving the installed schema does not add history; altered prior checksum blocks the next schema upgrade; incomplete declared version chains are rejected. |
| S017-AC04 | Reopen, historical DB upgrade and unsupported conversions do not silently lose data. | PASS — migration history survives close/reopen; DB v20→v21 creates the history table while preserving local records, attachments, numbering and relationship data; unsupported conversions stay blocked by S016 validation. |

## Implementation

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` raises the workspace DB schema to v21 and adds `local_schema_migration_history`, keyed by module/DocType/from/to version. Each history entry stores a 64-character SHA-256 checksum over canonical migration JSON, affected record count and UTC timestamp.
- The existing deterministic migration runner now calculates per-step record counts, validates prior checksums, detects already-applied path entries and writes all history records in the same SQLite transaction as transformed values and active schema metadata.
- A safe one-version schema change with no explicit value transformation is represented in history as a deterministic empty migration; partial declared chains and multi-version skips fail closed.
- `listSchemaMigrationHistory` exposes read-only history through the authenticated local store boundary.
- `packages/ventio_native_client/test/application_manager/extension_store_test.dart` covers populated migration/reopen/checksum/replay/skip behavior and transaction interruption with retry.
- `packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart` was updated only for the directly affected DB schema gate: v21 and the migration-history table; it adds a v20→v21 fixture. This was a SQLite compatibility check only, not a rerun of S010/S014 feature suites.

## Focused verification

All final commands exited 0. The S010/S014 integration file was invoked only as an affected SQLite schema-upgrade regression; it is not a feature-suite verification.

| Command | Result |
|---|---|
| From `packages/ventio_native_client`: `flutter test test/application_manager/extension_store_test.dart --plain-name 'Migration history is checksummed, durable, and not replayed' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded` | 1 passed; rollback and retry covered |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Data migrations wait for unresolved Host commands' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded` | 5 passed: fresh, v16, two independent v17 layouts, v18; preserved historical local data |
| `flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name 'upgrades v20 to v21 without losing local data' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/stage011_child_tables_test.dart --plain-name 'v19 local child rows receive stable IDs during upgrade' --reporter expanded` | 1 passed; direct legacy-ID migration regression |
| From `packages/ventio_native_client`: `flutter analyze --no-pub` | 0 issues |
| `dart format --output=none --set-exit-if-changed` on the three changed Dart files | 3 files, 0 changed |
| `git diff --check` | clean |

The migration test command was retried while correcting a fixture that initially did not actually create a skipped declared path; final passing results above are counted once. The v20 compatibility fixture also required adjusting its expected pre-existing numbering state; final result is 1/1.

## Windows verification pending

Run on Windows x64 with Flutter 3.44.1 / Dart 3.12.1:

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/extension_store_test.dart --plain-name 'Migration history is checksummed, durable, and not replayed' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Data migrations wait for unresolved Host commands' --reporter expanded
flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded
flutter test test/application_manager/stage011_child_tables_test.dart --plain-name 'v19 local child rows receive stable IDs during upgrade' --reporter expanded
flutter analyze --no-pub
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/extension_store_test.dart packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart
git diff --check
```

GitHub Windows verification issue: [#6](https://github.com/abedkilany/Ventio/issues/6). It includes S017, final checkpoint SHA, paths, exact commands and expected outcomes. Do not interpret pending Windows execution as implementation failure.

## Limitations and later obligations

- The runner only accepts the already-approved bounded rename/default DSL; it does not execute uploaded SQL/scripts or arbitrary conversions.
- The migration-history foreign key restricts DocType deletion. S031 must explicitly handle that table with its data-protection policy; S019/S020 backup/restore and S022/S028/S029 versions/updates/rollback must preserve and validate its entries.
- Existing pre-v21 migrations cannot be retroactively assigned trustworthy checksums; history begins with migrations applied after the v21 table exists.
- No human acceptance or central stage closure is claimed.
