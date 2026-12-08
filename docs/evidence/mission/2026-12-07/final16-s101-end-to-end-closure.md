# D-FINAL16-015 / S101 end-to-end closure

**Status:** PARTIAL

**Mission branch:** `final16/s101-measured-caching`

**Measurement baseline:** `259c6d17c95e01a74ff1e9ff011628edd5c4f0c5`

**Current `main` observed:** `6dc760858e957d9e5a9ff960613781ee23282cfe`

## Scope and outcome

S101 measurements covered installed SQLite record queries, six-page global search, installed report execution, live row/field authorization, share revocation, session switching, and process memory. The targeted profiles passed against the same production source snapshot (`eb10178c84b44b01882ddfabe7bcb73ef8db4697`, tree `7e3fc0e0377abfb18a643345c7f85e7fec19493c`). No performance cache was added.

D015 permits `COMPLETE_CANDIDATE` only after an actually measured and justified production cache plus its safety evidence. The measured report plan build is 79 µs median against a 144.3 ms report run, so a plan cache has no meaningful measured payoff. Skipping live installed-package integrity checks to avoid the 2.56 ms standalone metadata read would be unsafe. A's slower role-authorized searches point to repeated row-level work, but the end-to-end timing does not isolate its phases, and no cache-on comparison was measured. The safe scope decision is therefore to leave authorization, row projection, and package integrity checks live and request a separate, narrowly scoped decision before attempting transaction-snapshot authorization batching or other query-path optimization.

## A — installed SQLite query and global search

The harness used three installed synthetic packages, two searchable DocTypes per package, 120 rows per DocType (720 rows total), and ten `needle` matches per page. The workload used one synthetic organization/company/branch. It measured 20 samples after two warmups per operation and role. Direct queries returned six rows at offset 4; global search returned its 50-result cap. Owner and read-only role fingerprints matched across every sample.

| Operation | Owner median / p95 | Read-only role median / p95 |
|---|---:|---:|
| `listRecords`: search, filter, sort, page | 348.8 / 399.5 ms | 584.4 / 741.2 ms |
| `queryRecords`: search only | 351.2 / 376.7 ms | 638.2 / 759.4 ms |
| `queryRecords`: search, filter, sort, page | 368.8 / 423.5 ms | 636.1 / 687.0 ms |
| Global search across six pages | 2.033 / 2.328 s | 3.457 / 3.903 s |

The exact distributions and per-call samples are in [A results](s101-e2e/a/results.json) and [A per-call timings](s101-e2e/a/per-call-times.json). [A run metadata](s101-e2e/a/run-metadata.json) records the source tree, Flutter/Dart toolchain hashes, workload, commands, and result signatures. The passing targeted test log is [A test.log](s101-e2e/a/test.log).

## B — installed report path

The workload used three installed packages, 20 report definitions per package, and 60 synthetic rows per package. It performed eight warmups and 45 measured requests. Result signatures stayed stable for each package/report pair.

| Component | Median / p95 |
|---|---:|
| Installed metadata read | 2.560 / 3.046 ms |
| `ReportDefinition.buildAggregatePlan` | 79 / 110 µs |
| Canonical scoped SQLite query | 80.510 / 97.158 ms |
| `LocalSampleReportService.run` | 144.312 / 168.300 ms |

Process-wide RSS increased from 214,544,384 to 232,308,736 bytes (+17,764,352) over setup and the run. It includes the test runner and SQLite/native allocations; it is not per-call allocation data. The complete raw measurements, workload, hashes, and environment are in [B run data](s101-e2e/b/lane-b-installed-report-run1.json); the passing targeted log is [B test log](s101-e2e/b/test-run1.log).

## C — authorization and memory

The synthetic fixture contained 120 in-scope rows and one row in another branch. The profile reader initially saw 90 rows under an ALLOW-true role and a DENY-restricted role. It took 12 warmups and 60 timed canonical `listRecords` reads; row signatures were stable.

| Measure | Result |
|---|---:|
| Query median / p90 / p95 | 1.269 / 1.388 / 1.486 s |
| Process RSS before / after | 230,486,016 / 245,940,224 bytes |
| RSS delta | +15,454,208 bytes |
| Maximum sampled RSS | 245,940,224 bytes |
| `/proc` VmHWM | 323,756,032 bytes |
| Shared-reader query | 282,112 µs |

The targeted test also verified field projection, a live field-policy change without replacing the member session, DENY-overrides-ALLOW, cross-branch isolation, session switching, and live share revocation. RSS/VmHWM are process-wide; VmHWM includes memory used before the timed profile. Raw latencies and every memory snapshot are in [C profile data](s101-e2e/c/profile.json), with the passing run in [C test log](s101-e2e/c/targeted-profile-run12.log).

## Compile blockers and changes

The prior core umbrella compile failures were reproduced: the print-template catalog lacked its metadata import, and `WorkflowApprovalRequest` referenced `createdAtUtc` without declaring it. Both were fixed and the targeted kernel compile then succeeded.

Compiling the actual native installed-store import graph exposed additional syntax, import, nullability, and API-shape errors that blocked S101. The narrow repairs include fixing malformed declarations and imports, adding the missing workflow timestamp field, correcting named-argument and bounds handling, using explicit interface checks/casts, and comparing the active DocType's canonical raw JSON with the installed package JSON. The condition-action update now binds to the already-authorized event record ID and preserves the existing expression, alias, scope, revision, and permission checks. These changes were required for the real S101 paths to compile; they do not add any cached records or authorization results.

The failed reproductions and successful compile evidence are in [manager compile evidence](s101-e2e/manager/). Targeted A, B, and C tests compiled and passed against the production source snapshot above. No broad test suite, analyzer, build/release, GitHub Actions, or unrelated test was run.

## Environment and limits

- Linux x86_64, kernel `6.18.64`, five logical processors, AMD EPYC 9V74; cgroup memory limit 16 GiB.
- Flutter `3.50.2` / Dart `3.14.2`; profiles used the local FFI SQLite executor.
- All data was synthetic. A is one workspace and six pages; B uses three packages and 60 rows each; C uses one workspace and an explicit second branch.
- Timings are end-to-end for the measured service operation; A does not split database, authorization, projection, filtering, or sorting phases. The first call is not a process/OS cold start. These FFI results are not native mobile-device measurements.
- `flutter pub get --enforce-lockfile` exited 65 because the selected Flutter SDK requested seven transitive dependency changes. Plain targeted `flutter pub get` succeeded for setup; tracked `pubspec.lock` and analysis configuration were restored, and no dependency-file change is included.
- Three replacement workers handled A/B/C because the prior workers were not active in this task session; that replacement was disclosed during execution. Only S101 harnesses, source compile repairs, and evidence are in scope.

## Scope decision requested

Record this mission as **PARTIAL**, with no production cache and no stage credit. A separate owner decision is needed before a follow-up measures attribution inside the authorized query path and considers transaction-snapshot policy metadata reuse. Any such work must retain per-row policy evaluation, current field projection, share/scope checks, and session revalidation, then compare cache-off/on with identical result fingerprints and targeted revocation/session/schema regressions.

The work remains on `final16/s101-measured-caching`. It is not merged with `main`; progress/dashboard and achievement records were not modified.
