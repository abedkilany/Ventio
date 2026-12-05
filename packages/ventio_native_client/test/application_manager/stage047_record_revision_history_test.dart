import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// L-022 source assertions. All cases remain NOT_RUN under D-005.
const _ownerUsername = 's047-history-owner';
const _ownerPassword = 'S047-Revision-History-Owner-2026!';
const _memberUsername = 's047-history-member';
const _memberPassword = 'S047-Revision-History-Member-2026!';
const _moduleId = 'com.example.s047_revision_history';
const _recordId = '04700000-0000-4000-8000-000000000001';
const _scope = RecordScope(
  organizationId: 's047-history-org',
  companyId: 's047-history-company',
  branchId: 's047-history-branch',
);
const _hiddenBefore = 'S047-HIDDEN-BEFORE-DO-NOT-LEAK';
const _hiddenAfter = 'S047-HIDDEN-AFTER-DO-NOT-LEAK';
const _hiddenQuantityBefore = 981723;
const _hiddenQuantityAfter = 981724;

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s047_revision_history.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s047_revision_history.asset.read',
    'create': 'extension.com_example_s047_revision_history.asset.create',
    'update': 'extension.com_example_s047_revision_history.asset.update',
    'delete': 'extension.com_example_s047_revision_history.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s047_revision_history.asset.name',
    },
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Owner key',
      'labelKey': 'extension.com_example_s047_revision_history.asset.owner',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 200,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s047_revision_history.asset.secret',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': 'extension.com_example_s047_revision_history.asset.lines',
      'childDocType': {
        'name': 'AssetLine',
        'label': 'Asset line',
        'labelKey': 'extension.com_example_s047_revision_history.asset.line',
        'fields': [
          {
            'name': 'item',
            'type': 'text',
            'required': true,
            'maxLength': 60,
            'label': 'Item',
            'labelKey':
                'extension.com_example_s047_revision_history.asset.line.item',
          },
          {
            'name': 'quantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Quantity',
            'labelKey':
                'extension.com_example_s047_revision_history.asset.line.quantity',
          },
        ],
      },
    },
  ],
  'ui': {
    'listColumns': ['name', 'ownerKey'],
    'formFields': ['name', 'ownerKey', 'secret', 'lines'],
    'detailFields': ['name', 'ownerKey', 'secret', 'lines'],
  },
};

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

