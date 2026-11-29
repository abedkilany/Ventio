# Integrated Windows acceptance command matrix

Status: execution partial; all listed obligations remain unverified unless a passing command and evidence are explicitly recorded. Source revisions: central `fbd5ebe2115fc1f709956a849321fe062f0fa019`, cloud `e201d7c44af6861e0c7d93dbe652f8e317fbadc5`; WIP integration merge commit `a317aba2e2e12dc5b08fbda0e8b32e9325c4345d`. The comprehensive gate failed before Windows integration/build, and later source edits are not covered by it. GitHub issues #2–#23 were fetched directly on 2026-11-29. Detailed criterion IDs and fixture/assertion semantics remain authoritative in each `docs/verification/STAGE*_ACCEPTANCE.md` report and its issue.

## Deduplicated command inventory

Repeated identical command lines are listed once here and mapped back to their stage. Keep command ordering and working-directory prerequisites from each issue section below.

- `Push-Location packages/ventio_native_client` — S011, S012, S013, S016, S017
- `flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded` — S011, S013
- `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Typed child grid edits rows and queues the parent atomically' --reporter expanded` — S011
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` — S011, S013
- `flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded` — S011, S017
- `flutter analyze --no-pub` — S011, S012, S013, S016, S017, S024, S025, S026, S027, S019, S020
- `Pop-Location` — S011, S012, S013, S016, S017
- `Push-Location packages/ventio_core` — S011, S012
- `dart test/all_tests.dart` — S011, S012
- `dart analyze` — S011, S012
- `dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart` — S011
- `git diff --check` — S011, S012, S013, S016, S017
- `flutter test test/application_manager/stage012_hierarchy_test.dart --reporter expanded` — S012
- `dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_core/test/all_tests.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/stage012_hierarchy_test.dart` — S012
- `flutter test test/application_manager/stage013_calculations_test.dart --reporter expanded` — S013
- `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a typed child DocType' --reporter expanded` — S013
- `dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/stage013_calculations_test.dart` — S013
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema preview reports record impact and blockers before applying' --reporter expanded` — S016
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded` — S016, S017
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Reference target change is previewed and rejected without data loss' --reporter expanded` — S016
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded` — S016, S017
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded` — S016, S017
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Numeric validation and schema upgrades preserve saved records' --reporter expanded` — S016
- `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a validated migration step' --reporter expanded` — S016
- `dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/extension_store_test.dart` — S016
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Migration history is checksummed, durable, and not replayed' --reporter expanded` — S017
- `flutter test test/application_manager/extension_store_test.dart --plain-name 'Data migrations wait for unresolved Host commands' --reporter expanded` — S017
- `flutter test test/application_manager/stage011_child_tables_test.dart --plain-name 'v19 local child rows receive stable IDs during upgrade' --reporter expanded` — S017
- `dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/extension_store_test.dart packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart` — S017
- `flutter test test/application_manager/stage021_application_creation_test.dart --reporter expanded` — S021
- `flutter test test/platform/standalone_foundation_test.dart --plain-name "cold app creates a local owner without Host or network" --reporter expanded` — S021
- `flutter test test/application_manager/stage022_application_versions_test.dart --reporter expanded` — S022
- `flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded` — S022, S023
- `flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name "fresh local store creates the combined v22 schema" --reporter expanded` — S022
- `flutter test test/application_manager/stage023_extension_dependencies_test.dart --reporter expanded` — S023
- `flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` — S023, S024, S025
- `flutter test test/application_manager/extension_store_test.dart --plain-name "Dependencies enforce install order and compatible versions" --reporter expanded` — S023
- `flutter test test/application_manager/extension_store_test.dart --plain-name "Dependency cycles and missing versions are rejected" --reporter expanded` — S023
- `flutter test test/application_manager/stage024_version_compatibility_test.dart --reporter expanded` — S024
- `dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/studio_shell.part.dart lib/src/platform/localization/native_english_messages.dart test/application_manager/stage024_version_compatibility_test.dart test/application_builder/stage023_dependency_package_preview_test.dart` — S024
- `flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded` — S025
- `flutter test test/application_builder/stage025_application_installation_ui_test.dart --reporter expanded` — S025
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage025_application_installation_test.dart test/application_builder/stage025_application_installation_ui_test.dart` — S025
- `flutter test test/application_builder/stage026_application_preview_test.dart --reporter expanded` — S026
- `dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/doctype_builder.part.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart lib/src/platform/localization/native_english_messages.dart test/application_builder/stage026_application_preview_test.dart` — S026
- `flutter test test/platform/workspaces/stage027_sandbox_test.dart --reporter expanded` — S027
- `dart format --output=none --set-exit-if-changed lib/src/platform/workspaces/local_sandbox_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart lib/src/application_builder/parts/local_sandbox.part.dart test/platform/workspaces/stage027_sandbox_test.dart` — S027
- `flutter test test/application_manager/stage028_application_updates_test.dart --reporter expanded` — S028
- `flutter test test/application_manager/stage029_update_rollback_test.dart --reporter expanded` — S029
- `flutter test test/application_manager/stage030_removal_data_protection_test.dart --reporter expanded` — S030
- `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` — S030, S020, S031, S033
- `flutter test test/platform/backup/local_workspace_backup_service_test.dart --reporter expanded` — S019
- `flutter test test/platform/attachments/local_attachment_store_test.dart --reporter expanded` — S019
- `flutter test test/platform/attachments/local_record_attachment_service_test.dart --reporter expanded` — S019
- `dart format --output=none --set-exit-if-changed lib/src/platform/attachments/local_attachment_store.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/backup/local_workspace_backup_service.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_backup_service_test.dart` — S019
- `dart format --output=none --set-exit-if-changed lib/main.dart lib/src/platform/backup/local_workspace_restore_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/workspaces/local_workspace_service.dart lib/src/platform/onboarding/local_workspace_gate_page.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_restore_service_test.dart` — S020
- `flutter test test/application_manager/stage031_application_removal_test.dart --reporter expanded` — S031, S033
- `flutter test test/application_builder/extension_studio_test.dart --plain-name "Removal is blocked by unresolved extension commands" --reporter expanded` — S031, S033
- `flutter test test/application_manager/stage022_application_versions_test.dart --plain-name "schema v21 upgrades to current schema without data loss" --reporter expanded` — S031, S033
- `flutter test test/application_manager/stage032_customization_package_test.dart --reporter expanded` — S032, S033
- `flutter analyze` — S032, S033, S035, S036
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_customization_package.dart lib/src/platform/applications/local_application_service.dart test/application_manager/stage032_customization_package_test.dart` — S032
- `flutter test test/application_manager/stage033_customization_inheritance_test.dart --reporter expanded` — S033
- `flutter test test/application_manager/stage035_application_templates_test.dart --reporter expanded` — S035
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_templates.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage035_application_templates_test.dart` — S035
- `flutter test test/application_manager/stage036_application_cloning_test.dart --reporter expanded` — S036
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_cloning.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/ventio_native_client.dart test/application_manager/stage036_application_cloning_test.dart` — S036

