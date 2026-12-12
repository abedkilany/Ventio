# Ventio — Roadmap 122

**Universal No-Code Business Application Platform**  
**Document:** `VENTIO_ROADMAP.md` · **Version:** 1.5 (owner-approved independent quality and release gate; capability specification unchanged) · **Planning baseline:** 2026-11-28
**Repository:** `abedkilany/Ventio` · **Branch:** `main` · **Local integration workspace:** `V:\Projects\Ventio` (office Windows computer; historical home checkout retained)  
**Execution agents:** ChatGPT project lead; assigned Cloud and Local workers according to the current ownership/dependency plan · **Human product acceptance:** Project owner only

> **Authority and scope:** The project owner's autonomous development mission issued 2026-11-28 authorizes execution of all 99 local capability stages in the corrected order in section 5, after the Stage 000 checkpoint. It does not authorize any of the 23 deferred capabilities. No separate owner approval is required between authorized local stages. Never edit this roadmap to lower requirements or redefine completion without owner approval. No production database, external service, or existing Host installation is authorized to change merely because it is mentioned here.

## 1. Product vision

Ventio is a native platform to create, customize, install and run business/administrative applications for individuals and organizations. It is not a prebuilt ERP. Users describe or visually configure applications without programming; the runtime executes validated declarative definitions. The long-term platform adds integrated applications, distribution, optional AI assistance and approved distributed operation. **The first deliverable is a mature standalone Windows application with one local SQLite workspace.**

A builder must be able to create a new extension, define data and relationships, design pages, define rules and workflows, install and run it, and maintain its data through upgrades, without writing Dart, SQL, JavaScript, or any other executable code. Platform developers may write code in the trusted core; extension authors may not introduce executable third-party code. Safe declarative expressions and bounded actions are allowed. The same validated metadata must drive the builder, preview, runtime and package operations; do not implement separate hardcoded behavior for demo applications.

## 2. Non-negotiable execution boundaries

- **Local-first current milestone:** Windows native Flutter desktop; embedded SQLite; one device, one active local workspace, zero required Host connections or network services. Local multi-user accounts/roles can exist on the same device. Android, other OS qualification and distributed deployment are not current acceptance gates. Do not replace the native app with a browser UI.
- The current application is not a distributed client. Preserve existing `ventio_host`, `ventio_host_api`, `ventio_postgres`, SQL/RLS migrations, pairing and synchronization source and evidence. Do not develop, delete, renumber, repurpose or weaken those components to make a local test pass. Existing pure Dart/shared logic may be reused after review; the local runtime must not require an active Host, PostgreSQL, remote session, approval service or sync queue. Do not start Host/PostgreSQL for local-stage acceptance. If the legacy native package is named `ventio_native_client`, its name alone does not require a rename.
- No Marketplace, external API/listener, external connectors, outbound/inbound email transport, AI features, distributed synchronization, external authentication, remote deployment or optional translation module during the local milestone. Keep base source and UI strings English; preserve stable message keys. Do not install background OS services or modify network/registry/firewall settings without a separately approved task. Toolchain/package retrieval needed for development is distinct from product network behavior.
- No destructive edits to real workspaces, business records, operating-system users, production databases or customer data. Use isolated temporary workspaces and deterministic synthetic fixtures for all tests. Existing protected tests stay protected and are not credited as passed. Do not use the owner as a test operator during development.
- Preserve established package/migration contracts and supported data unless a deliberate, documented compatibility migration is approved as part of the assigned stage. Prefer reuse and small focused changes. If a structural blocker prevents standalone operation, report it with source evidence and propose the smallest remedy within the relevant assigned stage; do not initiate an unrelated rewrite.
- Code changes, new dependencies, database changes, UI features and tests must stay in assigned scope. No placeholder UI, hardcoded sample outputs, fabricated evidence, hidden feature flags that merely bypass behavior, or replacement of real persistence with mocks in acceptance tests.
- Do not commit, push, publish, change branches, release, or run production-impacting operations unless authorized by the owner. Preserve unrelated worktree changes. This roadmap supersedes old feature priorities only when adopted; it does not erase historical evidence.

## 3. Baseline and evidence policy

The repository contains substantial existing builder, metadata, SQLite, package lifecycle, report/print, workspace, permissions and Host code. The restructuring documents record prior Core 81/81, Flutter 319/319 (two additional guarded tests skipped), and Windows Builder 1/1 checks. These are **historical reported results**, not independently rerun results for this roadmap. Inspect the actual checkout and record the exact branch/commit, dirty state, toolchain and relevant files before assigning readiness. Historical README/status documents may describe earlier branches; current implementation and current reproducible evidence take precedence.

Useful starting points to verify in the checkout (paths may change; locate the current implementation):

- `docs/restructuring-map.md`, `Progress.html`, `README.md`, `docs/IMPLEMENTATION_STATUS.md`.
- `packages/ventio_core/` — metadata, contracts and shared validation.
- `packages/ventio_native_client/lib/src/application_builder/`, `application_runtime/`, `application_manager/`, `database/`, `administration/`, `platform/` — local builder/runtime/store/UI and existing administration.
- `packages/ventio_native_client/test/` and `integration_test/` — test evidence; existing Windows builder test is a starting point, not proof of all 122 capabilities.

For each assigned stage, trace the definition → authoring UI (where relevant) → validation → runtime/service → persistence → security → automated tests. A filename, symbol, mock, document, green unrelated CI check or legacy Host-only implementation is insufficient evidence of standalone readiness. Record precise paths, symbols, line references or commit links and applicable tests. Existing capabilities may pass by verification rather than unnecessary code changes. Missing evidence is **UNKNOWN**, not automatically 0 or 10.

### Readiness rubric (0–10)

| Score | Evidence required |
|---|---|
| 0 | Absent after adequate source inspection; no relevant implementation. |
| 1–3 | Contract, prototype or incomplete foundation; not end-to-end usable. |
| 4–6 | Partial implementation; important paths/limitations remain. |
| 7–8 | Usable in target scope, but documented gaps or missing verification remain. |
| 9 | Stage-specific requirements and automated gates verified in the authorized target scope. Awaiting owner acceptance where relevant. |
| 10 | Applicable owner human acceptance completed, with supporting automated evidence. Never self-award by Codex. |
| UNKNOWN | Insufficient evidence to score responsibly. |
| DEFERRED | Out of current authorized scope; do not interpret as absent or failed. |

A local-stage score measures standalone readiness. Host-only functionality does not raise that score. Scores are separate from stage status, strategic importance and current execution priority. The roadmap deliberately does not invent 122 baseline scores; Codex must establish them from source and tests as stages are opened.

## 4. Stage execution protocol

**Owner-approved VADS 2.0 wave policy (2026-12-01):** Follow the governing [verification policy](docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md), [VADS protocol](docs/management/VADS_PROTOCOL.md) and [architecture charter](docs/architecture/ARCHITECTURE_CHARTER.md). After the current HOME S036 gate finishes, Lead assigns waves of 20 local capabilities in approved dependency order (smaller tail/justified boundary). One Owner authorization per wave covers Coordinator-managed surgical GitHub-only checks after developer delivery, focused repair/retests, Lead review and comprehensive standalone regression plus deferred mandatory checks at wave end. Developers write tests without executing them. No automatic CI, redundant successful tests or intermediate Release. Preserve all requirements and final owner-only acceptance.

1. **Open one assigned stage:** identify immutable stage/reference IDs, local/future scope, prerequisites, current source state, reusable implementation and missing requirements. A documented implemented prerequisite may support dependent implementation before verification; a genuinely missing prerequisite, incompatible contract or explicit runtime-enablement condition remains a blocker. Do not enter deferred scope without authorization.
2. **Define the contract:** map every criterion to a stable assertion ID and trace requirement -> UI/service/repository behavior (as applicable) -> persisted state -> test -> planned command/evidence. Specify invariants, security, compatibility, failure behavior and numeric limits. Do not silently weaken ambiguous essential behavior.
   - Unless a stage requires a larger fixture, cover at least one empty input, three valid cases, three invalid cases and every declared boundary. Persistence criteria require close/reopen of disposable on-disk SQLite. For list/search/report/query stages include at least 1,000 deterministic records and a recorded measured bound. Any claim using "large", "responsive", "bounded", "fast" or similar terms requires a numeric limit and repeatable measurement defined before implementation.
3. **Implement only gaps:** preserve existing complete behavior, implement only demonstrated missing requirements, write meaningful tests and record source paths, commands, assertions and NOT_RUN status. Commit/push delivery to Coordinator; developer does not execute tests. Coordinator may assign independent tasks while checks run.
4. **Wave verification and closure:** Coordinator reviews task deliveries and dispatches surgical GitHub Actions on exact published candidates; return failures for isolated root-cause repairs and retest affected assertions only. Defer genuinely unsupported hosted checks to wave end with explicit obligations. Lead reviews integrated wave, returns specific material defects, then coordinates comprehensive standalone regression and deferred checks; local execution only at the boundary for documented hosted limitations. No duplicated unaffected checks, automatic CI or intermediate Release; no new wave without reconciled closure and authorization.
5. **Record delivery or acceptance:** record implementation separately from verification, with exact commands/exits/counts when executed. Use TESTING with explicit pending/NOT_RUN description for delivered but unverified implementation; BLOCKED for genuine unresolved blockers. Use AUTO-VERIFIED only with all mandatory applicable evidence and prerequisites; retain later cross-stage obligations. No per-stage owner confirmation or human engineering tests. The lead controls assignments, integration and central closure.

### Universal automated acceptance coverage (applies to every local stage; execution batched)

- Implement and test the normal path, invalid input/failure paths, and a regression against existing compatible behavior. Include authorization/security tests whenever data or privileges are involved; include earlier security-dependent assertions in the authorized acceptance batch covering stages 41–45. Include restart/durable-state and rollback/recovery tests wherever persistent state changes. Test empty inputs and realistic boundary cases; never rely on manual clicks.
- No unplanned outbound network, no mandatory Host session or service. Verify offline standalone behavior when required by the stage's changed paths; comprehensive offline startup is part of the final release-candidate gate. Existing Host tests may remain separately guarded; never remove them simply to obtain a passing local gate.
- All installed extensions must be validated declarative metadata only; validate import, activation and execution, not only the authoring UI. Invalid or unsupported definitions fail closed. No hardcoded behaviors specific to acceptance applications. Security checks occur in service/runtime boundaries; hidden buttons are not authorization. A local OS administrator with direct access to files remains outside the app's ordinary role-based trust boundary; document this limitation, never claim absolute tamper resistance.
- Keep data integrity, stable IDs, explicit ownership, deterministic serialization and versioned schemas. Never silently discard records, protected values, attachments or pending work. Reuse existing test frameworks and identify any missing dependencies; no destructive tests on live data.
- Codex performs all engineering verification automatically. No owner, customer or other person performs clicks, data entry or manual acceptance during implementation. Reserve final human usability acceptance exclusively for the owner after the automated release-candidate gate in section 7.

### Required progress record

Use the root `Progress.html` as the official owner-facing Development Control Center. Its source of truth is `tools/progress/progress-data.json`; its Arabic RTL interface, template and offline generator live in `tools/progress/`. Keep code, base app content and technical specifications in English. Preserve earlier evidence; add structured stage rows rather than overwrite history. Use statuses `NOT-STARTED`, `AUDITING`, `IMPLEMENTING`, `TESTING`, `AUTO-VERIFIED`, `BLOCKED`, `DEFERRED`, and `HUMAN-ACCEPTED`. Maintain, per stage:

```text
stage_id / reference_id / name / execution_scope / strategic_class
status / baseline_score / current_score / baseline_commit / result_commit_or_worktree
prerequisites / baseline_evidence / changes / acceptance_assertions
commands / exits / pass_fail_skip_counts / evidence_paths
known_limitations / later_regression_obligations / next_action / timestamp
```

Track Stage 000 as a separate mandatory gate with no capability reference and never include it in the 99-local or 23-deferred capability counts. Report local progress as auto-verified local stages / 99 and separately report Stage 000, outstanding cross-stage obligations, optional owner-approved exclusions, human acceptance and deferred future stages / 23. Do not present a simple average of readiness scores as product completion. Do not claim that documentation or inventory scripts executed runtime tests. Do not fabricate commit hashes, test counts or percentages.

Dashboard maintenance is mandatory throughout the mission. Update `progress-data.json` and regenerate the root `Progress.html` whenever a meaningful task changes state, before lengthy operations, after receiving their results, and on failure, recovery or stage closure. Record the active task, current-stage acceptance checklist and actual status, completed and remaining stages, exact verification commands and exits, pass/fail/skip counts, evidence paths, current and resolved blockers, timestamp, next action and Git checkpoint identities. Use actual ISO 8601 timestamps with the local offset; use `null` when an event time is unknown. A page reload is not evidence of engineering activity. Progress percentages must be calculated from accepted evidence only. The generator validates immutable IDs, references, scopes, corrected order and verified-stage evidence; it does not run or authenticate tests.

## 5. Scope and execution order

The 122 entries retain the original reference IDs (1–126, excluding 50, 51, 104, 106). Strategic classification: 84 Essential, 18 Optional, 20 Strategically deferred. Classification is separate from the execution milestone: an essential distributed capability may be deferred, while an optional local capability may be scheduled for breadth. Optional entries remain in the reference; do not silently drop them. Owner-approved exclusions, if any, must be explicitly documented and reported without pretending they passed.

| Group | Stages | Current scope |
|---|---|---|
| Data engine and foundation | 1–20 | Local; execute 019–020 after 025 |
| Application lifecycle | 21–36 | Local |
| Local security | 37–47 | Local |
| Native visual interfaces | 48–69 | Local |
| Rules, workflow and automation | 70–82 | Local |
| Reporting, analytics and printing | 83–94 | Local |
| Collaboration and support | 95–102 | Local 95–98 and 101; deferred 99, 100, 102 |
| Future expansion | 103–122 | Deferred |

