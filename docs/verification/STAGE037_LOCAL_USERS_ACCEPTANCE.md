# Stage 037 — Local users

**Status:** implementation and assertions written; NOT_RUN pending Coordinator’s authorized Windows Actions checks. **Schema:** SQLite v26. **Model metadata:** effective runtime metadata UNVERIFIED.

## Criterion and assertion map

| Roadmap requirement | Assertion identity | Source |
|---|---|---|
| Persist additional local identities and enable/disable lifecycle | `S037-AC01`: create a MEMBER, reject a normalized duplicate username, disable and re-enable it, then reopen the store and observe the final disabled state | `packages/ventio_native_client/test/identity/local_user_administration_test.dart` — “owner can add, disable and reopen a member without enabling sign-in” |
| Keep the S000 owner uniquely identifiable and preserve/reopen it | `S037-AC02`: owner summary user ID equals the immutable `local_workspace.owner_user_id` identity after reopen; owner credentials still authenticate | Same file — “owner identity survives reopen and blocks a second workspace”; “v25 upgrade preserves owner credentials and unrelated Host data” |
| Reject another workspace bootstrap | `S037-AC03`: second `createLocalWorkspace` is rejected and the original owner pointer remains unchanged | Same owner-reopen assertion |
| Prevent removal of the last usable owner | `S037-AC04`: disabling the pointer owner is rejected; owner remains ACTIVE and can still sign in | Same file — “user administration requires an active owner and preserves owner floor” |
| Preserve v25 owner data and migration atomicity | `S037-MIG01`: v25 owner ID, normalized username, verifier, role/state and timestamps survive v26; the existing Host setup draft row remains. `S037-MIG02`: induced DDL collision leaves v25 version and owner data unchanged; removing collision permits retry | Same file — the two v25 migration assertions |
| Preserve existing post-open schema and migration assertions | `S037-COMPAT01`: current schema is 26 after relationship, schema-history, transaction-safety and extension-version test setup/migration; historical fixture versions remain unchanged | `packages/ventio_native_client/test/application_manager/stage010_relationships_test.dart`; `packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart`; `packages/ventio_native_client/test/database/local_transaction_safety_test.dart`; `packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart` |
| Do not enable non-owner authentication during S037 | `S037-AUTH01`: MEMBER credentials return null through the owner-only authentication API before and after restart | Same member lifecycle assertion |
| Require a current owner session for administration | `S037-AUTH02`: listing and creating users after sign-out fail with `LOCAL_AUTH_REQUIRED` | Same owner-floor assertion |

`LocalUserAdministrationPort` returns immutable summaries without password verifiers. S037 creates MEMBER accounts only; the workspace’s singleton owner pointer and owner bootstrap/restore path remain unchanged. Non-owner sign-in and account switching remain disabled for S039–S045.

## Future focused Windows Actions selectors

After Coordinator pins the exact delivered candidate, use the manual `windows-cloud-verification.yml` workflow. The path arguments are relative to `packages/ventio_native_client`:

```powershell
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/identity/local_user_administration_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/platform/standalone_foundation_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/application_manager/stage010_relationships_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/application_manager/s010_s014_schema_migration_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/database/local_transaction_safety_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s037 -f operation=test-file -f test_path=test/application_manager/stage022_application_versions_test.dart
```

These are future selectors only; the developer did not dispatch them. Current-schema expectations were updated from 25 to 26 in all four listed compatibility tests; their historical fixture schema versions remain unchanged.

The `standalone_foundation_test.dart` selector is included because owner authentication now also matches the immutable workspace owner pointer. Its reopen assertion checks that the original owner can still authenticate and access the persisted local record.

## Limits and later obligations

- Tests, analyzers, format verification and builds were not run by the developer. No Actions run was dispatched by the developer.
- S038 owns durable roles and assignments; S039–S045 own local member authentication, sessions, permission enforcement and sensitive-data policy. S037 deliberately adds no account switching, UI or Host-role reuse.
- Preserve S020’s post-S045 restore/permission/owner-reauthentication regression at the wave gate. Backup sanitization still removes all local user rows; restore reconfigures the original owner pointer.
- Internal implementation delivery is not stage verification or central acceptance.
