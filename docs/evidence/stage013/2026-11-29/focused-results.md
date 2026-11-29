# S013 focused results — 2026-11-29

- New calculation/SQLite acceptance: 2 passed, 0 failed; exit 0.
- S011 child table regression: 6 passed, 0 failed; exit 0.
- Existing child calculation/reference/reopen regression: 1 passed, 0 failed; exit 0.
- DocType Builder child/calculation authoring: 1 passed, 0 failed; exit 0.
- Native analyzer: 0 issues; exit 0.
- Formatter: 2 changed Dart files, no formatting changes; exit 0.
- `git diff --check`: clean; exit 0.
- Initial focused run revealed child row IDs were regenerated on same-size updates without caller-provided internal IDs. Fixed in LocalExtensionStore and reverified with the focused and S011 tests.
- Windows-native verification remains pending; issue reference is recorded in the acceptance report after checkpoint.