**Mandatory preparation:** complete Stage 000 before any of the 122 capability stages. Stage 000 is not a capability, changes no reference IDs, and is not included in the 99-local or 23-deferred counts. Stage 001 depends on Stage 000; no local or future capability may be opened while Stage 000 is BLOCKED.

**Local milestone execution order:** S001–S018 → S021–S025 → S019–S020 → S026–S033 → S035–S045 → S034 → S046–S098 → S101. This executes all **99 local capability stages**, including all local optional stages, without renumbering them. S019/S020 follow S025 so backup/restore acceptance can include installed declarative packages. S034 follows S045 because its exact cross-application authorization depends on the completed local role and permission model. Skip S099, S100 and S102–S122 as DEFERRED, not completed. Outgoing/incoming email require external infrastructure and translation was already a future capability; deferring these three stages is an explicit planning choice to respect the standalone, English-first scope. Local in-app notifications, comments, sharing and scheduling do not require external services. Local transaction, record-revision and single-device locking protections remain mandatory, despite deferring distributed sync.

The future stages keep the same IDs, even where a prerequisite has a higher stage number. After owner acceptance and a separate architecture decision, a dependency-consistent **provisional** future sequence is: 102 → 103 → 105 → 106 → 107 → 108 → 99 → 100 → 104 → 109 → 110 → 111 → 112 → 113 → 114 → 115 → 116 → 117 → 118 → 119 → 120 → 121 → 122. Do not treat this sequence as permission to start future work. Reassess prerequisites at that time; distributed Host/Client architecture requires its own approved design, not blind reuse of the old implementation.

Stage prerequisites below refer to **stage numbers**, not original reference IDs. S019–S020 are intentionally executed after S025; the stage IDs and reference IDs remain unchanged. Later regression obligations are not forward prerequisites for initial foundation work. Stage 000 supplies one authenticated local owner and service-boundary authorization; stages S037–S045 add local users, roles and finer-grained policies. Before those later stages, only the owner workflow is in scope and must not be represented as multi-user authorization. No early implementation may create an insecure production-ready mode.

## 6. Stage specifications

Stage 000 is the mandatory local foundation gate below. Each of the 122 capability stages retains its ID, original reference, scope and strategic class, and defines its own dependencies, implementation contract, acceptance and minimum automated tests. Tests listed are minimum obligations, not a maximum. Universal gates in section 4 also apply. The future entries define provisional target behavior to preserve the vision; their detailed architecture and integration gates must be refined after the owner approves future expansion.

### Stage 000 — Standalone Platform Foundation

**Reference ID:** None (preparatory gate; not one of the 122 capabilities) · **Strategic class:** Mandatory foundation · **Scope:** LOCAL FOUNDATION
**Prerequisites:** None. This stage is the prerequisite for S001 and every subsequent stage.

**Purpose:** Establish a usable single-device Windows application whose SQLite workspace is authoritative for local business data. Preserve existing Host, Client, PostgreSQL, synchronization, security contracts and migration history as dormant legacy/future components. Stage 000 does not implement or extend distributed behavior.

**Implementation requirements:**

- Start the normal app in standalone mode without Host configuration, PostgreSQL, network access, pairing, synchronization or OS background services. Keep any legacy Host entry point explicit and outside the normal standalone path.
- Create one local workspace with stable generated identity and one local owner. Store only a versioned password verifier, require at least 15 characters, keep authenticated sessions in memory, and require a new sign-in after process restart. Explain that local OS administrators and anyone with direct access to the SQLite file remain outside the application security boundary.
- Add application-service/repository boundaries for workspace setup, owner authentication, extension metadata and local records. Enforce authorization at service/persistence boundaries, not by hiding UI controls. The initial owner may receive the local owner grant; do not claim later role/user capabilities before S037–S045.
- Use the existing declarative Extension Builder, lifecycle and dynamic record runtime against SQLite. Successful local record operations commit locally and never wait for Host approval. Preserve the existing SQLite business store; use an additive, transactional schema upgrade from LocalExtensionStore v14. Keep historical Host profiles and pending Host commands intact and inert; never replay them or relabel pending/Host-accepted records as finalized standalone-local records. Do not open or reconcile the durable Host command queue in standalone startup.
- Use bounded SQLite transactions for each multi-row workspace, extension, DocType and record operation; define failure behavior and make partial writes roll back. Keep the database file under the existing app support directory and honor the isolated `VENTIO_APP_SUPPORT_DIRECTORY` override for verification.
- Update active documentation and the progress dashboard. Preserve prior progress evidence in a clearly labelled historical snapshot. Do not change installer behavior; record a separate standalone installer gate for a later authorized release stage.

**Acceptance criteria (all mandatory):**

1. On a clean, disposable Windows app-data directory, the built app starts and creates a workspace, owner and stable IDs; it reaches the local builder without reading a Host profile, opening the durable Host queue or making a network request.
2. A wrong owner password is rejected; a correct password opens the workspace; restart returns to sign-in and the same workspace/owner IDs remain. The password itself never appears in SQLite, logs, UI diagnostics or exported progress evidence.
3. Before authentication, direct calls to local extension and record service boundaries fail with `LOCAL_AUTH_REQUIRED`; an authenticated owner can perform the same operations. An unauthorized operation fails at the service boundary even when invoked without its UI control.
4. Using the existing builder UI, create one declarative extension and one operational DocType, activate it locally, create and retrieve a valid record, restart, sign in again and retrieve the same record/revision from SQLite. No executable extension code is accepted.
5. Run the same local create/read/update path under a network-disabled test harness. The harness observes zero outbound requests, zero pairing/synchronization calls, and no required Host/PostgreSQL process or Windows service.
6. Inject a failure after an earlier write in at least one multi-write SQLite operation. Assert that all related rows and revisions remain byte/logically equivalent to pre-operation state after close/reopen.
7. Upgrade a disposable LocalExtensionStore v14 fixture containing extension metadata, records, Host profile and pending-command markers. Assert IDs, metadata, record values, Host profile and pending states remain unchanged; new local identity tables exist; failed upgrade rolls back schema version and original state. Verify separately that the durable command queue fixture remains byte-identical and untouched by standalone startup.
8. Build the native Windows application successfully with a reproducible, documented SDK/toolchain. Report the exact tool versions, commands, exits, test counts and skipped tests. A Dart test pass, static analysis, source inspection, mock-only test or old build artifact is not a Windows build result.
9. Verify by diff and focused preservation checks that Host, Host API, PostgreSQL, synchronization, security-contract and SQL migration implementations are unchanged. Existing protected tests remain unexecuted and do not count as passed.

**Minimum automated verification:** Isolated Flutter/widget and SQLite integration tests for the criteria above; a fixture-driven v14 migration and injected rollback test; a no-network runtime guard; Host-queue preservation comparison; `flutter analyze`; focused tests; then `flutter build windows --release`. All file paths point to disposable test data. Record exact commands, exit codes and pass/fail/skip counts. No human-intervention tests run in Stage 000; owner-only acceptance remains separate in section 7.

**Exit rule:** Mark Stage 000 VERIFIED only when every criterion above has current, reproducible evidence, including a successful Windows Release build. Mark FAILED for a testable requirement that fails; mark BLOCKED only for a precise external/toolchain blocker after all independent work is complete. S001 may start only after Stage 000 is VERIFIED and its checkpoint has been created and pushed through the repository's permitted workflow. The project owner's 2026-11-28 autonomous development mission supplies authorization for S001 and the remaining local stages; do not pause for per-stage approval.

### Group A — Data engine and foundation

#### Stage 001 — Automated tests

**Reference ID:** 92 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S000

**Implementation requirements:** Establish a reproducible local Windows test gate covering Core, SQLite, Flutter and packaging. Inventory existing tests and fixtures; pin supported toolchain; use temporary data and deterministic clocks; retain existing assertions.

**Acceptance criteria:** One documented command executes local unit, integration and relevant widget tests; failures return nonzero; results distinguish passed, failed and skipped; protected Host tests remain out of scope, never counted as passes.

**Minimum automated tests:** In a disposable checkout/copy, run a seeded failing test to prove nonzero exit, then discard that copy; execute smoke and representative local persistence tests; verify fixture isolation and machine-readable evidence. Never modify a developer's active source file merely to seed failure.

#### Stage 002 — Diagnostics and error logs

**Reference ID:** 91 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S001

**Implementation requirements:** Provide structured local diagnostics with severity, timestamp, correlation ID and actionable English errors. Bound retention and size; redact secrets, personal data and record payloads; expose a diagnostic view/export without network.

**Acceptance criteria:** Errors from database, runtime and package operations are correlated and diagnosable; export contains only sanitized data; logging failures do not silently corrupt state.

**Minimum automated tests:** Inject validation, SQLite and package failures; assert correlation and redaction; rotate logs and test retention; exercise diagnostic UI and export.

#### Stage 003 — Safe database transactions

**Reference ID:** 15 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S001, S002

**Implementation requirements:** Centralize local SQLite transaction boundaries, referential integrity, durable commits and rollback; use parameterized SQL, explicit schema versioning and safe concurrent writes. Avoid dual writes outside a transaction for atomic business changes.

**Acceptance criteria:** A complete operation either commits all related changes or none; database reopens correctly after failures; concurrent writes cannot silently overwrite changes; no Host needed.

**Minimum automated tests:** Inject failure after each write in a multi-write transaction; reopen on disk; test foreign keys, invalid inputs, concurrent writers and revision conflicts.

#### Stage 004 — DocType creation

**Reference ID:** 1 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003

**Implementation requirements:** Define versioned metadata for named record types, stable IDs, labels, ownership and storage mapping; provide a native editor and local CRUD runtime for a minimal DocType. Enforce namespace uniqueness.

**Acceptance criteria:** An authorized builder creates a DocType and uses its generated screen to create, retrieve, update and delete a test record; metadata and records persist across restart; duplicates rejected.

**Minimum automated tests:** Round-trip metadata and records; widget test create/save/open; disk reopen; reject malformed names, duplicate IDs and cross-module unauthorized access after stage 41.

#### Stage 005 — Field types

**Reference ID:** 3 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S004

**Implementation requirements:** Support declarative text, multiline text, integer, decimal, boolean, date, date-time, enum and reference-ready field definitions; document nullability, exact numeric semantics and serialization; no arbitrary SQL or code.

**Acceptance criteria:** Each supported type has predictable storage, display, editing and validation; decimal precision is explicit; unknown types and invalid encodings fail safely.

**Minimum automated tests:** Boundary and round-trip tests for every supported type including timezone and decimal precision; widget tests for inputs; malformed metadata rejection.

#### Stage 006 — Custom fields

**Reference ID:** 2 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S004, S005

**Implementation requirements:** Allow adding/removing/reordering extension-owned custom fields through metadata, preserving stable field IDs and ownership. Separate custom overlays from base definitions; gate destructive removal behind stage 16.

**Acceptance criteria:** Builder can add a typed optional field and use it immediately; data survives reopen and package export later; base metadata and existing records remain intact.

**Minimum automated tests:** Add field to populated DocType; test ID collision, ordering and unchanged existing values; reopen and verify persistence; deny unsafe removal.

#### Stage 007 — Default values

**Reference ID:** 8 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S005, S006

**Implementation requirements:** Support typed literal defaults and a bounded allowlist of contextual defaults (e.g. current date); evaluate only on creation or explicit migration, not on reads; validate before saving.

**Acceptance criteria:** Defaults appear predictably in new records, explicit valid input takes precedence, null semantics are defined, historical records are unchanged.

**Minimum automated tests:** Test missing versus explicit null/value, invalid defaults, deterministic clock, new field on existing records, restart and form default display.

#### Stage 008 — Data validation

**Reference ID:** 7 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S005, S007

**Implementation requirements:** Implement shared declarative required, length, range, pattern, enum and cross-field validation as supported by a safe expression subset; execute in the persistence path, not just UI; provide field errors.

**Acceptance criteria:** Invalid data cannot enter via generated forms or programmatic local APIs; valid boundary values persist; errors are actionable; unsupported rules rejected.

**Minimum automated tests:** Table-driven valid/invalid cases; bypass UI and invoke storage directly; verify transaction rollback and field messages; test malformed/oversized validation rules.

#### Stage 009 — Constraints and uniqueness

**Reference ID:** 10 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S008

**Implementation requirements:** Add declarative unique and composite unique constraints, reference integrity, null behavior and deterministic normalization/collation; enforce atomically in SQLite or equivalent transactional index; protect sensitive error messages.

**Acceptance criteria:** Duplicate records cannot be committed even with concurrent writers; updates and deletes preserve integrity; existing collisions block unsafe schema activation.

**Minimum automated tests:** Create duplicate and conflicting updates including concurrency; test composite keys, nulls/case semantics, migration with existing duplicates, and rollback.

#### Stage 010 — Relationships

**Reference ID:** 4 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S004, S008, S009

**Implementation requirements:** Provide named reference fields and bounded one-to-one/one-to-many/many-to-many relationships; local selectors and explicit delete policies (restrict or configured safe cascade); preserve stable target IDs. Cross-extension links await stage 34.

**Acceptance criteria:** Valid targets resolve and display; missing/deleted/unauthorized targets fail safely; configured cardinality and deletion policy enforced; no orphan links.

**Minimum automated tests:** CRUD related records; reject wrong type, missing target and duplicate link; test restrict/cascade transaction, reopen and later permission-filtered lookup.

#### Stage 011 — Child tables

**Reference ID:** 5 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S005, S010

**Implementation requirements:** Model owned child rows with stable IDs, order, typed fields and validation; edit inline, add/remove/reorder and save parent plus children atomically; prevent uncontrolled nesting.

**Acceptance criteria:** Parent and child edits persist together; invalid child rejects entire save; ordering stable; parent deletion follows documented ownership policy.

