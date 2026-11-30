# Stage 009 — Constraints and uniqueness

**Scope:** LOCAL declarative constraints enforced by the existing SQLite transaction boundary. Acceptance assertion IDs below match the existing progress-data entries and must remain unchanged.

## Acceptance assertions

- **S009-AC01:** Declarative field and composite uniqueness validates and normalizes supported keys deterministically.
- **S009-AC02:** Documented null and collation semantics are enforced consistently by local persistence.
- **S009-AC03:** Concurrent duplicate creates and conflicting updates cannot both commit.
- **S009-AC04:** Reference integrity and delete/update behavior preserve declared targets without cross-scope leakage.
- **S009-AC05:** Existing collisions block schema activation atomically and errors do not expose sensitive data.
- **S009-AC06:** Stage-specific persistence/reopen/rollback, regression, analyzer, formatter and Git checks pass with recorded counts.

## Contract to verify

- Uniqueness is declared in DocType metadata as a list of named constraints, each containing one or more existing scalar fields.
- String key normalization is deterministic Unicode lowercase after trimming; private comparison tuples are derived in memory inside the SQLite transaction and are never included in errors or diagnostics.
- A row with any `null` component does not participate in a unique key (NULLS DISTINCT); empty string is a value. Composite tuples are normalized component-wise and type-tagged.
- Constraints are checked and recorded inside the same immediate SQLite write transaction as schema activation and record create/update. Rollback leaves both metadata and key material unchanged.
- References resolve only to live records of the declared DocType and exact organization/company/branch scope. A referenced target cannot be soft-deleted while dependents remain.
- Duplicate/reference errors use stable codes and generic safe messages; exception text contains no submitted field values or record contents.

## Minimum test plan

Use fresh disposable on-disk FFI databases. Test single and composite duplicates, update conflicts, two independent SQLite handles racing the same key, null/case/trim behavior, references across scopes, delete restriction, schema activation over pre-existing collisions, rollback/reopen, and safe error text. Preserve raw run logs in `docs/evidence/stage009/<date>/`; never include database files or record payloads.

## Linux verification results

All six assertion IDs retain their existing names from `tools/progress/progress-data.json`; the dashboard and progress data were not modified for this branch. Focused tests use fresh disposable on-disk SQLite databases through `sqflite_common_ffi`.

| Assertion | Result | Evidence |
|---|---|---|
| S009-AC01 | PASS — single and composite declarations are parsed and normalized deterministically; malformed field references are rejected. | `docs/evidence/stage009/2026-11-29/acceptance-final.txt` |
| S009-AC02 | PASS — binary and trimmed Unicode-lowercase comparison, NULLS DISTINCT, composite null behavior, and empty-string key behavior are exercised. | `docs/evidence/stage009/2026-11-29/acceptance-final.txt` |
| S009-AC03 | PASS — a conflicting update leaves stored data unchanged; two independent SQLite handles race and only one duplicate create commits. | `docs/evidence/stage009/2026-11-29/acceptance-final.txt` |
| S009-AC04 | PASS — cross-scope references are rejected, dependent targets cannot be deleted, and the existing reference persistence/reopen regression passes. | `docs/evidence/stage009/2026-11-29/acceptance-final.txt`, `docs/evidence/stage009/2026-11-29/regression-reference-final.txt` |
| S009-AC05 | PASS — schema upgrade and activation both reject pre-existing collisions; metadata/state remain unchanged across close/reopen; duplicate errors are generic and do not contain submitted values. | `docs/evidence/stage009/2026-11-29/acceptance-final.txt` |
| S009-AC06 | PASS — focused acceptance 5/5, relevant regression 1/1, no skipped tests, both package analyzers clean, formatter clean, and final Git whitespace check clean. | `docs/evidence/stage009/2026-11-29/RESULTS.md` |

Linux verification does not exercise Windows-native SQLite or installer/runtime behavior. No Windows-specific S009 dependency was introduced; the Local Lead may include the branch in the existing Windows integration verification before integration.


## Windows integration and final closure

All S009-AC01–AC06 are AUTO-VERIFIED. Native integration 81/81, Core 86/86, analyzers clean, final format passed and Git checkpoint confirmed. See `docs/evidence/stage009/2026-11-29/windows-final-closure.md`. Human acceptance and later dependent-stage regressions remain pending.
