# Stage 045 — Sensitive-data protection acceptance trace

**Status:** Current integrated source candidate `ba92930ccee8d0b8867ff22cd750f350cc6ff22c` / tree
`b9cd1d1cd7e17bd8ab962d29a67d595e32fa136b` contains ten integrated S045 source
definitions across nine files. The historical source snapshot below records earlier candidate context. All ten remain **NOT_RUN under D-005**. This is
source delivery: the candidate contains the implementation and all mandatory
S045 test definitions, including the Builder classification assertion.
Internal integration proof: the security cases use real local services, the
same workspace, and verified credentials, but remain authored source and have
not been executed; no runtime proof is claimed. Public release acceptance:
not granted; the candidate keeps ordinary member navigation owner-only, and no
public member exposure is authorized before the S037–S045 gate. The
sensitive-copy assertion covers the actual detail-page copy surface, but does
not prove platform/OS clipboard behavior. Remaining limits are listed per
criterion.

**Roadmap identity:** S045, Reference ID 123, Essential, LOCAL.
**Prerequisites:** S040, S042, S043, S044. S041 is also a required security
boundary. This work builds on the S045 assignment base
`df7464320f268b024c93116e43b7825c99cb014d` / tree
`7b909122fd8bf9b25afa7b4c4f1b010ba13dc9d1`; the coordinator's documentation-
only S043 L-017 trace `0ddbe55947970c45920f7f3dd1a3f1eb086c6f0c` is included.
The source repair was reviewed against an earlier candidate; current integrated source is `9a2c449207f8a434bf87555548bdf3479c47ed67` / tree `632deeac3f06590c4fb85e7f4361a6321f7a2aee`. It includes `d30a2ca` for
current-projection-only initial detail rendering, LOG01 source definition
`ef5ad86908bb6e7ce8b278ff20830249c8bb0d4d` integrated by `cd127a3`, and the
S045 local report-result sensitivity source definition. Commit `6d710dc`
integrates the verified owner/member business-record copy assertion. S046's
L-020 audit implementation and nine source test definitions are also
integrated in this candidate; all remain **NOT_RUN**. No runtime evidence or
S045/S046 acceptance is claimed.

## Scope and claim boundary

S045 requires local sensitivity classification and protection in UI, exports,
logs, and diagnostics; non-disclosure of original values to unauthorized
users; OS-protected secret storage where applicable; and a documented local
machine-administrator threat limit. Classification, presentation, policy, and
encryption are separate controls. A display mask cannot authorize access,
encrypt SQLite or backups, or prove that unauthorized code never received the
value. Local record and field policy must prevent disclosure at the service
boundary.

The S040–S044 implementation and mandatory test sources are delivered but
remain TEST_PENDING / NOT_RUN under D-005. S041 is reconciled under L-015,
S042 under L-014, S043 under L-016/L-017, and S044 report/navigation work is
implementation-authored with its assertions NOT_RUN. L-017 authorizes only an
internal, credential-verifying member composition seam; it does not close
prerequisite gates or enable member navigation in the public application.
Local diagnostics redaction and S040 backup sanitization do not prove every
business-data sink or blanket at-rest encryption.

Host/PostgreSQL authorization, Host field masks, Host diagnostics, pairing
secrets, and Host secure credential storage are dormant in the standalone
local product path. `FlutterSettingsSecretStore` delegates to
`flutter_secure_storage`, but source review found no production caller or
composition of `SettingsSecretStore` and no standalone local named-secret
consumer in this candidate. `AccountPassword` is a verifier, not field
encryption. No constant-time or timing-analysis guarantee is made. The local
machine administrator is outside the app-level authorization boundary.

## Acceptance trace

Assertion IDs below are proposed trace identifiers for the eventual integrated
acceptance ledger. Existing test names are source assertions only; none is
promoted to a pass.

