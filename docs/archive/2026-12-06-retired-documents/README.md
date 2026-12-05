# Ventio

Ventio is a native English-first platform for creating and running declarative business applications without writing code. The current authorized objective is a mature, standalone Windows application with one local SQLite workspace. SQLite is authoritative for local business data; Host, Client networking, PostgreSQL, pairing and synchronization are dormant future architecture and are not required by the normal app path.

**Current status:** Main contains the integrated implementation through S036 (S034 follows S045 in the approved order). Acceptance remains incomplete: 15 of 99 local capabilities are centrally AUTO-VERIFIED; outstanding obligations include S013 calculation scope, S020 executable restore and other integrated criteria. R001–R002 planning is accepted; R003 is prepared with a mandatory C0 design-review gate before code extraction. No structural runtime verification has occurred. The historical Stage 000 baseline and prior test results remain evidence for their actual revisions. See the [Development Control Center](Progress.html) for current progress.

- [Official 122-capability roadmap](VENTIO_ROADMAP.md)
- [Standalone architecture baseline](docs/STANDALONE_ARCHITECTURE.md)
- [Architecture charter and code organization standard](docs/architecture/ARCHITECTURE_CHARTER.md)
- [Architectural refactoring mission](docs/architecture/REFACTORING_PLAN.md) · [approved blueprint and lead decisions](docs/architecture/07_LEAD_REVIEW_AND_APPROVAL.md)
- [Deferred and batched verification policy](docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md)
- [Worker reporting and monitoring protocol](docs/management/WORKER_REPORTING_PROTOCOL.md) · [mission templates](docs/management/README.md)
- [Repository worker instructions](AGENTS.md)
- [Development Control Center](Progress.html) · source data and generator: `tools/progress/`
- [Historical Host-authoritative architecture](ARCHITECTURE_V1_2.md)
- [Historical implementation status and prior evidence](docs/IMPLEMENTATION_STATUS.md)

## Current development and verification policy

After the current HOME S036 acceptance gate finishes, use [VADS 2.0](docs/management/VADS_PROTOCOL.md): dependency-ordered 20-capability waves, one explicit Owner authorization, developer implementation/test authoring without execution, Coordinator-managed surgical GitHub Actions after delivery, isolated repairs, Lead review, then comprehensive standalone regression and deferred hosted-incompatible checks at wave end. No automatic CI, redundant tests or intermediate Release. Historical commands below are reproducibility references, not standing authorization. See the [controlling verification policy](docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md).

## Stage 000 foundation

The default native application path creates or opens one local workspace, authenticates its local owner, and uses SQLite for application definitions and records. It must make no Host or network request and must not open, reconcile or replay the durable Host command queue. Existing Host profiles, pending commands, PostgreSQL migrations and distributed source are retained for possible future authorized work.

The first local identity is a workspace owner. Subsequent local users, roles, detailed record/field permissions and broader authentication controls remain in their assigned capability stages. A local owner login protects ordinary application services, but a person with direct access to the Windows account or SQLite file remains outside the app's tamper-resistance boundary.

See Stage 000 in `VENTIO_ROADMAP.md` for its mandatory acceptance criteria. Current verification must use disposable fixtures and report actual command results; historical green checks, source existence and static analysis alone do not demonstrate completion.

## Historical Host/Client prototype

The following material records the prior Host-authoritative prototype and its historical evidence. It does not describe the current standalone product direction and is not a claim that its old release gate is satisfied by this checkout.

Host Engine v0.1 passed its bounded development engineering gate. The separate Flutter client provided a declarative Extension Builder for packages, DocTypes, fields, relationships, generated list/form layouts, permission keys and allowed generic operations. It persisted metadata and dynamic records in SQLite, previewed and installed package files, managed local activation, submitted a package for Host review, and browsed the exact-scope Host-approved registry before installing a verified release.

Dynamic records now have a Host-authoritative path: authenticated clients can query an approved package's records at the selected exact tenant/company/branch scope, enqueue generic create/update commands while offline, and reconcile only Host command receipts. Local edits remain provisional until Host accepts them. The app checks that its installed declarative package digest matches the Host-approved release before displaying shared records.

These are historical claims from earlier work, not verification of Stage 000 or the current commit. A physical Android install and a separate LAN-device end-to-end run had not been demonstrated in that earlier report. See the [prototype delivery guide](docs/FIRST_PROTOTYPE_DELIVERY.md) and [implementation status](docs/IMPLEMENTATION_STATUS.md) as historical records only.

- [Final engineering audit](docs/HOST_ENGINE_V0_1_FINAL_ENGINEERING_AUDIT.md): acceptance criteria, findings, evidence and limitations.
- [Operations and recovery](docs/HOST_ENGINE_V0_1_OPERATIONS.md): separate OS/database identities, schema compatibility, witness upgrade, startup, shutdown and restore.
- [Current implementation status](docs/IMPLEMENTATION_STATUS.md).
- [First prototype delivery, installation and verification](docs/FIRST_PROTOTYPE_DELIVERY.md).
- [Native Flutter and Offline-first proof plan](docs/NATIVE_FLUTTER_OFFLINE_FIRST_PROOF_PLAN.md).
- [Native Flutter Phase 1 implementation notes](docs/NATIVE_FLUTTER_OFFLINE_FIRST_PHASE_1.md).
- [Extension Builder device-local foundation and remaining security gates](docs/EXTENSION_BUILDER_FOUNDATION.md).

## Retained distributed components (future Host/Client scope)

The package list below describes preserved Host/Client infrastructure. These components are outside the current standalone milestone and must not be added to the default local startup path.

