# Initial review and correction log

These attempts are retained to make the correction history reviewable. Final
passing runs are recorded in the corresponding `*-regression.log` files.

1. `flutter pub get --offline` (native client) exited 69 because `postgres`
   was not cached. `dart pub get --offline` (Core) exited 1 because
   `cryptography 2.9.0` was not cached. Online dependency resolution then
   succeeded in both packages; no lockfile changes were retained.
2. The first S014 run exited 1 at compile time because preview and reset were
   behind a private extension; the extension API was made public.
3. The next S014 run exposed optional metadata keys being treated as required,
   a date pattern rejecting `yy-MM-dd`, and writer contention beyond the prior
   retry budget. Parsing was corrected and bounded SQLite busy retries were
   increased. The corrected S014 suite passes 11/11 tests, including AC12.
4. The first S003 regression exited 1 because its connection probe expected
   SQLite `user_version=15`; the numbering migration advances it to 17. The
   assertion was updated and the final regression passes 5/5.
5. A three-process Flutter regression batch caused two transient failures:
   the S003 schema expectation above and a shared temporary database open race
   (`local_numbering_counters already exists`). Counter table creation is now
   idempotent, and the record-store suite passes alone (52/52).
6. Initial Core contracts exited 255 (85 pass, 1 fail) because metadata
   serialization added default keys to legacy naming declarations. Defaults
   are now omitted on serialization; the Core suite passes 86/86.
7. A combined `--plain-name` expression selected no Builder tests (exit 79).
   The two targeted Builder regressions were rerun separately and each passed
   1/1.
8. Initial Flutter analysis reported two lint infos in the new test file; both
   were corrected. Final analyzer results are recorded in `flutter-analyze.log`.