**Minimum automated tests:** Widget add/reorder/remove child rows; verify atomic rollback on invalid child, parent deletion, disk reopen and empty/large bounded child lists.

#### Stage 012 — Hierarchical data

**Reference ID:** 16 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S010

**Implementation requirements:** Support self-references, parent selection, descendant traversal and bounded depth; detect cycles and define move/delete behavior. Tree UI is stage 66.

**Acceptance criteria:** Hierarchy operations preserve valid tree structure; cycle, self-parent and invalid moves rejected; traversal respects access rules after stage 42.

**Minimum automated tests:** Create multi-level tree; move subtree; reject cycles, depth overflow and invalid parent; test delete policy and permission-filtered traversal later.

#### Stage 013 — Calculations

**Reference ID:** 6 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S005, S008, S011

**Implementation requirements:** Provide typed safe expressions for arithmetic, conditions and child-row aggregates; exact decimal handling and explicit rounding; define computed/read-only fields, dependencies and recomputation; reject cyclic or unbounded expressions.

**Acceptance criteria:** Builder defines calculated fields without scripts; results update predictably on dependency changes; invalid expressions fail before activation; no code execution.

**Minimum automated tests:** Verify decimal totals/rounding, divide-by-zero handling, nulls, child totals, dependency recomputation, cycle rejection and persistence consistency.

#### Stage 014 — Automatic numbering

**Reference ID:** 9 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S009

**Implementation requirements:** Provide configurable scoped numbering sequences with prefix, padding and optional date components; allocate transactionally, define gap behavior and reset rules; distinguish display number from immutable ID.

**Acceptance criteria:** Concurrent creates never issue duplicate numbers; sequence survives restart; updates cannot silently renumber records; previews do not consume live numbers.

**Minimum automated tests:** Parallel allocations, restart, rollback, period change, duplicate configuration and exhaustion tests; verify preview isolation and uniqueness.

#### Stage 015 — Files and attachments

**Reference ID:** 13 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S004

**Implementation requirements:** Implement local attachment storage and metadata, ownership, size/type limits, content hashing, safe filenames and controlled open/export; no path traversal or executable auto-launch; integrate backup and removal policies later.

**Acceptance criteria:** Attach/read/remove permitted files; record deletion policy and storage consistency defined; failed writes do not leave accessible orphan files; missing/corrupt attachments detected.

**Minimum automated tests:** Test upload/read/hash, invalid names/path traversal, quota, corrupt/missing data, interrupted write and permission checks after stage 42; verify cleanup.

#### Stage 016 — Schema changes

**Reference ID:** 14 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S006, S009, S010, S011, S013, S014, S015

**Implementation requirements:** Provide schema-diff planning and explicit add/rename/remove/type-change rules; distinguish safe and destructive edits; refuse unsupported transformations with reasons; require migration plan for destructive changes.

**Acceptance criteria:** Schema preview identifies data impact; existing values remain valid or change through an explicit migration; incompatible edits fail without changing active schema or records.

**Minimum automated tests:** Test add/rename, narrowed constraints, conversion failure, reference changes, destructive preview and interrupted schema change; verify old schema/data intact.

#### Stage 017 — Data migrations

**Reference ID:** 82 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S016

**Implementation requirements:** Build versioned deterministic migration runner for allowed declarative operations with preflight, checksums, transactionality and migration history; no uploaded SQL/scripts. Support safe retry and explicit unsupported conversion handling.

**Acceptance criteria:** Upgrade populated data using a declared migration; failed migration leaves previous active version intact; duplicate application is prevented; no silent data loss.

**Minimum automated tests:** Migrate representative populated fixtures; inject errors mid-run, replay same migration, tamper checksum, skip versions and reopen; verify history and rollback.

#### Stage 018 — System settings

**Reference ID:** 85 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S002, S003

**Implementation requirements:** Provide validated durable local settings with defaults, scope, change history hooks and safe reset; separate secret storage from ordinary preferences. Settings UI must not depend on Host.

**Acceptance criteria:** Settings survive restart; invalid changes rejected; reset behavior explicit; no credentials exposed; later authorization enforced for administrative settings.

**Minimum automated tests:** Set/read/reset and restart; invalid value, missing version and corrupt storage tests; verify secret redaction and later role denial.

#### Stage 019 — Backup

**Reference ID:** 86 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S015, S017, S018, S025

**Implementation requirements:** Create consistent local backup including database, metadata, installed package state, attachments and required configuration, with versioned manifest/checksums and safe destination selection; exclude secrets unless separately and securely handled. S019 follows S025 so package-state coverage is a real installed-package fixture, not a placeholder or assumed future behavior.

**Acceptance criteria:** Backup can be made while app is active using a consistent snapshot or documented maintenance lock; manifest verifiable; partial backups never reported successful.

**Minimum automated tests:** Backup a populated workspace with at least two installed declarative packages and records while writes occur; validate package manifests, contents and hashes; simulate disk full, cancellation, inaccessible destination and tampering; verify no source modification.

#### Stage 020 — Restore

**Reference ID:** 87 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S019

**Implementation requirements:** Implement offline restore preflight, compatibility/integrity checks, exclusive access, staged replacement and recovery from interrupted restore; preserve original state until replacement verified; handle credential reconfiguration explicitly.

**Acceptance criteria:** Restore into a disposable workspace yields equivalent records, schemas, attachments and package versions; invalid backup cannot overwrite live data; failures recover the original workspace. Restore must not execute or transmit any preserved Host-pending operation.

**Minimum automated tests:** Round-trip backup/restore with installed packages, corrupt manifest, incompatible version, unsafe path, insufficient space and interruption; reopen and compare records/hash and permissions after stage 45; prove Host-pending markers are retained unchanged and not replayed.

### Group B — Application and extension lifecycle

#### Stage 021 — Application creation

**Reference ID:** 77 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S004, S006, S017, S018

**Implementation requirements:** Define declarative extension manifest with stable ID, name, description, version, entry points and owned metadata; provide native create/edit draft workflow and validation; install no executable third-party code.

**Acceptance criteria:** Create a named extension locally containing DocTypes; draft remains separate from installed runtime; duplicate/reserved IDs rejected; no Host approval or connection needed.

**Minimum automated tests:** Create/edit draft and reopen; manifest round-trip, duplicate ID, reserved namespace, malformed definitions and no-network startup tests.

#### Stage 022 — Application versions

**Reference ID:** 81 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S021

**Implementation requirements:** Use immutable release identity, semantic version validation, deterministic manifest/content digest and local version history; separate editable drafts from released snapshots.

**Acceptance criteria:** Released snapshot cannot be silently modified; version comparison and upgrade direction deterministic; installed version and draft clearly identified.

**Minimum automated tests:** Version ordering, invalid versions, identical canonical digest, modified release rejection, draft edit preserves release, restart history.

#### Stage 023 — Extension dependencies

**Reference ID:** 114 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S021, S022

**Implementation requirements:** Declare dependency IDs/version ranges; resolve installed/local package graph deterministically; reject missing, incompatible and cyclic dependencies; no implicit network downloads.

**Acceptance criteria:** Preview provides actionable dependency errors and valid activation order; removal/update cannot break active dependent apps silently.

**Minimum automated tests:** Test chain, diamond, missing and conflicting dependencies, cycles, version ranges and dependent removal preflight.

#### Stage 024 — Version compatibility

**Reference ID:** 115 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S022, S023

**Implementation requirements:** Declare platform API/schema compatibility and dependency ranges; check before preview/install/update; fail closed for unknown capability or unsupported format; preserve older compatible releases.

**Acceptance criteria:** Incompatible package cannot activate or alter data; compatible versions resolve consistently; errors show requirement and detected version.

**Minimum automated tests:** Boundary version ranges, unsupported future schema, unknown capability, malformed package and previously supported package regression.

#### Stage 025 — Application installation

**Reference ID:** 78 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S017, S021, S022, S023, S024

**Implementation requirements:** Implement local bundle import, validation, digest verification, transactional install and activation with a clear package catalog; no Host dependency or executable code; keep draft/install separation.

**Acceptance criteria:** A valid local bundle installs, generates screens and persists across restart; invalid/tampered/dependency-missing bundle leaves previous state unchanged.

**Minimum automated tests:** Export fixture/import/install/open/restart; reject tampering, unsupported content, duplicate version mismatch; inject activation failure and verify rollback.

#### Stage 026 — Application preview

**Reference ID:** 120 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S021, S024, S025

**Implementation requirements:** Render draft/package metadata and generated UI in isolated preview using synthetic or copied disposable records; show compatibility/dependency and migration warnings; disable live writes or side effects.

**Acceptance criteria:** Builder previews app before activation; changes in preview never alter active records, numbering, jobs or settings; exit cleans preview resources.

**Minimum automated tests:** Preview form/list with fixtures; modify preview and compare live DB before/after; attempt side-effect action; invalid package warnings; cleanup after crash.

#### Stage 027 — Sandbox

**Reference ID:** 119 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S020, S025, S026

**Implementation requirements:** Provide separate disposable local test workspace with its own SQLite/files, package state and identity context; explicit test-data copy policy; block real external integrations and cross-workspace writes.

**Acceptance criteria:** Install/update/run test extensions without affecting main workspace; sandbox can reset/delete itself only; preview and acceptance automation can use sandbox.

**Minimum automated tests:** Compare live DB/files before/after sandbox tests; test traversal/cross-scope attempts, reset, failed startup, cleanup and disabled outbound adapters.

#### Stage 028 — Application updates

**Reference ID:** 80 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S017, S019, S020, S022, S023, S024, S025, S027

**Implementation requirements:** Stage new version, preflight dependencies and migration impact, retain recovery point, apply atomic activation/migration; keep installed data and preferences; never silently downgrade.

**Acceptance criteria:** Update populated extension from v1 to v2 with valid migration; failure preserves v1 and records; incompatible or tampered release blocked.

**Minimum automated tests:** Successful upgrade with data, failed migration, dependency incompatibility, crash during activation, repeated same version and rollback recovery.

#### Stage 029 — Update rollback

**Reference ID:** 116 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S020, S022, S028

**Implementation requirements:** Provide safe rollback of release plus compatible data/schema using declared reversible migrations or verified backup; show loss window and refuse unsafe rollback; do not assume replacing metadata restores records.

**Acceptance criteria:** Rollback succeeds on reversible fixture; irreversible case requires explicit recovery path and preserves current state until confirmed; no accidental data loss.

**Minimum automated tests:** Reversible upgrade/rollback; irreversible refusal, missing snapshot, corrupt snapshot, interruption and preserved writes since update behavior.

#### Stage 030 — Data protection on removal

**Reference ID:** 118 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S015, S023, S025, S029

**Implementation requirements:** Define the shared data-retention/purge policy for extension removal: default to disable/retain data; calculate impact on records, attachments and dependent apps; separate explicit export/archive/purge actions and require irreversible confirmation with authorization later. S031 is the application lifecycle UI/orchestrator that invokes this policy; it must not reimplement a second deletion policy.

**Acceptance criteria:** Removing/disable action cannot silently delete business data; impact preview accurate; purge is clearly separate and blocked when dependencies exist.

**Minimum automated tests:** Disable/reinstall preserves data; dependent removal blocked; purge confirmation and failure rollback; attachment retention and archive restore.

#### Stage 031 — Application removal

**Reference ID:** 79 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S023, S025, S030

**Implementation requirements:** Implement disable, uninstall and explicit data disposition in local app manager; remove navigation and runtime access while preserving data by default; manage related metadata and dependencies safely.

**Acceptance criteria:** Uninstalled app no longer runs; retained data reappears on compatible reinstall; dependent apps and other data unaffected.

**Minimum automated tests:** Disable/reactivate/uninstall/reinstall; invalid dependency graph, pending local job handling, explicit purge and restart catalog consistency.

#### Stage 032 — Customization import/export

**Reference ID:** 83 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S006, S022, S024, S025

**Implementation requirements:** Define the shared canonical declarative metadata serializer and package-overlay format used by import/export, templates and cloning. Include IDs, provenance, compatibility and conflict handling; validate before applying; separate business data export. Templates (S035) instantiate a maintained starter definition; cloning (S036) copies a user's existing definition into a new namespace. Neither duplicates package serialization or overlay-application logic.

**Acceptance criteria:** Round-trip compatible customization without mutating base extension; conflicts shown rather than silently overwritten; package reproducible.

**Minimum automated tests:** Export/reimport overlay, compare canonical metadata; conflicting field or label IDs, incompatible base version, tampering and atomic apply failure.

#### Stage 033 — Application extension and inheritance

**Reference ID:** 117 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S023, S028, S032

**Implementation requirements:** Support declarative overlays/extension points to add fields, layouts and permitted rules without modifying upstream packages; define precedence, ownership and conflict resolution across upgrades.

**Acceptance criteria:** Two compatible overlays extend a base safely; conflicts detected; disabling overlay restores base behavior without deleting unrelated data.

**Minimum automated tests:** Overlay add/disable, competing override, upstream upgrade, dependency removal and base digest invariance; reject prohibited override of security rules.

#### Stage 034 — Cross-application integration

**Reference ID:** 84 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S010, S023, S033, S045

**Implementation requirements:** Enable declared cross-app references and shared operations via stable contracts and explicit dependencies; enforce ownership and local transaction boundaries; avoid direct arbitrary access to another app's storage.

**Acceptance criteria:** Two installed apps exchange permitted data/references without core code changes; undeclared or incompatible integration rejected; changes atomic where required.

**Minimum automated tests:** Install two fixture apps; cross-app lookup and transaction; missing dependency, forbidden action, upgrade incompatibility and rollback; test authorized and revoked identities under the completed S045 security model.

#### Stage 035 — Application templates

**Reference ID:** 121 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S021, S025, S032

