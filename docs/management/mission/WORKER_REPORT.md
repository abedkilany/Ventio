# S013-CALCULATIONS — Worker report

## Current status

2026-12-01T18:41:26+02:00 — Coordinator startup and contract freeze complete. Candidate implementation SHA is `cd80ea7e6852bfbbc918193c75eb19539764a61` on `worker/s013-calculations`, based on exact mission baseline `c247609dd029d188373ef69017de0ec9bf2dbcfb`. No candidate source implementation has landed yet. Current main observed at `654677f`; assignment baseline is its ancestor.

## Directive acknowledgements

| Directive | Observed report SHA | Time | Disposition | Effect |
|---|---|---|---|---|
| D-001 | bcb7f92 | 2026-12-01T18:38:09+02:00 | ACKNOWLEDGED | Original S013 scope, exact baseline and verification HOLD remain binding. |
| D-002 | bcb7f92 | 2026-12-01T18:38:09+02:00 | APPLIED | Coordinator plus two developers; isolated branches/worktrees; contract first and one writer per path. |
| D-003 | bcb7f92 | 2026-12-01T18:38:09+02:00 | APPLIED | Both developers explicitly spawned with Luna/high and non-full-history `none`; effective runtime metadata UNVERIFIED. |
| D-004 | bcb7f92 | 2026-12-01T18:38:09+02:00 | ACKNOWLEDGED | Owner prompt requests coordinator Luna/high. UI selection and effective runtime values are not exposed; UNVERIFIED; no contrary evidence observed. |

## Work and evidence

- Read latest main `AGENTS.md`, `docs/management/VADS_PROTOCOL.md`, and `docs/management/WORKER_REPORTING_PROTOCOL.md` from `origin/main` at `654677f`.
- Read S013 mission, decision log, and D-001 through D-004 from `origin/reports/s013-calculations` at `bcb7f92`, then published startup report to remote report branch.
- Confirmed assignment baseline c247609 is an ancestor of current main 654677f. Implementation worktrees are based on c247609 as assigned.
- Coordinator froze expression contract in `docs/coordination/S013_CALCULATIONS_CONTRACT.md` at `cd80ea7`. It defines additive v1 typed expression JSON, legacy JSON preservation, exact rational evaluation, mandatory target rounding, static type and dependency checks, bounded work, failure/atomicity behavior, S013 acceptance IDs and file ownership.
- Developer A `/root/developer_core` completed read-only Core inventory and proposed the contract, then received U1-A assignment on `worker/s013-core`.
- Developer B `/root/developer_native` completed read-only Native/package/Host compatibility mapping, including a migration persistence gap, then received U1-B-MIG on disjoint files only. Core-dependent Native work began only after reviewed Core API/Host-guard checkpoints were integrated into its branch.
- Worktrees: coordinator `/workspace/Ventio-worktrees/coordinator`; Core `/workspace/Ventio-worktrees/core`; Native `/workspace/Ventio-worktrees/native`; report checkout `/workspace/Ventio-worktrees/report`.

## Tests and verification

Test inventory and required future assertions are recorded in the frozen contract and agents' source maps. Tests may be written with implementation; all are NOT_RUN. No tests, analyzers, verification format checks, builds, Actions, or Release have been run or scheduled.

## Current units and next action

- U1-A: Core expression parsing, validation, dependency order, exact rational evaluator, Host fail-closed guard and expanded source tests — REVIEWED and integrated through candidate `c89eeab`.
- U1-B-MIG: persist authoritative recomputed values during schema migration and add regression source — REVIEWED and integrated at `d661b1c7d6c4bebfe2bef76205b25b75d5855350`.
- U1-B-SCHEMA: Native schema change detection and preview recomputation — REVIEWED and integrated at candidate `fac8fde`.
- U1-B-BUILDER: Native structured expression authoring/edit — IN_PROGRESS on disjoint Builder/localization/test paths.
- U0-B2: Native package/schema change detection, activation fail-closed and rollback audit — DELIVERED, read-only.
- U0-RUNTIME: Core agent read-only audit of generated form and local persistence paths — IN_PROGRESS.
- U1-B-RUNTIME: generated form and local create/update assertions — READY pending U0-RUNTIME recommendations and Builder review.
- U2-I: further static review and candidate integration — BLOCKED on Builder/runtime delivery.

At 2026-12-01T18:42:41+02:00, Developer B reported that migration validates a locally recomputed payload but persists the pre-recompute `values` map (`records/local_record_repository.dart:247-275`). Coordinator approved one additional owned path, only the migration caller in `records/local_record_repository.dart`, alongside `schema/local_schema_repository.dart` and the existing S013 test. Direction corrected to calculate a normalized map at the caller, validate that map without changing validation API semantics, and persist the normalized map. This is a direct S013 recomputation/persistence fix; no Core-dependent Native files are authorized yet.

