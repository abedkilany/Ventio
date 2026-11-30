# R002 — Module Ownership and Worker Model

**Status:** approved sequencing and ownership constraints; R003 requires separate mission assignment; R004 is not yet authorized.  
**Baseline:** `f54bb2ba02dee45653b1c0eb021d4166907d518e`.  
**Scope:** ownership for a later R003–R006 assignment. The ownership boundaries below are planning recommendations, not permissions to edit these files now.

## 1. Recommendation

Use one implementation worker for the central R003 extraction, then at most three workers for the independent R004 work packages after the Project Lead accepts the shared contracts and R003 integration checkpoint. The Project Lead retains architecture, shared contracts, composition, integration, and engineering acceptance. The recommended peak is therefore three concurrent implementation workers, plus the Project Lead coordinating; do not parallelize R003’s central store extraction.

The record UI, Builder UI, and attachment/backup service seams have separate current source ownership. They become safe parallel work only after the transaction and service contracts are stable and the central facade can support all existing callers. The attachment worker must not change application removal or startup composition, which overlap R003.

## 2. Shared ownership rules

| Area | Owner | Rule |
|---|---|---|
| Core contracts, public exports, metadata serialization | Project Lead | Freeze any proposed contract before workers use it. Only a separately assigned Core change may alter this area. Preserve current contract shapes. |
| Store facade, SQLite transaction coordinator, schema and migrations | R003 central worker; then Project Lead at integration | One owner at a time. No concurrent edits to `local_extension_store.dart`, `app_database.dart`, or schema/migration files. |
| Application composition and startup/lifecycle ordering | R003 central worker; then Project Lead | Single writer. R003 central worker may edit `main.dart` and `lib/src/app/**` at C5 only under explicit mission scope; all other workers submit wiring requests. |
| R004 worker-owned implementation and its module tests | Named worker | Worker owns only the allowed paths in their assignment. Existing test source stays at its current location; any future test edits must be in the named ownership scope and retain assertions. |
| Cross-module facade, integration fixes, imports and conflict resolution | Project Lead | Integrate work packages sequentially after each finishes. No shared-file “drive-by” edits. |

One worker must not change a neighboring worker’s source or tests. If a change needs a shared path, the worker records the exact requested change, affected caller, and reason; the Project Lead performs or assigns it after sequencing the work.

## 3. Work packages

### R003-Central — transaction-safe core extraction (one worker, sequential)

**Objective:** establish actual module boundaries behind compatibility facades without changing application behavior, public contracts, database schema, or migration order.

**Ownership:**

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` and its current parts.
- `packages/ventio_native_client/lib/src/database/app_database.dart`.
- `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_service.dart`.
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`.
- `packages/ventio_native_client/lib/main.dart` only for composition/lifecycle extraction approved by the Project Lead.
- New Native `src/local_data/`, `src/identity/`, `src/applications/`, `src/schema/`, `src/records/`, and (C5 only) `src/app/` files shown in `02_TARGET_ARCHITECTURE.md`.
- Directly affected current Native database, store, identity, application lifecycle and schema test files, at their existing paths.

**Forbidden:** Core public contracts/JSON, Host/API/Postgres packages, Wave 2 workspace/store, workflows, manifests/versions, global progress and roadmap files, platform runner files, unrelated UI modules, and any test/assertion deletion or weakening.

**Prerequisites:** R002 contract review; method/query/write-set, part-private-reference, authorization and transaction inventory; named facade-preservation tests; explicit C0 source/design approval by the Project Lead before C1; subsequent routine checkpoints do not need per-unit approval. The central store refactor remains one owner’s sequential task because its transaction, identity, schema, record, package and Host-receipt operations share private state and write transactions.

**Deliverable:** extracted cohesive repository/use-case owners behind stable old entrypoints; transaction-safe application flows; preservation test changes, if imports need them; per-file mapping updates; no behavior or serialized contract change.

### R004-A — Builder presentation

**Objective:** make Builder screens separate Dart libraries using typed application use cases, without owning persistence or policy.

**Allowed paths:** `packages/ventio_native_client/lib/src/application_builder/**`, except any explicitly retained/deferred Host dialog path delegated by the Project Lead; Builder-specific tests under `packages/ventio_native_client/test/application_builder/**`; only the Builder rows in `04_FILE_MIGRATION_MAP.md`.

**Forbidden paths:** `main.dart`, app composition, `application_manager/**`, `database/**`, application runtime pages, attachment/backup services, Core package, Host packages, manifests, workflows and progress/roadmap files. Do not edit other workers’ paths.

**Prerequisites:** R003 compatibility facades and application service methods accepted; UI constructor/service inputs named; approved shared widget ownership; unchanged navigation and preview/install contracts documented.

**Deliverable:** independently importable Builder screen libraries, old public Builder imports preserved, Builder tests retained against stable user-visible entrypoints, and a path/symbol migration note.

### R004-B — Record runtime presentation

**Objective:** extract dynamic form/details/conflict pages from the Extension Studio `part` library and give them explicit service/model inputs.

