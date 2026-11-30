# R001 — Current State Architecture Audit

**Repository:** abedkilany/Ventio  
**Assigned baseline:** f54bb2ba02dee45653b1c0eb021d4166907d518e  
**Reference:** main at assignment  
**Planning branch:** codex/architecture-r001-r002  
**Method:** read-only Git, source, manifest, workflow, test, acceptance-report, and progress-ledger inspection. No tests, analyzers, format checks, builds, or Actions were run.

## 1. Executive assessment

Ventio is a set of Dart packages with a clear top-level dependency direction and a Flutter native client. The normal local product path is a Windows-first standalone app using a local SQLite workspace. Host, Host API, PostgreSQL, pairing, synchronization, and command-receipt code remain present as a separate, dormant or explicitly selected distributed path. This boundary is documented and reflected in main(): without --host-setup the app selects an in-memory command queue and enforces local identity; with the explicit Host path it enables the retained Host workflow.

The package graph is acyclic by manifest and a read-only textual import scan found no relative Dart import/export cycles. Core does not import Flutter or a database driver. The main maintainability problem is inside the native client: one 7,314-line LocalExtensionStore class owns identity, authorization, schema setup/upgrades, extension lifecycle, package import/export, migrations, records, relationships, numbering, Host compatibility state, and transaction execution. UI crosses these boundaries through that store. Large UI part groups share one Dart library and one private namespace; the 2,742-line dynamic-record runtime is a part of the Extension Studio library. The current part layout organizes text but does not create independent modules.

The best first extraction is a transaction-preserving decomposition behind the existing LocalExtensionStore API. The best next UI extraction is the runtime library from Extension Studio, followed by independently owned builder and storage areas after shared contracts are frozen. Splitting Core metadata solely because it is 2,011 lines is not justified: field, child, DocType, migration, validation, and registry types form one serialized schema model with mutual references. Keep it one Core schema module and preserve its barrel/API until evidence supports a safe internal split.

This is a structural audit, not runtime proof. The retained 2026-11-30 Linux evidence has an unresolved standalone local-record deletion result; the evidence could not identify a production defect versus an attachment-service test harness issue. Keep it open for authorized diagnosis, not as an architectural move. S013 remains broader than current calculations; S020's real Windows executable restore and live-process lock checks remain open.

## 2. Baseline and governing evidence

Checkout HEAD, origin/main, and assigned SHA were f54bb2ba02dee45653b1c0eb021d4166907d518e. This commit descends from the 2026-11-30 merge checkpoint 1d54f462ef7a7bdc76cf3b8ddfa36b4698d21eed and contains the two later policy/documentation commits. The checkout was clean before creating the planning branch.

The owner-approved Architecture Charter and Local Stage Verification Policy govern this work. The target is a pragmatic modular monolith, not an approved directory tree. Keep one Windows Flutter app and one authoritative local workspace; add no package, database, framework, or dependency just to reorganize code. Preserve behavior, serialization, and transaction boundaries. Verification is deferred to one explicitly authorized task-wide acceptance batch after integration.

ARCHITECTURE_V1_2.md is explicitly historical and superseded for the current product direction. Enduring constraints include English-first built-in content, stable identifiers, data-only extension packages, and no arbitrary executable extensions. Its Host-authoritative design does not authorize expansion of the standalone product.

The roadmap has 122 numbered capabilities: 99 local, 23 deferred, plus separate foundation S000. Local order is S001–S018, S021–S025, S019–S020, S026–S033, S035–S045, S034, S046–S098, S101. S034 remains after S045. S099, S100 and S102–S122 remain deferred. This mission creates no stage or acceptance credit.

### Evidence record conflicts for Project Lead reconciliation

The checkout and remote main are f54bb2b, while progress-data.json records remote main 1d54f46 and a pre-policy snapshot. Do not silently rewrite that central record from this planning branch. It also lists an open S017 issue saying package installation bypasses migration history; current source calls _validateMigrationHistory, _migrateLocalRecords, and _recordSchemaMigrations in both package installation and DocType save. The dashboard also lists report/print concurrency and preview/save issues as open; current report/print reads and writes use _runLocalWriteTransaction and package preview checks migration history. These source observations do not prove all lifecycle parity or eliminate multi-process races. Report the discrepancy; do not declare the central issues closed here.

## 3. Package dependency graph

~~~mermaid
flowchart LR
  Core[ventio_core\nPure Dart contracts and metadata]
  Pg[ventio_postgres\nPostgreSQL adapter]
  Host[ventio_host\nDurable command processor]
  Api[ventio_host_api\nHTTP identity recovery]
  Native[ventio_native_client\nFlutter and local SQLite]
  Core --> Host
  Pg --> Host
  Core --> Api
  Host --> Api
  Pg --> Api
  Core --> Native
  Host -. dev only .-> Native
  Api -. dev only .-> Native
  Pg -. dev only .-> Native
~~~

Manifest evidence: ventio_core depends only on cryptography and has no Flutter, SQLite, Host, or database dependency. ventio_postgres depends on postgres and crypto. ventio_host depends on Core, Postgres, postgres, and crypto. ventio_host_api depends on Core, Host, Postgres, postgres, crypto, and ffi. Native runtime dependencies are Flutter, Core, SQLite/path/platform plugins, crypto, ffi, pdf, printing, and win32; Host packages are dev dependencies for integration/compatibility suites. The native runtime uses its own transport to reach an optional Host; it does not link the server package at runtime.

The package graph is acyclic. A textual scan found no relative Dart import/export cycles; this is not analyzer evidence. It does not make package-internal src imports supported public APIs. Core and Native barrel exports are broad: Core exports many contracts; Native exports store, transport, screens, synchronization, and a test transport fixture.

## 4. Scoped source inventory

### Package and test scope

| Package | Production Dart source | Test/fixture source | Role |
|---|---:|---:|---|
| ventio_core | 22 lib files / 7,411 lines; 2 demos / 99 lines | 4 / 4,541 lines | Pure Dart contracts, metadata, validation, prototype Host and extension operations |
| ventio_native_client | 84 lib files / 54,411 lines; one app entry | 75 unit/widget/harness / 37,047 lines; 11 integration / 3,134 lines | Windows-first Flutter app, SQLite adapters, local workflows, retained Host client |
| ventio_host | 2 lib files / 1,485 lines | 1 integration harness / 670 lines | Durable Host command transaction and effects |
| ventio_host_api | 29 lib files / 10,292 lines; 8 binaries / 1,636 lines | 41 / 25,622 lines | Development API, auth, identity, admin, recovery, Windows operations |
| ventio_postgres | 3 lib files / 263 lines; one migration binary / 32 lines | 2 / 320 lines | Migration runner and scoped PostgreSQL adapter |

The path-level first-party Dart inventory is in Appendix A. Affected test files and assertions are enumerated in 04_FILE_MIGRATION_MAP.md. No test or fixture is proposed for deletion or weakening.

### Package responsibility and public surface

