// S067 source-only bulk-update cases. Authored, NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_grid_page.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';

const _moduleId = 'com.example.s067_bulk';
const _username = 's067_owner';
const _password = 'S067-bulk-owner-password';
const _scope = RecordScope(
  organizationId: 's067-org',
  companyId: 's067-company',
  branchId: 's067-branch',
);

Map<String, dynamic> _definition({bool lifecycle = false}) => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s067_bulk.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  if (lifecycle)
    'documentLifecycle': {
      'stateField': 'documentState',
      'initialState': 'draft',
      'states': [
        {'id': 'draft', 'mutable': true, 'deletable': true},
        {'id': 'submitted', 'mutable': false, 'deletable': false},
      ],
      'transitions': [
        {
          'id': 'submit',
          'from': 'draft',
          'to': 'submitted',
          'permission': 'extension.com_example_s067_bulk.asset.submit',
        },
      ],
    },
  'permissions': {
    'read': 'extension.com_example_s067_bulk.asset.read',
    'create': 'extension.com_example_s067_bulk.asset.create',
    'update': 'extension.com_example_s067_bulk.asset.update',
    'delete': 'extension.com_example_s067_bulk.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s067_bulk.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': false,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s067_bulk.asset.amount',
    },
    if (lifecycle)
      {
        'name': 'documentState',
        'type': 'enum',
        'required': true,
        'readOnly': true,
        'default': 'draft',
        'label': 'Document state',
        'labelKey': 'extension.com_example_s067_bulk.asset.state',
        'enumValues': ['draft', 'submitted'],
        'enumLabels': {
          'draft': {
            'label': 'Draft',
            'labelKey': 'extension.com_example_s067_bulk.asset.draft',
          },
          'submitted': {
            'label': 'Submitted',
            'labelKey': 'extension.com_example_s067_bulk.asset.submitted',
          },
        },
      },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount', if (lifecycle) 'documentState'],
    'detailFields': ['name', 'amount', if (lifecycle) 'documentState'],
  },
};

class _Fixture {
  _Fixture(this.directory, this.store);
  final Directory directory;
  LocalExtensionStore store;
}

