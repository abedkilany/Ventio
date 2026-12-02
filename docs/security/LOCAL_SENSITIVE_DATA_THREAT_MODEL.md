# Local sensitive-data threat model

**Scope:** Ventio's standalone local Flutter/Dart application, one local SQLite
workspace, its local diagnostics database, attachments and owner-created
backups. This document describes the application boundary; it does not claim
runtime acceptance of S045. Related assertions remain **NOT_RUN under D-005**.
The integrated review base reconciled here is
`016706da6be222b02047747c5306fdc279d6a0ec` / tree
`a41286b95289c6c71f88d37ebf41aa16dcc51fc1`. This source delivery adds one
business-record copy assertion on its worker branch; that test and this
reconciliation remain pending review/integration.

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
This is not whole-database encryption. `FlutterSettingsSecretStore` delegates
to `flutter_secure_storage`, but source review found no production caller or
composition of `SettingsSecretStore` and no standalone local named-secret
consumer in this candidate. Host credential storage uses a separate
Host-specific path. Do not infer that the settings adapter protects any live
standalone secret; Windows/plugin behavior remains unverified.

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

## Local copy and output route inventory

Source review found no ordinary standalone local business-record export-to-
clipboard route. The workspace CSV action in
`packages/ventio_native_client/lib/src/platform/workspaces/parts/workspace_views.part.dart`
calls the Workspace `request('exports/page', ...)` boundary;
`WorkspacePage` documents that business records and reports always come from
an authorized Host request. It is Host-backed output, not local standalone
evidence.

The standalone diagnostics page has an explicit `Clipboard.setData` route that
copies local and optional Host diagnostics JSON. Its local events come from
`LocalDiagnosticsStore.recent()` and are intended to contain safe allowlisted
fields. `stage045_local_clipboard_boundary_test.dart` exercises a real member
field denial through `LocalApplicationService._observe`, then invokes this copy
action and asserts that the original field sentinel is absent from the copied
snapshot. It is **NOT_RUN**. `extension_details_page.dart` copies declarative
local package or customization JSON, not business records.
`device_management_page.dart` copies
pairing codes or rotated device credentials, which are separate operational
secrets and not record fields. Host setup, Host settings, and Host workspace
copy routes are Host-oriented, not local business-record exports.

The integrated `stage045_log01_observe_redaction_test.dart` adds one separate
source definition: it drives a real member's denied unreadable-field filter
through `LocalApplicationService._observe`, then checks the surfaced generic
error, diagnostics recent event, persisted event row, reopened store, and JSON
export for the raw sentinel. It remains **NOT_RUN** and proves only this
specific path and these named diagnostics sinks; it is not comprehensive
logging, crash/error, runtime, or Windows evidence.

`DynamicRecordDetailsPage` uses `SelectableText` and
`DynamicRecordFormPage` uses editable controllers for local record values.
The details page clears values from its constructor's `widget.record`, displays
a loading state, and waits for a current-session service projection or denial
before rendering record fields. A changed projected-record widget input also
clears the old detail projection before reloading. Fix `d30a2ca` closes the
reviewed initial stale-owner-snapshot rendering path in source; the fresh-page
and projection-change assertions remain NOT_RUN. This does not add a passive
permission-change event stream or prove that all application caches clear
immediately during an idle foreground session.

The S045 `stage045_sensitive_display_test.dart` source exercises both surfaces:
owner sees the exact sensitive value, while the member projection omits the
denied field; the form case checks owner controller contents after the member
projection replaces them. Fix `d30a2ca` adds the existing
`platform.extensions.read` grant required by the page's `listDocTypes` reload
and adds a fresh member page whose input is a stale owner snapshot, asserting
that sensitive text stays absent before the current member projection loads.
These assertions remain **NOT_RUN**. They demonstrate intended policy-driven
omission, not a separate sensitivity-triggered visual mask.

The new `stage045_sensitive_copy_boundary_test.dart` drives the existing
`SelectableText` context-menu copy action on the real local detail page. The
same-store verified owner copies the exact authorized sentinel; after switching
to the verified member, the service projection omits it and copying writes
only the readable title to the clipboard channel. This assertion is
**NOT_RUN**. It covers values written by these operations; it does not erase a
value copied earlier by an authorized user or prove OS clipboard behavior.

Local plain-text attachment previews also use `SelectableText`, but
`LocalRecordAttachmentService.open` requires the local owner authority, so they
are not an authenticated-member copy route. The first-run/recovery UI exposes
owner recovery material through a purpose-specific one-time `SelectableText`;
it is not a record field export. Selectable text can still be copied by its
normal platform context menu, so protection depends on the value being
authorized before it reaches the widget. The diagnostics clipboard assertion
separately exercises local `Clipboard.setData` and checks denial diagnostics
omit the record sentinel; both clipboard assertions are **NOT_RUN**. No ordinary
standalone local business-record export route was found. The details print
action is gated to `HOST_ACCEPTED` and queries the Host; it is not a local
standalone print route. Local report execution and its in-memory dialog are
real S044 output; all ten S044 report/navigation/dialog suites (28 authored
definitions) remain NOT_RUN and do not establish S045 sensitivity
classification across report filters, grouping, sorting, aggregates, or
output.
- **Named system secrets:** `FlutterSettingsSecretStore` is an adapter to
  platform secure storage, but no production `SettingsSecretStore` consumer or
  standalone local named-secret flow was found in this candidate. Host
  credential storage is a separate Host-specific route. The adapter is not a
  field-encryption service and does not protect values already disclosed to the
  process.

## Residual risk and exclusions

This model excludes protection against a local machine administrator, a
compromised kernel/OS account, physical observation, malware with equivalent
user privileges, unlocked-memory inspection, binary tampering, and copies made
by authorized users. It does not claim encrypted SQLite/backup contents,
constant-time operations, clipboard revocation, or protection for every secret
by OS secure storage. These limits remain even when application authorization
works correctly.

## S045 assertion reconciliation

The S045 sources contain nine authored test definitions across eight files and are
**NOT_RUN**: the service/diagnostics test covers authorized exact access,
member field projection, generic denial, and persistence/reopen/export
(A02/A04); `stage045_log01_observe_redaction_test.dart` covers one additional
real member unreadable-field-denial `_observe` path and its surfaced error plus
recent, persisted, reopened, and JSON-exported diagnostics sinks only; the
display test covers owner detail values, member omission, projection
replacement and stale initial input clearing (A01); the detail-copy assertion
proves owner exact copy and member authorized-projection copy (A01/A03); the
diagnostics clipboard test covers diagnostics JSON (A03/A04); the revocation
test covers controller/detail clearing at the next denied save
boundary (A06); and the backup/restore test checks an independent external
in-memory sentinel and owner reconfiguration but does not integrate with the
actual settings secure-storage plugin or simulate Windows DPAPI (A07). Test
composition authenticates through a named internal extension hidden from the
public package barrel; ordinary workspace navigation remains owner-only.

No ordinary standalone local business-record export route was identified.
S044 provides local report execution and report UI; its ten
report/navigation/dialog source suites remain NOT_RUN and do not establish
sensitive-classification behavior across report filters/results. S045 has not
established every business-text clipboard interaction, Windows secure-storage
behavior, or the S020 backup/restore gate. These are open acceptance
obligations. This document addresses A08's local administrator limit and is not
a claim that any S045 or prerequisite assertion passed.
