# D-018 Lead office Windows focused verification — 2026-12-03

Evidence source: owner-provided PowerShell console output in the Project Lead conversation. This is revision-scoped provisional repair evidence, not final acceptance, not a GitHub Actions result.

Environment: office checkout V:\Projects\Ventio, Flutter 3.44.1, Dart 3.12.1, dependencies restored with enforce-lockfile; initial clean Git worktree at 0a7f92d. Each selector executed independently with flutter test --no-pub --reporter expanded and --plain-name. No full regression performed.

| Selector | Tested SHA | Outcome | Reported elapsed seconds |
|---|---|---|---:|
| S054-DECL-03 | 0a7f92dfbdb94763badc4ea4818578faadc78762 | FAIL: typed list fixture | 0 |
| S054-VALID-01 | 0a7f92dfbdb94763badc4ea4818578faadc78762 | PASS | 11 |
| S014-AC06 | 0a7f92dfbdb94763badc4ea4818578faadc78762 | PASS | 11 |
| S014-AC07 | 0a7f92dfbdb94763badc4ea4818578faadc78762 | PASS | 8 |
| S046 lifecycle audit | 0a7f92dfbdb94763badc4ea4818578faadc78762 | FAIL: expected owner actor on four bootstrap events before session establishment | 14 |
| S046 package audit | 0a7f92dfbdb94763badc4ea4818578faadc78762 | PASS | 6 |
| S046 writer contention | 0a7f92dfbdb94763badc4ea4818578faadc78762 | PASS | 10 |
| S054-DECL-03 | 38a3d44467f720059c7d21b38685c3acc9faae29 | FAIL: invalid legacy parent multiplication fixture | 0 |
| S054-DECL-03 | 413f79e67893431377f58f17c42f35e0b573a592 | PASS | 0 |

Six distinct original cases now have provisional passing evidence; one of the seven remains unresolved. Prior Lead count 88/161 implies 94/161 provisional, 67 outstanding, of which 54 remain in Lead scope and 13 are in the separately tracked LM01 scope pending review/integration. Do not add LM01 results automatically. Full gate HOLD. S046 remaining test requires an exact bootstrap-versus-authenticated actor assertion reviewed against the production identity/audit code. No production security behavior changed. Prior passing selectors are not to be rerun absent an identified regression dependency.


## S046 lifecycle closure — 2026-12-03

Owner console evidence: the corrected test passed locally on Windows (1 PASS, 0 FAIL, elapsed 29 seconds) with `flutter test --no-pub --reporter expanded test/audit/local_audit_trail_test.dart --plain-name "real record, identity"`. The tested working-tree change was subsequently committed and pushed as `66fee5f4762b71b41a2c85f25d3d6f143ceb9bf3`; the Lead inspected the remote commit and confirmed it changes only the intended test. The exact bootstrap action sequence, absent pre-session actors, shared bootstrap correlation, and owner attribution of all subsequent events remain explicitly asserted. Production code is unchanged. Scoped formatter and git diff --check passed; the owner reported a clean synchronized worktree after push.

The seven distinct cases in this Lead batch now have passing revision-scoped evidence. Provisional repair total is 95/161, with 66 original cases outstanding: 53 Lead cases and 13 separately delivered LM01 cases pending Lead review/integration. No full regression, additional test rerun, or final acceptance is claimed.