## Per-issue command and assertion sources

### S011 — Issue [#2: Windows verification pending for S011 child tables](https://github.com/abedkilany/Ventio/issues/2)

Acceptance report: `docs/verification/S011_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'Typed child grid edits rows and queues the parent atomically' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded
flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded
flutter analyze --no-pub
Pop-Location
Push-Location packages/ventio_core
dart test/all_tests.dart
dart analyze
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart
git diff --check
```

### S012 — Issue [#3: S012 Windows verification — bounded hierarchy operations](https://github.com/abedkilany/Ventio/issues/3)

Acceptance report: `docs/verification/S012_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage012_hierarchy_test.dart --reporter expanded
flutter analyze --no-pub
Pop-Location
Push-Location packages/ventio_core
dart test/all_tests.dart
dart analyze
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_core/test/all_tests.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/stage012_hierarchy_test.dart
git diff --check
```

### S013 — Issue [#4: S013 Windows verification — calculations and child identity](https://github.com/abedkilany/Ventio/issues/4)

Acceptance report: `docs/verification/S013_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage013_calculations_test.dart --reporter expanded
flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a typed child DocType' --reporter expanded
flutter analyze --no-pub
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/stage013_calculations_test.dart
git diff --check
```

### S016 — Issue [#5: S016 Windows verification — schema change preview and rollback](https://github.com/abedkilany/Ventio/issues/5)

