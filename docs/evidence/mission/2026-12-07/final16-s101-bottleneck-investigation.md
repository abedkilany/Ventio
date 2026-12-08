# D-FINAL16-016 / S101 bottleneck investigation

**Status: PARTIAL**

- Mission branch: `final16/s101-measured-caching`
- Start: 2026-12-07 21:26:17 UTC / 23:26:17 Beirut
- Deadline: 2026-12-07 22:11:17 UTC / 2026-12-08 00:11:17 Beirut
- Authorized fresh `main`: `fbe8d66635c9933092f7e297d5d57ea81d170c41`
- Branch head at start and reviewed source: `cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7`; tree `bc4c6486eb635bf5948ef433045cdb8adab11838`. The branch matched the preserved D015 closure. No earlier work was overwritten or rebased.
- D015 timing evidence source snapshot: `eb10178c84b44b01882ddfabe7bcb73ef8db4697`, tree `7e3fc0e0377abfb18a643345c7f85e7fec19493c` (a prior branch snapshot; no D016 rerun).
- Candidate source/evidence SHA immediately before this report: `9c5f52d48cffb1bf15002350fbc8396102a4aa4f`; report commit is returned after publication and is not embedded here.

## Disposition

D016 delivered source-level attribution and a reproducible profiling plan, but no new dynamic per-phase timings or SQL statement counts. The existing D015 end-to-end profiles remain valid limited evidence. Because this mission requires phase attribution and no compatible runtime could be used within the reserved window, status is **PARTIAL**. There is no D016 S101 delivery or acceptance credit. No production optimization/cache was implemented, no broad tests/build/analyzer/CI ran, and no main or registry change was made. D017 remains HOLD; this report does not activate it.

## A — authorized queries and global search

