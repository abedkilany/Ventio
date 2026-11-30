# Stage 012 — Hierarchical Data Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Standalone local SQLite. S010 and S014 remain centrally `AUTO-VERIFIED` and were not reopened.  
**Acceptance source:** `VENTIO_ROADMAP.md`, Stage 012; re-audited preparation `docs/coordination/STAGE012_HIERARCHY_PREPARATION.md`.

## Acceptance results

| ID | Assertion | Result |
|---|---|---|
| S012-AC01 | Explicit hierarchy metadata identifies one optional same-DocType reference and bounds depth to 1–32. | PASS — Core and local metadata parsing reject malformed declarations, wrong reference types/targets, required parent fields and invalid depth. The DocType Builder now exposes a hierarchy configuration action. |
| S012-AC02 | Scoped parent selection and descendant traversal return valid live records with stable record IDs. | PASS — deterministic breadth-first traversal and prospective-parent candidates operate within exact local scope; traversal is bounded at 10,000 nodes and candidates omit self, descendants and depth-invalid choices. |
| S012-AC03 | Create/move reject self-parent, cycles, missing/cross-scope parents and depth overflow, including descendant depth. | PASS — SQLite tests cover self, cycle, missing/cross-scope targets and subtree move depth. |
| S012-AC04 | Mutations are atomic and preserve valid trees under concurrent moves; deletion policy is explicit. | PASS — opposing concurrent moves cannot leave a cycle; non-leaf deletion is restricted and leaf deletion uses existing local soft-delete behavior. |
| S012-AC05 | Reopen and activation preserve valid graphs and invalid graph activation/schema updates fail without partial changes. | PASS — valid graph survives close/reopen; a legacy self-cycle blocks schema activation and leaves metadata and record values unchanged. |
| S012-AC06 | Relevant relationship behavior, focused tests, analyzer, formatter and repository checks pass; later access filtering/tree UI are tracked. | PASS on Linux for the focused commands below. Permission-filtered traversal remains S042; full tree UI remains S066. Windows checks remain pending. |

## Implementation

- `packages/ventio_core/lib/src/metadata.dart`: adds validated `HierarchyDefinition` and optional hierarchy metadata to DocTypes.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`: validates graph state in SQLite write transactions for create/update, schema save and activation; adds bounded candidate and deterministic descendant queries; rejects invalid/corrupt graphs and prevents deleting non-leaves.
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`: exposes hierarchy query operations through the local application service.
- `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart`: provides the hierarchy-aware parent selector while preserving the current parent during async candidate loading.
- `packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart`: adds same-DocType parent and maximum-depth configuration.
- `packages/ventio_native_client/test/application_manager/stage012_hierarchy_test.dart`: six focused tests against disposable on-disk SQLite and a native widget selector.
- No SQLite schema migration was needed; hierarchy configuration is declarative DocType metadata.

## Focused verification

All commands exited 0. The complete outputs are in `docs/evidence/stage012/2026-11-29/`.

| Command | Result | Evidence |
|---|---|---|
| From `packages/ventio_native_client`: `flutter test test/application_manager/stage012_hierarchy_test.dart --reporter expanded` | 7 passed, 0 failed, 0 skipped | `hierarchy-acceptance.log` |
| From `packages/ventio_core`: `dart test/all_tests.dart` | 87 passed, 0 failed | `core-contracts.log` |
| From `packages/ventio_native_client`: `flutter analyze --no-pub` | 0 issues | `flutter-analyze.log` |
| From `packages/ventio_core`: `dart analyze` | 0 issues | `core-analyze.log` |
| `dart format --output=none --set-exit-if-changed` on seven changed Dart files | 7 formatted, 0 changed | command exited 0 |
| `git diff --check` | clean | command exited 0 |

The widget selector test verifies that self and descendant candidates are absent while valid roots remain selectable. The SQLite tests use isolated temporary databases, including a separately opened connection for competing moves. S010/S014 feature suites were not rerun.

## Windows verification pending

Run on Windows x64 with Flutter 3.44.1 / Dart 3.12.1:

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage012_hierarchy_test.dart --reporter expanded
flutter analyze --no-pub
Pop-Location
Push-Location packages/ventio_core
dart test/all_tests.dart
dart analyze
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_core/test/all_tests.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/stage012_hierarchy_test.dart
git diff --check
```

GitHub Windows verification issue: [#3](https://github.com/abedkilany/Ventio/issues/3). It records S012, final checkpoint SHA, changed source/test paths, exact commands and expected assertions. Windows pending is not an implementation failure.

## Limitations and later obligations

- AC05 invalid-legacy-graph activation rollback is implemented but not directly tested yet; do not treat AC05 as fully verified until the test is added and passes.
- Traversal has a hard 10,000-node work bound and fails closed when exceeded.
- Parent selector/traversal use exact scope and local identity checks; permission-filtered row visibility is deferred to S042.
- Full tree UI is S066. S013 must preserve record and S011 child row IDs during calculation; S016/S017, S020, S028/S029 must preserve and revalidate hierarchy through schema/data changes, backup/restore and updates/rollback.
- No human acceptance or central stage closure is claimed.


## Integrated Windows evidence and central decision — 2026-11-30

See [merged acceptance reconciliation](../evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md). The integrated Windows suite on the exact merged tree passed. Earlier Windows-pending text is historical. Central S012 automated acceptance is approved: eight hierarchy cases including round-trip, scope, concurrency and persistence. Later S042/S066 obligations remain. Historical command-specific documentation is retained.