**Implementation requirements:** Define reusable declarative starter definitions with placeholder labels/IDs and safe defaults; instantiate as independent drafts through S032's canonical serializer; templates contain no private records or secrets by default. Template discovery/selection is distinct from customization overlays.

**Acceptance criteria:** Select template to produce editable draft, validate and install it; source template remains unchanged and instances have distinct identities.

**Minimum automated tests:** Instantiate twice, edit one, compare template unchanged; reject invalid placeholders/dependencies; export/install and restart.

#### Stage 036 — Application cloning

**Reference ID:** 122 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S021, S022, S023, S032, S035

**Implementation requirements:** Clone an existing app definition into a new namespace using S032's canonical serializer, remap internal IDs/references, retain external dependencies explicitly and exclude business data by default; report unsupported mappings. Cloning creates an independent copy; it is not an inheritance/overlay relationship (S033).

**Acceptance criteria:** Cloned app is independently editable/installable without ID collision; references resolve; original package and records unchanged.

**Minimum automated tests:** Clone populated app, compare definitions/references and empty cloned records; install both; external dependency and collision cases; fail atomically.

### Group C — Local security and permissions

#### Stage 037 — Local users

**Reference ID:** 64 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S018, S021

**Implementation requirements:** Extend the single-owner bootstrap from S000 to additional local accounts and lifecycle. Keep immutable IDs, normalized unique usernames and enable/disable. S000 owns first-workspace/first-owner creation; S037 must not create a second bootstrap path. Do not expose non-owner account switching before S039–S045 are complete.

**Acceptance criteria:** Create/disable additional local identities with persisted state; the S000 owner remains uniquely identifiable; second workspace bootstrap is impossible; the last usable owner cannot be removed.

**Minimum automated tests:** Preserve and reopen the S000 owner; create duplicate usernames and a second bootstrap attempt and verify rejection; disable an additional account, reject last-owner removal; restart; rerun authentication tests after S040.

#### Stage 038 — Roles

**Reference ID:** 65 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S037

**Implementation requirements:** Create durable local role definitions and user assignments, least-privilege defaults, reserved owner capabilities and role lifecycle; define grant precedence and no self-escalation.

**Acceptance criteria:** Users may hold multiple roles; reserved role and owner safety constraints enforced; unauthorized assignments denied once enforcement enabled.

**Minimum automated tests:** Create/assign/revoke role; duplicate and reserved role handling; deletion with members, last owner guard; role resolution and persistence.

#### Stage 039 — Authentication and sessions

**Reference ID:** 70 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S037, S038

**Implementation requirements:** Extend the S000 password-verified owner sign-in with local sign-in, lock/logout, session identity, idle/absolute expiry and revocation; no Host transport. Use the vetted verifier contract completed/hardened in S040. S000 owner login is required for standalone operation and remains enabled; non-owner accounts stay unavailable until S037–S045 pass.

**Acceptance criteria:** All sessions derive identity from verified credentials, not caller-supplied IDs; disabled accounts and expired/revoked sessions cannot act; logout clears session state; S000 owner login remains functional.

**Minimum automated tests:** Wrong credentials, disabled user, expiry, logout, restart/session policy, concurrent session changes and attempted identity spoofing; final integrated test after stage 40.

#### Stage 040 — Password protection

**Reference ID:** 72 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S037, S039

**Implementation requirements:** Use vetted adaptive password hashing with unique salts and calibrated cost; no plaintext/reversible passwords; local secure secret handling, rate limiting and safe owner recovery; avoid custom crypto.

**Acceptance criteria:** Stored verifiers cannot be used as plaintext passwords; credentials absent from logs/backups/exports; password change revokes sessions; local auth available only after secure verification.

**Minimum automated tests:** Verify salted distinct hashes, correct/wrong password, rate limiting, change/revoke, redaction and recovery; inspect storage for plaintext; rerun 37–39 tests.

#### Stage 041 — Operation permissions

**Reference ID:** 66 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S038, S039, S040

**Implementation requirements:** Centralize deny-by-default authorization for create/read/update/delete, package lifecycle and privileged actions; apply at trusted local service boundary and not only UI; recheck on every operation.

**Acceptance criteria:** Standard users cannot invoke owner-only operations through UI or direct service calls; role changes take effect immediately; safe bootstrap cannot bypass authorization.

**Minimum automated tests:** Role matrix for all CRUD and lifecycle paths; direct bypass, forged identity, revoked role and anonymous action; retest stages 4,21,25,31.

#### Stage 042 — Record permissions

**Reference ID:** 67 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S010, S038, S041

**Implementation requirements:** Implement declarative record scope/ownership/filter policies in all local query and mutation paths; enforce on related records, counts, exports, search and aggregates; deny unsupported policy definitions.

**Acceptance criteria:** Users see/edit only allowed records; hidden rows cannot be inferred through totals or related selectors; direct IDs cannot bypass policy.

**Minimum automated tests:** Two-role fixtures with disjoint records; list/detail/update/delete/lookup/search/count and import/export denial; relation traversal and rule changes.

#### Stage 043 — Field permissions

**Reference ID:** 68 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S041, S042

**Implementation requirements:** Implement per-field read/create/update rights, secure projections and partial patch validation; no protected values in unauthorized search/sort/filter, cache, logs or exports.

**Acceptance criteria:** Hidden fields absent from unauthorized projections; edits preserve protected data; unauthorized writes rejected rather than ignored; read denial prevents value leakage.

**Minimum automated tests:** Read/write/create matrix; malicious patch, search/sort/filter and export leakage tests; role revocation clears relevant cached projection; child rows and calculations.

#### Stage 044 — UI and report permissions

**Reference ID:** 69 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S041, S042, S043

**Implementation requirements:** Gate navigation, pages, report definitions and execution, dashboard cards and print access using centralized permission checks; UI visibility is convenience, not authorization; extend tests when builders land.

**Acceptance criteria:** Forbidden page/report cannot open via direct navigation or service API; authorized views still obey row/field policy.

**Minimum automated tests:** Role matrix for pages and sample report API; direct route/deep link, report filters and unauthorized columns; repeat full tests after stages 84–92.

#### Stage 045 — Sensitive-data protection

**Reference ID:** 123 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S040, S042, S043, S044

**Implementation requirements:** Define sensitivity classification and masking in local UI/export/logs; distinguish masking from encryption and access control; use OS-protected secret storage and document local machine-admin threat limits.

**Acceptance criteria:** Unauthorized users never receive original sensitive values; masking cannot be reversed via ordinary UI/API/export; secrets not in diagnostics; clear threat model.

**Minimum automated tests:** Attempt leakage via clipboard, logs, errors, export, filters, reports and cached data; authorized access correct; permission changes and backup secret handling.

#### Stage 046 — Audit trail

**Reference ID:** 74 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S039, S041, S045

**Implementation requirements:** Record durable actor, action, target, timestamp, outcome and correlation for security/data/package/admin actions; atomic successful-change audit where appropriate; redact sensitive fields; restrict access and document local tamper limits.

**Acceptance criteria:** Auditable operations generate attributable events; unauthorized attempts recorded safely; ordinary users cannot alter audit through app services; no claim of tamper-proof against OS admin.

**Minimum automated tests:** Create/update/delete, role change, package update and denied request; verify event consistency, rollback semantics, retention and unauthorized audit access.

#### Stage 047 — Record revision history

**Reference ID:** 75 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S042, S043, S046

**Implementation requirements:** Persist revision IDs and bounded change diffs or snapshots for meaningful record changes; keep chronological order, actor and reason; apply current read/field permissions to history; define retention.

**Acceptance criteria:** User can see authorized history for a changed record; no-op changes do not fabricate revisions; hidden fields remain hidden; concurrent stale edits rejected.

**Minimum automated tests:** Create/update/no-op/delete history; same timestamp ordering, failed transaction, permission revocation, retention and stale revision tests.

### Group D — Native visual interfaces

#### Stage 048 — Navigation customization

**Reference ID:** 25 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S021, S025, S041, S044

**Implementation requirements:** Expose metadata-driven native app shell with app catalog, pages, grouping, icons and order; stable route IDs; validate navigation targets and permissions; safe fallback for removed items.

**Acceptance criteria:** Installed app appears in navigation according to metadata; unauthorized pages absent and inaccessible; disabled app removed without restart corruption.

**Minimum automated tests:** Install two apps, reorder/group pages, invalid route/icon, role-denied deep link, uninstall and restart navigation.

#### Stage 049 — List view

**Reference ID:** 20 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S004, S025, S042, S043, S048

**Implementation requirements:** Generate local list views from DocType metadata with configurable columns, pagination and safe empty/loading/error states; use stable row identity and accessibility semantics.

**Acceptance criteria:** Large enough fixture paginates deterministically; only readable fields/records displayed; clicking opens correct detail; state survives expected navigation.

**Minimum automated tests:** Widget and data tests for empty/multiple pages, stable sort ties, hidden field, forbidden row, update/delete refresh and persistence.

#### Stage 050 — Grid view

**Reference ID:** 21 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S011, S043, S049

**Implementation requirements:** Provide configurable tabular grid for records/child rows with column widths/order and controlled editable cells where allowed; preserve typed validation and keyboard navigation.

**Acceptance criteria:** Grid handles bounded datasets and authorized edits; invalid edits do not persist; hidden columns never leak; child changes remain atomic.

**Minimum automated tests:** Edit numeric/text cells, invalid values, protected columns, keyboard focus, row reorder/child save, pagination and reopen preferences.

#### Stage 051 — Form builder

**Reference ID:** 18 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S005, S006, S011, S013, S025, S043, S048

**Implementation requirements:** Provide visual declarative form layout with sections, field order, labels, controls and required/read-only state; bind only allowed fields; support child tables and validation; no arbitrary code.

**Acceptance criteria:** Builder constructs and previews usable forms without code; runtime saves valid data, handles errors and respects permissions; metadata round-trips.

**Minimum automated tests:** Build/edit form, reorder sections, create/edit record, invalid input, hidden field, child rows, calculated value and export/reimport.

#### Stage 052 — Search and filters

**Reference ID:** 22 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S049

**Implementation requirements:** Implement type-aware local search and composable filter conditions using safe parameterized query plans, pagination and permitted fields only; define case/date/null semantics.

**Acceptance criteria:** Search/filter returns correct authorized rows; invalid operators rejected; unreadable fields cannot be searched or used to infer values.

**Minimum automated tests:** Fixtures for text/decimal/date/null/reference filters, AND/OR, injection input, permission denial, pagination and query bounds.

#### Stage 053 — Sorting and grouping

**Reference ID:** 23 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S049, S052

**Implementation requirements:** Allow typed ascending/descending sort, stable tie-breakers and bounded group summaries/counts; define null ordering; grouping subject to record/field access.

**Acceptance criteria:** Sorting deterministic over pagination; group totals match permitted records; hidden fields cannot become sort/group keys.

**Minimum automated tests:** Mixed data and nulls, tied values, multi-sort, group counts, hidden columns and repeat queries; verify stable pagination.

#### Stage 054 — Conditional field visibility

**Reference ID:** 31 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S013, S043, S051

**Implementation requirements:** Add safe declarative visibility/enabled/required conditions referencing allowed fields; define reevaluation and hidden-value behavior; visibility never replaces permission checks.

**Acceptance criteria:** Form responds to changes without scripts; incompatible/cyclic conditions rejected; hidden required fields follow explicit validation policy; protected data not exposed.

**Minimum automated tests:** Toggle conditions, null values, cycles, invalid references, save/reopen and permission leakage attempts; test runtime validation independent of UI.

#### Stage 055 — Custom buttons and actions

**Reference ID:** 32 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S041, S048, S051, S054

**Implementation requirements:** Allow declarative buttons bound to an allowlist of local CRUD/navigation or named registered actions; validate targets and permissions, prevent accidental double execution; extend rule binding after stage 72.

**Acceptance criteria:** Builder configures labeled action without code; unauthorized/malformed action fails; no executable content; repeated click follows action idempotency policy.

**Minimum automated tests:** Widget invoke valid action, direct unauthorized action, unknown action, duplicate clicks and failure feedback; regression with business actions in stage 72.

#### Stage 056 — Page builder

**Reference ID:** 19 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S048, S049, S051, S055

**Implementation requirements:** Build declarative pages from versioned layout containers and supported components with validated bindings; responsive native layout, preview, permissions and bounded nesting; no HTML/Dart injection.

**Acceptance criteria:** Create page combining permitted list/form/text/action components; page persists and can be installed from package; invalid binding fails validation.

**Minimum automated tests:** Compose page, preview and install; resize Windows layout, missing component/binding, excessive nesting and forbidden data source tests.

#### Stage 057 — Drag-and-drop design

**Reference ID:** 33 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S051, S056

**Implementation requirements:** Add native drag/drop and accessible keyboard alternatives for moving components and fields, valid drop zones, undo/cancel and deterministic serialization.

**Acceptance criteria:** Dragging changes intended layout only, persists after save, undo restores previous layout; illegal drop leaves unchanged state.

**Minimum automated tests:** Widget drag/drop across containers, keyboard reorder, cancel, invalid drop, undo, save/reopen and metadata equality checks.

#### Stage 058 — Custom interface design

**Reference ID:** 36 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S043, S056, S057

**Implementation requirements:** Expand supported declarative components and bindings (e.g. text, metric, table, sections, actions), responsive layout and reusable component configuration; define allowlist and unsupported cases.

**Acceptance criteria:** Build multiple distinct native screens without source edits; components obey data permissions and layout constraints; package portability maintained.

**Minimum automated tests:** Construct contrasting fixture pages, responsive sizing, unknown component, malformed binding, permission leakage and package round-trip.

#### Stage 059 — Workspace builder

**Reference ID:** 24 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S048, S056, S058

**Implementation requirements:** Provide local workspaces with configurable navigation, saved views, page shortcuts and dashboard slots; persist user/role preferences within ownership rules; real analytics cards arrive at stage 88.

