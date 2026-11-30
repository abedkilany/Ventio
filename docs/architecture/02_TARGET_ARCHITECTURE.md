# R002 — Target Architecture

**Status:** approved structural direction subject to the binding R003-C0 gate and lead decisions; not implemented or runtime-verified.  
**Baseline:** f54bb2ba02dee45653b1c0eb021d4166907d518e.  
**Direction:** behavior-preserving modular monolith; one Flutter Windows app, one authoritative local workspace, no new packages or dependencies.

## 1. Design decisions

Keep the existing package graph. Treat ventio_core as the pure Dart contract/schema module, ventio_native_client as the local application, and ventio_host, ventio_host_api, and ventio_postgres as a preserved distributed/Host subsystem. Make the native client modular inside its existing package. Add no module for capabilities that have not been implemented or authorized.

Inside Native, distinguish: (a) application use cases and their stable facades, (b) domain-specific local repositories, (c) one SQLite transaction/schema owner, (d) presentation modules, and (e) the app composition/lifecycle boundary. These distinctions do not require a mandatory four-directory layering template. A module exists where it has a real owner, contract, and dependency boundary.

Keep Core metadata one schema-contract module. Its field, child schema, DocType, migration, and validation types are coupled by serialization and type references. Do not break it into unrelated packages or publish internals to satisfy file size. Preserve ventio_core.dart and the current public names/JSON shape. Internal files may be organized later only if the dependency graph proves that a split reduces coupling rather than relocating it.

Decompose LocalExtensionStore behind its current API. One LocalTransactionCoordinator owns the existing SQLite connection, write serialization, transaction commit/rollback and SQLITE_BUSY/LOCKED retry. Domain repositories may share a transaction-scoped internal executor, but may not open their own connections for the authoritative local workspace or commit independently. Keep transaction callbacks internal to the package and prevent nested transactions.

Separate record-runtime pages from the Extension Studio library. The current DynamicRecordFormPage, DynamicRecordDetailsPage and DynamicRecordConflictPage should import typed service/model contracts and own no SQLite or authorization policy. Builder and runtime may depend on Core schema data and app use cases; runtime must not be a part of Builder.

Keep app_database responsibilities narrow: platform backend selection, support-directory resolution and factory access. Move concrete repository construction to one app composition module. Preserve process lock, restore recovery, restore argument, and mode-selection ordering.

Retain compatibility facades at current import paths while clients migrate. No source move changes a public class, export, route, serialized identifier, database filename/version, error code, permission key, or package format.

## 2. Target directory structure

This is an ownership map, not a demand to create empty folders. Existing Host and Wave 2 paths remain where they are unless a later assigned package-specific decision says otherwise.

~~~text
packages/ventio_core/lib/
  ventio_core.dart                     stable public barrel
  src/contracts.dart                   command and module contracts
  src/metadata.dart                    cohesive schema contract module
  src/{business_operations,extension_bundle,extension_commands}.dart
  src/{permissions,account_password,exact_decimal,safe_text_pattern}.dart
  src/{report_metadata,print_format_metadata,customization,data_transfer}.dart
  src/{localization,management_contracts,platform_administration,workspace}.dart
  src/{modules,installation,host,bootstrap}.dart

