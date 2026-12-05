# Stage 074 — Core data mapping contract

Status: Core contract plus source-only Native executor, authoring, activation,
reference-binding and refresh-loop code with authored cases; every Core,
Native, Editor and Form identity below is **NOT_RUN**. Store/repository
composition remains pending integration and review. This delivery does not
claim verified runtime execution, runtime acceptance, or stage acceptance.

## Roadmap criteria and trace

The S074 requirement, acceptance criteria, prerequisites, and minimum automated
tests are defined in `VENTIO_ROADMAP.md:960-970`. This source-only slice adds
the pure Core v1 contract in
`packages/ventio_core/lib/src/data_mapping.dart`, exported from
`packages/ventio_core/lib/ventio_core.dart`.

| Roadmap criterion | Contract coverage | Authored case |
| --- | --- | --- |
| Selecting a reference populates configured fields correctly | Core validates reference ownership; Native executor source combines the selected reference and copied values in one adapter update with the expected target revision. Shared adapter composition remains pending. | `S074-CORE01`, `S074-NATIVE01` |
| Missing target is rejected | Schema validator rejects absent source/target resources or fields. Native requires an exact current-scope target projection and fails closed when missing. | `S074-CORE02`, `S074-NATIVE02` |
| Changed source follows declared refresh policy | Snapshot allows only reference selection; live allows its declared source-change or manual trigger. Native rereads current projections on each allowed call; automatic source-change subscription remains pending. | `S074-CORE03`, `S074-NATIVE04` |
| Snapshot/live behavior | Explicit `snapshot` or `live` semantics and required refresh policy are strict wire fields. Native source writes snapshot values on selection and rejects later refresh requests; automatic delivery remains pending. | `S074-CORE03`, `S074-NATIVE04` |
| Null values | Mapping preserves the declared source/target scalar type, which permits nullable record values; Native executor source accepts and copies null for the declared scalar. | `S074-CORE04`, `S074-NATIVE05` |
| Protected/inaccessible source field cannot leak | Validator rejects a source without `readable=true` in the trusted current authorization catalog and rejects a non-writable target. Native adapter contract requires read permission and field projection checks in the execution transaction; reference-field writes are checked separately. | `S074-CORE05`, `S074-NATIVE02`, `S074-NATIVE03` |
| Dependency cycles are rejected | Definition parser builds source-to-target field dependencies and rejects cycles. | `S074-CORE06` |
| A selected reference cannot populate an unrelated record | Validator requires the target alias/module/DocType to match the record that owns the reference field. Native bounds each execution to one owner/reference and one related source schema. | `S074-CORE07`, `S074-NATIVE05` |

## Conservative v1 contract decisions

The roadmap does not freeze a wire schema, relation cardinality, or precise
refresh event names. This contract makes those choices explicit for review:

- A mapping has one reference field, one source field and one target field.
- The reference field must identify the source module and DocType. Both source
  and target are explicit record/module/DocType/field references. The target
  must belong to the same record resource as the reference field, so a relation
  selected on one record cannot write into a different record alias.
- Only one-to-one scalar copies are supported. `many` cardinality is parsed as
  a known value but rejected by validation because no collection target type or
  aggregation semantics are specified.
- Source and target must use the same supported scalar type. Reference-to-
  reference copies are excluded. Enum target domains must include all source
  values. Null is preserved as a value of the declared scalar type at runtime.
- `snapshot` requires `onReferenceSelection`; it captures the selected value
  and later source changes must not rewrite it. `live` requires either
  `onSourceChange` or `manual`; initial reference selection still establishes
  the initial value. The composed Native runtime must deliver those events and
  persist mapping state; these integrations are pending.
- Duplicate rule IDs and target fields, unknown keys, unsupported types,
  missing fields, and source/target dependency cycles are rejected.
- Core validates only the supplied trusted schema/access catalog. It does not
  establish a principal, fetch rows, evaluate values, grant permissions,
  activate mappings, or persist copied values.
- Core does not require the reference field itself to be writable: a mapping
  may run from an already-selected reference. Native must authorize reading
  that field when resolving the selection, and must authorize the field-level
  change before accepting a new reference selection. Native also rechecks
  source reads and target writes in the same active scope/identity boundary.

## Authored case inventory

The cases are in
`packages/ventio_core/test/stage074_data_mapping_contract_test.dart`:

- `S074-CORE01` selected-reference schema binding, typed plan and deterministic
  round-trip.
- `S074-CORE02` missing source/target and mismatched reference rejection.
- `S074-CORE03` snapshot/live refresh-policy distinctions and invalid policy.
- `S074-CORE04` same-type scalar contract, mismatched types and unsupported
  many-to-one cardinality rejection.
- `S074-CORE05` inaccessible source projection and protected target rejection.
- `S074-CORE06` dependency cycle, unknown property and duplicate-target
  rejection.
- `S074-CORE07` cross-alias reference-owner mismatch rejection.

