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

Focused automated tests are in `packages/ventio_native_client/test/platform/system_settings/system_settings_test.dart`. Run with Linux SQLite FFI using `flutter test --no-pub test/platform/system_settings/system_settings_test.dart --reporter expanded` from the native-client package. UI navigation and reset-confirmation tests are listed as outstanding until their runtime transcript is recorded.

This document records engineering evidence only. It does not claim owner acceptance, Windows plugin behavior, or production readiness.
