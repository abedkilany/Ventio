# Initial Stage 003 concurrency test failure

- Observed at: 2026-11-28T20:44:31+02:00
- Command: `flutter test --no-pub test/database/local_transaction_safety_test.dart`
- Exit: 1
- Observed result: four of five test cases passed before the independent-writer case failed with SQLite error code 5 (`database is locked`) at `BEGIN IMMEDIATE`; a rerun after correcting report label metadata showed one successful write and one busy-timeout error.
- Cause found: the default `sqflite_common_ffi` test worker serialized calls for independent database handles; its synchronous busy wait blocked the other handle's commit in that shared worker.
- Correction: concurrent writers were moved into separate Dart isolates, each using `databaseFactoryFfiNoIsolate`, and valid namespaced report/print keys were used. The isolated concurrency test and complete transaction suite then passed.
- Evidence limitation: the first run's raw terminal output was overwritten when the focused suite was rerun to the same log path. This file is a transparent incident record, not a reconstructed raw transcript. The failing result remains recorded in `progress-data.json`; successful raw transcripts are preserved separately.