Acceptance report: `docs/verification/S016_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema preview reports record impact and blockers before applying' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Reference target change is previewed and rejected without data loss' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Numeric validation and schema upgrades preserve saved records' --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a validated migration step' --reporter expanded
flutter analyze --no-pub
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/extension_store_test.dart
git diff --check
```

### S017 — Issue [#6: S017 Windows verification — transactional migration history](https://github.com/abedkilany/Ventio/issues/6)

Acceptance report: `docs/verification/S017_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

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

### S021 — Issue [#7: S021 Windows verification pending: application creation](https://github.com/abedkilany/Ventio/issues/7)

Acceptance report: `docs/verification/S021_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage021_application_creation_test.dart --reporter expanded
flutter test test/platform/standalone_foundation_test.dart --plain-name "cold app creates a local owner without Host or network" --reporter expanded
```

### S022 — Issue [#8: S022 Windows verification pending: immutable app versions](https://github.com/abedkilany/Ventio/issues/8)

Acceptance report: `docs/verification/S022_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage022_application_versions_test.dart --reporter expanded
flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded
flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name "fresh local store creates the combined v22 schema" --reporter expanded
```

### S023 — Issue [#9: S023 Windows verification pending: extension dependency preview](https://github.com/abedkilany/Ventio/issues/9)

Acceptance report: `docs/verification/S023_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage023_extension_dependencies_test.dart --reporter expanded
flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name "Dependencies enforce install order and compatible versions" --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name "Dependency cycles and missing versions are rejected" --reporter expanded
flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded
```

### S024 — Issue [#10: S024 Windows verification pending: version compatibility](https://github.com/abedkilany/Ventio/issues/10)

Acceptance report: `docs/verification/S024_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage024_version_compatibility_test.dart --reporter expanded
flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/studio_shell.part.dart lib/src/platform/localization/native_english_messages.dart test/application_manager/stage024_version_compatibility_test.dart test/application_builder/stage023_dependency_package_preview_test.dart
```

### S025 — Issue [#11: S025 Windows verification pending: local application installation](https://github.com/abedkilany/Ventio/issues/11)

Acceptance report: `docs/verification/S025_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded
flutter test test/application_builder/stage025_application_installation_ui_test.dart --reporter expanded
flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage025_application_installation_test.dart test/application_builder/stage025_application_installation_ui_test.dart
```

### S019 — Issue [#12: S019 Windows verification — local workspace backup](https://github.com/abedkilany/Ventio/issues/12)

Acceptance report: `docs/verification/S019_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/platform/backup/local_workspace_backup_service_test.dart --reporter expanded`
- `flutter test test/platform/attachments/local_attachment_store_test.dart --reporter expanded`
- `flutter test test/platform/attachments/local_record_attachment_service_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `dart format --output=none --set-exit-if-changed lib/src/platform/attachments/local_attachment_store.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/backup/local_workspace_backup_service.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_backup_service_test.dart`

### S020 — Issue [#13: S020 Windows verification — local workspace restore](https://github.com/abedkilany/Ventio/issues/13)

