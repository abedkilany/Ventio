# S017 focused results — 2026-11-29

- Populated migration history/checksum/reopen/replay/tamper/skip: 1 passed, exit 0.
- Mid-migration failure rollback plus same-plan retry: 1 passed, exit 0.
- Safe additive and destructive schema upgrade regression: 1 passed, exit 0.
- Declared rename/default migration: 1 passed, exit 0.
- Unresolved Host command migration guard: 1 passed, exit 0.
- Fresh and historical SQLite schema compatibility v16, v17 variants, v18: 5 passed, exit 0.
- Direct v20→v21 upgrade with preserved local data: 1 passed, exit 0.
- v19 local child identity backfill through v21: 1 passed, exit 0.
- Native analyzer: 0 issues; exit 0.
- Formatter: 3 files, 0 changed; exit 0.
- `git diff --check`: clean; exit 0.
- During development, a duplicate `CREATE TABLE` in downgraded test fixtures and a missing synthetic no-op migration path were found and corrected. The exact focused migration tests listed in the acceptance report passed after fixes. No S010/S014 feature tests were rerun.
- A final analyzer invocation was again issued from the repository root by mistake and reported unrelated package-resolution failures; the native-package-scoped analyzer was run separately and passed with 0 issues. Only the package-scoped result counts.