| Package | Important files and symbols | Public compatibility surface | Persistence/security boundary |
|---|---|---|---|
| ventio_core | contracts.dart: ContractError, CommandDefinition, ModuleManifest, Capability, CommandEnvelope, CommandReceipt; metadata.dart: FieldDefinition, ChildDocTypeDefinition, FieldCalculationDefinition, DocTypeDefinition, DocTypeMigration, DocTypeRegistry; ExtensionBundle, permissions, ExactDecimal, business operations, report/print metadata | ventio_core.dart exports contracts/schema types; JSON names, IDs, validation codes and constructors are used by Native and Host | Pure Dart data/validation; does not itself authorize database access |
| ventio_native_client | main.dart/VentioClientApp, LocalExtensionStore, LocalWorkspaceService, LocalApplicationService, LocalCommandQueue, WorkspaceStore, attachment/backup services, Builder/runtime | ventio_native_client.dart exports store, UI, Host transport and synchronization APIs; tests also import lib/src directly | Local session, permissions, SQLite and files; Host receipts are separate authority |
| ventio_host | DurableCommandHost | ventio_host.dart | Postgres transaction, idempotency, command effects, receipt/audit/outbox |
| ventio_host_api | HostApi, PersistentTokenAuthenticator, PersistentCommandExecutor, IdentityAdministration, RecoveryAuthority, PostgresWave2Gateway | ventio_host_api.dart and operational bin entrypoints | HTTP/auth, Postgres authorization, protected Windows files/DPAPI, recovery witness and admin |
| ventio_postgres | PostgresMigrationRunner, PostgresRecordRepository | ventio_postgres.dart | SQL migrations/checksums and Postgres persistence; Host remains authority |

### Native responsibility inventory

