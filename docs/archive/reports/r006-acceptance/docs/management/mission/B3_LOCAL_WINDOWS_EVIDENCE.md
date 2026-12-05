# R006 — B3 local Windows evidence review

Lead inspected the owner-uploaded archive `R006-B3-Evidence.zip`, SHA-256 `ff31859915e9d4bdb723e64c7c7e4eefda7840ba1840fac941888d180434b1b6`. The original archive remains with the owner; this is the reviewed evidence extract, not a replacement for raw logs.

- Run ID: 20261201T122115615Z; started 2026-12-01T14:21:15.6320422+02:00; finished 14:23:13.1958989+02:00.
- Windows physical desktop device, AMD64, Windows version 10.0.26300.9974, Flutter 3.44.1 stable, Dart 3.12.1, PowerShell 7.7.0.
- Operation: test-file; `flutter test --no-pub --reporter=json -d windows integration_test/application_builder/s010_s014_authenticated_numbering_windows_test.dart`.
- Offline lockfile resolution: PASS, exit 0. Targeted test: PASS, 1 passed / 0 failed / 0 skipped, exit 0. No Release requested. All unselected operations NOT-RUN.
- Isolated TEMP/TMP; service/Host opt-in variables cleared. Disposable temp root removed after success.
- Source provenance: local checkout 7618283638c15874e1ef0db7941101f13db3409c plus the reviewed 65-line B3 scroll-only change subsequently pushed at 7efa5afe208fc824715685ff1a8b903f8c4e7c77; three Flutter-generated Windows plugin files locally modified and not committed. Archive does not itself record Git SHA/diff. Owner transcript and remote diff support the association; generated-file diff review remains outstanding. Do not represent this as a clean exact-commit comprehensive run.

## Raw native-tests.log checkpoint extract

```jsonl
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: authenticated","type":"print","time":94630}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: records-list-open","type":"print","time":97286}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: first-preview-AST-0003","type":"print","time":97783}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: repeated-preview-AST-0003","type":"print","time":98778}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: record-saved-AST-0003","type":"print","time":99384}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: relationship-saved","type":"print","time":100915}
{"testID":3,"messageType":"print","message":"UI_CHECKPOINT: reopened-record-and-relationship-verified","type":"print","time":104416}
{"testID":3,"result":"success","skipped":false,"hidden":false,"type":"testDone","time":104435}
{"success":true,"type":"done","time":104448}
```

Lead conclusion: the targeted B3 business assertions executed successfully on actual Windows after the fixture and navigation repairs. No B3 repeat requested. B1 HOLD remains; B4 actual executable/restore/lock smoke is pending. No final R006 or S020 acceptance claimed.
