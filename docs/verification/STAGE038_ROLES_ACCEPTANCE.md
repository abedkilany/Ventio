# S038 Local roles acceptance trace

**Status:** implementation delivered; verification NOT_RUN under the authorized
wave policy. This record maps the S038 criteria to future focused GitHub test
selectors. It does not record a pass.

## Contract and implementation

S038 persists workspace-local role definitions, role assignments and allow/deny
permission entries in SQLite schema v27. The singleton workspace owner pointer
remains the source of owner authority. The reserved `owner` role is seeded and
assigned to that pointer; `member` is seeded without permissions. Users may
hold multiple roles. Permission resolution unions grants and denies, applies
deny precedence, and treats missing grants as denied. No operation enforcement
or non-owner authentication is introduced.

| Roadmap criterion | Implementation and assertion identity |
| --- | --- |
| Durable owner/member roles and owner pointer authority | `local_identity_repository.dart`; `local_role_administration_test.dart`, test `v27 seeds owner and least-privilege member roles`; `local_user_administration_test.dart`, owner preservation/reopen test |
| Multiple assignments persist and resolve | `local_role_administration_test.dart`, test `multiple role resolution unions grants and deny overrides allow` |
| Least privilege, grant union, explicit deny precedence, missing deny | Same resolution test; seeded member starts without grants |
| Normalized duplicate role rejection | `local_role_administration_test.dart`, test `role names normalize, assigned roles are protected, owner role is immutable` |
| Reserved owner mutation/deletion and owner-role revocation rejected | Same role lifecycle test; reserved-owner and owner-pointer assertions |
| Assigned-role deletion rejected; unassigned custom role deletion succeeds | Same role lifecycle test |
| Active owner session required for role administration | `local_role_administration_test.dart`, test `role administration requires the authenticated owner session` |
| v26→v27 migration; preserve all user identities/timestamps | `local_role_administration_test.dart`, test `v26 migration assigns every existing user and preserves identity data` |
| v25 upgrade path, preserve owner/Host rows, transactional rollback | `local_user_administration_test.dart`, tests `v25 upgrade preserves owner credentials and unrelated Host data` and `failed v25 migration rolls back before a successful retry` |
| Current schema compatibility assertions | `stage010_relationships_test.dart`; `s010_s014_schema_migration_test.dart`; `local_transaction_safety_test.dart`; `stage022_application_versions_test.dart` |

The S037 compatibility projection `LocalUserSummary.role` remains `OWNER` for
the immutable pointer and `MEMBER` for other accounts. S038 authority and
resolution use the pointer and assigned role rows, not that projection.

## Focused future GitHub selectors

When the coordinator schedules the authorized focused GitHub checks, run these
from the repository root against the delivered S038 branch. They use the
workflow's `test-file` operation; no local test commands are specified or
implied. These selectors have not been executed:

```powershell
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/identity/local_role_administration_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/identity/local_user_administration_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/application_manager/stage010_relationships_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/application_manager/s010_s014_schema_migration_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/database/local_transaction_safety_test.dart
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s038 -f operation=test-file -f test_path=test/application_manager/stage022_application_versions_test.dart
```

The v25 fixture is intentionally historical and remains at v25. The migration
rollback test deliberately creates the v26 migration collision table, checks
rollback leaves `user_version` at v25 and retries through the v27 candidate.
The S038 v26 fixture includes both owner and member identities before the
v26→v27 migration.
The v26 historical application-version fixture remains unchanged; only its
post-open current-version assertion is v27. `standalone_foundation_test.dart`
is not a required S038 selector because it asserts historical v14 recovery and
is not changed by this stage.

## Limits and integration notes

No tests, analyzers, formatter checks, builds or Actions were run. Host role and
identity storage is unchanged. S041 remains responsible for operation-level
permission enforcement, and non-owner sign-in remains disabled through S045.
Role resolution is durable policy data only; callers must not treat it as
enforced access until the assigned enforcement stages are integrated.