Acceptance report: `docs/verification/S020_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `dart format --output=none --set-exit-if-changed lib/main.dart lib/src/platform/backup/local_workspace_restore_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/workspaces/local_workspace_service.dart lib/src/platform/onboarding/local_workspace_gate_page.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_restore_service_test.dart`

### S026 — Issue [#14: S026 Windows verification — isolated application preview](https://github.com/abedkilany/Ventio/issues/14)

Acceptance report: `docs/verification/S026_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_builder/stage026_application_preview_test.dart --reporter expanded
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/doctype_builder.part.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart lib/src/platform/localization/native_english_messages.dart test/application_builder/stage026_application_preview_test.dart
```

### S027 — Issue [#15: S027 Windows verification — isolated sandbox workspace](https://github.com/abedkilany/Ventio/issues/15)

Acceptance report: `docs/verification/S027_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/platform/workspaces/stage027_sandbox_test.dart --reporter expanded
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib/src/platform/workspaces/local_sandbox_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart lib/src/application_builder/parts/local_sandbox.part.dart test/platform/workspaces/stage027_sandbox_test.dart
```

### S028 — Issue [#16: S028 Windows verification — application updates](https://github.com/abedkilany/Ventio/issues/16)

Acceptance report: `docs/verification/S028_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage028_application_updates_test.dart --reporter expanded
```

### S029 — Issue [#17: S029 Windows verification — safe application rollback](https://github.com/abedkilany/Ventio/issues/17)

Acceptance report: `docs/verification/S029_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage029_update_rollback_test.dart --reporter expanded
```

### S030 — Issue [#18: S030 Windows verification — data protection on removal](https://github.com/abedkilany/Ventio/issues/18)

Acceptance report: `docs/verification/S030_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

```powershell
flutter test test/application_manager/stage030_removal_data_protection_test.dart --reporter expanded
flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded
```

### S031 — Issue [#19: S031 Windows verification: safe application uninstall](https://github.com/abedkilany/Ventio/issues/19)

Acceptance report: `docs/verification/S031_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/application_manager/stage031_application_removal_test.dart --reporter expanded`
- `flutter test test/application_builder/extension_studio_test.dart --plain-name "Removal is blocked by unresolved extension commands" --reporter expanded`
- `flutter test test/application_manager/stage022_application_versions_test.dart --plain-name "schema v21 upgrades to current schema without data loss" --reporter expanded`
- `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded`

### S032 — Issue [#20: S032 Windows verification: customization import/export](https://github.com/abedkilany/Ventio/issues/20)

Acceptance report: `docs/verification/S032_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/application_manager/stage032_customization_package_test.dart --reporter expanded`
- `flutter analyze`
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_customization_package.dart lib/src/platform/applications/local_application_service.dart test/application_manager/stage032_customization_package_test.dart`

### S033 — Issue [#21: S033 Windows verification: application overlays and inheritance](https://github.com/abedkilany/Ventio/issues/21)

Acceptance report: `docs/verification/S033_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/application_manager/stage033_customization_inheritance_test.dart --reporter expanded`
- `flutter test test/application_manager/stage032_customization_package_test.dart --reporter expanded`
- `flutter test test/application_manager/stage031_application_removal_test.dart --reporter expanded`
- `flutter test test/application_manager/stage022_application_versions_test.dart --plain-name "schema v21 upgrades to current schema without data loss" --reporter expanded`
- `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded`
- `flutter test test/application_builder/extension_studio_test.dart --plain-name "Removal is blocked by unresolved extension commands" --reporter expanded`
- `flutter analyze`

### S035 — Issue [#22: S035 Windows verification: application templates](https://github.com/abedkilany/Ventio/issues/22)

Acceptance report: `docs/verification/S035_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/application_manager/stage035_application_templates_test.dart --reporter expanded`
- `flutter analyze`
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_templates.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage035_application_templates_test.dart`

### S036 — Issue [#23: S036 Windows verification: safe application cloning](https://github.com/abedkilany/Ventio/issues/23)

Acceptance report: `docs/verification/S036_*ACCEPTANCE.md`. The report is the authority for stable AC IDs, expected outcomes, boundaries and data isolation.

- `flutter test test/application_manager/stage036_application_cloning_test.dart --reporter expanded`
- `flutter analyze`
- `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_cloning.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/ventio_native_client.dart test/application_manager/stage036_application_cloning_test.dart`

## Coverage and deduplication rules

