import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage029_rollback';
const _scope = RecordScope(
  organizationId: 'rollback-org',
  companyId: 'rollback-company',
  branchId: 'rollback-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage029_rollback.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage029_rollback.asset.read',
    'create': 'extension.com_example_stage029_rollback.asset.create',
    'update': 'extension.com_example_stage029_rollback.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage029_rollback.asset.name',
    },
    {
      'name': 'quantity',
      'type': 'decimal',
      'required': true,
      'precision': 2,
      'default': 2,
      'label': 'Quantity',
      'labelKey': 'extension.com_example_stage029_rollback.asset.quantity',
    },
    {
      'name': 'total',
      'type': 'decimal',
      'required': true,
      'precision': 2,
      'readOnly': true,
      'calculation': {
        'type': 'expression',
        'version': 1,
        'expression': {
          'op': 'add',
          'left': {'op': 'field', 'name': 'quantity'},
          'right': {'op': 'field', 'name': 'quantity'},
        },
        'rounding': 'reject',
      },
      'label': 'Total',
      'labelKey': 'extension.com_example_stage029_rollback.asset.total',
    },
  ],
  'ui': {
    'listColumns': ['name', 'total'],
    'formFields': ['name', 'quantity', 'total'],
    'detailFields': ['name', 'quantity', 'total'],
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

Map<String, dynamic> _update(Map<String, dynamic> package) {
  final updated = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(package)) as Map,
  )..remove('packageSha256');
  final manifest = updated['manifest'] as Map<String, dynamic>
    ..['version'] = '0.2.0';
  final type = (updated['docTypes'] as List).single as Map<String, dynamic>
    ..['schemaVersion'] = 2;
  final fields = (type['fields'] as List).cast<Map<String, dynamic>>();
  final name = fields.singleWhere((field) => field['name'] == 'name');
  name
    ..['name'] = 'title'
    ..['label'] = 'Title'
    ..['labelKey'] = 'extension.com_example_stage029_rollback.asset.title';
  fields.singleWhere((field) => field['name'] == 'total')['calculation'] = {
    'type': 'expression',
    'version': 1,
    'expression': {
      'op': 'multiply',
      'left': {'op': 'field', 'name': 'quantity'},
      'right': {'op': 'literal', 'value': '3'},
    },
    'rounding': 'reject',
  };
  type['migrations'] = [
    {
      'fromVersion': 1,
      'toVersion': 2,
      'steps': [
        {'op': 'renameField', 'from': 'name', 'to': 'title'},
      ],
    },
  ];
  (type['ui'] as Map<String, dynamic>)
    ..['listColumns'] = ['title', 'total']
    ..['formFields'] = ['title', 'quantity', 'total']
    ..['detailFields'] = ['title', 'quantity', 'total'];
  (updated['englishCatalog']
          as Map<
            String,
            dynamic
          >)['extension.com_example_stage029_rollback.asset.title'] =
      'Title';
  manifest['docTypes'] = ['Asset'];
  return _seal(updated);
}

