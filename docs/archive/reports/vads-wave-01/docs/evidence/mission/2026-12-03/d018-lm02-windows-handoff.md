# D018-LM02 Windows handoff queue — D-019

Updated: 2026-12-03T20:41:05+02:00
Owner: Lead / Owner only (Windows-specific repairs and verification)
Coordinator candidate: `fcb626d186f18ec5980c0a1328f0194b9cbcb31e` / tree `a45cac4a3798a33234be9a034d7e9d01d73ec731`. This is the D-018 frozen source candidate `3e401d85201d279488eeaa1dc942b12292fc7547` / `46c2b97b0e16a83a595048bdb98bcd3d6da05845` plus the D-019 documentation-only governance update; no product/test source has changed.

## Queue

| Original ID | Exact selector | Relative test path | Why Windows is required | Command for Lead/Owner | Candidate SHA/tree | Failure evidence | Affected files | Status |
|---:|---|---|---|---|---|---|---|---|
| 1108 | `restored workspace gate requires setting owner credentials` | `test/platform/backup/local_workspace_restore_service_test.dart` | The test constructs `LocalWorkspaceRestoreService` without an injected `spaceProbe` (setup near line 157) and invokes `restore()` (around lines 599–604). On Windows the production branch calls `GetDiskFreeSpaceEx` through `win32` (`lib/src/platform/backup/local_workspace_restore_service.dart`, lines 388–397); Linux returns before that native call. A Linux pass would not prove this native branch. | From `packages/ventio_native_client`: `flutter test --no-pub test/platform/backup/local_workspace_restore_service_test.dart --plain-name "restored workspace gate requires setting owner credentials"` | `fcb626d186f18ec5980c0a1328f0194b9cbcb31e` / `a45cac4a3798a33234be9a034d7e9d01d73ec731` | Original interrupted run `20261203T065659989Z`; the exact inventory records ID 1108 as non-success. Archive SHA-256 `541e03b8b24574f0fbe3439256673a10ae7932a66776222640911a0638862e76`; native log SHA-256 `86a3826f13b483f4507ac6800ac093625685b0d679910c48205fd09285aaa669`. Manifest does not contain the original error/stack or tested source SHA; those remain requested from Lead. | `packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart`; `packages/ventio_native_client/test/platform/backup/local_workspace_restore_service_test.dart` | QUEUED_FOR_LEAD; Windows result NOT_RUN |

## Classification boundary

This queue contains the one source-confirmed Windows-dependent identity from the 161-case inventory. W1 found all 58 cases portable; W2 found all 28 portable; W3 found 74 of its 75 portable. W1 case 562 injects `spaceProbe` and bypasses Win32; W3 case 923 also injects a probe. The inventory's Windows execution origin alone is not treated as OS dependence. The other 160 IDs are routed to Linux portable handling or prior evidence without a Windows retest. No Windows command has been executed or dispatched by the Coordinator.

No other Windows selector is currently queued. The exact per-ID disposition ledger is [`d018-lm02-case-reconciliation.csv`](d018-lm02-case-reconciliation.csv). The previous aggregate `108/161` still lacks a complete ID-level pass map; do not dispatch more Windows work until an ID is both residual and demonstrated to need Windows.
