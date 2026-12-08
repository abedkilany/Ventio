# D-FINAL16-017-R2 review remediation report

Status: **PARTIAL**. The six findings are dispositioned below; the cache source fix and measured query comparison are published, but the dedicated permission/RSS paired profile and several D015 compile-repair obligations are not proven by the R2 run. This is not a stage acceptance or merge request.

## Authorization and execution

- Owner authorization: D-FINAL16-017-R2, commit `9f10689fb7d3af8e09bc2db839551ca17ca9dfdd`.
- Fresh-main instructions read: `AGENTS.md`, `docs/management/mission/MISSION.md`, and only D-FINAL16-017-R2 in `LEAD_DIRECTIVES.md`.
- Work resumed on the existing `final16/s101-measured-caching` branch, based on `95b6033bf6993d2dd9d3a302d2a2a912fd9c6348`. No merge, rebase, main write, dashboard, registry, CI, or comprehensive test run was performed.
- Manager began 2026-12-08 15:20:56 UTC (17:20:56 Beirut); hard deadline 15:50:56 UTC (18:50:56 Beirut). Two actual workers were used: `worker_a` for production transaction binding/source review and prior D015 evidence mapping; `worker_b` for test/evidence work. Both were stopped before final publication; the report commit is the stop-boundary record.
- Reused Flutter 3.50.2 / Dart 3.14.2 at `/workspace/work/s101-r1/flutter/bin/flutter`, with existing package cache. No automatic extension.

## Published source

The production fix is commit `ce087394ea11539daf7f1f2eee0a043da8096559`, tree `a8797ddace14d5a67f501f1cdba2b15e6a2b23d9`. It binds the transaction metadata cache to the exact live SQLite `Transaction` that created it. Cache hits are served only when the executor is identical to that transaction and the cache is live; a different executor uses uncached permission reads. Disposal clears the transaction reference. Source review found the authorized read path uses one read transaction for permission and record reads, checks session identity before returning, has no write path, and caches metadata only (not records, decisions, or shares).

The measurement runner's checkout reported commit `8ef1873e4ed3dee5b8f179a21f5c7178f274f988`, tree `0776607f4d4372e491b7988a57f8340092ba1a07`, and `dirty=true`. The runner separately recorded the intended source commit/tree above and hashes for source/test inputs. The worktree was dirty, so the exact runtime checkout cannot be represented as an immutable clean checkout; treat this evidence as qualified pending clean-checkout reproduction.

## Six Lead findings

| # | Finding | Disposition | Evidence / remaining work |
|---|---|---|---|
| 1 | Default cache-on and explicit-off must preserve security results. | **PARTIAL** | The 20-sample cache-off/on query benchmark passed and all owner/reader result and identity fingerprints matched. The dedicated permission profile failed in its off run before producing paired authorization-equivalence output; no R2 cache-on permission profile ran. The direct transaction-binding regression passed 3/3. |
| 2 | Concurrent revocation/session boundary and snapshot consistency. | **PARTIAL** | Production now binds entries to the creating transaction and falls back uncached on executor mismatch; the read path remains a single snapshot and session is rechecked before return. The direct cache regression covers a different executor, FIFO, oversize bypass and disposal, but no completed R2 permission run proves concurrent revocation or cache-specific mid-flight behavior. |
| 3 | D015 compile-repair inventory and obligations. | **PARTIAL** | The three repair commits were inventoried: `cc9f2fa79e8b2b73ed5cd62c11b8a97537e9738e`, `0955da77da4bf2f25e25185396df6e2332cd4ea7`, and `eb10178c84b44b01882ddfabe7bcb73ef8db4697`. A focused 11-file batch ended 34 passed / 20 failed. Failures included stale compile/setup contracts (missing `createTables`, non-const event-chain factory, missing `validateConditionGraphProfile`, namespace mismatch in the task-target fixture, native package:test resolution), plus two KPI and two schedule assertions. The report log retains exact output. Earlier D015 A/B/C logs pass only on their prior uncached snapshot; they do not verify the R2 source. |
| 4 | Paired permission and RSS memory evidence. | **PARTIAL** | The dedicated off profile failed at 02:56 with `A local role assigned to users cannot be deleted`; the paired on profile did not start. No paired RSS conclusion is claimed. Cache metadata counters from the query benchmark report 9,454 peak estimated bytes; this is not process RSS. |
| 5 | Real package activation and upgrade. | **PARTIAL** | The cache-off permission profile exercised real package reactivation/version upgrade assertions successfully before its later role-change setup failed. The paired cache-on execution did not run, so behavior under the production default remains unverified. |
| 6 | Parser's optional `Shell: ` prefix and source/runtime/test provenance. | **PARTIAL** | Parser regression JSON preserves the three R1 markers and verifies JSON decoding with and without the optional prefix. Runtime identity and source/test hashes are recorded, but the local checkout was dirty; a clean immutable checkout reproduction remains outstanding. |

## Measured query performance

The cache-off and cache-on runs used the same Linux host, Flutter/Dart versions, synthetic workspace, fixture identity, 2 warmups and 20 measured repetitions. Both test invocations passed. Result fingerprints were identical across modes and stable across samples. Median end-to-end latencies (microseconds):

| Path | Off | On | Change |
|---|---:|---:|---:|
| Owner list/search/filter/sort/page | 165,330 | 62,447 | -62.2% |
| Reader list/search/filter/sort/page | 225,359 | 104,436 | -53.7% |
| Owner global search, 6 pages | 891,437 | 369,152 | -58.6% |
| Reader global search, 6 pages | 1,413,822 | 599,114 | -57.6% |

Cache-on counters: 414 observed queries, 227,838 hits, 2,484 misses/admissions, 414 disposals, zero evictions, and 9,454 peak estimated bytes. These are end-to-end local FFI SQLite measurements, not mobile-device timings or cold process-start timings. The fixed synthetic dataset is one workspace; no customer data was used.

## Exact targeted checks and evidence

- Cache-off and cache-on query benchmark: **PASS** (20 measured samples each; exact commands, result JSON and per-call timings are under `docs/evidence/mission/2026-12-08/s101-d017-r2/`).
- Transaction-bound metadata cache regression: **PASS**, 3/3 cases (FIFO, oversized bypass/disposal, and different-executor binding); the role probe was corrected to add a replacement role with an explicit `secret` DENY while keeping the session active, but the permission profile was not rerun.
- Permission/RSS profile cache-off: **FAIL** at the assigned-role deletion probe; cache-on permission profile: **NOT RUN**.
- Targeted D015 inventory batch: **34 passed / 20 failed**; full output is `s101-d017-r2/d015-targeted-tests.log`.
- Parser regression: **PASS**; `s101-d017-r2/parser-regression.json`.
- No comprehensive test suite was run. No full build was run.
- The D015 installed report-profile test wrote to a prior-date evidence path during the focused batch; the tracked historical file was immediately restored byte-for-byte. Its marker output remains in the R2 targeted-test log.

## Final disposition

R2 remains **PARTIAL**. The transaction-bound cache fix and paired query performance improvement are published and reproducible from the recorded test inputs with the dirty-checkout caveat. Findings 1, 2, 3, 4, 5 and 6 remain partial for the gaps stated above. Do not award S101 acceptance, merge to `main`, or update registry/dashboard from this report. The remaining independent work is a clean-checkout paired authorization/RSS run with a valid role-change fixture, cache-specific revocation/session regression, package activation/upgrade execution, and targeted repairs or precise closure of the D015 fixture/test failures.
