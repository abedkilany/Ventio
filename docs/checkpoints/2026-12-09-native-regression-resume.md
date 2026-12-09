# Ventio — regression repair handoff, 2026-12-09

Status: OPEN; no release or stage acceptance implied. Repository: abedkilany/Ventio, branch main. This checkpoint records evidence and pending work, not a new development directive.

## Resume here
Latest product-repair commit: de7e233bc82b51cabf717506ed3b8153fd8b24fc.
Latest observed repository commit before this checkpoint: bfde5fa83d72b0068c1a4884bbd77042ad30c013 (dashboard reconciliation; 773398a8e169e2007ac055e094a58e5f57ad0888 records VITO run 20).
Latest targeted run: https://github.com/abedkilany/Ventio/actions/runs/48266103526 (run 20, completed FAILURE).
Planning and Windows watchdog preflight PASS. Two of five Native files PASS; three FAIL. Do not rerun successful files unnecessarily.

| File under packages/ventio_native_client | Result | Evidence / next action |
|---|---|---|
| test/application_runtime/stage098_accepted_record_sharing_route_test.dart | PASS | job 148173264800 |
| test/records/stage083_local_aggregate_metadata_integration_test.dart | PASS | job 148173264891 |
| test/events/stage073_local_lifecycle_event_store_integration_test.dart | FAIL | job 148173264871; S073-NATIVE44 CONDITION_ACTION_PACKAGE_UNAVAILABLE. Inspect installed active snapshot and graph activation fixture, without bypassing trust checks. |
| test/application_runtime/stage098_non_owner_accepted_share_route_test.dart | FAIL | job 148173264974; grant attempt targets the member themself, yielding ArgumentError rather than expected authorization denial. Use a valid distinct recipient to actually exercise non-owner denial; retain privacy and unchanged-grant assertions. |
| test/records/stage098_sharing_authorization_integration_test.dart | FAIL | job 148173264824; line 429 expected Write candidate, actual Needle write candidate. Verify against seeded values; preserve all authorization checks. |

Earlier targeted run 18 (48260660651) confirmed S081 notification integration and S094 analytics runtime PASS. Run 19 (48262259832) exposed deeper failures; superseded for the five files by run 20. The Native seven-file repair batch now has four passing files and three failing files.

## Last product changes and caveats
- S073: 2a9ce65893e8a10175b9dce7952cc222b4bc007a, f89e4c2c7ba20c072ccfc0a763897fbd2eeb7edf, 9f4240624c4c03e5569ca26a11812540e5c0d070, c9b0b0d94b506e6d41ef17ebdbcb306adf4c2e9e introduce owner-only admission for declared extension lifecycle edges, with platform update permission, active owner and transactional row checks retained. This owner-only fallback was an engineering decision, not explicit owner approval of a new authorization policy. Review against S070 requirements; do not broaden access or treat as accepted. Transaction-scoped identity wrappers may need explicit forwarding; inspect before changing shared behavior.
- S083: 58bd7ed346da91bf0bce6fa3dbca482127d4902e corrected module-qualified join digest and required customer reference fixture.
- S094: 42bec9d338f0fd56963b09d9406251c1a384bcc1 uses canonical UTC execution periods in result/trend. S083 combined integration now passes; dedicated analytics runner regression remains to be checked separately (not part of run 20).
- S098: test-only Host-mode seeding helper 0ae9182c1fb2723dfc7cfc362591311a43be5768 keeps tested store in standalone mode; 6354d5c46d8f56ec85e928e573d41cbe93c4195b and 26c06a21e70c8ab3717eaa403487b3248f23f5dd adjust real async database/widget teardown; 0be1e32dfc91b3e049d303a914b0908dcc7bcc73 and de7e233bc82b51cabf717506ed3b8153fd8b24fc use canonical S043 field policies and retain nested child-field confidentiality assertions. Do not weaken authorization to pass tests.

## Wider regression baseline
Run 48173128230: Native 237 files, 159 pass / 75 fail / 3 timeout (historical baseline, not current recount). Core base 130/130 passed. Core supplemental 20/23 files passed; three failing files subsequently repaired (S058 and S094 advanced verified run 48258433753; S094 metadata fix 0c7864001c3e04cc1aaeb9e80140d734fdac4550, owner confirmed targeted success). Windows integrations 3/5 passed; format and static analysis failures remain. VITO now terminates stuck Native files and continues. Do not claim full regression acceptance; remaining Native files, integration failures, and formatting/analysis still require work. Other Host/live-service/release scopes outside standalone gate are not validated.

## Next operation
First fix the three remaining failures above. Then dispatch only those three files using https://github.com/abedkilany/Ventio/actions/workflows/vito-standalone-regression.yml:
- branch main
- mode targeted
- runners 3
- files: test/events/stage073_local_lifecycle_event_store_integration_test.dart,test/application_runtime/stage098_non_owner_accepted_share_route_test.dart,test/records/stage098_sharing_authorization_integration_test.dart
- authorization: AUTHORIZE_PRODUCT_TESTS
- leave source_run and wave_id blank.

Owner manually dispatches Actions. No local tests, no full regression until explicitly agreed. No dashboard edits or acceptance registry changes for this checkpoint. Fix root causes, retain security assertions; evidence on GitHub is authoritative. Continue in concise Arabic with the owner. No further repair changes were made during checkpoint creation.
