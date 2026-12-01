# Stage 039 — Authentication and sessions

**Status:** S039 implementation and mandatory assertions are integrated in `worker/vads-wave-01`; all verification is NOT_RUN under D-005. **Implementation base:** `852b112397b5278378e0e53a8451b7ae5422f971` / tree `e0cf9f9ba379e10d9bb6321765b5ac17d4f4ea37`. **Worker delivery:** `d8d116c9b254db2f79da74f0e091721fffafa3a` plus identity-interest cleanup repair `a550714f0f0fef986d45639eecf33074b9f2b551`. **L-008 checkpoint:** `5338bc0a570fd0b72f123168a4e985e4a1438b17` adds the current-owner guard to permission-policy resolution; no verification was run. The final integrated S039 assertions remain part of the single end-of-wave gate after S040's verifier contract is implemented. **Map updated:** 2026-12-02.

## Roadmap trace

Roadmap reference **70**, Essential, LOCAL; prerequisites **S037 and S038**.

| Roadmap requirement / criterion | Assertion identity and evidence target | Current source/test surface and disposition |
|---|---|---|
| Extend S000 password-verified owner sign-in to local sign-in without Host transport; derive session identity from verified credentials, never a caller-supplied user ID | `S039-AC01`: normalized username plus password establishes the immutable persisted user/workspace identity; mismatched credentials do not create or replace it; the owner-only public authentication call still rejects MEMBER credentials | `LocalIdentityRepository.authenticateLocalUser` authenticates any active account only at the internal repository boundary. `authenticateLocalOwner` remains the only forwarded store API and filters to the immutable owner pointer. Tests: `local_authentication_session_test.dart` — “owner sign-in is preserved and internal member sign-in is least privilege”; “verified sign-in replaces the active session and binds identity to credentials”. No Host transport is involved. |
| Add local lock/logout and session identity | `S039-AC02`: lock/logout invalidate the active token immediately; protected local session state is absent until a fresh verified sign-in | Repository session token invalidation is covered by “locking invalidates the session token immediately” and “logout during verifier work cannot be undone by late authentication”; existing `extension_store_test.dart` still covers service denial after sign-out. |
| Enforce idle and absolute expiry, plus revocation | `S039-AC03`: session is rejected at/after 30 minutes idle or 12 hours absolute, measured in UTC; backward clock movement expires it; an expired session cannot be used at a local session boundary | `authenticatedLocalSession` checks UTC deadlines at every repository-backed authenticated local boundary, invalidates on clock reversal, and refreshes idle activity only for a valid live session. `_requireLocalPermission`, `requireAuthenticatedLocalOwner`, and `_requireCurrentOwner` consume this checked getter. Tests: “idle expiry is enforced at the exact 30-minute boundary”; “absolute expiry wins despite activity and clock reversal expires”. Revocation by logout is covered by the racing-auth test; account-disable revocation during verifier work has a separate assertion. |
| Keep disabled accounts and expired/revoked sessions unable to act | `S039-AC04`: disabled user cannot sign in; disabling an account clears matching sessions held by open repositories for that workspace/user | Test: “disabled users cannot sign in after owner disables the account” first signs a member into a second internal repository, then disables that identity through the owner repository and confirms the member session is cleared. The existing S037 test still proves member sign-in is unavailable through the owner-only facade before S039–S045 acceptance. |
| Keep S000 owner login functional and enabled for standalone use | `S039-AC05`: owner signs in with correct credentials and retains the reserved `*` capability; owner session is volatile across repository reopen; wrong credentials do not extend existing idle time | Tests: “owner sign-in is preserved and internal member sign-in is least privilege”; “wrong credentials preserve the existing session without extending it”; “session state is lost when its repository is reopened”. Reopen starts with no session and requires fresh owner credentials. Existing S037 owner-preservation/reopen assertions remain unchanged. |

## Minimum automated test trace

The roadmap minimum test set maps to these assertions. Test descriptions below name behaviors, not future API methods; implementation and tests must use the coordinator-frozen S039 contract after S038 delivery.

| Minimum test obligation | Suggested assertion identity | Required proof |
|---|---|---|
| Wrong credentials | `S039-MIN01` | “wrong credentials preserve the existing session without extending it” checks bad password, unknown user, preservation, and exact idle timeout after failed attempts. |
| Disabled user | `S039-MIN02` | “disabled users cannot sign in after owner disables the account” proves persisted disabled state blocks internal local authentication. |
| Expiry | `S039-MIN03` | Deterministic injected clock assertions cover idle edge, absolute edge under activity, and backward clock invalidation. |
| Logout / lock | `S039-MIN04` | Lock clears the current token; logout racing pending verifier work leaves no session. |
| Restart/session policy | `S039-MIN05` | “session state is lost when its repository is reopened” proves volatile session state and successful subsequent owner reauthentication. |
| Concurrent session changes | `S039-MIN06` | “logout during verifier work cannot be undone by late authentication” proves logout wins over pending authentication; “account revocation cancels pending sign-in without clearing another account” proves a disabled target cannot reauthenticate while the owner session in another repository remains live. Auth transitions are serialized per repository. |
| Attempted identity spoofing | `S039-MIN07` | Owner-only entrypoint rejects member credentials; internal member sign-in binds identity to that member's verified credentials; a member password cannot authenticate the owner name. No caller-supplied identity parameter exists. |
| Final integrated run after S040 | `S039-FINAL01` | Rerun relevant S037, S038, S039, and S040 assertions after verifier hardening; keep owner login functional and all local session checks passing together. NOT_RUN pending that dependency. |

