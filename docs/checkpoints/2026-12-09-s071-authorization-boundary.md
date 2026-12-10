# S071 authorization boundary reconciliation

Run 33 (48416132596) passed S074-EDITOR05. 73 cumulative targeted passes from the recent repair batches. The two S071 cases were held after Run 31.

## Decision

Preserve the existing LocalIdentityRepository.requireLocalDeclaredExtensionPermission contract: a validated extension operation declaration is owner-only until extension-specific local role grants are separately designed and implemented. Platform operation permissions and row/field checks remain mandatory. No member grant, no production authorization change, no main merge.

## Verification reconciliation

- EXEC14: read-only assertion rule must encounter row policy denial in the rule transaction; audit must record exactly one actor-bound redacted policy denial even for a UUID record; same rule must succeed without mutations for owner.
- EXEC15: member has platform read/update and row-read admission. A direct record update must encounter the actual row update policy denial. A declared rule write targeting a separate opaque record must encounter the owner-only permission denial. Both distinct audit events must persist with redacted targets and distinct correlations; both records must remain unchanged.
- This explicitly replaces the impossible member-admitted nested rule write scenario under today's owner-only contract. It does not verify nested member rule write audit handling after successful extension-operation admission; that scenario must be revisited if the extension role grant contract is implemented. No change to runtime admission order or permission catalog.

Two named tests only, two isolated Windows runners, same pinned SDK. No previous passing case selected. Candidate pending execution. Other previously deferred print, Windows integration, and extension-member grant cases remain open.
