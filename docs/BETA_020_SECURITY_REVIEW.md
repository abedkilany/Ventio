# BETA-020 — Local sign-in security review

Reviewed main at 847a5ffb7ff86105c715bb0b6d9eb464596949cb during Beta Repair phase 2. Static source review only; no runtime evidence, build, test, or Actions run. This is a proposed security design and a release gate, not implementation or approval of passwordless login.

## Existing security boundary
- `packages/ventio_core/lib/src/account_password.dart`: PBKDF2-HMAC-SHA256, 600,000 iterations, 32-byte random salt and 256-bit verifier, minimum 15 characters, maximum 1,024 UTF-8 bytes. The verifier is not a password-encryption key or a reusable login token.
- `identity/local_identity_repository.dart`: owner-only sign-in checks active user and owner pointer; five failures trigger a 15-minute persisted lockout. Session is in-memory, 30-minute configured idle timeout and 12-hour absolute timeout. Logout/lock invalidate generation and session; password change/recovery invalidate identity sessions. Recovery verifies a random recovery code and rotates it.
- `platform/onboarding/local_workspace_gate_page.dart` and `identity/local_workspace_service.dart`: normal startup uses the existing password path. Do not cache the password, verifier, or recovery code.
- `database/app_database.dart`: standard SQLite factories; inspected startup does not demonstrate full database encryption or a password-derived database key. Do not claim the local database is encrypted at rest. OS file access/ACLs, backup protection and full database threat model need separate verification.
- `host/platform_host_credentials.dart`: existing Flutter secure storage is for Host credentials; it is not proof of a Windows Hello user-verification requirement. Do not reuse Host credentials for standalone owner sign-in.

## Findings and treatment
1. Session establishment had an await after the last generation check (clearing authentication failures). An in-flight lock/logout or credential invalidation could otherwise establish a stale session. This batch adds the final generation check immediately after that await.
2. Owner password change had a lengthy verifier/hash operation before its write transaction without rechecking the original session at the write boundary. This batch checks current owner and exact initiating session before update and again after update (transaction rollback on denial); shared current-owner check also rejects a replaced session after reading the owner pointer. Commit-time concurrent transitions need regression coverage.
3. Idle timeout is not necessarily human inactivity: the authenticated-session getter refreshes last activity, and `application_builder/builder_studio_shell.dart` foreground scheduled work polls every 15 seconds. Background/read activity can extend the idle deadline. Do not reduce or relax timeouts to solve login friction; separate human activity from service activity in a later reviewed change. Absolute expiry remains. Verify schedule behavior with explicit lock and expiry.
4. Windows Hello integration, enrollment capability, hardware support, and exact OS APIs have not been verified. No new credential feature is enabled. A secure-storage entry alone is not adequate evidence of per-use user verification.

## Proposed design — pending owner approval
Optional Windows Hello device-local sign-in, off by default. Enrollment requires the current password plus OS user verification. Prefer an OS-protected non-exportable signing key with per-use user verification, with only public credential metadata stored in the application. Use a fresh one-use unpredictable challenge bound to the workspace/user/device, credential ID and authentication attempt; verify proof in the existing identity boundary, check the active owner, credential generation, lockout and current enrollment atomically. No password replay, verifier-as-token, PIN stored by Ventio, persistent authenticated session, or automatic login. The exact native implementation and availability are a separate engineering gate. If OS verification fails, is unavailable, or is cancelled, offer the unchanged password flow. If the platform cannot enforce these properties, do not ship convenience login.

Require explicit revocation and Lock/Sign out. Password changes, recovery, restored workspace/owner replacement, user disable, and credential removal must invalidate enrollment and outstanding attempts. No secret/private key in exports/backups. Separate device enrollment for each workspace/user; shared-device use is opt-in and must be clearly explained. Reuse existing session issuance, authorization, diagnostics and failure accounting. Never add an unconditional alternate session constructor. No mandatory installation of additional software.

## Regression and security acceptance before release
- Existing password policy, successful/failed authentication, persisted lockout, recovery rotation, owner-only admission.
- Lock/logout/expiry or account change during a pending sign-in and password change; no stale session or write; concurrent sign-in and transaction completion.
- Human idle versus foreground scheduler polling; scheduled operations stop when session is revoked.
- OS enrollment cancellation, unsupported device, failed verification, replay/expired challenge, wrong workspace/device/user, revoked key, password change/recovery/restore, password fallback, and backup exclusion.
- Windows manual verification and explicit owner approval of the final design. Do not mark BETA-020 closed on this document.

## Accumulated repair integration review
- Source-inspected decimal scale helper signature, authorized getRecord path, chart projection and export reauthorization, and navigation reset separation. These are not compiled or runtime-verified.
- Retain release gates for authorized reference labels after permission change, direct form edit permissions, navigation/revocation and pending route operations, export destination path/race and chart snapshot, derived-field migration rollback, schedule DST and idle behavior. Remaining 25 partial findings still need completion/review; BETA-020 remains security-design deferred.

## BETA-REPAIR-10 focused review — starting main 6288f7430ad6ca4a30e4d696c7a477a842c02666

Static source review only; no tests, build, runtime checks, or Actions were run.

### Activity and scheduler polling

`LocalIdentityRepository.authenticatedLocalSession` validates the session token, 30-minute idle deadline, and 12-hour absolute deadline, then refreshes `_sessionLastActivityAtUtc` and reschedules expiry. `BuilderStudioShell` dispatches foreground schedules every 15 seconds while the standalone workspace is open. Its polling path reads the authenticated-session getter before, during, and after scheduled work. Before this repair, those service reads could continually move the idle deadline even when nobody was using the UI.