void main() {
  late Directory directory;
  late String databasePath;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: false,
    );
  }

  Future<String> updateToV2() async {
    final package = _update(await store.exportLocalPackage(_moduleId));
    await store.disable(_moduleId);
    await store.installLocalPackage(package);
    return (await store.getLatestUpdateRecoveryPoint(_moduleId))!.recoveryId;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage029_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
    await openStore();
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: 'Rollback fixture.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Workshop press'},
      recordId: 'asset-1',
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'reversible fixture restores version, schema, records and state',
    () async {
      final recoveryId = await updateToV2();
      final afterUpdate = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      ))!;
      expect(afterUpdate.values['total'], 6);
      final preview = await store.previewLocalExtensionRollback(
        _moduleId,
        recoveryId: recoveryId,
      );
      expect(preview.canRollback, isTrue);
      expect(preview.hasWritesSinceUpdate, isFalse);
      await store.rollbackLocalExtensionUpdate(
        _moduleId,
        recoveryId: recoveryId,
      );
      expect((await store.getExtension(_moduleId))!.version, '0.1.0');
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );
      expect((await store.listDocTypes(_moduleId)).single['schemaVersion'], 1);
      await store.activate(_moduleId);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-1',
          scope: _scope,
        ))!.values,
        {'name': 'Workshop press', 'quantity': 2, 'total': 4},
      );
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNull);
    },
  );

  test('post-update writes block rollback and remain intact', () async {
    final recoveryId = await updateToV2();
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'title': 'New after update'},
      recordId: 'asset-2',
    );
    final preview = await store.previewLocalExtensionRollback(
      _moduleId,
      recoveryId: recoveryId,
    );
    expect(preview.canRollback, isFalse);
    expect(preview.hasWritesSinceUpdate, isTrue);
    expect(
      preview.blockingReasons,
      contains('POST_UPDATE_CHANGES_REQUIRE_BACKUP'),
    );
    await expectLater(
      store.rollbackLocalExtensionUpdate(_moduleId, recoveryId: recoveryId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'POST_UPDATE_CHANGES_REQUIRE_BACKUP',
        ),
      ),
    );
    expect((await store.getExtension(_moduleId))!.version, '0.2.0');
    expect(
      (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-2',
        scope: _scope,
      ))!.values,
      {'title': 'New after update', 'quantity': 2, 'total': 6},
    );
  });

  testWidgets('details UI explains and confirms the safe loss window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await updateToV2();
    await tester.pumpWidget(
      MaterialApp(
        home: ExtensionDetailsPage(
          store: store,
          moduleId: _moduleId,
          scope: _scope,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update rollback'), findsOneWidget);
    expect(find.textContaining('changed after the update'), findsOneWidget);
    await tester.tap(find.text('Restore prior version'));
    await tester.pumpAndSettle();
    expect(find.text('Roll back application update?'), findsOneWidget);
    expect(find.textContaining('saved records and schema'), findsOneWidget);
    await tester.tap(find.text('Restore prior version and data'));
    await tester.pumpAndSettle();
    expect((await store.getExtension(_moduleId))!.version, '0.1.0');
    expect(tester.takeException(), isNull);
  });

  test('missing and corrupt recovery points fail closed', () async {
    await expectLater(
      store.rollbackLocalExtensionUpdate(_moduleId, recoveryId: 'missing'),
      throwsA(isA<ExtensionStoreException>()),
    );
    final recoveryId = await updateToV2();
    final injector = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await injector.update(
        'local_extension_update_recovery_points',
        {'snapshot_json': '{}'},
        where: 'recovery_id = ?',
        whereArgs: [recoveryId],
      );
    } finally {
      await injector.close();
    }
    await expectLater(
      store.previewLocalExtensionRollback(_moduleId, recoveryId: recoveryId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'UPDATE_RECOVERY_INTEGRITY_FAILED',
        ),
      ),
    );
  });

  test('interrupted rollback is atomic and can be retried', () async {
    final recoveryId = await updateToV2();
    final injector = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await injector.execute('''
        CREATE TRIGGER stage029_abort_rollback
        BEFORE UPDATE OF version ON local_extensions
        WHEN NEW.module_id = '$_moduleId'
        BEGIN SELECT RAISE(ABORT, 'injected rollback interruption'); END
      ''');
      await expectLater(
        store.rollbackLocalExtensionUpdate(_moduleId, recoveryId: recoveryId),
        throwsA(isA<Object>()),
      );
      expect((await store.getExtension(_moduleId))!.version, '0.2.0');
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNotNull);
      await injector.execute('DROP TRIGGER stage029_abort_rollback');
    } finally {
      await injector.close();
    }
    await store.rollbackLocalExtensionUpdate(_moduleId, recoveryId: recoveryId);
    expect((await store.getExtension(_moduleId))!.version, '0.1.0');
  });
}
