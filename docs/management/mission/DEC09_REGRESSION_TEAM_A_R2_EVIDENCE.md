# Team A — historical failure excerpts

Source: VITO baseline 48173128230, before later repairs. These are selected raw reporter/stack lines, not fresh results; consult assigned test and source. Full job links are in R2 mission. No access to other team needed.

## test/records/stage098_local_record_sharing_test.dart

```text
[ERROR] Expected: ['00000000-0000-4000-8000-000000000000', '00000000-0000-4000-8000-000000000001']
Actual: MappedListIterable<LocalRecordSharingGrant, String>:[
Which: at location [0] is '00000000-0000-4000-8000-000000000001' instead of '00000000-0000-4000-8000-000000000000'
package:flutter_test/src/widget_tester.dart 473:18          expect
test\records\stage098_local_record_sharing_test.dart 442:5  main.<fn>
[FAIL] grant list is manager-only and omits revoked and expired entries | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage098_local_record_sharing_test.dart
```

## test/records/stage101_permission_memory_profile_test.dart

```text
[ERROR] SqfliteFfiException(sqlite_error: 5, , SqliteException(5): while executing, database is locked, database is locked (code 5)
package:sqflite_common_ffi/src/method_call.dart 126:9  responseToResultOrThrow
package:sqflite_common_ffi/src/isolate_io.dart 84:12   SqfliteIsolate.handle
[FAIL] profiles canonical row and field authorization with RSS samples | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage101_permission_memory_profile_test.dart
```

## test/security/stage044_direct_navigation_permissions_test.dart

```text
Expected: true
Actual: <false>
[ERROR] Test failed. See exception logs above.
[FAIL] S044-CACHE01 and S044-REVOKE01 session change clears report and page state | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_direct_navigation_permissions_test.dart
Expected: true
Actual: <false>
[ERROR] Test failed. See exception logs above.
[FAIL] S044-REVOKE01 clears an open saved report after same-member records.read revocation on resume | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_direct_navigation_permissions_test.dart
Expected: true
Actual: <false>
[ERROR] Test failed. See exception logs above.
[FAIL] S044-CACHE01 removing the selected section clears nested report state | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_direct_navigation_permissions_test.dart
Expected: true
Actual: <false>
[ERROR] Test failed. See exception logs above.
[FAIL] S044-CACHE01 and S044-REVOKE01 logout clears an open report and page | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_direct_navigation_permissions_test.dart
Expected: true
Actual: <false>
```

## test/security/stage044_local_report_filter_edge_test.dart

```text
[ERROR] LOCAL_REPORT_UNAVAILABLE: The local report is unavailable for the current workspace policy.
package:ventio_native_client/src/platform/applications/local_sample_report_service.dart 109:7  LocalSampleReportService.run
[FAIL] S044-FILTER01 omitted and empty maps include all rows while null selects only null-valued projected rows | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_local_report_filter_edge_test.dart
```

## test/security/stage044_local_report_permissions_test.dart

```text
[ERROR] Expected: Set:['LOCAL_FIELD_PERMISSION_DENIED']
Actual: Set:['LOCAL_PERMISSION_DENIED']
Which: does not contain 'LOCAL_FIELD_PERMISSION_DENIED'
package:flutter_test/src/widget_tester.dart 473:18               expect
test\security\stage044_local_report_permissions_test.dart 511:7  main.<fn>
[FAIL] S044-FILTER01 and S044-COLS01 use generic field denial with no field leakage | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_local_report_permissions_test.dart
```

## test/security/stage044_local_report_projection_test.dart

```text
[ERROR] Expected: Set:['LOCAL_FIELD_PERMISSION_DENIED']
Actual: Set:['LOCAL_PERMISSION_DENIED']
Which: does not contain 'LOCAL_FIELD_PERMISSION_DENIED'
package:flutter_test/src/widget_tester.dart 473:18              expect
test\security\stage044_local_report_projection_test.dart 490:7  main.<fn>
[FAIL] S044-COLS01 denied field sources fail generically across report operators | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_local_report_projection_test.dart
```

## test/security/stage044_navigation_report_role_matrix_test.dart

```text
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "Matrix saved report": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S044-MAT01 owner reaches Extension Studio and runs the saved report | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_navigation_report_role_matrix_test.dart
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "Matrix saved report": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S044-MAT01 explicitly granted member reaches Studio and saved report | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage044_navigation_report_role_matrix_test.dart
```

## test/security/stage045_local_report_result_sensitivity_test.dart

```text
Expected: 'LOCAL_FIELD_PERMISSION_DENIED'
Actual: 'LOCAL_PERMISSION_DENIED'
Which: is different.
Expected: LOCAL_FIELD_PERM ...
Actual: LOCAL_PERMISSION ...
[ERROR] Test failed. See exception logs above.
[FAIL] S045-A02/A04 local report results disclose only authorized projections | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage045_local_report_result_sensitivity_test.dart
```

## test/security/stage045_sensitive_copy_boundary_test.dart

