import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage025_installation';

Map<String, dynamic> _docType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_stage025_installation.item.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage025_installation.item.read',
    'create': 'extension.com_example_stage025_installation.item.create',
    'update': 'extension.com_example_stage025_installation.item.update',
  },
  'fields': [
    {
      'name': 'label',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Label',
      'labelKey':
          'extension.com_example_stage025_installation.item.field.label',
    },
  ],
  'ui': {
    'listColumns': ['label'],
    'formFields': ['label'],
    'detailFields': ['label'],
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
    directory = await Directory.systemTemp.createTemp('ventio_stage025_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
    await openStore();
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<Map<String, dynamic>> createPackage() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Install Fixture',
      description: 'Local declarative fixture.',
    );
    await store.saveDocType(_docType());
    return await store.exportLocalPackage(_moduleId);
  }

  test(
    'exports, imports, installs, opens and activates after restart',
    () async {
      final package = await createPackage();
      expect(package['packageSha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
      final digest = package['packageSha256'];
      expect(store.parseLocalPackage(package).moduleId, _moduleId);
      await store.remove(_moduleId);

      await store.installLocalPackage(package);
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.draft,
      );
      expect((await store.listDocTypes(_moduleId)).single['name'], 'Item');
      expect((await store.readInstalledBundle(_moduleId)).moduleId, _moduleId);

      await store.close();
      await openStore();
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.draft,
      );
      expect((await store.listDocTypes(_moduleId)).single['name'], 'Item');
      expect(
        (await store.exportLocalPackage(_moduleId))['packageSha256'],
        digest,
      );

      await store.activate(_moduleId);
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.active,
      );
      await store.close();
      await openStore();
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.active,
      );
    },
  );

  test(
    'tampering is rejected and leaves an existing install unchanged',
    () async {
      final package = await createPackage();
      await store.remove(_moduleId);
      await store.installLocalPackage(package);

      final tampered = Map<String, dynamic>.from(package);
      tampered['manifest'] = Map<String, dynamic>.from(
        package['manifest'] as Map<String, dynamic>,
      )..['displayName'] = 'Tampered Package';
      await expectLater(
        store.installLocalPackage(tampered),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PACKAGE_DIGEST_MISMATCH',
          ),
        ),
      );
      final unchanged = (await store.getExtension(_moduleId))!;
      expect(unchanged.displayName, 'Install Fixture');
      expect(unchanged.version, '0.1.0');
      expect((await store.listDocTypes(_moduleId)).single['name'], 'Item');
    },
  );

  test(
    'removing checksum cannot silently downgrade a current package',
    () async {
      final package = await createPackage();
      final downgraded = Map<String, dynamic>.from(package)
        ..remove('packageSha256');
      await expectLater(
        () => store.parseLocalPackage(downgraded),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PACKAGE_CHECKSUM_REQUIRED',
          ),
        ),
      );
      await expectLater(
        store.installLocalPackage(downgraded),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PACKAGE_CHECKSUM_REQUIRED',
          ),
        ),
      );
      expect(await store.getExtension(_moduleId), isNotNull);

      expect(
        store
            .parseLocalPackage(downgraded, allowLegacyWithoutChecksum: true)
            .moduleId,
        _moduleId,
      );
      await store.remove(_moduleId);
      await store.installLocalPackage(
        downgraded,
        allowLegacyWithoutChecksum: true,
      );
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.draft,
      );
      expect(
        (await store.exportLocalPackage(_moduleId))['packageSha256'],
        matches(RegExp(r'^[0-9a-f]{64}$')),
      );
    },
  );

  test(
    'same version content conflicts and missing dependencies do not install',
    () async {
      final package = await createPackage();
      await store.remove(_moduleId);
      await store.installLocalPackage(package);

      final conflicting = Map<String, dynamic>.from(package);
      conflicting['manifest'] = Map<String, dynamic>.from(
        package['manifest'] as Map<String, dynamic>,
      )..['displayName'] = 'Different Same-Version Package';
      await expectLater(
        store.installLocalPackage(_seal(conflicting)),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'VERSION_CONFLICT',
          ),
        ),
      );
      expect(
        (await store.getExtension(_moduleId))?.displayName,
        'Install Fixture',
      );

      await store.remove(_moduleId);
      final missing = Map<String, dynamic>.from(await createPackage());
      await store.remove(_moduleId);
      missing['manifest'] = Map<String, dynamic>.from(
        missing['manifest'] as Map<String, dynamic>,
      )..['dependencies'] = ['com.example.stage025_missing'];
      missing['dependencyVersions'] = {'com.example.stage025_missing': '1.0.0'};
      await expectLater(
        store.installLocalPackage(_seal(missing)),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await store.getExtension(_moduleId), isNull);

      final unsupported = Map<String, dynamic>.from(await createPackage());
      await store.remove(_moduleId);
      unsupported['manifest'] = Map<String, dynamic>.from(
        unsupported['manifest'] as Map<String, dynamic>,
      )..['requiredCapabilities'] = ['platform.untrusted'];
      await expectLater(
        store.installLocalPackage(_seal(unsupported)),
        throwsA(isA<ContractError>()),
      );
      expect(await store.getExtension(_moduleId), isNull);
    },
  );

  test('failed activation rolls back and keeps package as a draft', () async {
    final package = await createPackage();
    await store.remove(_moduleId);
    await store.installLocalPackage(package);
    final injector = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await injector.execute('''
        CREATE TRIGGER stage025_fail_activation
        BEFORE UPDATE OF state ON local_extensions
        WHEN NEW.module_id = '$_moduleId' AND NEW.state = 'ACTIVE_LOCAL'
        BEGIN
          SELECT RAISE(ABORT, 'injected activation failure');
        END
      ''');
      await expectLater(
        store.activate(_moduleId),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.draft,
      );
    } finally {
      await injector.close();
    }
  });
}
