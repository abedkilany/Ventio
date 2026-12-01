# R003-CENTRAL C0 — contract freeze and extraction readiness

**Mission:** R003-CENTRAL  
**Assigned baseline:** `117453c95e678ca4b6f8f35e2f5d3a281b7cfe5e`  
**Work branch:** `codex/refactoring-r003`  
**Status:** C0 documentation checkpoint; C1–C5 remain HOLD under D-002.  
**Verification:** NOT_RUN. This document is based on read-only source, Git, and evidence inspection. No executable source or test source was changed.

## 1. Contract boundary and review decisions

This freeze applies the approved A-001–A-008 decisions in `docs/architecture/07_LEAD_REVIEW_AND_APPROVAL.md`. Keep one Native package, one authoritative `ventio_extensions.sqlite3` workspace DB, one `LocalExtensionStore` compatibility facade at its current path, existing package dependencies, serialized identifiers/JSON, errors, DDL, migration order, authorization, and caller import paths. The facade remains the only public/store compatibility entry point; new repositories are internal collaborators and must not acquire independent database handles or duplicate logic. Host-specific receipt/profile/projection behavior remains behind the facade. No runtime or Builder code moves in R003.

Concrete C0 design recommendations for lead review:

1. `LocalTransactionCoordinator` owns the existing connection, per-path write queue, retry policy, and callback lifetime. It must preserve current operation-specific transaction boundaries; it does not create one encompassing transaction for currently separate operations.
2. The internal read/write contexts are short-lived capabilities passed only to internal persistence collaborators. No `Database`, `Transaction`, context, credentials, or SQL access is exposed through application services or UI.
3. Keep install/update and DocType schema/data/history operations as orchestrated atomic units. Use neutral transaction-scoped record-data and schema-read ports; concrete Schema and Records repositories do not import one another.
4. Keep attachment metadata/files and its cleanup journal in the attachment store. The attachment deletion journal is intentionally committed before the main-store soft-delete transaction and recovered as a two-store protocol; it cannot be represented as one SQLite transaction.
5. `app_database.dart`, `LocalApplicationService`, `LocalWorkspaceService`, Builder/runtime widgets, attachment/backup services, `main.dart`, and all existing tests remain compatibility consumers during C1–C5. Forwarding adapters may be added only at the approved targets.

## 2. Source-grounded current surface inventory

### 2.1 `LocalExtensionStore` public contract

Implementation and DTOs/errors are all currently declared in `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` plus `parts/extension_store_models.part.dart` and `parts/extension_store_relationships.part.dart`. Public names below are source names at the assigned baseline; optional/named/default details are retained in code and must be copied exactly when forwarding. The source line references are included for review, not as permission to change behavior.

| Public method / signature shape | Current lines | Proposed owner |
|---|---:|---|
| `LocalExtensionStore.open({required DatabaseFactory factory, required String path, DateTime Function()? clock, String platformApiVersion = currentPlatformApiVersion, bool enforceLocalIdentity = false, bool singleInstance = true})` | 367–454 | Facade delegates construction to C5 factory; C1 coordinator is created once here. | 
| `getLocalWorkspaceInfo()`; `createLocalWorkspace({workspaceName, ownerDisplayName, username, password})`; `requiresLocalOwnerReauthentication()`; `reconfigureRestoredLocalOwner({ownerDisplayName, username, password})`; `authenticateLocalOwner({username, password})`; `signOutLocalOwner()`; `requireAuthenticatedLocalOwner()`; `requireLocalPermission(String permission)` | 1067–1340 | Identity repository/service; facade preserves names. Session establishment/clear stays same open-store instance. |
| `createExtension({moduleId, displayName, description, version = '0.1.0', dependencies = const {}})`; `listExtensions()`; `listUninstalledExtensions()`; `getExtension(String moduleId)` | 1350–1462 | Application catalog/lifecycle repositories; preserve `LocalExtension` results and state semantics. |
| `withBackupSnapshotLock<T>(Future<T> Function(File databaseFile) action)` | 1440–1449 | Transaction/coordinator adapter only if same lock identity/lifetime is retained; backup remains outside extraction. |
| `getHostSetupDraft()`; `saveHostSetupDraft({requesterSid, tenantId, companyId, branchId, organizationName, companyName, branchName})`; `clearHostSetupDraft({requesterSid, tenantId, companyId, branchId})`; `getHostProfile()`; `saveHostProfile(HostConnectionProfile)`; `clearHostProfile()`; `hasHostRecordReadDenial({profile,moduleId})`; `hostRecordReadDenialCode({profile,moduleId})`; `markHostRecordReadDenied({profile,moduleId,reasonCode})`; `clearHostRecordReadDenial({profile,moduleId})` | 1463–1690 | Retain behind old facade; no Host/source ownership transfer in R003. |
| `readInstalledBundle(String moduleId)`; `listCustomizations(String moduleId)`; `importCustomization(Map<String,dynamic> source)`; `setCustomizationEnabled({moduleId,customizationId,enabled})`; `rebaseCustomizations(String moduleId)`; `exportBundle(String moduleId)`; `exportLocalPackage(String moduleId)`; `parseLocalPackage(Map<String,dynamic> source,{allowLegacyWithoutChecksum=false})` | 1697–2374 | Package/customization repository; preserve bundle JSON and compatibility. |
| `previewLocalPackageUpdate(Map<String,dynamic> source,{allowLegacyWithoutChecksum=false})`; `installLocalPackage(Map<String,dynamic> source,{allowLegacyWithoutChecksum=false})`; `releaseExtensionVersion(String)`; `listExtensionVersions(String)`; `getExtensionVersion(String,String)`; `getLatestUpdateRecoveryPoint(String)`; `previewLocalExtensionRollback(String,{recoveryId})`; `rollbackLocalExtensionUpdate(String,{required recoveryId})`; `previewDependencyActivation(String,{dependencies})`; `installBundle(ExtensionBundle,{requireNewApplication=false})`; `updateExtensionDetails({moduleId,displayName,description,version,dependencies})` | 2375–3613 | Package/catalog/lifecycle repositories. Update/recovery and schema/data writes stay one old transaction unit. |
| `listDocTypes(String moduleId)`; `getDocType(String moduleId,String docTypeName)`; `listSchemaMigrationHistory(String,String)`; `previewDocTypeUpgrade(Map<String,dynamic>)`; `saveDocType(Map<String,dynamic>)`; `saveReportDefinition({moduleId,metadata})`; `savePrintFormatDefinition({moduleId,metadata})` | 3614–4712 | Schema repository for DocTypes/history; catalog/package owner for report/print metadata as lead confirms. Preview remains read-only. |
| `activate(String)`; `disable(String)`; `uninstall(String)`; `remove(String)`; `previewExtensionRemoval(String)`; `purgeExtensionRecords(String,{required confirmed,required Directory verifiedArchive})` | 4713–4969 | Application lifecycle; removal and purge continue checking dependencies, records, archive confirmation, and attachments exactly as today. |
| `defaultValuesForNewRecord(DocTypeDefinition)`; `defaultValuesForNewChildRow(ChildDocTypeDefinition)`; `createRecord({moduleId,docTypeName,scope,values,recordId,readableFields,writableFields,creatableFields})`; `updateRecord({moduleId,docTypeName,recordId,scope,expectedRevision,values,readableFields,writableFields,creatableFields})`; `markRecordPending({recordId,scope,commandId,operation='update'})`; `createAmendmentDraft({moduleId,docTypeName,sourceRecordId,scope,expectedSourceRevision,commandId,linkField})`; `deleteLocalRecord({moduleId,docTypeName,recordId,scope})` | 4970–5672 | Record service/repository; authorization and parent/child writes stay at persistence boundary and atomic. |
| `applyHostReceipt({recordId,scope,commandId,receipt,operation='update',documentStatus,valueUpdates={}})`; `applyHostFieldPermissions({moduleId,docTypeName,scope,readableFields,writableFields,creatableFields,profile})`; `applyHostRecord({moduleId,docTypeName,scope,recordId,revision,values,updatedAtUtc,readableFields,writableFields,creatableFields})`; `resolveConflictWithHostSnapshot({recordId,scope,readableFields,writableFields,creatableFields})`; `getHostFieldPermissions({profile,moduleId,docTypeName})` | 5673–6153, 6209–6259 | Retain behind facade; preserve exact Host authority, receipt identity, profile scope and pending/conflict fields. |
| `getRecord({moduleId,docTypeName,recordId,scope})`; `hasActiveLocalRecordForAttachments({moduleId,docTypeName,recordId})`; `listRecords({moduleId,docTypeName,scope,search='',filterField,filterContains='',sortField,ascending=true,limit=200,readableFields})`; `listUnqueuedRecords({scope,limit=1000})`; `countRecords(String moduleId)`; `getHierarchyDescendants({moduleId,docTypeName,recordId,scope,readableFields})`; `listHierarchyParentCandidates({moduleId,docTypeName,scope,currentRecordId})`; `close()` | 6154–6429, 6662–6818 | Record/schema repositories and coordinator lifecycle. Preserve filters, limits, projection, Host state, and close behavior. |
| `listLocalRelationships({moduleId,sourceDocType})`; `addRelationshipLink({moduleId,sourceDocType,relationshipId,sourceRecordId,targetRecordId,scope})`; `getRelationshipTargets({moduleId,sourceDocType,relationshipId,sourceRecordId,scope})`; `removeRelationshipLink({...same identity fields})` | `parts/extension_store_relationships.part.dart:240–480` | Relationship repository; link + endpoint checks remain within transaction. |
| `resetDocumentNumberSequence({moduleId,docTypeName})`; `previewDocumentNumber({moduleId,docTypeName,scope,at})` | `parts/local_numbering.part.dart:249–293,447–486` | Numbering repository; allocation remains in the record write transaction. |

