# Stage 039 — Authentication and sessions

**Status:** acceptance/assertion map only; no S039 implementation or S039 test delivery is claimed. S038 is in progress and is a hard prerequisite. The final integrated S039 authentication assertions must be repeated after S040 completes its vetted password-verifier contract. **Inspected candidate:** `30b1afed9897162bf0ada01132eb12e919313d3a` / tree `69e5d9fb232340cfb0b157165c09b077f00ad3ed`. **Map prepared:** 2026-12-01T23:33:40+02:00.

## Roadmap trace

Roadmap reference **70**, Essential, LOCAL; prerequisites **S037 and S038**.

| Roadmap requirement / criterion | Assertion identity and evidence target | Current source/test surface and disposition |
|---|---|---|
| Extend S000 password-verified owner sign-in to local sign-in without Host transport; derive session identity from verified credentials, never a caller-supplied user ID | `S039-AC01`: successful credential verification yields the exact persisted account/workspace identity; wrong credentials yield no session; supplied or substituted identity cannot alter the authenticated identity | Existing owner-only path: `LocalIdentityRepository.authenticateLocalOwner` verifies `AccountPassword` and checks `local_workspace.owner_user_id`; wrapper path is `LocalWorkspaceService.signIn` and `LocalWorkspaceGatePage`. Add S039 focused assertions once S038's role/account contract is integrated. Existing owner-only method cannot yet establish non-owner identity. No Host transport is involved in this local path. |
| Add local lock/logout and session identity | `S039-AC02`: lock invalidates the active local session; logout clears it; subsequent protected local action is denied until a fresh verified sign-in | Existing owner sign-out clears the repository's in-memory `_localSession`; `requireAuthenticatedLocalOwner` and service permission checks reject missing session. `extension_store_test.dart` currently verifies a local service write is rejected after owner sign-out. S039 must add explicit lock/logout/session lifecycle coverage for the final local session contract. |
| Enforce idle and absolute expiry, plus revocation | `S039-AC03`: session is rejected at/after each configured expiry boundary and after revocation; an expired/revoked session cannot authorize a protected action | `LocalIdentityRepository` currently retains an in-memory session token but has no idle/absolute expiry or durable session revocation contract. Add deterministic-clock assertions against the approved S039 session behavior after its interface is frozen. |
| Keep disabled accounts and expired/revoked sessions unable to act | `S039-AC04`: disabled account cannot sign in; if disabled after sign-in, its existing session is rejected; expiry/revocation denies a protected operation | `local_user_administration_test.dart` already proves MEMBER sign-in is unavailable in S037 and disabled state persists across reopen; this is a prerequisite boundary only, not S039 local authentication. S039 needs disabled-account denial through the actual local sign-in path and post-sign-in disable/revocation behavior. |
| Keep S000 owner login functional and enabled for standalone use | `S039-AC05`: owner can sign in with correct credentials before and after reopen; owner remains the singleton workspace owner; wrong credentials do not establish a session | Existing coverage: `local_user_administration_test.dart` “owner identity survives reopen and blocks a second workspace” and “v25 upgrade preserves owner credentials and unrelated Host data”; broader owner-authenticated operations are exercised by application-manager tests. Add an explicit wrong-credential negative assertion to the S039 suite; existing tests do not establish full S039 session semantics. |

## Minimum automated test trace

The roadmap minimum test set maps to these assertions. Test descriptions below name behaviors, not future API methods; implementation and tests must use the coordinator-frozen S039 contract after S038 delivery.

| Minimum test obligation | Suggested assertion identity | Required proof |
|---|---|---|
| Wrong credentials | `S039-MIN01` | Wrong password and unknown username do not create or preserve an authenticated session. |
| Disabled user | `S039-MIN02` | Disabled user cannot authenticate; disabling an already authenticated user makes the session unusable on the next protected operation. |
| Expiry | `S039-MIN03` | Deterministic clock checks idle and absolute expiry edges; expired sessions cannot act. |
| Logout / lock | `S039-MIN04` | Logout and lock clear/revoke active authority; the next protected operation is denied. |
| Restart/session policy | `S039-MIN05` | Close/reopen behavior matches the explicitly approved policy: test whether process restart invalidates session state or invokes an approved restoration flow, and require any restoration to revalidate identity. Do not infer the persistence policy before the contract is frozen. |
| Concurrent session changes | `S039-MIN06` | Deterministically interleave sign-in, logout/lock, disable/revoke, and expiry refresh; a late operation cannot restore an invalidated session or act under stale identity. |
| Attempted identity spoofing | `S039-MIN07` | Caller-supplied IDs or a session object for another account/workspace cannot change the principal used by a protected local operation. |
| Final integrated run after S040 | `S039-FINAL01` | Rerun the relevant S037, S038, and S039 assertions after S040's verifier hardening; require owner sign-in to remain functional and all local session checks to pass together. |

