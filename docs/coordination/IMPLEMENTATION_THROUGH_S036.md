# Implementation mission through S036

**Delivery branch:** `codex/cloud-implementation-through-s036`  
**Authorized base:** `4c27b9be664f1c7d585896af2c3a0413e04ad1db`  
**Central status:** Not asserted. This ledger records branch-level engineering progress only.

## Mission controls

- Scope and sequence follow the owner authorization dated 2026-11-29. S034 and S037+ are excluded.
- Preserve the standalone Flutter/SQLite architecture and use disposable test data.
- Commit/push each stage checkpoint to this branch. Do not change central progress/dashboard files.
- The executor has Dart and Flutter SDKs available under `/workspace/.tools`. Windows-specific checks that cannot execute here remain pending, never passed.

## Stage status matrix

`BLOCKED` indicates a genuine unresolved prerequisite or implementation issue. `IMPLEMENTED_WINDOWS_PENDING` means the Linux focused checks passed but required Windows checks remain. No stage is declared complete without evidence.

| Stage | Status | Assertions | Evidence / commands | Windows / limitations | Checkpoint |
|---|---|---|---|---|---|
| S011 Child Tables | IMPLEMENTED_WINDOWS_PENDING | S011-AC01–AC06 | `docs/verification/STAGE011_CHILD_TABLES_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage011/2026-11-29/` | Windows issue [#2](https://github.com/abedkilany/Ventio/issues/2) | `ad6ffc6` |
| S012 Hierarchical Data | IMPLEMENTED_WINDOWS_PENDING | S012-AC01–AC06 | `docs/verification/STAGE012_HIERARCHY_ACCEPTANCE.md`; `docs/evidence/stage012/2026-11-29/` | Windows issue [#3](https://github.com/abedkilany/Ventio/issues/3) | `36aae4032ba29a6b62483f5b2fbc28c94567eb78` |
| S013 Calculations | IMPLEMENTED_WINDOWS_PENDING | S013-AC01–AC04 | `docs/verification/STAGE013_CALCULATIONS_ACCEPTANCE.md`; `docs/evidence/stage013/2026-11-29/` | Windows issue [#4](https://github.com/abedkilany/Ventio/issues/4) | `5b8fe168542a28ef2c8d4ad5a57712eaba21f815` |
| S016 Schema Changes | IMPLEMENTED_WINDOWS_PENDING | S016-AC01–AC05 | `docs/verification/STAGE016_SCHEMA_CHANGES_ACCEPTANCE.md`; `docs/evidence/stage016/2026-11-29/` | Windows issue [#5](https://github.com/abedkilany/Ventio/issues/5) | `9ed6620e3315aa8133ef3c298851681bfeb68258` |
| S017 Data Migrations | IMPLEMENTED_WINDOWS_PENDING | S017-AC01–AC04 | `docs/verification/STAGE017_DATA_MIGRATIONS_ACCEPTANCE.md`; `docs/evidence/stage017/2026-11-29/` | Windows issue [#6](https://github.com/abedkilany/Ventio/issues/6) | `2ecad3379b050df55242ca4b496be0ecd4b88259` |
| S021 Application Creation | IMPLEMENTED_WINDOWS_PENDING | S021-AC01–AC06 focused verified; AC07 pending | `docs/verification/STAGE021_APPLICATION_CREATION_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage021/2026-11-29/` | Windows issue [#7](https://github.com/abedkilany/Ventio/issues/7) | `d00c140737f018f569aae6585a6f87a08f2da01e` |
| S022 Application Versions | IMPLEMENTED_WINDOWS_PENDING | S022-AC01–AC07 Linux focused verified | `docs/verification/STAGE022_APPLICATION_VERSIONS_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage022/2026-11-29/` | Windows issue [#8](https://github.com/abedkilany/Ventio/issues/8) | `311337952850d22f2601904923db943f8e9802ae` |
| S023 Extension Dependencies | IMPLEMENTED_WINDOWS_PENDING | S023-AC01–AC06 Linux focused verified | `docs/verification/STAGE023_EXTENSION_DEPENDENCIES_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage023/2026-11-29/` | [#9](https://github.com/abedkilany/Ventio/issues/9) | `d4e7b5c` |
| S024 Version Compatibility | IMPLEMENTED_WINDOWS_PENDING | S024-AC01–AC05 Linux focused verified | `docs/verification/STAGE024_VERSION_COMPATIBILITY_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage024/2026-11-29/` | [#10](https://github.com/abedkilany/Ventio/issues/10) | `186960321405130425f0e662a916626a3282d7b8` |
| S025 Application Installation | IMPLEMENTED_WINDOWS_PENDING | S025-AC01–AC06 Linux focused verified | `docs/verification/STAGE025_APPLICATION_INSTALLATION_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage025/2026-11-29/` | [#11](https://github.com/abedkilany/Ventio/issues/11) | `0fdef8607db8330c51d20ed7d65315ea3bc8057b` |
| S019 Backup | IMPLEMENTED_WINDOWS_PENDING | S019-AC01–AC06 Linux focused verified | `docs/verification/STAGE019_LOCAL_BACKUP_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage019/2026-11-29/` | [#12](https://github.com/abedkilany/Ventio/issues/12) | `9bdc23e361e5e6869b0c19bdd8048df4b34e8bb3` |
| S020 Restore | IMPLEMENTED_WINDOWS_PENDING | S020-AC01–AC07 Linux focused verified | `docs/verification/STAGE020_LOCAL_RESTORE_ACCEPTANCE.md`; focused evidence in `docs/evidence/stage020/2026-11-29/` | [#13](https://github.com/abedkilany/Ventio/issues/13) | `0f6ba2c4b6eee92d983d149aa35f852ccbb648b4` |
| S026 Application Preview | IMPLEMENTED_WINDOWS_PENDING | S026-AC01–AC05 Linux focused verified | `docs/verification/STAGE026_APPLICATION_PREVIEW_ACCEPTANCE.md`; `docs/evidence/stage026/2026-11-29/` | Windows issue [#14](https://github.com/abedkilany/Ventio/issues/14) | `2dca6d342d960457fae3349faa9456c6e2a1e80a` |
| S027 Sandbox | IMPLEMENTED_WINDOWS_PENDING | S027-AC01–AC07 Linux focused verified | `docs/verification/STAGE027_SANDBOX_ACCEPTANCE.md`; `docs/evidence/stage027/2026-11-29/` | Windows issue [#15](https://github.com/abedkilany/Ventio/issues/15) | `766762c86c5b7d4c6ffabcdfb50207b6bb0222ad` |
| S028 Application Updates | IMPLEMENTED_WINDOWS_PENDING | S028-AC01–AC05 Linux focused verified | `docs/verification/STAGE028_APPLICATION_UPDATES_ACCEPTANCE.md`; `docs/evidence/stage028/2026-11-29/` | Windows issue [#16](https://github.com/abedkilany/Ventio/issues/16) | `7eba78e1d1804b9832e71b9ec2649d4c975258ff` (S029 adds post-update rollback baseline) |
| S029 Update Rollback | IMPLEMENTED_WINDOWS_PENDING | S029-AC01–AC05 Linux focused verified | `docs/verification/STAGE029_UPDATE_ROLLBACK_ACCEPTANCE.md`; `docs/evidence/stage029/2026-11-29/` | Windows issue [#17](https://github.com/abedkilany/Ventio/issues/17) | `8991197b9eae8f8f7c999313cf936ae359e696b3` |
| S030 Data Protection on Removal | IMPLEMENTED_WINDOWS_PENDING | S030-AC01–AC05 Linux focused verified | `docs/verification/STAGE030_REMOVAL_DATA_PROTECTION_ACCEPTANCE.md`; `docs/evidence/stage030/2026-11-29/` | Windows issue [#18](https://github.com/abedkilany/Ventio/issues/18) | `1ff2282231073475cda6965ed53f1aae79af722d` |
| S031 Application Removal | IMPLEMENTED_WINDOWS_PENDING | S031-AC01–AC06 | `docs/verification/STAGE031_APPLICATION_REMOVAL_ACCEPTANCE.md`; `docs/evidence/stage031/2026-11-29/` | Windows issue [#19](https://github.com/abedkilany/Ventio/issues/19) | `63bb278fe6453ef20a0a168388091ecd35a8663b` |
| S032 Customization Import/Export | IMPLEMENTED_WINDOWS_PENDING | S032-AC01–AC06 | `docs/verification/STAGE032_CUSTOMIZATION_IMPORT_EXPORT_ACCEPTANCE.md`; `docs/evidence/stage032/2026-11-29/` | Windows issue [#20](https://github.com/abedkilany/Ventio/issues/20) | `b8c40ce40032cd0ac1d855cfadde0d0cbaf6d4af` |
| S033 Application Extension and Inheritance | IMPLEMENTED_WINDOWS_PENDING | S033-AC01–AC06 | `docs/verification/STAGE033_APPLICATION_EXTENSION_INHERITANCE_ACCEPTANCE.md`; `docs/evidence/stage033/2026-11-29/` | Windows issue [#21](https://github.com/abedkilany/Ventio/issues/21) | `afa3dcbe1b29f0624b91596ee8faa2f4df9dd2ce` |
| S035 Application Templates | IMPLEMENTED_WINDOWS_PENDING | S035-AC01–AC05 | `docs/verification/STAGE035_APPLICATION_TEMPLATES_ACCEPTANCE.md`; `docs/evidence/stage035/2026-11-29/` | Windows issue [#22](https://github.com/abedkilany/Ventio/issues/22) | `411a79a315c78665c033eed076d692aaf5862325` |
| S036 Application Cloning | IMPLEMENTED_WINDOWS_PENDING | S036-AC01–AC05 | `docs/verification/STAGE036_APPLICATION_CLONING_ACCEPTANCE.md`; `docs/evidence/stage036/2026-11-29/` | Windows issue [#23](https://github.com/abedkilany/Ventio/issues/23) | `2708acad1c5486aa0407392512192f3a0c295372` |

## Stage execution records

Detailed per-stage records follow. Do not infer success from source inspection or previous-stage evidence.

### S011 — Child Tables

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S011-AC01–AC06 are Linux focused verified; see the stage acceptance report for individual outcomes.
- **Implementation:** Internal stable row IDs, ownership checks, SQLite v20 legacy backfill, stable grid keys and focused tests. Changed paths: `packages/ventio_core/lib/src/metadata.dart`, `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart`, `packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart`, and the schema migration test.
- **Commands/results:** Stage acceptance 6/6; child-grid widget 1/1; child reference/reopen store regression 1/1; v16/v17/v18→v20 upgrade checks 5/5; Core contracts 86/86; both analyzers clean; formatter 5 files/0 changes; `git diff --check` clean. Exact commands and evidence paths are in `docs/verification/STAGE011_CHILD_TABLES_ACCEPTANCE.md` and `docs/evidence/stage011/2026-11-29/`.
- **Windows:** Pending at issue [#2](https://github.com/abedkilany/Ventio/issues/2), with exact command set, source paths and expected assertions.
- **Limitations/later obligations:** Child IDs live as reserved internal metadata in embedded parent values. Revalidate through S013, S016/S017, S020, S028/S029 and S042. S010/S014 remain centrally AUTO-VERIFIED and were not reopened.
- **Stage checkpoint:** `ad6ffc6` (`feat(stage011): add stable child row identities`).

### S012 — Hierarchical Data

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S012-AC01–AC06 focused verified on Linux; acceptance outcomes and AC mapping are in `docs/verification/STAGE012_HIERARCHY_ACCEPTANCE.md`.
- **Implementation:** explicit bounded same-DocType hierarchy metadata; transaction-safe create/move validation; cycle, parent, subtree-depth and corrupt-graph checks; bounded deterministic descendants and valid parent candidates; non-leaf deletion restriction; Builder configuration and runtime selector. Changed paths are listed in the acceptance report.
- **Commands/results:** stage SQLite/widget acceptance 7/7; Core contracts 87/87; Core and native analyzers clean; seven changed Dart files format clean; `git diff --check` clean. Exact outputs are in `docs/evidence/stage012/2026-11-29/`.
- **Windows:** pending focused commands at [issue #3](https://github.com/abedkilany/Ventio/issues/3), which records the final checkpoint, commands, source/test paths and expected assertions.
- **Limitations/later obligations:** permission-filtered traversal is S042; full tree UI is S066; follow-up integrity checks for calculations, schema/data migrations, backup/restore and updates/rollback are recorded in the acceptance report. No SQLite migration was needed.
- **Stage checkpoint:** `36aae4032ba29a6b62483f5b2fbc28c94567eb78` (`feat(stage012): add bounded local hierarchies`).

### S013 — Calculations

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S013-AC01–AC04 focused verified on Linux under the accepted ADR-012 calculation contract; scope and exact interpretation are in the acceptance report.
- **Implementation:** existing shared exact `multiply`/bounded `sum` calculation system re-audited and verified; LocalExtensionStore now retains S011 row IDs on same-cardinality positional updates where a caller omits the internal ID. New stage acceptance proves recomputation, exact values, restart persistence, ID retention and invalid metadata rejection.
- **Commands/results:** new calculation test 2/2; S011 identity regressions 6/6; child calculation/reference/reopen regression 1/1; calculation Builder authoring 1/1; native analyzer clean; formatter and diff checks clean. No Core/Host code changed. Details are in `docs/verification/STAGE013_CALCULATIONS_ACCEPTANCE.md`.
- **Windows:** pending focused commands at [issue #4](https://github.com/abedkilany/Ventio/issues/4), including final checkpoint SHA, source/test paths, command list and expected outcomes.
- **Limitations/later obligations:** formula vocabulary remains `multiply` and `sum` per ADR-012; cross-field conditions are validation rules, with no branch-valued formulas, arbitrary expression language, division or implicit rounding. S016/S017 and S020/S028/S029 must preserve/recompute calculations and child IDs.
- **Stage checkpoint:** `5b8fe168542a28ef2c8d4ad5a57712eaba21f815` (`fix(stage013): preserve child identities during recalculation`).

### S016 — Schema Changes

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S016-AC01–AC05 focused verified on Linux; schema preview and transaction outcomes are detailed in the acceptance report.
- **Implementation:** read-only local schema-diff/data-impact preview and Builder confirmation; reuse of existing explicit rename/default migration support; blockers for unsupported reference/type/removal/narrowing; injected SQLite update failure proves atomic rollback of records and DocType metadata.
- **Commands/results:** seven focused schema/migration tests passed (1/1 each); Builder migration test 1/1; native analyzer clean; formatter and diff checks clean. Full command list and one corrected working-directory analyzer invocation are recorded in `docs/verification/STAGE016_SCHEMA_CHANGES_ACCEPTANCE.md`.
- **Windows:** pending focused commands at [issue #5](https://github.com/abedkilany/Ventio/issues/5), including final checkpoint SHA, source/test paths, exact commands and expected assertions.
- **Limitations/later obligations:** conversion/removal/retargeting/narrowing remain blocked unless a supported explicit migration operation exists; migration history/checksums/replay prevention are S017; backup/update/rollback preservation is S020/S028/S029.
- **Stage checkpoint:** `9ed6620e3315aa8133ef3c298851681bfeb68258` (`feat(stage016): preview schema change impact`).

### S017 — Data Migrations

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S017-AC01–AC04 focused verified on Linux; report covers checksums, transactional history, retry, replay prevention and historical data compatibility.
- **Implementation:** SQLite schema v21 migration-history table; deterministic SHA-256 over canonical migration JSON; row counts/timestamps; checksum/path validation; migration data, history and DocType metadata updated in one SQLite transaction; history query API; deterministic empty history step for a safe one-version schema change without value transforms.
- **Commands/results:** migration-history 1/1; injected rollback/retry 1/1; safe/destructive schema 1/1; rename/default migration 1/1; unresolved command guard 1/1; fresh/v16/v17/v18 SQLite schema compatibility 5/5; direct v20→v21 preservation 1/1; v19 child identity migration regression 1/1; native analyzer/formatter/diff clean. The integrated S010/S014 schema file was run only because the SQLite version changed; no S010/S014 feature suites were reopened.
- **Windows:** pending focused verification at [issue #6](https://github.com/abedkilany/Ventio/issues/6), which includes checkpoint SHA, paths, commands and expected outcomes.
- **Limitations/later obligations:** only rename and scalar default migration steps are supported; old pre-v21 migrations have no retroactive trustworthy checksum; migration history has a restrictive DocType FK and must be handled by S019/S020 and S031.
- **Stage checkpoint:** `2ecad3379b050df55242ca4b496be0ecd4b88259` (`feat(stage017): record deterministic data migrations`).

### S021 — Application Creation

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S021-AC01–AC06 passed on Linux, with exact results in `docs/verification/STAGE021_APPLICATION_CREATION_ACCEPTANCE.md`; S021-AC07 is `WINDOWS_VERIFICATION_PENDING`.
- **Implementation:** Core manifests now expose declarative descriptions and DocType entry points; entry points must uniquely reference the extension's owned DocTypes. `ventio.*`, `platform.*`, `system.*` and `core.*` namespaces are rejected for module IDs and dependencies, including direct registry validation. Local draft creation enforces reserved IDs, exports owned DocTypes as entry points and remains unactivated. No executable extension surface was added.
- **Changed source/test paths:** `packages/ventio_core/lib/src/contracts.dart`, `packages/ventio_core/lib/src/modules.dart`, `packages/ventio_core/lib/src/extension_bundle.dart`, `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/test/application_manager/stage021_application_creation_test.dart`.
- **Commands/results:** stage-specific SQLite 3/3; bounded package export regression 1/1; native Builder draft/DocType authoring 1/1; offline standalone cold-start 1/1; Core/native analyzers clean; five Dart files format clean; `git diff --check` clean. Total distinct focused tests: 6 passed, 0 failed, 0 skipped. A first parser run exposed empty-description compatibility; the parser was fixed and the preserved failure/recovery are in stage evidence. Exact commands, exits and logs are in the acceptance/evidence documents.
- **Windows:** pending targeted Windows execution of the draft/manifest SQLite acceptance and no-network startup UI test at issue [#7](https://github.com/abedkilany/Ventio/issues/7); the issue includes checkpoint SHA, paths, prerequisites and assertions.
- **Limitations/later obligations:** entry points are bounded DocType navigation roots, not executable hooks. S022 must include them in release digest; S023–S025 preserve declarative-only behavior; S019/S020/S031 preserve migration history; S032/S033/S035/S036 preserve entry-point ownership through export, inheritance, templates and cloning.
- **Stage checkpoint:** `d00c140737f018f569aae6585a6f87a08f2da01e` (`feat(stage021): define declarative application drafts`).

### S022 — Application Versions

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S022-AC01–AC07 passed on Linux; Windows runner coverage is pending. See `docs/verification/STAGE022_APPLICATION_VERSIONS_ACCEPTANCE.md`.
- **Implementation:** bumped local extension database schema from v21 to v22 with append-only `local_extension_versions` snapshots; stable identity is `(moduleId, strict major.minor.patch)`; SHA-256 covers canonical declarative package JSON; repeat identical release is idempotent, changed content under an existing version is rejected, and new releases must be numerically higher. An SQLite update trigger and read-time checksum plus manifest identity validation protect snapshots. Draft and active version states are labeled distinctly in Extension Studio; release requires explicit confirmation and does not activate the app.
- **Changed source/test paths:** `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`, `packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`, `packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart`, `packages/ventio_native_client/test/application_builder/stage022_version_history_test.dart`, and the existing schema expectation in `packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart`.
- **Commands/results:** release/history/integrity/migration tests 5/5; Extension Studio release UI 1/1; focused fresh v22 schema check 1/1; native analyzer clean; seven Dart files format clean; `git diff --check` clean. Total distinct tests: 7 passed, 0 failed, 0 skipped. Failure causes and corrections are in the evidence summary.
- **S010/S014 boundary:** The combined historical schema fixture's expected latest version was updated from 21 to 22. Only its explicitly filtered fresh-v22 schema assertion was run; no S010 or S014 feature acceptance was run.
- **Windows:** pending targeted execution of the S022 backend, UI and v22 fresh-schema tests at [issue #8](https://github.com/abedkilany/Ventio/issues/8), with checkpoint SHA, exact commands, prerequisites and expected assertions.
- **Limitations/later obligations:** strict versions use Ventio's current stable `major.minor.patch` subset. Version rows cascade when an extension is removed, so S030/S031 must protect or export snapshots before removal; S019/S020 must preserve them through backups/restores, and S028/S029 must preserve immutable identities across updates/rollback.
- **Stage checkpoint:** `311337952850d22f2601904923db943f8e9802ae` (`feat(stage022): add immutable local release history`).

### S023 — Extension Dependencies

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S023-AC01–AC06 passed on Linux; targeted Windows execution is pending. Per-assertion outcomes are in `docs/verification/STAGE023_EXTENSION_DEPENDENCIES_ACCEPTANCE.md`.
- **Implementation:** strict local dependency normalization now rejects reserved IDs; read-only `previewDependencyActivation` supports stored or candidate dependencies, detects missing/incompatible/malformed/cyclic paths with actionable reasons, and returns a stable topological activation sequence for valid dependency graphs. Extension Details shows the local check/order; imported package review displays candidate dependency errors and disables install until resolved. Preview uses only local SQLite data; no downloader/network path was added.
- **Changed paths:** `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_models.part.dart`, `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_validation.part.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`, `packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`, and the stage-specific Native Client tests.
- **Commands/results:** stage preview graph tests 3/3; local package review/offline UI 1/1; dependency lifecycle/update/removal regression 1/1; dependency cycle/missing regression 1/1; direct S022 UI regression 1/1; native analyzer clean; nine Dart files format clean; `git diff --check` clean. Total distinct tests: 7 passed, 0 failed, 0 skipped.
- **Limitations/later obligations:** compatibility ranges retain the existing lower-bound plus same-major (or same 0.x minor) rule; arbitrary range syntax is rejected. S024 handles platform API compatibility; S025 must preserve offline dependency review; S019/S020 and S031 must protect versions/dependencies in backup, restore and removal; updates/rollback in S028/S029 must re-run the preview.
- **Windows:** pending the targeted UI/SQLite regression set in an issue to be created with the committed checkpoint SHA.
- **Stage checkpoint:** `d4e7b5c` (`feat(stage023): preview local extension dependencies`), pushed to `codex/cloud-implementation-through-s036`.
- **Windows request:** [#9](https://github.com/abedkilany/Ventio/issues/9); S023 remains `IMPLEMENTED_WINDOWS_PENDING` until the exact Windows commands in the acceptance record pass.

### S024 — Version Compatibility

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S024-AC01–AC05 passed on Linux; targeted Windows execution is pending. Outcomes are detailed in `docs/verification/STAGE024_VERSION_COMPATIBILITY_ACCEPTANCE.md`.
- **Implementation:** retained the existing strict `minPlatformApi` store guard, manifest format-0 validation, unknown-field and unsupported-capability rejection, and added a package review preflight that displays the required and detected API versions and disables install when incompatible. A failed update was verified to preserve installed metadata.
- **Changed paths:** `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`, `packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`, `packages/ventio_native_client/test/application_manager/stage024_version_compatibility_test.dart`, and `packages/ventio_native_client/test/application_builder/stage023_dependency_package_preview_test.dart`.
- **Commands/results:** version compatibility SQLite tests 3/3; package review tests 2/2 (one S024 assertion and one direct S023 regression); native analyzer clean; four-file format check clean; `git diff --check` clean. S024 distinct focused tests: 4 passed, 0 failed, 0 skipped; the S023 regression is excluded from that count.
- **Limitations/later obligations:** package format compatibility is the existing exact `manifestVersion: 0` contract; DocType data schema compatibility remains governed by the existing schema migration engine. S025 and S026 must reuse compatibility preflight; S028/S029 must preserve it across update/rollback; backups/removal must preserve local package history.
- **Windows:** pending targeted test/analyzer/formatter execution in [#10](https://github.com/abedkilany/Ventio/issues/10).
- **Stage checkpoint:** `186960321405130425f0e662a916626a3282d7b8` (`feat(stage024): preflight platform compatibility`), pushed to `codex/cloud-implementation-through-s036`.

### S025 — Application Installation

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S025-AC01–AC06 passed on Linux; targeted Windows execution is pending. See `docs/verification/STAGE025_APPLICATION_INSTALLATION_ACCEPTANCE.md`.
- **Implementation:** local package exports now include a canonical SHA-256 content checksum. Import validates a supplied checksum before preview and again before persistence; install is atomic and leaves a draft, with activation remaining explicit. Supported legacy manifest-v0 packages without a checksum remain importable. The existing local catalog and DocType-driven screen metadata are retained.
- **Changed paths:** `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`, and the S025 Native Client application-manager and Builder tests.
- **Commands/results:** installation persistence/rollback tests 4/4; visible draft/DocType screen UI test 1/1; directly affected S023/S024 package review regressions 2/2; native analyzer clean; six Dart files format clean; `git diff --check` clean. Distinct S025 tests: 5 passed, 0 failed, 0 skipped.
- **Limitations/later obligations:** checksum detects payload changes but is not an author signature. S026 must preserve read-only preview; S027 isolates previews; S028/S029 preserve checksum/version identity through updates and rollback; S019/S020/S030/S031 preserve package history and data.
- **Windows:** pending targeted test/analyzer/formatter execution in [#11](https://github.com/abedkilany/Ventio/issues/11).
- **Stage checkpoint:** `0fdef8607db8330c51d20ed7d65315ea3bc8057b` (`feat(stage025): verify and install local packages`), pushed to `codex/cloud-implementation-through-s036`.

### S019 — Backup

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S019-AC01–AC06 passed on Linux. Test evidence and criterion details are in `docs/verification/STAGE019_LOCAL_BACKUP_ACCEPTANCE.md`.
- **Implementation:** added a standalone local backup service and workspace-home action. It takes `VACUUM INTO` snapshots of both SQLite databases, copies referenced verified attachment blobs, validates installed package snapshots, creates a versioned SHA-256 manifest/checksum, and only renames staged output into its final folder after verification. Application and attachment write queues provide a maintenance lock while the app is open. Owner password verifiers are removed from the backup copy and marked for reconfiguration on restore.
- **Changed paths:** `packages/ventio_native_client/lib/src/platform/backup/local_workspace_backup_service.dart`, `packages/ventio_native_client/lib/src/platform/attachments/local_attachment_store.dart`, `packages/ventio_native_client/lib/src/platform/attachments/local_record_attachment_service.dart`, `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`, and `packages/ventio_native_client/test/platform/backup/local_workspace_backup_service_test.dart`.
- **Commands/results:** backup/snapshot/failure tests 2/2; directly affected attachment-store regressions 16/16; attachment-service regressions 6/6; analyzer clean; eight Dart files format clean; `git diff --check` clean. Distinct S019 tests: 2 passed, 0 failed, 0 skipped.
- **Limitations/later obligations:** digest values detect changes but do not authenticate origin. Durable Host queue and OS credential-store secrets are excluded; local owner verifiers are removed and S020 must require reconfiguration. S020 must preserve attachments and avoid Host-operation replay.
- **Windows:** pending the exact test/analyzer/formatter commands in [#12](https://github.com/abedkilany/Ventio/issues/12), including checkpoint, source/test paths and expected outcomes.
- **Stage checkpoint:** `9bdc23e361e5e6869b0c19bdd8048df4b34e8bb3` (`feat(stage019): create verified local workspace backups`), pushed to `codex/cloud-implementation-through-s036`.

### S020 — Restore

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S020-AC01–AC07 passed in focused Linux tests. Round-trip restores two installed declarative packages, records, schema, attachment metadata/bytes and Host-pending markers; rejects invalid inputs before replacement; recovers the original database and attachment bytes after simulated interruption; and requires local owner credential reconfiguration. Details are in `docs/verification/STAGE020_LOCAL_RESTORE_ACCEPTANCE.md`.
- **Implementation:** `LocalWorkspaceRestoreService` validates the S019 manifest, both databases, package snapshots, attachments, supported local schema 22, paths and available space. It stages a complete copy, preserves old files in rollback storage, journals replacement, verifies before committing, recovers interrupted work before startup opens workspace databases, and strips no extra queue/credential state. Windows uses `GetDiskFreeSpaceEx`. The standalone app holds an exclusive process lock and supports `--restore-local-backup <folder>` before database startup; normal restore remains standalone and never opens the durable Host queue. A restored-workspace gate recreates owner credentials against the retained workspace and owner identity.
- **Changed paths:** `packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart`, `packages/ventio_native_client/test/platform/backup/local_workspace_restore_service_test.dart`, `packages/ventio_native_client/lib/main.dart`, `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`, `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_service.dart`, `packages/ventio_native_client/lib/src/platform/onboarding/local_workspace_gate_page.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, and `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`.
- **Commands/results:** restore acceptance 4/4; Native Client analyzer clean; eight-file formatter check clean; `git diff --check` clean. Distinct S020 tests: 4 passed, 0 failed, 0 skipped. Transcripts are in `docs/evidence/stage020/2026-11-29/`.
- **Limitations/later obligations:** local backups are integrity-checked but unsigned. Restore keeps diagnostics, OS credential-store and durable Host queue files untouched; pending Host markers remain unchanged and standalone startup does not replay them. Recheck effective permissions and retained markers after S045 before central closure. Platform-native disk-space and process-lock behavior remain Windows pending.
- **Windows:** exact automated commands and startup smoke instructions are tracked at [#13](https://github.com/abedkilany/Ventio/issues/13).
- **Stage checkpoint:** `0f6ba2c4b6eee92d983d149aa35f852ccbb648b4` (`feat(stage020): restore verified local workspaces`), pushed to `codex/cloud-implementation-through-s036`.

### S026 — Application Preview

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S026-AC01–AC05 focused verified on Linux; outcomes are in `docs/verification/STAGE026_APPLICATION_PREVIEW_ACCEPTANCE.md`.
- **Implementation:** Extension Details now opens a package-level preview showing compatibility, dependency resolution and schema migration impact. The generated list/form renderer receives synthetic records/values. Reference dropdowns never query live records in preview mode; form changes stay in page state, save is disabled and guarded, and number allocation/side effects are skipped.
- **Changed paths:** `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart`, `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart`, `packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`, and `packages/ventio_native_client/test/application_builder/stage026_application_preview_test.dart`.
- **Commands/results:** focused widget+SQLite test 1/1; Native Client analyzer clean; five-file formatter check 0 changes; `git diff --check` clean. Exact transcripts are under `docs/evidence/stage026/2026-11-29/`.
- **Windows:** pending targeted verification at [#14](https://github.com/abedkilany/Ventio/issues/14).
- **Limitations/later obligations:** preview test verifies unchanged live records and hides real reference data; preview is in-memory and cannot save or enqueue commands. Revalidate migration warnings through S028/S029 and permission-filtered metadata at S042. Invalid/tampered package rejection remains covered by the S025 package gate; preview starts from a validated package.
- **Stage checkpoint:** `2dca6d342d960457fae3349faa9456c6e2a1e80a` (`feat(stage026): isolate declarative application previews`), pushed to `codex/cloud-implementation-through-s036`.

### S027 — Sandbox

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`.
- **Assertions:** S027-AC01–AC07 passed in focused Linux tests; see `docs/verification/STAGE027_SANDBOX_ACCEPTANCE.md`.
- **Implementation:** added disposable empty local workspace support with its own enforced local owner session, extension SQLite store, command queue database and attachment storage. The app-support sandbox root validates directory links; scoped cleanup validates a generated ID and marker. Reset creates a fresh identity, startup failure cleans partial state, and next-launch cleanup removes crash leftovers while preserving active sandboxes. Standalone Extension Studio opens against the isolated services and hides global/Host actions in sandbox mode.
- **Changed paths:** `packages/ventio_native_client/lib/src/platform/workspaces/local_sandbox_service.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/local_sandbox.part.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`, `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`, and `packages/ventio_native_client/test/platform/workspaces/stage027_sandbox_test.dart`.
- **Commands/results:** sandbox isolation/reset/cleanup test 4/4; Native Client analyzer clean; five-file formatter check 0 changes; `git diff --check` clean. Durable main SQLite/WAL and attachment hashes remained unchanged. Transcripts are under `docs/evidence/stage027/2026-11-29/`.
- **Windows:** pending Windows file-lock and integration checks at [#15](https://github.com/abedkilany/Ventio/issues/15).
- **Limitations/later obligations:** no live data is copied; app packages must be imported explicitly. A nested-Studio widget smoke experiment failed to settle in the test harness and is not counted as a pass; OS lock and sandbox UI visibility are Windows pending. Revalidate S028/S029 update behavior and S042 permission filtering.
- **Stage checkpoint:** `766762c86c5b7d4c6ffabcdfb50207b6bb0222ad` (`feat(stage027): add isolated local sandbox workspaces`), pushed to `codex/cloud-implementation-through-s036`.

### Prerequisite baseline

The authorized base is `4c27b9be664f1c7d585896af2c3a0413e04ad1db`. Its central `tools/progress/progress-data.json` marks S010 and S014 `AUTO-VERIFIED`, including Windows integration. Per owner direction these stages will not be reopened or retested. S011/S012 preparation documents were re-audited against this integrated source; their baseline-only observations remain advisory.

### S028 — Application Updates

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S028-AC01–AC05 focused SQLite acceptance passed on Linux.
- **Implementation:** schema v23 durable hashed update recovery snapshots; preflight for compatibility, dependencies and migration impact; atomic package update, migration and activation; rollback on persistence failure; Studio displays update impact and blockers before proceeding.
- **Direct regressions:** S025 installation 4/4 and S020 restore 4/4; S020 now accepts legacy schema 22 and current schema 23. These regression runs were not added to previous S025/S020 totals.
- **Changed paths:** native extension store, application service, Studio shell, restore service and new S028 acceptance test (full paths in the acceptance report).
- **Focused results:** S028 4/4, direct S025 4/4, direct S020 4/4; analyzer clean; five-file formatter clean; diff check clean. Distinct total 12 passed, 0 failed, 0 skipped. Exact commands and exits are recorded in the S028 acceptance report; transcripts are under `docs/evidence/stage028/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted Windows test request [#16](https://github.com/abedkilany/Ventio/issues/16) records exact command, prerequisites, checkpoint SHA, source/test paths and expected assertions.
- **Limitations/later obligations:** S029 must validate/use snapshots for safe rollback; S019/S020 backup persistence for new recovery data and S030/S031 removal data protection remain due.
- **Stage checkpoint:** `7eba78e1d1804b9832e71b9ec2649d4c975258ff` (`feat(stage028): implement safe local application updates`), pushed.

### S029 — Update Rollback

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S029-AC01–AC05 passed focused SQLite verification on Linux.
- **Implementation:** S028 checkpoints now include a verified post-update state baseline. Rollback validates checkpoint integrity, expected version and dependency compatibility; restores package metadata, DocTypes, records, migration history and numbering counters atomically; blocks when any post-update business or schema state changed. Details UI shows the point and loss window, confirms safe rollback, and directs unsafe cases to a verified backup/recovery path.
- **Changed paths:** extension store, application service, extension details UI and `stage029_update_rollback_test.dart`.
- **Focused results:** S029 SQLite rollback 4/4 plus extension-details widget 1/1; direct S028 update regression 4/4; analyzer clean; four-file formatter clean; diff check clean. Distinct total 9 passed, 0 failed, 0 skipped. Logs under `docs/evidence/stage029/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted Windows test request [#17](https://github.com/abedkilany/Ventio/issues/17) records command, prerequisites, SHA, paths and assertions. S028 issue #16 was updated with the baseline follow-up commit and S028 regression result.
- **Limitations/later obligations:** writes after update block rollback rather than being reversed; take a verified S019 workspace backup and use the explicit recovery/restore workflow before reconciling such a state. S030/S031 must protect these records/recovery points, and S019/S020 backup/restore must preserve them.
- **Stage checkpoint:** `8991197b9eae8f8f7c999313cf936ae359e696b3` (`feat(stage029): add safe local update rollback`), pushed.

### S030 — Data Protection on Removal

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S030-AC01–AC05 focused local evidence passed.
- **Implementation:** one impact preview reports local records, schema history, update recovery points, releases and dependent applications; the application boundary adds authenticated attachment count. Disable/retention remains the default. Explicit purge requires disabled app, no dependencies, attachments handled separately, explicit confirmation and a complete verified workspace archive. Purge rechecks the reviewed record count and deletes business records in one SQLite transaction, retaining schemas/package/version/recovery history.
- **Changed paths:** store, application service, attachment service/store and new S030 test; exact paths listed in acceptance report.
- **Focused results:** S030 removal protection 3/3; direct S020 archive/restore regression 4/4; analyzer clean; five-file formatter clean; diff check clean. Distinct total 7 passed, 0 failed, 0 skipped. Evidence under `docs/evidence/stage030/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted S030/S020 Windows requests [#18](https://github.com/abedkilany/Ventio/issues/18) include exact commands, prerequisites, checkpoint SHA, paths and expected results.
- **Limitations/later obligations:** S031 must provide the lifecycle UI and call this policy, preserve business data on uninstall, and handle pending commands/dependency graph; it must not duplicate purge logic. Attachments cannot be purged as part of this operation and must be managed through their record-scoped flow; full workspace backup includes them.
- **Stage checkpoint:** `1ff2282231073475cda6965ed53f1aae79af722d` (`feat(stage030): protect local data on removal`), pushed.

### S031 — Application Removal

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S031-AC01–AC06 passed focused Linux acceptance.
- **Implementation:** schema v24 installation-state migration; uninstall disables access and removes the app from the installed catalog while preserving metadata, schemas and records; compatible package import reinstalls the retained app as a draft; dependencies block uninstall; pending Host commands block Studio flow. Explicit record purge delegates to S030's verified archive-and-purge service.
- **Changed paths:** local extension store/models, local application service, Extension Details, restore compatibility and focused migration/store/UI tests; full paths in the acceptance report.
- **Focused results:** S031 store 2/2; pending-command Studio 1/1; v21→v24 migration 1/1; direct S020 restore regression 4/4; analyzer clean; eight-file formatter clean; diff check clean. Distinct tests: 8 passed, 0 failed, 0 skipped. Evidence: `docs/evidence/stage031/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; commands and expected assertions at [#19](https://github.com/abedkilany/Ventio/issues/19).
- **Limitations/later obligations:** S030 remains owner of data purge policy; verify Windows catalog/reopen/migration behavior at issue #19. The changed S020 restore test is a focused regression only, not a comprehensive restore rerun.
- **Stage checkpoint:** `63bb278fe6453ef20a0a168388091ecd35a8663b` (`feat(stage031): implement safe application uninstall`), pushed.


### S032 — Customization Import/Export

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S032-AC01–AC06 passed focused Linux acceptance.
- **Implementation:** added canonical versioned customization envelope with provenance, module/version/base digest, strict metadata-only overlay validation and package checksum; pure preview import checks exact base compatibility and returns a merged declarative package. No base or SQLite changes occur on failed conflict validation, and business records are excluded. Service API is exposed for app flows; S033 owns independent overlay persistence/activation.
- **Changed paths:** `local_customization_package.dart`, LocalApplicationService, package barrel export, focused SQLite acceptance test; complete paths are listed in the report.
- **Focused results:** 3/3 tests passed; analyzer clean; three-file formatter check clean; diff check clean. Evidence under `docs/evidence/stage032/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted request at [#20](https://github.com/abedkilany/Ventio/issues/20).
- **Limitations/later obligations:** package checksum is an integrity check, not a signature. Import currently previews a merged package; S033 will persist and manage overlays independently to preserve base bytes and support disable/rebase.
- **Stage checkpoint:** `b8c40ce40032cd0ac1d855cfadde0d0cbaf6d4af` (`feat(stage032): add canonical customization packages`), pushed.


### S033 — Application Extension and Inheritance

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S033-AC01–AC06 passed focused Linux acceptance.
- **Implementation:** schema v25 stores canonical overlays separately; enabled overlays compose deterministically into effective runtime DocTypes and field validation without modifying the installed base. Studio supports JSON import/export and enable/disable. Duplicate fields and competing presentation overrides fail explicitly. Base edits and upstream updates are blocked while overlays are active; all retained overlays rebase atomically after the base update.
- **Changed paths:** local extension store/model, customization package/service, Extension Details, restore compatibility and focused acceptance/migration tests; report lists full paths.
- **Focused results:** S033 4/4; direct S032 package 3/3; S031 store 2/2 and Studio 1/1; v21→v25 migration 1/1; S020 restore 4/4; analyzer clean; eight-file formatter and diff check clean. Distinct current run 15 passed, 0 failed, 0 skipped; prior stage totals are unchanged.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted issue [#21](https://github.com/abedkilany/Ventio/issues/21).
- **Limitations/later obligations:** application updates require overlays to be disabled then explicitly rebased; unsafe mappings/conflicts block the whole transaction. Recheck role-based effective field permissions after S045. S020 restore now supports schema v25.
- **Stage checkpoint:** `afa3dcbe1b29f0624b91596ee8faa2f4df9dd2ce` (`feat(stage033): add safe application overlays`), pushed.


### S035 — Application Templates

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S035-AC01–AC05 passed focused Linux acceptance.
- **Implementation:** maintained declarative inventory starter; distinct Studio template selector creates package-validated DRAFT applications with remapped module/permission/localization identity. No records, credentials or implicit dependencies. Instances use the normal S025 installation/serializer path.
- **Changed paths:** template catalog, LocalApplicationService, Extension Studio and acceptance test; full paths in report.
- **Focused results:** 3/3 passed; analyzer clean; five-file formatter clean; diff check clean. Evidence under `docs/evidence/stage035/2026-11-29/`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; targeted issue [#22](https://github.com/abedkilany/Ventio/issues/22).
- **Limitations/later obligations:** one maintained starter is currently available; adding further definitions uses the same validated catalog API. S036 clones user packages independently of template instantiation.
- **Stage checkpoint:** `411a79a315c78665c033eed076d692aaf5862325` (`feat(stage035): add reusable application templates`), pushed.

### S036 — Application Cloning

- **Status:** `IMPLEMENTED_WINDOWS_PENDING`; S036-AC01–AC05 passed focused Linux acceptance.
- **Implementation:** clone preview and creation APIs validate a distinct target identity, remap application/DocType/field namespaces and localization/permission identifiers, preserve stable in-package relationship targets and external dependency constraints, and revalidate the full package before transactional persistence as a DRAFT. Business records are excluded. Clone preview explicitly reports separately stored S032/S033 overlays for transfer through their managed flow.
- **Changed paths:** `packages/ventio_native_client/lib/src/application_manager/local_application_cloning.dart`, `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`, `packages/ventio_native_client/lib/ventio_native_client.dart`, and `packages/ventio_native_client/test/application_manager/stage036_application_cloning_test.dart`.
- **Focused results:** from `packages/ventio_native_client`: `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage036_application_cloning_test.dart --reporter expanded` — exit 0, 3 passed, 0 failed, 0 skipped; `/workspace/.tools/flutter/bin/flutter analyze --no-pub` — exit 0, no issues; `/workspace/.tools/dart/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_cloning.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/ventio_native_client.dart test/application_manager/stage036_application_cloning_test.dart` — exit 0, 5 formatted, 0 changed; `git diff --check` — exit 0, clean. Evidence: `docs/evidence/stage036/2026-11-29/focused-results.txt`.
- **Windows:** `WINDOWS_VERIFICATION_PENDING`; issue [#23](https://github.com/abedkilany/Ventio/issues/23) records prerequisites, exact commands, expected assertions and source/test paths for Windows clone-flow, SQLite reopen and acceptance verification.
- **Limitations/later obligations:** customization overlays are not silently copied into the cloned base and must be moved through S032/S033; business data is intentionally excluded. Windows checks remain pending. No comprehensive regression or Windows execution was started in this mission.
- **Stage checkpoint:** `2708acad1c5486aa0407392512192f3a0c295372` (`feat(stage036): add safe application cloning`), pushed.