**Acceptance criteria:** Builder creates role-appropriate workspaces with configured pages; preferences survive restart and do not expose forbidden apps or views.

**Minimum automated tests:** Create/edit workspace, reorder shortcuts, two users with different preferences, forbidden route, missing app, restart and later dashboard regression.

#### Stage 060 — Global search

**Reference ID:** 30 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S048, S052

**Implementation requirements:** Search across authorized installed DocTypes/apps with bounded results, index/update policy and typed result links; respect permission revocation and avoid hidden-field indexing leaks.

**Acceptance criteria:** Search locates eligible records across multiple apps; no inaccessible row or sensitive match appears; stale entries repaired after edits/deletes.

**Minimum automated tests:** Cross-app search, edit/delete index update, hidden field and role denial, index rebuild/reopen, result limit and malformed input.

#### Stage 061 — Appearance customization

**Reference ID:** 34 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S018, S048, S056

**Implementation requirements:** Expose safe theme tokens for accent, typography scale, density and allowed component styling; persist settings; enforce contrast/accessibility and avoid arbitrary styling code.

**Acceptance criteria:** User changes supported appearance settings without breaking layout or readability; reset restores default; packages cannot override security or system controls.

**Minimum automated tests:** Theme token validation, persistence/reset, layout tests at different scales and invalid contrast/unsupported token behavior.

#### Stage 062 — Dark mode

**Reference ID:** 35 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S061

**Implementation requirements:** Provide light/dark/system preference with accessible semantic colors, consistent native screens and print/export unaffected unless explicitly configured.

**Acceptance criteria:** Switch theme without losing state; all representative screens remain readable; preference persists; printed output uses intended print styling.

**Minimum automated tests:** Widget snapshots/assertions for light/dark, contrast checks, theme switch with unsaved form, restart and PDF regression after stage 92.

#### Stage 063 — Kanban view

**Reference ID:** 26 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S049, S055

**Implementation requirements:** Create metadata-defined board grouped by allowed status/enum fields; move cards through validated action/update, respecting permissions and lifecycle; no unsupported arbitrary state edits.

**Acceptance criteria:** Board shows correct columns/cards; permitted drag updates record; rejected transition restores card position; hidden records absent.

**Minimum automated tests:** Board layout, drag valid/invalid, unauthorized card and status field, stale edit, persistence and lifecycle regression after stage 70.

#### Stage 064 — Calendar view

**Reference ID:** 27 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S049, S052

**Implementation requirements:** Provide date/date-time bound native calendar, day/week/month navigation, explicit local timezone semantics and permitted event details; optional editing through validated form.

**Acceptance criteria:** Events appear on correct dates, including boundaries; inaccessible records absent; edits use standard validation and permission checks.

**Minimum automated tests:** Date-only/timezone boundaries, multi-day/empty calendar, role denial, create/update event and restart saved settings.

#### Stage 065 — Gantt view

**Reference ID:** 28 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S049, S064

**Implementation requirements:** Display metadata-bound task timelines using start/end, progress and optional dependency references; validate dates, detect dependency cycles; bounded rendering and no automatic reschedule unless declared.

**Acceptance criteria:** Timeline correctly represents permitted tasks; invalid date range/cycle rejected; edits preserve data rules; no hidden dependency details exposed.

**Minimum automated tests:** Timeline fixtures, overlapping tasks, invalid ranges, cycles, permission denial, resize and authorized edit persistence.

#### Stage 066 — Tree view

**Reference ID:** 29 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S012, S042, S043, S049

**Implementation requirements:** Render hierarchy with expand/collapse, authorized selection and controlled move actions; lazy/bounded traversal; handle inaccessible parent without disclosing it.

**Acceptance criteria:** Users navigate allowed tree nodes; valid move persists; cycle/unauthorized move rejected; missing/inaccessible parents handled safely.

**Minimum automated tests:** Multi-depth tree, lazy load, expand/collapse, move/cycle denial, inaccessible parent and restart.

#### Stage 067 — Bulk record edits

**Reference ID:** 17 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S008, S041, S042, S043, S052

**Implementation requirements:** Provide preview of selected authorized rows and typed patch, explicit all-or-nothing or clearly reported bounded batch policy, revision checks, audit and cancellation; do not bypass ordinary validation.

**Acceptance criteria:** User previews and applies permitted bulk change; unauthorized/invalid rows rejected; failures follow documented transaction semantics and no silent partial writes.

**Minimum automated tests:** Batch valid/invalid, protected fields, stale revision, selection tampering, interruption, audit and rollback.

#### Stage 068 — Data import

**Reference ID:** 11 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S008, S009, S010, S041, S042, S043

**Implementation requirements:** Implement local CSV import with explicit mapping, encoding/delimiter handling, typed parse, preview and row-specific errors; support clear create/update matching and atomic or explicitly chosen batch policy; no external service.

**Acceptance criteria:** Preview exactly matches applied rows and values; duplicate/invalid/unauthorized records handled deterministically; import report reconciles attempted/succeeded/failed; no silent coercion.

**Minimum automated tests:** Quoted CSV, Unicode, BOM, malformed rows, decimal/date/null, duplicates, reference errors, authorization, retry and failure/rollback; test bounded large fixture.

#### Stage 069 — Data export

**Reference ID:** 12 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S052, S053

**Implementation requirements:** Export authorized records and selected fields to local CSV with filter/sort fidelity, correct quoting/encoding and spreadsheet formula-injection mitigation; bounded streaming and safe file handling.

**Acceptance criteria:** Export matches permitted filtered data; hidden fields never appear; output readable by standard spreadsheet tools; failed export does not masquerade as success.

**Minimum automated tests:** Round-trip representative CSV, quotes/newlines/Unicode, injection-like cells, permission denial, disk failure, cancellation and record count match.

### Group E — Business rules, workflows and automation

#### Stage 070 — Document lifecycle

**Reference ID:** 41 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S041, S046, S047, S055

**Implementation requirements:** Provide metadata-declared document states and controlled transitions (e.g. draft, submitted, cancelled, archived) with explicit mutability, revision checks and transactional effects. Avoid built-in assumptions about financial documents.

**Acceptance criteria:** Only allowed transitions succeed; submitted/locked records cannot be changed through unauthorized paths; cancellation and deletion follow policy; state and audit commit together.

**Minimum automated tests:** Test valid/invalid transitions, stale revision, direct write bypass, failed transition rollback, repeated submission and restart; retest Kanban and bulk edits.

#### Stage 071 — Business rules engine

**Reference ID:** 38 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S008, S013, S041, S047, S070

**Implementation requirements:** Implement typed declarative business-rule interpreter with bounded expression and operation catalog; separate validation from mutation, enforce permissions and transactions, reject unknown or unsafe capabilities. No runtime scripts or arbitrary SQL.

**Acceptance criteria:** Builder can define and run a cross-record validation and authorized transactional rule without source changes; rules cannot escape allowed resource scope or execution limits.

**Minimum automated tests:** Test correct/incorrect rule inputs, atomic multi-record effects, malformed expression, recursion/timeout limits, permission denial and deterministic replay.

#### Stage 072 — Conditions and actions

**Reference ID:** 39 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S054, S055, S071

**Implementation requirements:** Provide visual condition/action composer with typed operators, branching, explicit action targets and bounded evaluation; validate rule graph before activation; support useful safe actions (set field, create/update permitted records, show message).

**Acceptance criteria:** No-code author composes a conditional multi-step action; exactly expected branches execute; invalid action/target fails before activation; all effects obey transaction and authorization.

**Minimum automated tests:** Test true/false/null conditions, nested conditions, action order, invalid type/target, failed second action rollback, duplicate action trigger and permission denial.

#### Stage 073 — Events and triggers

**Reference ID:** 43 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S046, S070, S071, S072

**Implementation requirements:** Define local lifecycle event catalog and deterministic before/after hooks; document transactional versus post-commit semantics, deduplication and recursion limits; use durable event records for effects that must survive restart.

**Acceptance criteria:** Configured trigger fires once per intended logical event; aborted writes do not produce committed side effects; nested loops blocked; event ownership and audit attributable.

**Minimum automated tests:** Create/update/transition triggers, duplicate event delivery, rollback, recursive cycle, failure after commit and restart/recovery; verify event correlation.

#### Stage 074 — Automatic data fetching

**Reference ID:** 44 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S010, S013, S042, S043, S071

**Implementation requirements:** Allow declarative lookup/copy of related authorized data into target fields, with explicit refresh timing and snapshot versus live semantics; prevent unauthorized value copying and cyclic dependencies.

**Acceptance criteria:** Selecting a reference populates configured fields correctly; updates follow declared refresh policy; inaccessible source fields cannot leak; historical snapshots remain stable.

**Minimum automated tests:** Test reference selection, missing target, changed source, snapshot/live behavior, nulls, protected source field and dependency cycle.

#### Stage 075 — Automatic actions

**Reference ID:** 42 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S071, S072, S073, S074

**Implementation requirements:** Connect approved rules to local events; define execution identity, idempotency key, bounded retries and failure visibility; support durable post-commit actions where needed; no implicit elevated privilege.

**Acceptance criteria:** A configured automation performs intended local effects once and survives restart; rule failure visible and contained; automation cannot exceed explicitly granted capabilities.

**Minimum automated tests:** Automate create/update with event fixtures; duplicate delivery, crash before/after execution, retry, disabled rule, permission changes and failed transaction.

#### Stage 076 — Workflow builder

**Reference ID:** 37 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S070, S071, S072, S073, S075

**Implementation requirements:** Implement visual no-code state/transition graph with roles, conditions and actions, initial/terminal states, versioning, validation and safe deployment of revised definitions; handle existing in-flight documents explicitly.

**Acceptance criteria:** Author constructs a multi-step workflow, publishes it and executes valid transitions without code; invalid graph, unauthorized or stale transition rejected; existing records retain defined version behavior.

**Minimum automated tests:** Build and run fixture workflow end-to-end; unreachable state, invalid transition, concurrent approval, action failure rollback, version change and restart.

#### Stage 077 — Administrative approvals

**Reference ID:** 40 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S037, S038, S046, S076

**Implementation requirements:** Provide approval/rejection requests, assigned role or user, comments/reasons and durable status; enforce decision authority, separation of duties when configured and duplicate/stale decision protection.

**Acceptance criteria:** A maker/checker flow completes using distinct local accounts; unauthorized self-approval denied if configured; decisions and record state auditable; no Host review required.

**Minimum automated tests:** Test submit/approve/reject, wrong role, self-approval rule, two competing decisions, cancelled request, role revocation and restart.

#### Stage 078 — Background jobs

**Reference ID:** 46 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S018, S046, S073, S075

**Implementation requirements:** Create local durable job queue with explicit job types, states, lease/recovery, cancellation, bounded retries and idempotency; define execution identity and no job execution when app is closed unless separately approved.

**Acceptance criteria:** Queued work is visible, executes reliably while app runs and resumes after crash/restart; retries cannot duplicate business effects; errors and cancellation reported.

**Minimum automated tests:** Enqueue/execute, crash while leased, restart reclaim, duplicate delivery, cancellation, retry exhaustion, privilege revocation and resource bounds.

#### Stage 079 — Task scheduling

**Reference ID:** 45 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S018, S078

**Implementation requirements:** Provide local time-based job definitions (one-time and bounded recurrence), timezone/DST behavior, missed-run policy, pause/resume and duplicate prevention. No OS service installation without explicit approval.

**Acceptance criteria:** Scheduled job runs when eligible while app is running; restart handles missed occurrences per policy; schedule changes/cancellation persist and no duplicate executions occur.

**Minimum automated tests:** Use fake clock for one-time/recurring schedules, DST and missed runs, clock rollback, restart, pause/resume and retry interaction.

#### Stage 080 — Task assignment

**Reference ID:** 47 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S037, S038, S042, S046, S076, S078

**Implementation requirements:** Support local tasks linked to records/workflow, assignee, due date, status and ownership; authorized assignment/reassignment, task list and lifecycle history; no remote delivery.

**Acceptance criteria:** Assigned local user sees only permitted tasks and linked records; completion/reassignment authorized and auditable; deleted/inaccessible linked records handled safely.

**Minimum automated tests:** Assign/reassign/complete, due date, wrong user/role, inaccessible reference, duplicate task creation, restart and filter tests.

#### Stage 081 — Notifications and alerts

**Reference ID:** 48 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S073, S078, S079, S080

**Implementation requirements:** Implement durable in-app notification center for authorized local events and scheduled alerts; unread/read/dismiss state, deduplication and safe deep links; no email/push dependency.

**Acceptance criteria:** Relevant users see permitted alerts; notifications survive restart and do not expose inaccessible record content; duplicates suppressed; revoked access respected.

**Minimum automated tests:** Trigger, schedule, read/dismiss and restart; repeated event, wrong recipient, permission revocation, invalid/deleted target and redacted payload tests.

#### Stage 082 — Multiple currencies

**Reference ID:** 90 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S005, S013, S017, S046

**Implementation requirements:** Provide currency codes, configurable decimal scales, explicit rounding, rate records with effective timestamp/source and stored transaction-rate snapshots; conversion is declarative and deterministic; no automatic external rate fetch.

**Acceptance criteria:** Author builds monetary records with two currencies and historical conversion; rate updates do not change stored historical results unless explicit audited revaluation; missing rates rejected.

**Minimum automated tests:** Exact decimal conversion and rounding, zero/negative/missing rates, rate change and historical snapshot, import/export consistency and calculation regression.

### Group F — Reports, analytics and printing

#### Stage 083 — Data aggregation and analysis

**Reference ID:** 56 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S052, S053, S082

**Implementation requirements:** Implement bounded declarative aggregate query engine (count, sum, min/max, average and permitted grouping/join paths) using typed safe query plans; apply row/field restrictions before aggregation and explicit currency semantics.