Future<_Fixture> _openFixture({bool lifecycle = false}) async {
  final directory = await Directory.systemTemp.createTemp('s067_bulk_');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S067 bulk workspace',
    ownerDisplayName: 'S067 Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S067 bulk fixture',
    description: 'Synthetic transaction-bound bulk-update fixture.',
  );
  await store.saveDocType(_definition(lifecycle: lifecycle));
  await store.activate(_moduleId);
  return _Fixture(directory, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

LocalBulkRecordUpdateRequest _request(
  Iterable<LocalBulkRecordUpdate> rows,
  Map<String, dynamic> values,
) => LocalBulkRecordUpdateRequest(
  moduleId: _moduleId,
  docTypeName: 'Asset',
  scope: _scope,
  records: rows,
  values: values,
);

void main() {
  setUpAll(sqfliteFfiInit);

  test('S067-BULK-VALID01 applies selected common patch atomically', () async {
    final fixture = await _openFixture();
    try {
      for (final id in ['asset-a', 'asset-b']) {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: id,
          values: {'name': 'Before $id', 'amount': 1},
        );
      }
      final report = await fixture.store.applyBulkRecordUpdate(
        request: _request(
          const [
            LocalBulkRecordUpdate(recordId: 'asset-a', expectedRevision: 1),
            LocalBulkRecordUpdate(recordId: 'asset-b', expectedRevision: 1),
          ],
          const {'amount': 9},
        ),
      );
      expect(report.committed, isTrue);
      expect(report.attempted, 2);
      expect(report.succeeded, 2);
      expect(report.rows.map((row) => row.status), ['SUCCEEDED', 'SUCCEEDED']);
      for (final id in ['asset-a', 'asset-b']) {
        final saved = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: id,
          scope: _scope,
        );
        expect(saved?.values['amount'], 9);
        expect(saved?.revision, 2);
      }
    } finally {
      await _closeFixture(fixture);
    }
  });

  test(
    'S067-BULK-ROLLBACK01 invalid row leaves earlier row unchanged',
    () async {
      final fixture = await _openFixture();
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-valid',
          values: const {'name': 'Valid', 'amount': 1},
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            const [
              LocalBulkRecordUpdate(
                recordId: 'asset-valid',
                expectedRevision: 1,
              ),
              LocalBulkRecordUpdate(recordId: 'missing', expectedRevision: 1),
            ],
            const {'amount': 7},
          ),
        );
        expect(report.committed, isFalse);
        expect(report.succeeded, 0);
        expect(report.failed, 2);
        expect(report.rows.map((row) => row.status), ['ROLLED_BACK', 'FAILED']);
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-valid',
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 1);
        expect(unchanged?.revision, 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test('S067-BULK-STALE01 rejects stale revision before any commit', () async {
    final fixture = await _openFixture();
    try {
      final record = await fixture.store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'asset-stale',
        values: const {'name': 'Original', 'amount': 1},
      );
      await fixture.store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Concurrent'},
      );
      final report = await fixture.store.applyBulkRecordUpdate(
        request: _request(
          const [
            LocalBulkRecordUpdate(recordId: 'asset-stale', expectedRevision: 1),
          ],
          const {'amount': 8},
        ),
      );
      expect(report.committed, isFalse);
      expect(report.rows.single.errorCode, 'REVISION_CONFLICT');
      final unchanged = await fixture.store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
      );
      expect(unchanged?.values, {'name': 'Concurrent', 'amount': 1});
      expect(unchanged?.revision, 2);
    } finally {
      await _closeFixture(fixture);
    }
  });

  test(
    'S067-BULK-AUTH01 rechecks the active user permission at apply',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-auth',
          values: const {'name': 'Owner value', 'amount': 1},
        );
        final member = await fixture.store.createLocalUser(
          username: 's067_bulk_reader',
          displayName: 'S067 Reader',
          password: 'S067-reader-password',
        );
        final role = await fixture.store.createLocalRole(
          name: 'S067 Read Only',
        );
        await fixture.store.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRecordPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
          effect: 'ALLOW',
          predicate: const {'op': 'true'},
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's067_bulk_reader',
          password: 'S067-reader-password',
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            [
              LocalBulkRecordUpdate(
                recordId: record.recordId,
                expectedRevision: record.revision,
              ),
            ],
            const {'amount': 99},
          ),
        );
        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'LOCAL_PERMISSION_DENIED');
        fixture.store.signOutLocalOwner();
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 1);
        expect(unchanged?.revision, 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S067-BULK-PROTECTED01 standard field policy rejects protected patch',
    () async {
      final fixture = await _openFixture(lifecycle: true);
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-protected',
          values: const {'name': 'Draft', 'amount': 1},
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            const [
              LocalBulkRecordUpdate(
                recordId: 'asset-protected',
                expectedRevision: 1,
              ),
            ],
            const {'documentState': 'submitted'},
          ),
        );
        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'DOCUMENT_TRANSITION_REQUIRED');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-protected',
          scope: _scope,
        );
        expect(unchanged?.values['documentState'], 'draft');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S067-BULK-SELECTION01 duplicate or tampered selection fails closed',
    () async {
      final fixture = await _openFixture();
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-selected',
          values: const {'name': 'Selected'},
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            const [
              LocalBulkRecordUpdate(
                recordId: 'asset-selected',
                expectedRevision: 1,
              ),
              LocalBulkRecordUpdate(
                recordId: 'asset-selected',
                expectedRevision: 1,
              ),
            ],
            const {'name': 'Tampered'},
          ),
        );
        expect(report.committed, isFalse);
        expect(report.rows.first.errorCode, 'INVALID_BULK_UPDATE');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-selected',
          scope: _scope,
        );
        expect(unchanged?.values['name'], 'Selected');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S067-BULK-AUDIT01 success writes each update history with batch commit',
    () async {
      final fixture = await _openFixture();
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-audit',
          values: const {'name': 'Before'},
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            const [
              LocalBulkRecordUpdate(
                recordId: 'asset-audit',
                expectedRevision: 1,
              ),
            ],
            const {'name': 'After'},
          ),
        );
        expect(report.committed, isTrue);
        final history = await LocalRecordRevisionHistoryService(fixture.store)
            .readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: 'asset-audit',
            );
        expect(history.map((item) => item.reason), [
          'record.update',
          'record.create',
        ]);
        final events = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          events
              .where((event) => event.targetKind == 'record')
              .map((event) => event.action),
          ['record.update', 'record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S067-BULK-INTERRUPTION01 closed store cannot partially apply batch',
    () async {
      final fixture = await _openFixture();
      final path =
          '${fixture.directory.path}${Platform.pathSeparator}workspace.sqlite3';
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-interrupted',
          values: const {'name': 'Before', 'amount': 1},
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.close();
        await expectLater(
          fixture.store.applyBulkRecordUpdate(
            request: _request(
              const [
                LocalBulkRecordUpdate(
                  recordId: 'asset-interrupted',
                  expectedRevision: 1,
                ),
              ],
              const {'amount': 99},
            ),
          ),
          throwsA(isA<StateError>()),
        );
        fixture.store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: path,
          enforceLocalIdentity: true,
          singleInstance: false,
        );
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-interrupted',
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 1);
        expect(unchanged?.revision, 1);
      } finally {
        fixture.store.signOutLocalOwner();
        try {
          await fixture.store.close();
        } on Object {
          // The store may already be closed if reopening failed.
        }
        if (await fixture.directory.exists()) {
          await fixture.directory.delete(recursive: true);
        }
      }
    },
  );

  test(
    'S067-S070-LIFECYCLE01 submitted row rolls back whole bulk batch',
    () async {
      final fixture = await _openFixture(lifecycle: true);
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-draft',
          values: const {'name': 'Draft row', 'amount': 1},
        );
        final locked = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-locked',
          values: const {'name': 'Locked row', 'amount': 2},
        );
        await fixture.store.transitionDocument(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: locked.recordId,
          scope: _scope,
          transitionId: 'submit',
          expectedRevision: locked.revision,
        );
        final report = await fixture.store.applyBulkRecordUpdate(
          request: _request(
            const [
              LocalBulkRecordUpdate(
                recordId: 'asset-draft',
                expectedRevision: 1,
              ),
              LocalBulkRecordUpdate(
                recordId: 'asset-locked',
                expectedRevision: 2,
              ),
            ],
            const {'amount': 99},
          ),
        );
        expect(report.committed, isFalse);
        expect(report.rows.map((row) => row.status), ['ROLLED_BACK', 'FAILED']);
        expect(report.rows.last.errorCode, 'DOCUMENT_NOT_MUTABLE');
        final draft = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-draft',
          scope: _scope,
        );
        final stillLocked = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
          scope: _scope,
        );
        expect(draft?.values['amount'], 1);
        expect(draft?.revision, 1);
        expect(stillLocked?.values['amount'], 2);
        expect(stillLocked?.values['documentState'], 'submitted');
        expect(stillLocked?.revision, 2);
        final draftHistory =
            await LocalRecordRevisionHistoryService(fixture.store).readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: 'asset-draft',
            );
        expect(draftHistory.map((item) => item.reason), ['record.create']);
        final lockedHistory =
            await LocalRecordRevisionHistoryService(fixture.store).readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: 'asset-locked',
            );
        expect(lockedHistory.map((item) => item.reason), [
          'record.update',
          'record.create',
        ]);
        expect(lockedHistory.first.changes, hasLength(1));
        expect(lockedHistory.first.changes.single.fieldPath, 'documentState');
        expect(lockedHistory.first.changes.single.beforeValue, 'draft');
        expect(lockedHistory.first.changes.single.afterValue, 'submitted');
        final lockedAudit = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          lockedAudit
              .where((event) => event.targetKind == 'record')
              .map((event) => event.action),
          ['record.update', 'record.create', 'record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  testWidgets(
    'S067-BULK-UI01 update role selects row and previews typed patch',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      try {
        await tester.runAsync(
          () => fixture.store.createRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            scope: _scope,
            recordId: 'asset-ui',
            values: const {'name': 'Visible', 'amount': 3},
          ),
        );
        await tester.runAsync(
          () => tester.pumpWidget(
            MaterialApp(
              home: DynamicRecordGridPage(
                store: fixture.store,
                moduleId: _moduleId,
                definition: DocTypeDefinition.fromJson(_definition()),
                scope: _scope,
                attachmentServiceFactory: (_) async =>
                    throw StateError('Attachments are outside this grid test.'),
              ),
            ),
          ),
        );
        final rowSelector = find.byKey(
          const ValueKey('s067-bulk-select:asset-ui'),
        );
        for (
          var attempt = 0;
          rowSelector.evaluate().isEmpty && attempt < 250;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(rowSelector, findsOneWidget);
        expect(tester.widget<Checkbox>(rowSelector).onChanged, isNotNull);
        final bulkButton = find.byKey(const ValueKey('s067-bulk-update-open'));
        // The current grid keeps bulk actions out of the toolbar until a row
        // is selected; the action is then exposed for the selected records.
        expect(bulkButton, findsNothing);
        await tester.tap(rowSelector);
        await tester.pump();
        expect(tester.widget<FilledButton>(bulkButton).onPressed, isNotNull);
        await tester.runAsync(() => tester.tap(bulkButton));
        final preview = find.byKey(const ValueKey('s067-bulk-update-preview'));
        for (
          var attempt = 0;
          preview.evaluate().isEmpty && attempt < 200;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(
          find.byKey(const ValueKey('s067-bulk-update-preview')),
          findsOneWidget,
        );
        expect(find.text('Amount: 3'), findsOneWidget);
        expect(find.textContaining('Name: Visible → Visible'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('s067-bulk-update-apply')),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      } finally {
        await tester.runAsync(() => tester.pumpWidget(const SizedBox.shrink()));
        await tester.runAsync(() => _closeFixture(fixture));
      }
    },
  );
}