```text
[ERROR] Test failed. See exception logs above.
[ERROR] Bad state: Extension store is closed.
package:ventio_native_client/src/local_data/local_store_transaction.dart 59:18                 LocalStoreTransactionCoordinator.ensureOpen
package:ventio_native_client/src/identity/local_identity_repository.dart 2006:19               LocalIdentityRepository.authenticatedLocalSession
package:ventio_native_client/src/application_manager/local_extension_store.dart 1929:17        LocalExtensionStore.authenticatedLocalSession
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 1959:41  _DynamicRecordDetailsPageState._refreshHistoryOwnerAdmission
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 1951:7   _DynamicRecordDetailsPageState._refreshHistoryOwnerAdmission
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 238:5    _DynamicRecordDetailsPageState._onAuthenticatedSessionChanged
package:ventio_native_client/src/identity/local_identity_repository.dart 333:17                LocalIdentityRepository._notifyAuthenticatedSessionListeners
package:ventio_native_client/src/identity/local_identity_repository.dart 1928:5                LocalIdentityRepository._invalidateLocalSession
package:ventio_native_client/src/identity/local_identity_repository.dart 1912:31               LocalIdentityRepository.signOutLocalOwner
package:ventio_native_client/src/application_manager/local_extension_store.dart 7543:15        LocalExtensionStore.close
test\security\stage045_sensitive_copy_boundary_test.dart 186:17                                main.<fn>
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S045-A03 ordinary detail copy uses the current authorized projection | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage045_sensitive_copy_boundary_test.dart
```

## test/security/stage045_sensitive_display_test.dart

```text
[ERROR] Test failed. See exception logs above.
[ERROR] Bad state: Extension store is closed.
package:ventio_native_client/src/local_data/local_store_transaction.dart 59:18                 LocalStoreTransactionCoordinator.ensureOpen
package:ventio_native_client/src/identity/local_identity_repository.dart 2006:19               LocalIdentityRepository.authenticatedLocalSession
package:ventio_native_client/src/application_manager/local_extension_store.dart 1929:17        LocalExtensionStore.authenticatedLocalSession
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 1959:41  _DynamicRecordDetailsPageState._refreshHistoryOwnerAdmission
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 1951:7   _DynamicRecordDetailsPageState._refreshHistoryOwnerAdmission
package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart 238:5    _DynamicRecordDetailsPageState._onAuthenticatedSessionChanged
package:ventio_native_client/src/identity/local_identity_repository.dart 333:17                LocalIdentityRepository._notifyAuthenticatedSessionListeners
package:ventio_native_client/src/identity/local_identity_repository.dart 1928:5                LocalIdentityRepository._invalidateLocalSession
package:ventio_native_client/src/identity/local_identity_repository.dart 1912:31               LocalIdentityRepository.signOutLocalOwner
package:ventio_native_client/src/application_manager/local_extension_store.dart 7543:15        LocalExtensionStore.close
test\security\stage045_sensitive_display_test.dart 191:17                                      main.<fn>
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S045-A01 owner detail is exact and member selectable projection omits sentinel | D:/a/Ventio/Ventio/packages/ventio_native_client/test/security/stage045_sensitive_display_test.dart
```

## test/events/stage073_local_lifecycle_store_dispatch_test.dart

```text
[ERROR] LOCAL_IDENTITY_REQUIRED: Lifecycle dispatch requires an authenticated local identity.
package:ventio_native_client/src/application_manager/local_extension_store.dart 2715:7  LocalExtensionStore.recoverPendingLifecycleEvents
test\events\stage073_local_lifecycle_store_dispatch_test.dart 146:13                    main.<fn>
[FAIL] S073-NATIVE34 compatibility mode cannot dispatch lifecycle work | D:/a/Ventio/Ventio/packages/ventio_native_client/test/events/stage073_local_lifecycle_store_dispatch_test.dart
```

## test/events/stage075_native_execution_safety_test.dart

```text
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S075-NATIVE13 multi-alias and message graphs produce safe terminal failures without partial effects | D:/a/Ventio/Ventio/packages/ventio_native_client/test/events/stage075_native_execution_safety_test.dart
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S075-NATIVE14 nested after-commit execution preserves ancestry and commits one receipt per delivery | D:/a/Ventio/Ventio/packages/ventio_native_client/test/events/stage075_native_execution_safety_test.dart
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S075-NATIVE15 later field denial rolls back earlier automatic effects and records a terminal delivery failure | D:/a/Ventio/Ventio/packages/ventio_native_client/test/events/stage075_native_execution_safety_test.dart
```

## test/records/stage067_bulk_record_update_test.dart

```text
[ERROR] Expected: ['record.update', 'record.create']
Actual: MappedIterable<LocalAuditEvent, String>:[]
Which: at location [0] is MappedIterable<LocalAuditEvent, String>:[] which shorter than expected
package:flutter_test/src/widget_tester.dart 473:18        expect
test\records\stage067_bulk_record_update_test.dart 416:7  main.<fn>
[FAIL] S067-BULK-AUDIT01 success writes each update history with batch commit | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart
[ERROR] LOCAL_PERMISSION_DENIED: The local identity cannot perform an unknown permission.
package:ventio_native_client/src/identity/local_identity_repository.dart 2124:7   LocalIdentityRepository._requireLocalPermission
package:ventio_native_client/src/identity/local_identity_repository.dart 2064:11  LocalIdentityRepository.requireLocalPermissionWithin
package:ventio_native_client/src/records/local_record_repository.dart 6065:25     LocalRecordRepository.transitionDocument.<fn>.<fn>
[FAIL] S067-S070-LIFECYCLE01 submitted row rolls back whole bulk batch | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S067-BULK-UI01 update role selects row and previews typed patch | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart
```

## test/records/stage070_document_lifecycle_test.dart

