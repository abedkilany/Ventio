# R002 — Module Contracts

**Status:** approved contract constraints; exact internal signatures remain subject to C0 review; no code has been added. Every interface below is internal to ventio_native_client unless stated otherwise. Current public facades remain supported while implementation moves.

## 1. Contract rules

- Existing Core public types and JSON contracts remain canonical: FieldDefinition, DocTypeDefinition, DocTypeMigration, ExtensionBundle, CommandEnvelope, CommandReceipt, ReportDefinition, PrintFormatDefinition and their existing validation behavior.
- Every module has one owner for each piece of state. A caller may use a repository/service contract; it may not inspect another module's SQLite tables or private mutable objects.
- Local persistence rechecks session, permission, current schema, reference scope and expected state at the authoritative boundary. UI previews and hidden controls do not grant access.
- A use case spanning tables calls one transaction coordinator and passes a scoped transaction context. The coordinator owns begin/commit/rollback/retry. Child repositories participate but never commit or open nested transactions.
- Preserve ExtensionStoreException codes, Core ContractError codes, public method signatures, serialized values, path imports, schema versions, table/column names, file names and observable UI flow.
- Host status/receipt and local owner session are different authorities. Local pending projections are never Host acceptance; Host field permissions are not local owner grants.
- Contracts must be minimal and typed. Do not expose raw Database, SQL, filesystem paths, credentials, Flutter BuildContext, Navigator, or arbitrary callbacks as general module interfaces.

## 2. Proposed named interfaces

### 2.1 LocalTransactionCoordinator and LocalWriteContext

**Purpose:** Own the existing LocalExtensionStore connection and the one commit boundary for related local workspace writes.

**Proposed shape, illustrative only:**

~~~dart
abstract interface class LocalTransactionCoordinator {
  Future<T> read<T>(Future<T> Function(LocalReadContext context) action);
  Future<T> write<T>(Future<T> Function(LocalWriteContext context) action);
}

abstract interface class LocalReadContext {
  LocalWorkspaceSession? get authenticatedSession;
  void requirePermission(String permission);
}

abstract interface class LocalWriteContext implements LocalReadContext {
  // Internal typed access to the active transaction; not exported from package.
}
~~~

The exact context representation is unresolved until R003 maps every query/write set. The implementation may use DatabaseExecutor internally, but that type must not escape this package's persistence layer. A context is valid only during its callback. The coordinator retains current process serialization and retry semantics and retries only the current known transient SQLite busy/locked errors by rerunning the whole transaction and rereading state.

**Inputs/outputs:** one callback and its typed result; exceptions propagate unchanged unless current boundary maps them.  
**Allowed dependents:** internal identity/application/schema/record repositories and app composition for construction.  
**Forbidden:** UI, Core, Host packages, nested coordinator calls, direct feature-owned openDatabase calls against the authoritative workspace.  
**Ownership:** the local-data worker owns transaction mechanics; Project Lead owns contract and shared schema changes.  
**Required invariants:** one atomic commit for workspace-owner creation; package install/update plus schema/data/history; parent/child record writes; numbering allocation plus record write; hierarchy/relationship validation; rollback leaves prior record/schema/history state intact.

### 2.2 LocalIdentityRepository and LocalWorkspaceService

**Current owner:** LocalExtensionStore methods getLocalWorkspaceInfo, createLocalWorkspace, requiresLocalOwnerReauthentication, reconfigureRestoredLocalOwner, authenticateLocalOwner, signOutLocalOwner, authenticatedLocalSession, requireAuthenticatedLocalOwner and requireLocalPermission. LocalWorkspaceService is already a narrow application-facing wrapper.

**Proposed interface responsibilities:** load/create local workspace, reconfigure restored owner, authenticate, sign out, expose an immutable session snapshot, require named local permission. Do not add multi-user/role policy here before S037–045.

**Inputs/outputs:** workspace/owner fields and password; LocalWorkspaceInfo, LocalWorkspaceSession or nullable sign-in result; permission denial retains existing error code. Password is accepted only for verifier processing and is never stored or returned.

**Allowed dependencies:** Core account-password policy, local transaction contract, Core contract errors. Application use cases call this interface.  
**Forbidden:** Flutter UI, HostCredentialVault, remote auth, direct queue/database internals.  
**Data/security:** local workspace and owner IDs remain stable; session is in memory and tied to the open store; all data access rechecks permission. Creation and restore reconfiguration remain transactional.

### 2.3 ApplicationCatalogRepository and ApplicationLifecycleRepository

**Current symbols:** LocalExtension, LocalCustomizationEntry, LocalExtensionRelease, LocalDependencyPreview, ExtensionBundle; LocalExtensionStore create/list/get/update, import/export, dependency preview, release/version history, activate/disable/uninstall/remove, customizations, template/clone operations.

**Catalog contract:** read/create/update an extension draft; list/get DocTypes; parse/read/export the existing package formats; list/read/add/rebase/enable customization overlays; save report/print metadata. Return Core types or existing compatibility DTOs.