At 2026-12-01T18:44:27+02:00, Developer B delivered commit `247e59e60260b604fad6ee32c0ef4cbc9492ad08` on `worker/s013-native`. Static review confirmed only the assigned migration caller and S013 test changed. The migration now persists values returned by `calculateValues` before validation/persistence. Added test source renames the child table and changes parent aggregation from `lineTotal` to `unitPrice`, expecting recalculated parent/child totals and preserved child identities after reopen. Coordinator integrated by normal merge into `worker/s013-calculations` at `d661b1c7d6c4bebfe2bef76205b25b75d5855350`. Tests remain NOT_RUN. Developer B was reassigned to independent read-only U0-B2 package/schema/activation audit.

At 2026-12-01T18:45:47+02:00, coordinator pushed the approved implementation checkpoints `worker/s013-calculations` at `d661b1c7d6c4bebfe2bef76205b25b75d5855350` and `worker/s013-native` at `247e59e60260b604fad6ee32c0ef4cbc9492ad08`. Static workflow inspection found no push, pull-request, or schedule event triggers; no workflows were dispatched. These are candidate/worker branches only; no main merge.

At 2026-12-01T18:52:05+02:00, Developer A delivered a reviewed Core API checkpoint through `f47e8376df1d884aac388221430f3c615dfb8bea` (including expression metadata/evaluation checkpoint `f280091`). Static review found the shared `InMemoryHost` command path in `packages/ventio_core/lib/src/host.dart:217-235` calls `calculateValues`, which would execute expression-v1 using the shared evaluator. Coordinator amended the frozen contract at candidate commit `4d8e3521dc6122c516cdca0b0870a8bc0ce191bf` and assigned Developer A the narrow `host.dart` fail-closed guard plus a source regression in the already owned Core test file. This is reject-only compatibility behavior; Host expression execution remains out of scope. Core checkpoints are not yet integrated pending this guard.

Developer A reports that the omitted legacy parent-sum behavior and integer-target supplied-value comparison issues are fixed in `f47e837`; assertions were added and remain NOT_RUN. Developer B completed U0-B2 package/activation audit. Required Native follow-up after Core checkpoint: in `local_extension_store.dart`, compare full `calculation.toJson()` in schema shape and recompute normalized values in preview before counting changes; existing canonical digests, package parser, install activation and rollback already fail closed or preserve exact snapshots. Planned regression files are `stage013_calculations_test.dart`, `stage028_application_updates_test.dart`, and `stage029_update_rollback_test.dart`.

Verification execution remains prohibited and none was run. Developer A reports using `git diff --check` as a generic Git whitespace check on Core diffs; no test, analyzer, formatter, build, workflow or Release command was run.

## Issues and limitations

Effective coordinator and developer runtime model/effort are not exposed and are recorded UNVERIFIED. The coordinator assignment requested Luna/High and both developer spawn requests explicitly requested `gpt-6-luna` / `high`; no contradictory runtime evidence has been observed. No source verification or acceptance claim is made. No main merge, dashboard edit, roadmap closure, or Host feature implementation.

At 2026-12-01T19:22:02+02:00, Developer A completed the read-only generated-form/local-persistence audit. It found that the Native form clears derived controls when a dependency is missing, child aggregate recomputation currently receives only one table at a time, and child row results from whole-form evaluation are not copied back to the editor. Local create recalculates before persistence; update merges and recalculates, but a redacted source can make later local updates fail closed. Details and proposed focused assertions are in the returned audit; all remain source-only.

The ACL audit found that `updateRecord` returns recalculated values without applying its effective read mask. A hidden calculated target can therefore leak in the immediate update response; cached protected inputs are scrubbed and then cannot be locally recalculated. Contract amendment `babcca8599eb8c6112b8b4fdc7d370c91326cd8e` makes expression-v1 references to fields with non-null `readPermission` invalid, including child and aggregate sources. Core implementation `d9472d752446a09b7a4804068ac5182fd95f3fd9` adds schema rejection and source regressions for protected parent, child, aggregate table/value, and chained bindings. Static review found the guard in expression field/aggregate binding validation. Candidate now contains it at `d65ce041e98d7544d8184eab26eb54d64b453ac3` and was pushed to `worker/s013-calculations`. Developer A disclosed an incidental `git diff --check` during inspection; no tests, analyzer, formatter, build, workflow, or Release command ran.

Developer B's Builder authoring changes are still IN_PROGRESS on the Native branch, with source tests being expanded for sum, condition operators, integer targets, preview/save parity, and persisted edit/reload. The Native Builder must omit protected expression sources. U1-B-RUNTIME is READY after Builder commit and will cover live form recomputation, authoritative local persistence behavior, and masked update-return projection. Tests remain NOT_RUN; no main merge.

At 2026-12-01T19:23:22+02:00, Developer B delivered Builder commit `3a476bb5b1342700f4b71d81964ab4ee54f6c574`. Static source review confirmed expression-v1 controls, explicit rounding, nested structured edits, integer/decimal targets, protected-source filtering, and source tests for expression sum, condition operators, integer targets, preview/save parity, and persisted Builder reload/edit. The model excludes custom fields from expression targets/sources because customization schema does not support calculations and requires protected access. Candidate integration is `118c1178879a7b275d9b62faea40a949a3b8b8db`, pushed. Tests remain NOT_RUN.

