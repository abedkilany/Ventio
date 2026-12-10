# Ventio — Beta Feedback Register

- **Version:** 0.1.27 (Windows x64, first installed Beta)
- **Start date:** 2026-12-11 (Lebanon local date)
- **Session:** Local workspace, first hands-on owner evaluation
- **Build source:** `722c85951ccb6b518b5e23d7c0561b810b252000` (VITO Run #51)
- **Installer build:** [GitHub Actions run 48649010785](https://github.com/abedkilany/Ventio/actions/runs/48649010785)

This register collects observations during actual use. Record feedback before making changes. Proposed remedies are not approved implementation tasks until the owner reviews them. Do not treat successful automated tests as a substitute for user acceptance.

## Register

| ID | Area | Category | Status |
| --- | --- | --- | --- |
| BETA-001 | Applications — first-use screen | UX / terminology | Open |
| BETA-002 | Create application dialog | UX / input visibility | Open |

## BETA-001 — Simplify user-facing terminology

- **Observed:** 2026-12-11, Applications screen, empty local workspace.
- **Current UI:** “New extension”, “Start with an extension”, “Create your first extension”, “Install extension package”, and the description “Create a local draft, add one or more DocTypes, then preview the screens generated from your metadata.”
- **Concern:** Technical vocabulary (Extension, DocType, Metadata, declarative extension packages) may be difficult for a non-technical user who expects to create and use business applications.
- **Suggested direction (pending owner review):** Use familiar business-oriented wording in the user-facing interface, e.g. “New application”, “Create your first application”, “Import application”, and context-appropriate labels such as “Record type” or “Data structure” instead of DocType. Explain generated screens in plain language instead of relying on the term metadata.
- **Scope:** Review terminology consistently across the application and onboarding flow. Preserve internal identifiers, schemas, package compatibility, permissions and existing behavior.
- **Acceptance:** A non-technical user can understand how to start creating a business application without needing to understand developer terminology. Final wording requires owner approval.
- **Status:** Open — observation recorded; no implementation or testing authorized by this entry.

## BETA-002 — Make unfocused input fields visibly identifiable

- **Observed:** 2026-12-11, Create extension dialog, while creating Product Management.
- **Owner feedback:** During data entry, unfocused input boxes were so visually unclear that the owner could not readily identify where to enter the values.
- **Current UI:** Input boundaries in the creation dialog are not sufficiently distinguishable from the dialog background when fields are not selected.
- **Suggested direction:** Give editable input fields persistent, clearly contrasting outlines or filled backgrounds, including their unfocused and empty states. Preserve visible labels, distinguish keyboard focus and disabled/read-only states, and review the pattern consistently across forms and dialogs.
- **Acceptance:** Before clicking or tabbing into a field, a user can immediately distinguish each editable input area and understand where to enter data.
- **Status:** Open — owner-confirmed usability observation; no implementation or testing authorized by this entry.

## Change log

- 2026-12-11: Created register and recorded BETA-001.
- 2026-12-11: Recorded owner feedback BETA-002 on unfocused input visibility.