The S039 assertions are written in `packages/ventio_native_client/test/identity/local_authentication_session_test.dart`; all are NOT_RUN. No tests, analyzers, format checks, builds, or Actions were run by this worker.

## Source and compatibility surfaces

- `packages/ventio_native_client/lib/src/identity/local_identity_repository.dart`: normalized active-account credential verification, owner-pointer binding, per-repository volatile identity/token, serialized auth transitions, immediate logout/lock invalidation, per-workspace account-disable invalidation across active repositories, and UTC idle/absolute expiry checks. `authenticateLocalUser` is an internal repository method and is deliberately absent from the identity port and public LocalExtensionStore facade. Permission-policy resolution now requires a valid current owner session under L-008 until S041 changes that boundary.
- `packages/ventio_native_client/test/identity/local_authentication_session_test.dart`: isolated synthetic SQLite fixtures and S039 minimum assertions. It exercises the internal repository boundary without exposing non-owner sign-in through application or public store APIs.
- `packages/ventio_native_client/lib/src/identity/local_workspace_service.dart`: application boundary for local sign-in and sign-out; keep this path independent of Host authentication and transport.
- `packages/ventio_native_client/lib/src/platform/onboarding/local_workspace_gate_page.dart`: current owner sign-in gate and authenticated callback. Include UI assertions only if S039 changes the gate/session lifecycle; do not widen S039 into a UI redesign.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`: compatibility facade and local session forwarding boundary; preserve existing consumers while the security contract evolves.
- `packages/ventio_native_client/test/identity/local_user_administration_test.dart`: S037 owner preservation, member-disabled/non-owner-auth-unavailable boundary, owner reopen and migration assertions. This is prerequisite evidence, not a substitute for S039 tests.
- `packages/ventio_native_client/test/application_manager/extension_store_test.dart`: existing signed-out local-service denial around “Custom-field overlay writes require the authenticated local owner.” Keep its service-boundary assertion intact.
- `packages/ventio_native_client/test/platform/backup/local_workspace_restore_service_test.dart`: restored-owner reconfiguration and post-restore authentication surfaces; retain the S020 post-S045 restore/reauthentication gate obligation.
- `packages/ventio_native_client/test/administration/session_race_test.dart` covers Host credential-vault session races. It is Host-specific and does **not** satisfy S039 local session tests; do not reuse its Host transport/session contract as local auth.

S037 deliberately keeps non-owner accounts unavailable through the public store boundary. S038 establishes durable roles and assignments but does not enable non-owner authentication. The internal `LocalIdentityRepository.authenticateLocalUser` verification boundary is absent from `LocalIdentityStorePort`, `LocalExtensionStore`, and application/UI composition; do not expose it there before S037–S045 pass. A repository holds one active session; a successful verified sign-in replaces only that repository's session, while another store's current session remains isolated. Failed credentials neither create, replace, nor refresh an existing session. UTC idle expiry is 30 minutes and absolute expiry is 12 hours; a clock reversal expires the session. These checks run at every repository-backed authenticated local boundary. Logout/lock invalidates the private token immediately, a late verifier completion cannot restore it, and disabling a user invalidates matching sessions across open repositories for that workspace. Reopen has no session state and requires fresh verified credentials. S040 is a required integrated recheck because S039 must consume its vetted verifier contract. Preserve dormant Host identity, role, pairing, and synchronization behavior; this S039 path adds no Host transport.

## End-of-wave selector inventory (NOT_RUN)

The current manual workflow is `.github/workflows/windows-cloud-verification.yml`; its selector script is `tools/verification/Invoke-LocalWindowsVerification.ps1`. For focused tests, the workflow supports `operation=test-file` and `operation=single-test`, with `test_path` relative to `packages/ventio_native_client` and `test_name` as a plain test name.

The S039 test file is included in the consolidated end-of-wave batch after all 20 stage implementations and mandatory tests are reviewed. D-005 prohibits dispatch or local execution during development. The selector below is an inventory item only; it is not authorization to run it now:

```powershell
gh workflow run windows-cloud-verification.yml --ref worker/vads-wave-01-s039 -f operation=test-file -f test_path=test/identity/local_authentication_session_test.dart
```

If a single assertion fails in the authorized consolidated batch, use `single-test` on that same path with its exact committed test title. Preserve S037 and S038 coverage in the consolidated batch where affected by integrated identity changes.

After all 20 stages are delivered, Lead review releases one deduplicated comprehensive batch. Include the S037 identity file, delivered S038 role file, S039 authentication/session file, S040 verifier assertions, and other required roadmap checks on the pinned candidate. Record run ID, SHA/tree, status, exit/counts, and available artifact/log evidence. Following any fix, rerun only failed or directly affected assertions; never repeat the comprehensive batch without separate Owner authorization.

## Blockers and limits

- S038 implementation is integrated but its focused verification is pending. S039 implementation now consumes that schema/identity contract; S039 is not internally accepted while prerequisite evidence and its own authorized selectors remain pending.
- S040's vetted verifier contract and implementation remain outstanding; D-005 suspends all execution until the end-of-wave gate.
- L-008's owner-session permission-resolution boundary is present, while the separate S038 role-admin regression remains with its assigned worker. S040's vetted password-verifier contract and integrated S037–S040 recheck remain outstanding.
- S037 tests and existing Host session tests do not prove the full S039 minimum test set. Current evidence is source/test inventory only; there is no S039 passing evidence, no stage internal pass, and no central acceptance claim.