**Lifecycle contract:** preview dependency/application transitions; install validated package; activate/disable; create immutable local release; preview/update/rollback/remove under existing rules. Installation must invoke SchemaManagement within the current write transaction; it may not call a second commit after schema migration.

**Allowed dependencies:** Core ExtensionBundle/customization/metadata/report/print contracts; LocalTransactionCoordinator; LocalSchemaRepository; current local authorization contract.  
**Forbidden:** Flutter widgets, SQL in presentation, executable package hooks, Host approval shortcuts.  
**Data/security:** stable module IDs and version semantics; metadata-only packages; authorization repeated at persistence; existing dependency graph and data protection behavior preserved.

### 2.4 LocalSchemaRepository and SchemaManagement

**Current symbols:** DocTypeDefinition and related Core metadata; LocalSchemaChangePreview; LocalSchemaMigrationHistoryEntry; saveDocType, previewDocTypeUpgrade, listSchemaMigrationHistory, _validateMigrationHistory, _recordSchemaMigrations, _migrateLocalRecords, uniqueness/hierarchy/reference and custom-field overlay checks.

**Input/output contract:** accept a fully parsed DocTypeDefinition and installed version; return preview with current/next version, affected record counts, added/renamed/removed/type/constraint changes and blockers. Apply changes only when called inside a LocalWriteContext and after full preflight. Return existing history/results without changing their persisted representation.

**Allowed dependencies:** Core schema types and deterministic migration helpers; LocalTransactionCoordinator; a narrow transaction-scoped record-data port defined below (never the record application service or concrete repository). Application lifecycle may call schema preflight/apply.  
**Forbidden:** UI-only validation as authority, direct independent DB connections, behavior changes to migration operations, destructive migration defaults.  
**Data/security:** preserve schema version ordering/checksum/history; retain existing data on failure; revalidate existing rows and dependent constraints in the write transaction. Preview must not mutate state and must state its limitations.

### 2.5 LocalRecordRepository and LocalRecordService

**Current symbols:** LocalExtensionRecord, RecordScope, LocalRecordFieldPermissions; createRecord, updateRecord, deleteLocalRecord, getRecord, listRecords, countRecords, hierarchy/relationship methods, Host projection/receipt/conflict methods, LocalApplicationService record methods.

**Repository contract:** read/list/count under an authorized scope; create/update/delete local rows; query relationship/hierarchy targets; apply a validated Host receipt/projection through the separate reconciliation contract. Use current stable record IDs, authority state and pending-command fields.

**Service contract:** expose typed record operations to UI, carrying module, DocType, record ID, expected revision, values, RecordScope, and explicit operation intent. The service does not grant permission; persistence rechecks it. Child data remains embedded and part of the parent operation.

**Allowed dependencies:** Core FieldDefinition/DocTypeDefinition/ExactDecimal/CommandReceipt; local identity permission contract; LocalTransactionCoordinator; schema contracts.  
**Forbidden:** screen SQL, attachment bytes, arbitrary business code, treating a local queue response as Host acceptance.  
**Transaction/security:** references/uniqueness/hierarchy/numbering/defaults and row writes stay atomic; Host-owned protected fields use existing projection/receipt rules; local authorization is always checked.

### 2.6 LocalAttachmentStore and LocalRecordAttachmentService

**Current contract:** LocalAttachmentStore accepts scoped IDs and an AttachmentAuthorizer. LocalRecordAttachmentService derives AttachmentScope from authenticated local session and revalidates the current record before each action.

**Allowed dependencies:** LocalRecordRepository/identity permission port, local filesystem and its own metadata database, deletion journal.  
**Forbidden:** direct record policy from UI, bypassing owner-scope derivation, claiming one SQLite transaction covers file bytes.  
**Transaction/recovery:** retain prepare-delete -> record delete transaction -> attachment cleanup -> completion marker; interrupted cleanup is recovered by checking committed record state. Upload remains bounded and path-safe.

### 2.7 Backup/restore contracts

**Current symbols:** LocalWorkspaceBackupService, LocalWorkspaceRestoreService, LocalWorkspaceBackupResult, restore probes/interruption simulation, app support lock. Keep these current API types and manifest format.

**Allowed dependencies:** LocalTransactionCoordinator for consistent database snapshot, attachment metadata/files, support directory and process lifecycle lock. Startup composition invokes interrupted-restore recovery before opening normal stores.

**Forbidden:** writing production data during tests, deleting original data before staged verification, copying secrets to backup without existing policy, running Host-pending operations after restore.

**Invariants:** verify manifest and file hashes; preserve source until replacement is fully staged/verified; recover interruption; preserve Host-pending markers without replay; perform owner credential reconfiguration only through the established explicit path.

### 2.8 Builder, runtime, shell, diagnostics

