import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage028_updates';
const _scope = RecordScope(
  organizationId: 'updates-org',
  companyId: 'updates-company',
  branchId: 'updates-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage028_updates.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage028_updates.asset.read',
    'create': 'extension.com_example_stage028_updates.asset.create',
    'update': 'extension.com_example_stage028_updates.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage028_updates.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Map<String, dynamic> _renamedUpdate(Map<String, dynamic> package) {
  final update = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(package)) as Map,
  );
  update.remove('packageSha256');
  final manifest = update['manifest'] as Map<String, dynamic>;
  manifest['version'] = '0.2.0';
  final type = (update['docTypes'] as List).single as Map<String, dynamic>;
  type['schemaVersion'] = 2;
  final fields = (type['fields'] as List).cast<Map<String, dynamic>>();
  final name = fields.single;
  fields[0] = {
    ...name,
    'name': 'title',
    'label': 'Title',
    'labelKey': 'extension.com_example_stage028_updates.asset.title',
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
  final ui = type['ui'] as Map<String, dynamic>;
  ui['listColumns'] = ['title'];
  ui['formFields'] = ['title'];
  ui['detailFields'] = ['title'];
  (update['englishCatalog']
          as Map<
            String,
            dynamic
          >)['extension.com_example_stage028_updates.asset.title'] =
      'Title';
  return _seal(update);
}

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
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

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage028_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
    await openStore();
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: 'Locally managed assets.',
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
    'preflights and atomically upgrades populated data with a durable recovery point',
    () async {
      final v1 = await store.exportLocalPackage(_moduleId);
      final candidate = _renamedUpdate(v1);
      final activePreflight = await store.previewLocalPackageUpdate(candidate);
      expect(activePreflight.canInstall, isFalse);
      expect(
        activePreflight.blockingReasons,
        contains(startsWith('DISABLE_BEFORE_UPDATE')),
      );

      await store.disable(_moduleId);
      final preview = await store.previewLocalPackageUpdate(candidate);
      expect(preview.canInstall, isTrue);
      expect(preview.installedVersion, '0.1.0');
      expect(preview.packageVersion, '0.2.0');
      expect(preview.schemaChanges['Asset']!.recordCount, 1);
      expect(preview.schemaChanges['Asset']!.renamedFields, ['name → title']);

      await store.installLocalPackage(candidate);
      final upgraded = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      );
      expect(upgraded!.values, {'title': 'Workshop press'});
      final migrationHistory = await store.listSchemaMigrationHistory(
        _moduleId,
        'Asset',
      );
      expect(migrationHistory, hasLength(1));
      expect(migrationHistory.single.fromVersion, 1);
      expect(migrationHistory.single.toVersion, 2);
      expect(migrationHistory.single.recordCount, 1);
      expect((await store.getExtension(_moduleId))!.version, '0.2.0');
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.active,
      );

      final checkpoint = (await store.getLatestUpdateRecoveryPoint(_moduleId))!;
      expect(checkpoint.fromVersion, '0.1.0');
      expect(checkpoint.toVersion, '0.2.0');
      expect(checkpoint.snapshot['records'], hasLength(1));
      final oldRecord = (checkpoint.snapshot['records'] as List).single as Map;
      expect(jsonDecode(oldRecord['data_json'] as String), {
        'name': 'Workshop press',
      });
      expect(
        checkpoint.contentSha256,
        sha256
            .convert(utf8.encode(canonicalJson(checkpoint.snapshot)))
            .toString(),
      );

      await store.close();
      await openStore();
      final persistedCheckpoint = (await store.getLatestUpdateRecoveryPoint(
        _moduleId,
      ))!;
      expect(persistedCheckpoint.recoveryId, checkpoint.recoveryId);
      expect(persistedCheckpoint.contentSha256, checkpoint.contentSha256);
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.active,
      );

      final recoveryIdBeforeRetry = persistedCheckpoint.recoveryId;
      await store.installLocalPackage(candidate);
      expect(
        (await store.getLatestUpdateRecoveryPoint(_moduleId))!.recoveryId,
        recoveryIdBeforeRetry,
      );
    },
  );

  test(
    'unsupported expression metadata in a package update fails before writes',
    () async {
      final candidate = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(await store.exportLocalPackage(_moduleId)))
            as Map,
      )..remove('packageSha256');
      (candidate['manifest'] as Map<String, dynamic>)['version'] = '0.2.0';
      final docType =
          (candidate['docTypes'] as List).single as Map<String, dynamic>;
      final field = (docType['fields'] as List).single as Map<String, dynamic>;
      field['calculation'] = {
        'type': 'expression',
        'version': 1,
        'expression': {'op': 'execute'},
        'rounding': 'reject',
      };
      await store.disable(_moduleId);

      final sealed = _seal(candidate);
      await expectLater(
        store.previewLocalPackageUpdate(sealed),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_CALCULATION',
          ),
        ),
      );
      await expectLater(
        store.installLocalPackage(sealed),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_CALCULATION',
          ),
        ),
      );

      expect((await store.getExtension(_moduleId))!.version, '0.1.0');
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );
      expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 1);
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNull);
      await store.activate(_moduleId);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-1',
          scope: _scope,
        ))!.values,
        {'name': 'Workshop press'},
      );
    },
  );

  test(
    'failed migration rolls back version, records and recovery point',
    () async {
      final candidate = _renamedUpdate(
        await store.exportLocalPackage(_moduleId),
      );
      await store.disable(_moduleId);
      final injector = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await injector.execute('''
        CREATE TRIGGER stage028_abort_record_migration
        BEFORE UPDATE OF data_json ON local_extension_records
        WHEN NEW.module_id = '$_moduleId'
        BEGIN
          SELECT RAISE(ABORT, 'injected migration failure');
        END
      ''');
        await expectLater(
          store.installLocalPackage(candidate),
          throwsA(isA<Object>()),
        );
      } finally {
        await injector.close();
      }
      expect((await store.getExtension(_moduleId))!.version, '0.1.0');
      expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 1);
      expect(
        await store.listSchemaMigrationHistory(_moduleId, 'Asset'),
        isEmpty,
      );
      await store.activate(_moduleId);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-1',
          scope: _scope,
        ))!.values,
        {'name': 'Workshop press'},
      );
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNull);
    },
  );

  test(
    'activation failure rolls back package, migration and recovery point',
    () async {
      final candidate = _renamedUpdate(
        await store.exportLocalPackage(_moduleId),
      );
      await store.disable(_moduleId);
      final injector = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await injector.execute('''
        CREATE TRIGGER stage028_abort_update_activation
        BEFORE UPDATE OF state ON local_extensions
        WHEN NEW.module_id = '$_moduleId' AND NEW.state = 'ACTIVE_LOCAL'
        BEGIN
          SELECT RAISE(ABORT, 'injected update activation failure');
        END
      ''');
        await expectLater(
          store.installLocalPackage(candidate),
          // sqflite_common_ffi exposes trigger aborts as SqfliteFfiException,
          // which is not an Exception subtype. The rollback assertions below
          // prove that this injected persistence failure propagated safely.
          throwsA(isA<Object>()),
        );
        await injector.execute('DROP TRIGGER stage028_abort_update_activation');
      } finally {
        await injector.close();
      }
      expect((await store.getExtension(_moduleId))!.version, '0.1.0');
      expect(
        await store.listSchemaMigrationHistory(_moduleId, 'Asset'),
        isEmpty,
      );
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNull);
      await store.activate(_moduleId);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-1',
          scope: _scope,
        ))!.values,
        {'name': 'Workshop press'},
      );
    },
  );

  test(
    'rejects tampered, incompatible and repeated-content versions safely',
    () async {
      final candidate = _renamedUpdate(
        await store.exportLocalPackage(_moduleId),
      );
      final tampered = Map<String, dynamic>.from(candidate);
      tampered['manifest'] = Map<String, dynamic>.from(
        candidate['manifest'] as Map<String, dynamic>,
      )..['displayName'] = 'Tampered';
      await expectLater(
        store.previewLocalPackageUpdate(tampered),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PACKAGE_DIGEST_MISMATCH',
          ),
        ),
      );

      final missingDependency = Map<String, dynamic>.from(candidate)
        ..remove('packageSha256');
      missingDependency['manifest'] = Map<String, dynamic>.from(
        candidate['manifest'] as Map<String, dynamic>,
      )..['dependencies'] = ['com.example.stage028_missing'];
      missingDependency['dependencyVersions'] = {
        'com.example.stage028_missing': '1.0.0',
      };
      final blocked = await store.previewLocalPackageUpdate(
        _seal(missingDependency),
      );
      expect(blocked.canInstall, isFalse);
      expect(blocked.dependencies.issues, isNotEmpty);

      await store.disable(_moduleId);
      await store.installLocalPackage(
        await store.exportLocalPackage(_moduleId),
      );
      expect(await store.getLatestUpdateRecoveryPoint(_moduleId), isNull);
      expect((await store.getExtension(_moduleId))!.version, '0.1.0');
    },
  );
}