| Package | Responsibility |
| --- | --- |
| `ventio_core` | Pure Dart contracts, immutable envelopes/receipts, metadata, English fallback, module preflight and trusted capability validation; in-memory reference Host |
| `ventio_postgres` | Vetted transactional migrations and scoped record adapter; no independent authentication system |
| `ventio_host` | Durable command transaction, idempotency receipt, record, audit and outbox |
| `ventio_host_api` | Loopback HTTP, persistent credential authorization, recovery admission and trusted local administration |
| `ventio_native_client` | Separate Windows/Android Flutter client with a responsive Extension Builder, persistent extension/DocType/record storage, metadata-driven screens, exact-scope Host reads, and offline generic record commands |

PostgreSQL forced RLS and narrowly scoped database functions reinforce Host authorization. RLS does not validate the entire business payload or replace command handling. Generic operational create cannot post financial/inventory effects or execute uploaded code. The external recovery witness is independently writable by a trusted OS account; matching rollback of both witness and database remains a documented production blocker.

## Historical distributed-repository verification

The commands and CI coverage in this section belong to the earlier distributed Host/Client implementation. Their historical outcomes do not verify Stage 000. PostgreSQL, Host API, synchronization, and security suites remain available for later authorized work; they are not part of standalone acceptance unless an actual local runtime dependency is demonstrated.

CI pins Dart 3.13.7 and PostgreSQL 16. From each Dart package, resolve dependencies, check formatting and analyze; test harnesses are executable Dart programs, not `dart test` suites. Database tests require explicitly guarded disposable fixtures. Never point them at original Ventio or customer databases.

```sh
cd packages/ventio_core
dart pub get
dart format --output=none --set-exit-if-changed lib bin test
dart analyze .
dart run test/all_tests.dart
dart run bin/maintenance_demo.dart
dart run bin/two_module_demo.dart
```

Migration checksum line-ending regression test:

```sh
cd packages/ventio_postgres
dart analyze .
dart run test/migration_checksum_test.dart
```

From repository root:

```sh
python scripts/verify_package.py
python scripts/check_schema_profile.py
python spec/v1.2/scripts/validate_contracts.py
python -m unittest discover -s spec/v1.2/tests -v
```

The eight Actions workflows cover Core/contracts, PostgreSQL persistence, durable commands, API/identity/SQL security, crash/restore, credential lifecycle, the final engineering audit, and native Flutter client tests plus Windows/Android builds. The final engineering gate records actual fingerprint growth, concurrent HTTP latency, RLS read cost and OS witness separation in an isolated PostgreSQL fixture. Reported sample latency is not an enterprise performance guarantee.

All code, documentation, fixtures and base UI text are English. Optional translation modules, production sync and financial modules, AI Builder and Marketplace are future work.

## Standalone Windows development (Stage 000)

The application is in `packages/ventio_native_client`. The native CI workflow pins Flutter 3.44.1; the SDK bundled on the development machine must match that version and its Dart SDK. If a checkout was moved and its CMake cache still points to the former location, `flutter clean` clears generated build state before rebuilding. The historical Stage 000 verification sequence was as follows (not a current execution instruction; Release is final-only under the active policy):

```powershell
cd packages/ventio_native_client
flutter clean
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub test/platform/standalone_foundation_test.dart test/application_builder/extension_studio_test.dart --reporter expanded --timeout=180s
flutter build windows --release
```

Historical Stage 000 results on Windows 11 26H2: dependency resolution succeeded with `--enforce-lockfile`; 31 newer package versions were reported as incompatible with the existing constraints and were not upgraded. Formatting passed for 112 Dart files, analysis reported no issues, and the two targeted test files passed 45/45. Their disposable SQLite fixtures cover local identity, authorization, rollback, schema-v14 migration, Host-pending data preservation, cold startup without Host/network, and the complete local builder/record round trip. One migration test intentionally injects a duplicate-table failure and verifies recovery; its SQLite error log is expected. Two existing PDF tests emitted Helvetica Unicode warnings without failing.

The first Release build detected a stale `build/windows/x64/CMakeCache.txt` referencing a previous checkout at `C:\Ventio`. `flutter clean` removed only generated Flutter build state; a second `flutter build windows --release` succeeded and produced `build/windows/x64/runner/Release/ventio_native_client.exe`. `flutter doctor -v` confirmed Visual Studio Build Tools 2026 18.4 and Windows SDK 10.0.26100.0. Android license notices remain outside this standalone Windows gate. The repository's `global.json` asks for .NET SDK 10.0.404 while the machine has 8.0.421; no Stage 000 local dependency on .NET, PostgreSQL, Docker or Host was found, so that mismatch remains a deferred Host/Client environment limitation. No human acceptance test or full package-wide test suite was run. The standalone Windows installer and uninstaller remain future packaging work, not Stage 000 prerequisites.

The previous Android runner, Host sync transport, command submission and pairing flows remain preserved future/distributed functionality. Their historical acceptance records and fixtures do not establish standalone behavior.

## Development Control Center

The root [Progress.html](Progress.html) is the official owner-facing dashboard. It is an Arabic RTL, offline HTML file and opens directly from disk without a server, network access or external assets. Its source data is `tools/progress/progress-data.json`; regenerate it after meaningful state changes, before lengthy operations and after their results with:

```powershell
python .\tools\progress\build_dashboard.py
```

The dashboard is a record of evidence, not an evidence source or a live observer. Keep commands, exits, test counts, evidence paths, blockers, activity timestamps, next action and local/remote Git checkpoint identities current. Never estimate progress or count skipped tests as passes. See the root `AGENTS.md` and [official roadmap](VENTIO_ROADMAP.md) for the mandatory maintenance protocol.