**Acceptance criteria:** Authorized aggregates equal independently calculated fixture totals; prohibited fields and cross-currency sums without conversion rejected; large query limits enforced.

**Minimum automated tests:** Fixture totals across groups, nulls, decimal precision, joins, mixed currencies, role-filtered results, injection input and resource limit.

#### Stage 084 — Report builder

**Reference ID:** 52 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S044, S053, S056, S083

**Implementation requirements:** Create native visual report authoring with permitted data source, columns, filters, grouping, aggregates and sort; preview, save, run, version and package definitions; no arbitrary SQL. This is the one shared declarative report definition model.

**Acceptance criteria:** Builder creates a detail and summary report without code; outputs reconcile to fixture truth and respect permissions; report definition round-trips.

**Minimum automated tests:** Build detail/grouped report, compare totals, invalid binding/field, unauthorized export path, save/reopen and install definition.

#### Stage 085 — Custom reports

**Reference ID:** 57 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S058, S084

**Implementation requirements:** Extend S084's shared report definition model with reusable parameters, calculated columns, labels, typed inputs and supported cross-app data relationships; version definitions and validate dependencies. S085 adds declarative composition only and must not introduce a second report engine or executable queries.

**Acceptance criteria:** User creates two different custom reports from metadata and runs them with validated parameters; no changes to core; denied fields cannot enter formula or output.

**Minimum automated tests:** Parameter combinations, invalid values, calculated columns, authorized joins, incompatible dependency, export/reimport and permission regression.

#### Stage 086 — Charts

**Reference ID:** 54 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S058, S083, S084

**Implementation requirements:** Add declarative chart components (bar, line, pie when semantically valid) with permitted datasets, labels, axes and empty/error handling; no unsafe interpolation; bounded points.

**Acceptance criteria:** Chart values match report data; chart configuration is persisted and portable; inaccessible records/fields do not affect unauthorized series.

**Minimum automated tests:** Chart dataset assertions for each chart type, null/empty/negative inputs where supported, too many points, invalid binding, responsive widget and permission checks.

#### Stage 087 — KPIs

**Reference ID:** 55 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S083, S084

**Implementation requirements:** Define declarative metric cards with aggregate, period/filter, format, unit/currency and optional target/comparison; show data freshness and denominator-zero behavior; no invented values.

**Acceptance criteria:** KPI matches independent fixture calculation for selected period and scope; missing/zero denominator displayed explicitly; card does not disclose hidden aggregates.

**Minimum automated tests:** Test period bounds, comparison periods, no data, zero denominator, currency conversion, role-filtered totals and stale/error state.

#### Stage 088 — Dashboard builder

**Reference ID:** 53 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S059, S084, S086, S087

**Implementation requirements:** Provide visual dashboard composition with charts, KPI cards, reports and layout controls; bind allowed filters and data sources, refresh on changes and persist versioned layout; reuse page builder.

**Acceptance criteria:** Builder creates multi-card dashboard with filters; values reconcile to source reports, layout survives restart/export and role restrictions hold.

**Minimum automated tests:** Compose dashboard, change shared filter, compare each card, empty/error handling, hidden data and role-denied report, resize and package round-trip.

#### Stage 089 — Report export

**Reference ID:** 58 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S045, S069, S084, S085

**Implementation requirements:** Export authorized report results with columns, filters, formatting and aggregate semantics preserved; support documented local formats such as CSV, add PDF only through stage 92; protect formulas and file destinations.

**Acceptance criteria:** Exported report matches visible authorized results and totals; restricted metadata absent; success/failure explicit and partial output handled safely.

**Minimum automated tests:** Compare export against report fixture, Unicode/quoting/injection cases, hidden columns, disk error, cancellation, large result bound and PDF regression later.

#### Stage 090 — Print format builder

**Reference ID:** 59 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S043, S051, S058, S084

**Implementation requirements:** Create the shared versioned declarative print-layout model using approved text, field bindings, headers/footers, child tables and page settings; preview against permitted data; no arbitrary template scripts or HTML execution.

**Acceptance criteria:** Builder designs printable document without code, preview reflects authorized values and layout; invalid bindings fail before publication.

**Minimum automated tests:** Build document and table layout, invalid/missing field, long text, hidden field and child row, page size and export/import metadata.

#### Stage 091 — Print templates

**Reference ID:** 61 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S025, S035, S090

**Implementation requirements:** Provide reusable packaged instances of S090 print layouts with placeholders, versioning, defaults per DocType and explicit compatibility; instantiate/edit copies without altering originals. This stage is the template catalog/lifecycle and does not duplicate the visual layout editor or renderer.

**Acceptance criteria:** User selects and customizes reusable template; default selection persists, incompatible template rejected and original remains intact.

**Minimum automated tests:** Instantiate twice, change one, set default, version upgrade, missing binding, permission and package round-trip.

#### Stage 092 — PDF generation

**Reference ID:** 60 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S045, S089, S090, S091

**Implementation requirements:** Render local PDF deterministically from permitted print/report data; support page breaks, repeated table headers, Unicode/font handling and safe file/print operations; never fetch external content implicitly.

**Acceptance criteria:** Generated PDF opens, contains expected authorized text/totals/pages and excludes protected fields; errors leave no misleading success or corrupt output; no human printer test required.

**Minimum automated tests:** Parse generated PDF and compare text/page count; long multi-page table, Unicode, missing font, hidden fields, disk failure and report export integration.

#### Stage 093 — Scheduled reports

**Reference ID:** 62 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S044, S079, S084, S089, S092

**Implementation requirements:** Allow local report schedules, authorized execution identity, format, destination and retention; run only while app is active with missed-run policy; no email delivery in local milestone.

**Acceptance criteria:** Scheduled report generates expected local output once per occurrence; permissions rechecked at execution; failures visible and revoked schedules stop.

**Minimum automated tests:** Fake-clock runs, restart/missed run, duplicate occurrence, revoked access, invalid destination, retry failure and retention.

#### Stage 094 — Advanced analytics

**Reference ID:** 63 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S083, S085, S086, S087, S088

**Implementation requirements:** Expand bounded declarative analytical operations (period comparisons, pivots/cross-tabs, ratios and trends) with explicit definitions and resource limits; document unsupported analyses rather than promise arbitrary BI.

**Acceptance criteria:** Builder produces a pivot and time-period comparison that reconcile to fixture data without code; protected inputs cannot leak via derived output.

**Minimum automated tests:** Pivot totals and missing groups, date periods, zero denominator, mixed currency, protected dimensions, invalid formula, bounded dataset/performance regression.

### Group G — Collaboration and supporting services

#### Stage 095 — Record comments

**Reference ID:** 101 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S037, S042, S043, S046, S047

**Implementation requirements:** Provide local threaded or ordered record comments with actor/time, edit/delete policy and authorization; sanitize text and restrict visibility to permitted record context.

**Acceptance criteria:** Authorized users add/read comments; inaccessible record comments cannot be queried directly; edits/deletes follow policy and history.

**Minimum automated tests:** Create/edit/delete, wrong user, inaccessible record, malicious markup, ordering, restart and record archive behavior.

#### Stage 096 — Internal notes

**Reference ID:** 103 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S046, S095

**Implementation requirements:** Provide explicitly scoped internal notes distinct from ordinary comments, with visibility policy, author, audit and safe text rendering; clarify who may view or export notes.

**Acceptance criteria:** Internal notes stay invisible to users lacking their scope even if they can read the parent record; allowed users can manage notes without source changes.

**Minimum automated tests:** Two-role visibility, direct ID access, export/print/search leakage, edit/delete, role revocation and restart.

#### Stage 097 — User mentions

**Reference ID:** 102 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S037, S081, S095, S096

**Implementation requirements:** Add explicit local user mentions in comments/notes with safe lookup of eligible users and in-app alerts; enforce recipient access to referenced content; avoid notifying disabled or unauthorized users.

**Acceptance criteria:** Mentioned authorized user receives one alert with safe content; unauthorized recipients cannot infer private records; edits do not duplicate alerts unexpectedly.

**Minimum automated tests:** Mention eligible/ineligible/disabled users, duplicate mention, edit, permission revocation, invalid text and notification deduplication.

#### Stage 098 — Document sharing

**Reference ID:** 76 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S038, S041, S042, S043, S046

**Implementation requirements:** Implement explicit local user/role sharing grants on eligible records, with owner/delegation rules, expiry/revoke and read/write distinctions; cannot override immutable restrictions or field permissions; no remote links.

**Acceptance criteria:** A permitted grant gives only intended local access; revocation/expiry removes access immediately; grant cannot escalate privileges or expose restricted fields.

**Minimum automated tests:** Grant/revoke/expire, wrong grantor, read versus write, restricted field, conflicting policy, role changes, direct ID and audit.

#### Stage 099 — Outgoing email

**Reference ID:** 99 · **Strategic class:** Optional · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S078, S081, S108

**Implementation requirements:** implement separately authorized outbound email adapter with secure credential storage, explicit sender/recipient/template rules, queue, retries and deduplication; no implicit network use, never log credentials or message contents unnecessarily.

**Acceptance criteria:** After approval, a configured sandbox mail provider receives exactly intended message with permitted content; disabled adapter cannot send; failures/retries visible.

**Minimum automated tests:** Use fake SMTP/provider and isolated approved test account only; test bad credentials, TLS validation, duplicate send, retry, recipient policy, redaction and no-network default.

#### Stage 100 — Incoming email

**Reference ID:** 100 · **Strategic class:** Optional · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S099, S108

**Implementation requirements:** provide opt-in mailbox adapter and bounded parsing of email/attachments, idempotent ingestion, safe mapping to declared records, quarantine unsafe content, least-privilege credentials; no automatic execution of messages.

**Acceptance criteria:** Authorized mailbox content becomes expected local records once; malformed/unsafe messages quarantined; disabling integration stops reads; no credential leakage.

**Minimum automated tests:** Fake mailbox fixtures, duplicate message, attachment/path abuse, malformed MIME, permission denial, retry/restart, TLS rejection and disabled adapter.

#### Stage 101 — Caching

**Reference ID:** 125 · **Strategic class:** Optional · **Scope:** LOCAL  
**Prerequisites:** S042, S043, S052, S083

**Implementation requirements:** Introduce measured local caching only where justified by profiling; define bounded keys including identity/permissions/schema/data revision, invalidation and safe eviction; never cache unauthorized raw data for reuse by another identity.

**Acceptance criteria:** Cache and uncached paths return identical authorized results; stale or revoked data cannot be served; memory/storage bounded; no correctness tradeoff for speed.

**Minimum automated tests:** Compare cached/uncached results, edit/delete invalidation, role change, package upgrade, restart, eviction and measured representative workload; document baseline and effect.

#### Stage 102 — Languages and translation

**Reference ID:** 89 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S018, S048, S051, S058, S090

**Implementation requirements:** preserve English canonical base strings and stable message keys; implement opt-in declarative translation packages, locale/date/number formatting, fallback and text direction; do not translate identifiers or execute translated text.

**Acceptance criteria:** After approval, a translation package changes user-facing labels and formatting without changing schemas or records; missing translation falls back to English; representative layouts remain usable.

**Minimum automated tests:** Translation import validation, fallback, locale change/restart, Unicode/RTL layout and print, protected fields and unchanged stable identifiers.

### Group H — Future expansion (not authorized in the local milestone)

#### Stage 103 — Two-factor authentication

**Reference ID:** 71 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S039, S040, S045

**Implementation requirements:** add opt-in vetted local TOTP or approved authenticator with secure enrollment, recovery codes, replay protection and rate limiting; define lost-device recovery and never expose seeds.

**Acceptance criteria:** After approval, enrolled user requires valid second factor; recovery works under explicit policy; disabled/revoked factor cannot bypass sign-in; secrets protected.

**Minimum automated tests:** Deterministic clock/TOTP vectors, wrong/expired/replayed token, enrollment cancellation, recovery code one-time use, rate limiting and redaction.

#### Stage 104 — External authentication

**Reference ID:** 73 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S039, S040, S103, S108

**Implementation requirements:** integrate approved identity provider via standard OAuth/OIDC flows with verified issuer/audience/state/nonce/PKCE where applicable; explicit account linking and revocation; no implicit administrator grants.

**Acceptance criteria:** After approval, verified external identity maps only to authorized local account; invalid tokens or linking collisions fail closed; local recovery path documented.

**Minimum automated tests:** Mock identity provider, valid/expired/wrong issuer token, replay/state mismatch, linking collision, provider outage, revocation and privilege denial.

#### Stage 105 — Multiple workspaces and tenancy

**Reference ID:** 88 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S020, S041, S042, S045, S027

**Implementation requirements:** design explicit tenancy/workspace boundaries, separate identity/data/settings/files and backup scopes; choose architecture after local acceptance, with default deny across boundaries. Preserve local sandbox separation; do not add Host automatically.

**Acceptance criteria:** Approved architecture demonstrates two independent workspaces without cross-scope leakage through any supported path; backup/restore cannot target wrong scope silently.

**Minimum automated tests:** Cross-tenant CRUD/query/report/export/search/attachment tests, role spoofing, backup mismatch, switching sessions, cache isolation and recovery.

#### Stage 106 — Distributed synchronization and conflicts

**Reference ID:** 126 · **Strategic class:** Essential · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S003, S047, S078, S105

**Implementation requirements:** only after separate Host/Client architecture approval, design authoritative operation protocol, durable offline queue, stable operation IDs, revision-based conflicts, deterministic receipts and recovery. Local transaction/revision protection is already required by stages 3 and 47.

**Acceptance criteria:** Approved implementation proves disconnected edits, reconnect, no duplicate effects, explicit conflict resolution and crash recovery across independently isolated clients; no silent data loss.

**Minimum automated tests:** Network partition, reordered/duplicate messages, stale revisions, simultaneous writes, revoked identity, crash/restart, migration compatibility and isolated multi-device integration gate.

