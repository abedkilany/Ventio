# S016 focused results — 2026-11-29

- Schema preview impact/blocker: 1 passed, exit 0.
- Injected mid-migration failure/atomic rollback: 1 passed, exit 0.
- Reference retarget rejection/data preservation: 1 passed, exit 0.
- Existing additive/destructive schema upgrade: 1 passed, exit 0.
- Existing rename/default migration: 1 passed, exit 0.
- Existing numeric narrowing validation: 1 passed, exit 0.
- Builder migration authoring: 1 passed, exit 0.
- Native client analyzer from its package directory: 0 issues, exit 0.
- Formatter: 4 files, 0 changed, exit 0.
- `git diff --check`: clean, exit 0.
- A mistaken analyzer invocation from repository root exited 1 with 2,022 unrelated package-resolution errors; corrected package-scoped command passed. This was a command working-directory error, not a code failure.
