# Stage 072 condition/action authoring

Status: authoring and local-draft source plus test cases delivered; cases are
**NOT_RUN** under D-W02-003. This is not Stage 072 acceptance.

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
256 KiB, parsed again through the closed Core graph parser on load, and never
activated or executed. The editor visibly states that it is draft-only and
exposes no activation or run action. English labels are in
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

## Remaining Stage 072 work

The Core evaluator is a pure action-path planner only; it does not perform
Native authorization or effects. No activation/persistence bridge into
extension packages, Native execution adapter, live row binding,
current-permission revalidation, transaction, rollback, or runtime message
effect was added. These remain mandatory for the roadmap criteria. Specifically
pending: Native true/false/null execution, nested branch runtime, action order,
reject-invalid-before-activation, second-action rollback, duplicate execution
handling, and permission denial. Authored action permissions are declarations
for validation, not runtime authorization grants.

`STAGE072_NATIVE_EXECUTION_CONTRACT_PROPOSAL.md` proposes the Native request,
binding, snapshot, action, transaction, result, activation, and idempotency
semantics for review. It is source documentation only; it is not a frozen
contract or runtime implementation. Automatic trigger execution remains gated
on S073 Native event and durable delivery work. Under the proposal,
`showMessage` is ordered response data for manual runs, and receipt replay
returns the same keys without guaranteeing exactly-once display. Clients
should deduplicate by receipt ID and message ordinal where possible. Automatic
graphs reject `showMessage`; automatic after-commit use remains prohibited until
a durable notification sink and acknowledgement contract exist. Storage
preflight identifies `LocalExtensionStore`'s workspace SQLite v28 and its
existing additive table-registration seam as the proposed owner for an S072
receipt repository/table; no active-graph registry or execution-receipt table
currently exists. Only active-local, installed extensions with non-null stored
`installed_bundle_json` qualify; `readInstalledBundle`'s draft/export fallback
is not package evidence. Snapshot and fingerprint revalidation must occur in
the same transaction as activation and effects to prevent a TOCTOU gap.
`local_audit_events` is unsuitable for receipts because it is pruned and has no
request-hash/result payload. Receipts use the live
workspace/user/module/DocType/graph ID/graph version/execution ID tuple; a
request-hash mismatch for that key returns `IDEMPOTENCY_KEY_CONFLICT`.
Activation ownership, full fingerprint inputs, receipt retention/eviction,
migration/version strategy, and backup/restore compatibility remain open. The proposal remains
documentation only; no runtime or schema was added.

No product tests, analyzers, formatter, builds, CI, retries, or Wave01 cases
were run for this slice. An accidental `git diff --check` was invoked during
documentation review; its exact time is unknown, the nearest observed
checkpoint is `2026-12-05T18:09:04Z`, and it exited 0. This was outside the
assignment's no-check boundary.
