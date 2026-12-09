# Team B — historical failure excerpts

Source: VITO baseline 48173128230, before later repairs. These are selected raw reporter/stack lines, not fresh results; consult assigned test and source. Full job links are in R2 mission. No access to other team needed.

## test/application_builder/extension_studio_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] Extension Studio builds and exports a declarative print format | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/extension_studio_test.dart
#0      LocalStoreTransactionCoordinator.ensureOpen (package:ventio_native_client/src/local_data/local_store_transaction.dart:59:18)
#1      LocalIdentityRepository.authenticatedLocalSession (package:ventio_native_client/src/identity/local_identity_repository.dart:2006:19)
#2      LocalExtensionStore.authenticatedLocalSession (package:ventio_native_client/src/application_manager/local_extension_store.dart:1929:17)
#3      _DynamicRecordDetailsPageState._refreshHistoryOwnerAdmission (package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart:1959:41)
[ERROR] Test failed. See exception logs above.
[FAIL] Generated typed form preserves optional boolean states and explicit null defaults | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/extension_studio_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] Dynamic records read from Host and stay branch scoped | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/extension_studio_test.dart
#0      LocalExtensionStore.savePrintFormatDefinition.<anonymous closure> (package:ventio_native_client/src/application_manager/local_extension_store.dart:5990:13)
#4      LocalStoreTransactionCoordinator.runRetryingWrite.<anonymous closure> (package:ventio_native_client/src/local_data/local_store_transaction.dart:79:18)
#5      LocalStoreTransactionCoordinator.withDatabaseWriteQueue (package:ventio_native_client/src/local_data/local_store_transaction.dart:48:14)
#6      LocalExtensionStore.savePrintFormatDefinition (package:ventio_native_client/src/application_manager/local_extension_store.dart:5959:5)
[ERROR] Test failed. See exception logs above.
[FAIL] Printing refreshes an accepted record from its exact Host scope | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/extension_studio_test.dart
```

## test/application_builder/stage057_drag_drop_builder_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-FIELD-DRAG01 moves a field between valid form sections | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-FIELD-KEYBOARD01 keeps keyboard field ordering available | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-CANCEL01 restores the original tree before save | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-INVALID01 rejects dropping a container into its descendant | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-UNDO01 restores the prior layout order | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S057 layout builder S057-REOPEN01 preserves deterministic layout metadata equality | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage057_drag_drop_builder_test.dart
```

## test/application_builder/stage058_custom_interface_builder_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S058-BUILDER01 configures reusable sections metrics and table columns | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage058_custom_interface_builder_test.dart
```

## test/application_builder/stage071_business_rule_run_page_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-RUNUI01 builds a cross-record validation from current fields | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-RUNUI02 applies a typed setField rule and shows changed outcome | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-RUNUI03 stale UI revisions surface the apply-time conflict | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-RUNUI04 selected readable rows show denied update without mutation | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart
```

## test/application_builder/stage072_condition_action_graph_editor_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] S072-AUTHOR01 composes a nested typed condition with a routed action | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S072-AUTHOR02 authors an explicit permitted create-record target | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S072-AUTHOR03 invalid typed clause is not persisted as a draft | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] Expected: throws <Instance of 'FileSystemException'>
Actual: <Instance of 'Future<void>'>
Which: emitted <null>
package:flutter_test/src/widget_tester.dart 507:8                                 expectLater
test\application_builder\stage072_condition_action_graph_editor_test.dart 449:13  main.<fn>
test\application_builder\stage072_condition_action_graph_editor_test.dart 415:20  main.<fn>
[FAIL] S072-DRAFT03 rejects symlinked parents and restores a draft after failed replacement | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S072-ACTIVATEUI01 activates only an explicitly saved graph revision in the current scope | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S072-EVENTCONFIGUI01 configures only catalogued afterCommit bindings for the approved graph revision | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage072_condition_action_graph_editor_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
```

## test/application_builder/stage074_data_mapping_editor_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] S074-EDITOR01 selects only authorized scalar fields and saves a snapshot draft without activation | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S074-EDITOR02 live mappings require an explicit manual or source-change refresh policy | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S074-EDITOR03 save rechecks the current readable and writable field catalog | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Expected: throws <Instance of 'FileSystemException'>
Actual: <Instance of 'Future<void>'>
Which: emitted <null>
package:flutter_test/src/widget_tester.dart 507:8                       expectLater
test\application_builder\stage074_data_mapping_editor_test.dart 376:13  main.<fn>
test\application_builder\stage074_data_mapping_editor_test.dart 355:25  main.<fn>
[FAIL] S074-EDITOR05 failed draft replacement recovers the last good mapping | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S074-EDITOR06 saving an explicit draft never activates it | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S074-EDITOR07 an explicit activate tap validates the current draft and passes the exact tenant scope | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage074_data_mapping_editor_test.dart
[ERROR] Test failed. See exception logs above.
```