- All issue command blocks are retained above; common analyzer, formatter and regression commands are shared rather than repeated when inputs and source revision are identical.
- The comprehensive Windows gate command is `pwsh -NoLogo -NoProfile -File .\\tools\\verification\\Invoke-LocalWindowsVerification.ps1`. Inspect coverage against this matrix before the final run; overlapping checks on the same revision are not run twice.
- Tests for S021, S022, S024 and S032 are still mandatory despite preliminary satisfactory source review.
- S034 and all later stages are excluded. S000 is separate. No issue is closed by this matrix.
- Final verification must include relevant persistence/reopen, migration, recovery, backup/restore, dependency, data-protection, isolated offline startup, analyzer, formatter, comprehensive SQLite/Core/Flutter tests, and the Windows Release build.

## Current unfinished cloud handoff snapshot (2026-11-30 Asia/Beirut)

This snapshot describes the committed WIP integration candidate. It is intentionally **not verified**.

- Worktree: `C:\Users\User\Desktop\Ventio-Integration-S036`
- Branch: `codex/integration-cloud-s036`
- WIP merge commit: `a317aba2e2e12dc5b08fbda0e8b32e9325c4345d`
- The handoff documentation checkpoint `117300ddd330e2a88c6d3a1a444c8eb2d47f35a9` was pushed normally and matched `git ls-remote` at first verification. A docs-only status correction is being added and pushed as a descendant.
- First parent / central: `fbd5ebe2115fc1f709956a849321fe062f0fa019`
- Second parent / cloud: `e201d7c44af6861e0c7d93dbe652f8e317fbadc5`
- Merge base: `4c27b9be664f1c7d585896af2c3a0413e04ad1db`
- The cloud delivery and correction/evidence state are committed together. The merge is complete; no `MERGE_HEAD` remains. A later documentation-only handoff checkpoint records final status.
- The original checkout `C:\Users\User\Desktop\Ventio` was not modified by this handoff.
- `Progress.html` and `tools/progress/progress-data.json` remain project-lead-owned and were not changed here.

### Latest test evidence and failures

Comprehensive command (run before the final S023 preview correction):

`pwsh -NoLogo -NoProfile -File .\tools\verification\Invoke-LocalWindowsVerification.ps1`

- Run ID `20261129T212755980Z`; exit 1; aggregate 606 passed, 27 failed, 2 allowed out-of-scope skips. Native Flutter subset: 488 passed, 27 failed, 2 skipped of 517.
- Native format/analyze and Core suites passed (87 Core + 31 declarative contract tests).
- Windows SQLite integration, Builder integration, Release build and payload checks: **NOT RUN**, because the native suite failed first.
- Full machine-readable per-test record: `docs/evidence/stage001/2026-11-29/run-20261129T212755980Z/summary.json`; transcript: `.../native-tests.log`.

Failed tests in that gate:

