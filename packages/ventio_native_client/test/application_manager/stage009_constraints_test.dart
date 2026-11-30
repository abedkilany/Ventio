import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _module = 'com.example.constraints';
const _scope = RecordScope(
  organizationId: 'org',
  companyId: 'co',
  branchId: 'br',
);
const _otherScope = RecordScope(
  organizationId: 'org',
  companyId: 'other',
  branchId: 'br',
);

Map<String, Object?> _field(
  String name, {
  String type = 'text',
  String? target,
}) => {
  'name': name,
  'type': type,
  'required': false,
  'label': name,
  'labelKey': 'extension.constraints.field.$name',
  if (type == 'text') 'maxLength': 80,
  'referenceTo': ?target,
};

Map<String, Object?> _tableFieldWithReference(String target) => {
  ..._field('lines', type: 'table'),
  'childDocType': {
    'name': 'Line',
    'label': 'Line',
    'labelKey': 'extension.constraints.child.line',
    'fields': [_field('parent', type: 'reference', target: target)],
  },
};

Map<String, Object?> _type(
  String name,
  List<Map<String, Object?>> fields, {
  int version = 1,
  List<Map<String, Object?>> constraints = const [],
}) {
  final names = fields.map((f) => f['name'] as String).toList();
  const permission = 'extension.com_example_constraints';
  return {
    'name': name,
    'moduleId': _module,
    'schemaVersion': version,
    'kind': 'operational',
    'operations': ['read', 'create', 'update', 'delete'],
    'fields': fields,
    'uniqueConstraints': constraints,
    'permissions': {
      'read': '$permission.${name.toLowerCase()}.read',
      'create': '$permission.${name.toLowerCase()}.create',
      'update': '$permission.${name.toLowerCase()}.update',
      'delete': '$permission.${name.toLowerCase()}.delete',
    },
    'ui': {'listColumns': names.take(2).toList(), 'formFields': names},
    'label': name,
    'labelKey': 'extension.constraints.doctype.${name.toLowerCase()}',
  };
}