- Existing D015 evidence uses 720 synthetic rows across six pages and 20 timed samples after two warmups. Owner/read-only result fingerprints match. Existing whole-operation medians/p95: list 348.8/399.5 ms vs 584.4/741.2 ms; query with filters 368.8/423.5 ms vs 636.1/687.0 ms; six-page global search 2.033/2.328 s vs 3.457/3.903 s. These are previous end-to-end measurements, not new D016 phase timings.
- Static map: `listRecords`/`queryRecords` converge on `_queryRecords`; it performs schema/field preflight, one visible scoped candidate `rawQuery`, row JSON decode, row/share authorization, field projection, then filtering/grouping/sorting/pagination. Global search does catalog validation and calls authorized `listRecords` once per readable page (six pages in the D015 fixture), then sorts/deduplicates/caps results.
- Likely work by source inspection: per-candidate authorization/share checks and field projection; schema/field preflight; decode/project before filtering; global-search per-page query fan-out. This ranking is not dynamically measured. D015 has no per-phase timers or SQL counters.
- See [Lane A source map and instrumentation plan](https://github.com/abedkilany/Ventio/blob/final16/s101-measured-caching/docs/evidence/mission/2026-12-07/s101-d016/lane-a-attribution.md), [D015 per-call timings](https://github.com/abedkilany/Ventio/blob/cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7/docs/evidence/mission/2026-12-07/s101-e2e/a/per-call-times.json), [D015 run metadata](https://github.com/abedkilany/Ventio/blob/cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7/docs/evidence/mission/2026-12-07/s101-e2e/a/run-metadata.json), and [D015 result samples](https://github.com/abedkilany/Ventio/blob/cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7/docs/evidence/mission/2026-12-07/s101-e2e/a/results.json).

## B — authorization and policy metadata

- Static SQL-read model for a non-owner with role assignments, no schema customizations/share fallback, `F` projected DocType fields, `K` explicit field checks, `R` raw candidates, `A` row-authorized projections, and `P` populated projected top-level fields: `4 + 6F + 6K + 6R + 6AP`. This is a call-site-derived estimate, not measured SQL activity; child paths, schema overlays, and share fallback add work.
- D015 separately measured a canonical scoped row query at 80,510 µs median (p90 91,942; p95 97,158) over 45 warm calls after 8 warmups. Authorization/projection were not separately timed. Existing permission-memory profile records live revocation, session switching and out-of-scope isolation; it does not provide per-policy phase cost.
- A transaction-local metadata reuse experiment is only a future candidate. Any later work must preserve live session checks, schema/package revisions, workspace/scope identity, DENY-overrides-ALLOW, per-row policies, sharing, readable child/field masks and fail-closed behavior. No permission decisions or raw records were cached.
- See [Lane B derivation and source references](https://github.com/abedkilany/Ventio/blob/final16/s101-measured-caching/docs/evidence/mission/2026-12-07/s101-d016/lane-b-authorization.md), [D015 report query data](https://github.com/abedkilany/Ventio/blob/cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7/docs/evidence/mission/2026-12-07/s101-e2e/b/lane-b-installed-report-run1.json), and [D015 authorization profile](https://github.com/abedkilany/Ventio/blob/cefea50d89f8d4fdd76754dbd6881d6d8c5af0c7/docs/evidence/mission/2026-12-07/s101-e2e/c/profile.json).

## Manager review and environment

- Focus-reviewed the D015 compile-repair commits [`cc9f2fa7`](https://github.com/abedkilany/Ventio/commit/cc9f2fa79e8b2b73ed5cd62c11b8a97537e9738e), [`0955da77`](https://github.com/abedkilany/Ventio/commit/0955da77da4bf2f25e25185396df6e2332cd4ea7), and [`eb10178c`](https://github.com/abedkilany/Ventio/commit/eb10178c84b44b01882ddfabe7bcb73ef8db4697). These address missing imports/fields, type and nullability/syntax errors, and incorrect metadata/argument shapes. The inspected authorization/scope checks remain present; interface casts are guarded by type checks. No unresolved API/security regression was found in this bounded static review. No runtime revalidation was possible.
- Neither worker environment contained Dart/Flutter or a configured `.dart_tool/package_config.json`; standard SDK/cache paths were checked. Flutter 3.50.2 archive size is 1,520,225,096 bytes. A 10 MiB transfer sampled 1.83 MB/s, making install, dependency resolution and phase runs impractical before the final 10-minute window. No SDK was downloaded. D016 targeted runtime profiling/tests are **NOT_RUN**; prior D015 targeted results remain prior evidence only.
- Roster: Manager 9 coordinated/reviewed only; manager runtime model not exposed. Worker A `/root/worker_one` and B `/root/worker_two` were each requested as `gpt-6-luna` / High; effective worker runtime metadata was not exposed. Both completed with isolated clean worktrees and no pushes. A exact start/wall time unavailable (about five minutes initial analysis plus bounded toolchain check); B first pass was 21:27:22–21:30:04 UTC, with later check timing not exposed. Terminal roster: both completed; zero active workers.
- D016 diff: production source 0 files/lines; tests/benchmarks 0 files/lines; evidence/report 3 documentation files (+43 +36 +41 lines). No branch source or harness was modified. Registry remains r45 / 98 of 99 delivered / 55 of 99 accepted.
- Test inventory: the targeted D015 A command (`flutter test --no-pub --reporter expanded --timeout 10m test/records/s101_query_global_search_benchmark_test.dart`, from `packages/ventio_native_client`) was **NOT_RUN** in D016 because Flutter was absent; B's new phase harness was not authored/run (**NOT_RUN**). Prior D015 targeted A/B/C logs report PASS and were not rerun here.

## Recommended next decision (not activated)

If separately authorized, first install the pinned D015 Flutter 3.50.2/Dart 3.14.2 environment, then instrument the same D015 fixtures in a disposable worktree. Compare profiling off/on with identical role result fingerprints; time preflight, SQL, decode, row/share checks, projection, filtering, sort and global-search fan-out, and count calls through the executor (not transaction callbacks). Only consider a bounded transaction-local metadata experiment after measured attribution; rerun targeted revocation, scope, field/child projection and session-switch equivalence checks. No D017 work was started.
