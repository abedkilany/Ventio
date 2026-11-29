import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage031_removal';
const _scope = RecordScope(
  organizationId: 'removal-org',
  companyId: 'removal-company',
  branchId: 'removal-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage031_removal.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage031_removal.asset.read',
    'create': 'extension.com_example_stage031_removal.asset.create',
    'update': 'extension.com_example_stage031_removal.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage031_removal.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

void main() {
  late Directory directory;
  late String databasePath;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
    );
  }

  Future<void> prepareExtension() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Protected asset app',
      description: 'S031 uninstall fixture.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Retained desk'},
      recordId: 'asset-1',
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage031_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
    await openStore();
    await store.createLocalWorkspace(
      workspaceName: 'S031 local workspace',
      ownerDisplayName: 'Local owner',
      username: 'owner',
      password: 'Stage031-Local-Owner-Password!',
    );
    await prepareExtension();
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'uninstall hides runtime catalog and compatible package reinstalls retained data',
    () async {
      final package = await store.exportLocalPackage(_moduleId);
      await store.uninstall(_moduleId);
      expect(await store.listExtensions(), isEmpty);
      expect(
        (await store.listUninstalledExtensions()).single.isInstalled,
        isFalse,
      );
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );

      await store.close();
      await openStore();
      await store.authenticateLocalOwner(
        username: 'owner',
        password: 'Stage031-Local-Owner-Password!',
      );
      expect(await store.listExtensions(), isEmpty);
      await store.installLocalPackage(package);
      final reinstalled = (await store.getExtension(_moduleId))!;
      expect(reinstalled.isInstalled, isTrue);
      expect(reinstalled.state, ExtensionState.draft);
      await store.activate(_moduleId);
      final record = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      );
      expect(record!.values, {'name': 'Retained desk'});
      expect((await store.listExtensions()).single.moduleId, _moduleId);
    },
  );

  test(
    'dependent application blocks uninstall and remains unaffected',
    () async {
      await store.createExtension(
        moduleId: 'com.example.stage031_dependent',
        displayName: 'Dependent app',
        description: 'Dependency fixture.',
        dependencies: const {_moduleId: '0.1.0'},
      );
      await expectLater(
        store.uninstall(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'EXTENSION_IS_DEPENDENCY',
          ),
        ),
      );
      expect((await store.getExtension(_moduleId))!.isInstalled, isTrue);
      expect(await store.listExtensions(), hasLength(2));
    },
  );
}