#### Stage 107 — Real-time updates

**Reference ID:** 49 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S073, S105, S106

**Implementation requirements:** provide authenticated event delivery with bounded subscriptions, reconnection, replay/cursor and permission filtering; do not send protected payloads by default; distinguish event from authoritative record retrieval.

**Acceptance criteria:** Authorized clients refresh affected data after committed change; reconnect catches up or forces safe reload; revoked access stops subscriptions; duplicates harmless.

**Minimum automated tests:** Mock then approved isolated network tests for disconnect/reconnect, replay, out-of-order events, wrong scope, revocation and slow consumer.

#### Stage 108 — External REST API

**Reference ID:** 96 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S041, S042, S043, S045, S046, S105

**Implementation requirements:** design versioned public API with explicit opt-in listener, authentication, authorization, rate limits, input validation, pagination and audit; no arbitrary SQL or reliance on old Host routes as public contract.

**Acceptance criteria:** Approved sandbox client can perform documented permitted operations; unauthorized requests fail closed; API contract stable and no secret leakage; local app still works without API.

**Minimum automated tests:** Contract tests, malformed input, auth bypass, scope/field denial, rate limit, idempotent mutation, TLS/configuration and disabled listener tests.

#### Stage 109 — Webhooks

**Reference ID:** 97 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S073, S078, S108

**Implementation requirements:** opt-in outbound/inbound webhook definitions with signed payload verification, bounded retry/deduplication, endpoint allowlist/SSRF protection, permission filtering and secret rotation.

**Acceptance criteria:** Approved sandbox webhook delivers intended event once logically and verifies inbound authenticity; failure and retry visible; blocked destinations cannot receive data.

**Minimum automated tests:** Mock endpoint, signature/replay, duplicate event, timeout/retry, redirect/private-address policy, protected payload and secret rotation.

#### Stage 110 — External integrations

**Reference ID:** 98 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S108, S109

**Implementation requirements:** define reviewed connector contracts for specific approved external systems with declarative mapping, scoped credentials, bounded operations, failure/reconciliation and explicit user authorization. No third-party executable extensions.

**Acceptance criteria:** A selected approved sandbox integration exchanges expected data with predictable error/retry handling; access limited to declared operations and no hidden network calls.

**Minimum automated tests:** Fake connector then approved sandbox, malformed responses, expired credential, retry/duplicate, unauthorized action, rate limit and reconciliation report.

#### Stage 111 — External data sources

**Reference ID:** 124 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S042, S043, S083, S108, S110

**Implementation requirements:** support explicit read-only external data connectors first, typed schemas, query allowlists, scoped credentials and refresh/failure semantics; no arbitrary remote SQL from extension metadata; writes require separate approval.

**Acceptance criteria:** Authorized external source can feed a report with provenance and freshness; external failure visible; no access outside declared source or implicit write.

**Minimum automated tests:** Mock read-only source, schema change, connection loss, unauthorized table/field, query injection, stale freshness and credential redaction.

#### Stage 112 — Customer and supplier portals

**Reference ID:** 105 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S104, S105, S108

**Implementation requirements:** separately approved external portal surface with limited roles, isolated tenant and record policies, enrollment/session security, safe forms and rate limits; preserve native local workflow.

**Acceptance criteria:** Approved sandbox external user can access only own permitted records/actions; cannot navigate administrative surfaces or infer other records; portal disabled by default.

**Minimum automated tests:** Isolated external identity CRUD matrix, ID enumeration, role escalation, session revoke, form validation, rate limit, CSRF where relevant and audit.

#### Stage 113 — Hosting administration

**Reference ID:** 95 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S105, S106, S108

**Implementation requirements:** define supported deployment topology, service identities, TLS, health monitoring, backup/restore, upgrade/recovery and operations runbook; no automatic production deployment or modification of existing Host before architecture approval.

**Acceptance criteria:** Approved staging deployment installs/upgrades/recovers repeatably, with least privilege, documented recovery limits and health evidence; production remains separately gated.

**Minimum automated tests:** Disposable deployment tests for install/start/stop, certificate rotation, unhealthy service, failed upgrade, backup recovery, privilege and configuration drift.

#### Stage 114 — Application publication

**Reference ID:** 94 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S022, S023, S024, S025, S028, S045, S108

**Implementation requirements:** provide controlled package submission/review/release pipeline with immutable digests, signing/provenance, version and capability validation, revocation and explicit publication approval; preserve local bundle use.

**Acceptance criteria:** An approved staging release is verifiable and immutable; tampered/revoked/unreviewed package cannot activate through publication path; author data and secrets excluded.

**Minimum automated tests:** Submit/review/reject/release fixture, signature/digest tamper, dependency conflict, revocation, retry and unauthorized publication.

#### Stage 115 — Marketplace

**Reference ID:** 93 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S025, S028, S030, S114

**Implementation requirements:** design catalog/discovery and approved installation of reviewed declarative packages, compatibility, version history, revocation and seller governance; payments/licensing require distinct approved scope.

**Acceptance criteria:** Approved test marketplace lists and installs only eligible reviewed versions; unauthorized/tampered listing blocked; update/removal preserve local records; offline local app independent.

**Minimum automated tests:** Catalog search/filter, install/update/revoke, incompatible version, offline fallback, malicious listing, unauthorized publisher and recovery; test payments only if explicitly approved.

#### Stage 116 — AI assistant

**Reference ID:** 107 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S045, S058, S071, S084

**Implementation requirements:** create opt-in AI assistant with scoped context, explicit data-sharing disclosure, user approval for mutations, cost/token limits and safe tool permissions; never allow unrestricted DB access or direct model-driven code execution.

**Acceptance criteria:** Approved assistant answers from permitted context and proposes actions without silently mutating data; declined action makes no changes; sensitive data and costs controlled.

**Minimum automated tests:** Mock model for prompt injection, hidden data, unauthorized tool call, budget exhaustion, decline/approve, provider error and offline fallback.

#### Stage 117 — AI-generated data models

**Reference ID:** 108 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S004, S005, S008, S016, S026, S116

**Implementation requirements:** convert natural-language intent into validated declarative DocType/field/relationship draft using bounded schema and preview; prohibit automatic destructive migrations and raw executable output.

**Acceptance criteria:** Assistant produces installable draft for defined use case after review; invalid/unsafe model output rejected; live schema unchanged until approved normal activation.

**Minimum automated tests:** Mock outputs valid/invalid metadata, unknown field type, cyclic relation, destructive proposal, prompt injection, preview isolation and deterministic package validation.

#### Stage 118 — AI-generated interfaces

**Reference ID:** 109 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S051, S056, S057, S058, S116, S117

**Implementation requirements:** generate declarative page/form/view draft using existing component allowlist and permission-filtered metadata; preview and edit before activation; no arbitrary frontend code.

**Acceptance criteria:** Generated interface is editable and renders using existing native runtime; malformed or unauthorized binding rejected; no direct live layout change without approval.

**Minimum automated tests:** Valid/invalid component graphs, missing/protected field binding, excessive nesting, preview/no-live-change, package round-trip and malicious output.

#### Stage 119 — AI-generated workflows

**Reference ID:** 110 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S071, S072, S076, S077, S116, S117

**Implementation requirements:** translate user process description into draft workflow/rule graph with explicit actors, conditions, effects and review; validate permissions, cycles and transaction semantics; never execute generated workflow automatically.

**Acceptance criteria:** Generated draft passes normal workflow validation and executes only after approved deployment; unsafe or ambiguous steps require correction rather than invented privileges.

**Minimum automated tests:** Valid workflow fixture, unknown action, unreachable state, privilege escalation, recursive rule, declined activation and sandbox execution tests.

#### Stage 120 — Conversational app customization

**Reference ID:** 111 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S032, S033, S116, S117, S118, S119

**Implementation requirements:** provide versioned conversational changes as explicit metadata diffs, explain impact, support iterative preview/undo and approvals; retain history and enforce normal migrations/dependencies.

**Acceptance criteria:** User can propose, revise, approve or discard changes across data/UI/workflow; original active app unchanged until approved release; rollback follows stage 29.

**Minimum automated tests:** Multi-turn mock changes, conflict with current draft, rejected proposal, undo, incompatible dependency, destructive migration and permission denial.

#### Stage 121 — Multiple AI model providers

**Reference ID:** 113 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S116

**Implementation requirements:** implement provider abstraction with configurable approved models, capability negotiation, secure credentials, per-provider privacy/cost limits and explicit selection; no automatic silent fallback sending private data elsewhere.

**Acceptance criteria:** Two mock providers can support the same safe structured contract; unsupported capabilities and failures handled; switching provider respects user consent and budget.

**Minimum automated tests:** Provider contract tests, capability mismatch, timeout, rate limit, credential redaction, cost accounting and no-unapproved-fallback test.

#### Stage 122 — AI agents

**Reference ID:** 112 · **Strategic class:** Strategically deferred · **Scope:** DEFERRED — DO NOT EXECUTE IN LOCAL MILESTONE  
**Prerequisites:** S075, S078, S116, S119, S120, S121

**Implementation requirements:** design bounded task agents using approved tools/actions only, explicit execution plan, authorization, human confirmation for consequential actions, durable task state, cost/time limits and stop controls. No autonomous unrestricted access.

**Acceptance criteria:** Approved sandbox agent completes a defined administrative task within limits, pauses for required approval, stops safely and produces auditable effects; no arbitrary code or unauthorized action.

**Minimum automated tests:** Mock agent task, prompt injection, unauthorized tool, budget/step limit, cancellation, restart/recovery, duplicate execution, approval denial and full audit trail.

## 7. Local milestone exit and owner acceptance (not additional capability stages)

### Automated release-candidate gate — Codex

Verification execution follows [the deferred and batched policy](docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md). After all 99 authorized local stages (IDs 1–98 and 101) are implemented, resolve cross-stage regression obligations in the owner-authorized final acceptance process. Run the comprehensive local regression suite and isolated offline startup; run native Windows Release and payload checks only at final application completion with explicit authorization. Twenty-capability development waves are explicitly authorized mission boundaries, never automatic verification triggers; the final release-candidate gate remains separately mandatory. Verify that no mandatory local path requires Host, PostgreSQL, internet access, remote approval, pairing or synchronization. Cover backup/restore, upgrade/rollback, package removal/retention, local accounts/roles, report permission and transaction recovery end-to-end across fixture extensions. Use no real customer/production data or manual owner engineering action. Record exact build, revision, repeatable commands and limitations. Produce a standalone Windows release candidate only when packaging is authorized and installation/uninstallation checks pass on isolated data. Installer success alone is not platform acceptance; never use the owner's real workspace as a destructive fixture.

Codex writes declarative synthetic test fixtures during development; Coordinator executes supported surgical checks via authorized GitHub Actions after task delivery, and Lead coordinates integrated verification and deferred checks at wave end. Do not prebuild the owner's commercial applications or hardcode their behavior. The owner has explicitly reserved human interaction and final usability testing for the last phase.

### Independent Quality & Release Certification Gate (mandatory internal gate)

**Owner decision — 2026-12-13. Status: PLANNED / NOT_RUN.** Complete this gate after Beta feedback closure, VAUS (if separately authorized and included in the intended release), and all other approved release-scope functionality, before final release-candidate verification, owner acceptance and any commercial production release. This is an additional quality gate, not a capability stage, external certification, or authorization to start deferred development. Existing roadmap IDs, scope, acceptance requirements and test authorization rules remain unchanged. Do not defer a confirmed material security, data-integrity or development-blocking defect merely because this gate is scheduled late.

**Independent audit:** assign reviewers who did not implement the audited changes where feasible. Pin the exact published main revision and intended Windows release scope, record tool versions and configurations, and use read-only inspection plus explicitly owner-authorized isolated GitHub Actions runs with synthetic fixtures. No source repairs during the measurement pass. Retain raw logs, metrics, scope/exclusions, reproducible commands and evidence links. Missing measurements are UNKNOWN, not PASS. No new dependencies, builds, tests or workflow execution are authorized by this planning entry alone.

Produce two separate evidence-based reports:
- **SIG-inspired maintainability assessment:** size, duplication, unit complexity, unit size and interfaces, module coupling, component balance/independence and architecture; identify technical debt and hotspots. Use the published SIG methodology as guidance; no official SIG stars or benchmark claims without the licensed/calibrated assessment.
- **ISO/IEC 25010:2023 product quality assessment:** functional suitability, performance efficiency, compatibility, interaction capability, reliability, security, maintainability, flexibility and safety. Define measurable, release-specific acceptance thresholds before running the audit. Record each applicable characteristic, evidence, results and justified non-applicability. No claim of official ISO certification.

**Measurement plan:** verify tool support, licenses and pinned versions before adoption. Candidate tools: Dart/Flutter analyzer, Dart-compatible duplication and complexity analyzers (PMD CPD or Lizard only if support is demonstrated), Flutter/Dart coverage, OSV-Scanner, Gitleaks, and reproducible native Windows benchmarks. Include dependency/license inventory, security review and authorized penetration testing, role and field isolation, secret handling, data-at-rest protection, financial arithmetic/rounding, migration/rollback, backup/restore and interruption recovery, installation/update/uninstallation, accessibility and usability. Measure code/branch coverage where supported, startup, CPU, peak memory, disk usage, latency and throughput for record operations, search, reports and export. Use deterministic datasets of 1,000, 10,000, 100,000 and 1,000,000 records where applicable; explicitly distinguish supported workload targets from stress probes and record failures, timeouts and configured bounds rather than assuming all workloads must pass.