```text
[ERROR] LOCAL_PERMISSION_DENIED: The local identity cannot perform an unknown permission.
package:ventio_native_client/src/identity/local_identity_repository.dart 2124:7   LocalIdentityRepository._requireLocalPermission
package:ventio_native_client/src/identity/local_identity_repository.dart 2064:11  LocalIdentityRepository.requireLocalPermissionWithin
package:ventio_native_client/src/records/local_record_repository.dart 6065:25     LocalRecordRepository.transitionDocument.<fn>.<fn>
[FAIL] S070-RECORD-LOCK01 trusted update rejects locked documents after reopen | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart
[ERROR] LOCAL_PERMISSION_DENIED: The local identity cannot perform an unknown permission.
package:ventio_native_client/src/identity/local_identity_repository.dart 2124:7   LocalIdentityRepository._requireLocalPermission
package:ventio_native_client/src/identity/local_identity_repository.dart 2064:11  LocalIdentityRepository.requireLocalPermissionWithin
package:ventio_native_client/src/records/local_record_repository.dart 6065:25     LocalRecordRepository.transitionDocument.<fn>.<fn>
[FAIL] S070-DELETE-LOCK01 direct delete cannot bypass a submitted lifecycle lock | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart
[ERROR] Expected: ['record.create']
Actual: MappedIterable<LocalAuditEvent, String>:[]
Which: at location [0] is MappedIterable<LocalAuditEvent, String>:[] which shorter than expected
package:flutter_test/src/widget_tester.dart 473:18        expect
test\records\stage070_document_lifecycle_test.dart 624:9  main.<fn>
[FAIL] S070-ROLLBACK01 failed history append rolls back state and audit together | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart
Expected: exactly one matching candidate
Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'document-lifecycle-transition:submit'>]: []>
```

## test/records/stage071_business_rule_execution_test.dart

```text
[ERROR] Expected: true
Actual: <false>
package:flutter_test/src/widget_tester.dart 473:18             expect
test\records\stage071_business_rule_execution_test.dart 291:7  main.<fn>
[FAIL] S071-NATIVE-EXEC01 service applies one validated rule atomically | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart
[ERROR] Expected: true
Actual: <false>
package:flutter_test/src/widget_tester.dart 473:18             expect
test\records\stage071_business_rule_execution_test.dart 355:7  main.<fn>
[FAIL] S071-NATIVE-EXEC02 cross-alias invocations use their own snapshots | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart
[ERROR] Expected: true
Actual: <false>
package:flutter_test/src/widget_tester.dart 473:18             expect
test\records\stage071_business_rule_execution_test.dart 406:7  main.<fn>
[FAIL] S071-NATIVE-EXEC03 false condition reports skip without writes | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart
[ERROR] Expected: 'REVISION_CONFLICT'
Actual: 'INVALID_BUSINESS_RULE'
Which: is different.
```

## test/records/stage071_business_rule_interpreter_test.dart

```text
[ERROR] INVALID_BUSINESS_RULE: A set-field permission is invalid or reserved for the platform.
package:ventio_core/src/business_rules.dart 736:5                 _invalidRule
package:ventio_core/src/business_rules.dart 523:13                BusinessRuleValidator.validate
test\records\stage071_business_rule_interpreter_test.dart 81:65   _plan
test\records\stage071_business_rule_interpreter_test.dart 134:18  main.<fn>
[FAIL] S071-NATIVE-EVAL02 false top-level condition skips every effect | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart
[ERROR] INVALID_BUSINESS_RULE: A set-field permission is invalid or reserved for the platform.
package:ventio_core/src/business_rules.dart 736:5                 _invalidRule
package:ventio_core/src/business_rules.dart 523:13                BusinessRuleValidator.validate
test\records\stage071_business_rule_interpreter_test.dart 81:65   _plan
test\records\stage071_business_rule_interpreter_test.dart 154:18  main.<fn>
[FAIL] S071-NATIVE-EVAL03 ordered assertions and setField compose deterministically | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart
[ERROR] INVALID_BUSINESS_RULE: A set-field permission is invalid or reserved for the platform.
package:ventio_core/src/business_rules.dart 736:5                 _invalidRule
package:ventio_core/src/business_rules.dart 523:13                BusinessRuleValidator.validate
test\records\stage071_business_rule_interpreter_test.dart 81:65   _plan
test\records\stage071_business_rule_interpreter_test.dart 197:18  main.<fn>
[FAIL] S071-NATIVE-EVAL04 failed assertion exposes code and no patch result | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart
```

## test/records/stage072_local_record_transaction_action_test.dart

```text
[ERROR] Invalid argument(s): Unknown local operation permission key.
package:ventio_native_client/src/identity/local_identity_repository.dart 1701:7          LocalIdentityRepository._normalizePermission
package:ventio_native_client/src/identity/local_identity_repository.dart 1401:17         LocalIdentityRepository.setLocalRolePermission
package:ventio_native_client/src/application_manager/local_extension_store.dart 1904:19  LocalExtensionStore.setLocalRolePermission
test\records\stage072_local_record_transaction_action_test.dart 330:19                   _prepareFixture
[FAIL] S072-WORKFLOW-TX-01 uses one caller transaction and a separate record revision | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_local_record_transaction_action_test.dart
[ERROR] Invalid argument(s): Unknown local operation permission key.
package:ventio_native_client/src/identity/local_identity_repository.dart 1701:7          LocalIdentityRepository._normalizePermission
package:ventio_native_client/src/identity/local_identity_repository.dart 1401:17         LocalIdentityRepository.setLocalRolePermission
package:ventio_native_client/src/application_manager/local_extension_store.dart 1904:19  LocalExtensionStore.setLocalRolePermission
test\records\stage072_local_record_transaction_action_test.dart 330:19                   _prepareFixture
[FAIL] S072-WORKFLOW-TX-02 stale record revision rolls back action and receipt | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_local_record_transaction_action_test.dart
[ERROR] Invalid argument(s): Unknown local operation permission key.
package:ventio_native_client/src/identity/local_identity_repository.dart 1701:7          LocalIdentityRepository._normalizePermission
package:ventio_native_client/src/identity/local_identity_repository.dart 1401:17         LocalIdentityRepository.setLocalRolePermission
package:ventio_native_client/src/application_manager/local_extension_store.dart 1904:19  LocalExtensionStore.setLocalRolePermission
test\records\stage072_local_record_transaction_action_test.dart 330:19                   _prepareFixture
[FAIL] S072-WORKFLOW-TX-03 later workflow failure rolls back action and receipt | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_local_record_transaction_action_test.dart
```

