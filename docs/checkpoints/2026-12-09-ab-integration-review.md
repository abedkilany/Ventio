# 2026-12-09 Team A/B integration review

Status: OPEN — candidate only, no acceptance or main merge. Baseline main: `3dc70f7738312f3d89478cd8d1c40409ed231113`.

## Source provenance
- Team A R2: `3bad9ad3804f9013eb1105f96c0d4ab99d45156c`, 25/41 files reported PASS, 16 dependency-blocked (including partial files).
- Team B continuation: `fec7086820adca7a6e50342c79171d10c665b443`, 49/62 named cases PASS, 8 FAIL, 4 BLOCKED_DEPENDENCY, 1 NOT_VERIFIED. Counts are not comparable to A's file counts.
- Integration candidate: `732c3e0b73ebfffcf34bea4faab769e122aba1ef`; copied all 70 disjoint Native product/test paths from the two branch tips, except two intentionally held source hunks in local_extension_store.dart. No mission-specific AGENTS or report artifacts copied. Original source branches remain intact.
- Lead corrections: final product snapshot `16a30effc217e7e4e87ebf68feb644dac6a61186`. Final source diff: 19 library files and 53 test files (72 paths). This is not a verified PASS.

## Held changes
In local_extension_store.dart preserve the main baseline draft export behavior and unconditional transaction-bound print-field rechecks. A proposed imported-draft snapshot behavior and conditional print-field authorization require separate architecture/security review; do not assume A's dependent tests remain passing after this selection. A's three aggregate field-denial code/message changes are included, without changing the denial decision. No extension-specific member grant expansion.

## Lead repairs
- S059: workspace preference parsing passes the complete JSON map into requireList for shortcutRouteIds, dashboardRouteIds and savedViews; existing per-user isolation and allowed-route filtering unchanged.
- S093: occurrence identity accepts the existing identifier grammar or generated lowercase UUID v4. Module/report/filter identifier rules and event ID equality unchanged. New S093-REG01 checks digit-leading UUID, malformed identity, mismatched event ID and rejection in metadata identifier.
- S093 source literal insertion was corrected before verification; final diff from the assembled candidate is six additions/one deletion in the policy file, three parser replacements and one regression case.

## First verification cases
Use the pinned Flutter 3.44.1/Dart 3.12.1 environment, resolve locked dependencies, and run one exact case per invocation from packages/ventio_native_client. No full-file/group run, no test initiated by this integration task.

```sh
flutter test --no-pub --reporter expanded test/platform/workspaces/stage059_workspace_builder_test.dart --plain-name 'S059-WORKSPACE02 preferences stay separate for two users and survive reopen'
```

```sh
flutter test --no-pub --reporter expanded test/application_runtime/stage093_report_schedule_policy_test.dart --plain-name 'Stage093ReportScheduleRequest S093-REG01 accepts a digit-leading schedule UUID only in occurrence identity'
```

```sh
flutter test --no-pub --reporter expanded test/application_manager/stage093_scheduled_report_effect_test.dart --plain-name 'csv occurrence output recovers from the queue commit across restart'
```

Require one selected case and exit 0 for each independent PASS. Then target affected S044/S045 cases, S058 RUNTIME02, S074 audit, S092 authorization/RTL PDF, S071/S072/S075 contract, and remaining B1 cases. Reconcile evidence after integration; never add case totals to file totals. Review held draft/print authorization changes before final integration. No main merge, dashboard/registry update, or release approval. Windows desktop tests remain deferred to genuine Windows.