`RecordScope` is immutable identity/scope input and retains its validation/serialization contract (`extension_store_models.part.dart:116–137`). `LocalWorkspaceSession` carries workspace/user/display identity and the in-memory session token (`local_extension_store.dart:254–324`); the token must remain bound to the opened store instance. `LocalRecordFieldPermissions` stores immutable readable/writable/creatable sets (`extension_store_models.part.dart:290–303`).

Public store properties/getters also include `platformApiVersion`, `enforceLocalIdentity`, and `authenticatedLocalSession` (`local_extension_store.dart:361–365,1296–1302`). Public DTOs and compatibility names to preserve: `LocalWorkspaceInfo`, `LocalSchemaChangePreview`, `LocalPackageUpdatePreview`, `LocalExtensionUpdateRecoveryPoint`, `LocalExtensionRollbackPreview`, `LocalExtensionRemovalImpact`, `LocalSchemaMigrationHistoryEntry`, `LocalExtensionRelease`, `LocalDependencyIssue`, `LocalDependencyPreview` (constructors and fields at `local_extension_store.dart:36–252`); `ExtensionState`, `LocalExtension`, `LocalCustomizationEntry`, `RecordScope`, `HostConnectionProfile`, `LocalExtensionRecord`, `ExtensionStoreException`, `LocalRecordFieldPermissions` (`parts/extension_store_models.part.dart:3–304`); and `LocalRelationshipDefinition` (`parts/extension_store_relationships.part.dart:6–126`). Preserve every constructor field, JSON/storage key, enum wire value, exception code/message and `toString`; do not change `ExtensionStoreException(code,message)` or error codes. Keep `authenticatedLocalSession`/`enforceLocalIdentity` access compatibility for internal callers pending specific lead approval; never broaden credentials/session access.

### 2.2 Other public application/database surfaces

| Path and public surface | Current behavior and proposed compatibility |
|---|---|
| `lib/src/database/app_database.dart:1–99`: `VentioPlatformTarget`, `LocalDatabaseBackend`, `localDatabaseBackendFor(VentioPlatformTarget)`, `databaseFactoryForCurrentPlatform()`, `ventioApplicationSupportDirectory()`, `openDefaultCommandQueue()`, `openDefaultExtensionStore({bool enforceLocalIdentity=false})`, `openStandaloneCommandQueue()`; `openDefaultLocalDiagnosticsStore()` belongs to `lib/src/diagnostics/local_diagnostics.dart:16–22` | Preserve import path and signatures. `openDefaultExtensionStore` resolves app support path and `ventio_extensions.sqlite3`, then opens the store. C5 may move concrete factory/composition while this file forwards. Standalone queue remains `:memory:`; durable Host queue stays unopened. |
| `lib/src/platform/workspaces/local_workspace_service.dart:6–79`: const constructor `(LocalExtensionStore,{DiagnosticEventSource?})`; `loadWorkspace()`, `createWorkspace({workspaceName,ownerDisplayName,username,password})`, `requiresOwnerReauthentication()`, `reconfigureRestoredOwner({ownerDisplayName,username,password})`, `signIn({username,password})`, `signOut()` | Diagnostic wrapper around identity facade. Keep old path/constructor and error rethrow semantics if moved to `identity/local_workspace_service.dart`. |
| `lib/src/platform/applications/local_application_service.dart:17–670`: `LocalApplicationRemovalPreview`, `LocalApplicationPurgeResult`, `LocalApplicationService` | Preserve public DTO constructors/fields and the service's entire public delegating API. It also owns the existing coordinated non-DB flows for attachment counts/archive/restore/clone/template setup. Do not turn it into a SQL or global service locator. |
| Caller APIs include extension/doctype/package/customization/removal methods; `createLocalBackup`, `preflightLocalRestore`, `instantiateTemplate`, `previewApplicationClone`, `cloneApplication`; record reads/writes/hierarchy/number preview; attachment actions through `LocalRecordAttachmentService`. Caller source list is in §3.2. | Service remains a compatibility facade; internal owner mapping requires exact signature retention and call-through parity. |

### 2.3 Existing private cross-part coupling

The five declared parts (`local_extension_store.dart:14–18`) share a single Dart library. Private names are therefore not isolated implementation details: the models part supplies `LocalExtensionRecord` and storage decoding; constraints calls record/schema lookups and delete guards; relationships calls schema/record methods and table constants; numbering reads/writes `local_numbering_counters` and record tables; validation part owns helper validators called by schema and records. The top-level `_withLocalDatabaseWriteQueue` and `_localDatabaseWriteQueues` (`local_extension_store.dart:321–345`) plus private DB/table/session/clock state are reachable throughout the library. Moving only part files will not establish a module boundary. Do not expose private identifiers publicly just to make a move compile.

## 3. Callers, imports, tests, and migration map

### 3.1 Caller/import inventory

| Consumer path | Store/service surface used; target compatibility |
|---|---|
| `lib/main.dart:41–95,262–306,607–618` | Opens diagnostics, command queue, extension store; constructs workspace/application services and passes store into app. C5 composition-only migration; preserve startup/restore/lock sequence. |
| `lib/src/application_builder/extension_studio_page.dart` and `parts/{studio_shell,extension_details,doctype_builder,host_dialogs,local_sandbox,reports_and_widgets}.part.dart` | Store and `LocalApplicationService` for Builder/catalog/schema/package/preview/Host dialogs. Keep Builder and every part path unchanged; preserve old imports. |
| `lib/src/application_runtime/parts/dynamic_record_pages.part.dart` | Direct `LocalExtensionStore` and `LocalApplicationService` use for record lifecycle, hierarchy, Host conflict, attachments/printing. It is still a part of `extension_studio_page.dart`; do not move in R003. |
| `lib/src/platform/workspaces/{workspace_page.dart,parts/workspace_home.part.dart,parts/workspace_views.part.dart,parts/metadata_customization.part.dart,parts/data_import.part.dart}` | Direct store plus services for workspace screens, metadata, import; includes retained Wave 2 caller paths. Keep unchanged and offline behavior dormant. |
| `lib/src/platform/workspaces/local_sandbox_service.dart:34–51,256` | Opens independent disposable in-memory/sandbox store and uses store directly. Preserve factory/path/identity options and shutdown. |
| `lib/src/platform/attachments/local_record_attachment_service.dart:8–205` | Uses current session, `requireLocalPermission`, `getRecord`, `deleteLocalRecord`, and `withBackupSnapshotLock`; depends on local-only/pending/Host checks and delete journal. Retain path and store facade. |
| `lib/src/platform/backup/local_workspace_backup_service.dart:54–69` and restore service | Uses backup snapshot lock and current path/schema/version state; preserve methods and files in place. No backup/restore extraction in R003. |
| `lib/src/database/queued_record_reconciliation.dart`, `local_command_queue.dart`, `workspace_store.dart`, `src/host/**`, `src/synchronization/**` | Retained Host queue/receipt/record projection callers. Keep exact facade methods, IDs, and contracts; no Host implementation edits. |
| `lib/ventio_native_client.dart`, host credential barrel, tests importing `application_manager/local_extension_store.dart` | Public/legacy paths remain stable; add forwarding exports only where approved, never duplicate implementation. |

### 3.2 Existing preservation test inventory

All listed paths are inputs to the future R006 lead-owned deduplicated acceptance batch; no test file is edited at C0 and every check is **NOT_RUN** for this mission. Preserve assertion IDs and test semantics.

| Behavior family | Existing source tests / assertions to preserve |
|---|---|
| Store public API, lifecycle, package round-trip, authorization and errors | `test/application_manager/extension_store_test.dart`; `stage021_application_creation_test.dart`; `stage022_application_versions_test.dart`; `stage023_extension_dependencies_test.dart`; `stage024_version_compatibility_test.dart`; `stage025_application_installation_test.dart`; `stage028_application_updates_test.dart`; `stage029_update_rollback_test.dart`; `stage030_removal_data_protection_test.dart`; `stage031_application_removal_test.dart`; `stage032_customization_package_test.dart`; `stage033_customization_inheritance_test.dart`; `stage035_application_templates_test.dart`; `stage036_application_cloning_test.dart`. |
| Constraints, relationships, children, hierarchy, numbering, schema and migration atomicity | `test/application_manager/stage009_constraints_test.dart`; `stage010_relationships_test.dart`; `stage011_child_tables_test.dart`; `stage012_hierarchy_test.dart`; `stage013_calculations_test.dart`; `stage014_numbering_test.dart`; `s010_s014_schema_migration_test.dart`; `test/database/local_transaction_safety_test.dart`. |
| Store/schema UI and installed caller compatibility | `test/application_builder/extension_studio_test.dart`; `stage022_version_history_test.dart`; `stage023_dependency_package_preview_test.dart`; `stage025_application_installation_ui_test.dart`; `stage026_application_preview_test.dart`; `test/platform/workspaces/metadata_customization_editor_test.dart`. |
| Local identity/session/authorization/startup and service composition | `test/platform/standalone_foundation_test.dart`; `test/administration/account_gate_test.dart`; `account_sign_in_test.dart`; `session_race_test.dart`; `test/database/app_database_test.dart`. |
| Backup/restore, archive safety, attachment authorization/journal and separate DB lifetime | `test/platform/backup/local_workspace_backup_service_test.dart`; `local_workspace_restore_service_test.dart`; `test/platform/attachments/local_attachment_store_test.dart`; `local_record_attachment_service_test.dart`. |
| Host receipt/reconciliation, pending markers and dormant boundaries | named receipt/reconciliation cases in `test/application_manager/extension_store_test.dart`, `test/application_builder/extension_studio_test.dart`, `test/database/official_inventory_host_sqlite_integration_test.dart`; `test/database/local_command_queue_test.dart`; `test/application_runtime/host_backed_extension_flow_test.dart`; relevant synchronization tests. |

