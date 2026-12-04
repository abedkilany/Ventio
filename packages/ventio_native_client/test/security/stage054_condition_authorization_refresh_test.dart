import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S054 source assertions. All cases remain NOT_RUN under D-005.
const _module = 'com.example.s054_condition_refresh';
const _ownerPassword = 'S054-Condition-Owner-Password-2026!';
const _memberPassword = 'S054-Condition-Member-Password-2026!';
const _conditionValue = 'S054-CONDITION-DEPENDENT-SENTINEL-41C8';
const _scope = RecordScope(
  organizationId: 's054-condition-org',
  companyId: 's054-condition-company',
  branchId: 's054-condition-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s054_condition_refresh.case.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s054_condition_refresh.case.read',
    'create': 'extension.com_example_s054_condition_refresh.case.create',
    'update': 'extension.com_example_s054_condition_refresh.case.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s054_condition_refresh.case.title',
    },
    {
      'name': 'status',
      'type': 'text',
      'required': false,
      'maxLength': 40,
      'label': 'Status',
      'labelKey': 'extension.com_example_s054_condition_refresh.case.status',
    },
    {
      'name': 'details',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Details',
      'labelKey': 'extension.com_example_s054_condition_refresh.case.details',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'status', 'details'],
    'detailFields': ['title', 'status', 'details'],
    'formFieldConditions': [
      {
        'field': 'details',
        'visibleWhen': {
          'version': 1,
          'op': 'eq',
          'field': 'status',
          'value': 'approved',
        },
      },
    ],
  },
};

Map<String, dynamic> _docTypeWithCondition({
  required String property,
  required String op,
  required bool targetRequired,
}) {
  final json = _docType();
  final fields = json['fields'] as List;
  (fields.singleWhere((field) => (field as Map)['name'] == 'details')
          as Map<String, dynamic>)['required'] =
      targetRequired;
  (json['ui'] as Map<String, dynamic>)['formFieldConditions'] = [
    {
      'field': 'details',
      property: {
        'version': 1,
        'op': op,
        'field': 'status',
        'value': 'approved',
      },
    },
  ];
  return json;
}

Map<String, dynamic> _docTypeWithCalculatedCondition(String op) {
  final json = _docType();
  (json['fields'] as List<Map<String, Object>>).addAll(<Map<String, Object>>[
    {
      'name': 'amount',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s054_condition_refresh.case.amount',
    },
    {
      'name': 'factor',
      'type': 'decimal',
      'required': true,
      'default': 2.0,
      'precision': 2,
      'label': 'Factor',
      'labelKey': 'extension.com_example_s054_condition_refresh.case.factor',
    },
    {
      'name': 'computedTotal',
      'type': 'decimal',
      'required': false,
      'readOnly': true,
      'precision': 2,
      'calculation': {
        'type': 'expression',
        'version': 1,
        'rounding': 'reject',
        'expression': {
          'op': 'multiply',
          'left': {'op': 'field', 'name': 'amount'},
          'right': {'op': 'field', 'name': 'factor'},
        },
      },
      'label': 'Computed total',
      'labelKey':
          'extension.com_example_s054_condition_refresh.case.computed_total',
    },
  ]);
  final ui = json['ui'] as Map<String, dynamic>;
  ui['formFields'] = <String>[
    'title',
    'status',
    'amount',
    'factor',
    'computedTotal',
    'details',
  ];
  ui['formFieldConditions'] = [
    {
      'field': 'details',
      'visibleWhen': {'version': 1, 'op': op, 'field': 'amount', 'value': 12.5},
    },
  ];
  return json;
}

class _S054RefreshGate extends LocalApplicationService {
  _S054RefreshGate(super.store);

  Completer<void>? _pending;
  bool entered = false;

  void hold() {
    expect(_pending, isNull);
    entered = false;
    _pending = Completer<void>();
  }

  void release() {
    final pending = _pending;
    _pending = null;
    pending?.complete();
  }

  @override
  Future<Set<String>> listReadableLocalFields({
    required String moduleId,
    required String docTypeName,
  }) async {
    final pending = _pending;
    if (pending != null) {
      entered = true;
      await pending.future;
    }
    return super.listReadableLocalFields(
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
  }
}

class _S054PendingReadGate extends _S054RefreshGate {
  _S054PendingReadGate(super.store);

  bool completed = false;

  @override
  Future<Set<String>> listReadableLocalFields({
    required String moduleId,
    required String docTypeName,
  }) async {
    try {
      return await super.listReadableLocalFields(
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
    } finally {
      // Mark only after the future's caller has had a microtask turn to
      // process the real policy result. D026 cancels the obsolete refresh
      // before it can issue any subsequent record read.
      scheduleMicrotask(() => scheduleMicrotask(() => completed = true));
    }
  }
}

class _S054RecordReadCounter extends LocalApplicationService {
  _S054RecordReadCounter(super.store);

  int reads = 0;

  @override
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) {
    reads++;
    return super.getRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
    );
  }
}