## test/application_builder/stage075_lifecycle_recovery_action_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S075-APP01 active installed app exposes bounded pending action processing | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage075_lifecycle_recovery_action_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S075-APP02 unavailable identity shows only bounded recovery guidance | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage075_lifecycle_recovery_action_test.dart
```

## test/application_builder/stage084_report_builder_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] S084 report definition builder date and datetime periods use declared readable fields | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage084_report_builder_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S084 report definition builder datetime periods retain explicit offsets in report metadata | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage084_report_builder_test.dart
Expected: 'sum_1'
Actual: <null>
Which: not an <Instance of 'String'>
[ERROR] Test failed. See exception logs above.
[FAIL] S084 report definition builder summary retains bounded metadata-backed aggregates | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage084_report_builder_test.dart
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "A summary can contain at most 8
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S084 report definition builder summary bounds output to count plus seven sum aggregates | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage084_report_builder_test.dart
[ERROR] INVALID_CONTRACT: required must be boolean
package:ventio_core/src/contracts.dart 58:5                        requireBool
package:ventio_core/src/metadata.dart 376:17                       new FieldDefinition.fromJson
package:ventio_core/src/metadata.dart 2267:41                      new DocTypeDefinition.fromJson.<fn>
```

## test/workflows/stage076_workflow_builder_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] builder publishes a versioned graph with pinned condition and action graphs | D:/a/Ventio/Ventio/packages/ventio_native_client/test/workflows/stage076_workflow_builder_test.dart
```

## test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart

```text
#0      new FieldDefinition.fromJson (package:ventio_core/src/metadata.dart:319:7)
#1      new DocTypeDefinition.fromJson.<anonymous closure> (package:ventio_core/src/metadata.dart:2267:41)
#8      new DocTypeDefinition.fromJson (package:ventio_core/src/metadata.dart:2268:10)
[ERROR] Test failed. See exception logs above.
[FAIL] S074-FORM01 applies one active mapping only after explicit selection | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart
#0      new FieldDefinition.fromJson (package:ventio_core/src/metadata.dart:319:7)
#1      new DocTypeDefinition.fromJson.<anonymous closure> (package:ventio_core/src/metadata.dart:2267:41)
#8      new DocTypeDefinition.fromJson (package:ventio_core/src/metadata.dart:2268:10)
[ERROR] Test failed. See exception logs above.
[FAIL] S074-FORM02 preview forms never expose mapping actions | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart
#0      new FieldDefinition.fromJson (package:ventio_core/src/metadata.dart:319:7)
#1      new DocTypeDefinition.fromJson.<anonymous closure> (package:ventio_core/src/metadata.dart:2267:41)
#8      new DocTypeDefinition.fromJson (package:ventio_core/src/metadata.dart:2268:10)
[ERROR] Test failed. See exception logs above.
[FAIL] S074-FORM03 unrelated unsaved edits disable a mapping action | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart
#0      new FieldDefinition.fromJson (package:ventio_core/src/metadata.dart:319:7)
#1      new DocTypeDefinition.fromJson.<anonymous closure> (package:ventio_core/src/metadata.dart:2267:41)
#8      new DocTypeDefinition.fromJson (package:ventio_core/src/metadata.dart:2268:10)
```

## test/application_runtime/stage058_custom_interface_renderer_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S058-RUNTIME01 contrasting native pages render configured component allowlist | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S058-RUNTIME02 projected tables and metrics hide unauthorized values | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S058-RUNTIME03 row layouts stack below the responsive breakpoint | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S058-RUNTIME04 bounded results show an explicit overflow notice | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart
```

