# Lead project review - 2026-12-03

## Purpose and review boundary

The Owner requested a source-grounded review of Ventio and its existing engineering rules. This note records the Lead's working understanding, evidence boundaries, current blockers, and concrete review findings. It introduces no replacement policy and grants no stage acceptance.

Review performed: repository structure, governing instructions, roadmap and architecture, accepted refactoring evidence, representative composition/service/transaction/permission code, language enforcement source, current wave reports, and the LM01 preference repair and affected tests. This was not an exhaustive line-by-line audit. No product tests, analyzer, formatter, build, workflow, or merge were executed for this review. Only review documentation was published.

Snapshot checked at approximately 18:23 Beirut on 2026-12-03:

| Surface | Reviewed revision | Meaning |
|---|---|---|
| Main source baseline | `c65faa28a599a9fd584ba0a9c22b5f9ca1651721` | Main product, policy, and accepted architecture inspected |
| Latest main | `ea02b9d23e548d2aaf3162f7936d44d5651c9875` | One subsequent dashboard-data commit; comparison changes only `tools/progress/progress-data.json` |
| Report lane | `9e7c22302a5ae87c79b67c1ba1c2a2335ceaecd2` | Includes LM01-C02-V acknowledgment and environment blocker |
| Lead repair source | `0a7f92dfbdb94763badc4ea4818578faadc78762` | Independent focused repairs; latest seven targeted original failures remain unverified |
| LM01 repair source | `2b4962688e881c713866ff0c602d20d79c57a34d` | C02 child-schema correction and new regression source; verification NOT_RUN |

These are distinct revisions and evidence scopes. The report branch is a coordination surface and must not be merged into main.

## 1. Product and current delivery target

Ventio is a native platform for creating, customizing, installing, and running declarative business applications without programming. Applications are described through validated metadata: DocTypes, fields, relationships, pages, operations, permissions, and subsequent calculation, rule, workflow, and reporting capabilities. Builder, preview, runtime, and package import/export must retain the same metadata semantics.

The authorized local target is a standalone Windows Flutter application with a local SQLite workspace as its authoritative business store. Multiple local users and roles operate within that workspace. Normal standalone startup must work without Host services, pairing, remote authentication, or network access. Existing Host/API/PostgreSQL/synchronization code is retained for deferred architecture.

The controlling roadmap contains 122 capabilities: 99 local and 23 deferred, with S000 tracked separately. Follow dependency order, including S019/S020 after installation prerequisites and S034 after S045. The current wave contains S037-S045, S034, and S046-S055. AI, marketplace, connectors, external email transport, distributed synchronization, and a production translation module are outside this local delivery scope.

Sources: [roadmap](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/VENTIO_ROADMAP.md), [repository instructions](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/AGENTS.md), [architecture charter](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/docs/architecture/ARCHITECTURE_CHARTER.md).

## 2. Architecture and invariants

The accepted architecture is a modular monolith with one composition root and one authoritative local SQLite workspace. R001-R006 are already integrated; old planning headers must not be read as the present integration state.

| Area | Responsibility and boundary |
|---|---|
| `packages/ventio_core` | Pure Dart metadata, declarative contracts, validation, and reusable domain rules; keep Flutter and platform/Host dependencies out |
| Native `src/app` | Composition and startup lifecycle, workspace locking, recovery ordering, and dependency construction |
| `application_builder` / `application_runtime` | Metadata editing and presentation/runtime interactions through trusted services |
| `platform/applications` | Application-facing use cases, diagnostics, package and record orchestration |
| `application_manager/LocalExtensionStore` | Compatibility facade over the local collaborators; preserve externally used contracts |
| `local_data` | Database lifecycle, scoped executors, transaction ownership, and serialization |
| `identity`, `schema`, `records`, lifecycle collaborators | Live identity, schema and permission enforcement, record operations, and package lifecycle |
| Host/API/PostgreSQL paths | Preserved deferred functionality with no new acceptance inferred from local results |

Representative source tracing established these constraints:

- Composition acquires the workspace lock before opening databases and performs interrupted-restore recovery before normal storage startup. The standalone path uses local identity and leaves Host credential and durable Host-command behavior inactive.
- UI code must reach business operations through trusted application services. A UI-supplied actor, role, field mask, or saved display layout must never grant authority.
- Permission checks use the verified live store-owned session. Field policies are evaluated inside the relevant executor; owner authority is checked from current workspace identity, member DENY takes precedence, and invalid/unknown declarations fail closed.
- Related mutations retain a common transaction boundary. Executor values are callback-scoped; repositories must not retain them or open competing transactions for the same operation.
- The transaction coordinator serializes writers by normalized database path and retries SQLite BUSY/LOCKED failures with bounded attempts. The reviewed Lead source also provides a consistent read-transaction boundary.
- Parent/child record aggregates, schema validation, numbering, authorization, audit, and relationship operations must preserve atomicity and stable identifiers. Grid preferences control presentation only.
- Backup/restore and schema work must preserve durable data, identity and authorization behavior, attachment integrity, and dormant Host state. Existing historical verification does not automatically close later permission/restore obligations.