## test/records/stage072_native_execution_test.dart

```text
[ERROR] PathAccessException: Deletion failed, path = 'C:\Users\runneradmin\AppData\Local\Temp\ventio-stage001-20261208T221319269Z\s072_native_d909d7d' (OS Error: The process cannot access the file because it is being used by another process, errno = 32)
test\records\stage072_native_execution_test.dart 530:33  main.<fn>
test\records\stage072_native_execution_test.dart 475:23  main.<fn>
[FAIL] S072-NATIVE-EXEC01 activation survives store reopen and commits create plus ordered message result | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_native_execution_test.dart
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S072-NATIVE-EXEC02 same receipt replays ordered keys without another write and rejects hash conflict | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_native_execution_test.dart
[ERROR] LOCAL_PERMISSION_DENIED: The local identity cannot perform an unknown permission.
package:ventio_native_client/src/identity/local_identity_repository.dart 2124:7   LocalIdentityRepository._requireLocalPermission
package:ventio_native_client/src/identity/local_identity_repository.dart 2064:11  LocalIdentityRepository.requireLocalPermissionWithin
package:ventio_native_client/src/records/local_record_repository.dart 6065:25     LocalRecordRepository.transitionDocument.<fn>.<fn>
[FAIL] S072-NATIVE-EXEC03 later lifecycle denial rolls back earlier action and exposes no message result | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_native_execution_test.dart
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S072-NATIVE-EXEC04 one physical update target cannot repeat across batch invocations | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage072_native_execution_test.dart
[ERROR] INVALID_BUSINESS_RULE: Expression shape is unknown or ambiguous.
package:ventio_core/src/business_rules.dart 736:5           _invalidRule
package:ventio_core/src/business_rules.dart 196:5           BusinessRuleExpression._fromJson
```

## test/records/stage075_automatic_binding_activation_test.dart

```text
[ERROR] CONDITION_ACTION_PACKAGE_UNAVAILABLE: The referenced local package has no active installed snapshot.
package:ventio_native_client/src/records/local_record_repository.dart 471:5  _requireInstalledConditionActionBundle
[FAIL] S075-NATIVE07 approved automatic binding and S072 graph commit atomically at exact scope | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage075_automatic_binding_activation_test.dart
[ERROR] Expected: throws <Instance of 'ContractError'>
Actual: <Instance of 'Future<void>'>
Which: threw ArgumentError:<Invalid argument(s): Organization, company and branch are required.>
stack package:ventio_native_client/src/records/local_record_models.dart 79:9                        RecordScope.validate
package:ventio_native_client/src/records/local_condition_action_models.dart 62:11             LocalConditionActionActivationRequest.validate
package:ventio_native_client/src/records/local_record_repository.dart 3167:13                 LocalRecordRepository.activateLocalConditionActionGraph
package:ventio_native_client/src/application_manager/local_extension_store.dart 2310:27       LocalExtensionStore.activateLocalConditionActionGraph
package:ventio_native_client/src/platform/applications/local_application_service.dart 776:23  LocalApplicationService.activateLocalConditionActionGraph.<fn>
package:ventio_native_client/src/platform/applications/local_application_service.dart 94:26   LocalApplicationService._observe
package:ventio_native_client/src/platform/applications/local_application_service.dart 774:9   LocalApplicationService.activateLocalConditionActionGraph
test\records\stage075_automatic_binding_activation_test.dart 339:19                           main.<fn>
package:flutter_test/src/widget_tester.dart 507:8                                             expectLater
test\records\stage075_automatic_binding_activation_test.dart 338:15                           main.<fn>
test\records\stage075_automatic_binding_activation_test.dart 324:23                           main.<fn>
package:flutter_test/src/widget_tester.dart 507:8                    expectLater
```

## test/application_runtime/stage094_analytics_runner_regression_test.dart

```text
[ERROR] Expected: ['2026-03-01T05:00:00.000Z', '2026-03-02T05:00:00.000Z']
Actual: MappedListIterable<Stage094TrendPoint, String>:[
Which: at location [0] is '2026-03-01T00:00:00-05:00' instead of '2026-03-01T05:00:00.000Z'
package:flutter_test/src/widget_tester.dart 473:18                             expect
test\application_runtime\stage094_analytics_runner_regression_test.dart 175:5  main.<fn>
[FAIL] datetime period selection normalizes offsets to trusted UTC keys | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage094_analytics_runner_regression_test.dart
[ERROR] Expected: throws <Instance of 'ContractError'>
Actual: <Closure: () => Stage094AnalyticsResult>
Which: returned <Instance of 'Stage094AnalyticsResult'>
package:flutter_test/src/widget_tester.dart 473:18                             expect
test\application_runtime\stage094_analytics_runner_regression_test.dart 243:5  main.<fn>
[FAIL] ratio rejects a zero denominator and trend rejects a zero baseline | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage094_analytics_runner_regression_test.dart
```

## test/final16/c/stage092_host_print_context_source_test.dart