All seven identities are **NOT_RUN** under D-W02-003. No tests, analyzers,
formatter, checks, builds, CI, retries, or Wave01 tests were run for this
delivery.

## Native executor source

`packages/ventio_native_client/lib/src/records/local_data_mapping_executor.dart`
adds `LocalDataMappingExecutor` and the explicit
`LocalDataMappingTransactionPort`. All port operations receive the active
SQLite `Transaction`. The adapter contract requires current-session
authorization, current-scope projections only, and one ordinary update that
combines the selected reference (when it changes) and copied target values
using the expected target revision. The executor validates the Core schema and
access catalog, row/scope/schema identities, exact projection masks, source and
target revisions, scalar/null values, and refresh policy before issuing that
single update.

Selection requests a metadata-only target projection, checks current reference
field write authorization, then reads the selected source values through the
authorized projection adapter. Refresh reads the current reference from the
target projection and re-resolves source values on each call. Snapshot mappings
reject source-change/manual refresh; live mappings permit only their declared
`onSourceChange` or `manual` refresh. No automatic source-change listener is
connected in this source slice.

The shared adapter implementation is deliberately not added to
`LocalExtensionStore`, `LocalApplicationService` or `LocalRecordRepository`.
After S072 transaction work settles, the Coordinator must compose the adapter
from current schema, identity/field-permission and transaction-bound record
update use cases. That adapter must ensure the source read and single target
write use the same executor's transaction and current identity; raw record
table reads are prohibited. The isolated executor cannot verify an adapter
implementation that is not yet composed.

Authored Native identities in
`packages/ventio_native_client/test/records/stage074_local_data_mapping_executor_test.dart`:

- `S074-NATIVE01` reference selection copies values and updates the reference
  in one transaction handle.
- `S074-NATIVE02` missing/inaccessible projections and stale source/target
  revisions fail before target update.
- `S074-NATIVE03` reference-field write, source-field read, and copied-target
  field write permissions are checked before updating.
- `S074-NATIVE04` snapshot refresh rejection and live manual refresh against
  current source values.
- `S074-NATIVE05` null propagation and cross-owner alias rejection.

All five identities are **NOT_RUN**; test cases use an adapter fake and do not
substitute for integration evidence with the actual local record service.

## Native mapping authoring source

`packages/ventio_native_client/lib/src/application_builder/data_mapping_editor_page.dart`
adds a local draft-only editor reachable from each active, installed DocType
card in Extension Details. The editor exposes the selected target's supported
reference fields and a bounded current source/target scalar field catalog. The
Extension Details loader requires the authenticated workspace/user to remain
unchanged, current extension read/manage and record read/update permissions,
active installed source/target packages, current DocType membership, and the
current S043 field projections. Fields with additional schema read/write
permission requirements are excluded because this editor does not resolve
those custom permissions. A changed or unavailable catalog fails closed; it
does not trust a previously displayed field list for save or rule addition.

`LocalDataMappingDraftStore` stores only Core v1 mapping JSON in a bounded
device-local file keyed by workspace, user, module and target DocType. It
validates the Core definition on load and save, isolates users/workspaces,
rejects malformed/oversized/symlinked file paths, and keeps a recoverable
previous draft during replacement. Saving or deleting a draft does not
activate or execute a mapping and does not edit installed package metadata.
Snapshot mappings use reference-selection refresh. Live mappings require an
explicit manual or source-change refresh policy; the UI states that automatic
source-change delivery remains pending. Runtime execution, durable active
mapping state, and source-change subscription remain outside this authoring
slice.

Authored editor/draft source identities in
`packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart`:

- `S074-EDITOR01` authorized scalar selection and draft-only snapshot save.
- `S074-EDITOR02` live mapping requires an explicit refresh policy and labels
  automatic source-change delivery as pending.
- `S074-EDITOR03` current catalog is reloaded before save and a revoked source
  field prevents persistence.
- `S074-EDITOR04` workspace/user isolation and malformed/oversized draft
  rejection.
- `S074-EDITOR05` failed replacement preserves the last good draft.
- `S074-EDITOR06` saving a draft does not activate it.
- `S074-EDITOR07` an explicit activation tap validates the current draft and
  passes the exact target tenant scope.
- `S074-EDITOR08` deactivation removes only the mapping active in the current
  scope.

All eight editor identities are **NOT_RUN**. They are authored source only and
do not establish UI execution, persistence acceptance, or S074 acceptance.
The existing Core and Native executor identities above remain **NOT_RUN**.

## Explicit activation and live reference bindings

`packages/ventio_native_client/lib/src/records/local_data_mapping_reference_binding_repository.dart`
adds separate active-definition and selected-reference tables through an
additive `createTables(DatabaseExecutor)` hook. It does not change the SQLite
user version or open a connection. The repository reads the workspace only
from the current trusted identity session inside the supplied transaction;
activation, deactivation, selection binding, refresh revision advancement,
and resolution all share the caller's transaction. Activation validates the
Core definition against the current authorized catalog. Draft save has no
call to activation and remains inert. Snapshot and live/manual definitions may
be explicitly active for selection or manual use; only a mapping whose rules
are all live with `onSourceChange` receives a durable source-target binding.