Map<String, dynamic> _rowForMember() => {
  'op': 'eq',
  'field': 'ownerKey',
  'value': 'member-a',
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late String sourceSupportPath;
  late LocalExtensionStore store;
  late LocalAuditTrailService audit;
  late LocalRecordRevisionHistoryService history;
  late DateTime now;
  late String memberRoleId;
  late Database policyDatabase;
  late LocalStoreTransactionCoordinator policyTransactions;
  late LocalIdentityRepository policyOwnerIdentity;
  late LocalSchemaRepository policySchema;
  late LocalRecordPermissionsRepository rowPolicies;
  late LocalRecordFieldPermissionsRepository fieldPolicies;
  bool policyResourcesClosed = true;
  late String ownerUserId;

  Future<void> installFixturePackage() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S047 revision history fixture',
      description: 'Synthetic package for local record-history assertions.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const ['Asset'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
  }

  Future<void> seedOwnerPolicies() async {
    policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    policyTransactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    policyResourcesClosed = false;
    // Register after the store/directory cleanup so this handle closes first.
    addTearDown(() async {
      if (!policyResourcesClosed) {
        policyOwnerIdentity.signOutLocalOwner();
        await policyTransactions.close();
        policyResourcesClosed = true;
      }
    });
    policyOwnerIdentity = LocalIdentityRepository(
      transactions: policyTransactions,
      enforceIdentity: true,
      clock: () => now,
    );
    await policyOwnerIdentity.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    policySchema = LocalSchemaRepository(
      transactions: policyTransactions,
      identity: policyOwnerIdentity,
    );
    rowPolicies = LocalRecordPermissionsRepository(
      transactions: policyTransactions,
      identity: policyOwnerIdentity,
      schema: policySchema,
    );
    fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: policyTransactions,
      identity: policyOwnerIdentity,
      schema: policySchema,
    );
  }

  Future<void> grantMemberRecordRead() => store.setLocalRolePermission(
    roleId: memberRoleId,
    permission: 'platform.records.read',
    effect: LocalPermissionEffect.allow,
  );

  Future<void> setMemberRowPolicy(String effect) => rowPolicies.setPolicy(
    roleId: memberRoleId,
    moduleId: _moduleId,
    docTypeName: 'Asset',
    operation: 'read',
    effect: effect,
    predicate: _rowForMember(),
  );

  Future<void> setMemberFieldPolicy(String fieldPath, String effect) =>
      fieldPolicies.setPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
        effect: effect,
      );

  Future<void> authenticateMember() async {
    final session = await store.internalAuthenticateLocalUser(
      username: _memberUsername,
      password: _memberPassword,
    );
    expect(session, isNotNull);
  }

  Future<void> authenticateOwner() async {
    final session = await store.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    expect(session, isNotNull);
    ownerUserId = session!.userId;
  }

  // Inspect internal row identity only in the disposable fixture database.
  // The public record projection must never expose this bookkeeping key.
  Future<String> storedChildIdentity() async {
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await database.query(
        localRecordsTableName,
        columns: ['data_json'],
        where: 'record_id = ? AND module_id = ? AND doctype_name = ?',
        whereArgs: [_recordId, _moduleId, 'Asset'],
      );
      expect(rows, hasLength(1));
      final raw = jsonDecode(rows.single['data_json']! as String) as Map;
      return (raw['lines'] as List).single[childRowIdentityKey] as String;
    } finally {
      await database.close();
    }
  }

  Future<List<dynamic>> readHistory({
    String recordId = _recordId,
    int limit = 100,
  }) => history.readHistory(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    recordId: recordId,
    limit: limit,
  );

  setUp(() async {
    policyResourcesClosed = true;
    temporary = await Directory.systemTemp.createTemp('ventio_s047_history_');
    addTearDown(() => temporary.delete(recursive: true));
    final sourceRoot = Directory(p.join(temporary.path, 'source'));
    await sourceRoot.create();
    sourceSupportPath = sourceRoot.path;
    databasePath = p.join(sourceSupportPath, 'ventio_extensions.sqlite3');
    now = DateTime.utc(2026, 12, 2, 15);
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      clock: () => now,
    );
    addTearDown(() async {
      store.signOutLocalOwner();
      await store.close();
    });
    await store.createLocalWorkspace(
      workspaceName: 'S047 revision history workspace',
      ownerDisplayName: 'Revision History Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await authenticateOwner();
    audit = LocalAuditTrailService(store);
    history = LocalRecordRevisionHistoryService(store);
    await installFixturePackage();
  });

  // Only the member-policy scenario needs a second identity and policy store.
  Future<void> prepareMemberPolicies() async {
    final member = await store.createLocalUser(
      username: _memberUsername,
      displayName: 'S047 revision history member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S047 history reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: memberRoleId);
    await grantMemberRecordRead();
    await seedOwnerPolicies();
    await setMemberRowPolicy('ALLOW');
    await setMemberFieldPolicy('name', 'ALLOW');
    await setMemberFieldPolicy('ownerKey', 'ALLOW');
  }

  test(
    'create update no-op delete history is ordered by sequence at equal timestamps',
    () async {
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {
          'name': 'Before update',
          'ownerKey': 'member-a',
          'secret': _hiddenBefore,
          'lines': [
            {'item': 'part-a', 'quantity': 1},
          ],
        },
      );
      expect(
        ((created.values['lines'] as List).single as Map).containsKey(
          childRowIdentityKey,
        ),
        isFalse,
      );
      final childId = await storedChildIdentity();
      final createdHistory = await readHistory();
      expect(createdHistory, hasLength(1));
      expect(createdHistory.single.reason, 'record.create');
      expect(createdHistory.single.actorUserId, ownerUserId);
      expect(createdHistory.single.previousRevision, isNull);
      expect(createdHistory.single.currentRevision, created.revision);

      final beforeNoOpIds = createdHistory
          .map((entry) => entry.revisionId)
          .toList(growable: false);
      final beforeNoOpAuditIds = (await audit.readRecent(
        limit: 10000,
      )).map((event) => event.eventId).toList(growable: false);
      final noOp = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'name': 'Before update',
          'ownerKey': 'member-a',
          'secret': _hiddenBefore,
          'lines': [
            {
              ...Map<String, dynamic>.from(
                (created.values['lines'] as List).single as Map,
              ),
            },
          ],
        },
      );
      expect(noOp.revision, created.revision);
      expect(noOp.updatedAtUtc, created.updatedAtUtc);
      expect(
        (await readHistory()).map((entry) => entry.revisionId),
        orderedEquals(beforeNoOpIds),
      );
      expect(
        (await audit.readRecent(limit: 10000)).map((event) => event.eventId),
        orderedEquals(beforeNoOpAuditIds),
      );

      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: noOp.revision,
        values: {
          'name': 'After update',
          'secret': _hiddenAfter,
          'lines': [
            {
              ...Map<String, dynamic>.from(
                (created.values['lines'] as List).single as Map,
              ),
              'quantity': 2,
            },
          ],
        },
      );
      expect(updated.revision, created.revision + 1);
      expect(updated.updatedAtUtc, created.updatedAtUtc);
      expect(
        (await audit.readRecent(limit: 10000)).where(
          (event) =>
              event.action == 'record.update' && event.targetId == _recordId,
        ),
        hasLength(1),
      );

      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
      );
      final deletedHistory = await readHistory();
      expect(deletedHistory.map((entry) => entry.reason), [
        'record.delete',
        'record.update',
        'record.create',
      ]);
      expect(deletedHistory.first.previousRevision, updated.revision);
      expect(deletedHistory.first.currentRevision, isNull);
      expect(
        deletedHistory.map((entry) => entry.occurredAtUtc).toSet(),
        hasLength(1),
      );
      expect(
        deletedHistory.every((entry) => entry.occurredAtUtc.isUtc),
        isTrue,
      );
      expect(
        deletedHistory.map((entry) => entry.sequence),
        orderedEquals(
          [...deletedHistory.map((entry) => entry.sequence)]
            ..sort((a, b) => b.compareTo(a)),
        ),
      );
      final updateEntry = deletedHistory[1];
      expect(updateEntry.reason, 'record.update');
      expect(updateEntry.previousRevision, created.revision);
      expect(updateEntry.currentRevision, updated.revision);
      final nameChange = updateEntry.changes.singleWhere(
        (change) => change.fieldPath == 'name',
      );
      expect(nameChange.beforeValue, 'Before update');
      expect(nameChange.afterValue, 'After update');
      final childChange = updateEntry.changes.singleWhere(
        (change) => change.fieldPath == 'lines.quantity',
      );
      expect(childChange.beforeValue, {
        'rowIds': [childId],
        'value': 1,
      });
      expect(childChange.afterValue, {
        'rowIds': [childId],
        'value': 2,
      });
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'history append failure rolls back mutation and stale edits add nothing',
    () async {
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {'name': 'Before rollback', 'ownerKey': 'member-a'},
      );
      final before = await readHistory();
      final injector = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await injector.execute('''
        CREATE TRIGGER s047_abort_revision_history_insert
        BEFORE INSERT ON local_record_revision_history
        BEGIN
          SELECT RAISE(ABORT, 's047-fixture-history-insert-failure');
        END
      ''');
        await expectLater(
          store.updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: _recordId,
            scope: _scope,
            expectedRevision: created.revision,
            values: {'name': 'Must roll back', 'ownerKey': 'member-a'},
          ),
          throwsA(anything),
        );
        await injector.execute(
          'DROP TRIGGER s047_abort_revision_history_insert',
        );
      } finally {
        await injector.close();
      }

      final unchanged = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
      );
      expect(unchanged!.values['name'], 'Before rollback');
      expect(unchanged.revision, created.revision);
      expect(
        (await readHistory()).map((entry) => entry.revisionId),
        orderedEquals(before.map((entry) => entry.revisionId)),
      );

      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'name': 'Committed update', 'ownerKey': 'member-a'},
      );
      final afterUpdate = await readHistory();
      expect(afterUpdate, hasLength(2));
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: {'name': 'Stale update', 'ownerKey': 'member-a'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await readHistory()).map((entry) => entry.revisionId),
        orderedEquals(afterUpdate.map((entry) => entry.revisionId)),
      );
      expect(updated.revision, created.revision + 1);
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'concurrent stale updates yield one winner and one history revision',
    () async {
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {'name': 'Before concurrent edits', 'ownerKey': 'member-a'},
      );
      final beforeHistory = await readHistory();
      final beforeAudit = await audit.readRecent(limit: 10000);
      final contender = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        clock: () => now,
        singleInstance: false,
      );
      try {
        await contender.authenticateLocalOwner(
          username: _ownerUsername,
          password: _ownerPassword,
        );

        Future<Object> attempt(Future<LocalExtensionRecord> update) async {
          try {
            return await update;
          } on Object catch (error) {
            return error;
          }
        }

        final outcomes = await Future.wait<Object>([
          attempt(
            store.updateRecord(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: _recordId,
              scope: _scope,
              expectedRevision: created.revision,
              values: {'name': 'Concurrent writer A', 'ownerKey': 'member-a'},
            ),
          ),
          attempt(
            contender.updateRecord(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: _recordId,
              scope: _scope,
              expectedRevision: created.revision,
              values: {'name': 'Concurrent writer B', 'ownerKey': 'member-a'},
            ),
          ),
        ]);
        final winners = outcomes.whereType<LocalExtensionRecord>().toList();
        final conflicts = outcomes
            .whereType<ExtensionStoreException>()
            .toList();
        expect(winners, hasLength(1));
        expect(conflicts, hasLength(1));
        expect(conflicts.single.code, 'REVISION_CONFLICT');

        final current = await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
        );
        expect(current, isNotNull);
        expect(current!.revision, created.revision + 1);
        expect(current.values['name'], winners.single.values['name']);
        expect(
          current.values['name'],
          anyOf('Concurrent writer A', 'Concurrent writer B'),
        );

        final afterHistory = await readHistory();
        final priorRevisionIds = beforeHistory
            .map((entry) => entry.revisionId)
            .toSet();
        final newHistory = afterHistory
            .where((entry) => !priorRevisionIds.contains(entry.revisionId))
            .toList(growable: false);
        expect(newHistory, hasLength(1));
        expect(newHistory.single.reason, 'record.update');
        expect(newHistory.single.currentRevision, current.revision);
        final afterAudit = await audit.readRecent(limit: 10000);
        expect(
          afterAudit
              .where(
                (event) =>
                    event.action == 'record.update' &&
                    event.targetId == _recordId,
              )
              .length,
          beforeAudit
                  .where(
                    (event) =>
                        event.action == 'record.update' &&
                        event.targetId == _recordId,
                  )
                  .length +
              1,
        );
      } finally {
        contender.signOutLocalOwner();
        await contender.close();
      }
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'member history uses live row and field policy with redaction and revocation',
    () async {
      await prepareMemberPolicies();
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {
          'name': 'Visible before',
          'ownerKey': 'member-a',
          'secret': _hiddenBefore,
          'lines': [
            {'item': 'part-a', 'quantity': _hiddenQuantityBefore},
          ],
        },
      );
      final childRow = (created.values['lines'] as List).single as Map;
      expect(childRow.containsKey(childRowIdentityKey), isFalse);
      final childId = await storedChildIdentity();
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'name': 'Visible after',
          'secret': _hiddenAfter,
          'lines': [
            {
              ...Map<String, dynamic>.from(childRow),
              'quantity': _hiddenQuantityAfter,
            },
          ],
        },
      );

      await authenticateMember();
      var memberHistory = await readHistory();
      final memberProjection = jsonEncode([
        for (final entry in memberHistory)
          for (final change in entry.changes)
            {
              'path': change.fieldPath,
              'before': change.beforeValue,
              'after': change.afterValue,
            },
      ]);
      expect(memberProjection, contains('Visible before'));
      expect(memberProjection, contains('Visible after'));
      expect(memberProjection, isNot(contains(_hiddenBefore)));
      expect(memberProjection, isNot(contains(_hiddenAfter)));
      expect(memberProjection, isNot(contains('lines.quantity')));
      expect(memberProjection, isNot(contains('$_hiddenQuantityBefore')));
      expect(memberProjection, isNot(contains('$_hiddenQuantityAfter')));

      await setMemberFieldPolicy('secret', 'ALLOW');
      await setMemberFieldPolicy('lines', 'ALLOW');
      await setMemberFieldPolicy('lines.quantity', 'ALLOW');
      memberHistory = await readHistory();
      final visibleSecretProjection = jsonEncode([
        for (final entry in memberHistory)
          for (final change in entry.changes)
            {
              'path': change.fieldPath,
              'before': change.beforeValue,
              'after': change.afterValue,
            },
      ]);
      expect(visibleSecretProjection, contains(_hiddenAfter));
      final visibleQuantity = memberHistory
          .singleWhere((entry) => entry.reason == 'record.update')
          .changes
          .singleWhere((change) => change.fieldPath == 'lines.quantity');
      expect(visibleQuantity.beforeValue, {
        'rowIds': [childId],
        'value': _hiddenQuantityBefore,
      });
      expect(visibleQuantity.afterValue, {
        'rowIds': [childId],
        'value': _hiddenQuantityAfter,
      });
      await setMemberFieldPolicy('secret', 'DENY');
      await setMemberFieldPolicy('lines.quantity', 'DENY');
      memberHistory = await readHistory();
      final afterFieldRevocation = jsonEncode([
        for (final entry in memberHistory)
          for (final change in entry.changes)
            {
              'path': change.fieldPath,
              'before': change.beforeValue,
              'after': change.afterValue,
            },
      ]);
      expect(afterFieldRevocation, isNot(contains(_hiddenBefore)));
      expect(afterFieldRevocation, isNot(contains(_hiddenAfter)));
      expect(afterFieldRevocation, isNot(contains('lines.quantity')));
      expect(afterFieldRevocation, isNot(contains('$_hiddenQuantityBefore')));
      expect(afterFieldRevocation, isNot(contains('$_hiddenQuantityAfter')));

      Future<ExtensionStoreException> unavailableFor(String recordId) async {
        try {
          await readHistory(recordId: recordId);
        } on ExtensionStoreException catch (error) {
          return error;
        }
        throw StateError('Expected a generic unavailable history result.');
      }

      final absentRecord = await unavailableFor('s047-absent-record');
      expect(absentRecord.code, 'LOCAL_RECORD_PERMISSION_DENIED');
      expect(absentRecord.message, 'The record is not available.');

      await setMemberRowPolicy('DENY');
      final deniedActiveRecord = await unavailableFor(_recordId);
      expect(deniedActiveRecord.code, absentRecord.code);
      expect(deniedActiveRecord.message, absentRecord.message);

      // Keep the member session active while a second owner-authenticated store
      // creates the tombstone. The history read must apply the current row policy
      // to that deleted record too.
      await setMemberRowPolicy('ALLOW');
      final deleter = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        clock: () => now,
        singleInstance: false,
      );
      try {
        await deleter.authenticateLocalOwner(
          username: _ownerUsername,
          password: _ownerPassword,
        );
        await deleter.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
        );
      } finally {
        deleter.signOutLocalOwner();
        await deleter.close();
      }
      expect((await readHistory()).first.reason, 'record.delete');
      await setMemberRowPolicy('DENY');
      final deniedTombstone = await unavailableFor(_recordId);
      expect(deniedTombstone.code, absentRecord.code);
      expect(deniedTombstone.message, absentRecord.message);
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'history retention enforces per-record cap and age from the store clock',
    () async {
      var record = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {'name': 'Revision 0', 'ownerKey': 'member-a'},
      );
      for (var revision = 1; revision <= 101; revision++) {
        record = await store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
          expectedRevision: record.revision,
          values: {'name': 'Revision $revision', 'ownerKey': 'member-a'},
        );
      }
      var retained = await readHistory(limit: 100);
      expect(retained, hasLength(100));
      expect(retained.first.currentRevision, record.revision);
      expect(retained.last.reason, 'record.update');
      expect(await readHistory(limit: 0), hasLength(1));
      expect(await readHistory(limit: 101), hasLength(100));

      now = now.add(const Duration(days: 366));
      // The previous session has expired after advancing the store clock.
      await authenticateOwner();
      record = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: record.revision,
        values: {'name': 'After age retention', 'ownerKey': 'member-a'},
      );
      retained = await readHistory(limit: 100);
      expect(retained, hasLength(1));
      expect(retained.single.currentRevision, record.revision);
      expect(retained.single.occurredAtUtc, now);
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'workspace retention prunes fixture rows on a real audited mutation',
    () async {
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {'name': 'Before workspace prune', 'ownerKey': 'member-a'},
      );
      final fixtureDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await fixtureDb.transaction((transaction) async {
          final batch = transaction.batch();
          for (var index = 0; index < 10000; index++) {
            batch.insert('local_record_revision_history', {
              'revision_id': 's047-fixture-revision-$index',
              'record_id': 's047-fixture-record-$index',
              'module_id': _moduleId,
              'doctype_name': 'Asset',
              'occurred_at_utc': now.toIso8601String(),
              'actor_user_id': null,
              'reason': 'record.update',
              'previous_revision': 1,
              'current_revision': 2,
              'changes_json': '[]',
            });
          }
          await batch.commit(noResult: true);
        });
      } finally {
        await fixtureDb.close();
      }

      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'name': 'After workspace prune', 'ownerKey': 'member-a'},
      );
      final inspectDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final count = await inspectDb.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_record_revision_history',
        );
        expect(count.single['row_count'], 10000);
      } finally {
        await inspectDb.close();
      }
      expect((await readHistory()).first.currentRevision, updated.revision);
    },
    // Real SQLite and password verification exceeded the default 30s budget.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'backup restore preserves history and S020 pending marker after reauthentication',
    () async {
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: {'name': 'Pending business record', 'ownerKey': 'member-a'},
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'name': 'Pending business record updated'},
      );
      final originalHistory = await readHistory();
      expect(originalHistory, hasLength(2));
      final sourceEvents = originalHistory
          .map((entry) => entry.revisionId)
          .toSet();

      // Keep an ordinary local record to verify history through the restored
      // authenticated service. Pending Host records must remain inaccessible
      // from standalone mode, even though backup preserves their bytes.
      const localRecordId = '04700000-0000-4000-8000-000000000002';
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: localRecordId,
        scope: _scope,
        values: {'name': 'Local history record', 'ownerKey': 'member-a'},
      );
      final localHistory = await readHistory(recordId: localRecordId);
      expect(localHistory, hasLength(1));
      await expectLater(
        store.markRecordPending(
          recordId: _recordId,
          scope: _scope,
          commandId: 's020-s047-pending-marker',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'HOST_OPERATION_DISABLED',
          ),
        ),
      );
      // The existing Host-compatible backup fixture uses this same mode.
      final hostStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: false,
        singleInstance: false,
        clock: () => now,
      );
      try {
        await hostStore.markRecordPending(
          recordId: _recordId,
          scope: _scope,
          commandId: 's020-s047-pending-marker',
        );
      } finally {
        await hostStore.close();
      }
      await expectLater(
        readHistory(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
      );

      final backupParent = Directory(p.join(temporary.path, 'backups'));
      final targetRoot = Directory(p.join(temporary.path, 'target'));
      await backupParent.create();
      await targetRoot.create();
      final attachments = await LocalRecordAttachmentService.open(
        records: store,
        factory: databaseFactoryFfiNoIsolate,
        root: Directory(p.join(sourceSupportPath, 'ventio_attachments')),
      );
      final backup =
          await LocalWorkspaceBackupService(
            factory: databaseFactoryFfiNoIsolate,
          ).create(
            records: store,
            attachments: attachments,
            destinationParent: backupParent,
            clock: () => now,
          );
      await attachments.close();
      await store.close();

      final restore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        spaceProbe: (_, _) async => true,
      );
      await restore.preflight(
        backup: backup.directory,
        supportDirectory: targetRoot,
      );
      await restore.restore(
        backup: backup.directory,
        supportDirectory: targetRoot,
      );
      final restoredPath = p.join(targetRoot.path, 'ventio_extensions.sqlite3');
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        clock: () => now,
      );
      history = LocalRecordRevisionHistoryService(store);
      expect(await store.requiresLocalOwnerReauthentication(), isTrue);
      await expectLater(
        readHistory(recordId: localRecordId),
        throwsA(isA<ExtensionStoreException>()),
      );
      await store.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'S047 Restored Owner',
        username: 's047-restored-owner',
        password: 'S047-Restored-Owner-2026!',
      );
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        clock: () => now,
      );
      history = LocalRecordRevisionHistoryService(store);
      await store.authenticateLocalOwner(
        username: 's047-restored-owner',
        password: 'S047-Restored-Owner-2026!',
      );
      expect(await store.requiresLocalOwnerReauthentication(), isFalse);
      final restoredHistory = await readHistory(recordId: localRecordId);
      expect(
        restoredHistory.map((entry) => entry.revisionId),
        orderedEquals(localHistory.map((entry) => entry.revisionId)),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
        ),
        isNull,
      );
      await expectLater(
        readHistory(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
      );
      // Inspect the restored synthetic database, not the standalone API,
      // to prove the pending marker AND its original history survived.
      final restoredDb = await databaseFactoryFfiNoIsolate.openDatabase(
        restoredPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final pending = await restoredDb.query(
          localRecordsTableName,
          columns: ['pending_command_id', 'authority_state'],
          where: 'record_id = ?',
          whereArgs: [_recordId],
        );
        expect(pending, hasLength(1));
        expect(
          pending.single['pending_command_id'],
          's020-s047-pending-marker',
        );
        expect(pending.single['authority_state'], 'PENDING');
        final revisions = await restoredDb.query(
          'local_record_revision_history',
          columns: ['revision_id'],
          where: 'record_id = ? AND module_id = ? AND doctype_name = ?',
          whereArgs: [_recordId, _moduleId, 'Asset'],
        );
        expect(
          revisions.map((row) => row['revision_id']).toSet(),
          sourceEvents,
        );
      } finally {
        await restoredDb.close();
      }
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