The source-level list above is a preservation inventory, not a claim every test applies to each extraction. Before a future move, map concrete assertion names to moved symbols and update import paths only. Do not weaken or delete assertions. The exact S017 lifecycle discrepancy and unresolved local deletion observation are retained in §8.

### 3.3 Exact R003 target and compatibility map

| Existing implementation/source | Canonical target from A-002 | Compatibility / owner / C stage |
|---|---|---|
| `application_manager/local_extension_store.dart`: queue, transaction wrapper, connection-bound state | `local_data/local_store_transaction.dart` | Existing store path remains the sole facade; LocalTransactionCoordinator owner, C1. |
| Store DDL, `onCreate`, `onUpgrade`, helper table creation and DB version configuration | `local_data/local_store_schema.dart` | Exact DB version 25, DDL, constraints, migration order, keys retained; schema adapter behind facade, C3. |
| Store workspace/owner identity and in-memory local session | `identity/local_identity_repository.dart` | Old store/service paths forward; session behavior must remain bound to coordinator/store, C2. |
| `platform/workspaces/local_workspace_service.dart` | `identity/local_workspace_service.dart` | Keep original path as forwarding export/adapter; preserve diagnostic source API, C2. |
| Extension list/draft lifecycle and module catalog methods | `applications/application_catalog_repository.dart`; `applications/application_lifecycle_repository.dart` | Facade + `LocalApplicationService` unchanged, C2 then C4. |
| Package import/export, dependency preview, immutable releases, recovery/rollback, customizations | `applications/package_repository.dart` | Facade retains every legacy API and failure; C4 after frozen transaction context. |
| DocType definition validation, transition preview/save, history and migration adapters | `schema/local_schema_repository.dart`; `schema/schema_validation.dart` | No concrete dependency on record repository; same transaction supplied by coordinator, C3. |
| Record CRUD, pending and conflict projection, hierarchy, constraints, relationship links | `records/local_record_repository.dart`; `records/local_record_service.dart`; `records/local_relationship_repository.dart` | Old store path delegates; Host operations remain facade-owned unless lead separately approves, C4. |
| Numbering part and counter allocation/preview | `records/local_numbering_repository.dart` | Old extension remains available through facade; allocation participates in record transaction, C4. |
| `database/app_database.dart` factory/path/open convenience | `local_data/sqlite_factory.dart` | Existing API forwards; actual app composition stays at C5. |
| `lib/main.dart` startup and application lifecycle | `app/app_composition.dart`; `app/app_lifecycle.dart` | Only at C5, after C1–C4; preserve exact lock/restore/open/auth order. |
| Builder/runtime, attachments, backup/restore, Host, Core, Postgres, wave2, tests outside explicit C0-approved paths | unchanged | Explicitly retained; no ownership transfer by directory name. |

Unresolved placement: common store DTOs, ExtensionStoreException, LocalExtension/RecordScope/Record models, bundle/customization codecs, Host profile/receipt models, extension state enum, and relationship definition are shared today across facade and modules. Do not place/rename these until C0 review freezes the minimum neutral contract location and confirms API exports. The small schema/record ports proposed below are the only justified neutral contracts now.

## 4. SQLite lifecycle, tables, transactions, and authorization

### 4.1 Connection and lifecycle facts

`LocalExtensionStore.open` (`local_extension_store.dart:367–455`) validates platform semantic version, opens one SQLite connection at the passed path with `DatabaseFactory`, `singleInstance` forwarded, schema version **25**, and `onConfigure` applies `foreign_keys=ON`, WAL, `synchronous=FULL`, `busy_timeout=5000`. It creates `LocalExtensionStore` with that same connection, path-derived write queue key, injected clock, platform API version and identity enforcement flag. `close` closes that connection and invalidates store use (`6426–6430`). Main default path is `ventio_extensions.sqlite3` under app support (`app_database.dart:79–88`). Preserve all configuration and open/close order.

The process-local queue keys normalized absolute paths (case-folded on Windows); `:memory:` keys include connection identity (`local_extension_store.dart:321–345`). `_runLocalWriteTransaction` checks open, enqueues by that key, calls `Database.transaction(action, exclusive:false)`, and retries only SQLite primary result 5/6 (BUSY/LOCKED), at most eight retries, with exponential delay `20 << attempt` milliseconds (`7284–7308`). Retried closures reread current state. Existing stable exception behavior on exhausted/non-lock failures is rethrow. `_saveDocTypeInTransaction` and custom-field transition helpers receive the already-open `Transaction`; they must not reenter a public transaction wrapper. Some historical paths use direct `database.transaction` or queue-only operations; preserve their actual scope until reviewed.

### 4.2 Table and schema inventory

| Current table / schema objects | Owner target | Key constraints/compatibility |
|---|---|---|
| `local_extensions` | application catalog/lifecycle + schema metadata owner | `module_id` primary key; state enum; dependencies/report/print JSON; installed package snapshot; `installation_state`; immutable IDs. |
| `local_extension_doctypes` | schema | PK `(module_id,doctype_name)`, version >0, metadata/custom-fields JSON, FK module cascade. |
| `local_extension_records` | records | PK `record_id`; scope columns; `sync_state='LOCAL_ONLY'`; explicit authority states, revision/status/deletion checks, Host pending/conflict/field permission projections; FK DocType restrict. Scope index. |
| `local_relationship_links` | relationships | Stable source/target record identities, declared delete behavior, uniqueness/FKs; created/migrated by helper functions. |
| `local_numbering_counters` | numbering | Counter key/sequence state; allocated under record transaction; deleted-number reclaim and duplicate checks remain exact. |
| `local_schema_migration_history` | schema/migration | PK includes module/DocType/version edge; `to_version=from_version+1`; checksum/count/time; DocType FK restrict. |
| `local_extension_versions` + immutable trigger | package/versioning | Unique `(module_id,version)` and immutable released content; exact release digest/snapshot retained. |
| `local_extension_update_recovery_points` | package/recovery | Recovery snapshot tied to module/version path; insert, apply and rollback in same update transaction. |
| `local_extension_customizations` | package/schema overlay | Identity/foreign keys and enabled overlay state; update/rebase/schema validation coupling retained. |
| `local_workspace`, `local_users` | identity | Stable UUIDs; first owner/workspace creation atomic; password verifier only, owner credentials removed from backups and reconfigured after restore. |
| `local_host_profile`, `local_host_record_read_denials`, `local_host_field_permissions`, `local_host_setup_draft` | retained Host compatibility | Scoped identity keys and existing FKs; never activate or widen in standalone path. |

DDL locations: initial DB/table creation `local_extension_store.dart:379–514`, ordered upgrade guards `517–760`; helper tables/indices `768–885`; relationship table/migration logic in relationships part; host draft table `1463–1477`. This document does not restate SQL text because the source DDL itself is the byte/behavior preservation baseline: version **25**, exact order, SQL, names, defaults, checks, FKs, triggers, indices, and migration version thresholds must remain unchanged.

### 4.3 Operation-to-transaction and access map