- `Builder exports, reviews and installs a declarative package locally` — test discovery did not record a path.
- `package review shows actionable missing dependency without network` — test discovery did not record a path; later focused correction passes.
- `package review shows platform requirement and blocks incompatible install` — test discovery did not record a path; later focused correction passes.
- `fresh local store creates the combined v22 schema` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `upgrades v16 to v22 without losing local data` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `upgrades independent S010 v17 to v22 without losing local data` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `upgrades independent S014 v17 to v22 without losing local data` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `upgrades S010-only v18 to v22 without losing local data` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `upgrades v20 to v22 without losing local data` — `test/application_manager/s010_s014_schema_migration_test.dart`
- `Version-four record data survives the conflict snapshot migration` — `test/application_manager/extension_store_test.dart`
- `version sixteen database upgrade creates relationship storage` — `test/application_manager/stage010_relationships_test.dart`
- `version seventeen links migrate with source DocType identity` — `test/application_manager/stage010_relationships_test.dart`
- `Custom fields persist in an owner-bound overlay without rewriting base metadata` — `test/application_manager/extension_store_test.dart`
- `Builder adds and reorders optional custom fields used by generated records` — test discovery did not record a path.
- `Version-fifteen local stores gain the empty custom-field overlay column` — `test/application_manager/extension_store_test.dart`
- `Dynamic records read from Host and stay branch scoped` — test discovery did not record a path; still fails in latest focused run.
- `Offline record saves enqueue a durable Host command` — test discovery did not record a path; still fails in latest focused run.
- `The full builder setup flow fits a phone-sized viewport` — test discovery did not record a path; still fails in latest focused run.
- `canonical release digest is stable and release rows are immutable` — `test/application_manager/stage022_application_versions_test.dart`
- `Standalone Extension Builder creates and runs local data with networking disabled` — test discovery did not record a path; still fails in latest focused run.
- `local connection applies durable SQLite configuration and foreign keys` — `test/database/local_transaction_safety_test.dart`
- `W2-S023 [C08,F05,B09] additive v12 upgrade preserves metadata and projected tampering fails closed` — `test/database/wave2_workspace_store_test.dart`
- `Version 13 migration preserves existing Host profile` — `test/host/host_setup_migration_test.dart`
- `cold app creates a local owner without Host or network` — test discovery did not record a path.
- `v14 migration preserves Host-pending data and never opens its queue` — `test/platform/standalone_foundation_test.dart`
- `SQLite transaction rolls back record and schema changes on failure` — `test/platform/standalone_foundation_test.dart`
- `standalone workspace retries attachment cleanup after startup` — test discovery did not record a path.
Latest focused follow-up command:

`flutter test --no-pub test/application_builder/stage023_dependency_package_preview_test.dart test/application_builder/extension_studio_test.dart --reporter expanded`

- Exit 1; 42 passed, 5 failed, 0 skipped. Transcript: `docs/evidence/integration-mission/2026-11-29/focused-post-gate-regressions.log`.
- Both S023 package preview tests pass after the platform-preview correction made after the comprehensive gate. This later source change was not covered by the comprehensive run.
- At the 2026-11-30 Linux full Studio rerun, export/review/install and branch-scoped Host records passed; three failures remain: `Offline record saves enqueue a durable Host command` (Open records control is absent), `The full builder setup flow fits a phone-sized viewport` (RenderFlex overflow by 98 px at 360 px width), and `Standalone Extension Builder creates and runs local data with networking disabled` (record deletion does not remove the persisted row). Transcript: `docs/evidence/integration-mission/2026-11-30/linux-studio-regression.log`.
- A preceding fixture-focused run recorded 156 passed, 9 failed, 0 skipped in `docs/evidence/integration-mission/2026-11-29/windows-gate-fixture-regressions-final.log`. It is superseded by subsequent test fixture edits and must not be treated as the latest status.

### Known unresolved defects and acceptance obligations

- **S030:** persistence-level `LocalExtensionStore.purgeExtensionRecords` can still be called using confirmation and record count alone, bypassing the service-created and verified archive. Design/enforce a verifiable archive receipt at the persistence boundary; cover record content integrity, attachments and dependencies before destructive deletion. The exact source review is recorded in the correction ledger. Do not close S030.
- **S027:** filesystem/reset/failed-start tests exist, but the acceptance report documents that the nested Studio UI harness was removed after a `pumpAndSettle` timeout. A meaningful UI isolation assertion and Windows exclusive-file-lock evidence remain outstanding. Do not weaken the assertion.
- **S021/S022/S024/S032:** verification-only; preserve source unless a concrete mandatory acceptance failure is demonstrated. Their integrated Windows acceptance is still outstanding.
- **S011/S012/S013/S016/S017/S019/S020/S023/S025/S026/S028/S029/S031/S033/S035/S036:** focused results exist in the stage evidence directories and/or mission logs; they are not final integrated engineering verification. Review each acceptance report and ledger row; no stage is closed.
- **Cross-capability:** the final Windows gate, Windows SQLite and Builder integrations, Release build/payload inspection, isolated offline startup, and required persistence/migration/recovery/data-protection obligations remain pending.

### Resume instructions for cloud worker

