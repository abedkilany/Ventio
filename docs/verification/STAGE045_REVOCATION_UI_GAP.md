# S045 live-revocation UI source obligation

**Status:** source-level stale-projection clearing is implemented; dedicated
assertions remain **NOT_RUN under D-005**. No runtime test result or S045
acceptance is claimed.

**Integrated candidate:** `fe5f577a69b3b2f23d4527618412b05e484b808e` / tree
`a367cbb4cfcaec2b402e4ba8578187f0bafe4468`. The candidate also contains the
separate LOG01 source definition `stage045_log01_observe_redaction_test.dart`
(`ef5ad86`, integrated by `cd127a3`), which covers one member field-denial
`_observe` path and selected diagnostics sinks. It is NOT_RUN and provides no
passive revocation or UI state-clearing evidence.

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

Fix `d30a2ca` also covers a newly constructed details page supplied with a
stale owner record: `initState` now strips the input values, sets projection
loading, and renders a loading state until the current-session service read
returns a projection or denial. The A01 display test adds a fresh member page
whose route input is the stale owner record and asserts that neither the
sentinel nor `SelectableText` is rendered before the member projection loads.
It also grants the existing `platform.extensions.read` key needed by the
page's `listDocTypes` reload. These are source assertions only and remain
NOT_RUN.

## Dedicated source assertion

`packages/ventio_native_client/test/security/stage045_revocation_ui_boundary_test.dart`
uses a real owner and member identity on one synthetic secure local store,
local row and field policies, and a unique persisted sensitive field. The
member opens the real details page and edit form while authorized. The owner
disables that member through a separate owner-authenticated store. The member's
next real save attempt crosses `LocalApplicationService`, is denied, and the
assertions require the protected controller and details value to disappear.

The source fix and assertions have not been executed. The UI still has no
permission-change event stream or passive revocation notification; it clears
on a changed projection or at the next protected save/read boundary. No
automatic clipboard revocation, erasure of values already copied outside the
app, or behavior of other surfaces is claimed. The S045 acceptance gate
remains open until the authorized integrated batch runs.
