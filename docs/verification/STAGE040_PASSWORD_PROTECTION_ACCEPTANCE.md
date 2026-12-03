# Stage 040 — Password protection

**Status:** implementation and mandatory focused test source delivered; verification NOT_RUN. S037 and S039 implementation are delivered, but their integrated verification remains pending under D-005. This record does not claim S040 acceptance or enable non-owner sign-in.

## Criteria trace

| Roadmap criterion | Assertion identities | Implementation and evidence | Status |
|---|---|---|---|
| Salted adaptive verifier; no plaintext or reversible storage | `S040-PW01` distinct random salts and correct verification for one password; `S040-PW02` malformed and wrong credentials fail; `S040-PW03` existing verifier scheme remains version-compatible | `packages/ventio_core/lib/src/account_password.dart` retained unchanged: versioned PBKDF2-HMAC-SHA256, 600,000 iterations, 256-bit output and unique 32-byte `Random.secure()` salt. New test checks stored owner and recovery values are verifiers and the owner verifier keeps the existing scheme. Existing verifier assertions remain in `test/administration/account_sign_in_test.dart`. | NOT_RUN |
| Credentials absent from logs, backups and exports | `S040-RED01` owner password and recovery code absent from DB in plaintext; `S040-RED02` recovery verifier and authentication attempt state removed from backup snapshot alongside users; `S040-RED03` auth/recovery diagnostics contain no submitted secret | Verifiers only are written to `local_users` and `local_owner_recovery`. The local account summary remains credential-free. Backup sanitization removes role assignments for stripped users, recovery and attempt rows, enables FK enforcement, vacuums, then validates integrity and foreign keys before manifesting; backup verification repeats the DB integrity/FK and secret-row checks. `LocalWorkspaceService` records only generic operation failures; error text contains no supplied password or recovery code. | NOT_RUN; existing backup/diagnostics coverage must be included at wave gate |
| Local secure secret handling | `S040-SEC01` setup, restored-owner reconfiguration, sign-in, password change and recovery persist only verifiers; onboarding exposes new recovery material once and clears its session accessor | `LocalWorkspaceSession.takeOwnerRecoveryCode()` returns and clears first-run/reconfiguration material. Recovery emits rotated material only in the one-time result/UI. SQLite stores password/recovery verifiers; no OS-level database encryption or protection from a user with local filesystem access is claimed. | NOT_RUN |
| Rate limiting | `S040-RL01` fifth consecutive bad owner sign-in starts a 15-minute lock; bad and unknown usernames share the same workspace bucket; correct sign-in is rejected during lock; lock survives repository reopen and expires according to UTC clock | `local_auth_attempts` is scoped to a workspace (not username), transactionally updated, persisted in SQLite v28, reset on successful authentication or expiry. Authentication and recovery return the same null result for bad/unknown credentials. A correct result rechecks the lock after verifier work to honor a lock created concurrently by another open repository. | NOT_RUN |
| Password change verifies current credential and revokes sessions | `S040-CH01` wrong current password preserves verifier/session; valid current password changes verifier, old password fails, new password works, and every open repository session for owner identity is revoked | `changeAuthenticatedOwnerPassword` requires the authenticated owner, verifies current verifier, transactionally compares the prior verifier while writing, then calls S039 identity-wide in-process session invalidation. Exposed through owner workspace service/store maintenance surface only; local member sign-in remains hidden. | NOT_RUN |
| Safe owner recovery | `S040-REC01` generated 256-bit recovery secret is only returned during setup/recovery; wrong/stale code fails; use changes owner password, rotates recovery verifier, revokes open sessions and preserves workspace/owner identity/data. `S040-REC02` an authenticated owner of a pre-S040 workspace can provision missing material once; concurrent requests yield at most one code; new code recovers the migrated owner | 32 bytes from `Random.secure()` are base64url encoded and stored only as the unchanged vetted password verifier. Recovery updates both owner verifier and recovery verifier atomically; the supplied code cannot be reused. Existing authenticated owners can enroll missing recovery material through the owner-only gate. A transaction rechecks row absence before insert so concurrent sessions cannot both receive codes. The same owner pointer and workspace rows are preserved. Recovery verifier and attempt state are excluded from backups. | NOT_RUN |
| Auth only after secure verification | `S040-AUTH01` invalid/disabled/non-owner owner sign-in remains null; successful owner sign-in checks S039 owner verifier and rate limit before establishing a session; member sign-in remains unavailable in public facade | Existing `authenticateLocalOwner` path remains owner-only. Internal `authenticateLocalUser` remains private to the identity repository and absent from `LocalIdentityStorePort` and the public `LocalExtensionStore` facade. Existing S037–S039 session tests require final wave coverage. | NOT_RUN |

## Exact authored assertions and future selectors

New focused test file: `packages/ventio_native_client/test/identity/local_password_protection_test.dart`

