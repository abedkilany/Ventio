# D-024 — Lead-09 engineering review and remaining verification gate

Reviewed source: `280907fe26ef944c4406c1ffa8d43c6d78513fb7`, branch `lead/d024-wave01-integration`. Remote unchanged at read-back. This is an interim engineering review, **not final acceptance**. No product files changed in Lead-09, no tests executed, no worker dispatch, no main merge, no release.

## Evidence reconciliation

The separate [161-case reconciliation](d024-lead-161-case-reconciliation.csv) preserves every column of the original frozen ledger, appends Lead dispositions and per-ID evidence references, and verifies 161 rows/161 unique IDs. CSV publication: `9e26762007518a8b2a0c9ec1951897728e878bad`.

- 71 frozen Linux PASS, 26 prior ID-mapped PASS, 12 hosted PASS, 16 D023 historical Windows PASS retained without a new targeted requirement, 1 separate ID1108 Windows PASS, 31 original Linux failures with later reported focused PASS: **157 historical retained dispositions**. These are not integrated runtime passes. ID654 lacks exact tested SHA; preserve rather than invent it. ID1108 is based on the prior Lead checkpoint, not a newly read raw transcript. Delivery hashes are explicitly not represented as tested hashes unless supported.
- ID1091: prior Manager-reported PASS at `e2c0e822258ea5c9758ed55f4e849a1e9711c5c9`, WRMP line 2657. Exact test body compared programmatically with integration source; equivalent after extracting the 100ms runAsync delay and pumpAndSettle into settleNavigationRefresh. No new selector change beyond that extraction; retain prior reported PASS without a redundant run. Raw run/log metadata not located, so classify separately as partial evidence, not a freshly confirmed result.
- Three exact selectors require focused verification: 189, 1323, 1368. The last two have historical Windows PASS but changed denial-completion assertions; ID189 has no retained PASS after its new correction. Historical PASS mentioned for 160 distinct IDs including ID1091 and the two reopened IDs; this is NOT a current 160/161 acceptance rate.
- Hosted exact partition: 12 PASS (1192,1200,1207,1209,1211,1213,1221,1222,1229,1220,1244,1304), 18 failures mapped to D023 Windows repairs. The original handoff and D023 evidence remain untouched.

## Engineering review

ID189: `04ea068bacabe44ad14f3e3f09e21e51bccc6d42` changes only the legacy filter/sort validation. The existing read operation check, schema resolution, identity field-policy check and caller mask check precede record access. Unknown legacy fields retain ArgumentError; known denied fields reach existing PERMISSION_DENIED; identity-enforced unknown field still receives generic field denial. `62d2ed5a0dce317502ca6a27b7e1b39e408725be` preserves cache scrubbing, forged-edit denial, hidden search and prior filter denial, and adds denied sort, caller mask, unknown fields and positive exact projection. No new production edit needed from this review. Runtime NOT_RUN.

IDs1323/1368: verified actual ListTile key and callback in `lib/src/platform/navigation/unified_workspace_shell.dart`. The callback is `() => _select(section.id, drawer: drawer)`; _select returns Future<void> and awaits authorization, catches denial and rechecks current section before returning. Production Studio authorization requires extensions.read; saved-report service checks still independently test report permission, including generic denial and sentinel non-disclosure. The revised helper awaits the actual callback (15s bounded), rather than using a later Home tap as proxy; requires Home and absence of protected Studio/detail/fixture. Positive branches remain. Runtime NOT_RUN; actual callback behavior under widget harness must be demonstrated.

Manager normalization: reviewed create-time applyDefaults catch of Core ContractError, converting to ExtensionStoreException(error.code, error.details) at trusted record boundary before assignment/write. Manager ID356 and ID348 exact PASS on `466918ca6d0590418e8f32b91a732078599a1336` documented in WRMP. ID189 adjustment is a separate query path; no rationale to repeat those passing selectors solely for this change. No broad regression.

## Targeted gate only

From `packages/ventio_native_client` on the exact integrated revision, Flutter 3.44.1 / Dart 3.12.1, run each exact selector once and retain exit/output and tested SHA:
```powershell
flutter test --no-pub --reporter expanded test/application_manager/extension_store_test.dart --plain-name "Host field masks scrub cached values and constrain partial edits"
flutter test --no-pub --reporter expanded test/security/stage044_navigation_report_role_matrix_test.dart --plain-name "S044-MAT01 anonymous and explicit DENY cannot reach Studio or saved report"
flutter test --no-pub --reporter expanded test/security/stage044_navigation_report_role_matrix_test.dart --plain-name "S044-MAT01 member operation-grant matrix denies each missing read key"
```
No execution in Lead-09: available repository connector can read/write source/evidence but cannot dispatch a new workflow and no local Flutter environment connected. Owner can execute locally in isolated worktree. If a failure occurs, diagnose only that selector, preserve all other outcomes. Retain unresolved evidence qualifications, broader acceptance gates (including integrated security and release/member-exposure boundaries) and owner decision before final acceptance. No claim of 161/161 or authorization to merge main. 