```text
[ERROR] Expected: contains 'widget.definition.name != docTypeName'
Actual: 'Future<void> reauthorizeHostPrint() async {\n'
Which: does not contain 'widget.definition.name != docTypeName'
package:flutter_test/src/widget_tester.dart 473:18                expect
test\final16\c\stage092_host_print_context_source_test.dart 28:5  main.<fn>
[FAIL] S092 host print pins DocType across asynchronous authorization | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/c/stage092_host_print_context_source_test.dart
```

## test/final16/c/stage092_local_print_authorization_test.dart

```text
[ERROR] INVALID_PRINT_FORMAT: Invalid print format identity, labels, or page settings.
package:ventio_core/src/print_format_metadata.dart 181:7                                 new PrintFormatDefinition.fromJson
package:ventio_native_client/src/application_manager/local_extension_store.dart 5968:44  LocalExtensionStore.savePrintFormatDefinition.<fn>
[FAIL] LOCAL_ONLY route enables print without Host credentials | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/c/stage092_local_print_authorization_test.dart
[ERROR] INVALID_PRINT_FORMAT: Invalid print format identity, labels, or page settings.
package:ventio_core/src/print_format_metadata.dart 181:7                                 new PrintFormatDefinition.fromJson
package:ventio_native_client/src/application_manager/local_extension_store.dart 5968:44  LocalExtensionStore.savePrintFormatDefinition.<fn>
[FAIL] session drift before print prevents handing off PDF bytes | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/c/stage092_local_print_authorization_test.dart
[ERROR] INVALID_PRINT_FORMAT: Invalid print format identity, labels, or page settings.
package:ventio_core/src/print_format_metadata.dart 181:7                                 new PrintFormatDefinition.fromJson
package:ventio_native_client/src/application_manager/local_extension_store.dart 5968:44  LocalExtensionStore.savePrintFormatDefinition.<fn>
[FAIL] record revision drift before print prevents handing off PDF bytes | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/c/stage092_local_print_authorization_test.dart
[ERROR] INVALID_PRINT_FORMAT: Invalid print format identity, labels, or page settings.
package:ventio_core/src/print_format_metadata.dart 181:7                                 new PrintFormatDefinition.fromJson
package:ventio_native_client/src/application_manager/local_extension_store.dart 5968:44  LocalExtensionStore.savePrintFormatDefinition.<fn>
[FAIL] scope mismatch prevents printing a record from another scope | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/c/stage092_local_print_authorization_test.dart
```

## test/platform/local_csv_export_service_test.dart

```text
[ERROR] MissingPluginException(No implementation found for method moveFileNoReplace on channel ventio/stage089_no_replace_publisher)
package:flutter/src/services/platform_channel.dart 364:7  MethodChannel._invokeMethod
[FAIL] S069 local CSV export S069-CSV-ROUNDTRIP quotes Unicode, quotes, and embedded newlines | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/local_csv_export_service_test.dart
[ERROR] MissingPluginException(No implementation found for method moveFileNoReplace on channel ventio/stage089_no_replace_publisher)
package:flutter/src/services/platform_channel.dart 364:7  MethodChannel._invokeMethod
[FAIL] S069 local CSV export S069-CSV-FORMULA neutralizes leading spreadsheet operators | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/local_csv_export_service_test.dart
[ERROR] MissingPluginException(No implementation found for method moveFileNoReplace on channel ventio/stage089_no_replace_publisher)
package:flutter/src/services/platform_channel.dart 364:7  MethodChannel._invokeMethod
[FAIL] S069 local CSV export S069-CSV-PAGING preserves filter and multi-column sort across pages | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/local_csv_export_service_test.dart
```

## test/platform/stage074_local_application_service_mapping_test.dart

```text
[ERROR] Expected: 'DATA_MAPPING_STALE_SOURCE'
Actual: 'LOCAL_RUNTIME_OPERATION_FAILED'
Which: is different.
Expected: DATA_MAPPI ...
Actual: LOCAL_RUNT ...
package:flutter_test/src/widget_tester.dart 473:18                        expect
test\platform\stage074_local_application_service_mapping_test.dart 343:5  main.<fn>
[FAIL] S074-NATIVE23 mapping failures retain the safe diagnostic operation path | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/stage074_local_application_service_mapping_test.dart
```

## test/platform/stage089_report_csv_export_service_test.dart

```text
[ERROR] Expected: '﻿"Invoice","Total"\r\n'
Actual: '"Invoice","Total"\r\n'
Which: is different.
Expected: ﻿"Invoice" ...
Actual: "Invoice", ...
package:flutter_test/src/widget_tester.dart 473:18               expect
test\platform\stage089_report_csv_export_service_test.dart 71:7  main.<fn>.<fn>
[FAIL] S089 local report CSV serialization S089-CSV-DETAIL preserves authorized projected field order | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/stage089_report_csv_export_service_test.dart
[ERROR] Expected: '﻿"Region","Revenue","Order count"\r\n'
Actual: '"Region","Revenue","Order count"\r\n'
Which: is different.
Expected: ﻿"Region", ...
Actual: "Region"," ...
package:flutter_test/src/widget_tester.dart 473:18                expect
test\platform\stage089_report_csv_export_service_test.dart 107:7  main.<fn>.<fn>
[FAIL] S089 local report CSV serialization S089-CSV-GROUPS preserves report group and aggregate order | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/stage089_report_csv_export_service_test.dart
[ERROR] Expected: '﻿"Records","Total"\r\n'
Actual: '"Records","Total"\r\n'
```

## test/platform/stage092_report_pdf_export_test.dart