| ID | Roadmap requirement / criterion | Current source/test evidence | Remaining obligation |
|---|---|---|---|
| S045-A01 | Define sensitivity classification and masking in local UI | `DocTypeDefinition.kind` accepts `sensitive`. Source review found `DocTypeBuilderPage._save` hardcoded every edited DocType to `operational`, silently demoting sensitive metadata. The integrated repair preserves the existing kind on edit while new DocTypes retain the operational default. Integrated `stage045_sensitive_classification_builder_test.dart` imports a sensitive DocType package, edits and saves its metadata, then closes/reopens the store and asserts the classification remains `sensitive`. `stage045_sensitive_display_test.dart` exercises owner exact detail display, member field omission, replacement of an existing owner projection with a member projection, and fresh-page construction using a stale owner snapshot after member authentication. Fix `d30a2ca` adds the existing `platform.extensions.read` grant needed by `listDocTypes`, and `DynamicRecordDetailsPage` clears input values and shows a loading state until current-session projection arrives. `stage045_sensitive_copy_boundary_test.dart` exercises the existing detail `SelectableText` copy surface against owner and member projections. | All assertions remain NOT_RUN. The classification round-trip source assertion is integrated in this candidate. The display cases establish intended authorized display and policy-driven omission, not a sensitivity-triggered visual mask or caller-supplied mask. The fresh-page assertion checks no sensitive SelectableText/value is exposed before the member projection loads. Ordinary navigation remains owner-only. Authorized owner copy is exact; a member can copy only the readable projection. |
| S045-A02 | Unauthorized users never receive original sensitive values; masking cannot reverse ordinary UI/API denial | `stage045_sensitive_data_protection_test.dart` seeds a unique sentinel, proves owner exact read and member projection, then exercises unreadable-field filter denial through real `LocalApplicationService`. New `stage045_local_report_result_sensitivity_test.dart` proves owner report results retain exact protected group values; a same-store member's protected filter is denied generically, and the actual Extension Details saved-report action returns only the authorized summary projection. | All source assertions remain NOT_RUN. The new case covers this saved local report path and direct filter input; it does not replace direct-ID, list, child, conflict, revision, update, or broader error-route reconciliation to S042/S043 contracts and the authorized integrated gate. No public caller-selected identity/session seam is added. |
| S045-A03 | Protect original values in local export and clipboard | `stage045_sensitive_copy_boundary_test.dart` uses the actual `DynamicRecordDetailsPage` `SelectableText` toolbar and captures the platform `Clipboard.setData` call. The verified owner copies the exact sensitive sentinel. After authentication switches to the real member, the record service returns only the allowed title, the protected sentinel is absent from selectable widgets, and copying the visible title writes only that authorized value. `stage045_local_clipboard_boundary_test.dart` separately invokes the real diagnostics JSON clipboard action after a member field-filter denial and confirms the copied event omits the sentinel. | Both source assertions remain NOT_RUN. The test validates only values copied by these actions; Ventio cannot retract data previously copied by an authorized user or external process. Source review found no ordinary standalone local business-record export route. The local report result is an in-memory S044 dialog, not a business-record export endpoint. The details print action is gated to `HOST_ACCEPTED` records and queries the Host, so it is Host-backed evidence, not a local print route. Host workspace CSV is also outside local evidence. Do not invent a route or claim copied external values can be recalled. |
| S045-A04 | Do not leak through logs, diagnostics, or errors | `stage045_sensitive_data_protection_test.dart` covers its member field denial and diagnostics path. Integrated `stage045_log01_observe_redaction_test.dart` adds one source definition using a real member's denied unreadable-field filter through `LocalApplicationService._observe`; it asserts generic `LOCAL_FIELD_PERMISSION_DENIED`, no sentinel in the surfaced exception, `LocalDiagnosticsStore.recent()`, the persisted diagnostic row, reopen, and diagnostics JSON export. The new report-result source assertion checks protected-filter exception text and the Extension Details generic unavailable message, plus recent, persisted, and exported diagnostics. The clipboard test separately covers diagnostics JSON copy. | All source definitions remain NOT_RUN. These cases cover their named member denial/report paths and diagnostics sinks; they do not establish redaction across every operation, error category, logger, crash/event sink, UI surface, or runtime/platform path. Retain existing diagnostics and backup regressions at the authorized gate. |
| S045-A05 | Verify report results and filters do not expose protected sensitive values | `stage045_local_report_result_sensitivity_test.dart` is the focused source assertion: it proves exact authorized owner groups, generic member denial for a protected filter, and the actual Extension Details report action's authorized summary projection, checking sentinel absence in the generic result/UI and diagnostics sinks. | This source assertion remains NOT_RUN. It covers the existing in-memory local report result path; it does not create a local report export, clipboard, PDF, CSV, or dashboard-card route. Preserve broader S044 authorization/projection assertions and the S020 restore obligations. |
| S045-A06 | App-controlled cache and permission-change safety | `stage045_revocation_ui_boundary_test.dart` uses same-workspace owner/member identities. Owner disables the member after authorized detail/form display; the member's next real save is denied, form controllers clear, and details reload once and clear the stale record projection. `stage045_sensitive_display_test.dart` covers owner-to-member projection replacement and fresh-page initialization with a stale owner snapshot. Fix `d30a2ca` clears the initial input and gates rendering on the fresh store read. No polling/event stream is added, preserving S039 idle-activity behavior. | All source assertions remain NOT_RUN. The initial stale-snapshot rendering issue is source-fixed with a dedicated assertion, not runtime-verified. These cases do not establish passive external policy-change notification, same-session cache retraction while idle, every role/field change, arbitrary caches, or erasure of caller-held/copied values. |
| S045-A07 | Use OS-protected secret storage where applicable; prevent secrets in diagnostics and backups | `stage045_secret_restore_boundary_test.dart` exercises the real workspace backup/restore API, checks manifest flags and backup/restore trees for an external sentinel, and verifies owner reauthentication/reconfiguration. Its `_ExternalSecretStore` is an independent in-memory fixture; backup/restore accepts no such store and the sentinel is never supplied to the workspace backup API. Source review finds `FlutterSettingsSecretStore` delegates to `flutter_secure_storage`, but no production caller/composition or standalone local named-secret consumer is present in this candidate. Host credential storage uses a separate Host-specific path. S040 source/tests cover verifier and attempt-state sanitization. | All source assertions remain NOT_RUN. The fixture only shows the unrelated in-memory value is absent from backup/restore output; it does not integrate with the application's actual secure-storage plugin or prove a live named secret is excluded. It does not simulate `flutter_secure_storage`, Windows DPAPI, or actual OS secret material. Windows/platform evidence remains open; no live local secret consumer was found to exercise. Do not claim arbitrary record-value encryption or that this test closes S020. Preserve S020 restore and pending-command obligations. |
| S045-A08 | Clear threat model including local machine-admin limits | `docs/security/LOCAL_SENSITIVE_DATA_THREAT_MODEL.md` documents assets, actors, local database/backup and in-use limits, the source-inventoried secret-storage boundary, clipboard limits, and machine-administrator exclusions. | This is documentation, not implementation or runtime evidence. Windows/plugin and S020 backup/restore evidence remains open. |