**Allowed paths:** current `application_runtime/parts/dynamic_record_pages.part.dart`; new `application_runtime/dynamic_record_*.dart`; narrowly required runtime presentation helpers; runtime-facing test files expressly assigned under Native `test/application_runtime/**` or specific mapped Builder integration tests.

**Forbidden paths:** Builder implementation, `LocalExtensionStore` and its parts, records/schema repositories, transaction/database code, app composition, attachments/backup implementation, Core schema, Host service implementation, and unrelated test/workflow/manifest/progress files. Changes to a shared integration test require Project Lead ownership.

**Prerequisites:** R003 record and authorization service contracts accepted; `DynamicRecordFormPage`, details and conflict constructors/facades fixed; behavior assertions for defaults, validation, relationships, numbering, child rows, attachments, print, Host receipts, and local delete mapped.

**Deliverable:** runtime UI libraries no longer relying on Builder-private members; current constructors/imports stay compatible; preserved behavior assertions; deletion/evidence uncertainty remains explicitly open.

### R004-C — Attachments and workspace recovery

**Objective:** isolate file-backed attachment and backup/restore responsibilities behind explicit record authorization and recovery contracts.

**Allowed paths:** `packages/ventio_native_client/lib/src/platform/attachments/**`; `packages/ventio_native_client/lib/src/platform/backup/**`; mapped attachment and backup unit tests at current paths; narrowly scoped new tests for these contracts.

**Forbidden paths:** store implementation, record ownership, application removal/lifecycle, startup/composition/locking, database schema/migrations, Builder/runtime UI, Host/Wave 2, public package contracts, Windows runner, workflow, progress and roadmap. No SQLite/filesystem atomicity claim may be added.

**Prerequisites:** R003 transaction/snapshot and record authorization contracts accepted; Project Lead maps deletion-journal and package-removal shared-write sequencing; restore lifecycle and S020 acceptance boundary documented.

**Deliverable:** service-level attachment/backup/recovery boundaries with current formats, paths, journaling and authorization preserved; explicit tests for interruption/recovery at existing test paths; S020 remains open until authorized Windows executable evidence exists.

## 4. Worker overlap matrix

`C` = may run concurrently after listed prerequisites; `S` = sequential or Project Lead integration required; `—` = no planned ownership overlap.

| Assignment | R003-Central | R004-A Builder | R004-B Runtime | R004-C Attachments/backup | R005 integration |
|---|---:|---:|---:|---:|---:|
| R003-Central | — | S | S | S | S |
| R004-A Builder | S | — | C | C | S |
| R004-B Runtime | S | C | — | C | S |
| R004-C Attachments/backup | S | C | C | — | S |
| R005 integration | S | S | S | S | — |

R004 concurrency assumes disjoint source writes and frozen shared interfaces. Two workers must not edit a common test, export facade, localization catalog, shared Builder widget, Core model, or composition file at once. The apparent test concurrency is not permission to co-edit shared test files; those edits are queued for the Project Lead or made in separate, named tests. If the team cannot keep these boundaries, run the affected packages sequentially.

## 5. Dependency and integration sequence

1. Project Lead turns the approved contracts into immutable R003 worker inputs, including compatibility signatures and test preservation inventory.
2. R003-Central completes the transaction/source inventory, then executes the checkpoints in `06_REFACTORING_EXECUTION_PLAN.md` sequentially. It does not delegate overlapping store files.
3. Project Lead reviews R003 completion against facade, write-set, transaction and compatibility evidence; unresolved flows stay in the facade. Freeze the R004 service contracts.
4. R004-A, R004-B and R004-C may begin concurrently in isolated branches/worktrees with disjoint ownership and a common R002/R003 base.
5. Integrate one work package at a time: runtime and Builder UI first (imports and shared presentation), then attachment/backup, with the Project Lead owning any shared-file adaptation. Resolve interface issues before integrating the next package.
6. R005 integration owner updates the overall map, reviews the whole diff and compatibility matrix, then makes one integration checkpoint. R006 acceptance remains a separate gate and owner-authorized verification batch.

## 6. Conflict handling and worker packet

Before work starts, each worker receives the assigned document set, base commit, exact branch/worktree, allowed path list, forbidden path list, public signatures, preservation assertions and completion checklist. Each checkpoint is committed separately. If a worker discovers an out-of-bound dependency, stop only that change, record file/symbol/caller/test and proposed choices, then continue independent assigned work. The Project Lead decides ownership and integration order; no worker resolves a conflict by weakening a contract or changing another package’s data model.

For a textual merge conflict in a worker-owned file, that worker resolves it with the Project Lead. For shared contracts, composition, old-path facades, migrations, serialization, shared test fixtures or a change that crosses package boundaries, the Project Lead is the sole conflict-resolution owner. Keep both original changes until their behavior/preservation obligations are reviewed; do not pick a side based solely on conflict resolution convenience.

## 7. Completion and reporting

Each worker reports: files changed; symbols moved; old import/API paths preserved; tests added or adapted and assertions retained; exact proposed verification commands marked `NOT_RUN` until the authorized batch; remaining uncertainty; and revert commit/checkpoint. The Project Lead records accepted integration commit, remaining risks and any deferred boundary. No R004 worker may start implementation until separately assigned after this planning mission.