packages/ventio_native_client/lib/
  main.dart                            thin Flutter entrypoint
  ventio_native_client.dart            stable export facade
  host_credentials_flutter.dart        plugin-specific facade
  src/
    app/
      app_composition.dart             concrete construction only
      app_lifecycle.dart               restore/mode/startup orchestration
    identity/
      local_workspace_service.dart     setup and local sign-in use cases
      local_identity_repository.dart   session and owner persistence facade
    applications/
      local_application_service.dart   current service compatibility facade
      application_catalog_repository.dart
      application_lifecycle_repository.dart
      package_repository.dart
    schema/
      local_schema_repository.dart     DocType preview/save/migration facade
      schema_validation.dart           reusable schema validation adapter
    records/
      local_record_repository.dart     record/policy/query persistence boundary
      local_record_service.dart        application operations for runtime
      local_numbering_repository.dart  scoped allocator and history
      local_relationship_repository.dart
    local_data/
      sqlite_factory.dart              platform mapping and support path
      local_store_transaction.dart     sole local transaction coordinator
      local_store_schema.dart          local DB version and migration entry
    application_manager/
      local_extension_store.dart     stable compatibility facade at existing path
    application_builder/
      extension_studio_page.dart       shell and navigation
      doctype_builder_page.dart        DocType authoring
      extension_details_page.dart      preview and application authoring
      reports/report_builder_page.dart
      printing/print_format_builder_page.dart
    application_runtime/
      dynamic_record_form_page.dart
      dynamic_record_details_page.dart
      dynamic_record_conflict_page.dart
      print_format_renderer.dart
    platform/attachments/
      local_attachment_store.dart
      local_record_attachment_service.dart
      local_record_attachments_panel.dart
    platform/backup/
      local_workspace_backup_service.dart
      local_workspace_restore_service.dart
    diagnostics/
      local_diagnostics.dart
      performance_probe.dart
    platform/
      appearance/ localization/ navigation/ onboarding/ system_settings/
    database/
      local_command_queue.dart        retained, separate Host queue
      workspace_store.dart             retained Host/Wave 2 store
      queued_record_reconciliation.dart
    host/ synchronization/            retained explicit/deferred client path
    administration/                    existing local and Host screens
    testing/                            test transport fixtures only
~~~

Initial implementation may keep each source at its existing path and have the old file re-export the new library. The tree becomes real only as a checkpoint moves a cohesive unit and preserves import compatibility. If a proposed file is only an internal helper with no separate owner or stable contract, keep it beside its owning module instead of creating a ceremonial layer.

## 3. Module responsibility map

