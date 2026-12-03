import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _module = 'com.example.child_identity';
const _password = 'Child-table-owner-password-2026!';
const _scope = RecordScope(
  organizationId: 'child-org',
  companyId: 'child-company',
  branchId: 'child-branch',
);

Map<String, Object?> _definition() => {
  'name': 'Order',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_child_identity.order.title',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': 'extension.com_example_child_identity.order.lines',
      'childDocType': {
        'name': 'OrderLine',
        'label': 'Order line',
        'labelKey': 'extension.com_example_child_identity.order.line',
        'fields': [
          {
            'name': 'item',
            'type': 'text',
            'required': true,
            'maxLength': 60,
            'label': 'Item',
            'labelKey': 'extension.com_example_child_identity.order.item',
          },
          {
            'name': 'quantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Quantity',
            'labelKey': 'extension.com_example_child_identity.order.quantity',
          },
        ],
      },
    },
  ],
  'permissions': {
    'read': 'extension.com_example_child_identity.order.read',
    'create': 'extension.com_example_child_identity.order.create',
    'update': 'extension.com_example_child_identity.order.update',
    'delete': 'extension.com_example_child_identity.order.delete',
  },
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'lines'],
    'detailFields': ['title', 'lines'],
  },
  'label': 'Order',
  'labelKey': 'extension.com_example_child_identity.order.label',
};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String path;
  late LocalExtensionStore store;

  Future<LocalExtensionStore> open() => LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );

  Future<void> setup() async {
    await store.createLocalWorkspace(
      workspaceName: 'Child table test workspace',
      ownerDisplayName: 'Test owner',
      username: 'child-owner',
      password: _password,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Child identity fixture',
      description: '',
    );
    await store.saveDocType(_definition());
    await store.activate(_module);
  }

  Future<Map<String, dynamic>> storedValues(String recordId) async {
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final row = (await database.query(
        'local_extension_records',
        columns: const ['data_json'],
        where: 'record_id = ?',
        whereArgs: [recordId],
      )).single;
      return Map<String, dynamic>.from(
        jsonDecode(row['data_json']! as String) as Map,
      );
    } finally {
      await database.close();
    }
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s011-child-');
    path = '${temp.path}/workspace.sqlite3';
    store = await open();
  });

  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test(
    'owned child IDs survive reorder, edit, reopen, and parent update',
    () async {
      await setup();
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-1',
        values: {
          'title': 'Initial',
          'lines': [
            {'item': 'A', 'quantity': 1},
            {'item': 'B', 'quantity': 2},
          ],
        },
      );
      final originalRows = created.values['lines'] as List;
      expect(
        originalRows.every(
          (row) => !(row as Map).containsKey(childRowIdentityKey),
        ),
        isTrue,
      );
      final persistedOriginalRows =
          ((await storedValues(created.recordId))['lines'] as List)
              .cast<Map>();
      final firstId = persistedOriginalRows[0][childRowIdentityKey] as String;
      final secondId = persistedOriginalRows[1][childRowIdentityKey] as String;
      final localId = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(firstId, matches(localId));
      expect(secondId, matches(localId));
      expect(secondId, isNot(firstId));

      await store.close();
      store = await open();
      await store.authenticateLocalOwner(
        username: 'child-owner',
        password: _password,
      );
      final reopened = (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      final rows = reopened.values['lines'] as List;
      expect(
        rows.every((row) => !(row as Map).containsKey(childRowIdentityKey)),
        isTrue,
      );
      expect(
        ((await storedValues(reopened.recordId))['lines'] as List)
            .map((row) => (row as Map)[childRowIdentityKey]),
        [firstId, secondId],
      );

      final updated = await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        expectedRevision: reopened.revision,
        values: {
          'title': 'Reordered',
          'lines': [
            {
              ...Map<String, dynamic>.from(rows[1] as Map),
              childRowIdentityKey: secondId,
              'quantity': 3,
            },
            {
              ...Map<String, dynamic>.from(rows[0] as Map),
              childRowIdentityKey: firstId,
              'item': 'A updated',
            },
            {'item': 'C', 'quantity': 1},
          ],
        },
      );
      final updatedRows = updated.values['lines'] as List;
      expect(
        updatedRows.every(
          (row) => !(row as Map).containsKey(childRowIdentityKey),
        ),
        isTrue,
      );
      expect(updatedRows.map((row) => row['item']), ['B', 'A updated', 'C']);
      final persistedUpdatedRows =
          ((await storedValues(updated.recordId))['lines'] as List)
              .cast<Map>();
      final updatedIds = persistedUpdatedRows
          .map((row) => row[childRowIdentityKey] as String)
          .toList();
      expect(updatedIds.take(2), [secondId, firstId]);
      expect(updatedIds[2], matches(localId));
      expect(updatedIds[2], isNot(anyOf(firstId, secondId)));
    },
  );

  test('invalid child update rolls back parent and child values', () async {
    await setup();
    final created = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
      recordId: 'order-rollback',
      values: {
        'title': 'Keep this',
        'lines': [
          {'item': 'A', 'quantity': 1},
        ],
      },
    );
    final before = created.values['lines'];
    await expectLater(
      store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-rollback',
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'title': 'Must roll back',
          'lines': [
            {
              ...Map<String, dynamic>.from((before as List).single as Map),
              'quantity': 0,
            },
          ],
        },
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    final persisted = (await store.getRecord(
      moduleId: _module,
      docTypeName: 'Order',
      recordId: 'order-rollback',
      scope: _scope,
    ))!;
    expect(persisted.revision, created.revision);
    expect(persisted.values['title'], 'Keep this');
    expect(persisted.values['lines'], before);
  });

  test(
    'field projection hides child identities and a denied nested patch is atomic',
    () async {
      await setup();
      const memberPassword = 'S011-Child-Member-Password-2026!';
      final memberUser = await store.createLocalUser(
        username: 's011-child-member',
        displayName: 'Child member',
        password: memberPassword,
      );
      final memberRole = await store.createLocalRole(name: 'S011 Child Member');
      await store.assignLocalRole(
        userId: memberUser.userId,
        roleId: memberRole.roleId,
      );
      for (final operation in ['read', 'update']) {
        await store.setLocalRolePermission(
          roleId: memberRole.roleId,
          permission: 'platform.records.$operation',
          effect: LocalPermissionEffect.allow,
        );
      }
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'field-projected-order',
        values: {
          'title': 'Original title',
          'lines': [
            {'item': 'Original item', 'quantity': 4},
          ],
        },
      );
      final originalLine = (created.values['lines'] as List).single as Map;
      expect(originalLine, isNot(contains(childRowIdentityKey)));
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      final memberIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 'child-owner',
        password: _password,
      );
      await memberIdentity.authenticateLocalUser(
        username: 's011-child-member',
        password: memberPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      final memberSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: memberIdentity,
      );
      final rowPolicies = LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final operation in ['read', 'update']) {
        await rowPolicies.setPolicy(
          roleId: memberRole.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          operation: operation,
          effect: 'ALLOW',
          predicate: {'op': 'true'},
        );
      }
      final fieldPolicies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final (fieldPath, operation) in [
        ('title', 'read'),
        ('lines', 'read'),
        ('lines.item', 'read'),
        ('title', 'update'),
        ('lines', 'update'),
        ('lines.item', 'update'),
      ]) {
        await fieldPolicies.setPolicy(
          roleId: memberRole.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          fieldPath: fieldPath,
          operation: operation,
          effect: 'ALLOW',
        );
      }
      final memberRecords = LocalRecordRepository(
        transactions: transactions,
        identity: memberIdentity,
        identityIds: memberIdentity,
        schema: memberSchema,
        permissions: LocalRecordPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        fieldPermissions: LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        enforceLocalIdentity: true,
        numbering: LocalNumberingRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
          clock: DateTime.now,
        ),
        clock: DateTime.now,
      );

      final projected = await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      );
      expect(projected!.values, {
        'title': 'Original title',
        'lines': [
          {'item': 'Original item'},
        ],
      });
      expect(
        (projected.values['lines'] as List).single,
        isNot(contains(childRowIdentityKey)),
        reason:
            'Child row identities are store-owned metadata, not readable fields.',
      );
      final rawBefore = (await database.query(
        'local_extension_records',
        where: 'record_id = ?',
        whereArgs: [created.recordId],
      )).single;
      final originalValues =
          jsonDecode(rawBefore['data_json']! as String) as Map;
      final originalStoredLine =
          (originalValues['lines'] as List).single as Map;
      final originalIdentity =
          originalStoredLine[childRowIdentityKey] as String;

      await expectLater(
        memberRecords.updateRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: {
            'title': 'Must roll back',
            'lines': [
              {'item': 'Forged child edit', 'quantity': 5},
            ],
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      final rawAfterDenied = (await database.query(
        'local_extension_records',
        where: 'record_id = ?',
        whereArgs: [created.recordId],
      )).single;
      expect(rawAfterDenied, rawBefore);

      final partial = await memberRecords.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'title': 'Safe partial patch'},
      );
      expect(partial.values['title'], 'Safe partial patch');
      expect(partial.values['lines'], [
        {'item': 'Original item'},
      ]);
      final rawAfterPartial = (await database.query(
        'local_extension_records',
        where: 'record_id = ?',
        whereArgs: [created.recordId],
      )).single;
      final persistedValues =
          jsonDecode(rawAfterPartial['data_json']! as String) as Map;
      final persistedLine = (persistedValues['lines'] as List).single as Map;
      expect(persistedLine['quantity'], 4);
      expect(persistedLine[childRowIdentityKey], originalIdentity);

      ownerIdentity.signOutLocalOwner();
      memberIdentity.signOutLocalOwner();
      await transactions.close();
    },
  );

  test('v19 local child rows receive stable IDs during upgrade', () async {
    await setup();
    final created = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
      recordId: 'legacy-order',
      values: {
        'title': 'Legacy order',
        'lines': [
          {'item': 'A', 'quantity': 2},
          {'item': 'B', 'quantity': 4},
        ],
      },
    );
    await store.close();

    final historical = await databaseFactoryFfi.openDatabase(path);
    final legacyValues = Map<String, dynamic>.from(created.values)
      ..['lines'] = (created.values['lines'] as List).map((row) {
        final copy = Map<String, dynamic>.from(row as Map)
          ..remove(childRowIdentityKey);
        return copy;
      }).toList();
    await historical.update(
      'local_extension_records',
      {'data_json': jsonEncode(legacyValues)},
      where: 'record_id = ?',
      whereArgs: ['legacy-order'],
    );
    // This fixture models the v19 local_extensions shape. Merely lowering
    // user_version on a current database leaves later columns in place and is
    // not a valid historical migration test.
    await historical.execute('PRAGMA foreign_keys = OFF');
    await historical.execute('''
      CREATE TABLE local_extensions_v19 (
        module_id TEXT PRIMARY KEY NOT NULL,
        display_name TEXT NOT NULL,
        description TEXT NOT NULL,
        version TEXT NOT NULL,
        dependencies_json TEXT NOT NULL DEFAULT '{}',
        reports_json TEXT NOT NULL DEFAULT '[]',
        print_formats_json TEXT NOT NULL DEFAULT '[]',
        installed_bundle_json TEXT,
        state TEXT NOT NULL CHECK (state IN ('DRAFT', 'ACTIVE_LOCAL', 'DISABLED_LOCAL')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL
      )
    ''');
    await historical.execute('''
      INSERT INTO local_extensions_v19 (
        module_id, display_name, description, version, dependencies_json,
        reports_json, print_formats_json, installed_bundle_json, state,
        created_at_utc, updated_at_utc
      )
      SELECT module_id, display_name, description, version, dependencies_json,
        reports_json, print_formats_json, installed_bundle_json, state,
        created_at_utc, updated_at_utc
      FROM local_extensions
    ''');
    await historical.execute('DROP TABLE local_extensions');
    await historical.execute(
      'ALTER TABLE local_extensions_v19 RENAME TO local_extensions',
    );
    await historical.execute('PRAGMA foreign_keys = ON');
    await historical.execute('PRAGMA user_version = 19');
    await historical.close();

    store = await open();
    await store.authenticateLocalOwner(
      username: 'child-owner',
      password: _password,
    );
    final migrated = (await store.getRecord(
      moduleId: _module,
      docTypeName: 'Order',
      recordId: 'legacy-order',
      scope: _scope,
    ))!;
    final migratedRows = migrated.values['lines'] as List;
    expect(
      migratedRows.every(
        (row) => !(row as Map).containsKey(childRowIdentityKey),
      ),
      isTrue,
    );
    final persistedMigratedRows =
        ((await storedValues(migrated.recordId))['lines'] as List).cast<Map>();
    final identities = persistedMigratedRows
        .map((row) => row[childRowIdentityKey] as String)
        .toList();
    expect(identities.toSet(), hasLength(2));
    expect(identities.every((id) => id.isNotEmpty), isTrue);
    await store.close();
    store = await open();
    await store.authenticateLocalOwner(
      username: 'child-owner',
      password: _password,
    );
    final reopened = (await store.getRecord(
      moduleId: _module,
      docTypeName: 'Order',
      recordId: 'legacy-order',
      scope: _scope,
    ))!;
    final reopenedRows = reopened.values['lines'] as List;
    expect(
      reopenedRows.every(
        (row) => !(row as Map).containsKey(childRowIdentityKey),
      ),
      isTrue,
    );
    expect(
      ((await storedValues(reopened.recordId))['lines'] as List).map(
        (row) => (row as Map)[childRowIdentityKey],
      ),
      identities,
    );
  });

  test('child IDs cannot be supplied or transferred across parents', () async {
    await setup();
    final first = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
      recordId: 'order-first',
      values: {
        'title': 'First',
        'lines': [
          {'item': 'A', 'quantity': 1},
        ],
      },
    );
    final firstChild = Map<String, dynamic>.from(
      (first.values['lines'] as List).single as Map,
    );
    expect(firstChild, isNot(contains(childRowIdentityKey)));
    final storedFirstRows =
        (await storedValues(first.recordId))['lines'] as List;
    final firstIdentity =
        ((storedFirstRows.single as Map)[childRowIdentityKey] as String);
    final transferredChild = {
      ...firstChild,
      childRowIdentityKey: firstIdentity,
    };
    await expectLater(
      store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-forged',
        values: {
          'title': 'Forged',
          'lines': [transferredChild],
        },
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    final second = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
      recordId: 'order-second',
      values: {
        'title': 'Second',
        'lines': [
          {'item': 'B', 'quantity': 1},
        ],
      },
    );
    final secondRows = second.values['lines'] as List;
    await expectLater(
      store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-second',
        scope: _scope,
        expectedRevision: second.revision,
        values: {
          'lines': [transferredChild],
        },
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    expect(
      (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-second',
        scope: _scope,
      ))!.values['lines'],
      secondRows,
    );
  });

  test(
    'empty and maximum bounded child lists persist; oversized input fails',
    () async {
      await setup();
      final empty = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'empty-order',
        values: const {'title': 'Empty', 'lines': []},
      );
      expect(empty.values['lines'], isEmpty);

      final rows = List<Map<String, Object?>>.generate(
        maxRowsPerTableField,
        (index) => {'item': 'Item $index', 'quantity': 1},
      );
      final full = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'full-order',
        values: {'title': 'Full', 'lines': rows},
      );
      expect(full.values['lines'], hasLength(maxRowsPerTableField));
      final persistedRows =
          ((await storedValues(full.recordId))['lines'] as List).cast<Map>();
      final identities = persistedRows
          .map((row) => row[childRowIdentityKey])
          .toList();
      expect(identities, everyElement(isA<String>()));
      expect(identities.toSet(), hasLength(maxRowsPerTableField));

      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Order',
          scope: _scope,
          recordId: 'too-large-order',
          values: {
            'title': 'Too large',
            'lines': [
              ...rows,
              {'item': 'Overflow', 'quantity': 1},
            ],
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_CALCULATION',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 'too-large-order',
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'parent soft deletion keeps child ownership inside the parent record',
    () async {
      await setup();
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'owned-order',
        values: {
          'title': 'Owned rows',
          'lines': [
            {'item': 'Owned line', 'quantity': 1},
          ],
        },
      );
      await store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'owned-order',
        scope: _scope,
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 'owned-order',
          scope: _scope,
        ),
        isNull,
      );
      expect(
        await store.listRecords(
          moduleId: _module,
          docTypeName: 'Order',
          scope: _scope,
        ),
        isEmpty,
      );
    },
  );
}