## test/application_runtime/stage060_global_search_page_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S060-REOPEN01 reopened search rebuilds results and rechecks current permissions | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage060_global_search_page_test.dart
```

## test/application_runtime/stage063_kanban_view_test.dart

```text
#0      LocalSchemaRepository.requireOperation (package:ventio_native_client/src/schema/local_schema_repository.dart:357:7)
#1      LocalRecordRepository.createRecord.<anonymous closure>.<anonymous closure> (package:ventio_native_client/src/records/local_record_repository.dart:5237:17)
#5      LocalStoreTransactionCoordinator.runRetryingWrite.<anonymous closure> (package:ventio_native_client/src/local_data/local_store_transaction.dart:79:18)
#6      LocalStoreTransactionCoordinator.withDatabaseWriteQueue (package:ventio_native_client/src/local_data/local_store_transaction.dart:48:14)
#7      LocalRecordRepository._captureAuthorizationDenial (package:ventio_native_client/src/records/local_record_repository.dart:1592:14)
#8      LocalApplicationService._observe (package:ventio_native_client/src/platform/applications/local_application_service.dart:94:14)
[ERROR] Test failed. See exception logs above.
[FAIL] S063 Kanban view S063-KANBAN-BOARD01 renders metadata enum columns and projected cards | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart
#0      LocalSchemaRepository.requireOperation (package:ventio_native_client/src/schema/local_schema_repository.dart:357:7)
#1      LocalRecordRepository.createRecord.<anonymous closure>.<anonymous closure> (package:ventio_native_client/src/records/local_record_repository.dart:5237:17)
#5      LocalStoreTransactionCoordinator.runRetryingWrite.<anonymous closure> (package:ventio_native_client/src/local_data/local_store_transaction.dart:79:18)
#6      LocalStoreTransactionCoordinator.withDatabaseWriteQueue (package:ventio_native_client/src/local_data/local_store_transaction.dart:48:14)
#7      LocalRecordRepository._captureAuthorizationDenial (package:ventio_native_client/src/records/local_record_repository.dart:1592:14)
#8      LocalApplicationService._observe (package:ventio_native_client/src/platform/applications/local_application_service.dart:94:14)
[ERROR] Test failed. See exception logs above.
[FAIL] S063 Kanban view S063-KANBAN-MOVE01 persists an allowed drag through local service | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart
#0      LocalSchemaRepository.requireOperation (package:ventio_native_client/src/schema/local_schema_repository.dart:357:7)
#1      LocalRecordRepository.createRecord.<anonymous closure>.<anonymous closure> (package:ventio_native_client/src/records/local_record_repository.dart:5237:17)
```

## test/application_runtime/stage065_gantt_view_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S065 Gantt view timeline fixtures render overlapping authorized task bars and dependencies | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S065 Gantt view role denial hides task names and dependency details | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S065 Gantt view layout remains bounded at narrow and wide window sizes | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S065 Gantt view authorized edit persists through the validated record form | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage065_gantt_view_test.dart
```

## test/application_runtime/stage079_schedule_controls_test.dart

```text
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 2 widgets with text "report.generate": [
Which: is too many
[ERROR] Test failed. See exception logs above.
[FAIL] renders payload-free visible schedules and invokes controls | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage079_schedule_controls_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] validates and sends a bounded recurring draft | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage079_schedule_controls_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] shows validation and safe action errors without exception detail | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage079_schedule_controls_test.dart
```

## test/application_runtime/stage086_report_chart_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] S086 chart projection renders responsively and exposes empty state text | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage086_report_chart_test.dart
```

## test/application_runtime/stage087_report_kpi_test.dart

```text
[ERROR] Expected: <75>
Actual: <250.0>
package:flutter_test/src/widget_tester.dart 473:18            expect
test\application_runtime\stage087_report_kpi_test.dart 635:7  main.<fn>.<fn>
[FAIL] Stage087MetricValue calculates percentages and exposes a zero denominator | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage087_report_kpi_test.dart
[ERROR] Expected: Stage087MetricStatus:<Stage087MetricStatus.ready>
Actual: Stage087MetricStatus:<Stage087MetricStatus.invalidData>
package:flutter_test/src/widget_tester.dart 473:18            expect
test\application_runtime\stage087_report_kpi_test.dart 836:7  main.<fn>.<fn>
[FAIL] Stage087MetricValue binds period filters and requires matching shared filters | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage087_report_kpi_test.dart
```

## test/application_runtime/stage093_report_schedule_policy_test.dart

```text
[ERROR] FormatException: Invalid scheduled report request.
package:ventio_native_client/src/application_runtime/stage093_report_schedule_policy.dart 35:7  new Stage093ReportScheduleRequest
test\application_runtime\stage093_report_schedule_policy_test.dart 10:23                        main.<fn>.<fn>
[FAIL] Stage093ReportScheduleRequest round trips only bounded report and destination data | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage093_report_schedule_policy_test.dart
[ERROR] FormatException: Invalid scheduled report request.
package:ventio_native_client/src/application_runtime/stage093_report_schedule_policy.dart 35:7  new Stage093ReportScheduleRequest
test\application_runtime\stage093_report_schedule_policy_test.dart 41:21                        main.<fn>.<fn>
[FAIL] Stage093ReportScheduleRequest rejects unknown fields, raw paths and structured filter values | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage093_report_schedule_policy_test.dart
```

## test/application_runtime/stage095_record_comments_panel_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] renders hostile markup literally after create and edit | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
Expected: exactly one matching candidate
Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'comments-body-limit-error'>]: []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] panel enforces the UTF-8 byte limit before dispatch | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] panel enforces the UTF-8 byte limit before edit dispatch | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] panel shows a generic error when comments are inaccessible | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "Comment could not be edited.": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] edit denial shows generic feedback and keeps plain text | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] delete denial shows generic feedback and keeps plain text | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage095_record_comments_panel_test.dart
```