| Module | Owns and purpose | Does not own | Public boundary and allowed dependencies | Data, security, and transaction duties | Existing tests and roadmap |
|---|---|---|---|---|---|
| Core contracts and schema | Existing ventio_core package: immutable command/receipt/capability types; DocType/field/child/calculation/migration models; metadata validation; bundle/report/print/customization contracts. | Flutter, SQLite/Postgres access, UI, user session, Host runtime authority. | Existing ventio_core.dart exports stay stable. Depends only on Dart/core library and existing crypto dependency where already required. | Owns canonical JSON/data validation only; no local or Host authorization grant. No DB transaction. | Core test/all_tests.dart, wave2_contracts_test.dart and Host package consumers. S004–017, S021–036, S041–044, S070, S083–094 as applicable; current S013 gap remains. |
| App composition and lifecycle | main entry, concrete construction, process lock, mode selection, restore recovery before opening stores, first route. | SQL definitions, domain validation, screen-specific UI, distributed Host service implementation. | Single composition module depends inward on application facades and platform adapters. No feature module imports composition. | Preserves exclusive lock and restore-before-open order; creates one owner session state per app lifecycle. Does not perform business transactions itself. | main/startup assertions in standalone_foundation_test.dart, app_database_platform_test.dart and Windows startup/restore acceptance. S000, S020. |
| Local identity and authorization | Workspace setup, owner authentication/sign-out, in-memory session, permission checks and local identity persistence. | Multi-user/role features before their roadmap stages; Host credential identity; UI visibility as authority. | LocalWorkspaceService and current LocalExtensionStore identity methods remain facades; new internal LocalIdentityRepository contract. Depends on Core password/contract types and local-data transaction boundary. | Workspace/owner creation and reconfiguration remain atomic; password verifier only, session in memory; every protected read/write repeats authorization at persistence boundary. | standalone_foundation_test.dart, account_gate/sign-in and durable logout suites, local transaction safety. S000; S037–045 later. |
| Local data and transaction coordinator | Platform SQLite factory/path, local schema lifecycle, serialized local write transaction and retry policy. Owns the existing authoritative app database connection and transaction context. | Feature validation, screen logic, Host queue DB, WorkspaceStore DB, file-store atomicity fiction. | Internal LocalStoreTransactionCoordinator and transaction-scoped executor; existing app_database.dart and LocalExtensionStore.open/close remain compatibility facades. Depends on sqflite abstractions and platform plugins only. | One commit/rollback owner; share one transaction across multi-row work; no nested commits. Migrations remain additive/versioned, ordered, rollback-safe. | app_database_test.dart, local_transaction_safety_test.dart, standalone_foundation_test.dart, schema migration suites. S000, S003, S016–020, S025–031. |
| Application catalog and lifecycle | Extension metadata, package import/export, release versions, dependency planning, install/activate/disable/update/rollback/removal, customizations/templates/cloning. | SQL schema primitives owned by local-data/schema modules; Builder widgets; executable extensions. | Narrow internal ApplicationCatalogRepository/ApplicationLifecycleRepository; LocalApplicationService remains public facade. Depends on Core bundle/customization contracts, schema and transaction contracts. | Package installation/update must retain one SQLite transaction with migration history, recovery state, constraints and authorization; preserve package bytes/digest semantics. | extension_store and S021–036 stage suites, customization/version/preview/integration tests. |
| Schema management | DocType storage, schema preview/save, migration validation/history, constraints, hierarchy and uniqueness checks that govern schema activation. | Public Core model definitions, UI, independent DB connection, calculation contract expansion. | LocalSchemaRepository plus typed Core DocTypeDefinition/DocTypeMigration inputs; called by catalog/lifecycle and record modules. Depends on Core schema and shared transaction context. | Revalidate migration path/checksum/history and existing records within the same write transaction; preserve version and history. No schema activation before all row checks pass. | stage009–013, s010_s014_schema_migration, stage016/017 and Builder authoring suites. Keep S013 gap open. |
| Record runtime and data operations | Local record CRUD/query, payload/default/reference/hierarchy/relationship checks, local numbering, host projection and receipt reconciliation; generated form/details/conflict UI is a separate presentation submodule. | UI-owned authorization, SQL from screens, business-specific posting, arbitrary expressions/scripts, Host acceptance status from local flags. | LocalRecordRepository and LocalRecordService return typed records/results; runtime UI imports the service, Core schema and localization contract. No dependency on Builder internals. | Recheck session/operation/field policies at store boundary; create/update/numbering/relationships remain atomic; Host receipts retain authoritative status. | store tests S005–015 and S037–047 when implemented; extension_studio_test.dart, runtime/print tests, Builder/Windows integration. |
| Builder presentation | Extension/DocType authoring, metadata editors, safe preview, UI navigation within Studio. | Persisting SQL, private runtime page methods, Host server services, capability grants. | ExtensionStudioPage/DocTypeBuilderPage/ExtensionDetailsPage stay import-compatible; depend on application use cases and Core metadata. | Validation preview is informative only; save/install repeats full authorization and validation. No code execution. | extension_studio_test.dart, stage022/023/025/026 UI tests and extension_builder_app_test.dart. S004–014, S021–036, S048–058. |
| Attachment and backup services | Local attachment DB/files, scope authorizer adapter, backup manifests/checksums, restore staging/interruption recovery, attachment cleanup journal. | Business record policy; app startup ordering; secret backup; assumption that filesystem+SQLite commit atomically. | Existing attachment/backup service APIs and LocalRecordAttachmentServiceFactory remain stable; depend on record identity/authorization ports, local transaction and file abstractions. | Revalidate current record/session for every file operation; keep deletion journal/recovery sequence; preserve source until restore target verifies; process lock and credential reconfiguration stay in lifecycle coordinator. | attachment store/service, backup/restore, removal/restore, Windows lock, and attachments integration suites. S015, S019–020, S030. |
| Platform shell, localization, diagnostics | Navigation, theme, built-in English catalog, onboarding, local settings, safe diagnostics and performance observation. | Domain security authority, business SQL, Host startup in default standalone mode. | UI imports app use cases and English Core catalog. Diagnostics accepts stable codes/typed events and stays best-effort. | Secret settings remain separated; diagnostic messages stay sanitized; English fallback and stable keys preserved. | shell/localization/settings/diagnostics tests and localization CI gate. S002, S018, S048–069, S061–062, S102 only when authorized. |
| Deferred Host client/server boundary | Existing Native host/sync/credential path plus ventio_host, ventio_host_api and ventio_postgres. | Default standalone startup and local SQLite authority. | Preserve existing package APIs, transport/command IDs, Postgres migrations and explicit --host-setup entry. Host changes require separate assigned scope. | Host derives identity/scope and owns final acceptance; commands/receipts/audit/outbox remain authoritative and transactional. Local pending state never becomes accepted. | Host/API/Postgres harnesses and opt-in real-Host integration only when this boundary is changed and authorized. Distributed roadmap remains deferred. |

## 4. Dependency rules and composition

