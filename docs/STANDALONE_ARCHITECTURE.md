# Ventio Standalone Architecture

**Status:** Stage 000 foundation specification. Automated engineering verification passed on 2026-11-28. Final human acceptance remains reserved for the project owner and was not performed by Codex.

**Product boundary:** Ventio is being prepared as an English-first, standalone Windows application for one computer and one local SQLite workspace. The SQLite workspace is authoritative for local application definitions and business records. Host, Client networking, PostgreSQL, pairing, synchronization, Marketplace and AI remain outside this implementation scope.

**Current architecture direction:** The [architecture charter](architecture/ARCHITECTURE_CHARTER.md) and [refactoring mission](architecture/REFACTORING_PLAN.md) govern the proposed behavior-preserving structural evolution. The runtime description below records the foundation baseline; it is not the final module blueprint. Verification timing is controlled by the [deferred and batched policy](verification/LOCAL_STAGE_VERIFICATION_POLICY.md).

## Runtime composition

The normal application launch selects standalone mode. The explicit `--host-setup` argument retains the previous Host-oriented entry path for future authorized work. The standalone path must not depend on Host availability or open the durable Host command queue.

```text
Flutter application interface
  Workspace gate → Extension Studio → DocType builder → Record runtime
                         │
             LocalWorkspaceService
             LocalApplicationService
                         │
                 LocalExtensionStore
                         │
               SQLite (app support)
```

`LocalWorkspaceService` owns the application-facing setup, sign-in and sign-out use cases. `LocalApplicationService` is the application-facing boundary for extension, DocType and record operations. `LocalExtensionStore` is the SQLite repository and owns validation, authorization checks at the persistence boundary, schema migration and database transactions. The UI must not open SQLite or implement persistence rules itself.

## Local identity and authorization

- One workspace has a stable, generated UUID and one initial owner with a separate stable UUID.
- Workspace and owner creation occur in one SQLite transaction. The first owner is the only identity supported by Stage 000; multi-user accounts, roles and fine-grained policy belong to their assigned roadmap stages.
- The owner password is checked against Core's password policy and stored only as a versioned password verifier. The password itself is never persisted.
- A successful sign-in creates an in-memory session token tied to the opened store instance. Reopening the app requires a fresh sign-in. Sign-out clears that in-memory session.
- Every application and record read or mutation through the local repository requires an authenticated owner session in standalone mode. Host-only mutation and receipt-application methods remain disabled in that mode.
- This protects normal application service use. It does not protect SQLite from a person or program that can directly read or modify files with the same Windows account, run a debugger, replace the application, or access the process memory. Windows account permissions and device security are the outer boundary; local authentication is not a substitute for OS-level data protection.

## SQLite ownership and operations

- The extensions database is stored as `ventio_extensions.sqlite3` under the operating system's application-support directory. Tests use disposable paths.
- This database is the source of truth for locally created workspaces, extension metadata, DocTypes and local business records.
- Local record create, update and delete operations complete and commit locally in SQLite transactions. They do not wait for a Host response.
- Transaction boundaries must include all related schema and record changes. A failed operation must roll back all of its writes. Store operations that change multiple related rows remain transaction-owned by the repository.
- Fresh setup creates the local identity tables with the other base tables. The compatibility migration from existing schema version 14 to 15 adds only the local identity tables; it does not rewrite extension IDs, metadata, records, Host profiles, or pending-operation markers.
- Existing records marked `PENDING`, `CONFLICT`, `REJECTED` or Host-accepted are retained. Standalone record queries expose only `LOCAL_ONLY` records without a pending command. No Host-pending operation is replayed, transmitted, or promoted to a finalized local business record by migration.

## Preserving the distributed architecture

- The durable Host command queue remains at its existing application-support path. Normal standalone startup opens an in-memory queue only for compatibility with the existing workspace UI contracts; it must not open, migrate, enumerate or mutate the durable Host queue.
- Existing Host profiles, Client pairing code, Host security contracts, PostgreSQL migrations, synchronization workflows and installation history are retained. Stage 000 changes the native app's default entry route and adds a distinct standalone path; it does not redesign those distributed contracts.
- Host mode remains a separate explicit path. It must not be used as a hidden dependency of standalone setup, application creation or local record operations.
- The standalone Windows installer and uninstaller remain future packaging requirements and are not prerequisites for Stage 000. Their unresolved lifecycle defects are tracked in the historical installer records and must be revisited before a distributable installer is approved.

## Verification boundary

Stage 000 engineering verification is automated and uses temporary SQLite stores and isolated application-support directories. It must execute workspace and owner creation, declarative extension and DocType creation through the existing builder, local record persistence after restart, operations while networking is unavailable, service-boundary authorization, rollback, schema-14 compatibility, Host-queue preservation and a Windows application build. Exact commands, exit codes, assertions, failures and skips are recorded as current evidence.

The historical Stage 000 run passed the five standalone foundation tests and all 40 tests in `test/application_builder/extension_studio_test.dart` (45/45 combined). It passed `flutter analyze --no-pub`, the Dart format check for all `lib` and `test` files (112 files), locked dependency resolution, and `flutter build windows --release`. The first build exposed a stale CMake cache from the former checkout path; after the supported `flutter clean` command, the Release build completed. See the repository `README.md` for the exact commands and the current Stage 000 report for assertions, expected injected-failure output, tool versions and remaining out-of-scope environment limitations.

Static analysis, file presence, historical reports, mocks, source inspection and documentation do not prove runtime behavior. Final human acceptance tests are reserved exclusively for the project owner and are not part of Codex's Stage 000 automated gate.