- `S040-PW01`, `S040-RED01`, `S040-SEC01`: `setup stores only verifiers and returns 256-bit recovery material once`.
- `S040-RED02`, `S040-RED02A`, S020 restore compatibility: `workspace backup excludes owner and recovery verifiers` also asserts sanitized SQLite `foreign_key_check` and `integrity_check` results, then exercises v28 preflight/restore and restored-owner reconfiguration.
- `S040-RL01`: `failed owner attempts share a workspace lockout that survives reopen`.
- `S040-CH01`: `password change verifies current secret and revokes open owner sessions`.
- `S040-REC01`, `S040-RED01`, `S040-AUTH01`: `owner recovery preserves workspace and rotates single-use material`.
- `S040-REC02`: `upgraded workspace provisions one recovery code under concurrent sign-in sessions`; it simulates a v27 upgraded workspace without an enrollment row, signs in through two open repositories and asserts only one returned code, verifier-only persistence, workspace/owner identity preservation, and successful recovery.
- `S040-REC02`, `S040-SEC01`: `migrated owner sees one recovery code once, then later sign-in does not issue another` in `packages/ventio_native_client/test/platform/onboarding/local_workspace_gate_page_test.dart`; it exercises the real sign-in gate after a simulated v27→v28 migration, asserts a single displayed code and verifier-only persisted row, then signs out/in again and asserts no repeated dialog or code.
- Restore compatibility continues to require manifest checksums, supported schema, database integrity/FK checks, safe paths, sufficient-space admission, atomic recovery, and existing owner reauthentication. The S040 selector exercises a valid v28 backup through restore; existing S020 restore assertions remain in scope.
- `packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart`: historical v27 schema expectation updated to v28; its migration assertions are retained.
- `packages/ventio_native_client/test/identity/local_authentication_session_test.dart`: S039's manually created identity fixture now includes the v28 attempt/recovery tables and matching identity keys; all S039 behavior assertions remain unchanged.
- Restore schema compatibility is limited to the existing v22–v25 range plus v28. Versions 26 and 27 remain explicitly unsupported by S020 preflight; all manifest, path, integrity, FK, space, and safe replacement checks remain in force.
- Existing credential/backup/diagnostic and S037–S039 coverage remains relevant; Coordinator should deduplicate and include directly affected assertions at the single D-005 authorized gate.

No commands below were executed. Future manual GitHub Actions selectors must be pinned to the exact reviewed candidate ref/SHA/tree; the migrated-workspace gate assertion selector is `test/platform/onboarding/local_workspace_gate_page_test.dart`. D-005 suspends all workflow execution until Lead releases the complete-wave gate.

```powershell
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/identity/local_password_protection_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/platform/onboarding/local_workspace_gate_page_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/platform/backup/local_workspace_restore_service_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/application_manager/stage022_application_versions_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/administration/account_sign_in_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/identity/local_user_administration_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/identity/local_authentication_session_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/platform/standalone_foundation_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/platform/backup/local_workspace_backup_service_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/platform/backup/local_workspace_restore_service_test.dart
gh workflow run windows-cloud-verification.yml --ref <reviewed-candidate-ref> -f operation=test-file -f test_path=test/diagnostics/local_diagnostics_test.dart
```

## Contract and limitations

- Authentication throttling is deliberately workspace-bound, so failures for unknown usernames are not separately observable. Five consecutive failures lock all owner authentication and owner recovery for 15 minutes; successful owner sign-in clears the bucket. A retry after lock expiry starts a fresh count. State persists across app/repository restart in that workspace database.
- Expiry uses the system UTC wall clock. A local administrator who can jump the system clock forward or edit the SQLite database can affect a local-only lockout. No Host service, OS credential store, process-independent session registry, or encrypted database is introduced.
- Password change is available only to a currently authenticated owner at this stage. Member authentication remains inaccessible until S037–S045 have passed.
- Recovery material is displayed once during new workspace setup/restored-owner reconfiguration, and replaced with a fresh one-time code after successful recovery. Losing the current code means recovery is unavailable until a future authorized owner recovery-code maintenance surface is added; normal owner sign-in remains available.
- On successful owner sign-in, the gate provisions and displays one code only when the recovery row is missing (including v27→v28 upgrades). The authenticated transaction checks absence again before insertion; a concurrent request that loses the race returns no code.
- Backup snapshots omit local accounts, recovery verifiers and rate-limit state; restore continues through the existing owner reauthentication flow. Workspace and application data remain preserved during forgotten-password recovery.
- Owner identity/session invalidation spans repositories open in the current process using S039's in-memory identity registry. Sessions are not persisted across process restart.
- `AccountPassword` algorithm/work factor was not changed. Its performance/calibrated-cost acceptance remains for the authorized Windows gate.

## Outstanding obligations

- No test, analyzer, formatter, build, smoke check or Actions workflow was run for this delivery. Every assertion above is NOT_RUN.
- S037/S039 targeted evidence remains pending; no stage completion is claimed. S040 does not enable member sign-in or authorize S041 work beyond the lead's mission rules.
- Coordinator/Lead must review schema-v28 migration, new service/UI surface, backup sanitization, source/test trace, and deduplicate all impacted selectors at the wave gate.
- Post-S045 S020 restore regression and other existing mission obligations remain unchanged.
