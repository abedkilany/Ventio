import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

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
      final firstId = originalRows[0][childRowIdentityKey] as String;
      final secondId = originalRows[1][childRowIdentityKey] as String;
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
      expect(rows.map((row) => row[childRowIdentityKey]), [firstId, secondId]);

      final updated = await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        expectedRevision: reopened.revision,
        values: {
          'title': 'Reordered',
          'lines': [
            {...Map<String, dynamic>.from(rows[1] as Map), 'quantity': 3},
            {...Map<String, dynamic>.from(rows[0] as Map), 'item': 'A updated'},
            {'item': 'C', 'quantity': 1},
          ],
        },
      );
      final updatedRows = updated.values['lines'] as List;
      expect(updatedRows[0][childRowIdentityKey], secondId);
      expect(updatedRows[1][childRowIdentityKey], firstId);
      expect(
        updatedRows[2][childRowIdentityKey],
        isNot(anyOf(firstId, secondId)),
      );
      expect(updatedRows.map((row) => row['item']), ['B', 'A updated', 'C']);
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
    final identities = migratedRows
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
    expect(
      (reopened.values['lines'] as List).map((row) => row[childRowIdentityKey]),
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
    final firstChild = (first.values['lines'] as List).single;
    await expectLater(
      store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-forged',
        values: {
          'title': 'Forged',
          'lines': [Map<String, dynamic>.from(firstChild)],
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
          'lines': [Map<String, dynamic>.from(firstChild)],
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
      expect(
        (full.values['lines'] as List)
            .map((row) => row[childRowIdentityKey])
            .toSet(),
        hasLength(maxRowsPerTableField),
      );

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
        throwsA(isA<ExtensionStoreException>()),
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
