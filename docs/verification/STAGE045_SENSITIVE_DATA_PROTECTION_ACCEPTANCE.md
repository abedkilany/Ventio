# Stage 045 — Sensitive-data protection acceptance trace

**Status:** S045 implementation and mandatory source assertions are delivered
on the integrated candidate; every assertion remains **NOT_RUN under D-005**.
No S045 or prerequisite runtime acceptance is claimed. This trace reflects the
S040–S044 implementation/test-source deliveries and L-017. The S045 tests cover
service/diagnostics, sensitive display projection, diagnostics clipboard,
secret backup/restore boundary, and UI revocation. Remaining limits are listed
per assertion below.

**Roadmap identity:** S045, Reference ID 123, Essential, LOCAL.
**Prerequisites:** S040, S042, S043, S044. S041 is also a required security
boundary. This work builds on the S045 assignment base
`df7464320f268b024c93116e43b7825c99cb014d` / tree
`7b909122fd8bf9b25afa7b4c4f1b010ba13dc9d1`; the coordinator's documentation-
only S043 L-017 trace `0ddbe55947970c45920f7f3dd1a3f1eb086c6f0c` is included.
The integrated source/test candidate reconciled for this documentation update
is `a0f83e0dc878a813426e3537b3fccd4cb0b9f6a2` / tree
`89a75f30ebc730854d349831c2760b5118fc31ea`; this update adds no runtime
evidence.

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
local product path. The app's `SettingsSecretStore` /
`FlutterSettingsSecretStore` uses `flutter_secure_storage` for named system
secrets; it does not cover arbitrary business fields or every local
credential. `AccountPassword` is a verifier, not field encryption. No
constant-time or timing-analysis guarantee is made. The local machine
administrator is outside the app-level authorization boundary.

## Acceptance trace

Assertion IDs below are proposed trace identifiers for the eventual integrated
acceptance ledger. Existing test names are source assertions only; none is
promoted to a pass.

| ID | Roadmap requirement / criterion | Current source/test evidence | Remaining obligation |
|---|---|---|---|
| S045-A01 | Define sensitivity classification and masking in local UI | `DocTypeDefinition.kind` accepts sensitive classification. `stage045_sensitive_display_test.dart` intends to exercise owner exact detail display and member field omission; the form case checks owner controller state when the member projection is supplied. `DynamicRecordDetailsPage.didUpdateWidget` clears a prior projection when a different record projection arrives, then reloads through the current service session. | All assertions remain NOT_RUN. The fixture's member role grants records.read/update but omits the existing `platform.extensions.read` key. `_loadRecord` calls `listDocTypes`, which requires extensions.read; absent that grant, the page clears to its authorization-failure state, contradicting the test's later expectation that `Visible title` is rendered. Correct the fixture with the existing key before using this as positive member-display evidence. The test establishes intended denied-field omission, not sensitivity-triggered masking or any caller-supplied mask. It exercises an existing widget receiving a member-projected input; it does not cover a newly constructed page initialized with a stale owner record. Ordinary navigation remains owner-only. Detail `SelectableText` can be copied; no OS clipboard assertion covers record text. |
| S045-A02 | Unauthorized users never receive original sensitive values; masking cannot reverse ordinary UI/API denial | `stage045_sensitive_data_protection_test.dart` seeds a unique sentinel, proves owner exact read and member projection, then exercises unreadable-field filter denial through real `LocalApplicationService`. S042/S043 tests cover their separate row/field/query routes. | All source assertions remain NOT_RUN. Reconcile direct-ID, list, child, conflict, revision, query, update, and error routes to S042/S043 contracts and the authorized integrated gate. No public caller-selected identity/session seam is added. |
| S045-A03 | Protect original values in local export and clipboard | `stage045_local_clipboard_boundary_test.dart` invokes the real local diagnostics clipboard action after a member field-filter denial; copied diagnostics JSON contains the generic denial and omits the sentinel. The source inventory found no ordinary standalone local business-record export route. The local report result is an in-memory S044 dialog, not a business-record export endpoint. Host workspace CSV remains Host-backed, not local evidence. | This is diagnostics JSON clipboard coverage, not a copy test for local business-record text. Record detail/form `SelectableText` permits ordinary platform selection/copy of values that were authorized and rendered; tests check unauthorized omission but do not inspect the OS clipboard for selected record text. Keep local business export open until a real route exists; do not invent one or claim copied external values can be recalled. |
| S045-A04 | Do not leak through logs, diagnostics, or errors | `stage045_sensitive_data_protection_test.dart` exercises actual S043 field-filter denial through `LocalApplicationService._observe` and `LocalDiagnosticsStore`; it asserts generic `LOCAL_FIELD_PERMISSION_DENIED`, safe surfaced error, and no sentinel in persisted, reopened, or exported diagnostics. The clipboard test adds the diagnostics page copy boundary. | All source assertions remain NOT_RUN. These tests do not cover every log/error sink or every failure category. Retain existing diagnostics and backup regressions at the authorized gate. |
| S045-A05 | No protected values in unauthorized filters/search/sort or report results | S044 supplies a local report service and in-memory result dialog. Eight S044 test files are present: `stage044_local_report_permissions_test.dart`, `stage044_local_report_projection_test.dart`, `stage044_local_report_edge_cases_test.dart`, `stage044_local_report_filter_edge_test.dart`, `stage044_local_report_999_boundary_test.dart`, `stage044_navigation_report_role_matrix_test.dart`, `stage044_direct_navigation_permissions_test.dart`, and `stage044_local_report_dialog_test.dart`. They cover report gates, denied fields, aggregation, row projections and UI routes; all remain NOT_RUN. S045 service tests separately cover a sensitive sentinel in record filtering. | S044 coverage does not itself establish S045 classification behavior across report inputs/results: the report fixtures do not consistently mark source DocTypes as sensitive or use the S045 classified-field fixture. Reconcile a classified-field sentinel through report filter/group/sort/aggregate/result cases. Preserve report authorization at the service boundary; no S044 source assertion is a pass. |
| S045-A06 | App-controlled cache and permission-change safety | `stage045_revocation_ui_boundary_test.dart` uses same-workspace owner/member identities. Owner disables the member after authorized detail/form display; the member's next real save is denied, form controllers clear, and details reload once and clear the stale record projection. `stage045_sensitive_display_test.dart` asserts an existing details widget receiving a changed member projection clears the prior owner projection. No polling/event stream is added, preserving S039 idle-activity behavior. | All source assertions remain NOT_RUN. The projection-update fix does not clear a newly constructed details page initialized from a stale owner `widget.record`: `initState` assigns that record and the first render can expose it while the current-session service read is pending. Close this initial-input gap before asserting every direct details entry is safe. Neither suite proves passive revocation notification, every role/field change, arbitrary caches, or erasure of caller-held/copied values. |
| S045-A07 | Use OS-protected secret storage where applicable; prevent secrets in diagnostics and backups | `stage045_secret_restore_boundary_test.dart` exercises the real workspace backup/restore API, checks manifest flags and backup/restore trees for an external sentinel, and verifies owner reauthentication/reconfiguration. Its `_ExternalSecretStore` is an independent in-memory fixture; backup/restore accepts no such store and the sentinel is never supplied to the workspace backup API. S040 source/tests cover verifier and attempt-state sanitization. | All source assertions remain NOT_RUN. The fixture only shows the unrelated in-memory value is absent from backup/restore output; it does not integrate with the application's actual secure-storage plugin or prove a live named secret is excluded. It does not simulate `flutter_secure_storage`, Windows DPAPI, or actual OS secret material. Windows/platform evidence remains open. Do not claim arbitrary record-value encryption or that this test closes S020. Preserve S020 restore and pending-command obligations. |
| S045-A08 | Clear threat model including local machine-admin limits | `docs/security/LOCAL_SENSITIVE_DATA_THREAT_MODEL.md` documents assets, actors, local database/backup and in-use limits, named secret storage, clipboard limits, and machine-administrator exclusions. | Review wording against integrated S040/S020/platform behavior. This is documentation, not implementation or runtime evidence. |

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
  are delivered, TEST_PENDING / NOT_RUN. Preserve live field policy, input/output
  protections, and its LOG01 source trace. L-017 resolves the source composition
  gap with a named internal extension for verified member credentials. Host
  masks remain separate; no public acting-identity, caller-selected mask, or
  member-session injection is added.