```text
[ERROR] Bad state: pdftotext failed with exit code 99: pdftotext version 4.06 [www.xpdfreader.com]
test\platform\stage092_report_pdf_export_test.dart 293:5  _extractPdfPagesWithPoppler
[FAIL] parsed multi-page output repeats headers and excludes unselected fields | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/stage092_report_pdf_export_test.dart
[ERROR] Bad state: pdftotext failed with exit code 99: pdftotext version 4.06 [www.xpdfreader.com]
test\platform\stage092_report_pdf_export_test.dart 293:5  _extractPdfPagesWithPoppler
[FAIL] parsed PDF text preserves authorized Unicode values when fonts exist | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/stage092_report_pdf_export_test.dart
```

## test/records/stage074_local_data_mapping_record_integration_test.dart

```text
[ERROR] INVALID_DOCTYPE: A qualified reference must target a different module.
package:ventio_core/src/metadata.dart 2294:7                                           new DocTypeDefinition.fromJson
package:ventio_native_client/src/schema/local_schema_operations_repository.dart 93:42  LocalSchemaOperationsRepository.saveDocType
[FAIL] S074-NATIVE10 reference selection commits reference and copied values as one update | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_record_integration_test.dart
[ERROR] INVALID_DOCTYPE: A qualified reference must target a different module.
package:ventio_core/src/metadata.dart 2294:7                                           new DocTypeDefinition.fromJson
package:ventio_native_client/src/schema/local_schema_operations_repository.dart 93:42  LocalSchemaOperationsRepository.saveDocType
[FAIL] S074-NATIVE11 manual refresh copies current source values without changing the reference | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_record_integration_test.dart
[ERROR] INVALID_DOCTYPE: A qualified reference must target a different module.
package:ventio_core/src/metadata.dart 2294:7                                           new DocTypeDefinition.fromJson
package:ventio_native_client/src/schema/local_schema_operations_repository.dart 93:42  LocalSchemaOperationsRepository.saveDocType
[FAIL] S074-NATIVE12 stale target revision leaves all target fields unchanged | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_record_integration_test.dart
[ERROR] INVALID_DOCTYPE: A qualified reference must target a different module.
package:ventio_core/src/metadata.dart 2294:7                                           new DocTypeDefinition.fromJson
package:ventio_native_client/src/schema/local_schema_operations_repository.dart 93:42  LocalSchemaOperationsRepository.saveDocType
[FAIL] S074-NATIVE13 a mismatched selected reference is rejected before mutation | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_record_integration_test.dart
[ERROR] INVALID_DOCTYPE: A qualified reference must target a different module.
package:ventio_core/src/metadata.dart 2294:7                                           new DocTypeDefinition.fromJson
```

## test/records/stage074_local_data_mapping_reference_binding_repository_test.dart

```text
[ERROR] Expected: throws <Instance of 'LocalDataMappingBindingException'> with `code`: 'DATA_MAPPING_INACTIVE'
Actual: <Instance of 'Future<DataMappingDefinition>'>
Which: threw LocalDataMappingBindingException:<LocalDataMappingBindingException(DATA_MAPPING_UNAUTHORIZED)>
stack package:ventio_native_client/src/records/local_data_mapping_reference_binding_repository.dart 933:7  LocalDataMappingReferenceBindingRepository._sessionWithin
package:flutter_test/src/widget_tester.dart 507:8                                                    expectLater
test\records\stage074_local_data_mapping_reference_binding_repository_test.dart 331:13               main.<fn>
test\records\stage074_local_data_mapping_reference_binding_repository_test.dart 329:23               main.<fn>
Expected: ... A_MAPPING_INACTIVE
Actual: ... A_MAPPING_UNAUTHORIZ ...
package:flutter_test/src/widget_tester.dart 507:8                                       expectLater
test\records\stage074_local_data_mapping_reference_binding_repository_test.dart 331:13  main.<fn>
test\records\stage074_local_data_mapping_reference_binding_repository_test.dart 329:23  main.<fn>
[FAIL] S074-NATIVE16 draft definitions remain inactive until explicit validated activation | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_reference_binding_repository_test.dart
[ERROR] LocalDataMappingBindingException(DATA_MAPPING_UNAUTHORIZED)
package:ventio_native_client/src/records/local_data_mapping_reference_binding_repository.dart 933:7  LocalDataMappingReferenceBindingRepository._sessionWithin
[FAIL] S074-NATIVE17 only successful selection binds and a new selection replaces the exact target binding | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage074_local_data_mapping_reference_binding_repository_test.dart
[ERROR] LocalDataMappingBindingException(DATA_MAPPING_UNAUTHORIZED)
package:ventio_native_client/src/records/local_data_mapping_reference_binding_repository.dart 933:7  LocalDataMappingReferenceBindingRepository._sessionWithin
```

## test/records/stage082_local_multiple_currency_service_test.dart

```text
[ERROR] Expected: throws <Instance of 'ContractError'> with `code`: 'INVALID_CURRENCY'
Actual: <Instance of 'Future<CurrencyConversionResult>'>
Which: emitted <Instance of 'CurrencyConversionResult'>
package:flutter_test/src/widget_tester.dart 507:8                       expectLater
test\records\stage082_local_multiple_currency_service_test.dart 178:11  main.<fn>
test\records\stage082_local_multiple_currency_service_test.dart 144:22  main.<fn>
[FAIL] S082-SVC03 rejects a forged inconsistent conversion before posting | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage082_local_multiple_currency_service_test.dart
[ERROR] SqfliteFfiException(sqlite_error: 1555, , SqliteException(1555): while executing statement, UNIQUE constraint failed: local_currencies.code, constraint failed (code 1555)
package:sqflite_common_ffi/src/method_call.dart 126:9  responseToResultOrThrow
package:sqflite_common_ffi/src/isolate_io.dart 84:12   SqfliteIsolate.handle
[FAIL] S082-SVC04 resolves effective rates by UTC instant at subsecond boundaries | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage082_local_multiple_currency_service_test.dart
```