These are planned assertion obligations, not delivered or passing tests. The assigned work is documentation only. No tests, analyzers, format checks, builds, or Actions were run by this worker.

## Source and compatibility surfaces

- `packages/ventio_native_client/lib/src/identity/local_identity_repository.dart`: current local credential verification, owner-pointer binding, in-memory session identity, sign-out, and local-session authorization checks. S039 source ownership may change after S038; re-trace the delivered contract rather than relying on current method names.
- `packages/ventio_native_client/lib/src/identity/local_workspace_service.dart`: application boundary for local sign-in and sign-out; keep this path independent of Host authentication and transport.
- `packages/ventio_native_client/lib/src/platform/onboarding/local_workspace_gate_page.dart`: current owner sign-in gate and authenticated callback. Include UI assertions only if S039 changes the gate/session lifecycle; do not widen S039 into a UI redesign.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`: compatibility facade and local session forwarding boundary; preserve existing consumers while the security contract evolves.
- `packages/ventio_native_client/test/identity/local_user_administration_test.dart`: S037 owner preservation, member-disabled/non-owner-auth-unavailable boundary, owner reopen and migration assertions. This is prerequisite evidence, not a substitute for S039 tests.
- `packages/ventio_native_client/test/application_manager/extension_store_test.dart`: existing signed-out local-service denial around “Custom-field overlay writes require the authenticated local owner.” Keep its service-boundary assertion intact.
- `packages/ventio_native_client/test/platform/backup/local_workspace_restore_service_test.dart`: restored-owner reconfiguration and post-restore authentication surfaces; retain the S020 post-S045 restore/reauthentication gate obligation.
- `packages/ventio_native_client/test/administration/session_race_test.dart` covers Host credential-vault session races. It is Host-specific and does **not** satisfy S039 local session tests; do not reuse its Host transport/session contract as local auth.

S037 deliberately keeps non-owner accounts unavailable. S038 establishes durable roles and assignments but does not enable non-owner authentication. Do not enable non-owner sign-in before S037–S045 pass. S040 is a required integrated recheck because S039 must consume its vetted verifier contract. Preserve dormant Host identity, role, pairing, and synchronization behavior; this S039 path adds no Host transport.

## Future smallest Windows selectors

After S038 contract and implementation are delivered, freeze S039's local session contract, then author the focused S039 assertions in the agreed test surface. The current manual workflow is `.github/workflows/windows-cloud-verification.yml`; its selector script is `tools/verification/Invoke-LocalWindowsVerification.ps1`. For focused tests, the workflow supports `operation=test-file` and `operation=single-test`, with `test_path` relative to `packages/ventio_native_client` and `test_name` as a plain test name.

Use one `test-file` dispatch for the actual committed S039 test file once its path exists. If an isolated failing assertion needs diagnosis, use `single-test` with that same real file path and exact committed test name. Preserve the current S037 prerequisite regression with `operation=test-file`, `test_path=test/identity/local_user_administration_test.dart` when S039 changes account-authentication interaction. Add the actual S038 roles test path only after it is delivered and confirmed. Do not guess a future S039 filename, API name, test title, or selector path.

After S040 completes, the coordinator should run the smallest relevant final integrated set: S037 identity file, the delivered S038 role file, the delivered S039 authentication/session file, and the S040 verifier file or other directly affected verifier assertions. Use the exact tested candidate ref and record run ID, SHA/tree, status, exit/counts, and available artifact/log evidence. These are future selector recommendations only; no selector was dispatched from this assignment.

## Blockers and limits

- S038 is in progress; S039 implementation/acceptance cannot complete before the hard role prerequisite and frozen local identity contract are available.
- The final integrated S039 run remains pending S040's vetted verifier contract and authorized coordinator verification.
- The current candidate's owner-only in-memory session has no S039 expiry/revocation model; this map defines assertion targets but does not propose the future API or concurrency mechanism.
- S037 tests and existing Host session tests do not prove the full S039 minimum test set. Current evidence is source/test inventory only; there is no S039 passing evidence, no stage internal pass, and no central acceptance claim.