1. Start in this worktree and branch. Check `git status` and `HEAD`. The WIP merge commit has the specified central and cloud checkpoints as its two parents; do not cherry-pick the 22 stages individually.
2. Preserve all changes and evidence. Do not reset or clean. The original checkout is separate and contains owner work.
3. Continue from the exact focused failures and S030/S027 obligations above. Do not repeat completed focused passing tests on unchanged inputs. After corrections stabilize, run the consolidated mandatory checks and comprehensive Windows gate once for the final candidate.
4. Before declaring verification, complete all matrix obligations, obtain the project lead's review, and only then coordinate owner dashboard updates. This WIP does not authorize issue closure or stage verification claims.


## Linux continuation — 2026-11-30 (supersedes earlier continuation status below)

| Command | Exit / result | Evidence |
|---|---|---|
| `flutter test --no-pub test/application_manager/stage030_removal_data_protection_test.dart test/application_manager/stage012_hierarchy_test.dart test/application_manager/stage035_application_templates_test.dart test/application_manager/stage036_application_cloning_test.dart test/platform/workspaces/stage027_sandbox_test.dart --reporter expanded` | 0; 26 passed, 0 failed, 1 skipped (Windows-only exclusive lock) | `docs/evidence/integration-mission/2026-11-30/linux-focused-corrections.log` |
| `flutter test --no-pub test/application_builder/extension_studio_test.dart --reporter expanded` | 1; 42 passed, 3 failed, 0 skipped at pre-fix revision | `docs/evidence/integration-mission/2026-11-30/linux-studio-regression.log` |
| `flutter analyze --no-pub` | 0; no issues at final current source revision | `docs/evidence/integration-mission/2026-11-30/linux-flutter-analyze-final.log` |
| Windows exclusive file-lock semantics | Not run; Linux test reports its platform-specific skip | same focused corrections log |

### Latest reconciliation

The consolidated Linux Native Client run completed with exit 1: **513 passed, 8 failed, 3 skipped**. It predates the follow-up corrections listed below. See `docs/evidence/integration-mission/2026-11-30/linux-failure-triage.md` for classification of every failure and skip.

| Follow-up | Result | Evidence |
|---|---|---|
| S030 purge boundary, S012 hierarchy, S035/S036 identity collisions, S027 sandbox UI/filesystem | 26 passed, 0 failed, 1 Windows-only skip; exit 0 | `linux-focused-corrections.log` |
| Offline Host command queue, responsive phone Builder, S023 migration projection, Host selector fixture, attachment retry viewport, cold local owner, child process PATH | Focused follow-ups pass; no Host implementation changes. Queue recovery uses pinned Dart SDK on PATH. | `linux-offline-command-final.log`, `linux-phone-flow-final.log`, `linux-wave2-migration-test.log`, `linux-host-device-selector-test.log`, `linux-attachment-cleanup-test.log`, `linux-cold-owner-test.log`, `linux-child-process-queue-test.log` |
| Standalone Builder local record deletion | **Unresolved blocker:** persisted record remains after delete confirmation in the no-network UI flow. Two or more targeted debugging approaches did not isolate a root cause; retain the assertion and stop speculative attempts. | `linux-standalone-builder-blocker.log` |
| Core suite / analyzer / formatter | Core 87 passed; analyzer clean; formatter and `git diff --check` clean. These checks do not constitute a final consolidated post-correction Flutter pass. | `linux-core-tests-final.log`, `linux-flutter-analyze-final.log`; formatter command in ledger |

S013 was reviewed against `docs/verification/STAGE013_CALCULATIONS_ACCEPTANCE.md`; AC01–AC04 pass within the explicitly bounded arithmetic contract and no additional defect was established. S030 and S027 Linux obligations listed above are now addressed; Windows file-lock verification remains pending. The 27 historical Windows test assertions have a one-to-one status map in `linux-failure-triage.md`: 26 later pass or focused corrections, one local deletion blocker. This maps test outcomes but does not replace Windows evidence. S021/S022/S024/S032 remain review-only, while S023 lifecycle, S026, S028/S029, S031 and S033 require further review/evidence. No stage is closed and no Windows result is inferred from Linux.
