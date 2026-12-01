# R003 C5 source map — factory, composition, startup

Prepared after C4 at `a16f829`; source inspection only.

| Boundary | Reads/writes and authorization | Composition/executor boundary | Source, callers, assertions |
| --- | --- | --- | --- |
| `databaseFactoryForCurrentPlatform` | Reads `Platform.operatingSystem`; initializes FFI factory once when required; no DB opened by selection itself | Native sqflite for Android/iOS; FFI for Windows/Linux/macOS; unsupported platforms throw existing error | `src/database/app_database.dart`; called by default queue/store open and startup restore; `standalone_foundation_test.dart` initializes database factory |
| `openDefaultExtensionStore` | Resolves app-support directory and path `ventio_extensions.sqlite3`; receives `enforceLocalIdentity` from caller | Calls `LocalExtensionStore.open(factory,path,enforceLocalIdentity)` which creates coordinator and retains schema/open callbacks | app_database helper; `main` startup and possibly platform composition; preserve exact file path, flag and factory identity |
| `main(args)` startup | Creates diagnostics best-effort; creates app support folder; checks/opens/locks `.ventio-workspace.lock`; recovers interrupted restore; parses restore args; restore writes before store open; chooses standalone via `!--host-setup` | Queues queue and extension store opens concurrently through performance probe; awaits both, emits ready event, constructs `VentioClientApp` and injects queue/store/credentials/flags, calls `runApp` | `lib/main.dart` only caller; startup lock/restore and cold-app tests in `standalone_foundation_test.dart`; preserve lock lifetime, recovery-before-open, concurrent open, Host/standalone flags, and no network requirement |
| `VentioClientApp` initial composition | Receives open store/queue; local startup state reads Host setup draft/profile only in Host mode and routes standalone to local owner gate/Studio | Private widget and state methods include auth, pairing, diagnostics, navigation, cleanup, UI; no neutral small composition boundary without moving private widget types or broad UI ownership | `lib/main.dart`; standalone foundation UI assertions and Host setup flows. Keep as-is and record precise C5 startup composition follow-up. |

## Safe extraction

Create an internal `LocalExtensionStoreFactory.open` boundary taking the already selected `DatabaseFactory`, path and identity flag, and delegating exactly once to `LocalExtensionStore.open`. Keep the public-in-practice `openDefaultExtensionStore` helper and its path/factory selection in `app_database.dart`, delegating through this new factory. This does not move schema callbacks, alter connection options, or expose a database/executor.

## Original inspection boundary

The initial inspection kept startup composition in `main.dart` because lock, restore, performance, credential and widget composition were co-located. D-004 authorized a narrower source-proven separation of non-visual startup lifecycle into a typed runtime composition. `VentioClientApp` and UI state/navigation remain in `main.dart` because they are visual composition, not startup persistence ownership.

## D-004 corrective source checkpoint — startup composition

`src/app/app_composition.dart` now owns the non-visual startup lifecycle through ready-to-mount runtime creation. `LocalApplicationComposition.compose(args, diagnosticEventSource:)` performs the original sequence in order: support-directory ensure; lock-path type check; exclusive process lock open/lock; restore recovery; restore-argument parse and Host-mode rejection; optional restore while the lock is already held; standalone/Host mode selection; concurrent performance-measured command-queue and extension-store opens; ready event; and typed `LocalApplicationRuntime` construction. The lock is held in a static `RandomAccessFile` for process lifetime and still closes only on lock acquisition failure. No callback bag or raw DB access was added.

`main.dart` retains Flutter binding setup, best-effort diagnostics creation, UI failure handler installation, and widget/UI composition. It calls the composition and passes the returned typed queue/store/vault/diagnostic/mode fields into the same `VentioClientApp`. This direction is one-way (`main.dart` → `src/app/app_composition.dart`); composition does not import main or the widget. Existing standalone foundation/startup assertions are preserved and remain `NOT_RUN`. Added `test/architecture/app_composition_test.dart` to preserve equals/separate restore argument forms, absent-restore behavior, and empty/missing-path errors; it remains `NOT_RUN`. `app_lifecycle.dart` remains a potential owner only for a cohesive lifecycle component demonstrated by source; this checkpoint does not split UI state/navigation.

The factory boundary remains `src/local_data/sqlite_factory.dart`, with app-database helpers preserving platform selection, file paths and identity flags. No schema, open option, backend, route, restore or Host/standalone behavior changes are intended. C5 source delivery is still subject to the prohibited verification gate; all assertions remain `NOT_RUN`.

## D-005 L18 composition disposition

`src/app/app_composition.dart` is the nonvisual application startup/runtime composition owner; `lib/main.dart` remains the visual `VentioClientApp` and navigation owner. A separate `app_lifecycle.dart` is not introduced: source review shows no second cohesive nonvisual lifecycle boundary beyond the already extracted startup sequence, and a new module would only forward or split private widget state. Startup lock, restore-before-open, concurrent opens, ready signaling, flags, and route ownership remain as mapped above. This is a source-only disposition; startup tests remain `NOT_RUN`.
