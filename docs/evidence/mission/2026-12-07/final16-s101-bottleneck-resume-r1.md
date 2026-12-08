# D-FINAL16-016-R1 / S101 combined setup and measurement

**Status: PARTIAL**

- Start observed: 2026-12-07 22:14:36 UTC / 2026-12-08 00:14:36 Beirut.
- Publication checkpoint: 2026-12-07 22:30:05 UTC UTC; hard deadline 2026-12-07 22:29:36 UTC / 2026-12-08 00:29:36 Beirut.
- Branch final16/s101-measured-caching; expected base fda4b73319403810e7b511b1f6f8d7e781d15a8d verified. Fresh main authorization: c2c13aad3bf5dc874b21137ef4b79ce7eab1c0fb.
- Candidate source/evidence SHA before this report: a032599a4c429a24a83616ae4c69d05bf0ce0012. Report commit SHA is returned after publication and is not embedded here.
- Roster: Manager 9; A /root/r1_worker_a and B /root/r1_worker_b. Both requested gpt-6-luna/High; effective runtime and exact worker start times unavailable. Both completed; no active workers/processes remain. Manager runtime metadata unavailable.

## Setup and outcome

- Official Flutter 3.50.2 archive downloaded and checksum verified against official release metadata; installed in the task workspace. Flutter 3.50.2 stable / Dart 3.14.2 verified.
- Pub setup completed in both isolated worktrees. Seven dependency changes and analysis_options changes were restored from tracked files; local package configs remain.
- A prepared query/global-search phase instrumentation and D015 harness patch; diff-check passed. Profile-on test was interrupted at startup before assertions or samples: NOT_RUN.
- B first run failed compilation on nullable cascades. B fixed and formatted the patch; diff-check passed. The corrected rerun was interrupted at test startup after 25 seconds and emitted teardown stream-channel errors. No samples or fingerprints: corrected run NOT_RUN.
- Patches, run logs and setup details are in evidence folder s101-d016-r1/. No production code/cache, source branch, main, or registry changes. No D017 activation or stage credit.

## Exact continuation checkpoint

After separate explicit Owner redispatch, make detached worktrees at fda4b73319403810e7b511b1f6f8d7e781d15a8d and apply the published patches. Run from each worktree's packages/ventio_native_client:

```sh
PUB_CACHE=/workspace/work/s101-r1/pub-cache S101_PROFILE=on /workspace/work/s101-r1/flutter/bin/flutter test --no-pub --reporter expanded --timeout 10m test/records/s101_query_global_search_benchmark_test.dart
PUB_CACHE=/workspace/work/s101-r1/pub-cache /workspace/work/s101-r1/flutter/bin/flutter test --no-pub --reporter expanded --timeout 10m test/records/stage101_permission_memory_profile_test.dart
```

Capture profile JSON, off/on result fingerprints, overhead, timings and policy call counts. Do not resume this team or continue without a fresh Owner dispatch.