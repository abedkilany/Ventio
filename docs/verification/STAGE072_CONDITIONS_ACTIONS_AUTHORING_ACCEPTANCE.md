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

No evaluator, activation/persistence bridge into extension packages, trigger
deduplication, Native execution adapter, live row binding, current-permission
revalidation, transaction, rollback, or runtime effect was added. These need
the reviewed S071 Native transaction interface and remain mandatory for the
roadmap acceptance criteria. Specifically pending: true/false/null execution,
nested expression runtime behavior, exact action order, reject-invalid-before-
activation, second-action rollback, duplicate trigger handling, and permission
denial. Authored action permissions are declarations for validation and are
not runtime authorization grants.

No tests, analyzers, formatter, checks, builds, CI, retries, or Wave01 cases
were run for this slice.
