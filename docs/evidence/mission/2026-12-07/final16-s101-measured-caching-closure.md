# D-FINAL16-014 — S101 measured caching closure

**Disposition: PARTIAL — no production cache integrated; no S101 delivery credit claimed.** The bounded baseline and control measurements are published for Lead review. They do not show a measured benefit that justifies caching, and the control run is not an optimized after-result. A cache that skips canonical authorization or current-row reads would violate the required security boundary. A cache after those checks would still need to fingerprint the full current authorized input, which was not shown to be faster or memory-safe here.

## Mission and candidate

- Owner dispatch: 2026-12-07. First exact execution timestamp recorded: **2026-12-07T19:08:46Z (21:08:46 Beirut)**. The 90-minute deadline was **2026-12-07T20:38:46Z (22:38:46 Beirut)**. Work and publication finished before that deadline.
- Scope: S101 only. No main merge, registry/achievement update, progress-board change, telemetry edit, workflow/Actions run, broad suite, analyzer, formatter, unrelated build, release, or customer data.
- Pinned baseline: `ec329246be80292d2c1949a76bf77e3c128878b3`, tree `d33891338ce596bd8ac5d5f36b6a7b40e7e70075`.
- Fresh mission branch base: `7e9659ea95828c8bcdc23cb35c1e5c9a1a4fbd29`, tree `fe43f520d9626944fe68c61b6178eb33929aa386`. It is the Lead preparation commit whose parent is the pinned baseline.
- Integrated measurement/evidence commit before this closure: `93274106` (worker A's source commit `0614166e1adbb7f92819c6d3d83ad1dc938627dc`, cherry-picked without modification). The post-review candidate adds only benchmark/evidence files and this report; its production library code is unchanged from baseline.
- Branch: `final16/s101-measured-caching`.

## Measurement method

The benchmark calls `AggregateQueryExecutor` directly in `ventio_core`, the pure core engine used by the S083 local aggregation service. It does not measure SQLite reads, metadata resolution, the UI, or production permission ports, so the result is explicitly limited to the engine stage. Workloads use deterministic synthetic data only: 900 or 999 authorized invoice rows, 90 dimension rows, one bounded one-to-one join, an equality filter, region grouping, and count/sum/average measures. Setup is outside each timed engine call.

Environment: Dart SDK 3.14.2 stable; Linux x86_64; AMD EPYC 9V74; 5 exposed vCPUs; 16 GiB cgroup memory limit. Each baseline and control workload used three independent Dart processes. Each process recorded one cold call, 20 warm-ups, and 100 measured warm repetitions. The harness verifies output signatures on every call and across baseline/control runs. Cold calls include JIT compilation and are not steady-state timings.

Reproduce from `packages/ventio_core` with the same SDK and source revision:

```sh
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=900 --warmups=20 --repetitions=100
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=999 --warmups=20 --repetitions=100
```

## Results

The `7e9659ea` run is a **no-cache control**: the production code is identical to `ec329246`. It is not an optimized candidate. The paired measurements show a higher pooled median in the control; the distributions overlap, and the run-to-run spread and tails are broad. The cause of the shift is indeterminate because the executable product code is unchanged and the shared host is variable. No speedup is demonstrated.

| Workload / revision | Cold call, 3 processes (µs) | Warm-up median by process (µs) | 300 measured warm calls: median / p90 / min–max (µs) |
|---|---:|---:|---:|
| 900 rows — baseline `ec329246` | 19074 / 20253 / 20176 | 3310.5 / 3855 / 3542.5 | 853 / 1618 / 732–14918 |
| 900 rows — no-cache control `7e9659ea` | 24200 / 24254 / 29525 | 3430.5 / 3430 / 3375 | 932 / 1813 / 740–11054 |
| 999 rows — baseline `ec329246` | 19887 / 20075 / 24841 | 3397 / 3642.5 / 4271 | 893 / 1366 / 822–7221 |
| 999 rows — no-cache control `7e9659ea` | 20211 / 24567 / 19959 | 3396 / 3655 / 3536 | 1008.5 / 1808 / 822–17363 |

The no-cache pooled median shifted up 79 µs (+9.3%) for 900 rows and 115.5 µs (+12.9%) for 999 rows. The pooled p90 shifted up 12.1% and 32.4%, respectively. These observations do not show an optimization or establish a product regression; the source code was identical, and attribution of the shifts is indeterminate. The timing tails overlap and vary substantially between processes.

Manager's independent max-local-row probe on baseline `ec329246` used 999 rows, 8 warm-ups, and 30 repetitions in one process: median 1404 µs, p90 7074 µs, range 891–7676 µs. This exploratory protocol differs from the standardized comparison and is preserved separately; it is not combined with the three-process results.

Memory impact is unavailable from these runs. `ProcessInfo.currentRss` is process-wide and GC-sensitive; measured deltas range from negative tens of megabytes to positive tens of megabytes and are not per-call allocation or peak memory. There is no cache memory, storage, hit, or miss result because no cache was added.

Raw measurements and the benchmark harness are in [`s101-benchmark/`](s101-benchmark/). The v2 raw JSON files preserve each cold call, all warm-up timings, all measured samples, RSS snapshots, workload details, and output signatures. A preliminary v1 series is retained in the same directory and is not the primary comparison. The manager's independent 999-row probe is preserved as `manager-probe-999-baseline.json`; its output signature matches the standardized 999-row baseline.

## Security and correctness disposition

The existing production path resolves trusted metadata, checks current field permissions, queries currently authorized rows, and runs aggregation inside the store-owned SQLite snapshot. The store pins the authenticated session and rechecks it during the snapshot. The aggregation input includes only authorized projected fields. Review found no workspace-wide data/authorization/schema generation usable for result-cache invalidation; per-record revisions alone miss inserts, deletes, policy changes, and some schema/package changes.

No production code changed, so no new cache can bypass those paths, serve a stale result, or share data across identities. The measured control has no cache hit or miss path. The benchmark's output signatures were identical across repetitions and matched between the baseline and control for both workloads. These checks cover benchmark result stability only; they are not S101 cache-correctness regression tests.

No S101 cache regression test source was added or run because there is no production cache implementation to exercise. Cache/uncached equivalence, edit/delete invalidation, role/permission revocation, package/schema upgrade, restart/session change, bounded eviction, cross-user/scope isolation, protected-field safety, and concurrent invalidation remain NOT RUN. No full test suite or unrelated validation was run.

## Changes, roster, and handoffs

- Production `lib/` changes: 0. New S101 correctness test files: 0. Benchmark harness: 1. Evidence/report files: benchmark README, raw JSON, summaries, and this closure. No code path, permission rule, registry row, dashboard, telemetry, achievement, or `main` content was changed.
- Manager (`/root`): personally inspected aggregation and authorization boundaries, installed the local Dart SDK for the permitted benchmark, ran the independent 999-row profile, reviewed worker evidence, and integrated the report/harness on the mission branch. Exact first execution timestamp is above. Effective model/runtime identity and per-agent active-vs-wait duration are not exposed by the collaboration runtime; those values are not inferred.
- Worker A (`/root/perf_baseline`): baseline and no-cache control harness, repeated measurements, raw outputs, and evidence README; stopped at **2026-12-07T19:18:44Z**. Exact assignment-start timestamp was not exposed.
- Worker B (`/root/review_order`): read-only order, cache-key/freshness, and benchmark/report review; final review stop **2026-12-07T19:21:00Z**. Exact initial assignment-start timestamp was not exposed.
- Worker C (`/root/security_scope`): read-only authorization/invalidation review and terminal security review; final review stop **2026-12-07T19:20:49Z**. Exact initial assignment-start timestamp was not exposed.
- The collaboration interface does not expose per-agent task-start timestamps or active/wait durations. Those fields are reported as unavailable rather than estimated. All three worker tasks are stopped at closure.

The candidate remains **PARTIAL** for independent engineering review. S101 performance evidence alone does not qualify the stage as delivered. No acceptance or registry count changed; Lead retains review, merge, and delivery-credit authority. An optimized after-result does not exist, so the before/after optimization criterion remains unmet.
