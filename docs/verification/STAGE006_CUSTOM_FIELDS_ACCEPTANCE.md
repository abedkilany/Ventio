# Stage 006 — Custom Fields Acceptance

**Status:** AUTOMATICALLY VERIFIED
**Roadmap:** Local capability 006, reference 2, Essential. Prerequisites S004 and S005 are automatically verified.
**Scope:** Standalone Flutter Builder, application service, Core field metadata, and authoritative local SQLite.
**Specification:** `VENTIO_ROADMAP.md` § Stage 006.
**Verification policy:** `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md`.

## Implementation audit

- Local DocType definitions and records are owned by `LocalExtensionStore`; its SQLite schema is version 15 and its repository boundary checks owner permissions.
- The Builder already authors typed fields, and `validateDocTypeUpgrade` currently rejects removal of any persisted field. The local Builder does not distinguish custom fields or reorder its field catalog.
- Core `MetadataCustomization` is a versioned package overlay used by the historical workspace/Host flow. It is not connected to the standalone local store, and that distributed flow is outside this stage's implementation scope.
- S006 must store local custom fields separately from base DocType JSON, return a validated effective definition to the local runtime, and keep later package serialization able to consume the effective schema.

## Measurable acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| S006-AC01 | An authenticated local owner adds a typed optional custom field to an existing DocType through the Native Builder; the generated form immediately creates and edits that value with networking disabled. | Builder widget flow over a disposable on-disk SQLite store; assert the field ID, type and optional semantics, then create/edit/read it through generated screens. |
| S006-AC02 | Custom field IDs are stable and remain bound to the `(moduleId, docType)` overlay owner. Duplicate IDs, collisions with base fields, invalid types, required fields and field-level permission overrides fail atomically. Local-owner authorization remains enforced by the application-service and Store boundaries. | Repository tests assert exact error codes and that base metadata, overlay metadata, extension metadata and records remain unchanged after each rejected write; an unauthorized local session cannot save the overlay. |
| S006-AC03 | Custom overlay writes do not rewrite base DocType metadata or existing record identities/values. The effective schema exposes base fields first and custom fields after them. | Compare canonical base JSON and record payloads before/after adding a custom field; close/reopen SQLite and compare again. |
| S006-AC04 | Custom field ordering is explicit and durable. Reordering changes only overlay order; stable IDs and saved values do not change across reopen. | Save two custom fields, reorder, close/reopen, and assert effective field order and exact record values. |
| S006-AC05 | A custom field can be removed only when no saved record contains its key. Removal with any persisted value (including explicit null) is rejected before mutation; an unused field can be removed without changing base metadata or other values. | Table-driven SQLite tests cover unused removal, populated removal, explicit-null removal, rollback and reopen. |
| S006-AC06 | Relevant Core, Store and Builder regressions, formatting and static analysis pass with zero unreported skips. | Run the focused affected suites, `flutter analyze --no-pub`, and format checks; record exact commands, exits, counts and transcript paths. No full platform suite or Release build is routine for this stage. |

## Verification record

### Result — 2026-11-28

All six criteria passed. The implementation stores custom-field ownership and ordering in a versioned SQLite overlay while preserving the base DocType JSON. The Builder authors and reorders optional scalar custom fields, generated record screens consume them offline, and exported bundles receive the effective fields without the local-only overlay key. Rejected overlays preserve the schema, extension metadata and records. Field removal checks both record payload and conflict payload keys, including explicit \`null\`.

Focused verification from \`packages/ventio_native_client\`:

\`\`\`powershell
flutter test --no-pub --reporter expanded test\\application_manager\\extension_store_test.dart test\\application_builder\\extension_studio_test.dart
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib\\src\\application_manager\\local_extension_store.dart lib\\src\\application_builder\\parts\\doctype_builder.part.dart lib\\src\\application_builder\\parts\\reports_and_widgets.part.dart lib\\src\\platform\\localization\\native_english_messages.dart test\\application_manager\\extension_store_test.dart test\\application_builder\\extension_studio_test.dart
\`\`\`

Results: **92 passed, 0 failed, 0 skipped** (exit 0); analyzer reported no issues (exit 0); formatter checked six Dart files with zero changes (exit 0). Exact final transcripts are \`docs/evidence/stage006/2026-11-28/run9-store-builder.log\`, \`run9-analyzer.log\`, and \`run9-format.log\`. After normalizing Dart line endings to LF, analyzer and formatting were rerun and passed in \`run10-analyzer.log\` and \`run10-format.log\`. Earlier failed runs and their corrective history are retained in the same evidence directory; they are not counted as successful verification.

No full-platform regression suite or Windows Release build was run for this stage under \`docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md\`; neither was required by the affected-component acceptance criteria. Automated verification does not constitute owner human acceptance.
