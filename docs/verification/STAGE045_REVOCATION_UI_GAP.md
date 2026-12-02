# S045 live-revocation UI source obligation

**Status:** source-level closure implemented; the dedicated assertion remains
**NOT_RUN under D-005**. No runtime test result or S045 acceptance is claimed.

## Source trace and fix

S043's live field-policy tests show that an already-authenticated member's next
record read reflects owner removal of field grants. S041 identity checks also
reject an operation after the owner disables that member; the next protected
service call fails with `LOCAL_AUTH_REQUIRED` and invalidates the stale
session. Those service contracts do not themselves clear values already held
by an open form.

The supported UI boundary is a member's next form save. When the real local
application service rejects that operation with a local authorization error,
`DynamicRecordFormPage` disposes and clears its sensitive controllers and
projection state, then returns from the edit route. `DynamicRecordDetailsPage`
reloads once after that route returns. A null record or authorization denial
clears its retained record values, print metadata, relationship projections,
and attachment service, then renders a generic safe state. Generation checks
prevent an in-flight earlier read from restoring the cleared projection. The
details page also handles a changed projected-record input: it clears the old
record and related state before querying the store again under the current
session, so an owner-to-member widget update cannot keep the prior sentinel
visible while the member projection loads. The widgets do not poll or
subscribe to revocation, preserving S039 idle activity semantics.

## Dedicated source assertion

`packages/ventio_native_client/test/security/stage045_revocation_ui_boundary_test.dart`
uses a real owner and member identity on one synthetic secure local store,
local row and field policies, and a unique persisted sensitive field. The
member opens the real details page and edit form while authorized. The owner
disables that member through a separate owner-authenticated store. The member's
next real save attempt crosses `LocalApplicationService`, is denied, and the
assertions require the protected controller and details value to disappear.

The source fix and assertion have not been executed. No automatic clipboard
revocation, erasure of values already copied outside the app, or behavior of
other surfaces is claimed. The S045 acceptance gate remains open until the
authorized integrated batch runs.