| Operation families / source | Read set → write set (at logical table level) | Transaction initiation / commit / retry | Authorization/session timing |
|---|---|---|---|
| Workspace create `1091–1165`; restored-owner reconfigure `1182–1237` | workspace/user existence → `local_workspace`, `local_users`; create both in one write | `_runLocalWriteTransaction`; queue + transaction + commit; rollback on failure and retry only busy/locked | Fresh-owner preconditions and verifier construction before write; session established only after committed identity state. |
| Owner sign-in/info `1067–1089,1167–1287` | workspace/users → no DB write except restored owner reconfigure | Queries directly; no transaction required; reconfigure uses write wrapper | Password verifier checked before `_establishLocalSession`; token is store-instance scoped; `requireLocalPermission` uses current session and permission. |
| Extension create/catalog/lifecycle `1350–1462,3548–3613,4713–4844` | extensions/dependencies/versions → extensions | write methods use coordinator wrapper; reads direct | Owner session + module permission checked before write and relevant dependent checks inside transaction. |
| Host setup/profile/denial `1463–1695` | Host profile/denial/draft + extensions → corresponding Host table | Several direct DB insert/delete calls are not inside `_runLocalWriteTransaction`; preserve direct durability/atomic semantics as-is and lead must decide if C1 preserves these separately | Host gate/profile scope; standalone still must not enable Host I/O/queue. Never merge into local identity auth. |
| Customization import/enable/rebase `1758–2014` | extensions/customizations/DocTypes → customizations and (rebase) overlays | transaction helper; rebase rewrites overlays within one transaction | session/permission before operation; overlays validated against same current base state. |
| Package preview/export/install `2015–2511,2926–3151` | extensions, DocTypes, records, history, customizations, dependencies → none for preview; install commits described below | Preview reads, no mutation. Some nested package comparisons use `_database.transaction` for a snapshot without public wrapper (e.g. `2440`); inspect and preserve exact read boundary. | owner session; checksum/version/platform/dependency/migration validation; preserve data-only package rejection. |
| Release `2512–2583` | extensions/bundle/release history → immutable version row | `_withLocalDatabaseWriteQueue` and direct `_database.transaction` (`2515–2577`); queue serialization, transaction commit; existing custom retries only in wrapper if invoked | owner/package permission and semantic version/integrity checked before insert. |
| Rollback `2713–2837` | extension, DocTypes, records, history, numbering, recovery → replace extension/schema/record state and recovery history | `_runLocalWriteTransaction`; snapshot comparison, restoration and deletions/updates/inserts in one transaction | owner permission and current recovery point/version match checked before mutation and transaction. |
| Bundle update/install `installBundle` `3152–3547` | extensions/dependencies, DocTypes, records, schema history, numbering, customizations → recovery point + extension/DocType/records/history/numbering/overlays | `_runLocalWriteTransaction` wraps full unit; no nested coordinator call from helpers; all schema/data/version/recovery changes commit or rollback together. | package and application permissions, dependency state, version monotonicity, schema path/checksum and overlay validation occur before and/or within transaction against its current reads. |
| DocType preview/save `3714–4613` | extensions, DocTypes, records/child data, relationships, numbering/history, customization overlay → DocTypes/records child data/relationships/numbering/history/extension metadata | preview uses reads only; save calls `_runLocalWriteTransaction`, private `_saveDocTypeInTransaction(Transaction)` shares exact transaction with migration scans/writes and history | revalidate owner permission and active state inside save path; custom-field transition validation queries existing records/constraints before writes. |
| Report/print metadata `4614–4712` | extension metadata → report/print JSON in extensions | each operation uses `_runLocalWriteTransaction` | module permission and metadata validation before write. |
| Removal/purge `4824–4969` | dependencies, extensions, records, history, attachment service/archive → extension/record tombstones or purge rows | preview reads. Purge is `_runLocalWriteTransaction` after verified archive/explicit confirmation; reject active/dependent/attached or changed reviewed impact. Removal does not purge by default. | reauthenticate/owner permission; ensure reviewed count/data still match before destructive writes; attachment count and archive checks remain service-level. |
| Record create/update/amend/delete `4993–5672` | DocTypes, records, numbering, references, child tables, constraints, relationship links → records and child/numbering state | `_runLocalWriteTransaction`; parent row + child row writes + number assignment + relationship constraints share one transaction. Soft delete also applies relationship policy/reclaim. | permission + current `RecordScope` + schema access + Host/pending/deleted/revision checks inside write, with expected revision preventing stale updates. |
| Mark pending, receipt, Host projection/conflict `5322–6144` | records, profile/field permission, command ID/receipt → pending/authority/revision/conflict/field projection columns | Local marking is a direct update path at 5339; receipt and projection methods use write transaction at 5795/5894; conflict resolution at 6037. Preserve this variation and external receipt order. | Require matching scoped identity, pending command/receipt identity, Host enabled gate and field permissions; no projection may make pending Host data appear LOCAL_ONLY. |
| Record/hierarchy/relationship queries, numbering preview `6154–6818`, relationship part, numbering part | extensions, DocTypes, records, relationships, counters → no writes except reset sequence and link add/remove operations | Query methods read directly or use executor/context passed by caller. Relationship mutations use one store write wrapper; number allocation takes `Transaction` from parent record write; preview no mutation; reset uses write transaction. | Read permission and field projection; hierarchy cap 10,000; scope and visibility filters apply. |
| Attachment delete `local_record_attachment_service.dart:191–220`; attachment store `706–810` | separate attachment DB metadata/files/journal + local record table | Journal commits first in attachment DB; main store `deleteLocalRecord` soft-deletes separately; recovery checks record state and cleans metadata/files idempotently. No cross-DB atomic transaction exists. | Session/permission and parent re-read before journal; refuse pending/Host-owned records; cleanup runs under attachment authorization. |
| Backup/restore `local_workspace_backup_service.dart`, `local_workspace_restore_service.dart` | store DB, attachment DB/files, manifest/hashes, restore journal and lock | snapshot queues/locks serialize stores; restore startup lock/recovery precede opening either DB. Preserve separate lifecycle and rename/rollback protocol. | Owner reauthentication after restore; credentials excluded; pending Host markers and durable Host queue preserved untouched. |

## 5. Proposed internal contracts and dependency graph

These are concrete candidate Dart contracts for lead approval, not code additions. If the implementation review cannot provide the executor without importing sqflite through application or schema boundaries, keep the affected flow cohesive in the old facade until a safe neutral contract is approved.

```dart
typedef LocalReadWork<T> = Future<T> Function(LocalReadContext context);
typedef LocalWriteWork<T> = Future<T> Function(LocalWriteContext context);

abstract interface class LocalTransactionCoordinator {
  Future<T> read<T>(LocalReadWork<T> work);
  Future<T> write<T>(LocalWriteWork<T> work);
  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(File databaseFile) work,
  );
  Future<void> close();
}

abstract interface class LocalReadContext {
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool distinct = false,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  });
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [List<Object?>? arguments]);
}

abstract interface class LocalWriteContext implements LocalReadContext {
  Future<int> insert(String table, Map<String, Object?> values,
      {String? nullColumnHack, ConflictAlgorithm? conflictAlgorithm});
  Future<int> update(String table, Map<String, Object?> values,
      {String? where, List<Object?>? whereArgs,
       ConflictAlgorithm? conflictAlgorithm});
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs});
  Future<int> rawInsert(String sql, [List<Object?>? arguments]);
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]);
  Future<int> rawDelete(String sql, [List<Object?>? arguments]);
  Future<void> execute(String sql, [List<Object?>? arguments]);
}

abstract interface class LocalRecordDataPort {
  Future<List<LocalRecordData>> readForSchemaMigration(
      LocalReadContext context, LocalSchemaKey key);
  Future<void> replaceMigratedData(
      LocalWriteContext context, LocalRecordData replacement);
  Future<int> countUsingField(LocalReadContext context,
      LocalSchemaKey key, String fieldName);
}

abstract interface class LocalSchemaReadPort {
  Future<LocalSchemaSnapshot?> loadSchema(
      LocalReadContext context, LocalSchemaKey key);
  Future<bool> isActive(LocalReadContext context, String moduleId);
}
```

`LocalRecordData`, `LocalSchemaKey`, and `LocalSchemaSnapshot` are immutable internal transport values whose fields must be copied exactly from existing row keys/JSON and Core schema types; their exact field set is unresolved until symbol-level implementation review. The two persistence ports receive an already-scoped context and cannot start/commit transactions. They must not expose the raw `Database` or `Transaction` beyond the local_data implementation. The callback has lexical lifetime only: do not store context or return it; close invalidates coordinator; reject nested public `write()` from within a write callback (helpers instead accept `LocalWriteContext`). `write` invokes the full callback again only for existing retryable BUSY/LOCKED errors, preserving current limit/backoff and fresh reads. `read` is connection-bound and read-only; read operations participating in a write use that write context instead.

Proposed acyclic graph (arrows are imports/dependencies):

```mermaid
flowchart TD
  Facade[LocalExtensionStore compatibility facade]
  Service[LocalApplicationService / LocalWorkspaceService]
  Tx[local_data transaction + schema + factory]
  Contracts[neutral local_store_contracts]
  Identity[identity repository]
  Apps[applications catalog/lifecycle/package]
  Schema[schema repository + validation]
  Records[records + numbering + relationships]
  UI[existing UI / Builder / runtime / backup / attachments]
  Service --> Facade
  UI --> Service
  UI --> Facade
  Facade --> Identity
  Facade --> Apps
  Facade --> Schema
  Facade --> Records
  Identity --> Tx
  Apps --> Tx
  Schema --> Contracts
  Records --> Contracts
  Schema --> Tx
  Records --> Tx
  Schema -->|LocalRecordDataPort| Contracts
  Records -->|LocalSchemaReadPort| Contracts
  Contracts --> Tx
```

The orchestrator/facade owns cross-owner calls for install/update, schema save/migration, removal and recovery. Schema consumes record-data port only for migration scans/validation. Records consumes schema-read port for active definition/scope checks. Concrete repositories never import each other; neither imports application services/UI. Host reconciliation stays in facade pending separate lead-approved port. If an atomic unit currently invokes non-neutral Core validation, preserve Core dependency direction (Native may depend on Core; Core never depends on Native). No package dependency changes.

## 6. C1–C5 sequencing, work ownership, rollback

One sequential worker (this assignment) owns every implementation stage after an explicit RESUME. Current authorization remains C0 only. Exact per-stage target ownership:

| Stage | Source/symbol batch and owner | Exit evidence and compatibility | Rollback |
|---|---|---|---|
| C1 | `local_extension_store.dart`: process queue, normalized queue key, connection owner state, retrying transaction wrapper and close lifecycle → `local_data/local_store_transaction.dart`. | Single connection owner; same executor callback; preserve path key, `singleInstance`, queue identity/order, idempotent close, `exclusive:false` only for retrying wrapper, primary codes 5/6 and eight retries after initial attempt at `20 << attempt` ms. No new read wrapper, retry policy or nested-call behavior. | Revert C1 commit as one unit; keep facade forwarding and operation callbacks in place. |
| C2 | Workspace/user/session fields/methods → `identity/local_identity_repository.dart`; workspace service → `identity/local_workspace_service.dart`; independent catalog/draft/package metadata and customization/release operations → `applications/application_catalog_repository.dart` and `package_repository.dart`. Keep install/update/migration/rollback in facade for C3. | Public APIs, UUID/session token lifetime, verifier, restored owner, permission and diagnostic behavior, package JSON/release integrity unchanged. | Revert identity/catalog leaf extraction; keep any operation coupled to schema/data migration in facade. |
| C3 | DDL/schema callbacks/helpers and schema/validation/history/migration methods → `local_data/local_store_schema.dart`, `schema/local_schema_repository.dart`, `schema/schema_validation.dart`; lifecycle/install/update/rollback methods move only with their complete atomic transaction units. | Exact DB v25 DDL/order, constraints, preview, migration checksum/count, record/schema/history atomicity and child IDs retained. | Revert whole affected schema/lifecycle unit if atomicity or import direction is not source-proven; do not partially move DDL/migrations. |
| C4 | Records/numbering/relationships/constraints → `records/local_record_repository.dart`, `local_record_service.dart`, `local_numbering_repository.dart`, `local_relationship_repository.dart`; move remaining independent catalog/package pieces not moved in C2/C3. | Facade APIs and type identity stable; parent/child writes, numbering, authorization, Host pending/reconciliation and separate attachment journal preserved. Keep coupled Host methods behind facade. | Revert the affected record unit as one transaction-preserving change; keep inseparable flows behind facade. |
| C5 | `app_database.dart` concrete factory + main composition/lifecycle → `local_data/sqlite_factory.dart`, `app/app_composition.dart`, `app/app_lifecycle.dart`; changes limited to `lib/main.dart` and `lib/src/app/**` plus explicit C0 target. | Startup order: argument/mode, lock, interrupted restore, open store/queue, diagnostics, app/auth. Preserve standalone in-memory queue, Host explicit path, no DB open before restore recovery, and old convenience entry points. | Revert composition extraction; restore existing main/open helpers as canonical until all existing consumers compile in the authorized acceptance gate. |

Not owned in R003: Builder/runtime parts and `extension_studio_page.dart`; attachments and backup source/services; app UI, Wave2, Host, Core/Postgres, schema migrations/DDL changes, manifests/dependencies, tests outside explicit assignment, progress dashboard. Read-only consumers only unless the final C0 map and later lead directive explicitly approve a directly affected test path.

**D-003 binding order correction:** The table above follows the lead-approved 06/07 order: C1 transaction mechanics; C2 identity and independent catalog/draft/package metadata; C3 schema plus lifecycle/install/update/rollback when they form atomic units; C4 records/numbering/relationships plus remaining independent catalog/package pieces; C5 factory/composition/startup. The earlier C0 placement of lifecycle/install/update and package methods is superseded. C2 does not relocate migration, install, update or rollback responsibility out of the facade; C3 may move these only with the complete transaction unit.

## 7. Preservation assertions and future verification inventory

Every item is a planned assertion/command only. **Mission execution status: NOT_RUN.** Lead/owner will deduplicate selectors and authorize one integrated R006 batch; no command below authorizes execution.

| Assertion family (preserve named existing cases) | Main source test(s) | Future exact candidate command (run from `packages/ventio_native_client`) |
|---|---|---|
| Transaction queue serializes same-path writers; rollback on injected failure; busy/locked retry and stable non-lock error behavior | `test/database/local_transaction_safety_test.dart`; `test/application_manager/extension_store_test.dart` transaction cases | `flutter test --no-pub --reporter expanded test/database/local_transaction_safety_test.dart test/application_manager/extension_store_test.dart` |
| Workspace create is atomic; owner session/token binding, auth-required access, owner verifier and permission checks | `test/platform/standalone_foundation_test.dart`; administration account gate/sign-in/session race | `flutter test --no-pub --reporter expanded test/platform/standalone_foundation_test.dart test/administration/account_gate_test.dart test/administration/account_sign_in_test.dart test/administration/session_race_test.dart` |
| Schema v14/v20+ DB upgrade, exact DDL behavior, migration checksums/history, records/children/relations rollback | `test/application_manager/s010_s014_schema_migration_test.dart`; `stage011_child_tables_test.dart`; `stage016`/`stage017` covered named cases in migration file | `flutter test --no-pub --reporter expanded test/application_manager/s010_s014_schema_migration_test.dart test/application_manager/stage011_child_tables_test.dart` |
| Number uniqueness/sequence allocation and delete reclaim | `test/application_manager/stage014_numbering_test.dart`; constraint tests | `flutter test --no-pub --reporter expanded test/application_manager/stage014_numbering_test.dart test/application_manager/stage009_constraints_test.dart` |
| Package install/update atomicity, immutable version, recovery point, rollback, dependency and overlay parity | package lifecycle test files in §3.2 | `flutter test --no-pub --reporter expanded test/application_manager/stage021_application_creation_test.dart test/application_manager/stage022_application_versions_test.dart test/application_manager/stage023_extension_dependencies_test.dart test/application_manager/stage024_version_compatibility_test.dart test/application_manager/stage025_application_installation_test.dart test/application_manager/stage028_application_updates_test.dart test/application_manager/stage029_update_rollback_test.dart test/application_manager/stage032_customization_package_test.dart test/application_manager/stage033_customization_inheritance_test.dart` |
| Record scope, expected revisions, child IDs, hierarchy, relationships, reference/unique constraints, pending/receipt/conflict projections | store relationship/child/hierarchy/calculation test files in §3.2 plus `test/database/local_command_queue_test.dart` and reconciliation cases in `test/application_builder/extension_studio_test.dart` / `test/database/official_inventory_host_sqlite_integration_test.dart` | `flutter test --no-pub --reporter expanded test/application_manager/stage009_constraints_test.dart test/application_manager/stage010_relationships_test.dart test/application_manager/stage011_child_tables_test.dart test/application_manager/stage012_hierarchy_test.dart test/application_manager/stage013_calculations_test.dart test/database/local_command_queue_test.dart test/application_builder/extension_studio_test.dart test/database/official_inventory_host_sqlite_integration_test.dart` |
| Store import compatibility, service forwarding, app factory default and no-network startup | `test/database/app_database_test.dart`; `test/platform/standalone_foundation_test.dart`; `test/application_builder/extension_studio_test.dart` | `flutter test --no-pub --reporter expanded test/database/app_database_test.dart test/platform/standalone_foundation_test.dart test/application_builder/extension_studio_test.dart` |
| Attachment auth, parent revalidation, cleanup journal recovery and backup/restore separation | attachment service/store plus backup/restore tests | `flutter test --no-pub --reporter expanded test/platform/attachments/local_attachment_store_test.dart test/platform/attachments/local_record_attachment_service_test.dart test/platform/backup/local_workspace_backup_service_test.dart test/platform/backup/local_workspace_restore_service_test.dart` |
| C0/architecture dependency direction, forbidden imports, facade/export signature compatibility | no complete dedicated architecture assertions were located at baseline; add the approved compatibility/import-boundary assertion at `test/architecture/r003_compatibility_test.dart` in an authorized implementation checkpoint | `flutter test --no-pub --reporter expanded test/architecture/r003_compatibility_test.dart` (future file; NOT_RUN) |
| R006 combined formatter/analyzer/full Native suites and Windows acceptance | lead-owned deduplicated policy batch | **Not scheduled here.** Policy requires one explicit owner authorization; no analyzer/format/build command is proposed for C0. |

These candidate commands overlap and must not be naively concatenated into repeated runs. In particular a broader extension-store/application-manager selector may subsume several focused files. The lead determines one deduplicated batch. The future Windows S020 executable smoke is described separately below and remains NOT_RUN.

## 8. Outstanding acceptance obligations, unknowns, and risks

### S020 exact Windows executable and lock obligation

