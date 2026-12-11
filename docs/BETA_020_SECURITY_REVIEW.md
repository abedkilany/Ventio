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
