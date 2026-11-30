# Stage 018 — System settings acceptance

**Scope:** Local device/workspace preferences. The store is independent of business databases, Host networking and credentials. Prerequisites S002 and S003 are accepted at base `9c72b69a749fc5ed9260b18c918bb9a6a512af1b`.

## Stable assertion IDs

- **S018-AC01:** typed defaults, explicit scopes and on-disk close/reopen persistence.
- **S018-AC02:** reject unknown keys, invalid types/ranges and missing/unsupported schema versions without altering committed values.
- **S018-AC03:** reset requires explicit confirmation, restores defaults transactionally, and leaves credentials outside the preference database.
- **S018-AC04:** change-history hook runs after commit and includes scope/keys only.
- **S018-AC05:** credential operations have a separate OS secure-storage boundary; preference rows and UI never read secrets.
- **S018-AC06:** protected administrative setting reads and writes require an injected authorization decision.
- **S018-AC07:** Settings is reachable from the standalone workspace and requires no Host profile or network.

## Evidence

Focused automated tests are in `packages/ventio_native_client/test/platform/system_settings/system_settings_test.dart`. Run with Linux SQLite FFI using `flutter test --no-pub test/platform/system_settings/system_settings_test.dart --reporter expanded` from the native-client package.

| ID | Linux result |
|---|---|
| S018-AC01 | Pass: typed defaults, explicit scopes and real on-disk close/reopen. |
| S018-AC02 | Pass: unknown key, wrong type, invalid enum/range, unchanged committed value, missing/unsupported version and corrupt SQLite are rejected. |
| S018-AC03 | Pass: reset is explicitly confirmed, restores defaults and leaves separate sentinel credential unchanged. |
| S018-AC04 | Pass: history callback contains only scope and changed keys; callback is observed after set returns from the committed transaction. |
| S018-AC05 | Pass on Linux boundary: secure-store interface is separate; sentinel is absent from SQLite rows and history. Windows OS secure-storage behavior remains with the Local Lead. |
| S018-AC06 | Pass: denied principal cannot read/write a protected setting; allowed principal can read it. |
| S018-AC07 | Pass: standalone page works without Host/network dependency and provides explicit reset confirmation and cancellation; linked from workspace Settings. |

Current focused evidence: `docs/evidence/stage018/2026-11-29/linux-focused-results.md`.

This document records engineering evidence only. It does not claim owner acceptance, Windows plugin behavior, or production readiness.

## Local Lead Windows verification

The latest corrective delivery was integrated at `c1505d5d82e2036a9ebf92b9a6510edaa379c9ff` through merge commit `765f341e6b59bcbdfe0fd6f1fce1655f175187a8`.

| Check | Command | Result |
|---|---|---|
| Focused store, persistence, reset, redaction and authorization tests | `flutter test --no-pub test/platform/system_settings/system_settings_test.dart --reporter expanded` | PASS, 7 passed, 0 failed, 0 skipped, Windows-hosted FFI. |
| Real Windows secure-storage plugin and standalone settings navigation | `flutter test --no-pub integration_test/platform/system_settings_windows_test.dart -d windows --reporter expanded` | PASS, 1 passed, 0 failed, 0 skipped. Windows Debug app built and ran; plugin write/read/delete round-trip and standalone route passed. |
| Formatting | `dart format --output=none --set-exit-if-changed lib/src/platform/system_settings test/platform/system_settings integration_test/platform/system_settings_windows_test.dart` | PASS, 4 files, 0 changes. |
| Static analysis | `flutter analyze --no-pub` | PASS, no issues. |

Reproducible logs: `docs/evidence/stage018/2026-11-29/lead-windows-system-settings-tests-1.log`, `lead-windows-native-integration-1.log`, `lead-windows-format-final-1.log`, and `lead-windows-analyze-final-1.log`. The integration test uses a temporary non-secret probe key and removes it in `finally`; its value is not included in logs. The test touches only temporary databases under the system temp directory. No human acceptance or Windows Release build is claimed.