## Prerequisite closure and remaining gates

- **S040:** implementation and mandatory focused test source are delivered,
  TEST_PENDING / NOT_RUN. Preserve its verifier, lockout, recovery, password
  change/session revocation, backup sanitization, and credential restrictions.
  Local verifiers remain in SQLite; removal from backups does not provide OS
  database encryption or protect against local file access.
- **S041:** implementation and mandatory test source are integrated under
  L-015, TEST_PENDING / NOT_RUN. Preserve live-session/role checks, DENY
  precedence, fail-closed unknown grants, transaction rechecks, safe defaults,
  the six L-011 operation keys, Host separation, and outstanding
  S004/S020/S021/S025/S031 obligations.
- **S042:** L-014-frozen implementation and dedicated tests are delivered,
  TEST_PENDING / NOT_RUN. Preserve row scope/ownership, related traversal,
  counts, lookups, and query enforcement. No standalone business-record export
  API was identified; declarative metadata export and privileged S020 backup
  are distinct routes.
- **S043:** L-016-frozen implementation and 14 known mandatory test definitions
  are delivered, TEST_PENDING / NOT_RUN. Preserve live field policy and
  input/output protections. The S043 LOG01 service-observation source gap now
  has one test definition delivered in
  `stage045_log01_observe_redaction_test.dart` under L-017; it is source-only
  and NOT_RUN, not proof of broad logging coverage. L-017 resolves the source
  composition gap with a named internal extension for verified member
  credentials. Host masks remain separate; no public acting-identity,
  caller-selected mask, or member-session injection is added.
- **S044:** local report execution, Extension Details entry, navigation gate,
  route-state clearing, and output-route inventory are implementation-authored;
  ten focused suites (36 authored cases) are integrated and remain **NOT_RUN**.
  The S045 trace must retain local report-result obligations because they are
  real local routes, while keeping Host report/CSV/snapshot-print evidence
  distinct. The actual local report result remains in an in-memory dialog;
  there is no local report PDF/CSV/clipboard/export or dashboard-card route.
- **S020:** preserve the independent backup/restore acceptance for permissions,
  owner reauthentication, records/schema/packages/attachments, Host-pending
  markers, and no replay. S045-A07 source does not close S020.
- **Identity boundary:** the extension is package-internal and hidden by the
  root public barrel. It delegates username/password verification to the
  store-owned identity repository and accepts no actor, session, role, grant,
  or field-mask input. Ordinary navigation continues to use the existing
  owner-authenticated product entry point.
- **S046 audit boundary:** L-020's internal `LocalAuditTrailService` and
  `LocalAuditEventRepository` are integrated with the seven-case source suite
  `packages/ventio_native_client/test/audit/local_audit_trail_test.dart`; every
  S046 assertion is **NOT_RUN**. Its fixed action/target/reason fields and
  opaque IDs do not supply a general S045 sensitivity, display, export,
  logging, or diagnostics policy, and do not close S020 restore obligations.

## Integrated S045 source assertions (10 authored across 9 files)

All paths below are mandatory source assertions and **NOT_RUN under D-005**:

- `packages/ventio_native_client/test/security/stage045_sensitive_data_protection_test.dart` — S045-A02/A04 authorized exact access, member projection, generic filter denial, diagnostics persistence/reopen/export.
- `packages/ventio_native_client/test/security/stage045_sensitive_display_test.dart` — S045-A01 owner exact details display, member field omission in details/form, controller-state replacement, existing-page projection replacement, and fresh-page stale-owner-input loading-state assertions. Its member fixture includes the existing `platform.extensions.read` grant needed by details reload; all assertions remain NOT_RUN.
- `packages/ventio_native_client/test/security/stage045_local_clipboard_boundary_test.dart` — S045-A03/A04 real local diagnostics clipboard redaction.
- `packages/ventio_native_client/test/security/stage045_sensitive_copy_boundary_test.dart` — S045-A01/A03 actual detail `SelectableText` copy boundary: owner copy is exact; member copy is limited to the service-authorized projection. Source-only and NOT_RUN.
- `packages/ventio_native_client/test/security/stage045_revocation_ui_boundary_test.dart` — S045-A06 owner disable followed by member save denial and form/details state clearing.
- `packages/ventio_native_client/test/security/stage045_secret_restore_boundary_test.dart` — S045-A07 workspace backup/restore boundary and external in-memory secret sentinel; not Windows secure-storage proof.
- `packages/ventio_native_client/test/security/stage045_log01_observe_redaction_test.dart` — one S043 LOG01 assertion integrated under S045. It covers only the real member unreadable-field filter denial through production `_observe` and the surfaced exception plus diagnostics recent/persisted/reopened/exported sinks; all assertions remain NOT_RUN and broader logging/runtime coverage remains open.
- `packages/ventio_native_client/test/security/stage045_local_report_result_sensitivity_test.dart` — one S045-A02/A04 assertion. Same-store owner/member credential verification confirms exact owner report groups, generic member denial for a protected filter, exact authorized Extension Details summary aggregates, and a generic denied report action. It checks exception/UI text and diagnostics recent/exported/persisted sinks for sentinel absence. This source assertion is NOT_RUN and does not establish broader logging, clipboard, platform, or runtime coverage.
- `packages/ventio_native_client/test/application_builder/stage045_sensitive_classification_builder_test.dart` — one integrated S045-A01 assertion. It exercises package import, editing, saving, and database close/reopen while checking that `kind: sensitive` is retained. This definition is NOT_RUN.

S044's ten local report/navigation suites (36 authored cases), all **NOT_RUN**,
are separately defined in:

- `packages/ventio_native_client/test/security/stage044_local_report_permissions_test.dart`
- `packages/ventio_native_client/test/security/stage044_local_report_projection_test.dart`
- `packages/ventio_native_client/test/security/stage044_local_report_edge_cases_test.dart`
- `packages/ventio_native_client/test/security/stage044_local_report_filter_edge_test.dart`
- `packages/ventio_native_client/test/security/stage044_local_report_999_boundary_test.dart`
- `packages/ventio_native_client/test/security/stage044_local_report_bound_authorization_test.dart`
- `packages/ventio_native_client/test/application_builder/stage044_local_report_availability_boundary_test.dart`
- `packages/ventio_native_client/test/security/stage044_direct_navigation_permissions_test.dart`
- `packages/ventio_native_client/test/security/stage044_navigation_report_role_matrix_test.dart`
- `packages/ventio_native_client/test/application_builder/stage044_local_report_dialog_test.dart`

These S044 cases do not by themselves establish every S045
sensitive-classification case.

At the authorized integrated gate, run the supported selectors against the
immutable reviewed candidate SHA/tree and retain actual run identity, runner,
SDK, and artifacts. Use actual Windows only where the approved platform
assertion cannot be established by hosted evidence. Do not run or dispatch
anything during implementation. No command has been executed; status remains
**NOT_RUN**.

Future selector inventory (examples only; **NOT_RUN**, and not authorized until
the integrated candidate is released for the acceptance batch):

```text
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_sensitive_data_protection_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_sensitive_display_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_local_clipboard_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_sensitive_copy_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_revocation_ui_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_secret_restore_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_log01_observe_redaction_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_local_report_result_sensitivity_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/application_builder/stage045_sensitive_classification_builder_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_permissions_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_projection_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_edge_cases_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_filter_edge_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_999_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_bound_authorization_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/application_builder/stage044_local_report_availability_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_direct_navigation_permissions_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_navigation_report_role_matrix_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/application_builder/stage044_local_report_dialog_test.dart
```

## Review notes

This trace maps source deliveries and future assertions; it is not proof that
runtime behavior passed. Reconcile every assertion to final S040–S044
contracts and exact integrated implementation before acceptance. S045 cannot
close on masking alone, Host-only evidence, declaration-only metadata, UI-only
hiding, static source inspection, or unexecuted tests. No timing guarantee is
asserted; application-controlled state is distinct from caller-held/copied
values.
