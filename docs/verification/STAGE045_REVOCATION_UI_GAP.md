# S045 live-revocation UI source obligation

**Status:** source-traced gap and future assertion only. The dedicated source
case is **NOT_RUN under D-005**. No test result or S045 acceptance is claimed.

## Source trace

S043's live field-policy tests show that an already-authenticated member's next
record read reflects owner removal of field grants. S041 identity checks also
reject an operation after the owner disables that member; the next protected
service call fails with `LOCAL_AUTH_REQUIRED` and invalidates the stale
session. Those source/test contracts do not clear values already held by an
open form.

`DynamicRecordFormPage` initializes text controllers from its supplied
`LocalExtensionRecord`. It resets projection state in `didUpdateWidget` only
when the incoming projection inputs differ; it does not observe session
invalidation or subscribe to role/account changes. A `LocalApplicationService`
failure on a separate call does not update the mounted widget. In
`DynamicRecordDetailsPage`, `_loadRecord` runs at initial construction and
after an edit; when a later read returns null it returns without replacing
the already-rendered `_record`. There is no supported local route-level
revocation notification in these widgets.

## Dedicated source assertion

`packages/ventio_native_client/test/security/stage045_revocation_ui_boundary_test.dart`
uses a real owner and member identity on the secure local store, local row and
field policies, and a unique persisted sensitive field. It renders the
authorized member projection in the real form, disables that member through a
separate owner-authenticated store, and confirms the next application-service
read is denied. It also authors the required assertion that all previously
rendered sensitive controller values clear after that denial.

Source review indicates the controller-clear assertion remains open until a
supported UI invalidation path exists; this assignment did not change product
code. The assertion is preserved for the next authorized implementation and
acceptance work. No automatic cleanup, clipboard revocation, or erasure of
values already copied outside the app is claimed.
