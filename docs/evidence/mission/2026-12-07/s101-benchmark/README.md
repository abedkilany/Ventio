# S101 baseline benchmark evidence

This benchmark measures the existing pure Dart `AggregateQueryExecutor` in `ventio_core`, the core engine called by the S083 local aggregation path. It is a deterministic synthetic aggregation workload, not an end-to-end SQLite or UI measurement. It does not include store query, metadata resolution or permission-port latency. It does exercise executor row authorization, a bounded equijoin, equality filtering, grouping, and count/sum/average measures.

## Pinned baseline and environment

- Baseline source: `ec329246be80292d2c1949a76bf77e3c128878b3`
- Baseline tree: `d33891338ce596bd8ac5d5f36b6a7b40e7e70075`
- Runtime: Dart SDK 3.14.2 stable, Linux x86_64
- CPU: AMD EPYC 9V74, 5 exposed vCPUs; memory cgroup limit 16 GiB
- No customer data, secrets, persisted cache, or external services are used.
- The benchmark imports the three core source files directly to avoid unrelated compile errors in the package's umbrella export at this baseline.

## Reproduction

Run from `packages/ventio_core` in the immutable baseline checkout and repeat the same command on the candidate checkout:

```sh
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=900 --warmups=20 --repetitions=100
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=999 --warmups=20 --repetitions=100
```

The workload contains 900 or 999 invoice rows and 90 dimension rows, with all rows authorized in the synthetic access scope, maximum join fan-out one, `state == posted`, region grouping, and count/sum/average measures. Setup occurs outside timed calls. The harness records one first-call cold latency, each warm-up latency, then the measured warm repetition distribution. Every trial's result signature is checked for equality. Run the commands in three separate Dart processes to capture process-to-process variation. Do not compare a different Dart SDK, workload, source revision or runtime mode as if it were the same measurement.

## Baseline observations

Raw JSON is preserved in `baseline-900-run1.json` through `baseline-900-run3.json`, `baseline-999-run1.json` through `baseline-999-run3.json`; combined calculations are in `baseline-summary.json`.

| Input rows | Run medians (µs) | Run p90s (µs) | Combined median (µs) | Combined p90 (µs) | Observed min–max (µs) |
|---:|---:|---:|---:|---:|---:|
| 900 + 90 dimension | 944 / 877 / 950 | 3402 / 2416 / 3361 | 920 | 3307 | 746–13259 |
| 999 + 90 dimension | 960 / 942 / 950 | 2448 / 1334 / 1634 | 949.5 | 1652 | 815–7453 |

The measured median per call is about 0.9–1.0 ms, but the tails vary widely across trials. The largest 900-row sample is 13.3 ms; the largest 999-row sample is 7.5 ms. These measurements alone do not establish a cache benefit; the workload is synthetic and the shared host is noisy. `ProcessInfo.currentRss` deltas ranged from −54.4 MB to +3.7 MB at 900 rows and −35.1 MB to +2.1 MB at 999 rows. RSS is process-wide and GC-sensitive, sampled around the full trial set; it is not per-call allocation or peak memory. Treat memory impact as unavailable from this measurement.

The harness reports no cache hit/miss counts because the baseline executor has no cache. Those fields require a candidate path with an actual measured cache and correctness-preserving live authorization checks.

## Cold/warm repeat comparison (v2 harness)

The v2 harness separates one first call (`coldElapsedMicroseconds`), every warm-up (`warmupElapsedMicroseconds`) and the measured warm repetitions. Its exact source is the committed harness below; all v2 outputs are independently retained. The candidate is `7e9659ea95828c8bcdc23cb35c1e5c9a1a4fbd29`, a post-review/no-optimization control, **not an optimized after result**. It has no cache hits. Both revisions were run with the exact same commands and runtime.

```sh
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=900 --warmups=20 --repetitions=100
/workspace/work/s101/dart-sdk/bin/dart run bin/s101_aggregation_benchmark.dart --rows=999 --warmups=20 --repetitions=100
```

| Revision / workload | Cold call, 3 process values (µs) | Warm-up median / p90 by process (µs) | 300 measured warm calls: median / p90 / min–max (µs) |
|---|---|---|---|
| Baseline ec329, 900 rows | 19074 / 20253 / 20176 | medians 3310.5 / 3855 / 3542.5; p90 5172 / 5207 / 7474 | 853 / 1618 / 732–14918 |
| No-cache control 7e965, 900 rows | 24200 / 24254 / 29525 | medians 3430.5 / 3430 / 3375; p90 6143 / 6639 / 6275 | 932 / 1813 / 740–11054 |
| Baseline ec329, 999 rows | 19887 / 20075 / 24841 | medians 3397 / 3642.5 / 4271; p90 4699 / 6369 / 6260 | 893 / 1366 / 822–7221 |
| No-cache control 7e965, 999 rows | 20211 / 24567 / 19959 | medians 3396 / 3655 / 3536; p90 4913 / 6803 / 5894 | 1008.5 / 1808 / 822–17363 |

Output signatures matched across all three processes for each source/workload, and matched between source revisions for the same workload. The cold call includes Dart JIT compilation and is not representative of steady-state latency. Warm-up calls also remain much slower than measured repetitions, showing tiered compilation/host variation. The no-cache medians are within the observed broad run-to-run variation; these data do not show an optimization. RSS deltas remain GC- and process-sensitive, not a per-call memory estimate. The exact raw JSON and summary are `baseline-ec329-*-v2-run*.json`, `candidate-no-cache-7e965-*-v2-run*.json`, and `comparison-no-cache-summary-v2.json`.
