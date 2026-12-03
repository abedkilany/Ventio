# D-018-LM01 — Local Manager: S049/S050 record-list and grid repair

**Authority:** Lead, following Owner's explicit request to delegate a group to the local manager.
**Status:** ASSIGNED / awaiting local manager ACK; not ACTIVE until acknowledged.
**Base:** 9bdcff335f6c4213ce3f638dc66dd38dea2604e1
**Exclusive implementation branch:** `local-manager/d018-s049-s050-grid-repair` (created and verified at base).
**Parent mission:** D-018 bounded post-gate repairs. This is a subassignment, not new roadmap-stage acceptance or full-regression authorization.

## Objective and frozen scope

Resolve all 13 original non-success test identities below from interrupted local run 20261203T065659989Z (Native 608 passed, 161 failed; archive SHA-256 541e03b8b24574f0fbe3439256673a10ae7932a66776222640911a0638862e76). Previous Lead evidence provisionally reconciles 88/161; 73 outstanding, of which these 13 belong to LM01 and the other 60 remain Lead-owned.

All paths relative to packages/ventio_native_client/test/:

| File | Original failing case |
|---|---|
| application_manager/stage050_grid_preferences_test.dart | S050 read reprojects preferences after live S043 revocation and schema change |
| application_runtime/dynamic_record_grid_page_test.dart | S050 validates text and numeric edits at the trusted write boundary |
| application_runtime/dynamic_record_grid_page_test.dart | S050 keyboard focus traverses cells and Escape cancels editing |
| application_runtime/dynamic_record_grid_page_test.dart | S050 member grid omits S043-denied field names and values |
| application_runtime/dynamic_record_grid_page_test.dart | S050 child reorder and edits save once through parent aggregate |
| application_runtime/dynamic_record_grid_page_test.dart | S050 uses stable ties and stops at 1,000 with generic lookahead |
| application_runtime/stage049_dynamic_record_list_page_test.dart | S049 local pages are bounded, deterministic and accessible |
| application_runtime/stage049_dynamic_record_list_page_test.dart | S049 detail return keeps page and refresh reconciles delete |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 persisted rows reload into the reopened local list |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 member list omits denied rows and fields in rendered semantics |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 empty and failed queries present safe states |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 pagination semantics and keyboard actions work both ways |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 detail edit returns changed and reloads the retained page |

## Execution rules

1. Use a separate Git worktree or checkout that does not alter Owner's or Lead's existing checkout or uncommitted work. Fetch exact base and verify branch. Acknowledge LM01 through WRMP before making implementation changes. Do not move or write Lead's branch, main, or any shared integration branch. No merge/rebase of moving Lead head without authorization.
2. Own the four named test files and the narrow S049/S050-specific production grid and grid-preferences modules. Lead reserves all other code, including shared record repository, local store, form/details pages, builder router, shared application service, global test config and workflows. If a real root cause requires editing a reserved path, record exact proposed patch and request Lead clearance before changing it. No broad refactor, dependency changes, security weakening, skipped tests, or global timeout increases.
3. Inspect production DynamicDocTypePage routing: standalone local routes now delegate to DynamicRecordGridPage, while older S049 fixtures target the legacy list buttons. Reconcile test selectors, expected ordering, search submission, authorized field controls, keyboard navigation, detail reopen, empty/error states with current contracts, preserving behavioral intent. Do not alter production purely to satisfy outdated selectors. Prioritize real defects, including the S050 live preference reprojection mismatch; reproduce and diagnose before changing expected outcomes.
4. Use real-async boundaries for actual SQLite/password work in widget tests; bounded readiness rather than blind sleeps. Keep test counts (50-page, 1,000 boundary, all denial cases) and all security assertions. Prefer representative real API-created seed plus batch synthetic bulk fixture where appropriate. Document any per-case timeout and why. Run only focused selectors/files in your own local worktree, sequentially when expensive. Avoid rerunning unchanged passing selectors during iterations. No owner-operated test commands, no full regression, no release/build, no new CI workflow. Do not monopolize resources; keep at most one heavy local suite at a time.
5. If failures are related, repair shared root cause once, then validate the affected set. If blocked, report promptly with precise failure, attempted diagnosis, path and proposed resolution. Continue independent remaining cases where safe; do not wait silently.

## Deliverable and gate

Push the implementation branch. For each of 13 original cases, record actual PASS/FAIL/BLOCKED/NOT_RUN, exact candidate SHA, selector, command, duration, test count and evidence location. Preserve raw logs; no sensitive material in public output. Include source/fixture classification, changed files, outstanding risks, and final scoped analyzer/format evidence. Publish checkpoint/ACK and final report on reports/vads-wave-01 via WRMP, appending evidence without overwriting Lead's work or changing global acceptance counts; refetch before updates and reconcile concurrent writes. Return candidate SHA and evidence to Lead; only Lead integrates. Local manager may delegate bounded tasks internally if actually available; no invented worker status.

**STOP at focused delivery. Full regression remains HOLD.**