## test/application_runtime/stage097_mention_edit_panels_test.dart

```text
[ERROR] Test failed. See exception logs above.
[FAIL] comment edit seeds recipients, permits changes and drops stale IDs | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage097_mention_edit_panels_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] internal note edit seeds and sends stable mention IDs | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage097_mention_edit_panels_test.dart
```

## test/application_builder/stage071_business_rule_route_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-ROUTE01 active installed extension opens the scoped manual rule page | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-ROUTE02 installed but disabled and preview-only applications have no run entry | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-ROUTE03 extension read denial blocks a stale runner entry | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S071-ROUTE04 installed bundle version mismatch blocks runner navigation | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart
```

## test/application_builder/stage083_report_detail_preview_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S083-PAGE01 sends only declared filter values and renders projected detail rows | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage083_report_detail_preview_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S083-PAGE02 renders projected summary groups | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage083_report_detail_preview_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S083-PAGE03 rejects a result whose declared detail field is hidden | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage083_report_detail_preview_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S083-PAGE04 rejects inexact decimal filters and cancel skips the report | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage083_report_detail_preview_test.dart
```

## test/application_runtime/stage066_tree_view_test.dart

```text
[ERROR] Expected: contains 'onPressed: () => _toggle(record)'
Actual: 'import \'package:flutter/material.dart\';\n'
'import \'package:ventio_core/ventio_core.dart\';\n'
Which: does not contain 'onPressed: () => _toggle(record)'
package:flutter_test/src/widget_tester.dart 473:18           expect
test\application_runtime\stage066_tree_view_test.dart 153:5  main.<fn>
[FAIL] S066-TREE-IDENTITY-002 loads children only after expansion | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart
Expected: exactly one matching candidate
Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'tree-move-parent-other'>]: []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S066-BEHAVIOR-002 persists an authorized move and rejects a cycle | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_runtime/stage066_tree_view_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
```

## test/application_builder/stage090_print_layout_editor_test.dart

```text
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "customer": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S090-EDITOR01 hides fields outside current read policy | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage090_print_layout_editor_test.dart
Expected: <1>
Actual: <null>
[ERROR] Test failed. See exception logs above.
[FAIL] S090-EDITOR02 saves bounded versioned text and page settings | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage090_print_layout_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] S090-EDITOR06 limits child table preview to readable columns | D:/a/Ventio/Ventio/packages/ventio_native_client/test/application_builder/stage090_print_layout_editor_test.dart
```

## test/final16/b/stage088_dashboard_composition_test.dart

```text
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "Dashboard data could not be refreshed.": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] hides previous authorized values during refresh and on error | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_composition_test.dart
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 2 widgets with text "Usage": [
Which: is too many
[ERROR] Test failed. See exception logs above.
[FAIL] composes a chart and returns bounded filter values to S084 | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_composition_test.dart
```

## test/final16/b/stage088_dashboard_editor_test.dart

```text
[ERROR] INVALID_EXTENSION_BUNDLE: Extension metadata must be a finite JSON object tree.
package:ventio_core/src/extension_bundle.dart 915:9       _validateJsonTree
package:ventio_core/src/extension_bundle.dart 55:5        new ExtensionBundle.fromJson
test\final16\b\stage088_dashboard_editor_test.dart 37:80  main.<fn>
[FAIL] S088-LEAD01 KPI identity survives report reorder; grouped and ordinal references fail closed | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] authors and persists a typed default filter binding | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] composes bounded report and KPI cards and saves layout | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_editor_test.dart
[ERROR] Test failed. See exception logs above.
[FAIL] does not retain or save a card removed by current access | D:/a/Ventio/Ventio/packages/ventio_native_client/test/final16/b/stage088_dashboard_editor_test.dart
```