~~~mermaid
flowchart TD
  Core[Core contracts and schema]
  UI[Builder and runtime UI]
  Use[Application use cases]
  Ports[Local module contracts]
  SQLite[SQLite repositories]
  Tx[One transaction coordinator]
  App[Composition root]
  Legacy[Explicit deferred Host client]
  UI --> Use
  UI --> Core
  Use --> Ports
  SQLite --> Ports
  SQLite --> Core
  SQLite --> Tx
  App --> UI
  App --> Use
  App --> SQLite
  App --> Legacy
  Legacy --> Core
~~~

Rules:

1. Core depends on no Flutter, client feature, native storage, or Host implementation.
2. Presentation depends on typed application interfaces and Core value/metadata types. Presentation does not issue SQL, choose authorization, or hold a transaction.
3. Use cases depend on Core and narrow repository contracts. Infrastructure implements those contracts; composition binds implementations.
4. The transaction coordinator alone starts/commits/rolls back SQLite transactions. Domain repositories receive an internal transaction-scoped executor when a use case spans them.
5. Feature modules do not read one another's private tables. Shared records flow through typed query/command contracts or one explicit transaction scope.
6. Local identity/permissions and Host identity/permissions remain distinct. A local owner session does not synthesize remote grants; Host receipt does not grant local permission.
7. Standalone composition constructs the in-memory command queue and local workspace services without instantiating Host transport/sync. Explicit Host setup is selected by the existing argument path.
8. No new service locator/global singleton, package dependency, database, or empty future-module directory.

## 5. Compatibility facade and module communication

During extraction, current imports remain supported: LocalExtensionStore remains importable from application_manager/local_extension_store.dart and keeps open/close and current public method signatures; LocalApplicationService and LocalWorkspaceService remain at their current paths; ExtensionStudioPage and public builder/runtime page constructors remain reachable through existing imports/exports. Facades delegate once to the new owner and contain no second implementation.

Module calls use synchronous typed inputs for immutable metadata and explicit async results for storage. Errors retain current ExtensionStoreException/ContractError codes and messages at existing observable boundaries. Avoid passing Map<String,dynamic> beyond serialization boundaries where a Core model already exists, but do not change current JSON shapes in this refactoring. No message string becomes an ID; localization keys, permission strings, SQL table/column names, SQLite filenames and status literals remain stable.

## 6. Alternatives and tradeoffs

| Alternative | Benefit | Cost / reason not selected |
|---|---|---|
| Keep LocalExtensionStore intact and only rename/relocate parts | Lowest immediate code churn | Leaves feature ownership and UI-to-store coupling untouched; part files remain one library. Acceptable only as an interim checkpoint. |
| Split every Store method into a repository with a separate DB/transaction | Clear-looking file ownership | Breaks atomic schema/record/package operations, duplicates session/auth checks and creates partial commits. Rejected. |
| Move Core schema and Native modules into new Pub packages | Strong compile-time API boundary | Adds package/lock/build coordination and public versioning without evidence that current package graph needs it. Rejected for this structural mission. |
| Adopt strict domain/application/infrastructure/presentation folders for every feature | Uniformity | Creates empty layers and wrapper chains for trivial features; charter rejects mechanical layering. Use only real boundaries. |
| Microservices, new DBs or plugin framework | Theoretical independent deployment | Conflicts with one-device standalone product and adds operational/security/compatibility risks. Rejected. |
| Keep cohesive Core metadata module and extract persistence/UI seams | Preserves stable schema vocabulary while reducing cross-feature coupling | Some large files remain; accept this where evidence shows one coherent serialized contract. |

## 7. Architectural non-goals and preserved gaps

No product behavior change, UI redesign, database/schema migration, package/manifest format change, permission change, new dependency, capability implementation, security-boundary change, Host redesign, or arbitrary extension code. Do not implement the 23 deferred capabilities or speculative Automation/Collaboration/Translation/AI modules. Do not claim standalone OS-admin tamper protection.

R001/R002 do not close S013, S020, the local Builder deletion result, Wave 1/Wave 2 acceptance obligations, signing/installer/physical-device gates, or any current integrated review. Specifically, current calculations support only a narrower operation set than the roadmap contract; the architecture cannot relabel that gap as resolved. S020 still calls for Windows executable startup restore, disk-space API behavior, and a distinct live-process lock conflict on disposable data.

