# Stage 072 condition/action authoring

Status: authoring, local-draft, and manual Native execution source plus test
cases delivered; all authored cases are **NOT_RUN** under D-W02-003. This is
not Stage 072 acceptance.

## Criteria trace

Roadmap criteria: `VENTIO_ROADMAP.md:939-950` (S072; prerequisites S054,
S055 and S071). The authoring entry point is added to each DocType card in
`packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart`.
It opens the isolated editor in
`packages/ventio_native_client/lib/src/application_builder/condition_action_graph_editor_page.dart`.

The editor composes forward-routed branch/action/end nodes, typed field
comparisons, nested all/any groups, negation, explicit true/false/null branch
destinations, and set-field/create-record/update-record/stable-message-key
actions. Scalar fields and declared DocType create/update permissions seed the
authoring catalog. The editor serializes through the versioned Core
`ConditionActionGraph` and invokes `ConditionActionGraphValidator` before save;
unknown fields, invalid value types, out-of-catalog targets, protected fields,
and graph/budget errors cannot be persisted by the editor.

Local drafts are stored separately from DocType/package metadata by
`packages/ventio_native_client/lib/src/application_builder/local_condition_action_graph_draft_store.dart`.
The device-local JSON file is identity-scoped by authenticated workspace ID,
immutable local user ID, module, and DocType; entry fails closed when no
authenticated local session is available. Draft paths reject symlinked parent
components. Saves use exclusive unique temporary files in the same directory.
The pinned Dart SDK's `File.rename` API documentation says an existing target
file or link is removed first and does not promise atomic replacement
(`/workspace/.toolchains/flutter-3.44.1/bin/cache/dart-sdk/lib/io/file.dart:281-284`, the SDK source inspected for this task).
The store therefore moves the last good draft to a `.previous` recovery path
before installing a new file, restores it when installation fails, and reads
the recovery copy if restoration cannot complete. The prior draft remains
available through the backup during replacement; this does not claim
cross-platform atomic visibility or power-loss durability. Files are capped at
256 KiB, parsed again through the closed Core graph parser on load. The original
editor was draft-only; R2 adds separate explicit activation and manual run
controls without activating drafts implicitly. English labels are in
`packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`.

Authored widget/store cases in
`packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart`:

- `S072-AUTHOR01` nested typed condition authoring and saved branch paths.
- `S072-AUTHOR02` explicit create-record target and declared create permission.
- `S072-AUTHOR03` invalid typed condition value is not saved.
- `S072-DRAFT01` local draft round-trip and delete.
- `S072-DRAFT02` same module/DocType drafts remain isolated across authenticated workspace and user IDs; a different user's delete leaves the owner draft readable.
- `S072-DRAFT03` symlinked parent rejection and recovery of graph A rather than distinct valid graph B after an injected install-rename failure that occurs after the temp has been written.

All six are **NOT_RUN**. The existing Core identities `S072-CORE01` through
`S072-CORE05` remain separately NOT_RUN.

## Native manual activation and execution (source only)

The Native manual path is source-delivered in:

