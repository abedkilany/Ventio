# Stage 046 — Audit trail

**Status:** implementation and required test source are integrated; all S046 assertions are **NOT_RUN**. No stage acceptance or credit is claimed. This trace is refreshed against integrated candidate `28eae86e01556d82d7f9ff43732f5ff65f0bca1a` / tree `73238f300b04edd2c07f373cbe401443c5f439f1`. The S046 source/test baseline comprises implementation commit `5d73ef8210e82e37a7817ed61fb1c496ad8f1dca` / tree `792633f1846cda4888770f29c4f984e42c52d94d`, contract repair `23b8a561fd2e9abbb39807c80207c07c7c91543d` / tree `f3b9ae0cda98bcea6374072c78787aaae7b23930`, and test-source commits `17db8f53228aaa98c8ac010b03c6d5cca6ebd56a`, `0adc335bf572006b82bd420df80645879faec6ce`, and `28eae86e01556d82d7f9ff43732f5ff65f0bca1a`. The source/test baseline is not an acceptance result. D-005 prohibits verification execution until the authorized consolidated gate.

## Roadmap trace

**Reference:** 74 · **Classification:** Essential · **Scope:** LOCAL  
**Prerequisites:** S003, S039, S041, S045  
**Implementation requirements:** record durable actor, action, target, timestamp, outcome, and correlation for security/data/package/admin actions; audit successful changes atomically where appropriate; redact sensitive fields; restrict access; document local tamper limits.  
**Acceptance criteria:** auditable operations generate attributable events; unauthorized attempts are recorded safely; ordinary users cannot alter audit through app services; do not claim tamper-proof protection against an OS administrator.  
**Minimum tests:** create/update/delete, role change, package update, denied request, event consistency, rollback semantics, retention, and unauthorized audit access.

## Integrated implementation trace

The source adds an internal `local_audit_events` table to the authoritative local workspace SQLite database. `LocalAuditEvent` is declared in `packages/ventio_native_client/lib/src/audit/local_audit_event_repository.dart`. The row contract is `sequence` (autoincrement primary key), unique `event_id`, UTC `occurred_at_utc`, nullable verified `actor_user_id`, closed-catalog `action` and `target_kind`, nullable opaque UUID-like `target_id`, `outcome`, nullable closed-catalog `reason_code`, and operation `correlation_id`. The table has no foreign key to users and stores no record values, labels, package names, permission scopes, passwords, or session material. The table is created additively during store open; current DB `user_version` remains 28, and S020 schema-version/preflight rules were not changed.

The closed success action catalog is `record.create/update/delete`, `user.create/enable/disable`, `role.create/update/delete/assign/revoke`, `permission.grant/deny/remove`, and `package.install/update/activate/disable/remove`; denied attempts use `authorization.denied`. Target kinds are `record`, `user`, `role`, `role_assignment`, `permission`, `package`, and `workspace`. Denial reason codes are `local_permission_denied`, `local_identity_required`, `local_owner_required`, and `local_policy_unavailable`. Event identity, timestamp, actor, IDs, and correlation are repository-owned or derived from trusted internal boundaries, never caller actor input.

Successful events append through the existing mutation transaction/executor. A correlation ID is generated before the operation and reused through retrying transaction execution. Denial events are written separately on a best-effort basis after authorization failure and do not replace the original denial if persistence fails. Reads and failed, invalid, or no-op operations do not emit success events. Host mutations remain separate from the local audit path.

Package installation routes `LocalExtensionStore.installLocalPackage` and `installBundle` through the single lifecycle install transaction. A successful first install emits one `package.install`; an update emits one `package.update`; reinstalling an uninstalled package emits one `package.install` even when the version matches. An already-installed same-version no-op and failed checksum/import emit no event. Read-only package preview emits none.

`LocalAuditTrailService` is an internal, non-root-exported owner-only read boundary. Each read rechecks the live owner session. `readRecent` is newest-first by sequence, `beforeSequence` is exclusive, default limit is 100, and requested limits clamp to 1..10,000. Append pruning keeps at most the newest 10,000 and removes entries older than 365 days, whichever rule is tighter. No standalone audit UI, public route, or permission key was added. Existing S041 boundaries and the L-017 no-public-member exposure gate remain in force.

## Test-source inventory

`packages/ventio_native_client/test/audit/local_audit_trail_test.dart` contains seven authored test definitions. Every definition and assertion remains **NOT_RUN**:

1. `real record, identity, role, permission, and package mutations append durable correlated events` — asserts record CRUD, user/role/permission and package lifecycle events, UTC time, order, correlation, persistence after reopen, and omission of seeded secrets/labels.
2. `real package install and update transactions append once while failed and no-op imports append none` — covers successful install/update, same-version installed no-op, invalid checksum, and same-version reinstall after uninstall.
3. `audit reads require the live owner and denied mutations record only safe metadata` — exercises member read denial, denied protected mutation, safe denial catalog and omission of seeded sensitive values, plus owner sign-out recheck.
4. `audit insert failure rolls back the protected record write and no-op creates no event` — injects an audit insert failure to assert mutation rollback, then covers a no-op.
5. `retention prunes events older than the frozen UTC age limit` — advances the controlled clock and checks the 365-day retention boundary.
6. `one real append retains exactly the newest 10,000 events in sequence order` — seeds 10,000 events, appends through a real operation, verifies cap/order, and checks lower/upper read-limit clamping.
7. `backup restore preserves audit identity and Host-pending metadata behind owner reauthentication` — exercises local backup/restore source, owner reauthentication gate, event IDs/sequences, and a Host-pending record marker.

This inventory describes authored source only. It does not report execution, pass counts, or platform evidence.

## Remaining acceptance obligations

- **S020 and Windows restore:** the authored backup/restore case uses the FFI SQLite test fixture. It does not establish the required Windows runtime backup/restore behavior, restore/preflight compatibility, owner reauthentication in the deployed Windows application, or preservation of real Host-pending work through S020 recovery. Complete the mandatory S020 and Windows/runtime acceptance in the authorized batch.
- **Runtime and regression gates:** S046's seven definitions are all **NOT_RUN**. S003 transaction/recovery behavior, S039 live-session expiry/revocation, S041 concurrent/direct-operation authorization, S045 sensitive-data boundaries, and relevant S020/S021/S025/S031 regressions remain subject to their own integrated gates. No verification command, build, analyzer, formatter, or Action was run for this trace.
- **Access and lifecycle coverage:** source provides owner-only internal reads and current-session rechecks; test source covers member denial and owner sign-out, but session expiry/revocation timing, concurrent reads/writes, and all individual administrative lifecycle combinations remain runtime evidence obligations. No ordinary app API exposes audit mutation.
- **Retention and resilience:** source performs age/count pruning on append. Runtime stress, transaction-failure behavior across supported SQLite/Windows configurations, and backup restoration at retained-boundary conditions remain unverified.
- **Tamper boundary:** document and communicate that this app-level SQLite audit trail is not tamper-proof against an OS/machine administrator or direct database replacement. No cryptographic integrity or externally anchored log is claimed.
- **Host separation:** local audit events do not replace Host/PostgreSQL audit functionality and do not audit Host-side changes. LocalCommandQueue/Host-pending data remains its separate source of synchronization state.

## Verification record

**Status for every assertion above: NOT_RUN.** D-005 defers test runners, analyzers, format checks, builds, and GitHub Actions to the Lead-authorized consolidated batch. This source trace grants no verified stage credit and does not close S020, Windows runtime, or dependent-stage acceptance obligations.
