# Ventio — Beta Feedback Register

- **Version:** 0.1.27 (Windows x64, first installed Beta)
- **Start date:** 2026-12-11 (Lebanon local date)
- **Session:** Local workspace, first hands-on owner evaluation
- **Build source:** `722c85951ccb6b518b5e23d7c0561b810b252000` (VITO Run #51)
- **Installer build:** [GitHub Actions run 48649010785](https://github.com/abedkilany/Ventio/actions/runs/48649010785)

This register collects observations during actual use. Record feedback before making changes. Proposed remedies are not approved implementation tasks until the owner reviews them. Do not treat successful automated tests as a substitute for user acceptance.

## Manual beta checkpoint — 2026-12-11

**Scope:** First installed Windows Beta 0.1.27, standalone local workspace. Owner-led manual UX and functional observation; not a new automated test cycle, not comprehensive acceptance, not commercial release approval. The installed build remains unchanged. No implementation fixes or automated test execution authorized during this evaluation.

**Register totals at this checkpoint:** 38 observations; all 38 open. Former BETA-026 removed at owner request because it was a configuration mistake, not a product defect. Its successful live calculation evidence remains in the manual verification matrix; the retired identifier is not reused.

### Scenario and current local data

- Application: Product Management (com.alibaba.products); initial local activation succeeded. Inventory Summary and its scheduled PDF show application version 0.1.9; the latest Average Stock report shows 0.1.11. These are distinct from Windows Beta 0.1.27.
- Product DocType: barcode, product_name, category (original text), cost_price, sellingprice, stock_quantity, and optional category_link (relationship to Category). Read/create/update declared; delete disabled by design.
- Original Product record: barcode 5285008060187, Nestle Pure Life Water 2L, original category Drink, cost 0.70, selling price 1.00, stock 119 (originally 120, updated to 119). Related category was renamed from Drinks to Beverages; edit form resolved the new name automatically.
- Second Product record: barcode 123456789, name test, original category test, cost 10, selling price 15, quantity 100. Created through custom New Product action, visible after Refresh.
- Category DocType: category_name; four records originally Drinks, Snacks, Dairy, Chocolate; Drinks renamed to Beverages.
- ProfitTest DocType: three base inputs and three calculated fields. Live results verified after owner corrected configuration; attempted record not visible in unfiltered list. Do not treat it as confirmed persisted or delete/recreate records blindly.
- Product custom page: text Product & Inventory Management, seven-column table, stock quantity Sum metric, New Product createRecord action. Metric and action moved into a row container; horizontal preview observed and owner confirmed saving. Saved horizontal runtime presentation has not been separately verified.
- Inventory Summary report (inventory_summary): Product source, Summary, original Category text grouping, sum stock_quantity, Bar chart, no advanced analysis. Two groups: Drink count 1 / quantity 119; test count 1 / quantity 100; combined quantity 219.

### Manual verification matrix

| Area / scenario | Observed result | Qualification / related feedback |
| --- | --- | --- |
| Windows installer and local workspace | Working | Installed and opened workspace; no broader installer/environment coverage |
| Password login and reopening | Working with friction | Repeated long password entry; BETA-020 |
| Create application and configure fields | Working with workaround | Draft ID rename blocked saving; restored sellingprice; BETA-001–008 |
| Generated preview and activation | Working with UX issues | Application locally active and available in navigation; preview is not a persistence test; BETA-009–015 |
| Create/read Product | Working | Original record appeared with all six initial field values |
| Bulk update and refresh | Working with UX issues | 120 → 119 retained after refresh; BETA-018 |
| Direct inline editing | Not successfully exercised | Owner could not invoke directly; BETA-017 |
| General search | Working in two cases | pepsi no results; Nestle returned record; field filter and multi-sort/grouping not functionally accepted; BETA-019 |
| Restart persistence | Working for original Product | Closed/reopened and authenticated; quantity 119 retained |
| Add Category table and records | Working | Four choices appeared in relationship picker |
| Add optional relationship to populated Product | Working in observed scenario | Existing Product preserved |
| Dynamic relationship resolution | Working in edit form | Drinks → Beverages automatically; raw UUID remains in grid/details/custom table; BETA-023 |
| Add calculated fields to populated Product | Blocked | Schema upgrade 3 → 4 rejected required computed fields without validated setDefault; BETA-024 |
| Create empty ProfitTest schema | Working | Separate table avoids populated-table migration blocker |
| Live typed-expression calculations | Working after configuration correction | Inputs 0.70 / 1.00 / 119; outputs 0.30 / 83.30 / 35.70; configuration corrected by owner; no defect |
| Save calculated record | Unresolved | Owner reports save attempt; unfiltered ProfitTest empty; storage vs retrieval not established; BETA-027 |
| Back navigation with unsaved schema edits | Failed | Silent loss of pending work reported; BETA-025 |
| Ordinary navigation / Home stability | Failed in observed usage | Alarming leave-page warning and unexpected Home transitions at irregular, undetermined intervals (owner corrected prior five-minute estimate); BETA-021, BETA-028 |
| Custom page text and table | Working with limitations | Actual table rendered configured labels and existing record; preview placeholders and raw reference values; BETA-029, BETA-023 |
| Custom page metric | Working after refresh | Sum 119 then 219; preview 123 is fixed sample text, not live result |
| Custom create action | Working with refresh defect | Second product persisted and appeared after manual refresh; BETA-030, BETA-031 |
| Horizontal component arrangement | Preview working; saved | Row layout preview observed; saved runtime arrangement not independently verified; visual customization limited, BETA-032 |
| Summary report and bar chart | Correct grouped values; poor presentation | Both group counts and sums correct; BETA-033 |
| Detail report creation and execution | Created; execution blocked | Inventory Details listed, but running it displays generic policy-unavailable message; BETA-038 |
| Advanced Ratio analysis | Correct on screen; export incomplete | Average Stock returns 109.50 (219 / 2); CSV and PDF omit computed ratio; BETA-039 |
| PDF export | File generated; incomplete presentation | Supplied one-page PDF contains correct table, no chart; destination not requested; BETA-034, BETA-035 |
| One-time scheduled PDF | Working | Completed 1/1, actual PDF supplied and inspected; correct values; UX and chart omissions BETA-035/036/037 |
| CSV export and Excel compatibility | Working | Supplied artifact inspected; owner confirmed opening in Excel; CSV is data-only by format. Owner wants explicit choice of export content; BETA-035 |

## Final manual evaluation handoff — 2026-12-11

**State:** The owner has completed the agreed first manual evaluation round through Reports. This is a handoff checkpoint, not comprehensive beta acceptance. The next conversation starts with engineering diagnosis of the 38 open findings, not another manual report exercise, not immediate blind repairs, and not development of VAUS or the AI builder.

- GitHub main and this register are the source of truth. Installed Windows Beta 0.1.27 build source: 722c85951ccb6b518b5e23d7c0561b810b252000. Documentation changes during manual evaluation did not modify the installed executable.
- Active findings: 38, all Open; BETA-001 through BETA-039 except retired BETA-026 (owner configuration mistake). Do not renumber or reopen it as a defect.
- Last evidence: Average Stock (average_stock, package 0.1.11) displayed 109.50 from 219 / 2. CSV and PDF contain only count 2 and sum 219; missing derived result is BETA-039. Detail report inventory_details is saved but execution blocked with "The local report is unavailable under the current policy" (BETA-038). Scheduled one-time PDF verified from actual artifact; completion status alone was not treated as file evidence.
- Preserve original local sample records and the exact failing configurations. The unknown trigger of Home navigation is not a confirmed five-minute timer. ProfitTest persistence failure is unresolved, not proven data loss.
- First engineering deliverable: evidence-based root-cause diagnosis for every active finding, mapping each ID to affected source files, shared causes, severity, reproducibility, dependencies, proposed repair, and remaining uncertainty. Distinguish confirmed defects, UX requirements and unverified hypotheses. Group shared fixes where sensible; preserve individual acceptance criteria. Prioritization remains subject to owner review.
- Follow the owner-directed sequence below: diagnosis, repairs, targeted regression protection, compatibility verification against existing tests, evidence-based closure. Defer VAUS until closure; preserve live AI-assisted application construction as a separate future product concept. No new broad automated test cycle or code changes were undertaken during manual feedback collection.
- Pending manual coverage remains explicitly unverified: remaining advanced report modes, analytics dashboard composition, daily/missed-run schedules and recovery, workflows, automation, print formats, permissions, import/export of applications, backup/restore, multi-device and Android. Do not infer comprehensive coverage from the agreed stopping point.

### Priority handoff and continuation

- Prioritize silent unsaved work loss (BETA-025), unexpected Home navigation at irregular, undetermined intervals (BETA-028), blocked calculated-field schema additions (BETA-024), unconfirmed calculated-record persistence (BETA-027), and stale custom page data after successful save (BETA-031). Also retain the draft field rename blocker (BETA-008). This is a proposed triage sequence, not authorization to implement.
- Preserve all 38 active register entries and their evidence/acceptance criteria. Consolidate related UX changes in a later owner-reviewed plan rather than implementing piecemeal.
- Detail report creation observed, execution blocked (BETA-038). Advanced Ratio analysis confirmed, but exports omit its result (BETA-039). Manual report round reaches its agreed stopping point; remaining advanced modes and dashboard composition are not manually accepted. One-time scheduled PDF execution and actual output verified; see positive verification and BETA-036/037. Further untested or incomplete areas include automation/workflows, advanced report analysis and chart modes, print formats, backup/restore, import, permissions/role behavior, deletion, application export/import and sharing, host/network/multi-device behavior, and Android. This list is not an exhaustive coverage claim.
- Owner's assessment: the results are better than expected despite the volume of feedback; continue collecting observations. Owner explicitly distinguishes previously tested functionality from new achievements and wants real-use feedback rather than inflated completion claims.
- Do not modify the installed application or source code during feedback collection. Keep existing local sample records intact. No passwords, workspace secrets or raw local database files are included in this checkpoint.

## Owner-directed remediation sequence and deferred automation

Decision recorded 2026-12-11. The owner explicitly rejects starting a new automated application-testing engine before resolving the existing beta findings. The current manual evaluation remains a feedback-collection activity; this decision defines the subsequent remediation sequence and does not itself authorize code changes or test execution.

1. Diagnose the recorded problems, reproduce where needed, identify root causes, and consolidate related findings.
2. Implement the approved remedies while preserving existing functionality, security, data, and compatibility.
3. Add targeted regression protection for the corrected problems.
4. Verify compatibility with the existing test suite and previously accepted behavior. Do not weaken existing assertions merely to obtain passing results.
5. Close the outstanding findings on verified evidence, including appropriate installed-build acceptance; do not silently close unresolved items.
6. Only after this closure gate, begin design and implementation of a new automated installed-application exercise engine (working name VAUS). No VAUS implementation, new standalone test-engine project, or associated execution is authorized now.

### Deferred product concept — AI-assisted live application creation

Owner vision: A user asks AI to build a business application in Ventio using natural language. During execution the actual application takes shape visibly on screen, like an artist painting the requested design in front of the user.

This is a product concept distinct from automated QA. A future shared, validated action/orchestration layer could support both automated test scenarios and visible AI-assisted application construction, but the choice of architecture is deferred. Potential design principles for later review: translate user intent into a reviewable plan; construct tables, fields, relationships, calculations, pages, reports and other supported configuration through authorized operations; present meaningful live progress and actual evolving design state; keep edits in a protected draft until deliberate approval; support cancellation, recovery and validation; never bypass authorization, data protection or schema migration safeguards. A visible construction experience need not depend on brittle simulated mouse clicks for production authoring; external desktop automation can remain an independent verification path.

No AI-builder implementation, additional testing engine, or architectural commitment is authorized at this checkpoint. Preserve the idea for later product planning. This is not an additional BETA defect.

## Register

| ID | Area | Category | Status |
| --- | --- | --- | --- |
| BETA-001 | Applications — first-use screen | UX / terminology | Open |
| BETA-002 | Create application dialog | UX / input visibility | Open |
| BETA-003 | Navigation icon picker | UX / customization | Open |
| BETA-004 | All user-defined identifiers | UX / automatic ID generation | Open |
| BETA-005 | DocType designer / desktop layouts | UX / responsive width | Open |
| BETA-006 | DocType designer | UX / section-based navigation | Open |
| BETA-007 | Application designer | UX / progressive disclosure | Open |
| BETA-008 | DocType designer — draft field ID rename | Functional bug / save blocker | Open |
| BETA-009 | Saved DocType editing | UX / misleading action label | Open |
| BETA-010 | Application and record previews | UX / technical clutter | Open |
| BETA-011 | First application creation and preview | UX / workflow friction and progress clarity | Open |
| BETA-012 | Application details / activation | UX / primary action discoverability | Open |
| BETA-013 | Local application activation | UX / success feedback and next action | Open |
| BETA-014 | Applications list / status badges | UX / human-readable status labels | Open |
| BETA-015 | Desktop sidebar navigation | UX / accidental hover activation | Open |
| BETA-016 | Generated records grid | UX / desktop grid presentation | Open |
| BETA-017 | Records grid / inline editing | UX / functional investigation | Open |
| BETA-018 | Records grid / bulk editing | UX / action discoverability and preview | Open |
| BETA-019 | Records grid / search, filters, sort and grouping | UX / control clarity and removal | Open |
| BETA-020 | Local workspace authentication | UX / repeated password entry | Open |
| BETA-021 | Workspace navigation / leave-page warning | UX / dirty-state accuracy | Open |
| BETA-022 | Record editing navigation | UX / excessive interaction cost | Open |
| BETA-023 | Relationship fields / records grid | UX / reference display resolution | Open |
| BETA-024 | Calculated fields / schema upgrade | Functional blocker / migration usability | Open |
| BETA-025 | DocType designer / back navigation | High priority / unsaved work loss | Open |
| BETA-027 | Calculated records / save on device | Functional investigation / persistence unconfirmed | Open |
| BETA-028 | Desktop workspace navigation | High priority / unexpected return to Home | Open |
| BETA-029 | Page layout designer / preview | UX / visual preview fidelity | Open |
| BETA-030 | Custom local actions / field labels | UX / unlabeled controls | Open |
| BETA-031 | Custom page runtime / action completion | Functional / stale data after save | Open |
| BETA-032 | Page layout designer / component properties | Enhancement / visual customization | Open |
| BETA-033 | Report results / charts | UX / professional report presentation | Open |
| BETA-034 | Report export / destination | UX / save location selection | Open |
| BETA-035 | Report PDF export | Functional enhancement / chart completeness | Open |
| BETA-036 | Report schedule authoring | UX / date, time and time-zone entry | Open |
| BETA-037 | Report schedules and execution history | UX / presentation and output discoverability | Open |
| BETA-038 | Detail report execution | Functional blocker / generic policy error | Open |
| BETA-039 | Advanced report export | Functional / missing computed analysis result | Open |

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

## BETA-003 — Expand the available icon library

- **Observed:** 2026-12-11, New DocType, navigation icon selection.
- **Owner feedback:** The selection of available icons is extremely limited.
- **Suggested direction (pending review):** Provide a substantially larger, consistently rendered icon library, with search and categories where useful.
- **Acceptance:** Users can find appropriate icons for a wide range of business applications and pages without being constrained to a very small selection.
- **Status:** Open — owner-confirmed observation; no implementation authorized.

## BETA-004 — Generate editable IDs automatically throughout Ventio

- **Observed:** 2026-12-11, creating fields for Product Management / Product.
- **Owner requirement:** Every user-defined ID in Ventio must support both automatic generation and manual entry/editing. This applies throughout the application, not just Add field.
- **Example:** Entering the display name `Product Name` must automatically suggest the field ID `product_name` (lowercase snake_case for field identifiers). The user must be able to override that suggestion manually.
- **Scope:** All user-facing creation flows that request a configurable identifier, including application/module IDs, DocType IDs, field IDs and other configurable entities. Audit all applicable creation screens. Generate IDs according to each entity's existing valid identifier format, including namespace or case rules where required; do not blindly apply field snake_case to every entity.
- **Required behavior:** Populate a valid suggestion from the display name, allow manual entry or override before creation, preserve a deliberate manual override, validate the identifier format and uniqueness, and communicate conflicts clearly without silently replacing a chosen ID.
- **Compatibility:** This requirement concerns configurable IDs during creation. Preserve existing stable identifiers, references, permissions, package compatibility and immutability rules after creation; changes to existing IDs would require a separately reviewed migration design. System-managed security/internal identifiers are not made user-editable.
- **Acceptance:** On every applicable creation screen, entering a name produces a valid automatic ID suggestion, and the user can manually choose a different valid ID without needing to construct the default themselves.
- **Status:** Open — owner requirement recorded; no implementation authorized during this feedback session.

## BETA-005 — Use the available desktop window width

- **Observed:** 2026-12-11, New DocType designer, Product Management / Product, maximized Windows window.
- **Owner requirement:** The designer content occupies a narrow centered column while substantial usable space remains empty on both sides. The designer should use the full available window width.
- **Suggested direction:** Use responsive desktop layouts with sensible padding, fluid panels and appropriately sized controls; use multiple columns where helpful without sacrificing readability or narrow-window support. Review comparable screens throughout Ventio.
- **Acceptance:** In a maximized desktop window, the designer uses available working space effectively, without unnecessary large side gutters, clipping or horizontal overflow.
- **Status:** Open — owner-confirmed observation; no implementation authorized.

## BETA-006 — Organize the long DocType designer into separate sections

- **Observed:** 2026-12-11, New DocType designer. Field definitions, cross-field validation, numbering, list columns, custom local actions, declarative layout, form sections, conditional fields, generated form fields, details fields and record operations are presented in a long scrolling flow.
- **Owner requirement:** Divide the very long designer into several clearly labeled sections instead of presenting all settings as a single continuous list.
- **Suggested direction (pending review):** Consider tabs or a persistent section-navigation panel, with related settings grouped together, clear current-section indication, and accessible save/validation controls. Preserve unsaved state when moving between sections and make validation errors discoverable.
- **Acceptance:** A user can locate and edit the desired group of settings directly without scrolling through unrelated configuration; all existing capabilities remain accessible.
- **Status:** Open — owner requirement recorded; no implementation authorized.

## BETA-007 — Provide an explicit Advanced configuration area

- **Observed:** 2026-12-11, New DocType designer, first-time creation of Product Management / Product.
- **Owner requirement:** Clearly distinguish basic configuration intended for ordinary users from advanced configuration that requires deeper understanding of tables, relationships and related design concepts. An explicitly labeled Advanced area is essential.
- **Suggested direction (pending review):** Default to a straightforward basic design flow for naming, fields, common display settings and saving. Place more specialized configuration (for example, complex relationships, child-table design, cross-field rules, conditional behavior, custom actions, declarative layouts and advanced lifecycle settings where appropriate) under clearly labeled Advanced navigation with plain-language explanations. Review other application creation/configuration screens for the same principle. The final classification of features requires owner review; advanced settings must remain available without weakening security or validation.
- **Acceptance:** A non-technical user can create a simple application without having to understand advanced data-modeling concepts, while experienced designers can explicitly access the full advanced feature set.
- **Status:** Open — owner requirement recorded; no implementation authorized.

## BETA-008 — Draft field ID rename leaves stale references and blocks saving

- **Observed:** 2026-12-11, Product Management / New DocType, Windows Beta 0.1.27.
- **Reproduction:** Create a new DocType, add a field with ID `sellingprice`, edit its ID to `selling_price` before the first DocType save, then attempt to save the definition. In the observed session Selling Price was required; the generated form field entry appeared disabled and unchecked after the rename.
- **Actual result:** Save fails with `INVALID_DOCTYPE: ui.formFields must contain known fields`.
- **Source review:** At tested revision `722c85951ccb6b518b5e23d7c0561b810b252000`, `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart`, lines 360–414, the existing-field branch of `_addField` replaces the field definition and updates custom-field IDs, but does not reconcile the old field name in `_formFields`, `_detailFields`, or `_listColumns`. The save routine serializes form field references from those selections or form sections. This directly explains the reported stale-reference validation error.
- **Required remedy (pending owner approval):** Make a permitted draft field rename atomic across every affected reference. Audit form/list/detail selections, form sections, conditional rules, cross-field validation, layouts, actions and all other supported references. Preserve selected state and order, reject conflicts, and maintain valid references. Do not weaken schema validation or silently rename persisted fields without a supported migration.
- **Related UX:** Show actionable validation feedback identifying the invalid field and section rather than only a technical error code.
- **Acceptance:** Rename a field before first save, retain all selected layouts and valid references, and save successfully. Verify required-field visibility, reference integrity, duplicate-ID rejection and unchanged behavior for persisted schema migrations.
- **Owner verification:** Restoring the original ID `sellingprice` allowed the DocType to save successfully. The owner subsequently located Edit schema and selected Selling Price for display. This confirms the workaround, not a permanent fix.
- **Severity:** Save-blocking functional defect in the observed workflow.
- **Status:** Open — confirmed by actual use and source review. No implementation or testing authorized during this feedback session.

## BETA-009 — Make the saved DocType editing action easy to find

- **Observed:** 2026-12-11, Product Management / saved Product DocType.
- **Owner feedback:** After saving the DocType, the owner wanted to include Selling Price in the display lists but could not find an Edit DocType action. The owner eventually found Edit schema, opened it and selected Selling Price for display. The action label was misleading in this context.
- **Suggested direction (pending review):** Use a clear action label such as Edit DocType (or Edit record type, consistent with BETA-001). Distinguish ordinary display/form configuration from structural schema changes where appropriate, without weakening schema migration or permission safeguards.
- **Acceptance:** A user can readily locate the editing action after saving a DocType and change display configuration without needing to understand the term schema.
- **Related:** BETA-001 terminology; BETA-006 section organization; BETA-007 Advanced configuration.
- **Status:** Open — owner-confirmed usability observation; no implementation authorized.

## BETA-010 — Make application preview user-facing rather than technical

- **Observed:** 2026-12-11, Product Management, Preview application and generated Product list preview.
- **Owner feedback:** Ordinary users are not interested in internal technical information during application preview.
- **Current UI:** The application preview initially displays Metadata preview, Platform API, Dependency preview and Migration preview before the user reaches the generated application page. The Product preview also emphasizes metadata and generated-view terminology.
- **Required direction:** Present the actual application experience directly, with a concise, plain-language preview-mode notice explaining that changes cannot be saved. Move technical compatibility, dependency and migration diagnostics into a clearly accessible Advanced / Technical details area. Keep actionable errors, blocking compatibility problems and relevant warnings prominent; do not suppress validation or safeguards.
- **Acceptance:** A user selecting Preview application can immediately understand and navigate the intended end-user screens without needing to interpret technical metadata, while advanced designers can still inspect diagnostics.
- **Related:** BETA-001, BETA-007.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-011 — Shorten the first application creation journey and make progress clear

- **Observed:** 2026-12-11, first hands-on Product Management application creation, ending at New Product / Preview form.
- **Owner feedback:** Reaching a simple generated input form required an excessive number of interactions; even upon reaching it, the owner was unsure whether the intended application was ready or whether further steps were required. The reference to 100 buttons expresses perceived friction, not a measured click count.
- **Current UI:** Creation involves an application draft, DocType definition, individual field editing, lengthy configuration, saving, and multiple preview screens. The final form explicitly says that preview values cannot be saved.
- **Required direction:** Streamline the basic no-code journey, minimize unnecessary navigation and repeated choices, provide sensible defaults and a direct preview from the designer, and clearly distinguish draft, preview, and active/ready-to-use states. Make the next action to start using an application obvious. Keep advanced features accessible separately, and preserve validation, permissions and explicit activation safeguards.
- **Suggested acceptance scenario:** A first-time non-technical user creates a six-field product catalog, previews its generated form and list, and can identify how to activate it and enter real records without assistance or navigating unrelated technical screens. Measure interaction count and time before and after redesign; agree targets with owner before implementation.
- **Related:** BETA-001, BETA-006, BETA-007, BETA-010.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-012 — Keep application activation and primary actions immediately accessible

- **Observed:** 2026-12-11, Product Management details page, Windows Beta 0.1.27.
- **Owner feedback:** Finding the activation button required excessive mouse-wheel scrolling. The humorous duration of 1 hour, 25 minutes and 17 seconds is not a measured usability benchmark.
- **Current UI:** Activate on device is at the bottom of the long details page, inside Device lifecycle, after sections including workflows, print formats and permission keys.
- **Required direction:** Make the next appropriate primary lifecycle action immediately visible without scrolling, for example through a persistent action bar near the application title. Group secondary and advanced settings separately. Show the current application state clearly, provide direct access to Preview and, once activated, Open application. Keep destructive actions such as Uninstall separate from the primary action and preserve existing confirmation, permission and validation safeguards.
- **Acceptance:** On opening a draft application's details at supported desktop window sizes, the user can identify and initiate activation without scrolling or searching through unrelated technical settings. Actions reflect the actual application state and do not bypass required checks.
- **Related:** BETA-006, BETA-007, BETA-010, BETA-011.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-013 — Confirm activation clearly and provide the next action

- **Observed:** 2026-12-11, Product Management, local Windows Beta 0.1.27.
- **Owner feedback:** Clicking Activate on device simply changed the button to Disable on device, without a conspicuous success message or clear next step to open and use the application.
- **Required direction:** On confirmed successful activation, clearly communicate that the application is ready to use, show its active status, and provide an immediately visible Open application action. A concise success notification or inline confirmation is preferred to an unnecessary modal or additional click. Clearly communicate any activation failure instead of displaying success prematurely.
- **Acceptance:** After activating a local draft, a first-time user can recognize successful activation and open the application directly without searching or guessing. Preserve existing activation checks and permissions.
- **Related:** BETA-011, BETA-012.
- **Status:** Open — owner-confirmed UX observation; no implementation authorized.

## BETA-014 — Replace internal status identifiers with human-readable labels

- **Observed:** 2026-12-11, Applications list, activated Product Management v0.1.1.
- **Owner feedback:** The displayed status `ACTIVE_LOCAL` is visually unattractive and reads like an internal programming identifier rather than a user-facing label.
- **Required direction:** Display concise, human-readable, localized status labels throughout Ventio. For example, use “Active” or “Active on this device” instead of `ACTIVE_LOCAL`, with the local scope clear from context. Audit other raw status enums and technical identifiers exposed to users. Preserve meaningful distinctions between statuses, internal enum values, behavior and permissions.
- **Suggested presentation:** Clear status text, with a restrained visual indicator where appropriate; final wording and styling subject to owner review.
- **Acceptance:** No raw status enum is exposed as an ordinary user-facing status label, and users can distinguish draft, active and disabled states without technical knowledge.
- **Related:** BETA-001, BETA-013.
- **Status:** Open — owner-confirmed UX observation; no implementation authorized.

## BETA-015 — Prevent accidental sidebar opening at the screen edge

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Applications screen.
- **Owner feedback:** Moving the mouse to the left edge of the screen automatically opens the navigation sidebar abruptly in front of the user, even when the user did not intend to open it.
- **Impact:** Unwanted navigation overlay obscures the working area and interrupts ordinary mouse movement.
- **Suggested direction (pending owner review):** Default to deliberate opening via the menu button, preserve explicit pin/unpin controls, and avoid automatic edge-triggered opening. If hover-to-open is retained, make it an optional preference rather than the default and prevent accidental activation. Use a restrained transition.
- **Acceptance:** Moving the pointer to or along the left edge does not unexpectedly open the sidebar in the default desktop configuration. Users can still open, close and pin navigation deliberately using accessible controls.
- **Status:** Open — owner-confirmed UX observation; no implementation authorized.

## BETA-016 — Redesign the default records grid as a professional business table

- **Observed:** 2026-12-11, activated Product Management / Product, Windows Beta 0.1.27, after saving the first product record.
- **Owner feedback:** The generated grid looks like a puzzle rather than a coherent business application screen.
- **Visible issues:** Oversized search and filter inputs occupy separate full-width rows; two unlabeled selectors display None; row actions are visually detached from the data grid by a large gap; headers expose internal IDs (barcode, product_name, sellingprice) rather than configured display names; numeric prices appear without the configured two-decimal presentation; the add-record action is isolated at the bottom-right.
- **Suggested direction (pending owner review):** Provide a cohesive, compact desktop grid with a clearly labeled toolbar for search, filters, sorting, grouping, import/export and record creation. Use configured human-readable field labels, appropriate numeric alignment and field-aware display formatting, clear row/header separation, aligned selection and row actions, responsive column widths and usable empty states. Preserve stored values, configured precision, column preferences, inline editing and permission controls. Avoid imposing a currency symbol when currency is unspecified. Consider accessible customization of the standard grid without requiring advanced layout authoring.
- **Acceptance:** The generated records page is immediately recognizable and usable as a professional business table; ordinary users need not interpret raw field IDs or guess what controls do. The first saved record remains readable, and existing authorized operations are preserved.
- **Positive evidence:** The first Product record was successfully created and displayed all six configured values in the activated local application. This is a successful hands-on create/read observation, not a complete functional acceptance of the grid.
- **Related:** BETA-001, BETA-002, BETA-005, BETA-007, BETA-014.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-017 — Make direct cell editing accessible and predictable

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product grid.
- **Owner feedback:** Could not edit the stock quantity directly in the grid; had to select the row and use Bulk edit instead. The quantity subsequently displayed 119 rather than 120.
- **Investigation:** The accepted source includes inline editing logic in dynamic_record_grid_page.dart. Determine why the owner could not invoke it in this installed application, including input gestures, focus, field eligibility and permission state. Do not assume an implementation defect or permission failure before reproduction.
- **Required direction:** For eligible writable cells, support an intuitive desktop editing interaction such as double-click or keyboard activation, Enter to commit and Escape to cancel. Provide clear editing affordances and validation/save feedback. Preserve all field and record permissions, validation and revision checks.
- **Acceptance:** An authorized user can locate and edit an eligible stock quantity cell without selecting the row or invoking bulk editing. Confirm the saved value after refresh; unauthorized cells remain non-editable.
- **Status:** Open — owner-confirmed usability problem; root cause unverified; no implementation authorized.

## BETA-018 — Simplify bulk editing and show meaningful record previews

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product grid and Bulk edit dialog.
- **Owner feedback:** Selecting a row enables a small, difficult-to-notice Bulk edit action at the top. The subsequent field selection, new-value input and preview are difficult to understand.
- **Visible issues:** Dialog title reads "Bulk edit 1 records"; field selector and input label expose internal field ID barcode; preview exposes a raw record UUID and truncates the proposed value; "Preview: authorized selected records" is technical wording. The screenshot shows a barcode-edit preview, not the completed stock-quantity operation.
- **Suggested direction (pending owner review):** Provide a conspicuous contextual action bar when rows are selected, with selected count, human-readable field names, clear new-value input, and a preview identifying records by meaningful display values with complete old and proposed values. Use correct singular/plural wording and a clear confirmation stating the affected record count. Preserve authorization filtering, atomicity, validation, concurrency checks and cancellation; do not silently apply changes to unselected records.
- **Positive observation:** Owner succeeded in changing the quantity from 120 to 119 using the bulk-edit workflow. The subsequent grid screenshot displays 119. Persistence after refresh has not yet been verified.
- **Acceptance:** A nontechnical employee can understand the selected records, target field, proposed changes and affected count without interpreting internal identifiers or truncated values.
- **Related:** BETA-001, BETA-002, BETA-014, BETA-016, BETA-017.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-019 — Make search, filter, sort and grouping controls explicit and removable

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product grid. Owner entered pepsi into Filter contains with no Filter field selected; the Nestle record remained visible. Owner could not understand the None selectors or remove extra selectors added using +.
- **Source evidence:** In dynamic_record_grid_page.dart at accepted revision 722c85951ccb6b518b5e23d7c0561b810b252000, the search and filter inputs are distinct; sort selectors and grouping use None as their null value. _addSortField appends a null sort slot (maximum three), and _setSortField removes an existing slot when passed null. There is no dedicated removal control in the displayed sort toolbar. Actual general-search behavior remains to be verified separately.
- **Required direction:** Distinguish global record search from field-specific filtering. Require or clearly prompt for the target field before entering a field filter. Label sorting and grouping explicitly, show readable field labels, provide an obvious remove control per added sort criterion, and provide clear/reset controls. Use a compact desktop toolbar and expandable controls instead of unexplained None selectors. Do not change query or authorization semantics without verification.
- **Acceptance:** A nontechnical user can search across supported fields, apply and clear a field filter, add and remove sort criteria and reset grouping without guessing. An incomplete filter is visibly inactive or prompts for completion; it must not silently appear to be active.
- **Related:** BETA-016.
- **Status:** Open — owner-confirmed usability feedback; general search failure not established; no implementation authorized.

## BETA-020 — Reduce repeated authentication friction without weakening workspace security

- **Observed:** 2026-12-11, Windows Beta 0.1.27. Owner closed Ventio completely, reopened it, authenticated and found the existing Product record with stock quantity 119.
- **Owner feedback:** Re-entering the long password every time Ventio starts is burdensome.
- **Suggested direction (pending owner review):** Investigate secure, opt-in device-local authentication convenience, including Windows Hello where supported, an OS-protected credential or key-unlock mechanism where compatible with the security architecture, and an explicit lock action. Assess shared-device scenarios, logout, revocation, session expiry, recovery and existing encryption/key derivation requirements before selecting a design. Never store plaintext passwords, silently bypass authentication or weaken encryption/password policy. Preserve a secure password fallback and allow users to disable convenience features.
- **Acceptance:** On a supported trusted Windows device, users can reopen the workspace through an approved convenient authentication flow without repeatedly typing a long password; locking, logout and security controls continue to work. Implementation requires security review and owner approval.
- **Positive functional observations:** Bulk-edited quantity 119 remained after refresh. Search for pepsi returned no records, and searching Nestle restored the matching record. Closing and reopening Ventio and authenticating preserved the product and quantity. These are owner-observed manual beta results, not comprehensive automated acceptance.
- **Related:** BETA-017, BETA-018, BETA-019.
- **Status:** Open — owner-confirmed usability feedback; solution not selected; no implementation authorized.

## BETA-021 — Show unsaved-change warnings only when actual unsaved changes exist

- **Observed:** 2026-12-11, Windows Beta 0.1.27, navigating from the Product grid to application management after the owner confirmed the stock quantity of 119 persisted across an application restart. A Leave current page? dialog warned that unsaved changes may be lost. A similar warning appeared earlier when leaving the application details page.
- **Owner feedback:** The warning is alarming during ordinary navigation and creates uncertainty about whether saved records could be lost.
- **Investigation:** Reproduce navigation from a freshly loaded grid and application details page with no pending edits. Determine whether the navigation guard is based on real dirty state, focus/selection, or a generic route policy. Screenshots establish the displayed warning, but do not establish the precise internal dirty state or root cause.
- **Required direction:** Warn only when meaningful unsaved changes are at risk. Clearly distinguish saved records from pending edits. When actual unsaved changes exist, provide context-specific stay/discard options and save where supported. Preserve validation and protection against genuine data loss. Do not disable safeguards globally.
- **Acceptance:** Navigating away from a clean grid or details page does not trigger a data-loss warning; navigating away with genuine unsaved edits does. Saved records remain unaffected.
- **Related observation:** Application details also displays a technical device-local extension / Host review / provisional command banner. Address its readability and relevance within existing BETA-001, BETA-007 and BETA-010 scope, preserving material synchronization or durability warnings.
- **Status:** Open — owner-confirmed UX feedback; root cause unverified; no implementation authorized.

## BETA-022 — Provide direct access to the record edit form

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product Management / Product. Owner reached the Edit Product form after adding an optional relationship field to the existing Product DocType.
- **Owner feedback:** Reaching a simple record edit requires approximately four or five clicks or more, making routine employee operations unnecessarily tedious. The count is an owner estimate, not a measured interaction trace.
- **Suggested direction (pending owner review):** Provide a clearly discoverable direct Edit record action in the records grid for authorized users. Keep record details available separately, avoid unnecessary intermediate navigation and confirmations, and preserve an intuitive return to the same list context after saving or canceling. Distinguish full-form editing from direct cell editing and bulk editing.
- **Acceptance:** From a populated records grid, an authorized user can open the complete edit form in one deliberate action, edit the desired field, save and return to the relevant list context. Preserve record/field permissions, validation, revision checks and genuine unsaved-change protection.
- **Positive functional evidence:** Owner successfully created Category DocType and four category records (Drinks, Snacks, Dairy, Chocolate), then added optional category_link relationship to the existing active Product DocType. The Edit Product screenshot shows all four human-readable category choices and Not set, and existing product values remain visible. Relationship selection, saving, and persistence have not yet been verified. Owner expressed satisfaction with the relationship picker itself.
- **Related:** BETA-011, BETA-016, BETA-017, BETA-018, BETA-021.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-023 — Resolve relationship values to human-readable record labels

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product Management / Product. The relationship picker correctly displayed Drinks, Snacks, Dairy and Chocolate. After saving the selected relationship, the grid displayed a raw UUID in category_link instead of the related category name. Existing product values, including stock quantity 119, remained visible.
- **Owner feedback:** Displaying an internal record identifier rather than the selected category name is unacceptable for a normal business user.
- **Follow-up evidence (record details):** The Product details view also renders the same raw relationship UUID under Product Category. The owner cannot visually verify whether the related category was renamed. The details view additionally renders prices as 0.7 and 1 rather than 0.70 and 1.00, and exposes technical local/Host revision metadata; cross-reference BETA-016 and BETA-014. These observations extend existing issues rather than create duplicates.
- **Required direction:** Preserve stable reference IDs in storage, but resolve authorized related records to human-readable display labels in the generated grid. Audit details, bulk-edit previews, related-record displays and other user-facing reference renderers for equivalent issues. Provide a configurable display field where appropriate, safe fallback states for missing or inaccessible references, and efficient batched or cached resolution rather than per-cell queries. Never expose unauthorized related-record data. Investigate search, filtering, grouping and export behavior for relationship fields; define explicit label-versus-ID semantics rather than silently altering stored references.
- **Acceptance:** Selecting Drinks in the Product Category relationship and saving displays Drinks in the grid, not the UUID. Refreshing and reopening the record preserves the selected relationship. Renaming an authorized category updates its displayed label without changing the stored reference ID. Missing or inaccessible related records have clear, non-sensitive fallback states. Existing product data, reference integrity and permissions remain intact.
- **Positive functional evidence:** The owner saved the relationship, renamed the related category from Drinks to Beverages, then reopened the Product edit form without modifying its relationship. The form displayed Beverages automatically, while the original text field remained Drink and stock quantity remained 119. This confirms dynamic reference resolution in the edit form during the observed manual scenario. Grid and details rendering remain defective; restart persistence of the relationship has not separately been verified.
- **Related:** BETA-001, BETA-014, BETA-016, BETA-018, BETA-022.
- **Status:** Open — owner-confirmed display defect; no implementation authorized.

## BETA-024 — Support safe calculated-field additions to populated tables

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product DocType schema 3 to 4, one existing product. Owner configured three decimal typed-expression fields: unit_profit = sellingprice - cost_price; stock_value = stock_quantity * cost_price; potential_profit = stock_quantity * unit_profit. Schema change preview blocked saving with DESTRUCTIVE_SCHEMA_CHANGE: New required field unit_profit needs a validated setDefault migration.
- **Source evidence:** The field editor in doctype_builder_page.dart forces calculated fields to be required on serialization. The screenshot confirms the upgrade guard rejects the new required calculated field absent a validated migration. The appropriate migration/backfill behavior and any safe existing UI workaround remain unverified.
- **Required direction:** Support validated, transactional calculation/backfill of newly added computed fields for existing records in dependency order, with a clear preview of affected records and errors. Distinguish computed fields from required manually entered fields. Never substitute arbitrary constant values for calculated results or bypass destructive-change protection. Preserve existing data, permissions, precision rules, rollback/recovery and reference integrity.
- **Acceptance:** Adding the three valid expressions to the populated Product table succeeds through a safe reviewed upgrade; the existing record retains quantity 119 and prices 0.70 and 1.00, with calculated results 0.30, 83.30 and 35.70 respectively. Verify dependent recalculation when a source field changes. Invalid calculations or failed backfills are blocked atomically with an understandable explanation.
- **Status:** Open — observed schema upgrade blocker; no implementation authorized.

## BETA-025 — Protect unsaved DocType changes when navigating back

- **Observed:** 2026-12-11, Windows Beta 0.1.27, DocType designer. Owner added a field, saved it within the field editor, then pressed the back button without pressing Save DocType. The pending changes were discarded without a warning.
- **Owner feedback:** Loss of design work without confirmation is a serious problem.
- **Priority:** High — silent loss of unsaved user work. No evidence of loss of previously committed records or schema.
- **Required direction:** Track meaningful dirty state for the entire DocType draft, including field additions, edits, removals, calculations, relationships, layout, permissions and migration settings. Saving an individual field must not clear the parent draft dirty state. Intercept navigation away from a dirty draft, including the page back button and other supported navigation paths. Provide clear Save changes, Discard changes and Stay options where supported. Failed or blocked saves must retain the draft and must not navigate away. Clear dirty state only after successful persistence or explicit discard. Avoid warnings for clean pages.
- **Suggested direction:** Make the distinction between saving a field into a draft and saving the entire DocType clear, with a persistent save action and visible unsaved-changes indicator. Consider recoverable drafts subject to design and security review.
- **Acceptance:** Adding or editing a field and pressing Back before saving the DocType produces a clear confirmation; Stay retains all pending work; Discard requires deliberate confirmation; Save preserves validated changes. A blocked save retains all pending edits. Clean navigation proceeds without unnecessary warnings. Previously saved schemas and records remain intact.
- **Related:** BETA-006, BETA-021 (inverse dirty-state failure), BETA-024.
- **Status:** Open — owner-observed unsaved work loss; root cause not yet verified; no implementation authorized.


## BETA-027 — Investigate failure to save a record containing calculated fields

- **Observed:** 2026-12-11, ProfitTest new-record scenario with corrected live calculations. Owner reports that pressing Save on device did not save the record. The provided screenshot shows the populated form before/around the save attempt, not an error message or persisted record list.
- **Priority:** High — record creation blocked in the observed scenario.
- **Investigation:** Reproduce with the exact three inputs and configured expressions. Capture validation messages, actual metadata, operation result and persisted record count. Determine whether this is caused by dependent-expression evaluation, calculated/read-only/required field handling, validation, or another independent issue. No causal link has yet been established.
- **Required direction:** Valid records with computed fields must save atomically, with computed values validated by the persistence layer rather than trusting editable client values. On failure, retain input and display a prominent, actionable explanation. Never report success without persistence or create duplicates on retry.
- **Acceptance:** A valid ProfitTest record saves and is visible after refresh with correct computed results; invalid input is rejected with clear feedback and no partial record. Verify the existing Product record is unaffected.
- **Related:** BETA-024; successful live calculations in the manual verification matrix.
- **Follow-up:** After correcting the expression configuration, all three live results are correct. Owner still cannot determine whether the record was not saved or was saved but not displayed. Reclassify as persistence/display investigation, not confirmed write failure. Check the Profit Test list with cleared filters and refresh before another save attempt to avoid duplicates. Unexpected return to Home (BETA-028) may be relevant, but no causal relationship is established.
- **Additional evidence:** After the corrected calculation attempt and return to Profit Test, the owner supplied a screenshot showing an empty records grid (No records are available), with blank search/filter inputs and no selected filter field. The attempted record is not visible through the ordinary list route. Storage failure versus retrieval/visibility failure is still unverified; investigate before attributing cause.
- **Status:** Open — persistence unconfirmed; precise error and root cause unverified; no implementation authorized.

## BETA-028 — Investigate unexpected navigation back to Home

- **Observed:** 2026-12-11, Windows Beta 0.1.27, local workspace. Owner reports several unexpected returns to Home, previously attributed to accidental clicks. Most recently, the owner reports the transition occurred while not interacting with the application. Screenshot confirms the destination is the workspace Home page; it does not establish the trigger.
- **Priority:** High — interrupted workflows and potential loss of unsaved work. Actual data loss in this scenario has not been established.
- **Owner follow-up (2026-12-11, corrected):** The earlier approximate five-minute estimate is withdrawn. Unexpected returns to Home do not follow a confirmed fixed interval. The owner does not know whether a specific interaction, elapsed time, or an error triggers them. Investigate event and time-dependent causes without anchoring on a five-minute timer or disabling legitimate security controls.
- **Required investigation:** Reproduce during idle time, record entry, schema editing and save completion. Inspect navigation lifecycle, workspace/session state changes, asynchronous refreshes, route invalidation, error handling and any keyboard/mouse event paths. Capture the actual trigger and relevant diagnostics without exposing secrets. Do not assume an idle timeout, crash, user input or connection issue without evidence.
- **Required direction:** Keep the current page and draft stable during ordinary idle time and background state updates. Deliberate security/session transitions must have appropriate, understandable feedback and preserve or safely protect unsaved work where supported. Successful save must return to the intended context. Preserve legitimate authentication and security safeguards.
- **Acceptance:** No unexplained navigation to Home during normal use or idle periods; deliberate navigation and security-required transitions remain correct; unsaved work is protected and saved records remain accessible.
- **Related:** BETA-021, BETA-025, BETA-027.
- **Status:** Open — repeated owner-reported unexpected navigation; root cause unverified; no implementation authorized.

## BETA-029 — Provide a meaningful visual page layout preview

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product DocType declarative page layout. Owner added a text component and a table configured with seven columns. The designer displays component cards with internal IDs (s056-text-1, s056-table-2). Preview renders the text and a generic rectangle labeled Table preview · Product, without actual column headings or representative rows.
- **Impact:** The preview cannot be used to judge table column layout, data formatting, readability or realistic screen composition before saving.
- **Follow-up evidence (metric preview):** Owner added a Sum metric for stock_quantity. Preview displays Metric preview · 123 rather than a meaningful configured metric presentation. The actual runtime expected sum is 119 based on the existing product. The preview value is not evidence of an aggregation defect; verify runtime separately. Preview should visibly distinguish sample values from live authorized data, show the configured aggregation/label and present a representative metric component.
- **Follow-up evidence (runtime layout):** After saving the custom page, the actual Product page displayed the configured seven-column table with human-readable field headers and the existing record. Stock Quantity · Sum correctly displayed 119 for the single record. The relationship cell still displayed its raw UUID (BETA-023), and decimal display remained unchanged (BETA-016). The custom table does not automatically include the default records-grid toolbar or create/edit controls. Investigate discoverability of standard record actions and provide a convenient way to retain them in custom pages; the current layout intentionally contains only text, table and metric components. Custom action configuration remains to be tested.
- **Follow-up evidence (horizontal layout):** The preview screenshot shows the metric and action side by side after moving them into a row container. The preview action displays the internal ID new_product rather than its configured label New Product; disabled preview action behavior is expected. Actual saved horizontal runtime layout has not yet been verified.
- **Suggested direction (assistant proposal for owner review):** Provide a visual design surface alongside component controls, using representative synthetic data or explicitly authorized read-only data, actual configured headings, realistic component sizes and consistent rendering with the runtime. Hide internal component IDs from ordinary design workflows; preserve safe preview isolation and non-mutating behavior. Retain component ordering, drag/drop, undo and cancel capabilities.
- **Acceptance:** A preview of a configured seven-column table displays its selected human-readable headers and representative row content without saving or mutating records. The user can assess the design and return to the editor without losing the draft.
- **Related:** BETA-006, BETA-010, BETA-016, BETA-025.
- **Status:** Open — screenshot-confirmed preview limitation; proposed improvement pending owner review; no implementation authorized.

## BETA-030 — Label all action configuration controls

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product DocType / Custom local actions. The screenshot shows labeled Action ID and English button label inputs followed by three unlabeled selectors displaying List toolbar, createRecord and Product.
- **Owner feedback:** Some input controls lack titles, making their purpose unclear.
- **Source evidence:** In doctype_builder_page.dart at accepted revision 722c85951ccb6b518b5e23d7c0561b810b252000, the action placement, kind and target DocType dropdowns lack explicit InputDecoration labels; the action kind renders the internal identifier directly.
- **Required direction:** Provide persistent, localized, accessible labels for every input and selector. Use understandable action names rather than raw identifiers, with contextual help where useful. Audit comparable configuration screens for missing labels. Preserve internal identifiers and action semantics.
- **Suggested labels:** Placement, Action type, Target DocType; display Create record instead of createRecord. Final terminology subject to owner review and BETA-001.
- **Acceptance:** A first-time user can identify the purpose of all three selectors regardless of selected values, and keyboard/screen-reader navigation identifies each control correctly.
- **Related:** BETA-001, BETA-002, BETA-004, BETA-014, BETA-019.
- **Status:** Open — owner-confirmed UX defect; no implementation authorized.

## BETA-031 — Refresh bound page components automatically after successful record operations

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product custom page containing a text component, seven-column table, Sum metric for stock_quantity and a New Product action configured as createRecord. The owner created a second product with quantity 100. The owner reports that the page did not update until manually pressing Refresh. Before/after screenshots show the original single record and total 119, then two records and total 219.
- **Owner feedback:** The custom page must update automatically after saving; manual Refresh should not be necessary.
- **Impact:** Stale lists and metrics can mislead users about whether an operation succeeded and encourage duplicate submissions.
- **Investigation:** Inspect action completion, navigation return values, record-change notifications, binding invalidation and page reload behavior. The root cause has not yet been established; this observation does not prove that the earlier ProfitTest save issue has the same cause.
- **Required direction:** After successful authorized record creation or modification, update affected bound tables, lists, metrics and other dependent components consistently without requiring manual refresh. Preserve selection, scroll and relevant page context where practical. Handle cancellation and failed operations correctly; avoid premature success feedback, duplicate records and unnecessary reloads. Preserve permissions and scope.
- **Acceptance:** Starting with the Product record at quantity 119, create a second authorized product at quantity 100 via the custom action. On returning from successful save, both rows and aggregate 219 appear automatically. Verify updates and other supported mutations, cancellation, failure handling and consistency across bound components.
- **Positive evidence:** The custom createRecord action worked, the second record was visible after manual refresh, and the runtime Sum metric correctly displayed 219. The original water record remained intact at 119.
- **Related:** BETA-029, BETA-027, BETA-028.
- **Status:** Open — owner-observed stale custom page after successful creation; no implementation authorized.

## BETA-032 — Provide usable visual component properties

- **Observed:** 2026-12-11, Windows Beta 0.1.27. The New Product action in the saved custom Product page stretches across the full available width and displays a generic lightning icon.
- **Source evidence:** At the installed baseline 722c85951ccb6b518b5e23d7c0561b810b252000, the layout node editor in doctype_builder_page.dart exposes component ordering, container movement and removal, but no direct size, alignment, color, typography, spacing or icon property editor for action components. The runtime action renderer uses a fixed lightning icon.
- **Suggested direction (assistant proposal pending owner review):** Add accessible component property editing for width, height, alignment, spacing, typography and theme-aware styling, with configurable meaningful action icons. Support responsive layout constraints and sensible desktop defaults; integrate with the visual preview improvement in BETA-029. Preserve action semantics, permissions, validated metadata and compatibility with existing layouts.
- **Acceptance:** A designer can position New Product near the page heading, select a compact width and appropriate icon, and preview the result without code. Existing layouts remain valid and usable on supported screen sizes.
- **Related:** BETA-003, BETA-005, BETA-029, BETA-030.
- **Status:** Open — source-confirmed customization limitation and screenshot evidence; proposed enhancement pending owner review; no implementation authorized.

## BETA-033 — Redesign report results and charts for business users

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Inventory Summary report, Product source, grouped by original Category text field, sum of stock_quantity, bar chart. The result opens in a modal dialog, displays two blue bars without visible numeric axis ticks or bar values, repeats the report title, exposes internal identifiers row_count and sum_1, and renders grouped results as unstructured text rather than a readable table. The footer contains Export CSV, Export PDF, Schedule report and Close.
- **Owner feedback:** The report presentation looks terrible and is unsuitable as a professional business interface.
- **Positive functional evidence:** Two groups are displayed: Drink count 1 / sum 119 and test count 1 / sum 100. These match the existing records. The expected combined count is 2 and quantity 219; no explicit grand total is visible in the screenshot. PDF and CSV exports were subsequently exercised (BETA-034, BETA-035 and positive CSV verification); scheduling has not yet been tested.
- **Suggested direction (pending owner review):** Provide a dedicated, responsive desktop report page with clear title, relevant filters, readable summary metrics, appropriately formatted data table with totals where semantically applicable, chart axes/units and value labels or accessible tooltips, meaningful aggregate names, and coherent export/schedule actions. Avoid raw implementation identifiers and unexplained version metadata in the ordinary results view. Preserve existing report definitions, permissions, scope, aggregation accuracy and export semantics.
- **Acceptance:** The Inventory Summary report presents Drink 119 and test 100 with clear human-readable count and stock quantity labels, accurately labeled chart values, and meaningful totals where supported. A business user can interpret the report without technical knowledge. Large result sets and desktop resizing remain usable.
- **Related:** BETA-001, BETA-014, BETA-016, BETA-029, BETA-032.
- **Status:** Open — owner-confirmed presentation feedback; no implementation authorized.

## BETA-034 — Let users choose the report export destination

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Inventory Summary, Export PDF. Owner reports that the file was exported without asking where to save it. The resulting filename was inventory_summary-1796952278486266.pdf.
- **Required direction:** For interactive desktop exports, provide a native Save As dialog with an editable suggested filename and destination, cancel support, safe overwrite confirmation, and clear completion feedback showing the actual location. Audit other interactive export formats for the same issue; preserve scheduled/noninteractive export semantics and existing authorization controls.
- **Acceptance:** The user can choose a folder and filename before interactive PDF export, cancel without creating a file, and locate the completed export easily. Errors are clearly reported. No silent overwrite.
- **Status:** Open — owner-confirmed UX feedback; no implementation authorized.

## BETA-035 — Include configured report charts in PDF exports

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Inventory Summary with Bar chart configured. Owner supplied the generated PDF inventory_summary-1796952278486266.pdf. Review of its rendered single page confirms title, metadata and table only, with no chart or grand total. Table shows Category, Count, Total Stock Quantity; Drink 1 / 119 and test 1 / 100, matching the displayed report values.
- **Owner feedback:** The PDF omits the chart shown in the report interface. Follow-up: the owner explicitly requests a choice between exporting the chart and exporting only the numbers/data, rather than forcing charts into every export.
- **Suggested direction:** Include configured charts, human-readable labels and accurately formatted summary data in printable PDF reports. Use a professional print layout, readable typography, appropriate page dimensions, and pagination for larger datasets. Include meaningful grand totals where supported and consistent with BETA-033. Provide an explicit user-controlled export content choice: chart or numbers/data only. For PDF, consider chart-only, data-only and combined chart-and-data modes (combined mode is a proposal, not an additional owner requirement). CSV remains a data interchange format and cannot contain an embedded chart; offer an appropriate chart-capable format rather than misrepresenting CSV. Preserve the verified Excel-compatible CSV path. Preserve authorization, scope and report snapshot consistency.
- **Acceptance:** The user can explicitly select chart export or data-only export. Chart-capable output shows the configured bar chart with correct values (119 and 100) and meaningful labels; data-only output contains the correct authorized results and no chart. If combined mode is implemented, chart and table use the same authorized result snapshot. CSV stays valid and Excel-compatible; reports without charts remain valid.
- **Related:** BETA-033, BETA-034.
- **Status:** Open — artifact-confirmed omission; implementation deferred.

## Positive verification — report CSV export

- **CSV artifact verification (2026-12-11):** Inspected the owner-supplied inventory_summary-1796952453249742.csv. Valid UTF-8 with BOM, comma-separated quoted fields and CRLF line endings. Headers: Category, Count, Total Stock Quantity. Rows: Drink / 1 / 119 and test / 1 / 100. Values match the on-screen report and PDF. Human-readable headers are correct. File structure is suitable for Excel import; the owner subsequently confirmed that the file opened successfully in Microsoft Excel. No new CSV format defect established by this artifact. Interactive CSV destination selection remains within BETA-034 audit scope and was not separately confirmed.

## BETA-036 — Simplify report schedule date and time selection

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Schedule report for Inventory Summary. Owner reports difficult and complicated date/time entry. The UI uses free-text date/time and IANA zone inputs. After reopening, the authoring form defaults to UTC while the existing saved schedule correctly shows Asia/Beirut; this is not evidence of a timezone calculation defect.
- **Suggested direction:** Native date and time pickers, clear local-time preview, recognizable timezone selector with appropriate device-local default when available, explicit recurrence and missed-run options. Preserve IANA timezone semantics, DST handling, validation and authorization.
- **Acceptance:** Users can schedule a report without typing a timestamp or knowing IANA identifiers, understand the intended execution time, and review the actual saved configuration.
- **Status:** Open — owner-confirmed usability issue; no implementation authorized.

## BETA-037 — Improve schedule and execution history presentation

- **Observed:** Owner strongly dislikes white cards in Schedule report. Screenshots show raw UUIDs, UTC ISO timestamps, technical module/scope identifiers, lowercase completed schedule state, and a completed one-shot schedule still displaying 'next'. Execution history shows Completed · PDF but no visible open-file or open-folder action.
- **Suggested direction:** Redesign schedule/history presentation using coherent theme, meaningful report names, concise status labels, local date/time and readable run counts. Distinguish last run from next scheduled run; expose technical identifiers only when needed. Provide authorized output discovery and open-file/open-folder actions for retained files, with clear missing/expired-file feedback. Preserve security and retention policy; do not permit arbitrary filesystem access.
- **Acceptance:** A user can understand completed and pending schedules and locate generated reports without manually searching a folder or deciphering technical IDs.
- **Status:** Open — owner-confirmed visual feedback; output discoverability improvement proposed from the screenshots and subsequent user question.

## Positive verification — one-time scheduled PDF

- **Observed:** Inventory Summary; schedule ID 876b89bc-5c8a-447b-a50e-86a70c017d08. Screenshots show completed · 1/1 runs and Recent report executions: Completed · PDF, attempt 0, updated 2026-12-11T01:52:02.615682Z. Scheduled time 2026-12-11T01:52:00.000Z corresponds to 03:52 Asia/Beirut. Completion status appeared approximately 2.6 seconds after scheduled time; this is not a measured execution duration.
- **Result:** Schedule creation, one-time enqueue and recorded successful PDF execution verified through UI. Installed-source inspection of local_extension_store.dart (_scheduledReportTarget, _publishScheduledReportEffect) confirms the intended destination is the Windows Documents known folder / Ventio / Reports, with filenames scheduled-<64 lowercase hexadecimal characters>.pdf, and completion state follows successful publication or verified existing output. Owner located and supplied the generated scheduled-2a94bb7b60f88615b89e9e09ed91e74371cad992396eda8689f26acacc7da1b6.pdf. Direct extraction and rendered-page inspection verified valid one-page A4 PDF, 7519 bytes, Inventory Summary, 2 authorized rows, package 0.1.9; Category / Count / Total Stock Quantity: Drink / 1 / 119 and test / 1 / 100. Correct combined quantity 219 (calculated from rows, not printed as total). No chart, consistent with existing BETA-035; extend the content choice to scheduled exports as well. One-time scheduled PDF generation and output retrieval now verified end to end. Daily recurrence, missed-run behavior, retention and restart recovery not manually verified.
- **Next action:** Ratio analysis exercised; close the agreed manual report round and proceed to diagnosis of recorded findings under the owner's remediation sequence, subject to owner direction. No new engine or automated test execution authorized.

## BETA-038 — Investigate local detail report execution failure

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Product Management. Owner created Inventory Details (inventory_details), source Product, Detail rows, following guided configuration selecting all seven fields and no filter. Screenshot confirms both Inventory Summary and Inventory Details listed; opening/running the detail report displays the snackbar "The local report is unavailable under the current policy." Actual saved field selection is not independently inspected.
- **Positive evidence:** The report definition is visible in the report list. The earlier summary report and scheduled PDF succeeded in the same local workspace. No detail report output is verified.
- **Required investigation:** Reproduce with the exact persisted definition, local authenticated scope, source DocType and package version. Trace the report execution and authorization path, field projection (including relationship field), schema/metadata validation and underlying exception mapped to the generic message. Determine whether a legitimate policy denial, report configuration limitation, stale state or implementation defect occurred; do not assume a cause. Compare summary and detail paths without bypassing security.
- **Acceptance:** An authorized detail report over supported Product fields returns the two existing records with correct human-readable values. Unsupported or unauthorized fields are handled according to policy with actionable feedback; denied access remains denied. Confirm detail exports and existing summary behavior after repair.
- **Related:** BETA-023, BETA-033.
- **Status:** Open — execution blocked in owner scenario; root cause unverified; no implementation authorized.

## BETA-039 — Preserve advanced analysis results in report exports

- **Observed:** 2026-12-11, Windows Beta 0.1.27, Average Stock (average_stock), package 0.1.11. Source Product, Summary, no filter/group/chart, Stock Quantity selected, Advanced analysis Ratio, no row split, numerator sum_1, denominator row_count. Owner screenshot confirms these analysis settings and the result dialog: 2 rows, Total: 109.50.
- **Positive evidence:** Ratio calculation is correct for the existing records: (119 + 100) / 2 = 109.50. The owner supplied average_stock-1796954814716445.csv and average_stock-1796954821818662.pdf. Direct CSV parsing confirms UTF-8 BOM, quoted columns Count and Total Stock Quantity, row 2 / 219. PDF text extraction and visual rendering confirm a one-page Average Stock report with the same two columns and values. Neither output includes 109.50. File generation and base aggregates work; the actual advanced result is missing.
- **Required investigation:** Compare authorized advanced-analysis projection in report display against CSV/PDF export projection; check scheduled exports and other supported advanced analysis types for the same omission without assuming they are affected. Determine intended handling of derived metrics, null/undefined ratios, formatting and report snapshots.
- **Suggested direction:** Include the actual selected analysis result in data exports with meaningful column/metric labels and precision. Preserve any relevant underlying aggregates and authorization. If base-data-only export is offered, make the choice explicit rather than silently omitting the analysis. Apply the owner's chart/data content preference from BETA-035 consistently. On-screen label Total for an average is misleading; include this in BETA-033 presentation redesign.
- **Acceptance:** Average Stock displays and exports the same authorized calculated result 109.50 with a meaningful label in both CSV and PDF. Underlying count 2 and sum 219 remain correct. Scheduled and other advanced report export paths are investigated and covered as applicable. Existing ordinary summary and detail export semantics and security controls remain intact.
- **Status:** Open — discrepancy confirmed by supplied artifacts; root cause not yet established; no code change or test execution authorized.

## Change log

- 2026-12-11: Created register and recorded BETA-001.
- 2026-12-11: Recorded owner feedback BETA-002 on unfocused input visibility.
- 2026-12-11: Recorded BETA-003 (limited icon selection) and BETA-004 (automatic and manual configurable IDs throughout Ventio).
- 2026-12-11: Recorded BETA-005 (desktop width), BETA-006 (section-based designer navigation) and BETA-007 (explicit Advanced configuration).
- 2026-12-11: Recorded BETA-008, draft field rename leaves stale references and blocks DocType save.
- 2026-12-11: Recorded successful BETA-008 workaround and BETA-009 misleading Edit schema label.
- 2026-12-11: Recorded BETA-010, user-facing preview without unnecessary technical clutter.
- 2026-12-11: Recorded BETA-011, excessive first-application workflow friction and unclear readiness.
- 2026-12-11: Recorded BETA-012, activation action buried at the bottom of the application details page.
- 2026-12-11: Recorded BETA-013, unclear activation success feedback and missing obvious next action.
- 2026-12-11: Recorded BETA-014, raw ACTIVE_LOCAL status label in Applications.
- 2026-12-11: Recorded BETA-015, accidental sidebar opening on left-edge mouse contact.
- 2026-12-11: Recorded BETA-016 on generated grid presentation and first successful product record.
- 2026-12-11: Recorded BETA-017 and BETA-018 on direct cell editing and bulk editing usability; owner observed quantity change from 120 to 119.
- 2026-12-11: Recorded BETA-019 on confusing search/filter controls and removal of sort criteria.
- 2026-12-11: Recorded BETA-020, repeated password-entry friction, and successful manual refresh, search and application restart persistence observations.
- 2026-12-11: Recorded BETA-021 on alarming leave-page warnings during ordinary navigation.
- 2026-12-11: Recorded BETA-022 on excessive record-edit navigation and successful relationship picker observation.
- 2026-12-11: Recorded BETA-023, raw relationship UUID in the generated records grid.
- 2026-12-11: Extended BETA-023 with confirmed raw UUID display in the record details view; related decimal and status presentation observations noted.
- 2026-12-11: Updated BETA-023 with successful dynamic relationship rename verification in the edit form.
- 2026-12-11: Recorded BETA-024, calculated-field addition blocked on a populated DocType.
- 2026-12-11: Recorded BETA-025, silent loss of unsaved DocType changes on back navigation; high priority.
- 2026-12-11: Recorded BETA-026 and BETA-027, incorrect dependent calculation and reported calculated-record save failure; high priority.
- 2026-12-11: Corrected BETA-026 after owner fixed expression configuration; live calculations verified. Updated BETA-027 to reflect unconfirmed persistence versus display. Recorded BETA-028 on unexpected return to Home.
- 2026-12-11: Extended BETA-027 with screenshot evidence of the empty unfiltered Profit Test grid after the save attempt.
- 2026-12-11: Recorded BETA-029 on placeholder-only table preview and proposed visual layout improvements.
- 2026-12-11: Extended BETA-029 with metric preview placeholder evidence.
- 2026-12-11: Extended BETA-029 with successful runtime table rendering and metric value 119; noted missing default controls in the selected layout.
- 2026-12-11: Recorded BETA-030 on unlabeled custom action selectors and raw action identifiers.
- 2026-12-11: Recorded BETA-031 on missing automatic refresh after custom create action; second record and correct sum 219 verified after manual refresh.
- 2026-12-11: Recorded BETA-032 on limited component properties and proposed visual customization.
- 2026-12-11: Updated BETA-028 with the owner's estimated five-minute recurrence of automatic Home navigation; added horizontal layout preview evidence to BETA-029.
- 2026-12-11: Recorded BETA-033 on report and chart presentation; grouped count and sum values matched the two existing product records.
- 2026-12-11: Recorded BETA-034 and BETA-035 on interactive export destination selection and missing chart in generated PDF; inspected supplied PDF and confirmed numeric data.
- 2026-12-11: Recorded successful CSV artifact inspection; correct headers, values and encoding.
- 2026-12-11: Added consolidated manual beta checkpoint, local scenario state, verification matrix and continuation point; recorded owner-confirmed Excel opening and explicit chart versus data-only export preference in BETA-035. Register remains 35 entries (34 open, 1 closed).
- 2026-12-11: Recorded owner-directed remediation sequence and closure gate before VAUS; preserved deferred AI-assisted live application construction concept. Documentation only.
- 2026-12-11: Recorded BETA-036 and BETA-037 and positive one-time PDF schedule execution evidence; verified intended output path against installed-build source. Actual generated file inspection pending.
- 2026-12-11: Verified owner-supplied scheduled PDF visually and by text extraction; successful one-time schedule confirmed end to end. Existing BETA-035 applies to scheduled chart-capable export content selection too. No new defect entry.
- 2026-12-11: At owner request, removed former BETA-026 from the register and detailed defect sections. Retained successful live calculation evidence in the verification matrix and historical audit trail. Remaining 36 entries are all open; BETA-027 remains unresolved. No renumbering or code changes.
- 2026-12-11: Corrected BETA-028 timing assumption (no fixed interval established); recorded BETA-038 for detail report execution failure with exact screenshot error. Register now 37 open entries.
- 2026-12-11: Recorded BETA-039 after confirming correct on-screen Ratio result and its omission in both actual CSV/PDF artifacts. Register totals 38 open entries. Manual report round reached the agreed stopping point; remaining untested report capabilities are not accepted by implication.
- 2026-12-11: Finalized manual evaluation handoff for the next conversation; verified 38 active findings and corrected stale timing/version wording. Next phase is engineering diagnosis. Documentation only.