## test/final16/c/stage092_print_renderer_bounds_test.dart

```text
[ERROR] Expected: throws <Instance of 'FormatException'>
Actual: <Closure: () => Future<List<int>>>
Which: threw PdfException:<PdfException: Widget won't fit into the page as its height (14676.575999999783) exceed a page height (769.8897637795275). You probably need a SpanningWidget or use a single page layout>
stack package:pdf/src/widgets/multi_page.dart 386:11                                          MultiPage.generate
package:pdf/src/widgets/document.dart 120:10                                            Document.addPage
package:ventio_native_client/src/application_runtime/print_format_renderer.dart 181:12  buildPrintFormatPdf
test\final16\c\stage092_print_renderer_bounds_test.dart 159:13                          main.<fn>.<fn>
package:flutter_test/src/widget_tester.dart 473:18                                      expect
test\final16\c\stage092_print_renderer_bounds_test.dart 158:5                           main.<fn>
package:flutter_test/src/widget_tester.dart 473:18                                      expect
test\final16\c\stage092_print_renderer_bounds_test.dart 158:5                           main.<fn>
package:flutter_test/src/widget_tester.dart 473:18             expect
test\final16\c\stage092_print_renderer_bounds_test.dart 158:5  main.<fn>
[ERROR] Expected: throws <Instance of 'FormatException'>
Actual: <Closure: () => Future<List<int>>>
Which: returned a Future that emitted [
package:flutter_test/src/widget_tester.dart 473:18             expect
test\final16\c\stage092_print_renderer_bounds_test.dart 168:5  main.<fn>
```

## test/platform/appearance/stage061_appearance_theme_test.dart

```text
[ERROR] 'package:flutter/src/painting/text_style.dart': Failed assertion: line 996 pos 12: 'fontSize != null || (fontSizeFactor == 1.0 && fontSizeDelta == 0.0)': is not true.
package:flutter/src/painting/text_style.dart 996:12                            TextStyle.apply
package:flutter/src/material/text_theme.dart 412:35                            TextTheme.apply
package:ventio_native_client/src/platform/appearance/ventio_theme.dart 146:34  VentioTheme._build
package:ventio_native_client/src/platform/appearance/ventio_theme.dart 35:12   VentioTheme.fromPreferences
test\platform\appearance\stage061_appearance_theme_test.dart 33:33             main.<fn>
[FAIL] S061-THEME02 typography density and component tokens remain bounded | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart
Expected: not Color:<Color(alpha: 1.0000, red: 0.1451, green: 0.3882, blue: 0.9216, colorSpace:
Actual: Color:<Color(alpha: 1.0000, red: 0.1451, green: 0.3882, blue: 0.9216, colorSpace:
[ERROR] Test failed. See exception logs above.
[FAIL] S061-THEME03 applying a token updates theme without resetting page state | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart
Expected: a value greater than or equal to <48>
Actual: <40.0>
Which: is not a value greater than or equal to <48>
[ERROR] Test failed. See exception logs above.
[FAIL] S061-THEME04 bounded text and density tokens fit narrow and wide layouts | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart
```

## test/platform/appearance/stage062_theme_mode_test.dart

```text
Expected: exactly one matching candidate
Actual: _TextWidgetFinder:<Found 0 widgets with text "Brightness.dark": []>
Which: means none were found but one was expected
[ERROR] Test failed. See exception logs above.
[FAIL] S062-UI01 live theme selector preserves an unsaved page while switching | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/appearance/stage062_theme_mode_test.dart
```

## test/platform/workspaces/stage059_workspace_builder_test.dart

```text
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S059-WORKSPACE02 preferences stay separate for two users and survive reopen | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/workspaces/stage059_workspace_builder_test.dart
[ERROR] TimeoutException after 0:01:00.000000: Test timed out after 1 minutes.
[FAIL] S059-VIEW01 applies saved search state to the current authorized page | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/workspaces/stage059_workspace_builder_test.dart
[ERROR] INVALID_DOCTYPE: Unknown generated page icon
package:ventio_core/src/metadata.dart 2676:7                                           new DocTypeDefinition.fromJson
package:ventio_native_client/src/schema/local_schema_operations_repository.dart 93:42  LocalSchemaOperationsRepository.saveDocType
[FAIL] S059-WORKSPACE03 rejects forbidden routes and hides a missing app | D:/a/Ventio/Ventio/packages/ventio_native_client/test/platform/workspaces/stage059_workspace_builder_test.dart
```