Developer B has begun U1-B-RUNTIME, owning the generated form, local record repository, and focused Native regression tests. The assignment covers refreshing top-level and child calculations, supplying all child tables during aggregate evaluation and copying evaluated rows into form state, create/update/partial-update/tamper/reopen behavior, applying effective read masks to update responses, and fail-closed behavior when a protected dependency was scrubbed. The Native branch is to merge candidate `118c117` before runtime edits. No tests or checks are authorized; no main merge.

At 2026-12-01T19:35:46+02:00, Developer B delivered runtime commit `f9009240ae56829ff73b2b825f432f26f6fb9813` from candidate baseline `118c117`. Static review covered form refresh on text, boolean, enum and reference edits; inclusion of readable read-only sources; evaluation across all child tables; copying calculated child rows back to the form; create/update read-mask dependency closure; and post-recompute projection of masked calculated outputs. New source tests cover read-only source refresh, child row calculations with aggregates across two tables, create/update tampering, target projection, create rejection for a visible target with a masked source, and atomic update rejection after source scrubbing. Candidate merge is `dad1ea56aa900f7c0cfd0c46634d34434fa3890d`, pushed to `worker/s013-calculations`.

Static implementation review and candidate integration are complete at `dad1ea5`; the candidate contains the Core expression evaluator/Host guard, schema and package handling, migration, Builder authoring, ACL boundary, runtime recomputation, and source regressions. Tests, analyzers, formatter, builds, workflows and Release remain NOT_RUN by user instruction. Developer A disclosed one incidental `git diff --check` during inspection; no tests or other executable verification ran. No main merge.

At 2026-12-01T19:37:02+02:00, coordinator pushed the final worker branch checkpoints `worker/s013-core` (`d9472d7`) and `worker/s013-native` (`f900924`) after confirming the candidate and report branches were already pushed. Remote branch state is durable; `main` remains untouched.

At 2026-12-01T19:37:40+02:00, `origin/main` advanced to `6b55e45` during this work. Comparison against the initially observed `654677f` shows no changes to `AGENTS.md`, `VADS_PROTOCOL.md`, `WORKER_REPORTING_PROTOCOL.md`, mission, or directive files; the new main commit changes only `Progress.html` and `tools/progress/progress-data.json`. Current policies therefore remain the ones read at startup. No dashboard/progress file was edited by the coordinator; candidate branch remains independent of main.

At 2026-12-01T18:56:15+02:00, Core commit `99c3156dcf273bfdc21c9abec4da8496e5b5684f` added a reject-only Host command guard plus source assertions for Host rejection/no mutation, expression operators, null/missing/unsafe values, branches, division-by-zero, cycles and size limits. Coordinator statically reviewed and integrated Core through `d29ec52ba97f0e2c8ed8f11248df35d39f23384f` into candidate `worker/s013-calculations` at `562feab4dd40ca81ec315463347432f285e48775`, then pushed it. Developer B incorporated that same reviewed baseline into `worker/s013-native` at `ebcf69e1bc4b54a057b39312e18caa798a0a3a98`.

Developer B is now implementing Native schema-change detection and preview recomputation, owning only `local_extension_store.dart` and the S013/stage028/stage029 test files. Developer A has been reassigned to U1-A-TEST, filling Core source-test gaps in `all_tests.dart` only. Both tasks are IN_PROGRESS; all added assertions remain NOT_RUN. Current candidate branch is `worker/s013-calculations` at `562feab4dd40ca81ec315463347432f285e48775`; no main merge.

Correction/checkpoint at 2026-12-01T19:03:36+02:00: Developer A committed U1-A-TEST at `5c5b773ef1dc7715cebc4b33326cd85ed67456d9`, adding the >2,000,000 record-work fixture and correcting `_CalculationBudget.visit()` to throw `ContractError('INVALID_CALCULATION')` on all budget paths. Candidate now includes this at `c89eeabedbf1a753586b249e32576b51c04b4118`.

Developer B delivered U1-B-SCHEMA at `69901dea440e6edbeb1f72a9e45941f326ee4edf` plus test expectation correction `8ed0a7abf05f67f7b9f84103ccb21ea1bdf5ef25`. Static review confirmed full calculation JSON in schema shape, normalized preview change counts, same-type edit/version tests, package parser rejection with exact `INVALID_CALCULATION`, and rollback restoring calculated values. Coordinator merged into `worker/s013-calculations` at `fac8fde4fd3dec59e90b6d5825c30223d3c94ad7` and pushed. Test sources remain NOT_RUN.

At the same timestamp, Developer B began U1-B-BUILDER on the current Native branch with ownership limited to the Builder page, English message catalog, and Builder tests. Developer A is on a read-only U0-RUNTIME audit of generated form and local record persistence paths to prepare exact assertions/path ownership for the next Native unit. Neither is authorized to edit the other's Native files.
