# Linux full Flutter run — failure classification (2026-11-30)

Command: from `packages/ventio_native_client`, `flutter test --no-pub --reporter expanded`.

Result: exit 1; 513 passed, 8 failed, 3 skipped. Raw transcript: `linux-flutter-full-regression.log`.

| Failure | Classification | Follow-up / status |
|---|---|---|
| Offline record saves enqueue a durable Host command | Test navigation/scroll fixture | Added `ensureVisible` after scroll. Focused test passes with the original durable queue and record assertions intact. |
| Phone-sized Extension Builder flow | Actual responsive layout defect | `ExtensionDetailsPage` used rigid heading rows in narrow cards. Converted those headings to wrapping layouts. Focused 360×800 full builder flow passes, including field creation. |
| Standalone Builder local record delete | Unresolved local operation blocker | The record remains after the delete confirmation in the no-network UI flow. Multiple targeted attempts did not isolate whether this is a production callback/database defect or an async attachment-service test harness issue. Stop further speculative attempts; do not claim this flow passes. |
| Abrupt child-process exit queue recovery | Environment/tool invocation | The child test invoked `dart` by PATH name, absent from the default shell PATH. Re-running with the pinned Dart SDK prepended to PATH passes. Production code unchanged. |
| W2-S023 additive v12 migration projection | Obsolete test projection | The migration now adds `custom_fields_json`; the prior assertion selected all columns and compared against a v12 projection. Updated the test to compare the legacy projection and separately assert the new column defaults to `[]`. Focused test passes. |
| Rotated Host device credential UI | Host UI test fixture / out of current product scope | The test called `scrollUntilVisible` without selecting one of multiple Scrollables. Added the page scrollable explicitly. Focused test passes. No Host implementation changed. |
| Standalone attachment cleanup retry UI | UI test viewport fixture | Added `ensureVisible` before tapping the offscreen retry button. Focused test passes. |
| Cold local owner setup | Async test fixture | Awaited workspace loading through the local service before asserting the first-run page. Focused test passes. |

Three skips are explicit: Windows exclusive file locking (Windows only), real Windows Host process integration runner, and the opt-in disposable PostgreSQL integration database. Linux results do not substitute for either Windows check.

The earlier historical Windows run recorded 27 failures. Their test-by-test reconciliation follows; Linux passes establish later platform-independent test outcomes only. The Windows gate/build remain mandatory.

## Reconciliation of the 27 historical failures

The list below is from `docs/evidence/stage001/2026-11-29/run-20261129T212755980Z/summary.json`. Each is checked against the later Linux full-suite outcome (513/8/3) or a named focused follow-up. “Current pass” means the test passed in that Linux environment; it does not claim Windows acceptance.

| Historical assertion | Classification against current evidence |
|---|---|
| Builder exports, reviews and installs a declarative package locally | Current pass in the later full Studio run. |
| Package review shows actionable missing dependency without network | Current pass in later focused Studio/S023 run. |
| Package review shows platform requirement and blocks incompatible install | Current pass in later focused Studio/S023 run. |
| Fresh local store creates the combined v22 schema | Current pass in later full Flutter run. |
| Upgrades v16 to v22 without losing local data | Current pass in later full Flutter run. |
| Upgrades independent S010 v17 to v22 without losing local data | Current pass in later full Flutter run. |
| Upgrades independent S014 v17 to v22 without losing local data | Current pass in later full Flutter run. |
| Upgrades S010-only v18 to v22 without losing local data | Current pass in later full Flutter run. |
| Upgrades v20 to v22 without losing local data | Current pass in later full Flutter run. |
| Version-four record data survives the conflict snapshot migration | Current pass in later full Flutter run. |
| Version sixteen database upgrade creates relationship storage | Current pass in later full Flutter run. |
| Version seventeen links migrate with source DocType identity | Current pass in later full Flutter run. |
| Custom fields persist in an owner-bound overlay without rewriting base metadata | Current pass in later full Flutter run. |
| Builder adds and reorders optional custom fields used by generated records | Current pass in later full Studio run. |
| Version-fifteen local stores gain the empty custom-field overlay column | Current pass in later full Flutter run. |
| Dynamic records read from Host and stay branch scoped | Current pass in later full Studio run; historical Host behavior preserved. |
| Offline record saves enqueue a durable Host command | Earlier test navigation fixture failed; corrected `ensureVisible` fixture passes focused with durable command assertions retained. |
| Full builder setup flow fits a phone-sized viewport | Actual narrow-layout defect; corrected and 360×800 full flow passes focused. |
| Canonical release digest is stable and release rows are immutable | Current pass in later full Flutter run. |
| Standalone Extension Builder creates and runs local data with networking disabled | **Unresolved local failure:** local record delete still leaves the persisted row. |
| Local connection applies durable SQLite configuration and foreign keys | Current pass in later full Flutter run. |
| W2-S023 additive v12 upgrade preserves metadata and projected tampering fails closed | Old projection assertion included the newly added column; fixture corrected to compare legacy projection and assert new default separately; focused pass. |
| Version 13 migration preserves existing Host profile | Current pass in later full Flutter run. |
| Cold app creates a local owner without Host or network | Async test setup failed to await local workspace load; fixture corrected and focused pass. |
| v14 migration preserves Host-pending data and never opens its queue | Current pass in later full Flutter run. |
| SQLite transaction rolls back record and schema changes on failure | Current pass in later full Flutter run. |
| Standalone workspace retries attachment cleanup after startup | Offscreen retry control fixture corrected with `ensureVisible`; focused pass. |

Thus 26/27 historical assertions now have a later pass or a focused fixture/source correction; the standalone local deletion assertion remains unresolved. The separate eight-failure Linux full-run list is classified above: six were later reconciled by focused test/environment corrections, one responsive defect was fixed, and the same standalone deletion scenario remains. No Windows-specific verification is inferred from these results.
