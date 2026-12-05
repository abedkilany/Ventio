# VIMS — Ventio Integrated Metrics System, policy v1

## Governance
VITO executes and verifies tests. VIMS measures evidence and Git trees. Dashboard displays the result. No metric changes stage acceptance, authorizes a test, starts a worker, or substitutes for owner approval.
All code metrics are computed from immutable Git revisions, not from worker estimates or working-directory files. Baseline: ff05f26016d56b379de7cc1f6c048ce4f78a8a9e, after Wave01 closure and VITO integration; 55/99 accepted Local stages. S000 and the 23 deferred capabilities are excluded from the denominator.

## Source measurement
- Count tracked regular source blobs, partition into product, tests, engineering tools, documentation and manifests. Report both physical lines and estimated nonblank/non-comment-only code lines for source; the latter is a text heuristic, not compiler/AST LOC. Inline comments and strings can affect estimates.
- Exclude generated files matching the documented patterns in vims.classify, vendor/build/dependency caches, evidence, proof, fixtures, generated Progress.html and progress-data.json, and the VITO timing archive from classified code metrics. All regular tracked files and bytes except the two dashboard snapshot files are also separately recorded, including evidence/assets. This is Git blob size, not installed size or Git history size.
- Classify by explicit path and extension; tests in test/tests/integration_test and engineering test scripts are counted independently from product. Non-code configs and binary assets are not counted as source lines.
- Direct dependency declarations from current Dart and .NET project manifests include repeated declarations, dev dependencies and SDK/path references; they do not equal resolved external packages. Unknown parsers or unreadable blobs are disclosed. Count manifest files, not deployment units.
- Per-language counts combine product/test/tools, with category totals separate. Large product file threshold: 500 physical lines; size is a signal, not a quality verdict.
- Compare baseline and current tree with Git numstat, without rename inference. Additions/deletions are physical diff lines, not net functional LOC. A rename is an add/delete. Record current and baseline revision; snapshot only when repository content changes, and preserve progress checkpoints when accepted or delivered stage identities or wave changes. This is observation at synchronization, not necessarily the precise commit that delivered each stage.
- Keep coverage, complexity, duplication, analyzer errors/warnings, technical debt, large functions, resolved dependency counts, commit counts and elapsed-time savings unknown until measured by validated dedicated evidence. Do not launch product tests for metrics.

## Test and delivery accounting
- Stage status is authoritative from progress evidence; delivered and centrally accepted are separate. Do not infer acceptance from a test, LOC or commit.
- Test identity is package + normalized path + full case name; repeated attempts must retain run ID, revision, attempt and outcome. Count unique cases once within a declared evidence scope, attempts separately. Never treat skipped, cancelled, missing or not-run as passing; distinguish historical failures from unresolved failures. Cross-run evidence cannot be labeled single-run PASS.
- Preserve unknown as null, not zero. Partial test inventory must expose known subtotal and completeness. VIMS v1 reads published standalone evidence and wave inventory with source refs, not a reconstructed lifetime test count. Full per-run VITO case/attempt ledger and cross-run impact reconciliation are future integration work; the timing archive is not that ledger.
- Distinguish test job wall time, cumulative case time and runner minutes. Never claim savings without a comparable scope/toolchain and measured baseline. Record start/end and timestamp provenance; no duration from missing timestamps.
- Worker/task accounting: stable slots W1–W3, manager distinct, unique task + attempt, assigned/delivered/reviewed/integrated states, actual observed phase durations, and interruption intervals. Do not infer active work from elapsed waiting or a stale heartbeat. Continue to use current authoritative mission telemetry; old worker records remain historical.
- Wave comparison must retain scope, revision, stage identities, timestamps and completeness; historic Wave01 missing metrics remain unknown rather than retroactively invented.

## Operation and verification
Dashboard data sync reads the pinned baseline and main Git tree, runs only small synthetic metrics checks and updates the existing progress JSON. It preserves accepted stages and adds a vims envelope. Branch manual validation creates a read-only artifact with measured progress-data.json and rendered HTML, without publishing to main. Main publication uses existing guarded synchronization, without force push. Rebuild an offline dashboard with the current template after merge; the old static HTML does not acquire new sections by data refresh alone.

Before integration: validate synthetic tests, real Git snapshot, dashboard rendering, and baseline 55/99 from the existing progress ledger. Review actual metrics and exclusions. The first measured snapshot is not available until validation runs. No Wave02 launch.