## test/records/stage085_custom_report_runtime_test.dart

```text
[ERROR] INVALID_EXTENSION_BUNDLE: Extension metadata must be a finite JSON object tree.
package:ventio_core/src/extension_bundle.dart 915:9           _validateJsonTree
package:ventio_core/src/extension_bundle.dart 55:5            new ExtensionBundle.fromJson
test\records\stage085_custom_report_runtime_test.dart 338:23  main.<fn>
[FAIL] S085-RUNTIME-02 resolves declared cross-application joins | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage085_custom_report_runtime_test.dart
```

## test/application_manager/extension_store_test.dart

```text
[ERROR] LOCAL_PERMISSION_DENIED: The current identity cannot publish a restricted print field.
package:ventio_native_client/src/application_manager/local_extension_store.dart 5990:13  LocalExtensionStore.savePrintFormatDefinition.<fn>
[FAIL] Saved print formats persist and export with English package labels | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_manager/extension_store_test.dart
```

## test/application_manager/stage093_scheduled_report_effect_test.dart

```text
[ERROR] Expected: [LocalJobRunResult:LocalJobRunResult.completed]
Actual: [LocalJobRunResult:LocalJobRunResult.retryScheduled]
Which: at location [0] is LocalJobRunResult:<LocalJobRunResult.retryScheduled> instead of LocalJobRunResult:<LocalJobRunResult.completed>
package:flutter_test/src/widget_tester.dart 473:18                         expect
test\application_manager\stage093_scheduled_report_effect_test.dart 277:7  main.<fn>
[FAIL] csv occurrence output recovers from the queue commit across restart | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_manager/stage093_scheduled_report_effect_test.dart
[ERROR] Expected: [LocalJobRunResult:LocalJobRunResult.completed]
Actual: [LocalJobRunResult:LocalJobRunResult.retryScheduled]
Which: at location [0] is LocalJobRunResult:<LocalJobRunResult.retryScheduled> instead of LocalJobRunResult:<LocalJobRunResult.completed>
package:flutter_test/src/widget_tester.dart 473:18                         expect
test\application_manager\stage093_scheduled_report_effect_test.dart 277:7  main.<fn>
[FAIL] pdf occurrence output recovers from the queue commit across restart | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_manager/stage093_scheduled_report_effect_test.dart
[ERROR] Expected: throws <Instance of 'LocalJobAuthorizationDenied'>
Actual: <Instance of 'Future<List<LocalJobRunResult>>'>
Which: threw ExtensionStoreException:<LOCAL_IDENTITY_REQUIRED: Local job execution requires an authenticated open workspace.>
stack package:ventio_native_client/src/application_manager/local_extension_store.dart 2607:7  LocalExtensionStore.runLocalJobsForeground
test\application_manager\stage093_scheduled_report_effect_test.dart 307:13              main.<fn>
package:flutter_test/src/widget_tester.dart 507:8                                       expectLater
```

## test/database/local_transaction_safety_test.dart

```text
[ERROR] Expected: true
Actual: <false>
package:flutter_test/src/widget_tester.dart 473:18      expect
test\database\local_transaction_safety_test.dart 438:7  main.<fn>
[FAIL] independent writers preserve definitions and reject stale record revisions | D:/a/Ventio/Ventio/packages/ventio_native_client/test/database/local_transaction_safety_test.dart
```

## test/database/wave2_workspace_store_test.dart

```text
[ERROR] Expected: '{"dependencyVersions":{},"docTypes":[{"fields":[{"label":"Name","labelKey":"extension.com_example_wave2.name","maxLength":120,"name":"name","required":true,"type":"text"},{"label":"Secret","labelKey":"extension.com_example_wave2.secret","maxLength":120,"name":"secret","readPermission":"extension.com_example_wave2.asset.secret_read","required":false,"type":"text","writePermission":"extension.com_example_wave2.asset.secret_write"}],"kind":"operational","label":"Asset","labelKey"
Actual: '{"dependencyVersions":{},"docTypes":[{"fields":[{"label":"Name","labelKey":"extension.com_example_wave2.name","maxLength":120,"name":"name","required":true,"type":"text"},{"label":"Secret","labelKey":"extension.com_example_wave2.secret","maxLength":120,"name":"secret","readPermission":"extension.com_example_wave2.asset.secret_read","required":false,"type":"text","writePermission":"extension.com_example_wave2.asset.secret_write"}],"kind":"operational","label":"Asset","labelKey":"extensio
Which: is different.
Expected: ... ve2.module":"Wave 2  ...
Actual: ... ve2.module.descripti ...
package:flutter_test/src/widget_tester.dart 473:18   expect
test\database\wave2_workspace_store_test.dart 525:9  main.<fn>
[FAIL] W2-S022 [C08,F05,B09] same-version catalog substitution is rejected and preserves installed identity | D:/a/Ventio/Ventio/packages/ventio_native_client/test/database/wave2_workspace_store_test.dart
```

## test/jobs/stage079_local_schedule_test.dart

