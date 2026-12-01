# S037 — VADS-WAVE-01 targeted Windows evidence

Recorded: 2026-12-01T23:40:02+02:00

## Exact tested candidate

- Branch: `worker/vads-wave-01`
- Tested commit: `30b1afed9897162bf0ada01132eb12e919313d3a`
- Tested tree: `69e5d9fb232340cfb0b157165c09b077f00ad3ed`
- Workflow: `.github/workflows/windows-cloud-verification.yml`, workflow ID `435084690`
- Runner: GitHub hosted Windows (`windows-latest`)
- Toolchain declared by workflow: Flutter `3.44.1`, Dart `3.12.1`; toolchain setup and confirmation steps succeeded in each passing run.
- Dispatch method: `gh workflow run windows-cloud-verification.yml --repo abedkilany/Ventio --ref worker/vads-wave-01 -f operation=test-file -f test_path=<path>` with `GH_TOKEN` secure credential; the token was never printed or stored in evidence.

## Required S037 selectors

Every successful run checked out the exact tested commit above and completed the focused test step, evidence collection and artifact upload successfully. The workflow run conclusion is `success`; each artifact listed below is confirmed by GitHub artifact metadata. Artifact payloads and detailed test counts could not be retrieved because the API download redirects to `productionresultssa2.blob.core.windows.net`, which is outside the current environment egress allowlist. Test counts are therefore **unavailable**, not inferred.

| Required assertion scope | `test_path` | Successful run ID / URL | Artifact ID / name | Result |
|---|---|---|---|---|
| S037 account lifecycle, owner floor, duplicate username, owner migration preservation and rollback | `test/identity/local_user_administration_test.dart` | `46747367149` / https://github.com/abedkilany/Ventio/actions/runs/46747367149 | `15541611525` / `ventio-windows-verification-46747367149` | PASS |
| Owner reauthentication and record access after reopen | `test/platform/standalone_foundation_test.dart` | `46748323879` / https://github.com/abedkilany/Ventio/actions/runs/46748323879 | `15540238348` / `ventio-windows-verification-46748323879` | PASS |
| Existing relationship/schema behavior at current version | `test/application_manager/stage010_relationships_test.dart` | `46748992165` / https://github.com/abedkilany/Ventio/actions/runs/46748992165 | `15541672633` / `ventio-windows-verification-46748992165` | PASS |
| Existing schema migration compatibility and historical fixtures | `test/application_manager/s010_s014_schema_migration_test.dart` | `46749448910` / https://github.com/abedkilany/Ventio/actions/runs/46749448910 | `15542536712` / `ventio-windows-verification-46749448910` | PASS |
| Existing local transaction-safety/schema compatibility | `test/database/local_transaction_safety_test.dart` | `46750393153` / https://github.com/abedkilany/Ventio/actions/runs/46750393153 | `15541284129` / `ventio-windows-verification-46750393153` | PASS |
| Existing extension-version/current-schema compatibility | `test/application_manager/stage022_application_versions_test.dart` | `46747396237` / https://github.com/abedkilany/Ventio/actions/runs/46747396237 | `15541706725` / `ventio-windows-verification-46747396237` | PASS |

## Superseded dispatches

The initial rapid dispatches shared a per-ref concurrency group. GitHub canceled the four pending runs below when newer runs were queued; these cancellations are not test failures or passing evidence. Each affected selector was subsequently dispatched individually and passed in the table above.

| Canceled run ID | Re-run selector |
|---|---|
| `46747373249` | `test/platform/standalone_foundation_test.dart` |
| `46747379214` | `test/application_manager/stage010_relationships_test.dart` |
| `46747385616` | `test/application_manager/s010_s014_schema_migration_test.dart` |
| `46747391040` | `test/database/local_transaction_safety_test.dart` |

## Review and limits

- Six distinct, required S037 selectors have successful exact-commit workflow results. No affected assertion failed; no repair or retest was needed.
- Source, criterion map and test path review completed on the coordinator candidate. S037 retains the immutable S000 owner pointer, owner-only local administration and unavailable non-owner sign-in through S045.
- Successful workflow conclusions and artifact metadata are retained; detailed logs, artifact payloads and test pass counts remain unavailable through current egress. No local tests, analyzer, formatter check, build, broad regression or Release was run.
- S020 post-S045 restore/permissions/owner-reauthentication remains a separate mandatory wave-gate obligation. S037 internal pass does not imply central Lead acceptance or Owner human acceptance.

## Additional successful Actions run without an attributable selector

GitHub run metadata also contains successful run `46750550546` on the same exact
commit `30b1afed9897162bf0ada01132eb12e919313d3a`, with artifact
`15542328622` (`ventio-windows-verification-46750550546`). The Actions API
metadata does not expose the `workflow_dispatch` test-path input, and the
artifact/log payload remains inaccessible through the current blob-host egress
restriction. This run is retained as an observed success but is not attributed
to any of the six required selector paths and does not change the 6/6 mapping.