| Path/group | Symbols, responsibility and coupling |
|---|---|
| lib/main.dart (691 lines) | main() selects mode, holds process lock, recovers restore, opens queue/store, installs diagnostics handling, builds app and owns Host/local startup/sign-in lifecycle. Effective composition root mixed with app state and failure UI. |
| lib/src/application_manager/local_extension_store.dart + five parts | 7,314-line LocalExtensionStore; open/schema, owner/auth/session/permissions, Host profile/denial state, extension package/lifecycle, DocTypes/migrations, report/print metadata, numbering, records/relationships/hierarchy, Host projections/receipts, and transaction retry. Parts: models, validation, constraints, relationships, numbering. |
| lib/src/application_builder/extension_studio_page.dart + parts | ExtensionStudioPage, Studio shell, DocType builder/editors, extension details/preview, Host dialogs, local sandbox, report/print editors, shared widgets. Seven part files share one library. |
| lib/src/application_runtime/parts/dynamic_record_pages.part.dart | DynamicRecordFormPage, DynamicRecordDetailsPage, DynamicRecordConflictPage; form validation/save, child grid, Host queue/conflict, relationships, attachments and print. At 2,742 lines it is part of the Builder library. |
| lib/src/platform/workspaces/workspace_page.dart + parts | WorkspacePage, views, metadata customization and import. Four parts; workspace_home.part.dart is 1,923 lines and mixes local workspace UI with retained Wave 2 paths. |
| lib/src/platform/applications/local_application_service.dart | Broad app facade over store, package/lifecycle/schema/record, backup/restore, attachment and diagnostics behavior. |
| lib/src/platform/workspaces/local_workspace_service.dart | Narrow identity/setup/sign-in/sign-out facade with diagnostic observation. |
| lib/src/database/app_database.dart | Backend selection, support path, DB factory, queue/store open helpers, standalone in-memory queue. It constructs concrete repositories, mixing infrastructure and composition. |
| lib/src/database/local_command_queue.dart | Separate durable Host queue, v3, immutable Core envelope checks, authoritative receipt status. Standalone deliberately uses an in-memory queue. |
| lib/src/database/workspace_store.dart | Separate Host-scoped Wave 2 database, v3, drafts/cache/operations/jobs; not the standalone workspace. |
| lib/src/database/queued_record_reconciliation.dart | Applies queue receipts to local projections; must preserve command identity and Host authority. |
| lib/src/platform/attachments/* | LocalAttachmentStore owns attachment metadata/files; LocalRecordAttachmentService derives scope and authorization from LocalExtensionStore; panel is UI. Delete/cleanup is a cross-store journal/recovery sequence. |
| lib/src/platform/backup/* | Consistent backup manifest/hashes/snapshot, file inclusion and restore recovery; restore coordinates support locks and owner reconfiguration. |
| lib/src/diagnostics/* | LocalDiagnosticsStore, operations/events and performance probe; best effort and must not block app use. |
| lib/src/application_runtime/print_format_renderer.dart | Renders bounded Core print format metadata to PDF, including optional Windows fonts. |
| lib/src/host/* and lib/src/synchronization/* | Retained credentials, TLS transport, identity, pairing, sync, admin/readiness/setup/Windows operations. Dormant in default standalone startup. |
| lib/src/platform/{appearance,localization,navigation,onboarding,system_settings,workspaces} | Shell/theme, English-first static catalog, navigation/gate, local settings and workspace features. native_english_messages.dart (1,804 lines) is cohesive static data. |
| lib/src/administration/* | Owner sign-in/settings and retained Host account/device/role/diagnostic screens. Several large screens are cohesive workflows. |
| lib/ventio_native_client.dart and host_credentials_flutter.dart | Public exports/plugin boundary; preserve during moves. |

### Other first-party source groups

| Source group | Responsibility inventory |
|---|---|
| Core lib/src | account_password (password policy); bootstrap and bin demos (prototype); business_operations (bounded effects); contracts; customization; data_transfer; exact_decimal; extension_bundle/commands; host (in-memory prototype); installation; localization; management_contracts; metadata; modules; permissions; platform_administration; print_format_metadata; report_metadata; safe_text_pattern; workspace; ventio_core barrel. |
| Host lib | durable_command_host.dart and ventio_host.dart; command processor imports Core and postgres directly. |
| Host API lib | accounts/authentication/command validation; credential/device/role/user/pairing administration; extension package/review/record gateways; host_api routing; identity and persistence; Postgres connections/executor/document numbers; management; private files/Windows DPAPI; RecoveryAuthority; Wave 2 gateway; Windows operations; public barrel. Eight binaries provide local Host, bootstrap/admin and trusted Windows operations. |
| Postgres lib/bin | migration_runner, record_repository, export barrel, migrate command. |
| Configuration | Per-package pubspecs/lockfiles. Native workflow pins Flutter 3.44.1 and uses Windows for native acceptance; full-verification entrypoint is manual. Existing test runners and stage evidence refer to current paths. |

## 5. Concentration and shared-library analysis

| Hotspot | Combined responsibilities | Legitimately cohesive | Boundary and safe direction |
|---|---|---|---|
| LocalExtensionStore (7,314 lines) | Open/close, schemas/migrations; local identity/session/permissions; Host gates/profiles/denials; extension CRUD, bundle import/export, customizations, dependencies/releases/update/rollback; DocType preview/save/migrate/history; reports/print; numbering; record CRUD/query/hierarchy/relationships/Host projections; write queue/transactions | One SQLite store and atomic writer. Schema/version/history/record/numbering changes can be one invariant and transaction. | Class is both writer owner and all feature API. Split behind facade and a single transaction coordinator. First map SQL read/write sets and transaction enlistment. No separate DB handle per module. |
| Store parts | models; validation; constraints; relationships; numbering | Several are coherent sub-responsibilities. | All share library-private table/session/transaction state. More parts would not reduce coupling. New libraries need internal typed ports and shared transaction context. |
| Extension Studio (root + parts, about 10,225 lines) | Shell, builder, lifecycle/preview, Host dialogs, sandbox, report/print, widgets | One authoring flow and small shared widgets can stay together. | Shared private scope mixes Builder, runtime, Host UI and lifecycle; imports database, Host/sync, attachments, diagnostics, shell and PDF rendering. Split by use case and service contracts. |
| Dynamic record pages (2,742 lines) | Form/details/conflict, validation, child grid, save, queue/conflict, relationship, attachment, print | These three screens form one bounded runtime presentation module. | File path says application_runtime but part-of makes it Builder library. Move to independent library with typed runtime services. |
| Core metadata.dart (2,011 lines) | Fields/child schemas/calculations/references/cross-field rules/numbering/unique/hierarchy/DocType/migrations/registry | One serialized schema contract with mutually referring models and shared validation. | Large does not prove poor cohesion. Keep one Core Schema Contracts module; preserve barrel/JSON/error behavior. A split needs dependency proof, not a line threshold. |
| WorkspacePage parts | Workspace UI, remote Wave 2 views/import/metadata/job paths and local shell integration | One workspace destination is a coherent presentation area. | Local and deferred paths are mixed. Keep unchanged in first wave; avoid pulling deferred operations into standalone startup. |
| main.dart (691) and app_database.dart (97) | Lock/restore/mode/DB opens/diagnostics/app state. DB adapter also constructs repositories. | One composition root and restore-before-open sequence are right. | Move construction to a thin composition module; app_database should own platform factory/path, not feature repository construction. |
| LocalApplicationService (666) | Delegates package/lifecycle/schema/record/backup/attachment and diagnostics | Facade is useful and may remain public compatibility boundary. | Add narrower internal use cases; migrate callers gradually, keeping existing facade first. |
| host_api.dart (2,498), Host setup pages | HTTP routing across identity/package/recovery/admin/Wave 2 | Legacy operational service | High security/coordination risk and outside standalone refactor. Preserve path and contracts; exclude R003. |
| English catalog (1,804), device page (1,835), Host setup page (1,597) | Static English data; cohesive device admin; cohesive setup workflow | Each has a broad coherent purpose. | Retain; line count alone is not a split reason. |

### Dart parts and private access

Extension Studio declares parts studio_shell, host_dialogs, extension_details, doctype_builder, dynamic_record_pages, reports_and_widgets and local_sandbox. The runtime file is under application_runtime but declares part of application_builder/extension_studio_page.dart. LocalExtensionStore declares five parts; WorkspacePage declares four. Private identifiers are visible across each whole part library. This aids one-screen collaboration but prevents independent module tests and ownership. Do not make private state public just to move files; pass explicit immutable state and typed collaborators.

## 6. Persistence, lifecycle and security boundaries

1. LocalExtensionStore owns the business database. Schema creation/upgrades, local authorization/session state, _runLocalWriteTransaction, process-local write serialization and SQLITE_BUSY/LOCKED retries converge there. Preserve one transaction for related extension/schema/record changes and revalidate inside it.
2. app_database selects sqflite native on Android/iOS and FFI on Windows/Linux/macOS, resolves support path, accepts absolute VENTIO_APP_SUPPORT_DIRECTORY, and constructs repositories. Keep it from becoming a service locator.
3. LocalCommandQueue is another SQLite DB, schema v3, with authoritative Host receipt state; standalone opens it in memory. WorkspaceStore is a separate Host-scoped v3 DB for Wave 2 drafts/cache/jobs. Attachments use metadata DB plus managed files. “One authoritative local workspace” does not mean one SQLite file in every retained mode.
4. Local owner identity/permissions are enforced in store methods, not just UI. LocalExtensionStore keeps LocalWorkspaceSession in memory. LocalRecordAttachmentService derives scope from that session and re-reads the current LOCAL_ONLY record for each file operation. Host field masks/receipts are a separate authority.
5. Attachment deletion journals intent before the record transaction, then removes attachment metadata/files or leaves recoverable cleanup. Backup/restore coordinates support locks, files, checksums, staging and restored-owner reconfiguration; preserve crash ordering.
6. Startup obtains an exclusive process lock, recovers interrupted restore, handles explicit restore args, selects standalone or --host-setup, then opens stores and Flutter. Reordering risks partially restored/mixed state.
7. DurableCommandHost processes idempotent Postgres transactions; HostApi/persistent_identity compose HTTP, credentials, identity, gateways and recovery. None is part of default local startup.

## 7. Tests, fixtures and evidence

There are 75 Native test/harness files, 11 Native integration files, 4 Core test files, 1 Host integration harness, 41 Host API/security/recovery files, and 2 Postgres files. Core test/all_tests.dart is an executable harness, not a dart test suite. Native CI pins Flutter 3.44.1, frozen lockfile resolution, contract/localization checks, format/analyze, isolated Windows acceptance and Debug builds; workflow entrypoints are manual/reusable under the owner policy.

Store consumers include test/application_manager/extension_store_test.dart; S009–S014; S021–S025; S028–S033; S035–S036; package preview/version UI suites; test/database/local_transaction_safety_test.dart; test/platform/standalone_foundation_test.dart; attachment/backup/restore suites; and Builder/database/attachment/platform integration suites. DocTypeBuilderPage/DynamicRecordFormPage are used by extension_studio_test.dart, extension_builder_app_test.dart, and focused S010/S012 tests. LocalApplicationService, LocalWorkspaceService and restore have service/foundation tests. Core all_tests.dart and wave2_contracts_test.dart protect public Core contracts; Host/Host API tests are compatibility consumers if those contracts move.

Historical evidence, not rerun here:

- docs/evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md records 522 Native cases passed, 2 allowed Host/Postgres skips, Windows SQLite/Builder integration, Core CI, format/analyzer and Windows/Android Debug on 1d54. That tree is an ancestor of f54; subsequent commits are policy/docs only.
- docs/evidence/integration-mission/2026-11-30/linux-failure-triage.md records Linux at 513 passed, 8 failed, 3 skipped. Fixture/navigation/environment failures got focused outcomes; a 360×800 layout issue was corrected. Standalone Builder deletion remains unresolved with no root cause.
- docs/wave2/WAVE_2_SCOPE_AND_ACCEPTANCE.md and WAVE_2_B_FINAL_ACCEPTANCE.md preserve Wave 2 contracts and physical/production gates; they do not override standalone scope.
- docs/B04_ARCHITECTURE_REVIEW.md and ADR-009–ADR-012 are evidence, not new feature authority. ADR-012 does not narrow current S013.

All proposed checks remain NOT_RUN. Preserve S013, S020, local delete and integrated acceptance reviews as open obligations.

## 8. Findings and open questions

### Confirmed

- Standalone and explicit Host startup are separate in main(); standalone uses an in-memory command queue.
- LocalExtensionStore combines domain responsibilities with session/permission and transaction ownership.
- Builder/workspace part groups share private scope; runtime screens are part of Builder.
- LocalApplicationService is broad and wraps diagnostics around store plus file workflows.
- Core metadata is schema data/validation, not a database module.
- Package dependencies are acyclic; Host packages are Native dev dependencies.
- JSON fields, enums, command/error codes, SQLite schema versions/order, IDs, exports and path-based tests are compatibility constraints.
- S013, S020, local deletion and remaining integrated reviews are not closed by structural work.

### Hypotheses for R003 validation

- Focused internal repositories can reduce LocalExtensionStore ownership behind its API if one transaction coordinator enlists all writes.
- Builder/runtime can become separate libraries with current DTOs and service methods; private cross-part references must be inventoried and replaced with constructor contracts.
- DB factory/path can be separated from repository construction without changing runtime behavior.
- LocalApplicationService can remain a facade while narrower use cases take ownership.

### Unresolved

- Which store domains can be separated after mapping every SQL read/write set and transaction enlistment, especially migration, numbering, hierarchy, package installation, and receipt reconciliation?
- What minimal internal transaction context permits one sqflite Transaction across repositories without exporting raw Database or allowing nested commit?
- Which lib/src imports are de facto public beyond the in-repo tests/barrels?
- How should the lead reconcile stale progress snapshot/issues against f54 source and later evidence?
- What causes the existing local Builder delete assertion to leave a persisted row? This is a functional investigation, not an architectural assumption.

## Appendix A — production Dart inventory counts

The complete package/path listing is represented by the scoped group inventory above and this count: Core lib/bin 24 files; Native lib 84; Host lib 2; Host API lib/bin 37; Postgres lib/bin 4. Line counts include comments/whitespace and are not split criteria.


### Appendix A1 — file-level production inventory

Paths and line counts are from the assigned checkout. The symbol column records top-level declared types where present; package directory and filename describe the responsibility.

| Package/path | Lines | Principal declared types |
|---|---:|---|
| packages/ventio_core/lib/src/account_password.dart | 55 | AccountPassword |
| packages/ventio_core/lib/src/bootstrap.dart | 46 | MaintenancePrototype |
| packages/ventio_core/lib/src/business_operations.dart | 411 | BusinessOperationDefinition, OperationEffectDefinition, OperationValueDefinition |
| packages/ventio_core/lib/src/contracts.dart | 608 | ContractError, CommandDefinition, ModuleManifest, Capability, CommandEnvelope, CommandReceipt |
| packages/ventio_core/lib/src/customization.dart | 301 | MetadataCustomization |
| packages/ventio_core/lib/src/data_transfer.dart | 267 | StructuredCsv, ImportPreviewRow |
| packages/ventio_core/lib/src/exact_decimal.dart | 88 | ExactDecimal |
| packages/ventio_core/lib/src/extension_bundle.dart | 825 | ExtensionBundle |
| packages/ventio_core/lib/src/extension_commands.dart | 351 | ExtensionRecordCommand, ExtensionBusinessOperationCommand |
| packages/ventio_core/lib/src/host.dart | 357 | TrustedCommandBinding, StoredRecord, _JournalEntry, _HostState, InMemoryHost |
| packages/ventio_core/lib/src/installation.dart | 70 | DeclarativeModuleInstaller |
| packages/ventio_core/lib/src/localization.dart | 111 | EnglishCatalog |
| packages/ventio_core/lib/src/management_contracts.dart | 705 | ManagementHealthState, ManagementComponent, ManagementComponentHealth, HostReadinessSnapshot, ManagementApiError, ManagementDiagnosticEvent, ManagementDiagnosticCategory, ManagementDiagnosticSeverity |
| packages/ventio_core/lib/src/metadata.dart | 2011 | FieldDefinition, ChildDocTypeDefinition, FieldCalculationDefinition, DocTypeReferenceValue, CrossFieldValidationRule, DocumentNamingSeries, UniqueConstraintDefinition, HierarchyDefinition |
| packages/ventio_core/lib/src/modules.dart | 122 | ModuleRegistry |
| packages/ventio_core/lib/src/permissions.dart | 95 | PrincipalScope, Principal |
| packages/ventio_core/lib/src/platform_administration.dart | 113 | BackupPolicy |
| packages/ventio_core/lib/src/print_format_metadata.dart | 207 | PrintFormatBlockDefinition, PrintFormatDefinition |
| packages/ventio_core/lib/src/report_metadata.dart | 247 | ReportAggregateDefinition, ReportDefinition |
| packages/ventio_core/lib/src/safe_text_pattern.dart | 229 | SafeTextPattern, _PatternRepetition, _PatternAtom, _LiteralCharacterMatcher, _AnyCharacterMatcher, _CharacterClassMatcher, _CharacterRange |
| packages/ventio_core/lib/src/workspace.dart | 165 | SavedRecordView |
| packages/ventio_core/lib/ventio_core.dart | 27 | entrypoint/helpers |
| packages/ventio_core/bin/maintenance_demo.dart | 34 | entrypoint/helpers |
| packages/ventio_core/bin/two_module_demo.dart | 65 | entrypoint/helpers |
| packages/ventio_host/lib/src/durable_command_host.dart | 1480 | ExtensionBundleAuthorization, DurableCommandHost, _RejectedCommand |
| packages/ventio_host/lib/ventio_host.dart | 5 | entrypoint/helpers |
| packages/ventio_host_api/lib/src/accounts.dart | 204 | AccountException, PostgresAccounts |
| packages/ventio_host_api/lib/src/authentication.dart | 101 | AuthenticatedSession, OpaqueToken, DevelopmentCredential, DevelopmentTokenAuthenticator |
| packages/ventio_host_api/lib/src/command_validation.dart | 64 | entrypoint/helpers |
| packages/ventio_host_api/lib/src/credential_reissue.dart | 473 | WindowsCredentialReissueCipher, CredentialReissueException, TrustedCredentialReissueGateway, IdentityCredentialReissueGateway |
| packages/ventio_host_api/lib/src/device_administration.dart | 337 | PostgresIdentityDeviceAdministrationGateway, IdentityDeviceAdministrationException |
| packages/ventio_host_api/lib/src/extension_package_administration.dart | 132 | ExtensionPackageAdministration |
| packages/ventio_host_api/lib/src/extension_packages.dart | 71 | entrypoint/helpers |
| packages/ventio_host_api/lib/src/extension_records.dart | 46 | entrypoint/helpers |
| packages/ventio_host_api/lib/src/host_api.dart | 2498 | HostApi, _ApiError, _PairingRedeemRateLimiter, _PairingAttemptWindow |
| packages/ventio_host_api/lib/src/identity_administration.dart | 413 | InitialHostAdministratorCredential, IdentityAdministration |
| packages/ventio_host_api/lib/src/identity_store.dart | 222 | ResolvedExtensionCommand, PostgresIdentityStore |
| packages/ventio_host_api/lib/src/management.dart | 307 | PostgresHostReadinessProvider, ManagementDiagnosticBuffer, ProtectedManagementDiagnosticLog |
| packages/ventio_host_api/lib/src/pairing_administration.dart | 490 | IdentityPairingCreateResult, PairingCreateTimings, PostgresIdentityPairingGateway, IdentityPairingException |
| packages/ventio_host_api/lib/src/persistent_identity.dart | 1022 | PersistentTokenAuthenticator, PersistentCommandExecutor, PostgresExtensionRecordQueryGateway, PostgresExtensionReportQueryGateway, _ReportGroupState |
| packages/ventio_host_api/lib/src/postgres_connections.dart | 21 | entrypoint/helpers |
| packages/ventio_host_api/lib/src/postgres_document_numbers.dart | 55 | PostgresDocumentNumberAllocator |
| packages/ventio_host_api/lib/src/postgres_executor.dart | 50 | PostgresCommandExecutor |
| packages/ventio_host_api/lib/src/postgres_extension_package_review.dart | 247 | PostgresExtensionPackageReviewGateway, ExtensionPackageReviewException |
| packages/ventio_host_api/lib/src/postgres_extension_packages.dart | 282 | PostgresExtensionPackageGateway |
| packages/ventio_host_api/lib/src/private_files.dart | 211 | PrivateFiles |
| packages/ventio_host_api/lib/src/private_files_windows.dart | 141 | WindowsPrivateFileFailure, WindowsPrivateFiles |
| packages/ventio_host_api/lib/src/recovery_authority.dart | 960 | RecoveryMutationTimings, RecoveryMutationOutcomeUnknown, RecoveryAdmissionUnavailable, RecoveryAuthorityBusy, SchemaUpgradeAdmissionDiagnostic, RecoveryAuthority |
| packages/ventio_host_api/lib/src/role_administration.dart | 350 | PostgresIdentityRoleAdministrationGateway, IdentityRoleAdministrationException |
| packages/ventio_host_api/lib/src/trusted_windows_pairing.dart | 175 | TrustedWindowsPairing, TrustedWindowsPairingException, TrustedWindowsPairingGateway |
| packages/ventio_host_api/lib/src/user_administration.dart | 280 | PostgresIdentityUserAdministrationGateway, IdentityUserAdministrationException |
| packages/ventio_host_api/lib/src/wave2_platform.dart | 777 | PostgresWave2Gateway, Wave2JobWorker |
| packages/ventio_host_api/lib/src/windows_dpapi.dart | 154 | WindowsDpapi |
| packages/ventio_host_api/lib/src/windows_operations_delivery.dart | 177 | WindowsOperationsDelivery |
| packages/ventio_host_api/lib/ventio_host_api.dart | 32 | entrypoint/helpers |
| packages/ventio_host_api/bin/bootstrap_first_administrator.dart | 183 | entrypoint/helpers |
| packages/ventio_host_api/bin/development_host.dart | 113 | entrypoint/helpers |
| packages/ventio_host_api/bin/identity_admin.dart | 170 | entrypoint/helpers |
| packages/ventio_host_api/bin/local_host.dart | 471 | entrypoint/helpers |
| packages/ventio_host_api/bin/trusted_windows_credential_reissue.dart | 125 | entrypoint/helpers |
| packages/ventio_host_api/bin/trusted_windows_host_upgrade.dart | 358 | _UpgradeFailure |
| packages/ventio_host_api/bin/trusted_windows_owner_recovery.dart | 101 | entrypoint/helpers |
| packages/ventio_host_api/bin/trusted_windows_pairing.dart | 115 | entrypoint/helpers |
| packages/ventio_native_client/lib/host_credentials_flutter.dart | 7 | entrypoint/helpers |
| packages/ventio_native_client/lib/main.dart | 691 | _UiRenderFailureFallback, VentioClientApp, _VentioClientAppState, _ProbeNavigatorObserver |
| packages/ventio_native_client/lib/src/administration/account_sign_in.dart | 943 | AccountLoginSettingsPage, _AccountLoginSettingsPageState, AccountSignIn, AccountSignInPage, _AccountSignInPageState |
| packages/ventio_native_client/lib/src/administration/device_management_page.dart | 1835 | DeviceManagementPage, _DeviceManagementPageState, _TrustedPairingPermissionsDialog, _TrustedPairingPermissionsDialogState |
| packages/ventio_native_client/lib/src/administration/diagnostics_center_page.dart | 634 | DiagnosticExportHandler, DiagnosticsCenterPage, _DiagnosticsCenterPageState |
| packages/ventio_native_client/lib/src/administration/maintenance_request_page.dart | 370 | MaintenanceRequestPage, _MaintenanceRequestPageState, _NoticeCard |
| packages/ventio_native_client/lib/src/administration/platform_administration_page.dart | 292 | PlatformAdministrationRequest, PlatformAdministrationPage, _PlatformAdministrationPageState |
| packages/ventio_native_client/lib/src/administration/role_administration_page.dart | 653 | RoleAdministrationPage, _RoleAdministrationPageState, _RoleDialog, _RoleDialogState, _TextDialog, _TextDialogState |
| packages/ventio_native_client/lib/src/administration/users_permissions_page.dart | 942 | UsersPermissionsPage, _UsersPermissionsPageState, _AccountLoginDialog, _AccountLoginDialogState, _PermissionDialog, _PermissionDialogState |
| packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart | 153 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart | 4262 | DocTypeBuilderPage, _DocTypeBuilderPageState, _MigrationStepDialog, _MigrationStepDialogState, _FieldEditorDialog, _FieldEditorDialogState, _ChildDocTypeEditorDialog, _ChildDocTypeEditorDialogState |
| packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart | 1665 | LocalApplicationPreviewPage, _RemovalDisposition, ExtensionDetailsPage, _ExtensionDetailsPageState, ==, == |
| packages/ventio_native_client/lib/src/application_builder/parts/host_dialogs.part.dart | 499 | _HostConnectionValues, _HostConnectionDialog, _HostConnectionDialogState, _HostScopeDialog, _HostScopeDialogState, _HostApprovedPackageDialog, _HostApprovedPackageDialogState, _ExtensionBundleImportDialog |
| packages/ventio_native_client/lib/src/application_builder/parts/local_sandbox.part.dart | 187 | LocalSandboxPage, _LocalSandboxPageState |
| packages/ventio_native_client/lib/src/application_builder/parts/reports_and_widgets.part.dart | 1220 | _ExtensionFormValues, _ReportBuilderDialog, _ReportBuilderDialogState, _PrintFormatBuilderDialog, _PrintFormatBuilderDialogState, _ExtensionFormDialog, _ExtensionFormDialogState, _ExtensionCard |
| packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart | 2239 | ExtensionStudioPage, _ExtensionStudioPageState |
| packages/ventio_native_client/lib/src/application_manager/host_extension_packages.dart | 1321 | HostScopeGrant, HostSessionIdentity, HostSessionIdentityException, HostIdentityRole, HostIdentityRoleSnapshot, HostExtensionRecord, HostExtensionRecordPage, HostExtensionReportResult |
| packages/ventio_native_client/lib/src/application_manager/host_extension_review_page.dart | 310 | HostExtensionReviewPage, _HostExtensionReviewPageState |
| packages/ventio_native_client/lib/src/application_manager/local_application_cloning.dart | 117 | LocalApplicationCloneResult, LocalApplicationCloner |
| packages/ventio_native_client/lib/src/application_manager/local_application_templates.dart | 142 | LocalApplicationTemplate, LocalApplicationTemplateCatalog |
| packages/ventio_native_client/lib/src/application_manager/local_customization_package.dart | 142 | LocalCustomizationPackage |
| packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart | 7314 | LocalWorkspaceInfo, LocalSchemaChangePreview, LocalPackageUpdatePreview, LocalExtensionUpdateRecoveryPoint, LocalExtensionRollbackPreview, LocalExtensionRemovalImpact, LocalSchemaMigrationHistoryEntry, LocalExtensionRelease |
| packages/ventio_native_client/lib/src/application_manager/parts/extension_store_constraints.part.dart | 166 | _LocalExtensionConstraintEnforcement |
| packages/ventio_native_client/lib/src/application_manager/parts/extension_store_models.part.dart | 302 | ExtensionState, LocalExtension, LocalCustomizationEntry, RecordScope, HostConnectionProfile, LocalExtensionRecord, ExtensionStoreException, LocalRecordFieldPermissions |
| packages/ventio_native_client/lib/src/application_manager/parts/extension_store_relationships.part.dart | 581 | LocalRelationshipDefinition, LocalExtensionRelationships |
| packages/ventio_native_client/lib/src/application_manager/parts/extension_store_validation.part.dart | 97 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/application_manager/parts/local_numbering.part.dart | 470 | LocalNumbering |
| packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart | 2742 | DynamicRecordFormPage, _DynamicRecordFormPageState, DynamicRecordDetailsPage, _DynamicRecordDetailsPageState, DynamicRecordConflictPage, _DynamicRecordConflictPageState |
| packages/ventio_native_client/lib/src/application_runtime/print_format_renderer.dart | 221 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/database/app_database.dart | 97 | VentioPlatformTarget, LocalDatabaseBackend |
| packages/ventio_native_client/lib/src/database/local_command_queue.dart | 477 | HostCommandStatus, DuplicateCommandIdException, QueueEntry, LocalCommandQueue |
| packages/ventio_native_client/lib/src/database/queued_record_reconciliation.dart | 157 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/database/workspace_store.dart | 341 | WorkspaceStore |
| packages/ventio_native_client/lib/src/diagnostics/local_diagnostics.dart | 604 | LocalDiagnosticOperation, LocalDiagnosticOperationDetails, PendingPairingOperation, LocalDiagnosticsStore, LocalDiagnosticInput |
| packages/ventio_native_client/lib/src/diagnostics/performance_probe.dart | 98 | VentioPerformanceProbe |
| packages/ventio_native_client/lib/src/host/client_credential_reissue.dart | 455 | ClientCredentialReissueState, ClientCredentialReissueResult, ClientCredentialReissueException, ClientCredentialReissueClient |
| packages/ventio_native_client/lib/src/host/host_credentials.dart | 828 | HostCredentialVault, StagedHostCredentialReissue, PendingHostCredentialReissue, HostTrustedCertificate |
| packages/ventio_native_client/lib/src/host/host_device_management.dart | 921 | HostManagedDeviceState, HostManagedCredentialState, HostManagedCredential, HostManagedDevice, HostDeviceSnapshot, HostPairingCredential, HostRotatedDeviceCredential, HostDeviceManagementException |
| packages/ventio_native_client/lib/src/host/host_diagnostics.dart | 103 | HostDiagnosticsResult, HostDiagnosticsClient |
| packages/ventio_native_client/lib/src/host/host_lan_info.dart | 97 | HostLanEndpointInfo |
| packages/ventio_native_client/lib/src/host/host_operations_page.dart | 574 | HostOperationsPage, _HostOperationsPageState |
| packages/ventio_native_client/lib/src/host/host_operations_windows.dart | 71 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/host/host_organization_initializer.dart | 132 | HostOrganizationInitializer |
| packages/ventio_native_client/lib/src/host/host_overview_page.dart | 327 | HostOverviewPage, _HostOverviewPageState |
| packages/ventio_native_client/lib/src/host/host_readiness.dart | 404 | HostReadinessResult, HostReadinessException, HostReadinessExchange, HostReadinessHttpResponse, HostReadinessClient, _ReadinessResponse |
| packages/ventio_native_client/lib/src/host/host_settings_page.dart | 492 | HostSettingsPage, HostCertificateTrustCard, _HostCertificateTrustCardState |
| packages/ventio_native_client/lib/src/host/host_setup.dart | 550 | HostSetupStep, HostWindowsServiceState, HostSetupOperationState, HostSetupOperationStatus, HostSetupScope, HostSetupPendingOperation, HostFirstAdministratorReply, LocalHostSetupCredentialStore |
| packages/ventio_native_client/lib/src/host/host_setup_identifiers.dart | 8 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/host/host_setup_page.dart | 1597 | HostSetupDiagnosticExportHandler, HostSetupPage, _HostSetupPageState |
| packages/ventio_native_client/lib/src/host/host_setup_sidebar.dart | 119 | HostSetupSidebar |
| packages/ventio_native_client/lib/src/host/host_setup_windows.dart | 1490 | WindowsHostSetupPlatform, WindowsTrustedPairingOperator, WindowsTrustedPairingResult, WindowsTrustedCredentialReissueOperator, WindowsTrustedCredentialReissueResult |
| packages/ventio_native_client/lib/src/host/host_transport.dart | 205 | HttpHostCommandTransport, HostTransportException |
| packages/ventio_native_client/lib/src/host/host_user_management.dart | 707 | HostManagedUserState, HostManagedUser, HostManagedUserSnapshot, HostUserAuditEvent, HostUserAuditSnapshot, HostUserManagementException, HostUserManagementExchange, HostUserManagementHttpResponse |
| packages/ventio_native_client/lib/src/host/platform_host_credentials.dart | 21 | PlatformHostCredentialBackend |
| packages/ventio_native_client/lib/src/platform/appearance/ventio_theme.dart | 96 | VentioTheme |
| packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart | 666 | LocalApplicationRemovalPreview, LocalApplicationPurgeResult, LocalApplicationService |
| packages/ventio_native_client/lib/src/platform/attachments/local_attachment_store.dart | 890 | AttachmentAction, AttachmentError, AttachmentException, AttachmentScope, AttachmentAuthorizer, AttachmentMetadata, AttachmentContent, AttachmentWritePoint |
| packages/ventio_native_client/lib/src/platform/attachments/local_record_attachment_service.dart | 257 | LocalRecordAttachmentServiceFactory, AttachmentCleanupPendingException, LocalRecordAttachmentService |
| packages/ventio_native_client/lib/src/platform/attachments/local_record_attachments_panel.dart | 362 | LocalRecordAttachmentsPanel, _LocalRecordAttachmentsPanelState |
| packages/ventio_native_client/lib/src/platform/backup/local_workspace_backup_service.dart | 686 | BackupWriteProbe, LocalWorkspaceBackupException, LocalWorkspaceBackupResult, LocalWorkspaceBackupService |
| packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart | 860 | RestoreSpaceProbe, RestoreStepProbe, RestoreInterruptionSimulation, LocalWorkspaceRestoreException, LocalWorkspaceRestoreService, _RestoreTarget |
| packages/ventio_native_client/lib/src/platform/localization/app_localization.dart | 167 | VentioLocalizationController, VentioLocalizationScope, VentioLocalizedBuildContext, VentioText |
| packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart | 1804 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/platform/navigation/unified_workspace_shell.dart | 900 | _FileSidebarPreferences, VentioWorkspaceSection, VentioWorkspaceShell, _VentioWorkspaceShellState, _WorkspaceSectionScope, _WorkspaceRoot, VentioWorkspaceAction, VentioWorkspaceGrid |
| packages/ventio_native_client/lib/src/platform/onboarding/first_run_setup_page.dart | 281 | _DeviceRole, FirstRunSetupPage, _FirstRunSetupPageState, _RoleCard |
| packages/ventio_native_client/lib/src/platform/onboarding/local_workspace_gate_page.dart | 334 | LocalWorkspaceGatePage, _LocalWorkspaceGatePageState |
| packages/ventio_native_client/lib/src/platform/onboarding/onboarding_progress.dart | 58 | OnboardingProgress |
| packages/ventio_native_client/lib/src/platform/system_settings/system_settings_page.dart | 167 | SystemSettingsPage, _SystemSettingsPageState |
| packages/ventio_native_client/lib/src/platform/system_settings/system_settings_store.dart | 223 | SettingScope, SettingsAction, SettingsHistoryEvent, FlutterSettingsSecretStore, SettingsDenied, SystemSettingsStore |
| packages/ventio_native_client/lib/src/platform/workspaces/document_activity_page.dart | 135 | DocumentActivityPage, _DocumentActivityPageState |
| packages/ventio_native_client/lib/src/platform/workspaces/local_sandbox_service.dart | 285 | LocalSandboxService, LocalSandboxSession, LocalSandboxException |
| packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_service.dart | 79 | LocalWorkspaceService |
| packages/ventio_native_client/lib/src/platform/workspaces/parts/data_import.part.dart | 296 | _ImportPage, _ImportPageState |
| packages/ventio_native_client/lib/src/platform/workspaces/parts/metadata_customization.part.dart | 344 | MetadataCustomizationEditor, _CustomizationEditorState |
| packages/ventio_native_client/lib/src/platform/workspaces/parts/workspace_home.part.dart | 1923 | WorkspacePage, _WorkspacePageState |
| packages/ventio_native_client/lib/src/platform/workspaces/parts/workspace_views.part.dart | 564 | _Request, _ViewEditor, _ViewEditorState, _RecordViewPage, _RecordViewPageState |
| packages/ventio_native_client/lib/src/platform/workspaces/workspace_page.dart | 30 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/synchronization/client_pairing.dart | 564 | ClientPairingResult, ClientPairingException, ClientPairingExchange, ClientPairingHttpResponse, ClientPairingClient, _PairingResponse, _PairingEnrollment |
| packages/ventio_native_client/lib/src/synchronization/client_pairing_page.dart | 474 | ClientPairingClientFactory, ClientPairingPage, _ClientPairingPageState |
| packages/ventio_native_client/lib/src/synchronization/command_id.dart | 14 | entrypoint/helpers |
| packages/ventio_native_client/lib/src/synchronization/host_sync_service.dart | 94 | HostSyncIdentity, HostSyncIdentityMismatchException, HostSyncFailureException, HostSyncService |
| packages/ventio_native_client/lib/src/synchronization/synchronization_page.dart | 384 | SynchronizationPage, _SynchronizationPageState |
| packages/ventio_native_client/lib/src/testing/transport_fixture.dart | 55 | TransportSource, TransportResponse, DeterministicTransportFixture |
| packages/ventio_native_client/lib/ventio_native_client.dart | 27 | entrypoint/helpers |
| packages/ventio_postgres/lib/src/migration_runner.dart | 141 | PostgresMigrationRunner |
| packages/ventio_postgres/lib/src/record_repository.dart | 118 | RecordScope, PersistedRecord, PostgresRecordRepository |
| packages/ventio_postgres/lib/ventio_postgres.dart | 4 | entrypoint/helpers |
| packages/ventio_postgres/bin/migrate.dart | 32 | entrypoint/helpers |

### Appendix A2 — complete Dart test and fixture path inventory

No test file is proposed to move or change. These paths are the existing test/fixture inventory used to scope later compatibility work.

| Package/path | Lines |
|---|---:|
| packages/ventio_core/test/all_tests.dart | 3355 |
| packages/ventio_core/test/support/wave2_cases.dart | 45 |
| packages/ventio_core/test/support/wave2_fixtures.dart | 196 |
| packages/ventio_core/test/wave2_contracts_test.dart | 945 |
| packages/ventio_host/test/durable_integration.dart | 670 |
| packages/ventio_host_api/test/api_integration.dart | 361 |
| packages/ventio_host_api/test/api_tests.dart | 1407 |
| packages/ventio_host_api/test/credential_reissue_integration.dart | 568 |
| packages/ventio_host_api/test/database_security_integration.dart | 884 |
| packages/ventio_host_api/test/document_number_allocator_integration.dart | 131 |
| packages/ventio_host_api/test/engineering_audit.dart | 687 |
| packages/ventio_host_api/test/extension_package_integration.dart | 4219 |
| packages/ventio_host_api/test/first_admin_bootstrap_integration.dart | 412 |
| packages/ventio_host_api/test/host_schema_upgrade_recovery_integration.dart | 810 |
| packages/ventio_host_api/test/identity_integration.dart | 1320 |
| packages/ventio_host_api/test/lifecycle_integration.dart | 880 |
| packages/ventio_host_api/test/local_host_role_process_integration.dart | 1716 |
| packages/ventio_host_api/test/management_devices_api_test.dart | 316 |
| packages/ventio_host_api/test/management_users_api_test.dart | 352 |
| packages/ventio_host_api/test/management_users_integration.dart | 1038 |
| packages/ventio_host_api/test/organization_accounts_integration.dart | 1291 |
| packages/ventio_host_api/test/pairing_integration.dart | 1570 |
| packages/ventio_host_api/test/prepare_private_test_storage.dart | 83 |
| packages/ventio_host_api/test/private_files_windows.dart | 295 |
| packages/ventio_host_api/test/recovery/commit_proxy.dart | 98 |
| packages/ventio_host_api/test/recovery/crash_host.dart | 170 |
| packages/ventio_host_api/test/recovery/database_fixture.dart | 864 |
| packages/ventio_host_api/test/recovery/diagnostic_log_probe.dart | 34 |
| packages/ventio_host_api/test/recovery/legacy_host.dart | 102 |
| packages/ventio_host_api/test/recovery/lifecycle_worker.dart | 69 |
| packages/ventio_host_api/test/recovery/private_file_probe.dart | 13 |
| packages/ventio_host_api/test/recovery/same_account_host.dart | 89 |
| packages/ventio_host_api/test/recovery/support.dart | 248 |
| packages/ventio_host_api/test/recovery_integration.dart | 651 |
| packages/ventio_host_api/test/role_administration_integration.dart | 498 |
| packages/ventio_host_api/test/support/audited_local_host.dart | 19 |
| packages/ventio_host_api/test/support/wave2_fixture.dart | 502 |
| packages/ventio_host_api/test/support/wave2_manifest_regression.dart | 108 |
| packages/ventio_host_api/test/support/wave2_worker_process.dart | 59 |
| packages/ventio_host_api/test/test_support.dart | 339 |
| packages/ventio_host_api/test/wave2_database_integration.dart | 415 |
| packages/ventio_host_api/test/wave2_gateway_integration.dart | 1232 |
| packages/ventio_host_api/test/wave2_jobs_integration.dart | 990 |
| packages/ventio_host_api/test/wave2_operations_integration.dart | 363 |
| packages/ventio_host_api/test/wave2_upgrade_integration.dart | 379 |
| packages/ventio_host_api/test/windows_dpapi_test.dart | 40 |
| packages/ventio_native_client/test/administration/account_gate_test.dart | 121 |
| packages/ventio_native_client/test/administration/account_sign_in_test.dart | 186 |
| packages/ventio_native_client/test/administration/durable_logout_integration_test.dart | 201 |
| packages/ventio_native_client/test/administration/durable_logout_storage_test.dart | 96 |
| packages/ventio_native_client/test/administration/maintenance_request_page_test.dart | 60 |
| packages/ventio_native_client/test/administration/role_administration_page_test.dart | 179 |
| packages/ventio_native_client/test/administration/session_race_test.dart | 346 |
| packages/ventio_native_client/test/application_builder/extension_studio_test.dart | 6144 |
| packages/ventio_native_client/test/application_builder/stage022_version_history_test.dart | 102 |
| packages/ventio_native_client/test/application_builder/stage023_dependency_package_preview_test.dart | 242 |
| packages/ventio_native_client/test/application_builder/stage025_application_installation_ui_test.dart | 158 |
| packages/ventio_native_client/test/application_builder/stage026_application_preview_test.dart | 185 |
| packages/ventio_native_client/test/application_manager/extension_store_test.dart | 4678 |
| packages/ventio_native_client/test/application_manager/host_extension_packages_test.dart | 969 |
| packages/ventio_native_client/test/application_manager/host_extension_review_page_test.dart | 192 |
| packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart | 579 |
| packages/ventio_native_client/test/application_manager/stage009_constraints_test.dart | 648 |
| packages/ventio_native_client/test/application_manager/stage010_relationships_test.dart | 1276 |
| packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart | 496 |
| packages/ventio_native_client/test/application_manager/stage012_hierarchy_test.dart | 431 |
| packages/ventio_native_client/test/application_manager/stage013_calculations_test.dart | 329 |
| packages/ventio_native_client/test/application_manager/stage014_numbering_test.dart | 765 |
| packages/ventio_native_client/test/application_manager/stage021_application_creation_test.dart | 185 |
| packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart | 277 |
| packages/ventio_native_client/test/application_manager/stage023_extension_dependencies_test.dart | 155 |
| packages/ventio_native_client/test/application_manager/stage024_version_compatibility_test.dart | 165 |
| packages/ventio_native_client/test/application_manager/stage025_application_installation_test.dart | 291 |
| packages/ventio_native_client/test/application_manager/stage028_application_updates_test.dart | 357 |
| packages/ventio_native_client/test/application_manager/stage029_update_rollback_test.dart | 309 |
| packages/ventio_native_client/test/application_manager/stage030_removal_data_protection_test.dart | 346 |
| packages/ventio_native_client/test/application_manager/stage031_application_removal_test.dart | 156 |
| packages/ventio_native_client/test/application_manager/stage032_customization_package_test.dart | 203 |
| packages/ventio_native_client/test/application_manager/stage033_customization_inheritance_test.dart | 314 |
| packages/ventio_native_client/test/application_manager/stage035_application_templates_test.dart | 178 |
| packages/ventio_native_client/test/application_manager/stage036_application_cloning_test.dart | 359 |
| packages/ventio_native_client/test/application_runtime/host_backed_extension_flow_test.dart | 662 |
| packages/ventio_native_client/test/application_runtime/print_format_renderer_test.dart | 258 |
| packages/ventio_native_client/test/database/app_database_test.dart | 40 |
| packages/ventio_native_client/test/database/local_command_queue_test.dart | 499 |
| packages/ventio_native_client/test/database/local_transaction_safety_test.dart | 480 |
| packages/ventio_native_client/test/database/official_inventory_host_sqlite_integration_test.dart | 1163 |
| packages/ventio_native_client/test/database/wave2_offline_integration.dart | 354 |
| packages/ventio_native_client/test/database/wave2_workspace_store_test.dart | 638 |
| packages/ventio_native_client/test/diagnostics/local_diagnostics_test.dart | 540 |
| packages/ventio_native_client/test/diagnostics/local_operation_diagnostics_test.dart | 362 |
| packages/ventio_native_client/test/host/client_credential_reissue_test.dart | 350 |
| packages/ventio_native_client/test/host/host_credentials_test.dart | 242 |
| packages/ventio_native_client/test/host/host_device_management_test.dart | 814 |
| packages/ventio_native_client/test/host/host_diagnostics_test.dart | 651 |
| packages/ventio_native_client/test/host/host_organization_initializer_test.dart | 188 |
| packages/ventio_native_client/test/host/host_readiness_test.dart | 436 |
| packages/ventio_native_client/test/host/host_settings_page_test.dart | 191 |
| packages/ventio_native_client/test/host/host_setup_draft_test.dart | 103 |
| packages/ventio_native_client/test/host/host_setup_migration_test.dart | 104 |
| packages/ventio_native_client/test/host/host_setup_test.dart | 1251 |
| packages/ventio_native_client/test/host/host_setup_windows_status_test.dart | 18 |
| packages/ventio_native_client/test/host/host_tls_probe_test.dart | 158 |
| packages/ventio_native_client/test/host/host_transport_test.dart | 258 |
| packages/ventio_native_client/test/host/host_user_management_test.dart | 964 |
| packages/ventio_native_client/test/platform/app_localization_test.dart | 70 |
| packages/ventio_native_client/test/platform/attachments/local_attachment_store_test.dart | 599 |
| packages/ventio_native_client/test/platform/attachments/local_record_attachment_service_test.dart | 419 |
| packages/ventio_native_client/test/platform/backup/local_workspace_backup_service_test.dart | 366 |
| packages/ventio_native_client/test/platform/backup/local_workspace_restore_service_test.dart | 655 |
| packages/ventio_native_client/test/platform/first_run_setup_page_test.dart | 77 |
| packages/ventio_native_client/test/platform/standalone_foundation_test.dart | 568 |
| packages/ventio_native_client/test/platform/system_settings/system_settings_test.dart | 223 |
| packages/ventio_native_client/test/platform/unified_workspace_shell_test.dart | 416 |
| packages/ventio_native_client/test/platform/workspaces/metadata_customization_editor_test.dart | 89 |
| packages/ventio_native_client/test/platform/workspaces/stage027_sandbox_test.dart | 346 |
| packages/ventio_native_client/test/support/crash_after_attempt.dart | 17 |
| packages/ventio_native_client/test/support/tls_pin_process.dart | 35 |
| packages/ventio_native_client/test/support/wave2_commit_drop_proxy.dart | 75 |
| packages/ventio_native_client/test/synchronization/client_pairing_test.dart | 485 |
| packages/ventio_native_client/test/synchronization/synchronization_page_test.dart | 205 |
| packages/ventio_native_client/integration_test/application_builder/extension_builder_app_test.dart | 521 |
| packages/ventio_native_client/integration_test/application_builder/s010_s014_authenticated_numbering_windows_test.dart | 364 |
| packages/ventio_native_client/integration_test/database/app_database_platform_test.dart | 40 |
| packages/ventio_native_client/integration_test/host/host_administration_ui_test.dart | 579 |
| packages/ventio_native_client/integration_test/host/host_client_enrollment_ui_test.dart | 162 |
| packages/ventio_native_client/integration_test/host/host_diagnostics_ui_test.dart | 170 |
| packages/ventio_native_client/integration_test/host/platform_host_credentials_test.dart | 32 |
| packages/ventio_native_client/integration_test/platform/record_attachments_windows_test.dart | 230 |
| packages/ventio_native_client/integration_test/platform/system_settings_windows_test.dart | 71 |
| packages/ventio_native_client/integration_test/platform/wave2_workspace_acceptance_test.dart | 351 |
| packages/ventio_native_client/integration_test/synchronization/android_host_sync_test.dart | 614 |
| packages/ventio_postgres/test/migration_checksum_test.dart | 51 |
| packages/ventio_postgres/test/postgres_integration.dart | 269 |