| Interface boundary | Inputs/outputs | Allowed dependencies | Forbidden dependencies and invariants |
|---|---|---|---|
| Builder use cases | typed Core metadata, package draft and explicit preview/save results | ApplicationCatalogRepository, SchemaManagement, Core contracts, localization | no SQL, transaction, permission grant, Host approval, or arbitrary executable input |
| Record runtime | LocalRecordService requests/results, Core field metadata, attachment/print service | Core, record use cases, localization, explicit platform services | no Builder-private symbols, table names, or UI-owned authorization |
| Platform shell | navigation destination and app state | application use cases, settings/localization, diagnostics | no business persistence internals; no default Host startup |
| Diagnostics | sanitized code, category, severity, correlation and bounded safe text | Core diagnostic contracts, local diagnostics store | no raw credentials/private payloads; failure remains best-effort |

## 3. Current-to-proposed mapping

| Existing API/type | Proposed owning boundary | Compatibility treatment |
|---|---|---|
| LocalExtensionStore.open/close and public methods | Persistence composition facade delegating identity, catalog, schema, records and Host compatibility | Keep old path, class name, constructor/factory, method names, return types and errors during R003/R004. No second implementation. |
| LocalWorkspaceService | Identity application use case | Keep current path and methods; later delegate through LocalIdentityRepository. |
| LocalApplicationService | Application use-case facade over catalog/schema/record/storage services | Keep path and method signatures; gradually redirect UI callers only after tests/import contracts are recorded. |
| ExtensionState, LocalExtensionRecord, RecordScope, previews and releases in part models | Current owner-specific model libraries behind old store export | Preserve class names and serialization; no cross-package public promotion needed. |
| Core FieldDefinition/DocTypeDefinition/DocTypeMigration | Core Schema Contracts module | Keep definitions and JSON exact; Core barrel unchanged. |
| LocalCommandQueue / QueueEntry / CommandReceipt | Deferred Host client queue/reconciliation | Keep separate from standalone LocalRecordRepository and in-memory mode. |
| HostCredentialVault / AccountSignIn / Host API types | Deferred Host client/server boundary | No module may use these for standalone owner auth. |
| LocalRecordAttachmentServiceFactory | Attachment application boundary | Preserve factory type/call behavior; any new record port must keep owner scope revalidation. |
| app_database open helpers | Platform database adapter plus composition-owned open functions | Preserve helper names initially or forward them; do not change support path/backend selection. |

## 4. Shared contract ownership

| Contract | Owner | Reviewers/consumers | Change control |
|---|---|---|---|
| Core schema, serialized package and command contracts | Project Lead owns; Core worker proposes | Native Builder/runtime, Host, Host API, Postgres adapter and fixtures | No breaking shape/ID/code/schema change in refactoring; all consumers identified before edit. |
| Local transaction context, DB schema migration entry and table ownership | Project Lead owns; central R003 worker implements | identity, application lifecycle, schema, records, attachments/backup | Freeze before R004 parallel work. Any schema version coordination is sequential and lead-controlled. |
| Local identity/session/permission contract | Central worker proposes; lead approves | workspace/application/record/attachment services and tests | Existing owner-only boundary preserved; later role stages do not enter current refactor. |
| Local record/service DTOs | Central worker proposes; runtime and attachment owners consume | Builder, runtime, attachment/backup and test fixtures | Freeze signatures before split UI workers; no raw DB/Host credential state. |
| Existing exported facade/path set | Project Lead | all package users/tests/scripts | Preserve through forwarding exports until all consumers are migrated and a separate API decision exists. |
| Main composition and dashboard | Project Lead owns decisions; assigned R003 worker may edit main.dart and src/app/** at C5 only | all workers | Dashboard, workflows, manifests and lockfiles remain lead-controlled and out of worker scope. |

## 5. Error, dependency, and compatibility rules

1. Keep stable error classes/codes at existing boundaries; do not parse localized messages to determine behavior.
2. Core remains Flutter/database/Host independent. Native application/use-case code may depend on Core but not Host API or Postgres server implementations.
3. UI modules may depend on app interfaces, Core metadata, localization, and explicit platform services only. Storage modules may not depend on presentation.
4. Existing app support filenames, SQLite versions and upgrade ordering are preserved; no migration is introduced by a structural move.
5. SQLite transaction atomicity is not claimed across attachment files, queue DB, workspace DB, or Postgres. Existing journals and recovery protocols remain the bridge where required.
6. Host packages retain current contract/authorization semantics and are excluded from default app composition. The only local-remote synchronization is existing explicit behavior; this mission adds none.
7. Existing assertions, test intent, fixture isolation, fake-network guards, Windows ACL/lock probes, child-process harnesses and path-based runner references are preserved.

## 6. Unresolved contract details

The exact LocalWriteContext type, internal table-owner mapping, record authorization method shape, and extraction boundary for LocalExtensionStore's Host compatibility methods cannot be fully frozen without a method-by-method SQL and private-reference map during R003. This is a bounded design task for the central sequential worker, not permission to expose Database or change behavior. If a method crosses a proposed boundary but cannot preserve one transaction with the current adapter, keep it in the facade until a safe contract is demonstrated.