- `packages/ventio_native_client/lib/src/records/local_condition_action_models.dart`
- `packages/ventio_native_client/lib/src/records/local_condition_action_contracts.dart`
- `packages/ventio_native_client/lib/src/records/local_condition_action_repository.dart`
- `packages/ventio_native_client/lib/src/records/local_record_repository.dart`
- `packages/ventio_native_client/lib/src/local_data/local_store_contracts.dart`
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`

The LocalExtensionStore additive initializer registers S072 graph and receipt
tables inside its existing v28 transaction without changing `user_version`.
Activation and every run require an authenticated session, current permission
checks, an active installed extension row, a non-null
`installed_bundle_json`, exact stored bundle/extension/DocType consistency,
and current effective schema validation. The graph, package, schema,
permissions, scope and effects are checked in the same write transaction.
Execution uses Core's bounded immutable-snapshot evaluator; setField,
createRecord and updateRecord effects go through existing validated record
use cases. Record audit and revision history remain in the transaction;
authorization denials are deferred until rollback. The response contains no
record values. It returns created IDs only in the committed result and returns
allowlisted `showMessage` keys as ordered response data with receipt-wide
ordinals. This source adds no UI display.

The activation request also accepts an immutable snapshot of up to 64 optional
`AutomaticActionDefinition` values in `automaticActions`. The optional
`automaticActionScope` is an explicit `RecordScope` for every definition and
is required when the collection is non-empty; no scope is inferred from the
authenticated user and no wildcard binding is created. Any supplied scope is
validated. Every
definition must be enabled, use the `afterCommit` phase, have unique trigger
and automation/version identities, and reference the graph ID/version being
activated. Existing manual-only request call sites keep the default empty
collection and null scope. R2 connects the editor to the Native activation
service; the approved graph and all bindings are persisted in the same SQLite
transaction and exact scope. Lifecycle mutation hooks match that exact tenant
scope. This source change does not add an automatic scheduler or claim runtime
verification.

The receipt key is workspace/user/module/DocType/graph/version/execution ID.
The canonical request hash includes the graph payload, scope, and ordered
alias bindings with expected revisions. Same-hash replay reauthorizes the
current session, package, graph, scope and permissions and returns the stored
receipt without applying effects; a different hash returns
`IDEMPOTENCY_KEY_CONFLICT`. Receipts are not pruned while retention policy is
unresolved. Failed effects roll back the entire submitted batch, discard
tentative message/create results, and do not write a receipt.

New Native source identities in
`packages/ventio_native_client/test/records/stage072_native_execution_test.dart`:

- `S072-NATIVE-EXEC01` activation survives store reopen and commits create plus ordered message result.
- `S072-NATIVE-EXEC02` same receipt replays ordered keys without another write and rejects hash conflict.
- `S072-NATIVE-EXEC03` later lifecycle denial rolls back earlier action and exposes no message result.
- `S072-NATIVE-EXEC04` one physical update target cannot repeat across batch invocations.
- `S072-NATIVE-EXEC05` true, false and null branches use their explicit bounded paths.
- `S072-NATIVE-EXEC06` created-record aliases cannot be read or targeted later in graph v1.
- `S072-NATIVE-EXEC07` the same execution ID has an independent receipt for a second authenticated user; that user can replay only their own receipt.
- `S072-NATIVE-EXEC08` a create action replay returns the first created record ID and does not add a second record.
- `S072-NATIVE-EXEC09` an explicit role update denial leaves the target unchanged and persists a redacted denial audit event after the rejected transaction.
- `S072-NATIVE-EXEC10` malformed installed bundle JSON fails closed with no effects.
- `S072-NATIVE-EXEC11` a disabled/revoked installed package cannot execute an active graph.
- `S072-NATIVE-EXEC12` installed package/schema disagreement fails closed with no effects.

All twelve are **NOT_RUN**. The new cases are authored in
`packages/ventio_native_client/test/records/stage072_native_execution_test.dart`;
EXEC07-09 use the local identity, record-policy, and audit APIs, while
EXEC10-12 construct malformed/revoked package or schema states and assert
rejection without effects. These source assertions do not establish runtime,
restart, cross-workspace, Windows, or wave-gate results.

## Remaining Stage 072 work

The Core evaluator is a pure action-path planner; it does not perform Native
authorization or effects. Native manual activation/execution source is now
present but remains NOT_RUN and unaccepted. Remaining source/runtime review
includes deeper nested-branch coverage and runtime proof of duplicate
physical-target rejection across an invocation batch. Native requires each action permission
to match the current DocType operation permission and checks it against the
live session; the graph declaration itself is never a grant.

`STAGE072_NATIVE_EXECUTION_CONTRACT_PROPOSAL.md` records the reviewed Native
request, binding, snapshot, action, transaction, result, activation, and
idempotency semantics used by this source implementation. S073 now provides
the durable event outbox and bounded recovery path. Under the proposal,
`showMessage` is ordered response data for manual runs, and receipt replay
returns the same keys without guaranteeing exactly-once display. Clients
should deduplicate by receipt ID and message ordinal where possible. Automatic
graphs reject `showMessage`; after-commit execution remains bounded to the
approved graph and current event actor. Storage
preflight identified `LocalExtensionStore`'s workspace SQLite v28 and its
existing additive table-registration seam as owner for the S072 graph and
receipt repository/tables. Only active-local, installed extensions with
non-null stored
`installed_bundle_json` qualify; `readInstalledBundle`'s draft/export fallback
is not package evidence. Snapshot and fingerprint revalidation must occur in
the same transaction as activation and effects to prevent a TOCTOU gap.
`local_audit_events` is unsuitable for receipts because it is pruned and has no
request-hash/result payload. Receipts use the live
workspace/user/module/DocType/graph ID/graph version/execution ID tuple; a
request-hash mismatch for that key returns `IDEMPOTENCY_KEY_CONFLICT`. The
editor configures only approved catalogued `afterCommit` bindings for the exact
graph ID/version and current scope; the event path uses explicit bounded
recovery and adds no background worker.
Activation ownership, full fingerprint inputs beyond the current package and
effective schemas, receipt retention/eviction, migration/version strategy,
uninstall behavior, and backup/restore compatibility remain open. The Native
tables are additive at v28 and are not yet covered by backup/restore admission.

No product tests, analyzers, formatter, builds, CI, retries, or Wave01 cases
were run for the Native implementation slice. An accidental `git diff --check`
was invoked during documentation review; its exact time is unknown, the nearest observed
checkpoint is `2026-12-05T18:09:04Z`, and it exited 0. This was outside the
assignment's no-check boundary.

## R2 editor-to-service integration (source only, NOT_RUN)

The active-installed DocType entry now passes the existing
`LocalApplicationService` and exact current `RecordScope` to the editor. The
editor validates and saves the current graph before explicit activation, then
waits for the Native activation API to persist that approved graph and its
optional event bindings in one transaction. Event configuration is no-code,
limited to enabled catalogued `afterCommit` definitions tied to the exact graph
ID/version and current scope. Manual runs read only the graph's referenced
aliases, show current selected record revisions, and submit those same IDs and
revisions with the exact scope. The UI shows stable contract error codes and
committed results only; message keys appear only for a committed run.

The integrated editor source and tests are in
`packages/ventio_native_client/lib/src/application_builder/condition_action_graph_editor_page.dart`
and
`packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart`.
`S072-ACTIVATEUI01`, `S072-EVENTCONFIGUI01`, and `S072-MANUALRUNUI01` are
authored **NOT_RUN**. The callsite is
`packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart`.
This is programming delivery only; central acceptance and all test execution
remain pending.
