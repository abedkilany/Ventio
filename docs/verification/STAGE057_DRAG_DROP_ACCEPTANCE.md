# S057 — Drag-and-drop design acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 057](../VENTIO_ROADMAP.md#stage-057--drag-and-drop-design)

## Criteria and source mapping

| Roadmap requirement / criterion | Candidate source | Source review |
|---|---|---|
| Native drag/drop moves components and fields only into valid targets | `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart` | Component targets validate parent/cycle/depth constraints; field targets validate section ownership and preserve the existing form field inventory. |
| Keyboard alternatives reorder components and fields | Same builder page | Accessible move controls provide non-pointer reorder paths for page components and form fields. |
| Undo restores the previous layout; cancel restores pre-edit state | Same builder page | Layout mutations capture snapshots; Undo and Cancel restore their respective snapshots before save. |
| Invalid drops leave the serialized layout unchanged | Same builder page | Descendant drops and other invalid destinations are rejected before mutation. |
| Saved layout is deterministic across reopen | Same builder page and `DocTypeDefinition` serialization | The candidate preserves the S056 allowlisted/versioned layout schema; serialization uses stable metadata ordering and the authored case compares saved and reopened metadata. |

## Authored test source

`packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart` contains nine new identities:

- `S057-DRAG01 moves components within the same container`
- `S057-DRAG02 moves components into a valid nested container`
- `S057-KEYBOARD01 reorders a component with accessible controls`
- `S057-FIELD-DRAG01 moves a field between valid form sections`
- `S057-FIELD-KEYBOARD01 keeps keyboard field ordering available`
- `S057-CANCEL01 restores the original tree before save`
- `S057-INVALID01 rejects dropping a container into its descendant`
- `S057-UNDO01 restores the prior layout order`
- `S057-REOPEN01 preserves deterministic layout metadata equality`

All nine cases are **NOT_RUN** under D-W02-003. The source covers the roadmap's drag/drop, keyboard, cancel, invalid-drop, undo and save/reopen requirements. No test, analyzer, formatter, build, CI or verification command was run for this delivery. This trace records implementation and test-source mapping; it does not claim product verification or central acceptance.