Future<void> waitForGap054(
  WidgetTester tester,
  bool Function() ready,
  String reason,
) async {
  for (var poll = 0; poll < 200; poll++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(ready(), isTrue, reason: reason);
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S054 malformed non-null stored values fail generically for eq and ne',
    () {
      for (final op in ['eq', 'ne']) {
        final json = _docType();
        (json['ui'] as Map<String, dynamic>)['formFieldConditions'] = [
          {
            'field': 'details',
            'visibleWhen': {
              'version': 1,
              'op': op,
              'field': 'status',
              'value': 'approved',
            },
          },
        ];
        final parsed = DocTypeDefinition.fromJson(json);
        final condition = parsed.formFieldConditions.single.visibleWhen!;
        final fields = {for (final field in parsed.fields) field.name: field};

        expect(
          () => condition.evaluate({'status': 23}, fields),
          throwsA(
            isA<ContractError>()
                .having((error) => error.code, 'code', 'CONDITION_UNAVAILABLE')
                .having(
                  (error) => error.details,
                  'generic message',
                  isNot(contains('status')),
                )
                .having(
                  (error) => error.details,
                  'generic message',
                  isNot(contains('23')),
                ),
          ),
        );
        expect(condition.evaluate({'status': null}, fields), op == 'ne');
        expect(condition.evaluate(const {}, fields), op == 'ne');
      }
    },
  );

  test('S054 static-required fields cannot declare conditional visibility', () {
    expect(
      () => DocTypeDefinition.fromJson(
        _docTypeWithCondition(
          property: 'visibleWhen',
          op: 'ne',
          targetRequired: true,
        ),
      ),
      throwsA(
        isA<ContractError>().having(
          (error) => error.code,
          'invalid contract code',
          'INVALID_DOCTYPE',
        ),
      ),
    );
  });

  group('', () {
    late Directory templateDirectory;
    late String templatePath;
    late Directory temporary;
    late String databasePath;
    late LocalExtensionStore memberStore;
    late Database policyDatabase;
    late LocalRecordFieldPermissionsRepository ownerFieldPolicies;
    late LocalRecordPermissionsRepository ownerRecordPolicies;
    late LocalApplicationService service;
    late DocTypeDefinition definition;
    late String memberRoleId;

    DateTime clock() => DateTime.utc(2026, 12, 2, 18);

    setUpAll(() async {
      templateDirectory = await Directory.systemTemp.createTemp(
        'ventio_s054_template_',
      );
      templatePath =
          '${templateDirectory.path}${Platform.pathSeparator}workspace.sqlite3';
      debugPrint('S054 fixture: building sealed template');
      final seed = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: templatePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        clock: clock,
      );
      try {
        await seed.createLocalWorkspace(
          workspaceName: 'S054 Condition Refresh Workspace',
          ownerDisplayName: 'Workspace Owner',
          username: 's054-condition-owner',
          password: _ownerPassword,
        );
        await seed.createExtension(
          moduleId: _module,
          displayName: 'S054 Condition Refresh Fixture',
          description: 'Synthetic live condition dependency fixture.',
        );
        await seed.saveDocType(_docType());
        await seed.activate(_module);
        final member = await seed.createLocalUser(
          username: 's054-condition-member',
          displayName: 'S054 Condition Member',
          password: _memberPassword,
        );
        final role = await seed.createLocalRole(name: 'S054 Condition Reader');
        memberRoleId = role.roleId;
        await seed.assignLocalRole(userId: member.userId, roleId: role.roleId);
        for (final permission in [
          'platform.records.read',
          'platform.records.create',
          'platform.records.update',
          'platform.extensions.read',
        ]) {
          await seed.setLocalRolePermission(
            roleId: role.roleId,
            permission: permission,
            effect: LocalPermissionEffect.allow,
          );
        }
        for (final operation in ['read', 'create', 'update']) {
          await seed.setLocalRecordPolicy(
            roleId: role.roleId,
            moduleId: _module,
            docTypeName: 'Case',
            operation: operation,
            effect: 'ALLOW',
            predicate: {'op': 'true'},
          );
        }
        await seed.createRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 's054-condition-case-1',
          scope: _scope,
          values: {
            'title': 'Visible case',
            'status': 'approved',
            'details': _conditionValue,
          },
        );
      } finally {
        await seed.close();
      }
      final wal = File('$templatePath-wal');
      if (await wal.exists() && await wal.length() != 0) {
        throw StateError(
          'S054 template has uncheckpointed WAL; refusing to copy',
        );
      }
      debugPrint('S054 fixture: template sealed');
    });

    tearDownAll(() async {
      if (await templateDirectory.exists()) {
        await templateDirectory.delete(recursive: true);
      }
    });

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp(
        'ventio_s054_condition_',
      );
      databasePath =
          '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
      definition = DocTypeDefinition.fromJson(_docType());
      await File(templatePath).copy(databasePath);
      debugPrint('S054 fixture: isolated copy, authenticating owner');

      policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(
        policyDatabase,
        databasePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: clock,
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 's054-condition-owner',
        password: _ownerPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      ownerFieldPolicies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      ownerRecordPolicies = LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final field in ['title', 'status', 'details']) {
        for (final operation in ['read', 'create', 'update']) {
          await ownerFieldPolicies.setPolicy(
            roleId: memberRoleId,
            moduleId: _module,
            docTypeName: 'Case',
            fieldPath: field,
            operation: operation,
            effect: 'ALLOW',
          );
        }
      }

      debugPrint('S054 fixture: authenticating member');
      memberStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        clock: clock,
      );
      await memberStore.internalAuthenticateLocalUser(
        username: 's054-condition-member',
        password: _memberPassword,
      );
      service = LocalApplicationService(memberStore);
      debugPrint('S054 fixture: ready');
    });

    tearDown(() async {
      await memberStore.close();
      await policyDatabase.close();
      await temporary.delete(recursive: true);
    });

    Widget form(LocalExtensionRecord record) => MaterialApp(
      home: DynamicRecordFormPage(
        key: const ValueKey('s054-condition-form'),
        store: memberStore,
        applicationService: service,
        moduleId: _module,
        definition: definition,
        scope: _scope,
        record: record,
      ),
    );

    Future<LocalExtensionRecord> memberRecord() async =>
        (await service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 's054-condition-case-1',
          scope: _scope,
        ))!;

    Future<void> revokeConditionDependency() => ownerFieldPolicies.setPolicy(
      roleId: memberRoleId,
      moduleId: _module,
      docTypeName: 'Case',
      fieldPath: 'status',
      operation: 'read',
      effect: 'DENY',
    );

    Future<void> grantConditionDependency() => ownerFieldPolicies.setPolicy(
      roleId: memberRoleId,
      moduleId: _module,
      docTypeName: 'Case',
      fieldPath: 'status',
      operation: 'read',
      effect: 'ALLOW',
    );

    Future<void> setRowPolicy(
      String operation,
      String effect, {
      Map<String, dynamic> predicate = const {'op': 'true'},
    }) => ownerRecordPolicies.setPolicy(
      roleId: memberRoleId,
      moduleId: _module,
      docTypeName: 'Case',
      operation: operation,
      effect: effect,
      predicate: predicate,
    );

    Future<Map<String, dynamic>> persistedValues() async {
      final row = (await policyDatabase.query(
        'local_extension_records',
        columns: const ['data_json'],
        where: 'record_id = ? AND module_id = ?',
        whereArgs: const ['s054-condition-case-1', _module],
        limit: 1,
      )).single;
      return Map<String, dynamic>.from(
        jsonDecode(row['data_json']! as String) as Map,
      );
    }

    Future<List<Map<String, Object?>>> auditSnapshot() async =>
        (await policyDatabase.query(
          'local_audit_events',
          orderBy: 'sequence ASC',
        )).map(Map<String, Object?>.from).toList(growable: false);

    Future<List<Map<String, Object?>>> businessHistorySnapshot(
      String recordId,
    ) async => (await policyDatabase.query(
      'local_record_revision_history',
      where: 'record_id = ? AND module_id = ?',
      whereArgs: [recordId, _module],
      orderBy: 'sequence ASC',
    )).map(Map<String, Object?>.from).toList(growable: false);

    Future<void> expectAuthorizationDenialAfter(
      List<Map<String, Object?>> before, {
      required String recordId,
      required List<String> protectedValues,
      required List<String> protectedFields,
    }) async {
      final previousEventIds = before.map((event) => event['event_id']).toSet();
      final newEvents = (await auditSnapshot())
          .where((event) => !previousEventIds.contains(event['event_id']))
          .toList(growable: false);
      expect(newEvents, hasLength(1));
      final event = newEvents.single;
      expect(event['action'], 'authorization.denied');
      expect(event['target_kind'], 'record');
      expect(event['outcome'], 'denied');
      expect(event['reason_code'], 'local_policy_unavailable');
      expect(event['target_id'], isNull);
      final serializedEvent = jsonEncode(event);
      expect(serializedEvent, isNot(contains(recordId)));
      for (final value in protectedValues) {
        expect(serializedEvent, isNot(contains(value)));
      }
      for (final field in protectedFields) {
        expect(serializedEvent, isNot(contains(field)));
      }
    }

    Future<void> expectNoNewAuditEvents(
      List<Map<String, Object?>> before,
    ) async {
      final previousEventIds = before.map((event) => event['event_id']).toSet();
      expect(
        (await auditSnapshot()).where(
          (event) => !previousEventIds.contains(event['event_id']),
        ),
        isEmpty,
      );
    }

    Widget gatedForm(LocalExtensionRecord record, _S054RefreshGate gate) =>
        MaterialApp(
          home: DynamicRecordFormPage(
            key: const ValueKey('s054-condition-form'),
            store: memberStore,
            applicationService: gate,
            moduleId: _module,
            definition: definition,
            scope: _scope,
            record: record,
          ),
        );

    Future<void> waitForRefresh(WidgetTester tester, Finder finder) async {
      for (var attempt = 0; attempt < 200; attempt++) {
        if (finder.evaluate().length == 1) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsOneWidget);
    }

    void pauseApplication(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    }

    void resumeApplication(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    testWidgets(
      'Wave01 security denied condition values produce indistinguishable outcomes',
      (tester) async {
        await tester.runAsync(() async {
          // The fixture has a valid equality condition. First establish that
          // authorized access can actually distinguish the matching value.
          final approved = await memberRecord();
          await tester.pumpWidget(form(approved));
          await waitForGap054(
            tester,
            () =>
                find
                    .widgetWithText(TextFormField, 'Details')
                    .evaluate()
                    .length ==
                1,
            'Authorized matching condition',
          );
          expect(find.text(_conditionValue), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());

          await revokeConditionDependency();
          Map<String, dynamic>? firstProjection;
          String? firstError;
          for (final status in ['approved', 'private-nonmatching-7F12']) {
            // Change only the protected dependency in the disposable fixture.
            final values = await persistedValues()
              ..['status'] = status;
            await policyDatabase.update(
              'local_extension_records',
              {'data_json': canonicalJson(values)},
              where: 'record_id = ? AND module_id = ?',
              whereArgs: const ['s054-condition-case-1', _module],
            );
            final before = await persistedValues();
            final record = await memberRecord();
            expect(record.values.containsKey('status'), isFalse);
            firstProjection ??= Map<String, dynamic>.from(record.values);
            expect(record.values, firstProjection);

            await tester.pumpWidget(form(record));
            await waitForGap054(
              tester,
              () =>
                  find
                      .text('The record could not be saved. Try again.')
                      .evaluate()
                      .length ==
                  1,
              'Denied dependency generic error',
            );
            expect(find.byType(TextFormField), findsNothing);
            expect(find.text('Status'), findsNothing);
            expect(find.text('Details'), findsNothing);
            expect(find.text(_conditionValue), findsNothing);
            expect(find.text(status), findsNothing);
            expect(
              find.text('The record could not be saved. Try again.'),
              findsOneWidget,
            );

            try {
              await service.updateRecord(
                moduleId: _module,
                docTypeName: 'Case',
                recordId: 's054-condition-case-1',
                scope: _scope,
                expectedRevision: record.revision,
                values: const {'title': 'Attempted change'},
              );
              fail('An unreadable condition dependency must deny the write.');
            } on ExtensionStoreException catch (error) {
              final outcome = '${error.code}: ${error.message}';
              expect(outcome.contains(status), isFalse);
              expect(outcome.contains('status'), isFalse);
              firstError ??= outcome;
              expect(outcome, firstError);
            }
            expect(await persistedValues(), before);
            expect((await memberRecord()).revision, record.revision);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        });
      },
      timeout: const Timeout(Duration(seconds: 120)),
    );

    testWidgets(
      'S054 resume hides revoked conditions and restores only after reauthorization',
      (tester) async {
        final gate = _S054RefreshGate(memberStore);
        final record = await tester.runAsync(memberRecord);

        await tester.pumpWidget(gatedForm(record!, gate));

        final detailsField = find.widgetWithText(TextFormField, 'Details');
        await waitForRefresh(tester, detailsField);
        await tester.pumpAndSettle();

        final staleController = tester
            .widget<TextFormField>(detailsField)
            .controller!;
        expect(staleController.text, _conditionValue);

        await tester.runAsync(revokeConditionDependency);
        pauseApplication(tester);
        await tester.pump();

        gate.hold();
        try {
          resumeApplication(tester);
          await tester.pump();

          expect(gate.entered, isTrue);
          expect(find.text(_conditionValue), findsNothing);
          expect(find.text('Status'), findsNothing);
          expect(find.text('Details'), findsNothing);
          expect(find.widgetWithText(TextFormField, 'Title'), findsOneWidget);
          expect(staleController.text, _conditionValue);
          expect(await tester.runAsync(persistedValues), {
            'title': 'Visible case',
            'status': 'approved',
            'details': _conditionValue,
          });
        } finally {
          gate.release();
        }

        await waitForRefresh(
          tester,
          find.text('The record could not be saved. Try again.'),
        );
        await tester.pumpAndSettle();

        expect(staleController.text, _conditionValue);
        expect(find.text(_conditionValue), findsNothing);
        expect(find.text('Status'), findsNothing);
        expect(find.text('Details'), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
        expect(
          find.text('The record could not be saved. Try again.'),
          findsOneWidget,
        );
        expect(find.byType(DynamicRecordFormPage), findsOneWidget);
        expect(await tester.runAsync(persistedValues), {
          'title': 'Visible case',
          'status': 'approved',
          'details': _conditionValue,
        });

        await tester.runAsync(grantConditionDependency);
        pauseApplication(tester);
        await tester.pump();
        resumeApplication(tester);

        await waitForRefresh(tester, detailsField);
        await tester.pumpAndSettle();
        expect(detailsField, findsOneWidget);
        expect(
          tester.widget<TextFormField>(detailsField).controller!.text,
          _conditionValue,
        );
      },
    );

    testWidgets(
      'S054 unchanged widget rebuild revalidates live condition dependencies',
      (tester) async {
        final gate = _S054RefreshGate(memberStore);
        final record = (await tester.runAsync(memberRecord))!;

        await tester.pumpWidget(gatedForm(record, gate));
        final detailsField = find.widgetWithText(TextFormField, 'Details');
        await waitForRefresh(tester, detailsField);
        await tester.pumpAndSettle();

        expect(detailsField, findsOneWidget);

        final originalState = tester.state(find.byType(DynamicRecordFormPage));

        await tester.runAsync(revokeConditionDependency);

        gate.hold();
        try {
          await tester.pumpWidget(gatedForm(record, gate));
          await tester.pump();

          expect(
            tester.state(find.byType(DynamicRecordFormPage)),
            same(originalState),
          );
          expect(gate.entered, isTrue);
          expect(find.text(_conditionValue), findsNothing);
          expect(find.text('Status'), findsNothing);
          expect(find.text('Details'), findsNothing);
          expect(find.widgetWithText(TextFormField, 'Title'), findsOneWidget);

          expect(await tester.runAsync(persistedValues), {
            'title': 'Visible case',
            'status': 'approved',
            'details': _conditionValue,
          });
        } finally {
          gate.release();
        }

        await waitForRefresh(
          tester,
          find.text('The record could not be saved. Try again.'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Details'), findsNothing);
        expect(find.text(_conditionValue), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
        expect(
          find.text('The record could not be saved. Try again.'),
          findsOneWidget,
        );

        await tester.runAsync(grantConditionDependency);
        await tester.pumpWidget(gatedForm(record, gate));

        await waitForRefresh(tester, detailsField);
        await tester.pumpAndSettle();

        expect(detailsField, findsOneWidget);
        expect(
          tester.widget<TextFormField>(detailsField).controller!.text,
          _conditionValue,
        );
      },
    );

    testWidgets(
      'S054 stale condition refresh cannot overwrite a newer store projection',
      (tester) async {
        await tester.runAsync(() async {
          final secondPath =
              '${temporary.path}${Platform.pathSeparator}second-workspace.sqlite3';
          final secondStore = await LocalExtensionStore.open(
            factory: databaseFactoryFfiNoIsolate,
            path: secondPath,
            enforceLocalIdentity: true,
            singleInstance: false,
            clock: clock,
          );
          final secondPolicyDatabase = await databaseFactoryFfiNoIsolate
              .openDatabase(
                secondPath,
                options: OpenDatabaseOptions(singleInstance: false),
              );
          final secondTransactions = LocalStoreTransactionCoordinator(
            secondPolicyDatabase,
            secondPath,
          );
          try {
            await secondStore.createLocalWorkspace(
              workspaceName: 'S054 Condition Refresh Second Workspace',
              ownerDisplayName: 'Second Workspace Owner',
              username: 's054-condition-owner-second',
              password: _ownerPassword,
            );
            await secondStore.createExtension(
              moduleId: _module,
              displayName: 'S054 Condition Refresh Second Fixture',
              description:
                  'Synthetic second workspace for stale refresh ordering.',
            );
            await secondStore.saveDocType(_docType());
            await secondStore.activate(_module);
            await secondStore.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: 's054-condition-second-case',
              scope: _scope,
              values: {
                'title': 'Second workspace case',
                'status': 'approved',
                'details': 'S054-SECOND-WORKSPACE-DETAIL',
              },
            );
            final secondMember = await secondStore.createLocalUser(
              username: 's054-condition-member-second',
              displayName: 'Second Workspace Member',
              password: _memberPassword,
            );
            final secondRole = await secondStore.createLocalRole(
              name: 'S054 Second Workspace Reader',
            );
            await secondStore.assignLocalRole(
              userId: secondMember.userId,
              roleId: secondRole.roleId,
            );
            final secondOwnerIdentity = LocalIdentityRepository(
              transactions: secondTransactions,
              enforceIdentity: true,
              clock: clock,
            );
            await secondOwnerIdentity.authenticateLocalOwner(
              username: 's054-condition-owner-second',
              password: _ownerPassword,
            );
            final secondOwnerSchema = LocalSchemaRepository(
              transactions: secondTransactions,
              identity: secondOwnerIdentity,
            );
            final secondFieldPermissions =
                LocalRecordFieldPermissionsRepository(
                  transactions: secondTransactions,
                  identity: secondOwnerIdentity,
                  schema: secondOwnerSchema,
                );
            for (final permission in [
              'platform.records.read',
              'platform.records.update',
            ]) {
              await secondStore.setLocalRolePermission(
                roleId: secondRole.roleId,
                permission: permission,
                effect: LocalPermissionEffect.allow,
              );
            }
            await secondStore.setLocalRecordPolicy(
              roleId: secondRole.roleId,
              moduleId: _module,
              docTypeName: 'Case',
              operation: 'read',
              effect: 'ALLOW',
              predicate: {'op': 'true'},
            );
            await secondStore.setLocalRecordPolicy(
              roleId: secondRole.roleId,
              moduleId: _module,
              docTypeName: 'Case',
              operation: 'update',
              effect: 'ALLOW',
              predicate: {'op': 'true'},
            );
            for (final field in ['title', 'status', 'details']) {
              for (final operation in ['read', 'update']) {
                await secondFieldPermissions.setPolicy(
                  roleId: secondRole.roleId,
                  moduleId: _module,
                  docTypeName: 'Case',
                  fieldPath: field,
                  operation: operation,
                  effect: 'ALLOW',
                );
              }
            }
            await secondStore.internalAuthenticateLocalUser(
              username: 's054-condition-member-second',
              password: _memberPassword,
            );
            final secondRecord = (await LocalApplicationService(secondStore)
                .getRecord(
                  moduleId: _module,
                  docTypeName: 'Case',
                  recordId: 's054-condition-second-case',
                  scope: _scope,
                ))!;

            final firstRecord = await memberRecord();
            await revokeConditionDependency();
            final gate = _S054PendingReadGate(memberStore);
            final secondService = _S054RecordReadCounter(secondStore);
            var readsBeforeOldRelease = 0;
            gate.hold();
            try {
              // The first, denied-readable-fields refresh stays pending on the
              // first workspace while the widget moves to a separately
              // authenticated member projection in the second one.
              await tester.pumpWidget(gatedForm(firstRecord, gate));
              await tester.pump();
              await waitForGap054(
                tester,
                () => gate.entered,
                'Old refresh entered',
              );
              final originalState = tester.state(
                find.byType(DynamicRecordFormPage),
              );
              await tester.pumpWidget(
                MaterialApp(
                  home: DynamicRecordFormPage(
                    key: const ValueKey('s054-condition-form'),
                    store: secondStore,
                    applicationService: secondService,
                    moduleId: _module,
                    definition: DocTypeDefinition.fromJson(_docType()),
                    scope: _scope,
                    record: secondRecord,
                    readableFields: secondRecord.readableFields,
                    writableFields: secondRecord.writableFields,
                    creatableFields: secondRecord.creatableFields,
                  ),
                ),
              );
              await waitForGap054(
                tester,
                () =>
                    find
                        .text('S054-SECOND-WORKSPACE-DETAIL')
                        .evaluate()
                        .length ==
                    1,
                'New workspace projection readiness',
              );
              expect(
                tester.state(find.byType(DynamicRecordFormPage)),
                same(originalState),
              );
              expect(
                find.widgetWithText(TextFormField, 'Details'),
                findsOneWidget,
              );
              expect(find.text('S054-SECOND-WORKSPACE-DETAIL'), findsOneWidget);
              readsBeforeOldRelease = secondService.reads;
            } finally {
              gate.release();
            }

            await waitForGap054(
              tester,
              () => gate.completed,
              'Old real policy read completed',
            );
            await tester.pumpAndSettle();
            expect(secondService.reads, readsBeforeOldRelease);
            expect(
              find.widgetWithText(TextFormField, 'Details'),
              findsOneWidget,
            );
            expect(find.text('S054-SECOND-WORKSPACE-DETAIL'), findsOneWidget);
            expect(
              find.text('The record could not be saved. Try again.'),
              findsNothing,
            );
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await secondStore.close();
            await secondTransactions.close();
          }
        });
      },
    );

    testWidgets(
      'S054 disposed form ignores a pending condition refresh completion',
      (tester) async {
        await tester.runAsync(() async {
          final record = await memberRecord();
          final gate = _S054PendingReadGate(memberStore);
          gate.hold();
          try {
            await tester.pumpWidget(gatedForm(record, gate));
            await tester.pump();
            await waitForGap054(
              tester,
              () => gate.entered,
              'Refresh entered before disposal',
            );
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            gate.release();
          }

          await waitForGap054(
            tester,
            () => gate.completed,
            'Disposed real policy read completed',
          );
          await tester.pumpAndSettle();
          expect(find.byType(DynamicRecordFormPage), findsNothing);
          expect(find.text(_conditionValue), findsNothing);
          expect(tester.takeException(), isNull);
        });
      },
    );

    test(
      'S054 trusted update preflights every condition expression generically',
      () async {
        final malformed = await persistedValues();
        malformed['status'] = 23;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );

        final variants = [
          ('visibleWhen', false),
          ('enabledWhen', false),
          ('requiredWhen', true),
        ];
        for (final (property, targetRequired) in variants) {
          await policyDatabase.update(
            'local_extension_doctypes',
            {
              'metadata_json': canonicalJson(
                _docTypeWithCondition(
                  property: property,
                  op: 'ne',
                  targetRequired: targetRequired,
                ),
              ),
            },
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: const [_module, 'Case'],
          );
          await expectLater(
            service.updateRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: 's054-condition-case-1',
              scope: _scope,
              expectedRevision: 1,
              values: const {'title': 'Updated title'},
            ),
            throwsA(
              isA<ExtensionStoreException>().having(
                (error) => error.code,
                'generic error code',
                'LOCAL_CONDITION_UNAVAILABLE',
              ),
            ),
          );
          expect(await persistedValues(), malformed);
        }
      },
    );

    testWidgets(
      'S054 malformed stored eq and ne values fail generically at form and trusted write boundaries',
      (tester) async {
        await tester.runAsync(() async {
          for (final op in ['eq', 'ne']) {
            final docType = _docTypeWithCondition(
              property: 'visibleWhen',
              op: op,
              targetRequired: false,
            );
            await policyDatabase.update(
              'local_extension_doctypes',
              {'metadata_json': canonicalJson(docType)},
              where: 'module_id = ? AND doctype_name = ?',
              whereArgs: const [_module, 'Case'],
            );
            definition = DocTypeDefinition.fromJson(docType);

            final malformed = await persistedValues()
              ..['status'] = 23;
            await policyDatabase.update(
              'local_extension_records',
              {'data_json': canonicalJson(malformed)},
              where: 'record_id = ? AND module_id = ?',
              whereArgs: const ['s054-condition-case-1', _module],
            );
            final persistedMalformed = await persistedValues();
            final record = await memberRecord();

            await tester.pumpWidget(form(record));
            await waitForGap054(
              tester,
              () =>
                  find
                      .text('The record could not be saved. Try again.')
                      .evaluate()
                      .length ==
                  1,
              'Malformed condition generic error readiness',
            );
            expect(
              find.text('The record could not be saved. Try again.'),
              findsOneWidget,
            );
            expect(find.text('Status'), findsNothing);
            expect(find.text('Details'), findsNothing);
            expect(find.text(_conditionValue), findsNothing);
            expect(find.text('23'), findsNothing);
            expect(await persistedValues(), persistedMalformed);

            await expectLater(
              service.updateRecord(
                moduleId: _module,
                docTypeName: 'Case',
                recordId: 's054-condition-case-1',
                scope: _scope,
                expectedRevision: record.revision,
                values: const {'title': 'Updated title'},
              ),
              throwsA(
                isA<ExtensionStoreException>()
                    .having(
                      (error) => error.code,
                      'generic error code',
                      'LOCAL_CONDITION_UNAVAILABLE',
                    )
                    .having(
                      (error) => error.message,
                      'generic message',
                      isNot(contains('status')),
                    )
                    .having(
                      (error) => error.message,
                      'generic message',
                      isNot(contains('23')),
                    ),
              ),
            );
            expect(await persistedValues(), persistedMalformed);

            final createdId = 's054-condition-malformed-create-$op';
            // Creation validates a new candidate, not the malformed persisted
            // record used above. The schema payload validator precedes conditional
            // preflight; malformed conditional dependencies are normalized after
            // trusted row/S043 checks. Unrelated schema errors retain their normal
            // INVALID_RECORD behavior. This result must not echo the dependency or
            // malformed value.
            await expectLater(
              service.createRecord(
                moduleId: _module,
                docTypeName: 'Case',
                recordId: createdId,
                scope: _scope,
                values: const {
                  'title': 'Malformed candidate',
                  'status': 23,
                  'details': _conditionValue,
                },
              ),
              throwsA(
                isA<ExtensionStoreException>()
                    .having(
                      (error) => error.code,
                      'generic condition error code',
                      'LOCAL_CONDITION_UNAVAILABLE',
                    )
                    .having(
                      (error) => error.message,
                      'generic condition error message',
                      'A conditional field could not be evaluated.',
                    )
                    .having(
                      (error) => error.message,
                      'generic condition error message',
                      isNot(contains('status')),
                    )
                    .having(
                      (error) => error.message,
                      'generic condition error message',
                      isNot(contains('23')),
                    ),
              ),
            );
            expect(
              await policyDatabase.query(
                'local_extension_records',
                columns: const ['record_id'],
                where: 'record_id = ? AND module_id = ?',
                whereArgs: [createdId, _module],
                limit: 1,
              ),
              isEmpty,
            );
            expect(await persistedValues(), persistedMalformed);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        });
      },
    );

    test(
      'S054 numeric eq and ne dependencies fail before calculated create and update values',
      () async {
        const malformedNumericSentinel =
            'S054-CALCULATION-DEPENDENCY-SENTINEL-6E2B';
        for (final op in ['eq', 'ne']) {
          final docType = _docTypeWithCalculatedCondition(op);
          await policyDatabase.update(
            'local_extension_doctypes',
            {'metadata_json': canonicalJson(docType)},
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: const [_module, 'Case'],
          );
          definition = DocTypeDefinition.fromJson(docType);

          for (final field in ['amount', 'factor', 'computedTotal']) {
            for (final operation in ['read', 'create', 'update']) {
              await ownerFieldPolicies.setPolicy(
                roleId: memberRoleId,
                moduleId: _module,
                docTypeName: 'Case',
                fieldPath: field,
                operation: operation,
                effect: 'ALLOW',
              );
            }
          }
          await ownerFieldPolicies.setPolicy(
            roleId: memberRoleId,
            moduleId: _module,
            docTypeName: 'Case',
            fieldPath: 'amount',
            operation: 'read',
            effect: 'DENY',
          );

          final createdId = 's054-calculated-malformed-create-$op';
          await expectLater(
            service.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: createdId,
              scope: _scope,
              // `factor` is omitted so its schema default feeds the calculated
              // total while `amount` is an unreadable malformed condition source.
              values: {
                'title': 'Malformed calculation candidate',
                'amount': malformedNumericSentinel,
                'details': _conditionValue,
              },
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'generic S043 denial code',
                    'LOCAL_FIELD_PERMISSION_DENIED',
                  )
                  .having(
                    (error) => error.message,
                    'generic S043 denial message',
                    'The requested local field operation is unavailable.',
                  )
                  .having(
                    (error) => error.message,
                    'generic S043 denial message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'generic S043 denial message',
                    isNot(contains(malformedNumericSentinel)),
                  )
                  .having(
                    (error) => error.message,
                    'generic S043 denial message',
                    isNot(contains('Calculation input is missing')),
                  ),
            ),
          );
          expect(
            await policyDatabase.query(
              'local_extension_records',
              columns: const ['record_id'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: [createdId, _module],
              limit: 1,
            ),
            isEmpty,
          );

          final unrelatedInvalidId = 's054-calculated-unrelated-invalid-$op';
          await expectLater(
            service.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: unrelatedInvalidId,
              scope: _scope,
              values: const {
                'title': 23,
                'amount': 12.5,
                'details': _conditionValue,
              },
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'ordinary validation error code',
                    'INVALID_RECORD',
                  )
                  .having(
                    (error) => error.message,
                    'ordinary validation message',
                    'title:INVALID_TEXT',
                  )
                  .having(
                    (error) => error.message,
                    'ordinary validation message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'ordinary validation message',
                    isNot(contains(malformedNumericSentinel)),
                  )
                  .having(
                    (error) => error.message,
                    'ordinary validation message',
                    isNot(contains('Calculation input is missing')),
                  ),
            ),
          );
          expect(
            await policyDatabase.query(
              'local_extension_records',
              columns: const ['record_id'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: [unrelatedInvalidId, _module],
              limit: 1,
            ),
            isEmpty,
          );

          await ownerFieldPolicies.setPolicy(
            roleId: memberRoleId,
            moduleId: _module,
            docTypeName: 'Case',
            fieldPath: 'amount',
            operation: 'read',
            effect: 'ALLOW',
          );
          final malformedPersisted = await persistedValues()
            ..['amount'] = malformedNumericSentinel
            ..['factor'] = 2.0
            ..['computedTotal'] = 25.0;
          await policyDatabase.update(
            'local_extension_records',
            {'data_json': canonicalJson(malformedPersisted)},
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
          );
          final storedMalformedNumeric = await persistedValues();
          final beforeUpdateState = (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single;

          await expectLater(
            service.updateRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: 's054-condition-case-1',
              scope: _scope,
              expectedRevision: 1,
              values: const {'title': 'Uncommitted title'},
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'generic condition failure code',
                    'LOCAL_CONDITION_UNAVAILABLE',
                  )
                  .having(
                    (error) => error.message,
                    'generic condition failure message',
                    'A conditional field could not be evaluated.',
                  )
                  .having(
                    (error) => error.message,
                    'generic condition failure message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'generic condition failure message',
                    isNot(contains(malformedNumericSentinel)),
                  )
                  .having(
                    (error) => error.message,
                    'generic condition failure message',
                    isNot(contains('Calculation input is missing')),
                  ),
            ),
          );
          expect(await persistedValues(), storedMalformedNumeric);
          expect(
            (await policyDatabase.query(
              'local_extension_records',
              columns: const ['revision', 'updated_at_utc'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: const ['s054-condition-case-1', _module],
              limit: 1,
            )).single,
            beforeUpdateState,
          );
        }
      },
    );

    test(
      'S054 row denial precedes condition-field denial on create and update',
      () async {
        const conditionSentinel = 'S054-ROW-CONDITION-SENTINEL-294F';
        for (final op in ['eq', 'ne']) {
          final docType = _docTypeWithCalculatedCondition(op);
          await policyDatabase.update(
            'local_extension_doctypes',
            {'metadata_json': canonicalJson(docType)},
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: const [_module, 'Case'],
          );
          definition = DocTypeDefinition.fromJson(docType);
          for (final field in ['amount', 'factor', 'computedTotal']) {
            for (final operation in ['read', 'create', 'update']) {
              await ownerFieldPolicies.setPolicy(
                roleId: memberRoleId,
                moduleId: _module,
                docTypeName: 'Case',
                fieldPath: field,
                operation: operation,
                effect: 'ALLOW',
              );
            }
          }
          await ownerFieldPolicies.setPolicy(
            roleId: memberRoleId,
            moduleId: _module,
            docTypeName: 'Case',
            fieldPath: 'amount',
            operation: 'read',
            effect: 'DENY',
          );

          final createId = 's054-row-denied-create-$op';
          await setRowPolicy(
            'create',
            'ALLOW',
            predicate: const {'op': 'eq', 'field': 'amount', 'value': 12.5},
          );
          final createValues = {
            'title': 'Authorized-shape candidate',
            'amount': 13.5,
            'details': conditionSentinel,
          };
          await expectLater(
            service.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: createId,
              scope: _scope,
              values: createValues,
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'S042 row denial code',
                    'LOCAL_RECORD_PERMISSION_DENIED',
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    'The record is not available.',
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    isNot(contains(conditionSentinel)),
                  ),
            ),
          );
          await setRowPolicy('create', 'ALLOW');
          await expectLater(
            service.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: createId,
              scope: _scope,
              values: createValues,
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'S043 field denial code',
                    'LOCAL_FIELD_PERMISSION_DENIED',
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    'The requested local field operation is unavailable.',
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    isNot(contains(conditionSentinel)),
                  ),
            ),
          );
          expect(
            await policyDatabase.query(
              'local_extension_records',
              columns: const ['record_id'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: [createId, _module],
              limit: 1,
            ),
            isEmpty,
          );

          final updateValues = await persistedValues()
            ..['amount'] = 12.5
            ..['factor'] = 2.0
            ..['computedTotal'] = 25.0;
          await policyDatabase.update(
            'local_extension_records',
            {'data_json': canonicalJson(updateValues)},
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
          );
          final beforeUpdate = await persistedValues();
          final beforeUpdateMetadata = (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single;

          await setRowPolicy(
            'update',
            'ALLOW',
            predicate: const {'op': 'eq', 'field': 'amount', 'value': 12.5},
          );
          await expectLater(
            service.updateRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: 's054-condition-case-1',
              scope: _scope,
              expectedRevision: 1,
              values: const {'title': 'Uncommitted title', 'amount': 13.5},
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'S042 row denial code',
                    'LOCAL_RECORD_PERMISSION_DENIED',
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    'The record is not available.',
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'S042 row denial message',
                    isNot(contains(conditionSentinel)),
                  ),
            ),
          );

          await setRowPolicy('update', 'ALLOW');
          await expectLater(
            service.updateRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: 's054-condition-case-1',
              scope: _scope,
              expectedRevision: 1,
              values: const {'title': 'Uncommitted title'},
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'S043 field denial code',
                    'LOCAL_FIELD_PERMISSION_DENIED',
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    'The requested local field operation is unavailable.',
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    isNot(contains('amount')),
                  )
                  .having(
                    (error) => error.message,
                    'S043 field denial message',
                    isNot(contains(conditionSentinel)),
                  ),
            ),
          );
          expect(await persistedValues(), beforeUpdate);
          expect(
            (await policyDatabase.query(
              'local_extension_records',
              columns: const ['revision', 'updated_at_utc'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: const ['s054-condition-case-1', _module],
              limit: 1,
            )).single,
            beforeUpdateMetadata,
          );
        }

        // Positive control: the same member can update a permitted row
        // without resupplying the persisted factor. The expression must
        // still use that factor, not a default or a caller-provided total.
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'amount',
          operation: 'read',
          effect: 'ALLOW',
        );
        await setRowPolicy('update', 'ALLOW');
        final updated = await service.updateRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 's054-condition-case-1',
          scope: _scope,
          expectedRevision: 1,
          values: const {'title': 'Committed title', 'amount': 14.5},
        );
        expect(updated.revision, 2);
        expect(await persistedValues(), containsPair('factor', 2.0));
        expect(await persistedValues(), containsPair('computedTotal', 29.0));
        expect(
          await persistedValues(),
          containsPair('title', 'Committed title'),
        );
      },
    );

    test(
      'D025 partial expression update preserves nondefault operands and cross-field validation',
      () async {
        final docType = _docTypeWithCalculatedCondition('ne')
          ..['crossFieldValidations'] = [
            {
              'field': 'amount',
              'operator': 'greaterThan',
              'otherField': 'factor',
            },
          ];
        definition = DocTypeDefinition.fromJson(docType);
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(docType)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        await setRowPolicy('update', 'ALLOW');
        final initial = await persistedValues()
          ..['amount'] = 12.5
          ..['factor'] = 3.0
          ..['computedTotal'] = 37.5;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(initial)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );

        // The persisted factor is deliberately different from its default 2.
        final updated = await service.updateRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 's054-condition-case-1',
          scope: _scope,
          expectedRevision: 1,
          values: const {'amount': 14.5},
        );
        expect(updated.revision, 2);
        final committed = await persistedValues();
        expect(committed, containsPair('factor', 3.0));
        expect(committed, containsPair('computedTotal', 43.5));
        final committedMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;

        // The omitted operand is also needed by the cross-field rule.
        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 2,
            values: const {'amount': 2.0},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having((error) => error.code, 'code', 'INVALID_RECORD')
                .having(
                  (error) => error.message,
                  'validation',
                  contains('amount:CROSS_FIELD_FAILURE:greaterThan:factor'),
                ),
          ),
        );
        expect(await persistedValues(), committed);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          committedMetadata,
        );
      },
    );

    test(
      'S054 candidate row denial precedes field-write denial on create and update',
      () async {
        const protectedValue = 'S054-POLICY-ORDER-PROTECTED-8B61';
        const candidateRowPolicy = <String, dynamic>{
          'op': 'eq',
          'field': 'status',
          'value': 'approved',
        };

        // The outer S041 create/update grants remain present. Each request is
        // deliberately denied by both the candidate S042 predicate and the
        // S043 field-write policy; L-016 requires the row result to win.
        await setRowPolicy('create', 'ALLOW', predicate: candidateRowPolicy);
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'status',
          operation: 'create',
          effect: 'DENY',
        );
        final createId = 's054-l016-create-row-before-field-write';
        await expectLater(
          service.createRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: createId,
            scope: _scope,
            values: {
              'title': 'Candidate denied by row policy',
              'status': protectedValue,
              'details': 'No row or field detail may escape.',
            },
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 candidate row denial code',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'S042 candidate row denial message',
                  'The record is not available.',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits protected field',
                  isNot(contains('status')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits protected value',
                  isNot(contains(protectedValue)),
                ),
          ),
        );
        expect(
          await policyDatabase.query(
            'local_extension_records',
            columns: const ['record_id'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: [createId, _module],
            limit: 1,
          ),
          isEmpty,
        );

        await setRowPolicy('update', 'ALLOW', predicate: candidateRowPolicy);
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'status',
          operation: 'update',
          effect: 'DENY',
        );
        final beforeValues = await persistedValues();
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: {'status': protectedValue},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 candidate row denial code',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'S042 candidate row denial message',
                  'The record is not available.',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits protected field',
                  isNot(contains('status')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits protected value',
                  isNot(contains(protectedValue)),
                ),
          ),
        );
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
      },
    );

    test(
      'S054 later malformed condition precedes missing required value',
      () async {
        final json = _docType();
        (json['ui'] as Map<String, dynamic>)['formFieldConditions'] = [
          {
            'field': 'details',
            'requiredWhen': {
              'version': 1,
              'op': 'eq',
              'field': 'title',
              'value': 'Visible case',
            },
          },
          {
            'field': 'title',
            'enabledWhen': {
              'version': 1,
              'op': 'ne',
              'field': 'status',
              'value': 'approved',
            },
          },
        ];
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(json)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );

        final malformed = await persistedValues();
        malformed
          ..remove('details')
          ..['status'] = 23;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'details': ''},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'generic error code',
              'LOCAL_CONDITION_UNAVAILABLE',
            ),
          ),
        );
        expect(await persistedValues(), malformed);
      },
    );

    test(
      'S054 L-033 row-policy preflight handles malformed condition candidates safely',
      () async {
        Future<void> expectCreateDenial({
          required String recordId,
          required Map<String, dynamic> values,
          required String expectedCode,
          required List<String> protectedValues,
          required List<String> protectedFields,
          required bool expectsAuthorizationDenial,
        }) async {
          final beforeAudit = await auditSnapshot();
          await expectLater(
            service.createRecord(
              moduleId: _module,
              docTypeName: 'Case',
              recordId: recordId,
              scope: _scope,
              values: values,
            ),
            throwsA(
              isA<ExtensionStoreException>()
                  .having(
                    (error) => error.code,
                    'generic failure code',
                    expectedCode,
                  )
                  .having(
                    (error) => protectedValues.every(
                      (value) => !error.message.contains(value),
                    ),
                    'generic failure omits protected values',
                    isTrue,
                  )
                  .having(
                    (error) => protectedFields.every(
                      (field) => !error.message.contains(field),
                    ),
                    'generic failure omits protected fields',
                    isTrue,
                  ),
            ),
          );
          if (expectsAuthorizationDenial) {
            await expectAuthorizationDenialAfter(
              beforeAudit,
              recordId: recordId,
              protectedValues: protectedValues,
              protectedFields: protectedFields,
            );
          } else {
            await expectNoNewAuditEvents(beforeAudit);
          }
          expect(
            await policyDatabase.query(
              'local_extension_records',
              columns: const ['record_id'],
              where: 'record_id = ? AND module_id = ?',
              whereArgs: [recordId, _module],
              limit: 1,
            ),
            isEmpty,
          );
          expect(await businessHistorySnapshot(recordId), isEmpty);
        }

        final typedCondition = _docTypeWithCondition(
          property: 'visibleWhen',
          op: 'ne',
          targetRequired: false,
        );
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(typedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(typedCondition);

        const malformedStatus = 230042;
        const falseCandidate = 'S054-L033-DEFINITE-FALSE-41E7';
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'title',
            'value': 'S054-L033-DIFFERENT-TITLE',
          },
        );
        await expectCreateDenial(
          recordId: 's054-l033-definite-false',
          values: {
            'title': falseCandidate,
            'status': malformedStatus,
            'details': 'Protected false candidate detail.',
          },
          expectedCode: 'LOCAL_RECORD_PERMISSION_DENIED',
          expectsAuthorizationDenial: true,
          protectedValues: [
            '$malformedStatus',
            falseCandidate,
            'Protected false candidate detail.',
          ],
          protectedFields: ['status'],
        );

        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        const malformedAmount = 'S054-L033-MALFORMED-AMOUNT-91C2';
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'computedTotal',
            'value': 25.0,
          },
        );
        await expectCreateDenial(
          recordId: 's054-l033-unknown-derived',
          values: {
            'title': 'Derived predicate candidate',
            'amount': malformedAmount,
            'details': 'Protected derived candidate detail.',
          },
          expectedCode: 'LOCAL_RECORD_PERMISSION_DENIED',
          expectsAuthorizationDenial: true,
          protectedValues: [
            malformedAmount,
            'Derived predicate candidate',
            'Protected derived candidate detail.',
          ],
          protectedFields: ['amount', 'computedTotal'],
        );

        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(typedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(typedCondition);
        const s043DeniedTitle = 'S054-L033-S043-DENIED-137B';
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'status',
          operation: 'read',
          effect: 'DENY',
        );
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'title',
            'value': s043DeniedTitle,
          },
        );
        await expectCreateDenial(
          recordId: 's054-l033-s043-denied',
          values: {
            'title': s043DeniedTitle,
            'status': malformedStatus,
            'details': 'Protected S043 denial detail.',
          },
          expectedCode: 'LOCAL_FIELD_PERMISSION_DENIED',
          expectsAuthorizationDenial: true,
          protectedValues: [
            '$malformedStatus',
            s043DeniedTitle,
            'Protected S043 denial detail.',
          ],
          protectedFields: ['status'],
        );

        await grantConditionDependency();
        const trueCandidate = 'S054-L033-DEFINITE-TRUE-5A60';
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'title',
            'value': trueCandidate,
          },
        );
        await expectCreateDenial(
          recordId: 's054-l033-definite-true',
          values: {
            'title': trueCandidate,
            'status': malformedStatus,
            'details': 'Protected true candidate detail.',
          },
          expectedCode: 'LOCAL_CONDITION_UNAVAILABLE',
          expectsAuthorizationDenial: false,
          protectedValues: [
            '$malformedStatus',
            trueCandidate,
            'Protected true candidate detail.',
          ],
          protectedFields: ['status'],
        );
      },
    );

    test(
      'S054 L-033 update preflight denies UNKNOWN before condition authorization',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }

        const malformedAmount = 'S054-L033-UPDATE-UNKNOWN-AMOUNT-684B';
        final malformed = await persistedValues()
          ..['amount'] = malformedAmount
          ..['factor'] = 2.0
          ..['computedTotal'] = 25.0;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );
        await setRowPolicy(
          'update',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'computedTotal',
            'value': 25.0,
          },
        );
        final beforeValues = await persistedValues();
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        final beforeAudit = await auditSnapshot();
        final beforeHistory = await businessHistorySnapshot(
          's054-condition-case-1',
        );
        const deniedTitle = 'S054-L033-UNKNOWN-UPDATE-CANDIDATE';

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'title': deniedTitle},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'UNKNOWN S042 update denial code',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits malformed source',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits condition source field',
                  isNot(contains('amount')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits derived field',
                  isNot(contains('computedTotal')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits candidate title',
                  isNot(contains(deniedTitle)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeAudit,
          recordId: 's054-condition-case-1',
          protectedValues: [malformedAmount, deniedTitle],
          protectedFields: ['amount', 'computedTotal'],
        );
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
        expect(
          await businessHistorySnapshot('s054-condition-case-1'),
          beforeHistory,
        );
      },
    );

    test(
      'S054 L-033 update definite row allow reaches generic condition failure',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }

        const malformedAmount = 'S054-L033-UPDATE-TRUE-AMOUNT-C531';
        final malformed = await persistedValues()
          ..['amount'] = malformedAmount
          ..['factor'] = 2.0
          ..['computedTotal'] = 25.0;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );
        const proposedTitle = 'S054-L033-TRUE-UPDATE-CANDIDATE-2271';
        await setRowPolicy(
          'update',
          'ALLOW',
          predicate: const {
            'op': 'or',
            'children': [
              {'op': 'eq', 'field': 'title', 'value': 'Visible case'},
              {'op': 'eq', 'field': 'title', 'value': proposedTitle},
            ],
          },
        );
        final beforeValues = await persistedValues();
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        final beforeAudit = await auditSnapshot();
        final beforeHistory = await businessHistorySnapshot(
          's054-condition-case-1',
        );

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'title': proposedTitle},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'condition failure code after definite row allow',
                  'LOCAL_CONDITION_UNAVAILABLE',
                )
                .having(
                  (error) => error.message,
                  'generic condition failure omits malformed source',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic condition failure omits dependency name',
                  isNot(contains('amount')),
                )
                .having(
                  (error) => error.message,
                  'generic condition failure omits candidate title',
                  isNot(contains(proposedTitle)),
                ),
          ),
        );
        await expectNoNewAuditEvents(beforeAudit);
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
        expect(
          await businessHistorySnapshot('s054-condition-case-1'),
          beforeHistory,
        );
      },
    );

    test(
      'S054 L-033 create FALSE row denial precedes field-write denial',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'amount',
          operation: 'create',
          effect: 'DENY',
        );

        const recordId = 's054-l033-create-false-write-denied';
        const malformedAmount = 'S054-L033-CREATE-WRITE-DENIED-9A31';
        const candidateTitle = 'S054-L033-CREATE-ROW-FALSE-CANDIDATE';
        const detailsSentinel = 'S054-L033-CREATE-WRITE-DENIAL-DETAIL';
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'title',
            'value': 'S054-L033-CREATE-ROW-ALLOW-DIFFERENT',
          },
        );
        final beforeAudit = await auditSnapshot();
        await expectLater(
          service.createRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: recordId,
            scope: _scope,
            values: {
              'title': candidateTitle,
              'amount': malformedAmount,
              'details': detailsSentinel,
            },
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 FALSE denial precedes S043 write denial',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits malformed value',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits denied field',
                  isNot(contains('amount')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits candidate title',
                  isNot(contains(candidateTitle)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits details sentinel',
                  isNot(contains(detailsSentinel)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits record ID',
                  isNot(contains(recordId)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeAudit,
          recordId: recordId,
          protectedValues: [malformedAmount, candidateTitle, detailsSentinel],
          protectedFields: ['amount'],
        );
        expect(
          await policyDatabase.query(
            'local_extension_records',
            columns: const ['record_id'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: [recordId, _module],
            limit: 1,
          ),
          isEmpty,
        );
        expect(await businessHistorySnapshot(recordId), isEmpty);
      },
    );

    test(
      'S054 L-033 create UNKNOWN row denial precedes field-write denial',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'amount',
          operation: 'create',
          effect: 'DENY',
        );

        const recordId = 's054-l033-create-unknown-write-denied';
        const malformedAmount = 'S054-L033-CREATE-UNKNOWN-AMOUNT-61AD';
        const candidateTitle = 'S054-L033-CREATE-UNKNOWN-CANDIDATE';
        const detailsSentinel = 'S054-L033-CREATE-UNKNOWN-DETAIL';
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'computedTotal',
            'value': 25.0,
          },
        );
        final beforeAudit = await auditSnapshot();
        await expectLater(
          service.createRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: recordId,
            scope: _scope,
            values: {
              'title': candidateTitle,
              'amount': malformedAmount,
              'details': detailsSentinel,
            },
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 UNKNOWN denial precedes S043 write denial',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits malformed amount',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits affected derived field',
                  isNot(contains('computedTotal')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits denied field',
                  isNot(contains('amount')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits candidate title',
                  isNot(contains(candidateTitle)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits details sentinel',
                  isNot(contains(detailsSentinel)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits record ID',
                  isNot(contains(recordId)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeAudit,
          recordId: recordId,
          protectedValues: [malformedAmount, candidateTitle, detailsSentinel],
          protectedFields: ['amount', 'computedTotal'],
        );
        expect(
          await policyDatabase.query(
            'local_extension_records',
            columns: const ['record_id'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: [recordId, _module],
            limit: 1,
          ),
          isEmpty,
        );
        expect(await businessHistorySnapshot(recordId), isEmpty);
      },
    );

    test(
      'S054 L-033 update UNKNOWN row denial precedes field-write denial',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'title',
          operation: 'update',
          effect: 'DENY',
        );

        const malformedAmount = 'S054-L033-UPDATE-WRITE-DENIED-1BE7';
        final malformed = await persistedValues()
          ..['amount'] = malformedAmount
          ..['factor'] = 2.0
          ..['computedTotal'] = 25.0;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );
        const candidateTitle = 'S054-L033-UPDATE-UNKNOWN-WRITE-CANDIDATE';
        await setRowPolicy(
          'update',
          'ALLOW',
          predicate: const {
            'op': 'or',
            'children': [
              {
                'op': 'and',
                'children': [
                  {'op': 'eq', 'field': 'title', 'value': 'Visible case'},
                ],
              },
              {
                'op': 'and',
                'children': [
                  {'op': 'eq', 'field': 'title', 'value': candidateTitle},
                  {'op': 'eq', 'field': 'computedTotal', 'value': 25.0},
                ],
              },
            ],
          },
        );
        final beforeValues = await persistedValues();
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        final beforeHistory = await businessHistorySnapshot(
          's054-condition-case-1',
        );
        final beforeAudit = await auditSnapshot();

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'title': candidateTitle},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 UNKNOWN denial precedes S043 write denial',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits malformed value',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits affected derived field',
                  isNot(contains('computedTotal')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits denied field',
                  isNot(contains('title')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits candidate title',
                  isNot(contains(candidateTitle)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeAudit,
          recordId: 's054-condition-case-1',
          protectedValues: [malformedAmount, candidateTitle],
          protectedFields: ['amount', 'computedTotal', 'title'],
        );
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
        expect(
          await businessHistorySnapshot('s054-condition-case-1'),
          beforeHistory,
        );
      },
    );

    test(
      'S054 L-033 update FALSE row denial precedes field-write denial',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'details',
          operation: 'update',
          effect: 'DENY',
        );

        const malformedAmount = 'S054-L033-UPDATE-FALSE-AMOUNT-2F71';
        final malformed = await persistedValues()
          ..['amount'] = malformedAmount
          ..['factor'] = 2.0
          ..['computedTotal'] = 25.0;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );
        const persistedDetails = _conditionValue;
        const deniedDetails = 'S054-L033-UPDATE-FALSE-DETAIL-SENTINEL';
        await setRowPolicy(
          'update',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'details',
            'value': persistedDetails,
          },
        );
        final beforeValues = await persistedValues();
        expect(beforeValues['details'], persistedDetails);
        expect(deniedDetails, isNot(persistedDetails));
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        final beforeHistory = await businessHistorySnapshot(
          's054-condition-case-1',
        );
        final beforeAudit = await auditSnapshot();

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'details': deniedDetails},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S042 FALSE denial precedes S043 write denial',
                  'LOCAL_RECORD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'generic denial omits malformed amount',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits affected derived field',
                  isNot(contains('computedTotal')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits denied field',
                  isNot(contains('details')),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits denied value',
                  isNot(contains(deniedDetails)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits row-policy literal',
                  isNot(contains(persistedDetails)),
                )
                .having(
                  (error) => error.message,
                  'generic denial omits record ID',
                  isNot(contains('s054-condition-case-1')),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeAudit,
          recordId: 's054-condition-case-1',
          protectedValues: [malformedAmount, persistedDetails, deniedDetails],
          protectedFields: ['amount', 'computedTotal', 'details'],
        );
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
        expect(
          await businessHistorySnapshot('s054-condition-case-1'),
          beforeHistory,
        );
      },
    );

    test(
      'S054 L-033 definite row allow precedes S043 supplied-field write denial',
      () async {
        final calculatedCondition = _docTypeWithCalculatedCondition('ne');
        await policyDatabase.update(
          'local_extension_doctypes',
          {'metadata_json': canonicalJson(calculatedCondition)},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: const [_module, 'Case'],
        );
        definition = DocTypeDefinition.fromJson(calculatedCondition);
        for (final field in ['amount', 'factor', 'computedTotal']) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: memberRoleId,
              moduleId: _module,
              docTypeName: 'Case',
              fieldPath: field,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }

        const malformedAmount = 'S054-L033-ALLOW-WRITE-DENIED-AMOUNT-6F54';
        const createTitle = 'S054-L033-CREATE-ROW-DEFINITE-ALLOW-6F54';
        const createId = 's054-l033-definite-row-allow-create';
        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'details',
          operation: 'create',
          effect: 'DENY',
        );
        await setRowPolicy(
          'create',
          'ALLOW',
          predicate: const {'op': 'eq', 'field': 'title', 'value': createTitle},
        );
        final beforeCreateAudit = await auditSnapshot();
        await expectLater(
          service.createRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: createId,
            scope: _scope,
            values: {
              'title': createTitle,
              'amount': malformedAmount,
              'details': 'S054-L033-CREATE-DENIED-DETAIL-6F54',
            },
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S043 write denial after definite S042 allow',
                  'LOCAL_FIELD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'fixed generic field denial',
                  'The requested local field operation is unavailable.',
                )
                .having(
                  (error) => error.message,
                  'generic field denial omits protected field',
                  isNot(contains('details')),
                )
                .having(
                  (error) => error.message,
                  'generic field denial omits malformed source',
                  isNot(contains(malformedAmount)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeCreateAudit,
          recordId: createId,
          protectedValues: [
            createTitle,
            malformedAmount,
            'S054-L033-CREATE-DENIED-DETAIL-6F54',
          ],
          protectedFields: ['amount', 'details'],
        );
        expect(
          await policyDatabase.query(
            'local_extension_records',
            columns: const ['record_id'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: [createId, _module],
            limit: 1,
          ),
          isEmpty,
        );
        expect(await businessHistorySnapshot(createId), isEmpty);

        await ownerFieldPolicies.setPolicy(
          roleId: memberRoleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'details',
          operation: 'update',
          effect: 'DENY',
        );
        final malformed = await persistedValues()
          ..['amount'] = malformedAmount
          ..['factor'] = 2.0
          ..['computedTotal'] = 25.0;
        await policyDatabase.update(
          'local_extension_records',
          {'data_json': canonicalJson(malformed)},
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
        );
        await setRowPolicy(
          'update',
          'ALLOW',
          predicate: const {
            'op': 'eq',
            'field': 'title',
            'value': 'Visible case',
          },
        );
        final beforeValues = await persistedValues();
        final beforeMetadata = (await policyDatabase.query(
          'local_extension_records',
          columns: const ['revision', 'updated_at_utc'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: const ['s054-condition-case-1', _module],
          limit: 1,
        )).single;
        final beforeHistory = await businessHistorySnapshot(
          's054-condition-case-1',
        );
        final beforeUpdateAudit = await auditSnapshot();
        const deniedDetails = 'S054-L033-UPDATE-DENIED-DETAIL-6F54';

        await expectLater(
          service.updateRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's054-condition-case-1',
            scope: _scope,
            expectedRevision: 1,
            values: const {'details': deniedDetails},
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (error) => error.code,
                  'S043 write denial after definite S042 allow',
                  'LOCAL_FIELD_PERMISSION_DENIED',
                )
                .having(
                  (error) => error.message,
                  'fixed generic field denial',
                  'The requested local field operation is unavailable.',
                )
                .having(
                  (error) => error.message,
                  'generic field denial omits protected field',
                  isNot(contains('details')),
                )
                .having(
                  (error) => error.message,
                  'generic field denial omits malformed source',
                  isNot(contains(malformedAmount)),
                )
                .having(
                  (error) => error.message,
                  'generic field denial omits supplied value',
                  isNot(contains(deniedDetails)),
                ),
          ),
        );
        await expectAuthorizationDenialAfter(
          beforeUpdateAudit,
          recordId: 's054-condition-case-1',
          protectedValues: [malformedAmount, deniedDetails],
          protectedFields: ['amount', 'details'],
        );
        expect(await persistedValues(), beforeValues);
        expect(
          (await policyDatabase.query(
            'local_extension_records',
            columns: const ['revision', 'updated_at_utc'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: const ['s054-condition-case-1', _module],
            limit: 1,
          )).single,
          beforeMetadata,
        );
        expect(
          await businessHistorySnapshot('s054-condition-case-1'),
          beforeHistory,
        );
      },
    );
  });
}