Map<String, Object?> _unique(
  String id,
  List<String> fields, {
  String collation = 'unicode_ci',
}) => {
  'id': id,
  'fields': fields,
  'collation': collation,
  'nullsDistinct': true,
};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String path;
  late LocalExtensionStore store;
  Future<LocalExtensionStore> open({
    bool singleInstance = true,
    bool enforceLocalIdentity = false,
  }) => LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: path,
    singleInstance: singleInstance,
    enforceLocalIdentity: enforceLocalIdentity,
  );
  Future<void> setup(List<Map<String, Object?>> types) async {
    await store.createExtension(
      moduleId: _module,
      displayName: 'Constraints',
      description: '',
    );
    for (final type in types) {
      await store.saveDocType(type);
    }
    await store.activate(_module);
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s009-');
    path = '${temp.path}/records.sqlite3';
    store = await open();
  });
  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test(
    'unique and composite constraints enforce case, null and sanitized failures',
    () async {
      final type = _type(
        'Item',
        [_field('name'), _field('region')],
        constraints: [
          _unique('name', ['name']),
          _unique('region-name', ['region', 'name']),
        ],
      );
      final composite = _type(
        'Composite',
        [_field('code'), _field('region')],
        constraints: [
          _unique('code-region', ['code', 'region'], collation: 'binary'),
        ],
      );
      await setup([type, composite]);
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'one',
        values: {'name': 'Alpha', 'region': 'north'},
      );
      await store.close();
      store = await open();
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'two',
        values: {'name': 'Beta', 'region': 'south'},
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Item',
          scope: _scope,
          recordId: 'duplicate',
          values: {'name': '  ALPHA ', 'region': 'south'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (e) => e.message,
            'safe message',
            isNot(contains('alpha')),
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Item',
          recordId: 'duplicate',
          scope: _scope,
        ),
        isNull,
      );
      await expectLater(
        store.updateRecord(
          moduleId: _module,
          docTypeName: 'Item',
          recordId: 'two',
          scope: _scope,
          expectedRevision: 1,
          values: {'name': 'alpha'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await store.getRecord(
          moduleId: _module,
          docTypeName: 'Item',
          recordId: 'two',
          scope: _scope,
        ))!.values['name'],
        'Beta',
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Composite',
        scope: _scope,
        recordId: 'comp-a',
        values: {'code': 'X', 'region': 'north'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Composite',
        scope: _scope,
        recordId: 'comp-b',
        values: {'code': 'X', 'region': 'south'},
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Composite',
          scope: _scope,
          recordId: 'comp-c',
          values: {'code': 'X', 'region': 'north'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'null-a',
        values: {'name': null, 'region': 'north'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'null-b',
        values: {'name': null, 'region': 'north'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'empty',
        values: {'name': '', 'region': 'east'},
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Item',
          scope: _scope,
          recordId: 'trimmed-empty',
          values: {'name': '   ', 'region': 'west'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _otherScope,
        recordId: 'other-scope',
        values: {'name': 'alpha', 'region': 'north'},
      );
    },
  );

  test(
    'conflicting updates and independent concurrent creates cannot both commit',
    () async {
      await setup([
        _type(
          'Item',
          [_field('name')],
          constraints: [
            _unique('name', ['name']),
          ],
        ),
      ]);
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'one',
        values: {'name': 'A'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'two',
        values: {'name': 'B'},
      );
      await expectLater(
        store.updateRecord(
          moduleId: _module,
          docTypeName: 'Item',
          recordId: 'two',
          scope: _scope,
          expectedRevision: 1,
          values: {'name': 'A'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final second = await open(singleInstance: false);
      Future<ExtensionStoreException?> attemptCreate(
        LocalExtensionStore target,
        String recordId,
      ) async {
        try {
          await target.createRecord(
            moduleId: _module,
            docTypeName: 'Item',
            scope: _scope,
            recordId: recordId,
            values: {'name': 'race'},
          );
          return null;
        } on ExtensionStoreException catch (error) {
          return error;
        }
      }

      final results = await Future.wait([
        attemptCreate(store, 'race-a'),
        attemptCreate(second, 'race-b'),
      ]);
      expect(results.where((error) => error == null), hasLength(1));
      final rejected = results.whereType<ExtensionStoreException>();
      expect(rejected, hasLength(1));
      expect(rejected.single.code, 'UNIQUE_CONSTRAINT_VIOLATION');
      final persisted = await store.listRecords(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        limit: 10,
      );
      expect(
        persisted.where((record) => record.values['name'] == 'race'),
        hasLength(1),
      );
      await second.close();
    },
  );

  test(
    'references enforce target type, exact scope and prevent target deletion',
    () async {
      await setup([
        _type('Parent', [_field('name')]),
        _type('Child', [_field('parent', type: 'reference', target: 'Parent')]),
      ]);
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Parent',
        scope: _scope,
        recordId: 'deleted-parent',
        values: {'name': 'Gone'},
      );
      await store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Parent',
        recordId: 'deleted-parent',
        scope: _scope,
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Child',
          scope: _scope,
          recordId: 'deleted-target-ref',
          values: {'parent': 'deleted-parent'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'reference error code',
            'INVALID_REFERENCE',
          ),
        ),
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Parent',
        scope: _scope,
        recordId: 'parent',
        values: {'name': 'P'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Child',
        scope: _scope,
        recordId: 'child',
        values: {'parent': 'parent'},
      );
      await expectLater(
        store.deleteLocalRecord(
          moduleId: _module,
          docTypeName: 'Parent',
          recordId: 'parent',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Child',
          scope: _otherScope,
          recordId: 'cross',
          values: {'parent': 'parent'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test('deletion scans references in typed child rows', () async {
    await setup([
      _type('Parent', [_field('name')]),
      _type('Child', [_tableFieldWithReference('Parent')]),
    ]);
    await store.createRecord(
      moduleId: _module,
      docTypeName: 'Parent',
      scope: _scope,
      recordId: 'deleted-parent',
      values: {'name': 'Gone'},
    );
    await store.deleteLocalRecord(
      moduleId: _module,
      docTypeName: 'Parent',
      recordId: 'deleted-parent',
      scope: _scope,
    );
    await expectLater(
      store.createRecord(
        moduleId: _module,
        docTypeName: 'Child',
        scope: _scope,
        recordId: 'deleted-child-reference',
        values: {
          'lines': [
            {'parent': 'deleted-parent'},
          ],
        },
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'reference error code',
          'INVALID_REFERENCE',
        ),
      ),
    );
    await store.createRecord(
      moduleId: _module,
      docTypeName: 'Parent',
      scope: _scope,
      recordId: 'parent',
      values: {'name': 'P'},
    );
    await store.createRecord(
      moduleId: _module,
      docTypeName: 'Child',
      scope: _scope,
      recordId: 'child',
      values: {
        'lines': [
          {'parent': 'parent'},
        ],
      },
    );

    await expectLater(
      store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Parent',
        recordId: 'parent',
        scope: _scope,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'reference error code',
          'REFERENCE_IN_USE',
        ),
      ),
    );
  });

  test(
    'application service route cannot bypass standalone unique checks',
    () async {
      await store.close();
      store = await open(enforceLocalIdentity: true);
      await store.createLocalWorkspace(
        workspaceName: 'Disposable S009 Workspace',
        ownerDisplayName: 'Test Owner',
        username: 's009-owner',
        password: 'Synthetic test password 2026!',
      );
      await setup([
        _type(
          'Item',
          [_field('name')],
          constraints: [
            _unique('name', ['name']),
          ],
        ),
      ]);
      final application = LocalApplicationService(store);
      await application.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'service-one',
        values: {'name': 'A'},
      );
      await expectLater(
        application.createRecord(
          moduleId: _module,
          docTypeName: 'Item',
          scope: _scope,
          recordId: 'service-duplicate',
          values: {'name': 'a'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'constraint error code',
            'UNIQUE_CONSTRAINT_VIOLATION',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Item',
          recordId: 'service-duplicate',
          scope: _scope,
        ),
        isNull,
      );
      await expectLater(
        store.applyHostRecord(
          moduleId: _module,
          docTypeName: 'Item',
          scope: _scope,
          recordId: 'host-write',
          revision: 1,
          values: {'name': 'Host'},
          updatedAtUtc: DateTime.utc(2026),
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'standalone Host gate',
            'HOST_OPERATION_DISABLED',
          ),
        ),
      );
    },
  );

  test(
    'schema upgrade with existing collisions rolls back metadata and activation',
    () async {
      final initial = _type('Item', [_field('name')]);
      await setup([initial]);
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'one',
        values: {'name': 'duplicate'},
      );
      await store.createRecord(
        moduleId: _module,
        docTypeName: 'Item',
        scope: _scope,
        recordId: 'two',
        values: {'name': 'DUPLICATE'},
      );
      await store.disable(_module);
      final constrained = _type(
        'Item',
        [_field('name')],
        version: 2,
        constraints: [
          _unique('name', ['name']),
        ],
      );
      await expectLater(
        store.saveDocType(constrained),
        throwsA(isA<ExtensionStoreException>()),
      );
      final saved = await store.listDocTypes(_module);
      expect(saved.single['schemaVersion'], 1);
      expect((await store.getExtension(_module))!.state.name, 'disabled');
      await store.close();
      store = await open();
      expect((await store.listDocTypes(_module)).single['schemaVersion'], 1);

      // Model a legacy/offline metadata install that bypassed the normal save
      // path; activation itself must still reject collisions transactionally.
      await store.close();
      final raw = await databaseFactoryFfi.openDatabase(path);
      await raw.update(
        'local_extension_doctypes',
        {'metadata_json': jsonEncode(constrained), 'schema_version': 2},
        where: 'module_id=? AND doctype_name=?',
        whereArgs: [_module, 'Item'],
      );
      await raw.close();
      store = await open();
      await expectLater(
        store.activate(_module),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect((await store.getExtension(_module))!.state.name, 'disabled');
      await store.close();
      store = await open();
      expect((await store.getExtension(_module))!.state.name, 'disabled');
    },
  );

  test(
    'invalid unique declarations are rejected before schema mutation',
    () async {
      await store.createExtension(
        moduleId: _module,
        displayName: 'Constraints',
        description: '',
      );
      final invalid = _type(
        'Item',
        [_field('name')],
        constraints: [
          _unique('unknown-field', ['missing']),
        ],
      );
      await expectLater(
        store.saveDocType(invalid),
        throwsA(isA<ContractError>()),
      );
      expect(await store.listDocTypes(_module), isEmpty);
    },
  );
}