```text
[ERROR] SCHEDULE_JOB_TYPE_DENIED
test\jobs\stage079_local_schedule_test.dart 45:7                           _Auth.authorizeScheduledExecutionWithin
package:ventio_native_client/src/jobs/stage079_local_schedule.dart 369:28  LocalScheduleService.create.<fn>
[FAIL] S079-SCHEDULE-12 workflow transition payload binds the durable occurrence id | D:/a/Ventio/Ventio/packages/ventio_native_client/test/jobs/stage079_local_schedule_test.dart
[ERROR] Instance of 'LocalJobAuthorizationDenied'
test\jobs\stage079_local_schedule_test.dart 20:19                  _Auth.requireQueuePermissionWithin
package:ventio_native_client/src/jobs/local_job_queue.dart 513:42  LocalJobQueue.list.<fn>
package:sqflite_common/src/database_mixin.dart 391:28              SqfliteDatabaseMixinExt._txnTransaction
[FAIL] S079-R02-SESSION01 stops a pass on revoked identity without advancing or pausing work | D:/a/Ventio/Ventio/packages/ventio_native_client/test/jobs/stage079_local_schedule_test.dart
```

## test/records/s101_query_global_search_benchmark_test.dart

```text
[ERROR] TimeoutException after 0:00:30.000000: Test timed out after 30 seconds. See https://pub.dev/packages/test#timeouts
[FAIL] S101-A profile authorized SQLite query and global search paths | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/s101_query_global_search_benchmark_test.dart
```

## test/records/stage095_record_comments_store_integration_test.dart

```text
[ERROR] Bad state: The comment is unavailable or the operation is denied.
package:ventio_native_client/src/records/local_record_comment_repository.dart 403:26  LocalRecordCommentRepository._requireSession
package:ventio_native_client/src/records/local_record_comment_repository.dart 191:27  LocalRecordCommentRepository.listComments
test\records\stage095_record_comments_store_integration_test.dart 130:28              main.<fn>
[FAIL] store wires authorized comments and preserves history on reopen | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage095_record_comments_store_integration_test.dart
[ERROR] Expected: an object with length of <1>
Actual: []
Which: has length of <0>
package:flutter_test/src/widget_tester.dart 473:18                       expect
test\records\stage095_record_comments_store_integration_test.dart 203:5  main.<fn>
[FAIL] S097 store-backed comment mentions deduplicate and disappear after deletion | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage095_record_comments_store_integration_test.dart
[ERROR] Expected: an object with length of <1>
Actual: []
Which: has length of <0>
package:flutter_test/src/widget_tester.dart 473:18                       expect
test\records\stage095_record_comments_store_integration_test.dart 491:5  main.<fn>
[FAIL] S097 comment mention re-add publishes only the new event alert | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage095_record_comments_store_integration_test.dart
```

## test/records/stage095_record_comments_test.dart

```text
[ERROR] Invalid argument(s): Comment text is empty or exceeds the size limit.
package:ventio_native_client/src/records/local_record_comment_repository.dart 501:7   LocalRecordCommentRepository._sanitizePlainText
package:ventio_native_client/src/records/local_record_comment_repository.dart 124:22  LocalRecordCommentRepository.addComment
test\records\stage095_record_comments_test.dart 367:18                                main.<fn>
[FAIL] validates UTF-8 byte limits for adds and edits | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage095_record_comments_test.dart
```

## test/records/stage096_internal_note_repository_test.dart

```text
[ERROR] Invalid argument(s): An explicit internal-note audience is required.
package:ventio_native_client/src/records/stage096_internal_note_repository.dart 507:7  Stage096InternalNoteRepository._validateScopeId
package:ventio_native_client/src/records/stage096_internal_note_repository.dart 134:5  Stage096InternalNoteRepository.addNote
test\records\stage096_internal_note_repository_test.dart 192:18                        main.<fn>
[FAIL] requires an explicit audience and denies unauthorized scope writes | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage096_internal_note_repository_test.dart
```

## test/records/stage096_internal_note_store_integration_test.dart

```text
[ERROR] Expected: throws <Instance of 'ExtensionStoreException'>
Actual: <Instance of 'Future<LocalInternalNote>'>
Which: threw StateError:<Bad state: The internal note is unavailable or the operation is denied.>
stack package:ventio_native_client/src/records/stage096_internal_note_repository.dart 146:9  Stage096InternalNoteRepository.addNote.<fn>
package:flutter_test/src/widget_tester.dart 507:8                                      expectLater
test\records\stage096_internal_note_store_integration_test.dart 439:11                 main.<fn>
test\records\stage096_internal_note_store_integration_test.dart 364:5                  main.<fn>
package:flutter_test/src/widget_tester.dart 507:8                       expectLater
test\records\stage096_internal_note_store_integration_test.dart 439:11  main.<fn>
test\records\stage096_internal_note_store_integration_test.dart 364:5   main.<fn>
[FAIL] S097 internal-note mentions recheck the private audience on inbox and read | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage096_internal_note_store_integration_test.dart
[ERROR] Expected: an object with length of <1>
Actual: []
Which: has length of <0>
package:flutter_test/src/widget_tester.dart 473:18                     expect
test\records\stage096_internal_note_store_integration_test.dart 730:5  main.<fn>
[FAIL] S097 removed internal-note mention loses stale notification access | D:/a/Ventio/Ventio/packages/ventio_native_client/test/records/stage096_internal_note_store_integration_test.dart
[ERROR] Bad state: No element
```

## test/tasks/stage080_local_task_repository_test.dart

```text
[ERROR] PathAccessException: Deletion failed, path = 'C:\Users\runneradmin\AppData\Local\Temp\ventio-stage001-20261208T221306945Z\ventio_stage080_588c4135' (OS Error: The process cannot access the file because it is being used by another process, errno = 32)
test\tasks\stage080_local_task_repository_test.dart 58:39  main.<fn>.<fn>
[FAIL] tasks and lifecycle history survive reopening the local database | D:/a/Ventio/Ventio/packages/ventio_native_client/test/tasks/stage080_local_task_repository_test.dart
```