The scheduled dispatch path now runs inside a private non-human-activity zone. Session reads inside that operation continue to check identity, idle expiry, absolute expiry, and revocation; they no longer advance the human-idle timestamp. Ordinary UI reads still update the timestamp and retain the existing expiry timer. This isolates the known 15-second scheduler path without changing lockout, logout, password fallback, or absolute expiry behavior.

This does not prove all application reads correspond to human input. Other background or repaint-driven reads outside the scheduled-dispatch zone may still refresh activity. Before any convenience-sign-in work, replace implicit getter-based activity with a reviewed UI-input activity signal and explicitly classified service reads across the application. Until that broader boundary is complete, retain the current password sign-in and timeout settings.

### Convenience-sign-in threat model and gates

The requested Windows Hello flow remains deferred. Treat OS user verification as a possible local gate, not as Ventio authentication by itself. A future implementation must establish proof of possession of a non-exportable, workspace/user/device-bound key after fresh OS verification; bind that proof to a one-use challenge and credential generation; and issue the ordinary in-memory Ventio session only through the existing owner/session/lockout boundary.

Threats and required controls:

- **Stolen or shared device:** require fresh per-use OS verification, clear device-local enrollment controls, explicit Lock and Sign out, and keep the existing password path available.
- **Replay or cross-workspace use:** use a random, expiring, one-use challenge bound to the workspace, active owner, device enrollment, credential ID, and attempt; atomically reject consumed, stale, mismatched, or revoked challenges.
- **Credential lifecycle changes:** revoke enrollment and pending attempts after password change, recovery rotation, workspace restore/owner replacement, user disable, explicit removal, lock, and sign out. Recheck the exact initiating identity at session issuance.
- **Backup/restore:** never export a private key or OS credential. Treat a restored public enrollment record without its original device-bound key as unusable and require fresh password-authorized enrollment.
- **Offline database exposure:** the current SQLite factory review does not establish encryption at rest. Do not claim an OS key protects database contents, derive a database key from a cached password, or reuse Host credential storage for standalone sign-in.
- **Unsupported/cancelled verification:** fail closed for the convenience attempt, report a safe reason, and offer the unchanged password flow with existing failure accounting and lockout.

Technical feasibility is not yet verified: the repository does not establish the available Windows Hello API, its ability to enforce user verification for every private-key use, TPM/non-exportability guarantees on supported devices, or behavior under enterprise policy and recovery. Do not implement enrollment or a session bypass until those platform properties and backup/revocation semantics are independently verified and the owner explicitly approves the final design.

**Status:** BETA-020 remains `DEFERRED` for alternate sign-in. The scheduled idle-refresh mechanism has a source-level repair candidate, but the broader implicit-activity contract still requires targeted security verification before acceptance.

## BETA-REPAIR-10-R1 follow-up — starting main 0253a989e219112d5c1b3bbaf5005fa638d4f419

Static source inspection only. No tests, builds, runtime experiments, packaging, or Actions were run.

### Explicit sign-in, session, and revocation boundary

The existing password admission path verifies the supplied password against the active user row, enforces persisted lockout, rereads the row after expensive verifier work, compares the verifier and active state, checks the current workspace owner for owner-only sign-in, and checks the session generation before issuance. There is no password or verifier cache in the scheduler change. Password changes verify the current password, bind the write to the initiating session and current owner inside the transaction, compare the prior verifier, and invalidate sessions for the identity after commit. Recovery rotates the recovery verifier and password verifier together using a compare on the previous recovery verifier, then invalidates existing sessions. Logout and explicit Lock invalidate the in-memory token/generation. These are static observations, not concurrency verification.

`authenticatedLocalSession` continues to reject invalid tokens, clock rollback, 30-minute idle expiry, and 12-hour absolute expiry. `runScheduledWorkWithoutHumanActivity` only suppresses advancement of the human-idle timestamp in its private async zone; the getter still performs expiry checks, and the normal session revocation/generation logic remains active. BuilderStudioShell now wraps both the foreground start gate and the asynchronous scheduled-dispatch operation, including the 15-second poll's in-operation session reads, in that zone. No timeout was increased or removed.

The getter remains used by many service and UI paths, so this change does **not** establish a complete human-input activity model. A background read outside the scheduler zone may still refresh idle time. Proving a true human-idle policy requires classifying all service reads and introducing explicit user-input activity signals, followed by lock/expiry/revocation race coverage. Keep that as a security-design gap; do not treat the local scheduler fix as closure of the whole idle-activity concern.

### Windows Hello feasibility and deferred gate

The inspected code and repository documentation do not establish an available supported Windows Hello API, a per-use user-verification guarantee for every key operation, non-exportability/TPM behavior across supported devices, or enterprise-policy and recovery behavior. No enrollment API, alternate credential, auto-login, session-extension, verifier/recovery cache, encryption change, or fallback weakening is included. A Windows-specific feasibility spike and security review must establish those OS properties, challenge/replay protections, identity binding, explicit revocation, recovery, lock/sign-out behavior, and backup exclusion. The final design requires explicit owner approval before implementation. Until then the only feasible safe result is to retain password sign-in and the existing security boundary.

For any future design, backup/restore must never export a private key or OS credential; a restored public enrollment record without its original device-bound key must fail closed and require password-authorized reenrollment. SQLite encryption at rest remains unproven by the source review. Do not claim Windows Hello protects workspace data at rest or use a cached password/verifier as a data key.

**R1 disposition:** BETA-020 is `DEFERRED` for alternate sign-in and remains a security-design/OS-feasibility gate. The scheduler activity correction is a source candidate only; the wider human-idle contract and race behavior require later targeted verification.