- **S044:** local report execution, Extension Details entry, navigation gate,
  route-state clearing, and output-route inventory are implementation-authored;
  report/navigation assertions remain NOT_RUN. The S045 trace must retain local
  report-result obligations because they are real local routes, while keeping
  Host report/CSV/snapshot-print evidence distinct.
- **S020:** preserve the independent backup/restore acceptance for permissions,
  owner reauthentication, records/schema/packages/attachments, Host-pending
  markers, and no replay. S045-A07 source does not close S020.
- **Identity boundary:** the extension is package-internal and hidden by the
  root public barrel. It delegates username/password verification to the
  store-owned identity repository and accepts no actor, session, role, grant,
  or field-mask input. Ordinary navigation continues to use the existing
  owner-authenticated product entry point.

## Delivered S045 source suites

All paths below are mandatory source assertions and **NOT_RUN under D-005**:

- `packages/ventio_native_client/test/security/stage045_sensitive_data_protection_test.dart` — S045-A02/A04 authorized exact access, member projection, generic filter denial, diagnostics persistence/reopen/export.
- `packages/ventio_native_client/test/security/stage045_sensitive_display_test.dart` — S045-A01 owner exact details display, member field omission in details/form, controller-state replacement when the projected form changes.
- `packages/ventio_native_client/test/security/stage045_local_clipboard_boundary_test.dart` — S045-A03/A04 real local diagnostics clipboard redaction; it does not copy business-record `SelectableText`.
- `packages/ventio_native_client/test/security/stage045_revocation_ui_boundary_test.dart` — S045-A06 owner disable followed by member save denial and form/details state clearing.
- `packages/ventio_native_client/test/security/stage045_secret_restore_boundary_test.dart` — S045-A07 workspace backup/restore boundary and external in-memory secret sentinel; not Windows secure-storage proof.

S044's local report tests are separately defined in
`packages/ventio_native_client/test/security/stage044_local_report_permissions_test.dart`,
`stage044_local_report_projection_test.dart`,
`stage044_local_report_edge_cases_test.dart`, and
`stage044_local_report_filter_edge_test.dart`,
`stage044_local_report_999_boundary_test.dart`,
`stage044_direct_navigation_permissions_test.dart`,
`stage044_navigation_report_role_matrix_test.dart`, and
`packages/ventio_native_client/test/application_builder/stage044_local_report_dialog_test.dart`;
all eight remain NOT_RUN and do not by themselves establish every S045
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
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_revocation_ui_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage045_secret_restore_boundary_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_permissions_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_projection_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_edge_cases_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_filter_edge_test.dart
gh workflow run windows-cloud-verification.yml --ref <immutable-reviewed-candidate-ref> -f operation=test-file -f test_path=test/security/stage044_local_report_999_boundary_test.dart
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