The current source reports S020 `IMPLEMENTED_WINDOWS_PENDING`; integration review and issue [#13](https://github.com/abedkilany/Ventio/issues/13) show direct automated Windows tests passed, but **real executable restore startup and independent live-process lock conflict remain open**. The issue specifies a disposable source workspace with two declarative packages, records, attachment; create backup outside source support; use a separate disposable target support directory; from the executable directory run:

```powershell
$env:VENTIO_APP_SUPPORT_DIRECTORY = '<absolute-disposable-target-support-directory>'
.\ventio_native_client.exe --restore-local-backup "<absolute-disposable-backup-folder>"
```

Expected: Windows `GetDiskFreeSpaceEx`; process lock acquired before opening either workspace DB; restored DBs and attachment bytes equal backup; same workspace/owner IDs with new credential gate; pending Host marker values retained; durable Host queue untouched/unopened/unexecuted/untransmitted; no restore journal/staging/rollback debris after completion. While one Ventio process holds the workspace, attempt a second executable restore and assert it is rejected without replacing the workspace. Exact executable build/fixture preparation must occur only in its separately authorized Windows gate, on disposable data. None of these commands/assertions were executed here.

### Preserved known gaps and evidence discrepancies

- **S013:** roadmap scope remains wider than current bounded `multiply`/`sum` support. The integration review records missing typed conditional calculations, division/divide-by-zero behavior, and explicit rounding policy. Refactor must preserve current code without narrowing or silently implementing unrelated capability work.
- **S017:** historical central issue notes possible bypass of migration history in package installation; current source at this baseline calls `_validateMigrationHistory`, `_migrateLocalRecords`, `_recordSchemaMigrations` from install/update and DocType save. This is an evidence/source discrepancy, not proof the concern is closed. Lead should reconcile exact lifecycle paths/assertions during C3/C4 review.
- **Local record deletion:** integration evidence retains an unresolved deletion result/diagnostic: preserve the existing assertion and do not repair as refactoring without authorized scope. Attachment deletion is a separate journaled operation as §4.3 documents.
- **Other obligations:** preserve S020, S013, S017, S020 prerequisites, S028/S029 restore/recovery dependencies, and all roadmap acceptance gaps. No acceptance count/status changes are made by C0.

### Unresolved design cases requiring lead review before code movement

1. Exact immutable model/DTO and `ExtensionStoreException` file placement and public barrel exports.
2. Keep legacy Host setup/profile draft methods and receipt/projection methods as one facade-owned unit or move only behind internal adapters; no Host code/contracts may change.
3. Current transaction exceptions: direct Host table insert/delete; direct release transaction; snapshot/read transaction in package preview; direct pending marker update; methods calling transaction-aware private helpers. Confirm each stays semantically identical under C1 before assigning ownership.
4. Exact table ownership for report/print/customization metadata and whether schema `saveDocType` continues orchestration in facade while schema owner handles adapter operations.
5. Candidate port DTO field definitions and whether all migration scan/update needs can be expressed without making Core depend on Native. If not, retain the cohesive transaction path rather than invent a broad generic repository.
6. Source-traced table sets above are logical families; before extraction, record SQL-level exact read/write columns and invocation paths for each selected method against the implementation diff. C0 does not authorize broad query rewrites.

### Review checklist for lead

- [ ] Confirm C0 matches A-002 canonical paths and A-003/A-004 transaction/port boundaries.
- [ ] Confirm facade/public path, constructors, enums, DTOs, method defaults, errors and service APIs are fully preserved.
- [ ] Review all part-private cross-access before freezing DTO/helper placement.
- [ ] Review operation-specific direct transactions and non-transaction writes as listed above; no accidental boundary widening/narrowing.
- [ ] Confirm exact SQL DDL, DB schema 25, upgrade sequence, indexes, constraints, migration checksums and package/record JSON are a strict no-change baseline.
- [ ] Confirm Session/owner permission checks occur at same time and remain in persistence layer.
- [ ] Confirm Host pending receipt/projection, attachment journal, backup/restore lock and pending queue remain independent and preserved.
- [ ] Resolve local deletion evidence and S017 discrepancy without changing R003 scope; keep S013 roadmap gap and S020 Windows smoke open.
- [ ] Select/correct any nonexistent test paths in the future deduplicated batch; keep all unexecuted verification NOT_RUN.
- [ ] Issue a specific RESUME only if the C0 design is approved and C1 scope is released. Until then C1–C5 are HOLD.

## 9. C0 outcome and readiness recommendation

C0 provides a concrete candidate coordinator/context contract, schema/record neutral ports, operation transaction map, compatibility inventory, target/ownership map, rollback checkpoints, test preservation plan, source evidence and unresolved review list. Recommendation: **C1 is conditionally design-ready after lead resolves the direct transaction exceptions and approves DTO/context ownership. C2–C5 are not released by this document.** The public store/service facade, DB v25 schema and every transaction boundary remain unchanged at the C0 checkpoint. No tests/analyzers/format checks/builds/Actions were run; no C1 code or test source was changed; no roadmap status or central dashboard was modified.
## Appendix A. Exact source declaration index

Declarations below are copied from the assigned source baseline with method bodies omitted. Constructor and public DTO signatures supplement §2.1. Line references identify the original declaration.

Public model fields are the exact `final` declarations in these DTOs and must be preserved: `LocalWorkspaceInfo` (workspaceId, workspaceName, ownerUserId, ownerUsername, ownerDisplayName, createdAtUtc); `LocalSchemaChangePreview` (currentVersion, nextVersion, recordCount, changedRecordCount, addedFields, renamedFields, removedFields, typeChanges, constraintChanges, blockingReasons); `LocalPackageUpdatePreview` (moduleId, installedVersion, packageVersion, dependencies, schemaChanges, blockingReasons); `LocalExtensionUpdateRecoveryPoint` (recoveryId, moduleId, fromVersion, toVersion, contentSha256, snapshot, createdAtUtc); `LocalExtensionRollbackPreview` (recoveryPoint, canRollback, hasWritesSinceUpdate, blockingReasons); `LocalExtensionRemovalImpact` (moduleId, version, state, recordCount, schemaHistoryCount, recoveryPointCount, releasedVersionCount, dependentModuleIds); `LocalSchemaMigrationHistoryEntry` (moduleId, docTypeName, fromVersion, toVersion, checksum, recordCount, appliedAtUtc); `LocalExtensionRelease` (moduleId, version, contentSha256, snapshotJson, releasedAtUtc); `LocalDependencyIssue` (code, moduleId, message, path); `LocalDependencyPreview` (rootModuleId, activationOrder, issues); model-part DTOs preserve these public final fields: `LocalExtension` (moduleId, displayName, description, version, dependencies, reportDefinitions, printFormatDefinitions, state, isInstalled, updatedAtUtc); `LocalCustomizationEntry` (moduleId, customizationId, package, enabled, createdAtUtc); `RecordScope` (organizationId, companyId, branchId); `HostConnectionProfile` (endpoint, tenantId, companyId, branchId, actorId, deviceId); `LocalExtensionRecord` (recordId, moduleId, docTypeName, scope, schemaVersion, revision, values, updatedAtUtc, hostRevision, pendingCommandId, authorityState, documentStatus, isDeleted, conflictRevision, conflictValues, readableFields, writableFields, creatableFields); `LocalRecordFieldPermissions` (readableFields, writableFields, creatableFields); `LocalRelationshipDefinition` (id, name, targetDocType, cardinality, onDelete). `LocalWorkspaceSession` has public final `workspaceId`, `userId`, `displayName`, and `permissions`, and a private `_token` field; its constructor is private and its token remains store-instance scoped. The application service DTOs preserve `LocalApplicationRemovalPreview(impact, attachmentCount)` and `LocalApplicationPurgeResult(purgedRecordCount, verifiedArchive)` fields.

Public computed/factory members that are not positional signatures include `LocalSchemaChangePreview.hasChanges`, `LocalSchemaChangePreview.canApply`, `LocalPackageUpdatePreview.canInstall`, `LocalPackageUpdatePreview.isUpdate`, `LocalExtensionRemovalImpact.hasDependents`, `LocalDependencyPreview.canActivate`, `LocalExtensionRelease.releaseId`, `LocalExtension.authorityState`, `LocalExtensionRecord.syncState`, `LocalApplicationRemovalPreview.canPurgeRecords`, and `LocalExtensionStore.authenticatedLocalSession`; preserve their exact getters. Public row/JSON factories are `LocalSchemaMigrationHistoryEntry.fromRow(Map<String,Object?>)`, `LocalExtension.fromRow(Map<String,Object?>)`, `HostConnectionProfile.fromRow(Map<String,Object?>)`, `LocalExtensionRecord.fromRow(Map<String,Object?>)`, and `LocalRelationshipDefinition.fromJson(Map<String,dynamic>)`. Also retain `RecordScope.validate()`, `ExtensionStoreException.toString()`, and public enum `ExtensionState` database values/conversion.

### LocalExtensionStore and adjacent public DTO declarations — `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`

```dart
// line 37
const LocalWorkspaceInfo({ required this.workspaceId, required this.workspaceName, required this.ownerUserId, required this.ownerUsername, required this.ownerDisplayName, required this.createdAtUtc, })
// line 56
const LocalSchemaChangePreview({ required this.currentVersion, required this.nextVersion, required this.recordCount, required this.changedRecordCount, required this.addedFields, required this.renamedFields, required this.removedFields, required this.typeChanges, required this.constraintChanges, required this.blockingReasons, })
// line 92
const LocalPackageUpdatePreview({ required this.moduleId, required this.installedVersion, required this.packageVersion, required this.dependencies, required this.schemaChanges, required this.blockingReasons, })
// line 113
const LocalExtensionUpdateRecoveryPoint({ required this.recoveryId, required this.moduleId, required this.fromVersion, required this.toVersion, required this.contentSha256, required this.snapshot, required this.createdAtUtc, })
// line 134
const LocalExtensionRollbackPreview({ required this.recoveryPoint, required this.canRollback, required this.hasWritesSinceUpdate, required this.blockingReasons, })
// line 149
const LocalExtensionRemovalImpact({ required this.moduleId, required this.version, required this.state, required this.recordCount, required this.schemaHistoryCount, required this.recoveryPointCount, required this.releasedVersionCount, required this.dependentModuleIds, })
// line 173
const LocalSchemaMigrationHistoryEntry({ required this.moduleId, required this.docTypeName, required this.fromVersion, required this.toVersion, required this.checksum, required this.recordCount, required this.appliedAtUtc, })
// line 205
const LocalExtensionRelease({ required this.moduleId, required this.version, required this.contentSha256, required this.snapshotJson, required this.releasedAtUtc, })
// line 224
const LocalDependencyIssue({ required this.code, required this.moduleId, required this.message, required this.path, })
// line 239
const LocalDependencyPreview({ required this.rootModuleId, required this.activationOrder, required this.issues, })
// line 367
static Future<LocalExtensionStore> open({ required DatabaseFactory factory, required String path, DateTime Function()? clock, String platformApiVersion = currentPlatformApiVersion, bool enforceLocalIdentity = false, bool singleInstance = true, })
// line 1067
Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo()
// line 1091
Future<LocalWorkspaceSession> createLocalWorkspace({ required String workspaceName, required String ownerDisplayName, required String username, required String password, })
// line 1167
Future<bool> requiresLocalOwnerReauthentication()
// line 1182
Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({ required String ownerDisplayName, required String username, required String password, })
// line 1239
Future<LocalWorkspaceSession?> authenticateLocalOwner({ required String username, required String password, })
// line 1289
void signOutLocalOwner()
// line 1305
LocalWorkspaceSession requireAuthenticatedLocalOwner()
// line 1318
void requireLocalPermission(String permission)
// line 1350
Future<void> createExtension({ required String moduleId, required String displayName, required String description, String version = '0.1.0', Map<String, String> dependencies = const {}, })
// line 1415
Future<List<LocalExtension>> listExtensions()
// line 1426
Future<List<LocalExtension>> listUninstalledExtensions()
// line 1451
Future<LocalExtension?> getExtension(String moduleId)
// line 1479
Future<Map<String, Object?>?> getHostSetupDraft()
// line 1491
Future<void> saveHostSetupDraft({ required String requesterSid, required String tenantId, required String companyId, required String branchId, required String organizationName, required String companyName, required String branchName, })
// line 1533
Future<void> clearHostSetupDraft({ required String requesterSid, required String tenantId, required String companyId, required String branchId, })
// line 1555
Future<HostConnectionProfile?> getHostProfile()
// line 1561
Future<void> saveHostProfile(HostConnectionProfile profile)
// line 1587
Future<void> clearHostProfile()
// line 1592
Future<bool> hasHostRecordReadDenial({ required HostConnectionProfile profile, required String moduleId, })
// line 1599
Future<String?> hostRecordReadDenialCode({ required HostConnectionProfile profile, required String moduleId, })
// line 1621
Future<void> markHostRecordReadDenied({ required HostConnectionProfile profile, required String moduleId, required String reasonCode, })
// line 1644
Future<void> clearHostRecordReadDenial({ required HostConnectionProfile profile, required String moduleId, })
// line 1697
Future<ExtensionBundle> readInstalledBundle(String moduleId)
// line 1758
Future<List<LocalCustomizationEntry>> listCustomizations( String moduleId, )
// line 1774
Future<LocalCustomizationEntry> importCustomization( Map<String, dynamic> source, )
// line 1829
Future<void> setCustomizationEnabled({ required String moduleId, required String customizationId, required bool enabled, })
// line 1871
Future<void> rebaseCustomizations(String moduleId)
// line 2015
Future<ExtensionBundle> exportBundle(String moduleId)
// line 2329
Future<Map<String, dynamic>> exportLocalPackage(String moduleId)
// line 2341
ExtensionBundle parseLocalPackage( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 2375
Future<LocalPackageUpdatePreview> previewLocalPackageUpdate( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 2499
Future<void> installLocalPackage( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 2512
Future<LocalExtensionRelease> releaseExtensionVersion(String moduleId)
// line 2584
Future<List<LocalExtensionRelease>> listExtensionVersions( String moduleId, )
// line 2600
Future<LocalExtensionRelease?> getExtensionVersion( String moduleId, String version, )
// line 2616
Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint( String moduleId, )
// line 2666
Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback( String moduleId, { String? recoveryId, })
// line 2713
Future<void> rollbackLocalExtensionUpdate( String moduleId, { required String recoveryId, })
// line 2926
Future<LocalDependencyPreview> previewDependencyActivation( String moduleId, { Map<String, String>? dependencies, })
// line 3152
Future<void> installBundle( ExtensionBundle bundle, { bool requireNewApplication = false, })
// line 3548
Future<void> updateExtensionDetails({ required String moduleId, required String displayName, required String description, required String version, Map<String, String>? dependencies, })
// line 3614
Future<List<Map<String, dynamic>>> listDocTypes(String moduleId)
// line 3658
Future<Map<String, dynamic>?> getDocType( String moduleId, String docTypeName, )
// line 3697
Future<List<LocalSchemaMigrationHistoryEntry>> listSchemaMigrationHistory( String moduleId, String docTypeName, )
// line 3714
Future<LocalSchemaChangePreview> previewDocTypeUpgrade( Map<String, dynamic> metadata, )
// line 3890
Future<void> saveDocType(Map<String, dynamic> metadata)
// line 4614
Future<void> saveReportDefinition({ required String moduleId, required Map<String, dynamic> metadata, })
// line 4664
Future<void> savePrintFormatDefinition({ required String moduleId, required Map<String, dynamic> metadata, })
// line 4713
Future<void> activate(String moduleId)
// line 4772
Future<void> disable(String moduleId)
// line 4798
Future<void> uninstall(String moduleId)
// line 4824
Future<void> remove(String moduleId)
// line 4845
Future<LocalExtensionRemovalImpact> previewExtensionRemoval( String moduleId, )
// line 4894
Future<int> purgeExtensionRecords( String moduleId, { required bool confirmed, required Directory verifiedArchive, })
// line 4970
Map<String, dynamic> defaultValuesForNewRecord(DocTypeDefinition definition)
// line 4981
Map<String, dynamic> defaultValuesForNewChildRow( ChildDocTypeDefinition definition, )
// line 4993
Future<LocalExtensionRecord> createRecord({ required String moduleId, required String docTypeName, required RecordScope scope, required Map<String, dynamic> values, required String recordId, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 5125
Future<LocalExtensionRecord> updateRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, required int expectedRevision, required Map<String, dynamic> values, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 5322
Future<void> markRecordPending({ required String recordId, required RecordScope scope, required String commandId, String operation = 'update', })
// line 5367
Future<LocalExtensionRecord> createAmendmentDraft({ required String moduleId, required String docTypeName, required String sourceRecordId, required RecordScope scope, required int expectedSourceRevision, required String commandId, required String linkField, })
// line 5590
Future<void> deleteLocalRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, })
// line 5673
Future<void> applyHostReceipt({ required String recordId, required RecordScope scope, required String commandId, required CommandReceipt receipt, String operation = 'update', int? documentStatus, Map<String, dynamic> valueUpdates = const {}, })
// line 5780
Future<void> applyHostFieldPermissions({ required String moduleId, required String docTypeName, required RecordScope scope, required Iterable<String> readableFields, required Iterable<String> writableFields, required Iterable<String> creatableFields, HostConnectionProfile? profile, })
// line 5876
Future<void> applyHostRecord({ required String moduleId, required String docTypeName, required RecordScope scope, required String recordId, required int revision, required Map<String, dynamic> values, required DateTime updatedAtUtc, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 6027
Future<LocalExtensionRecord> resolveConflictWithHostSnapshot({ required String recordId, required RecordScope scope, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 6154
Future<LocalExtensionRecord?> getRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, })
// line 6190
Future<bool> hasActiveLocalRecordForAttachments({ required String moduleId, required String docTypeName, required String recordId, })
// line 6209
Future<LocalRecordFieldPermissions?> getHostFieldPermissions({ required HostConnectionProfile profile, required String moduleId, required String docTypeName, })
// line 6260
Future<List<LocalExtensionRecord>> listRecords({ required String moduleId, required String docTypeName, required RecordScope scope, String search = '', String? filterField, String filterContains = '', String? sortField, bool ascending = true, int limit = 200, Set<String>? readableFields, })
// line 6398
Future<List<LocalExtensionRecord>> listUnqueuedRecords({ required RecordScope scope, int limit = 1000, })
// line 6420
Future<int> countRecords(String moduleId)
// line 6426
Future<void> close()
// line 6662
Future<List<LocalExtensionRecord>> getHierarchyDescendants({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, Set<String>? readableFields, })
// line 6766
Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({ required String moduleId, required String docTypeName, required RecordScope scope, String? currentRecordId, })
```

### Store model and error constructors — `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_models.part.dart`

```dart
// line 8
const ExtensionState(this.databaseValue)
// line 12
static ExtensionState fromDatabase(Object? value)
// line 20
const LocalExtension({ required this.moduleId, required this.displayName, required this.description, required this.version, required this.dependencies, required this.reportDefinitions, required this.printFormatDefinitions, required this.state, required this.isInstalled, required this.updatedAtUtc, })
// line 101
const LocalCustomizationEntry({ required this.moduleId, required this.customizationId, required this.package, required this.enabled, required this.createdAtUtc, })
// line 117
const RecordScope({ required this.organizationId, required this.companyId, required this.branchId, })
// line 127
void validate()
// line 140
const HostConnectionProfile({ required this.endpoint, required this.tenantId, required this.companyId, required this.branchId, this.actorId, this.deviceId, })
// line 168
LocalExtensionRecord({ required this.recordId, required this.moduleId, required this.docTypeName, required this.scope, required this.schemaVersion, required this.revision, required this.values, required this.updatedAtUtc, this.hostRevision, this.pendingCommandId, this.authorityState = 'LOCAL_ONLY', this.documentStatus = 0, this.isDeleted = false, this.conflictRevision, this.conflictValues, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 281
const ExtensionStoreException(this.code, this.message)
// line 287
String toString()
// line 291
LocalRecordFieldPermissions({ required Iterable<String> readableFields, required Iterable<String> writableFields, required Iterable<String> creatableFields, })
```

### Relationship extension declarations — `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_relationships.part.dart`

```dart
// line 7
const LocalRelationshipDefinition({ required this.id, required this.name, required this.targetDocType, required this.cardinality, required this.onDelete, })
// line 240
Future<List<LocalRelationshipDefinition>> listLocalRelationships({ required String moduleId, required String sourceDocType, })
// line 263
Future<void> addRelationshipLink({ required String moduleId, required String sourceDocType, required String relationshipId, required String sourceRecordId, required String targetRecordId, required RecordScope scope, })
// line 358
Future<List<LocalExtensionRecord>> getRelationshipTargets({ required String moduleId, required String sourceDocType, required String relationshipId, required String sourceRecordId, required RecordScope scope, })
// line 423
Future<void> removeRelationshipLink({ required String moduleId, required String sourceDocType, required String relationshipId, required String sourceRecordId, required String targetRecordId, required RecordScope scope, })
```

### Numbering extension declarations — `packages/ventio_native_client/lib/src/application_manager/parts/local_numbering.part.dart`

```dart
// line 49
bool isUsed(int number)
// line 249
Future<void> resetDocumentNumberSequence({ required String moduleId, required String docTypeName, })
// line 447
Future<String?> previewDocumentNumber({ required String moduleId, required String docTypeName, required RecordScope scope, DateTime? at, })
```

### LocalWorkspaceService declarations — `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_service.dart`

```dart
// line 7
const LocalWorkspaceService(this._repository, {this.diagnosticEventSource})
// line 29
Future<LocalWorkspaceInfo?> loadWorkspace()
// line 34
Future<LocalWorkspaceSession> createWorkspace({ required String workspaceName, required String ownerDisplayName, required String username, required String password, })
// line 49
Future<bool> requiresOwnerReauthentication()
// line 54
Future<LocalWorkspaceSession> reconfigureRestoredOwner({ required String ownerDisplayName, required String username, required String password, })
// line 67
Future<LocalWorkspaceSession?> signIn({ required String username, required String password, })
// line 78
void signOut()
```

### LocalApplicationService declarations — `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`

```dart
// line 18
const LocalApplicationRemovalPreview({ required this.impact, required this.attachmentCount, })
// line 33
const LocalApplicationPurgeResult({ required this.purgedRecordCount, required this.verifiedArchive, })
// line 45
const LocalApplicationService( this._repository, { this.diagnosticEventSource, this.databaseFactory, this.attachmentRoot, this.supportDirectory, })
// line 89
Future<List<LocalExtension>> listExtensions()
// line 94
Future<LocalExtension?> getExtension(String moduleId)
// line 99
Future<void> createExtension({ required String moduleId, required String displayName, required String description, String version = '0.1.0', Map<String, String> dependencies = const {}, })
// line 116
Future<void> updateExtensionDetails({ required String moduleId, required String displayName, required String description, required String version, required Map<String, String> dependencies, })
// line 133
Future<LocalExtensionRelease> releaseExtensionVersion(String moduleId)
// line 139
Future<List<LocalExtensionRelease>> listExtensionVersions(String moduleId)
// line 145
Future<LocalExtensionRelease?> getExtensionVersion( String moduleId, String version, )
// line 153
Future<LocalDependencyPreview> previewDependencyActivation( String moduleId, { Map<String, String>? dependencies, })
// line 164
Future<List<Map<String, dynamic>>> listDocTypes(String moduleId)
// line 169
Future<Map<String, dynamic>?> getDocType( String moduleId, String docTypeName, )
// line 177
Future<void> saveDocType(Map<String, dynamic> metadata)
// line 182
Future<LocalSchemaChangePreview> previewDocTypeUpgrade( Map<String, dynamic> metadata, )
// line 189
Future<void> saveReportDefinition({ required String moduleId, required Map<String, dynamic> metadata, })
// line 200
Future<void> savePrintFormatDefinition({ required String moduleId, required Map<String, dynamic> metadata, })
// line 211
Future<ExtensionBundle> exportBundle(String moduleId)
// line 216
Future<Map<String, dynamic>> exportLocalPackage(String moduleId)
// line 221
ExtensionBundle parseLocalPackage( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 229
Future<ExtensionBundle> readInstalledBundle(String moduleId)
// line 234
Future<ExtensionBundle> previewCustomizationImport( Map<String, dynamic> source, )
// line 244
Future<LocalCustomizationEntry> importCustomization( Map<String, dynamic> source, )
// line 251
Future<List<LocalCustomizationEntry>> listCustomizations(String moduleId)
// line 257
Future<void> setCustomizationEnabled({ required String moduleId, required String customizationId, required bool enabled, })
// line 270
Future<void> installBundle(ExtensionBundle bundle)
// line 275
Future<void> instantiateTemplate({ required String templateId, required String moduleId, required String displayName, })
// line 289
Future<LocalApplicationCloneResult> previewApplicationClone({ required String sourceModuleId, required String moduleId, required String displayName, })
// line 308
Future<LocalApplicationCloneResult> cloneApplication({ required String sourceModuleId, required String moduleId, required String displayName, })
// line 326
Future<void> installLocalPackage( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 337
Future<LocalPackageUpdatePreview> previewLocalPackageUpdate( Map<String, dynamic> source, { bool allowLegacyWithoutChecksum = false, })
// line 348
Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint( String moduleId, )
// line 355
Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback( String moduleId, { String? recoveryId, })
// line 366
Future<void> rollbackLocalExtensionUpdate( String moduleId, { required String recoveryId, })
// line 377
Future<LocalWorkspaceBackupResult> createLocalBackup({ required Directory destinationParent, DatabaseFactory? databaseFactory, })
// line 395
Future<void> rebaseCustomizations(String moduleId)
// line 400
Future<void> preflightLocalRestore({ required Directory backup, DatabaseFactory? databaseFactory, })
// line 411
Future<void> activate(String moduleId)
// line 416
Future<void> disable(String moduleId)
// line 421
Future<void> remove(String moduleId)
// line 426
Future<void> uninstall(String moduleId)
// line 431
Future<LocalApplicationRemovalPreview> previewExtensionRemoval( String moduleId, )
// line 450
Future<LocalApplicationPurgeResult> purgeExtensionRecords({ required String moduleId, required Directory archiveParent, required bool confirmed, })
// line 515
Future<LocalExtensionRecord?> getRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, })
// line 530
Future<List<LocalExtensionRecord>> listRecords({ required String moduleId, required String docTypeName, required RecordScope scope, String search = '', String? filterField, String filterContains = '', String? sortField, bool ascending = true, int limit = 200, Set<String>? readableFields, })
// line 557
Future<List<LocalExtensionRecord>> getHierarchyDescendants({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, Set<String>? readableFields, })
// line 574
Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({ required String moduleId, required String docTypeName, required RecordScope scope, String? currentRecordId, })
// line 589
Future<LocalExtensionRecord> createRecord({ required String moduleId, required String docTypeName, required RecordScope scope, required Map<String, dynamic> values, required String recordId, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 612
Future<String?> previewDocumentNumber({ required String moduleId, required String docTypeName, required RecordScope scope, DateTime? at, })
// line 627
Future<LocalExtensionRecord> updateRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, required int expectedRevision, required Map<String, dynamic> values, Iterable<String>? readableFields, Iterable<String>? writableFields, Iterable<String>? creatableFields, })
// line 652
Future<void> deleteLocalRecord({ required String moduleId, required String docTypeName, required String recordId, required RecordScope scope, })
```

### app_database public declarations — `packages/ventio_native_client/lib/src/database/app_database.dart`

```dart
// line 15
LocalDatabaseBackend localDatabaseBackendFor(VentioPlatformTarget target)
// line 37
DatabaseFactory databaseFactoryForCurrentPlatform()
// line 56
Future<Directory> ventioApplicationSupportDirectory()
// line 71
Future<LocalCommandQueue> openDefaultCommandQueue()
// line 79
Future<LocalExtensionStore> openDefaultExtensionStore({ bool enforceLocalIdentity = false, })
// line 93
Future<LocalCommandQueue> openStandaloneCommandQueue()
```

## Appendix B. Exact migration and caller assertions

The old store import path is `package:ventio_native_client/src/application_manager/local_extension_store.dart`; it remains available with the same exported types/methods. Old service imports remain `package:ventio_native_client/src/platform/applications/local_application_service.dart` and `package:ventio_native_client/src/platform/workspaces/local_workspace_service.dart`. Existing Native public barrel `lib/ventio_native_client.dart` remains unchanged unless the lead explicitly approves an additive forwarding export. No call site or test import is changed in C0.
