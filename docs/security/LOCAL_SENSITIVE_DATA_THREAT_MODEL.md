# Local sensitive-data threat model

**Scope:** Ventio's standalone local Flutter/Dart application, one local SQLite
workspace, its local diagnostics database, attachments and owner-created
backups. This document describes the application boundary; it does not claim
runtime acceptance of S045. Related assertions remain **NOT_RUN under D-005**.

## Assets and security boundary

Assets include local business-record values (including fields classified as
`sensitive`), identity verifiers and recovery material, workspace structure,
attachments, diagnostics, and named system secrets. Authentication establishes
an in-process local session. The store resolves current workspace identity,
roles and operation/record/field policy before returning protected record
values. A display mask is a presentation control; authorization must prevent
the unapproved original value from leaving the trusted data boundary.

The application uses SQLite for the workspace and diagnostics. Account password
and recovery values are represented by verifiers; the S040 backup contract
removes the owner/recovery verifier and authentication-attempt material from
backup snapshots, and restore requires owner reauthentication/reconfiguration.
This is not whole-database encryption. Named system secrets handled by the
settings secret store use the platform secure-storage integration where
available; that mechanism does not cover arbitrary business fields or every
local credential.

## Actors and assumptions

- **Authorized local user:** can access records and fields permitted by the
  active workspace policy. Authorized reads place their values in application
  memory and may allow copying or external capture.
- **Authenticated but unauthorized local member:** may use only grants and
  policies assigned to their verified current account. Missing or denied
  policy must fail closed; unauthorized fields must not be exposed by query,
  error, diagnostics, or another application-controlled route.
- **Unauthenticated local user:** must not obtain protected workspace data
  through application services. Access to workspace files is separately
  controlled by operating-system account permissions.
- **Local machine administrator or compromised OS account:** is outside the
  app-level authorization boundary. Such an actor may control the process,
  read files available to the account, inspect unlocked memory, replace or
  instrument binaries, change operating-system settings, or inspect backups
  they can access. Ventio does not claim to resist this authority.

The model assumes the operating system, device account isolation, and platform
secure-storage implementation behave as intended. It makes no constant-time or
timing-analysis guarantee.

## Data in storage, use, and transfer

- **Workspace database and attachments:** authorization controls application
  access. SQLite files and arbitrary business values are not asserted to be
  encrypted at rest by Ventio. Protect the device account and filesystem using
  operating-system controls.
- **Backups and restore:** owner authorization and the S020 backup/restore
  contract govern creation and restoration. S040 excludes local authentication
  verifier/attempt material as specified above. Business-record backup content
  remains readable to an actor who can read the backup; no blanket encryption
  claim is made. Preserve restore reauthentication, Host-pending markers, and
  no-replay behavior.
- **Diagnostics and errors:** diagnostics should contain allowlisted safe
  explanations and technical identifiers only. Raw business values, request
  payloads, and SQL values must not be persisted or exported as a result of a
  denied operation. Source-level S045 service coverage does not establish all
  log, UI, or platform sinks.
- **Clipboard and external capture:** a real local UI should expose only an
  authorized projection. Once a user or external process copies, photographs,
  records, or otherwise receives a value, Ventio cannot recall it.
- **Named system secrets:** platform secure storage is used only for the named
  settings secrets routed through that service. It is not a field-encryption
  service and does not protect values already disclosed to the process.

## Residual risk and exclusions

This model excludes protection against a local machine administrator, a
compromised kernel/OS account, physical observation, malware with equivalent
user privileges, unlocked-memory inspection, binary tampering, and copies made
by authorized users. It does not claim encrypted SQLite/backup contents,
constant-time operations, clipboard revocation, or protection for every secret
by OS secure storage. These limits remain even when application authorization
works correctly.

## S045 assertion reconciliation

The current dedicated source adds a synthetic authorized-owner exact-value
read, member field projection/denial through `LocalApplicationService`, and
diagnostics persistence/reopen/export sentinel checks (A02/A04). Those cases
are written and **NOT_RUN**. Test composition authenticates through a named
internal extension that is hidden from the public package barrel; ordinary
workspace navigation remains owner-only. No current local sensitive-value widget or
standalone business-record export route was identified; A01/A03 UI and
clipboard/export obligations remain open. A05's local report/print-result
surfaces remain open until implemented. A06 permission-revocation/cache
coverage remains open. A07's named secure-storage and S040/S020 backup/restore
assertions remain separate required source and runtime evidence. This document
addresses A08's local administrator limit and is not a claim that unrelated
assertions passed.
