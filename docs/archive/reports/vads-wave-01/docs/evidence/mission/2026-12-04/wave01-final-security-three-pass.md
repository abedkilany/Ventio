# Wave01 final targeted security gate — 3/3 PASS

Date: 2026-12-04. Evidence: Owner-provided Windows PowerShell transcripts, isolated Ventio-Final worktree, packages/ventio_native_client. Candidate branch lead/wave01-security-final-gate.

| Stage | Exact test file and selector | Observed HEAD | Result |
|---|---|---|---|
| S038 | test/identity/local_role_administration_test.dart — Wave01 security member cannot assign a grant bearing role to self | 0bb812d6efb76cce152bfc1ec109e87a77ab0cc7 | 1 PASS, 17s |
| S040 | test/identity/local_password_protection_test.dart — workspace backup excludes owner and recovery verifiers | 6e9408145d86cfe0749572c84dae2380dd03a388 | 1 PASS, 19s |
| S054 | test/security/stage054_condition_authorization_refresh_test.dart — Wave01 security denied condition values produce indistinguishable outcomes | 0bb812d6efb76cce152bfc1ec109e87a77ab0cc7 | 1 PASS, 17s |

All executed with flutter test --no-pub --reporter expanded <test file> --plain-name <selector>. Each transcript reports All tests passed! No failure or skip in these three successful executions. S038 verifies authenticated member denial, unchanged permission/assignment and positive owner assignment. S040 verifies real diagnostic persistence/export, extension export and backup credential exclusion and existing restore checks. S054 compares matching/nonmatching protected dependency values, member projections, form denial, generic update errors and no persisted mutation.

Prior S040 attempt at 0bb812d failed EMPTY_EXTENSION because the test export fixture contained no DocType. Corrected in 6e94081 by adding a valid synthetic DocType, without changing production code or weakening assertions. GitHub compare confirms successor differs solely in local_password_protection_test.dart, one commit ahead; retain S038/S054 passes without duplicate targeted execution. Candidate tree 635a552d093b3473cb1ae023640149c7858c1b5d.

Evidence qualification: checkout transcript reports three locally modified generated Windows Flutter plugin registration files (generated_plugin_registrant.cc/.h, generated_plugins.cmake). No clean-tree or independent runner claim. Before comprehensive acceptance verify those generated changes and pin clean intended revision; do not commit unintended generated files. Static checks on newly authored tests and comprehensive standalone gate remain pending. No aggregate suite pass, central acceptance or release claimed yet. Owner-approved sequence: three focused security passes -> one comprehensive gate -> targeted fixes only if needed -> documented central closure.