Successful reference selection replaces the prior binding for the same
workspace, tenant scope, active mapping version and exact target row. Clearing
the reference removes the binding only after an authorized target projection
confirms the cleared value at the expected revision. Live resolution joins
only active definitions and bindings for the exact source module/DocType/row
and exact scope. It validates canonical definition JSON, mapping identity,
current source schema, duplicate target identity, and a maximum of 100
bindings; it confirms the target reference, current scope, schema, and stored
revision using the existing authorized projection adapter. It reads no record
table directly. `LocalDataMappingLiveSourceRefresh` now advances each bound
target revision after the successful update in the same transaction; a failed
binding update aborts the caller's write. The repository also reauthorizes the
source-change actor against the current identity and read/update permissions
inside that transaction.

The record-form action lane is separate from the draft editor and only uses
explicitly active definitions. Reference selection and manual live refresh are
explicit form actions; neither runs on ordinary form save. Refresh is offered
only for one active mapping whose rules all declare live/manual semantics, and
only when the selected reference matches the persisted target reference. It
reads the current scoped target and source projections, checks current local
session and mapped field access, passes both current revisions to the existing
scoped service, and lets that service reauthorize and apply the refresh. Other
unsaved field edits disable the action. Snapshot and onSourceChange mappings do
not expose manual refresh. Authorization failures clear the form's protected
projection; stale or unsupported requests fail closed. No
automatic/background subscription is introduced here. The live refresh router
runs only from a trusted mutation caller explicitly invoking it inside its
transaction.

The four original form identities, `S074-FORM01` exact active mapping,
`S074-FORM02` preview exclusion, `S074-FORM03` preserving unrelated unsaved
values, and `S074-FORM04` ambiguous mapping denial, remain authored
**NOT_RUN**. The R2 manual refresh UI adds `S074-FORM05` current scoped
revisions, `S074-FORM06` refresh-policy exclusion, `S074-FORM07` unrelated
unsaved edit protection, and `S074-FORM08` stale source/target and revoked
permission failure handling. All eight cases are in
`packages/ventio_native_client/test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart`
and are authored **NOT_RUN**.

Authored repository, revision-loop, and record-integration identities, all
**NOT_RUN**:

- `S074-NATIVE16` draft definitions stay inactive until explicit validated
  activation.
- `S074-NATIVE17` successful reference selection creates or replaces only the
  exact target binding.
- `S074-NATIVE18` workspace, tenant scope, and source identity restrict live
  resolution.
- `S074-NATIVE19` malformed definitions, duplicate targets, and more than 100
  bindings fail closed.
- `S074-NATIVE20` deactivation removes live access; stale source schema or
  target revision fails closed.
- `S074-NATIVE28` an unchanged target revision is accepted for a semantic
  no-op while preserving the binding.
- `S074-NATIVE29` multiple exact targets each advance their binding after the
  corresponding update.
- `S074-NATIVE30` binding revision failure aborts the enclosing transaction.
- `S074-NATIVE35` a source event actor different from current identity is
  denied.
- `S074-NATIVE36` an identity switch during transaction permission checks is
  denied.
- `S074-NATIVE37` a source schema change after selection makes live target
  resolution fail with `DATA_MAPPING_STALE_SOURCE`.
- `S074-NATIVE38` revoked current record-read or record-update permission
  makes source-change refresh reauthorization fail with
  `DATA_MAPPING_EVENT_UNAUTHORIZED`.
- `S074-NATIVE39` selecting a missing source row fails without changing the
  existing target.
- `S074-NATIVE40` selecting a reference for a missing target row fails without
  creating that target.
- `S074-NATIVE41` a source-change mapping refreshes its bound target at the
  store record-update boundary, while a separate manual mapping stays unchanged
  until an explicit refresh rereads the current source and updates only its
  selected target.

These repository, router, UI, form, and record-integration cases are authored
source only. They remain **NOT_RUN** and do not prove composed store/service
behavior or stage acceptance.

## Prerequisites and pending Native work

Roadmap prerequisites S010, S013, S042, S043, and S071 remain the governing
stage dependencies. This source delivery does not assert that those runtime
prerequisites are accepted or that S074 is complete. The binding repository's
current-schema check and source-change permission reauthorization are present;
NATIVE37/NATIVE38 cover schema drift after selection and revoked read/update
permission at refresh reauthorization. The record-store integration cases
NATIVE39–NATIVE41 cover selected-record/missing-row failure and distinguish
manual from source-change refresh across actual store calls. FORM05–FORM08
connect the existing manual refresh service to the form. All new identities
are authored source and NOT_RUN. Real adapter composition review, transaction
atomicity evidence, denied read/write integration, and verified runtime
acceptance remain pending. No tests, analyzers,
formatter, checks, builds, CI, retries, or Wave01 commands were run for this
source slice.
