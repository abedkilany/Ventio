# Ventio Architecture Charter and Code Organization Standard

**Status:** Owner-approved design direction, 2026-11-30. The R001–R002 structural blueprint has been approved for the R003 sequence, subject to the C0 design gate and [binding lead decisions](07_LEAD_REVIEW_AND_APPROVAL.md); exact internal contracts are not yet frozen. This charter sets constraints for the upcoming architecture audit and all subsequent development; it does not assert that the current source already satisfies them.

## 1. Objective

Build a maintainable, understandable, extensible and documented platform in which new capabilities generally change a bounded module rather than unrelated shared code. Enable concurrent development where dependency and ownership boundaries allow it. Reduce structural coupling, not simply line counts. No architecture can guarantee that future refactoring will never be necessary; prefer incremental, localized evolution.

Adopt a pragmatic modular monolith: one native Flutter/Dart Windows application, one authoritative SQLite workspace, a single composition root, clear feature boundaries, and explicit inter-module contracts. Preserve the existing standalone/deferred distributed boundary described in the roadmap and standalone architecture. Do not introduce microservices, extra databases, frameworks, packages or dependencies merely to organize code.

## 2. Module and layer principles

- Organize primarily around cohesive responsibilities and bounded domains, not a global dumping ground of controllers, services, helpers or models. Domain logic, application use cases, infrastructure and UI may be separated where their responsibilities warrant it; do not impose empty four-layer directories on trivial features.
- Each module owns its implementation and exposes a small documented interface for other modules. Consumers depend on that interface, not internal files, hidden mutable state or private database tables. Use simple functions/classes and existing language features where sufficient; add abstraction only for a real boundary.
- Dependency direction must be explicit and acyclic. Pure Core contracts/metadata/validation must not depend on Flutter, native storage, application UI or Host. Domain/application rules must not depend on presentation or infrastructure implementation details. Infrastructure implements storage and platform boundaries; UI calls application services and presents results, not SQL or security policy. Compose concrete implementations at a documented application entry/composition boundary.
- A shared module is not a shortcut for arbitrary coupling. Move only genuinely shared, stable concepts into shared contracts/services. Prefer local ownership over premature generalization. No new service-locator/global singleton dependency web or duplicated business rules.
- SQLite lifecycle, schema version, migration ordering, transaction ownership and authorization remain centrally coordinated. A use case spanning modules must retain its existing atomic transaction, constraints and rollback semantics. Do not split one atomic write into independent commits just to achieve modularity. Use parameterized SQL and existing data/security protections.
- Keep builder, preview, runtime, import/export and installed application metadata semantics consistent. No duplicated or divergent validation, authorization, calculations or lifecycle logic. Preserve standalone local authority and keep Host-only paths isolated and inert in normal standalone startup.
- Preserve public interfaces, export/import paths where consumers depend on them, serialized identifiers/keys, database names/schema versions, package formats, migrations, error codes, observable UI behavior and compatibility. Prefer narrow compatibility facades/re-exports during extraction; do not proliferate permanent duplicate implementations. Do not replace an import with an unrestricted cross-module dependency.
- Dart `part` files share a library and private scope: splitting a file into more parts alone is not modular independence. Use parts only for a justified cohesive library (including existing tooling needs); identify boundaries that warrant separate libraries, explicit typed contracts and independent tests. Do not make private state globally public merely to allow extraction.

## 3. Candidate responsibility map (to validate against the real dependency graph)

The following is a planning vocabulary, not a mandatory directory tree or permission to implement future stages: Data Engine; Schema Management; Application Lifecycle; Identity; Security; Builder; Runtime; Automation; Reporting; Printing; Storage/Recovery/Attachments; Collaboration; Localization; application shell/navigation; preserved Legacy Host. The architect must reconcile overlaps, actual package exports, ownership and dependencies and propose the smallest useful structure.

Start with the existing `ventio_core` and `ventio_native_client` package boundaries. Preserve `ventio_host`, `ventio_host_api`, `ventio_postgres` and their public contracts. Distinguish product modules already implemented from future capabilities; no speculative empty implementation, extra packages or directories purely to reserve names.

## 4. File and code standards

- A file should have a coherent purpose and predictable name. Follow Dart conventions (lowercase snake_case filenames; descriptive type/member names); group closely related types and small helpers where useful. No universal maximum line count or automatic split by line count. Very large files and unrelated responsibilities require review, not a mechanical quota.
- Keep public APIs discoverable through intentional exports; minimize broad imports, avoid cycles and unnecessary visibility changes. Use consistent module-relative or package import conventions as justified by the blueprint. Preserve stable identifiers and English source/UI message keys.
- Prefer explicit typed inputs/outputs, small cohesive operations, one source of truth, minimal side effects, and documented invariants and failure behavior. Comment *why* and security/transaction assumptions, not obvious syntax. Use existing utilities instead of duplicating them. Avoid gratuitous wrapper chains, generic abstractions and speculative extensibility.
- Match tests to their owned modules/behavior while keeping cross-module integration fixtures where necessary. Preserve assertion IDs, meaningful assertions, fixtures, path-based runner references and public test contracts; adjust import paths for structural moves without weakening assertions. Write new architecture/compatibility tests for real boundaries, not test-count targets.
- Keep historical evidence and release scripts intact. Update affected documentation and future commands when files move. Use English technical documentation; preserve Arabic RTL central dashboard and existing language checks.

## 5. Ownership and change management

- Every module has one responsible worker/owner per work package. The lead owns shared contracts, composition, schema/migration ordering, integration and central dashboard. Define allowed paths and exceptions before launching parallel work. Shared-file edits require explicit coordination; no two workers independently redesign the same API.
- Work from an exact approved baseline on isolated branches/worktrees. Review dependency direction, public API and data compatibility impact, preserve source history and commit coherent structural units. Independent developers may continue ready work while Coordinator runs authorized wave task checks; do not bypass hard prerequisites. No direct uncoordinated main edits, force-push or branch protection bypass.
- Document consequential design decisions, alternatives, rationale, compatibility impact and affected modules/tests in the blueprint or an ADR. Later features extend an existing module or add a justified new one; do not restructure unrelated modules on every change. Escalate only real cross-boundary decisions.

## 6. Acceptance of the refactor

This is structural refactoring, not a product feature mission: preserve existing behavior, security, persistence, migrations, dependencies, UI, contracts and all tests. Do not fix unrelated scope gaps by silently changing behavior during the move. Record existing gaps separately. Prepare architectural assertions (dependency direction/cycles, permitted imports, API/contract compatibility, fixture preservation) and required existing runtime regressions. For the historical R001–R006 structural mission, preserve its authorized deferred gate. For future VADS 2.0 waves follow the controlling wave verification policy: all roles author tests without any execution throughout wave development; Lead reviews the entire integrated wave and explicitly releases one consolidated GitHub-first verification batch, followed only by isolated failure repairs and focused retests. No automatic CI. Do not claim verified equivalence before actual evidence.

See [refactoring mission](REFACTORING_PLAN.md), [verification policy](../verification/LOCAL_STAGE_VERIFICATION_POLICY.md), [roadmap](../../VENTIO_ROADMAP.md), and [repository instructions](../../AGENTS.md).