**Preliminary audit risk register (2026-12-13; historical source `37bd15ac55c069f90a77ca1e6f84a4780ba23714`):** revalidate on the final candidate. The sampled code showed a 10,000 scoped-candidate limit before filtering in record queries; a 999-row processing limit in the inspected report path; CSV limits of 1,000 rows, 9 columns and 4 MiB; PDF limit of 10 MiB; large central files (LocalExtensionStore ~10,260 lines/82 imports, LocalRecordRepository ~8,973 lines, ExtensionDetailsPage ~5,202 lines); full-file reads for backup hashing; snapshot write-lock duration; data-at-rest encryption not demonstrated; and code coverage and performance not yet measured. These are review inputs, not a claim of proven runtime failure, vulnerability or an official quality score. See [record query](packages/ventio_native_client/lib/src/records/local_record_repository.dart), [report service](packages/ventio_native_client/lib/src/platform/applications/local_sample_report_service.dart), [CSV export](packages/ventio_native_client/lib/src/platform/applications/stage089_report_csv_export_service.dart), [PDF export](packages/ventio_native_client/lib/src/platform/applications/stage092_pdf_file_service.dart) and [backup service](packages/ventio_native_client/lib/src/platform/backup/local_workspace_backup_service.dart).

**Closure:** publish prioritized findings with severity, evidence, impact, recommended remediation and acceptance criteria. Obtain separate owner authorization for a consolidated remediation plan, preserve existing behavior/security and tests, then independently retest affected findings and run the separately authorized final regression on the repaired revision. No unresolved critical/high release-blocking issue, silent data loss, authorization bypass or unverified mandatory quality gate may be treated as accepted. Document residual non-blocking risks and obtain explicit owner acceptance. Only the owner may authorize commercial release after all mandatory gates and human acceptance are complete. Any external SIG assessment or formal certification remains a separate future decision.

### Owner acceptance and first real extensions

Only after the Independent Quality & Release Certification Gate and the automated release-candidate gate, the owner performs the final human tests. No claim of human usability, real-world accounting correctness or production readiness before this step. Suggested acceptance exercises (examples, not mandatory product modules or new capability stages):

| Extension created by the owner using only the platform | What it should exercise |
|---|---|
| Inventory | Items, warehouses, relationships, stock movements, child rows, controlled updates, reports and audit. |
| Sales/invoicing | Customers, products, invoices, calculated totals, multi-currency snapshots, numbering, approval and PDF printing. |
| Human resources | Employee records, sensitive fields, roles, leave request workflow, task assignment and reports. |
| Cross-application exercise | Share item/customer references with explicit dependencies, install/update a package, check data preservation and role boundaries. |

The owner chooses the actual extensions and data; the examples do not establish legal/accounting certification. Acceptance should demonstrate creating definitions, forms, pages, workflows, reports, installing packages, running the applications, creating and modifying sample records, restarting, updating an extension and verifying retained data, permissions and exports. If a real extension cannot be built without changing trusted core source, record the missing generalized platform capability as a roadmap gap; do not hardcode the particular extension. Correct the gap only through an owner-authorized change to the existing stage or a separately approved roadmap revision.

### Future expansion gate

The owner decides whether the standalone platform is mature enough. Only then may distributed Host/Client, multi-workspace deployment, external integrations, marketplace and AI enter a separately approved planning/execution scope. Earlier Host code is evidence and a potential source of reusable components, not an instruction to deploy it as-is. Reassess identity, security, synchronization, versioning and migration architecture against the mature local runtime first.

## 8. Roadmap revision history and reference integrity

| Version | Date | Authorization | Changes |
|---|---|---|---|
| 1.5 | 2026-12-13 | Project owner: mandatory independent pre-release quality audit | Added separate SIG-inspired and ISO/IEC 25010:2023 assessments, measurement plan, preliminary audit risk register, remediation and re-verification gate before commercial release. No capability ID, scope or execution authorization changed. |
| 1.4 | 2026-12-01 | Project owner: VADS 2.0 wave-based development | 20 local capabilities per dependency-ordered wave (smaller tail/justified boundary), delegated GitHub-only surgical checks and repairs, Lead review then comprehensive wave gate; current HOME gate unchanged. No capability ID, scope, requirement, acceptance criterion, dependency or execution order changed. |
| 1.3 | 2026-11-30 | Project owner: architectural direction and deferred/batched verification | Separate continuous implementation/test authoring from authorized major acceptance batches; targeted root-cause retesting and final consolidated verification. No automatic CI or intermediate Release. Refactoring checkpoints are not capabilities; no capability ID, scope, requirement, acceptance criterion, dependency or execution order changed. |
| 1.1 | 2026-11-28 | Project owner authorized Stage 000 preparation and roadmap corrections; this does not authorize S001–S122 | Added mandatory Stage 000 without a capability/reference ID; corrected S001 dependency and local ordering; moved S019–S020 after S025 and S034 after its S045 authorization dependency; added missing S014, S028 and S045 dependencies; separated S067/S068 and S068/S069; clarified shared package, removal, report and print models; aligned S037/S039 with the S000 owner; added assertion traceability, measurable fixture rules and owner-only human acceptance. No capability or reference was removed, renumbered, reclassified or deferred differently. |
| 1.0 | 2026-11-28 | Original 122-capability proposal | Initial 122-stage capability and reference baseline. |

All stage IDs and reference IDs remain immutable. This revision adds no new capability-stage reference; S000 is only a preparatory prerequisite.

The following four original reference IDs are excluded from the 122-stage roadmap: 50 (traditional Client Scripts), 51 (traditional Server Scripts), 104 (general-purpose website builder), 106 (general-purpose web forms). Future authorized portals do not automatically authorize a general website/form builder. The roadmap is a capability baseline, not a claim that any competitor's feature list is complete. Do not infer missing features from numbering gaps.

All stage IDs and reference IDs are immutable after adoption. New findings can refine requirements, split internal tasks within a stage, or propose additions/removals only by documented owner-approved revision. Never renumber or silently remove a stage. Track every capability's evidence and distinguish execution scope from strategic class.

### Reference index (original reference ID → stage)

| Ref | Stage | Capability | Strategic class | Execution scope |
|---:|---:|---|---|---|
| 1 | 004 | DocType creation | Essential | Local |
| 2 | 006 | Custom fields | Essential | Local |
| 3 | 005 | Field types | Essential | Local |
| 4 | 010 | Relationships | Essential | Local |
| 5 | 011 | Child tables | Essential | Local |
| 6 | 013 | Calculations | Essential | Local |
| 7 | 008 | Data validation | Essential | Local |
| 8 | 007 | Default values | Essential | Local |
| 9 | 014 | Automatic numbering | Essential | Local |
| 10 | 009 | Constraints and uniqueness | Essential | Local |
| 11 | 068 | Data import | Essential | Local |
| 12 | 069 | Data export | Essential | Local |
| 13 | 015 | Files and attachments | Essential | Local |
| 14 | 016 | Schema changes | Essential | Local |
| 15 | 003 | Safe database transactions | Essential | Local |
| 16 | 012 | Hierarchical data | Essential | Local |
| 17 | 067 | Bulk record edits | Essential | Local |
| 18 | 051 | Form builder | Essential | Local |
| 19 | 056 | Page builder | Essential | Local |
| 20 | 049 | List view | Essential | Local |
| 21 | 050 | Grid view | Essential | Local |
| 22 | 052 | Search and filters | Essential | Local |
| 23 | 053 | Sorting and grouping | Essential | Local |
| 24 | 059 | Workspace builder | Essential | Local |
| 25 | 048 | Navigation customization | Essential | Local |
| 26 | 063 | Kanban view | Optional | Local |
| 27 | 064 | Calendar view | Optional | Local |
| 28 | 065 | Gantt view | Optional | Local |
| 29 | 066 | Tree view | Optional | Local |
| 30 | 060 | Global search | Essential | Local |
| 31 | 054 | Conditional field visibility | Essential | Local |
| 32 | 055 | Custom buttons and actions | Essential | Local |
| 33 | 057 | Drag-and-drop design | Essential | Local |
| 34 | 061 | Appearance customization | Optional | Local |
| 35 | 062 | Dark mode | Optional | Local |
| 36 | 058 | Custom interface design | Essential | Local |
| 37 | 076 | Workflow builder | Essential | Local |
| 38 | 071 | Business rules engine | Essential | Local |
| 39 | 072 | Conditions and actions | Essential | Local |
| 40 | 077 | Administrative approvals | Essential | Local |
| 41 | 070 | Document lifecycle | Essential | Local |
| 42 | 075 | Automatic actions | Essential | Local |
| 43 | 073 | Events and triggers | Essential | Local |
| 44 | 074 | Automatic data fetching | Essential | Local |
| 45 | 079 | Task scheduling | Essential | Local |
| 46 | 078 | Background jobs | Essential | Local |
| 47 | 080 | Task assignment | Optional | Local |
| 48 | 081 | Notifications and alerts | Essential | Local |
| 49 | 107 | Real-time updates | Strategically deferred | Deferred |
| 52 | 084 | Report builder | Essential | Local |
| 53 | 088 | Dashboard builder | Essential | Local |
| 54 | 086 | Charts | Essential | Local |
| 55 | 087 | KPIs | Essential | Local |
| 56 | 083 | Data aggregation and analysis | Essential | Local |
| 57 | 085 | Custom reports | Essential | Local |
| 58 | 089 | Report export | Essential | Local |
| 59 | 090 | Print format builder | Essential | Local |
| 60 | 092 | PDF generation | Essential | Local |
| 61 | 091 | Print templates | Essential | Local |
| 62 | 093 | Scheduled reports | Optional | Local |
| 63 | 094 | Advanced analytics | Optional | Local |
| 64 | 037 | Local users | Essential | Local |
| 65 | 038 | Roles | Essential | Local |
| 66 | 041 | Operation permissions | Essential | Local |
| 67 | 042 | Record permissions | Essential | Local |
| 68 | 043 | Field permissions | Essential | Local |
| 69 | 044 | UI and report permissions | Essential | Local |
| 70 | 039 | Authentication and sessions | Essential | Local |
| 71 | 103 | Two-factor authentication | Strategically deferred | Deferred |
| 72 | 040 | Password protection | Essential | Local |
| 73 | 104 | External authentication | Strategically deferred | Deferred |
| 74 | 046 | Audit trail | Essential | Local |
| 75 | 047 | Record revision history | Essential | Local |
| 76 | 098 | Document sharing | Optional | Local |
| 77 | 021 | Application creation | Essential | Local |
| 78 | 025 | Application installation | Essential | Local |
| 79 | 031 | Application removal | Essential | Local |
| 80 | 028 | Application updates | Essential | Local |
| 81 | 022 | Application versions | Essential | Local |
| 82 | 017 | Data migrations | Essential | Local |
| 83 | 032 | Customization import/export | Essential | Local |
| 84 | 034 | Cross-application integration | Essential | Local |
| 85 | 018 | System settings | Essential | Local |
| 86 | 019 | Backup | Essential | Local |
| 87 | 020 | Restore | Essential | Local |
| 88 | 105 | Multiple workspaces and tenancy | Strategically deferred | Deferred |
| 89 | 102 | Languages and translation | Strategically deferred | Deferred |
| 90 | 082 | Multiple currencies | Essential | Local |
| 91 | 002 | Diagnostics and error logs | Essential | Local |
| 92 | 001 | Automated tests | Essential | Local |
| 93 | 115 | Marketplace | Strategically deferred | Deferred |
| 94 | 114 | Application publication | Strategically deferred | Deferred |
| 95 | 113 | Hosting administration | Strategically deferred | Deferred |
| 96 | 108 | External REST API | Strategically deferred | Deferred |
| 97 | 109 | Webhooks | Strategically deferred | Deferred |
| 98 | 110 | External integrations | Strategically deferred | Deferred |
| 99 | 099 | Outgoing email | Optional | Deferred |
| 100 | 100 | Incoming email | Optional | Deferred |
| 101 | 095 | Record comments | Optional | Local |
| 102 | 097 | User mentions | Optional | Local |
| 103 | 096 | Internal notes | Optional | Local |
| 105 | 112 | Customer and supplier portals | Strategically deferred | Deferred |
| 107 | 116 | AI assistant | Strategically deferred | Deferred |
| 108 | 117 | AI-generated data models | Strategically deferred | Deferred |
| 109 | 118 | AI-generated interfaces | Strategically deferred | Deferred |
| 110 | 119 | AI-generated workflows | Strategically deferred | Deferred |
| 111 | 120 | Conversational app customization | Strategically deferred | Deferred |
| 112 | 122 | AI agents | Strategically deferred | Deferred |
| 113 | 121 | Multiple AI model providers | Strategically deferred | Deferred |
| 114 | 023 | Extension dependencies | Essential | Local |
| 115 | 024 | Version compatibility | Essential | Local |
| 116 | 029 | Update rollback | Essential | Local |
| 117 | 033 | Application extension and inheritance | Essential | Local |
| 118 | 030 | Data protection on removal | Essential | Local |
| 119 | 027 | Sandbox | Essential | Local |
| 120 | 026 | Application preview | Essential | Local |
| 121 | 035 | Application templates | Optional | Local |
| 122 | 036 | Application cloning | Optional | Local |
| 123 | 045 | Sensitive-data protection | Essential | Local |
| 124 | 111 | External data sources | Strategically deferred | Deferred |
| 125 | 101 | Caching | Optional | Local |
| 126 | 106 | Distributed synchronization and conflicts | Essential | Deferred |

## 9. First instruction to Codex after owner adoption

Read this entire roadmap and the existing `Progress.html`. Verify that the checkout is the intended Ventio repository and branch, and report the current commit and working tree without modifying unrelated files. Treat this file as the capability contract. Inventory relevant local code and existing evidence for the first assigned stage. Update the progress record with its baseline, gaps, prerequisites and automated acceptance plan. Start implementation only for the stage(s) the owner explicitly authorizes; do not begin future stages or involve the owner in manual testing. Do not claim a capability is complete merely because an existing implementation or previous passing test exists. Preserve historical Host/Client code without developing or running it as a dependency of the standalone application.

**End of Roadmap 122.**