Sources: [composition](https://github.com/abedkilany/Ventio/blob/0a7f92dfbdb94763badc4ea4818578faadc78762/packages/ventio_native_client/lib/src/app/app_composition.dart), [application service](https://github.com/abedkilany/Ventio/blob/0a7f92dfbdb94763badc4ea4818578faadc78762/packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart), [store contracts](https://github.com/abedkilany/Ventio/blob/0a7f92dfbdb94763badc4ea4818578faadc78762/packages/ventio_native_client/lib/src/local_data/local_store_contracts.dart), [transactions](https://github.com/abedkilany/Ventio/blob/0a7f92dfbdb94763badc4ea4818578faadc78762/packages/ventio_native_client/lib/src/local_data/local_store_transaction.dart), [field permissions](https://github.com/abedkilany/Ventio/blob/0a7f92dfbdb94763badc4ea4818578faadc78762/packages/ventio_native_client/lib/src/records/local_record_field_permissions_repository.dart).

## 3. Existing language policy and enforcement

English-first was already an accepted project principle. The Lead's earlier failure was insufficient consultation of existing policy and tests; no new language policy was needed.

The Owner's explicit instruction applies to code, commands, documentation, reports, and engineering communication. Arabic is permitted in Owner-Lead conversation and the official progress dashboard. All Lead-Manager coordination belongs on GitHub.

Existing enforcement includes:

| Existing source | What it establishes |
|---|---|
| `decisions/ADR-009_ENGLISH_FIRST_LOCALIZATION.md` | English bundled UI, code, documentation, and developer artifacts; stable namespaced keys and English fallback |
| `scripts/validate_contracts.py::check_package_language` | Checks tracked Markdown, JSON, and Python source for non-English-script letters |
| `tests/test_localization.py::test_files_contain_no_non_english_script_letters` | Exercises the repository language check |
| `scripts/owner_dashboard_language_scope.py` | Explicit dashboard-source exception for `tools/progress/progress-data.json` |
| `scripts/check_localization_gate.py` | Checks the native English message catalog, key integrity, referenced keys, and selected hardcoded UI-text patterns |
| `scripts/test_check_localization_gate.py` | Regression source for the native localization gate |

The checks have defined file/pattern coverage; they are not a semantic language detector or proof that every possible output is compliant. Their presence and workflow wiring are source facts, not a new passing run. Optional language-pack contracts remain draft future capability; they do not authorize a current translation implementation.

Sources: [ADR-009](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/decisions/ADR-009_ENGLISH_FIRST_LOCALIZATION.md), [contract language tests](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/tests/test_localization.py), [native gate](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/scripts/check_localization_gate.py), [dashboard exception](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/scripts/owner_dashboard_language_scope.py).

## 4. Operating model and verification

The Owner controls business scope and final human acceptance. Lead owns engineering decisions, work boundaries, review, evidence reconciliation, and integration. The Manager/Coordinator performs assigned work and publishes actual acknowledgment, status, and evidence through the GitHub report lane. The Owner must not be used as an engineering command relay.

Use the latest Owner instruction, current `AGENTS.md`, controlling verification policy, and latest applicable scoped directive. Historical status paragraphs do not override later dispositions. Keep Lead-owned mission/directive/decision files separate from worker-owned reports and queue files. A published instruction is not an acknowledgment or proof of execution.

The December 2 end-only verification policy controls the wave: implementation and mandatory test authoring first, then explicit Lead release of one consolidated batch and necessary deferred checks, followed by focused repair verification. A second broad batch has no standing authorization. Current LM01-C02-V already supplies the scoped local Windows authorization; it excludes Actions, broad regression, merge, release, and stage acceptance.

Evidence must identify the actual SHA/tree, selectors, commands, exits, counts, durations, and raw logs. Preserve distinctions among source delivered, NOT_RUN, reported execution, review closure, engineering acceptance, and Owner acceptance. Historical passes stay attached to their actual revision and impact scope.

Sources: [verification policy](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md), [WRMP](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/docs/management/WORKER_REPORTING_PROTOCOL.md), [current LM01 handoff](https://github.com/abedkilany/Ventio/blob/9e7c22302a5ae87c79b67c1ba1c2a2335ceaecd2/docs/management/mission/D018_LM01_LOCAL_MANAGER_HANDOFF.md).

## 5. Current state and evidence boundaries

The latest dashboard records:

| Classification | Count |
|---|---:|
| Local AUTO-VERIFIED | 35 |
| Local TESTING | 20 |
| Local NOT-STARTED | 44 |
| Deferred | 23 |
| S000 foundation, separate | 1 |

Twenty testing capabilities do not add twenty accepted capabilities.

R006 refactoring acceptance is historical and complete: the final disposition records Owner approval and PR #28 integration at `722d2e4`, with 654 passes, zero failures, and two explicit allowed out-of-scope skips in its accepted gate. This does not constitute a current-wave pass or acceptance of all roadmap/Host functionality.

The later wave gate on `146163e0ebd4e9b518bb0000614f1a76276e4507` was interrupted and failed: Core reported 130 passes; native events showed 608 visible passes and 161 visible failures, with incomplete execution and unadjudicated skips. Treat those as partial-run observations. The existing 88/161 Lead reconciliation is provisional; current LM01 evidence must not simply be added to an accepted total.

LM01 previously reported 13/13 focused passes on `33b017b00303e91be2ebcb3626bcaea838dc8f5f`. Its later C02 source revision `2b4962688e881c713866ff0c602d20d79c57a34d` is unverified. The latest report at 18:17:07 Beirut acknowledges C02-V but declares execution blocked: the selected executor is Linux and reports no Flutter/Dart paths, while the instruction requires local Windows and bars Actions. This is a reported environment mismatch, not a failed product assertion and not proof of a Windows session being available.

Separate Lead repairs at `0a7f92dfbdb94763badc4ea4818578faadc78762` target seven original failures and remain NOT_RUN. S054-REF-01 still requires contract clarification before changing behavior or expectations. Remaining S013/S019/S020 obligations, including the later S045 permission/restore dependencies, retain their existing status.

Sources: [dashboard snapshot](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/tools/progress/progress-data.json), [R006 final disposition](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/docs/evidence/integration-mission/2026-12-01/r006-final-acceptance.md), [current worker history and latest acknowledgment](https://github.com/abedkilany/Ventio/blob/9e7c22302a5ae87c79b67c1ba1c2a2335ceaecd2/docs/management/mission/WORKER_REPORT.md).

## 6. Concrete review findings

### PRJ-R1: C02 shared fixture conflicts with an existing child preference assertion

Candidate: `2b4962688e881c713866ff0c602d20d79c57a34d`.

The new child regression adds child field `name` to the common `_docType()` fixture alongside `sku` and `lineQuantity`. The existing test `S050 preferences clamp widths, retain order, and isolate local users` saves a fresh owner child layout containing only `lineQuantity` and `sku`, then expects exactly those two columns. Its reopened-read assertion has the same expectation.

The repository appends every authorized, unseen, non-excluded schema field before computing persisted exclusions. The first child save has no stored exclusions; the prior parent save uses a separate preference key. The owner can read the new child `name`, so source tracing predicts an additional `('name', 180)` column in both results.

This is a source/test expectation mismatch, not an executed test failure. It prevents an unqualified correctness statement about the C02 delivery. The existing owner-isolation/reopen selector is directly affected and belongs in the already authorized C02-V set. A narrowly scoped fixture adjustment, such as making the additional child field opt-in for the dedicated regression, is a possible repair for Lead disposition; production semantics or existing assertions must not be weakened to conceal the mismatch.

Sources: [shared fixture and assertions](https://github.com/abedkilany/Ventio/blob/2b4962688e881c713866ff0c602d20d79c57a34d/packages/ventio_native_client/test/application_manager/stage050_grid_preferences_test.dart), [projection and exclusion ordering](https://github.com/abedkilany/Ventio/blob/2b4962688e881c713866ff0c602d20d79c57a34d/packages/ventio_native_client/lib/src/records/local_grid_preferences_repository.dart).

### PRJ-R2: Several status headers are stale

The main README still describes 15/99 accepted capabilities and R003 planning before structural verification. Current instructions, the appended R006 final disposition, and the dashboard establish a later state: R001-R006 integrated and 35 local AUTO-VERIFIED capabilities. The README verification paragraph also predates the controlling December 2 end-only policy. Some architecture and mission headers preserve historical planning states.

Use explicit latest dispositions and revision-specific evidence for current decisions. A later documentation reconciliation should update stale summaries while preserving historical evidence and unchanged roadmap criteria. This review did not rewrite accepted history or change policy.

Sources: [README snapshot](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/README.md), [current instructions](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/AGENTS.md), [R006 final disposition](https://github.com/abedkilany/Ventio/blob/ea02b9d23e548d2aaf3162f7936d44d5651c9875/docs/evidence/integration-mission/2026-12-01/r006-final-acceptance.md).

### PRJ-R3: Verification is blocked at execution routing

GitHub communication is working: C02-V was acknowledged. The selected execution environment does not match the approved Windows route. No current Windows execution result exists for C02.

Lead/Coordinator must identify an actually available approved Windows executor before claiming verification has started. Preserve the existing focused scope and record the exact access/routing blocker if such an executor is unavailable. Do not transfer command-relay responsibility to the Owner or silently substitute Linux/Actions.

## 7. Continuity checklist for subsequent work

1. Read the latest GitHub handoff, worker acknowledgment, and exact candidate before acting.
2. Retain the existing English policy and language tests; use English for engineering artifacts.
3. Resolve the recorded Windows routing blocker through the engineering lane.
4. Include PRJ-R1's directly affected existing selector in the current focused review/verification set.
5. Preserve the original 13-pass evidence at its original SHA and classify C02 as unverified until actual evidence arrives.
6. Close scoped source and evidence review before integration; retain unrelated Lead repairs and roadmap obligations separately.
7. Keep stage counts, Owner acceptance, full regression, and release under their existing gates.

This review is an orientation and source-review record. Current focused verification, integration, and acceptance remain open.
