# Wave01 — focused projection repair and formatter evidence

Date: 2026-12-04. Status: partial verification; no central acceptance or release.

## Failure and repair

Baseline `6e9408145d86cfe0749572c84dae2380dd03a388`: owner-provided Windows local transcript reproduced both failures from the comprehensive gate in `packages/ventio_native_client/test/application_runtime/dynamic_record_form_page_test.dart`, lines 246 and 334. Expected no `protectedNote` label, found one. This establishes a field-label exposure, not proof of protected-value disclosure.

Repair commit [3b39c35](https://github.com/abedkilany/Ventio/commit/3b39c354ea8c8621f149fd73bd88569c031f1425), on `lead/wave01-security-final-gate`: one production file `lib/src/application_runtime/dynamic_record_form_page.dart` (relative to Native Client). Outside the strict local edit projection, intersect record read/write masks with additional UI masks when both exist; retain metadata fallback only in absence of masks. Strict session-bound local projection logic unchanged. Original failing assertions unchanged.

## Focused results

Both exact selectors passed locally on detached HEAD `3b39c354ea8c8621f149fd73bd88569c031f1425`, each reporting `00:01 +1: All tests passed!` (owner-provided transcript; not independent clean-tree evidence).

| Selector | Local Windows | Hosted Windows |
|---|---|---|
| record form renders only fields in an authorized projection | PASS 1 | PASS 1, run [47308768859](https://github.com/abedkilany/Ventio/actions/runs/47308768859) |
| record form clears values when projection becomes redacted | PASS 1 | NOT_CONFIRMED |

Hosted evidence: owner-provided archive `logs_127935577403.zip`, `windows/8_Run focused Windows cloud acceptance.txt`; exact checkout SHA confirmed in checkout log. At 09:43:03.9756777 UTC targeted result exit 0; pass=1 fail=0 skip=0. GitHub API independently confirms run 47308768859 completed successfully. Archive contains only first selector; second hosted result not confirmed. No new full regression requested or run for this repair.

## Formatter repair — local only, not yet committed

Owner executed `dart format test/identity/local_password_protection_test.dart test/identity/local_role_administration_test.dart test/security/stage054_condition_authorization_refresh_test.dart lib/src/application_runtime/dynamic_record_form_page.dart` on the repair checkout. Four files checked, three changed, 0.15 s. Production repair file unchanged. Then `dart format --output=none --set-exit-if-changed lib test integration_test`: 273 files, 0 changed, 4.96 s. Local format check PASS. `git diff --stat`: three test files, 25 insertions, 8 deletions; full diff not supplied, so semantic equivalence not independently inspected. Windows generated plugin registrant .cc/.h and generated_plugins.cmake emitted LF/CRLF warnings, no substantive diff in supplied stat; exclude from commit. Stage only the three named test files after diff review. Hosted format check on committed revision remains pending.

## Disposition

Retain original comprehensive evidence for unaffected scope. Complete second exact hosted selector, commit formatter-only changes after review, verify hosted format gate and directly affected authorization regression scope. Reconcile original Host skips against applicability. No repeat of full regression absent explicit authorization and justified necessity. No acceptance counter increment or release on this partial evidence.

## Final focused follow-up (2026-12-04)
Owner-provided archive `logs_127938168325.zip`, `windows/8_Run focused Windows cloud acceptance.txt`: second selector `record form clears values when projection becomes redacted` PASS, exit 0, pass=1 fail=0 skip=0 at 09:49:51 UTC, checkout `3b39c35`. This supersedes NOT_CONFIRMED above.

Archive `logs_127939181005.zip`, same step: checkout `8d8c8f4` (normalize Wave01 security test formatting), operation format-check, Native 273 files zero changed, Core 29 files zero changed, both PASS, verification exit 0 at 09:51:52 UTC. Owner-supplied full diff reviewed: only whitespace, line wrapping and trailing commas in the three named tests, no assertion changes. Formatting now committed and hosted verified. Earlier local-only/pending status superseded. Both original failing selectors and original formatter failure now resolved. Remaining: assess directly affected authorization regression scope and original two Host skip applicability before central acceptance; no full rerun authorized.

## Lead disposition before integration
Owner-provided Windows transcript: `flutter test --no-pub --reporter expanded test/application_builder/extension_studio_test.dart --plain-name "Host field masks hide details and persist per identity"` PASS 1, 00:01. Exact HEAD not printed in this transcript; worktree previously on projection repair with subsequent formatting-only commit. No independent clean-tree claim. Review confirms strict local session-bound permission path and creation permission logic unchanged; record masks now bound additional UI masks in non-strict path. Two original skips are explicitly allowlisted by Windows verification script: real Host process credentials/scope absent; disposable loopback PostgreSQL opt-in absent. Both outside standalone wave scope, not PASS, remain distributed integration obligations. Original failures addressed with focused results; no full rerun. Candidate 8d8c8f47aee3732995df3c9755902b522e46d1d1 is six commits ahead and zero behind main 9980cfb0992e8e67e649737fb6efcb223ce46b8e; diff limited to projection repair and three security test files. Lead authorizes fast-forward source integration under Owner's prior conditional merge instruction. Central stage acceptance/dashboard publication separate; no release.
