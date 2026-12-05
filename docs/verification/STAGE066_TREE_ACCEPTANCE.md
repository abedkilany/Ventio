# S066 — Tree view acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 066](../VENTIO_ROADMAP.md#stage-066--tree-view)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Render only a declared hierarchy using authorized parent-field reads | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_tree_page.dart` and `LocalApplicationService` | Integrated; selectors not run |
| Lazy, bounded traversal with expand/collapse and paging | Tree page loads one branch at a time (50 rows per query) and caps expansion depth at 32 | Integrated; selectors not run |
| Authorized selection and controlled moves persist; cycles and denied moves fail | Tree page delegates candidates and writes to authorized hierarchy/update services | Integrated; selectors not run |
| Missing/inaccessible parents do not disclose hidden identifiers | Authorized root/child query; inaccessible parent field fails closed | Integrated; selectors not run |
| Hierarchy remains navigable after local store restart | Reopen test persists root, child and grandchild records, then expands both levels through the tree page | Authored; NOT_RUN under D-W02-003 |
| Open tree from an active installed DocType with hierarchy metadata | `packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart` | Integrated; route selector not authored |

## Authored selectors

- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-001 uses the declared typed hierarchy field`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-002 loads children only after expansion`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-003 bounds each branch query and paginates`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-004 delegates move authorization and cycle checks`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-005 fails closed when parent access is unavailable`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-TREE-IDENTITY-006 exposes stable selection and move controls`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-BEHAVIOR-001 expands and collapses a multi-depth authorized tree`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-BEHAVIOR-002 persists an authorized move and rejects a cycle`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-BEHAVIOR-003 omits a record with a missing parent without disclosure`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-BEHAVIOR-004 hides the tree when the parent field is inaccessible`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart :: S066-BEHAVIOR-005 preserves the hierarchy after store reopen`

All eleven selectors are NOT_RUN under D-W02-003. The reopen case is authored source only; no result is inferred. The report records a complete programming delivery separately from product verification and central acceptance. No central stage acceptance is claimed.
