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

## Retained obligation

Do not split `main`/`VentioClientApp` in this checkpoint: they share private lock, restore, performance, credential and widget composition details. The startup function remains in `main.dart` with its existing ordering, path and ownership. No application behavior change is authorized.
