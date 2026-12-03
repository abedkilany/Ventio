import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage021';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage021.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_stage021.asset.read',
    'create': 'extension.com_example_stage021.asset.create',
    'update': 'extension.com_example_stage021.asset.update',
    'delete': 'extension.com_example_stage021.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage021.asset.field.name',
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
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage021_');
    await openStore();
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'create and edit a local draft with owned DocTypes across reopen',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Track local equipment.',
      );
      await store.saveDocType(_docType());
      final draft = (await store.getExtension(_moduleId))!;
      expect(draft.state, ExtensionState.draft);
      expect(
        (await store.listDocTypes(_moduleId)).single['moduleId'],
        _moduleId,
      );

      await store.close();
      await openStore();
      await store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Equipment Register',
        description: 'Track equipment and its location.',
        version: '0.2.0',
        dependencies: const {},
      );
      final edited = (await store.getExtension(_moduleId))!;
      expect(edited.displayName, 'Equipment Register');
      expect(edited.description, 'Track equipment and its location.');
      expect(edited.version, '0.2.0');
      expect(edited.state, ExtensionState.draft);
      expect((await store.listDocTypes(_moduleId)).single['name'], 'Asset');

      final bundleJson = (await store.exportBundle(_moduleId)).toJson();
      final manifest = bundleJson['manifest'] as Map<String, dynamic>;
      expect(manifest['moduleId'], _moduleId);
      expect(manifest['displayName'], 'Equipment Register');
      expect(manifest['description'], 'Track equipment and its location.');
      expect(manifest['entryPoints'], ['Asset']);
      final roundTrip = ExtensionBundle.fromJson(bundleJson);
      expect(
        roundTrip.manifest.description,
        'Track equipment and its location.',
      );
      expect(roundTrip.manifest.entryPoints, ['Asset']);
      expect(roundTrip.docTypes.single.moduleId, _moduleId);
    },
  );

  test('duplicate and reserved platform IDs are rejected', () async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await expectLater(
      store.createExtension(
        moduleId: _moduleId,
        displayName: 'Duplicate',
        description: '',
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    for (final reserved in [
      'ventio.records',
      'platform.admin',
      'system.core',
    ]) {
      await expectLater(
        store.createExtension(
          moduleId: reserved,
          displayName: 'Reserved',
          description: '',
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await store.getExtension(reserved), isNull);
    }
  });

  test('manifest rejects malformed declarative entry points', () async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await store.saveDocType(_docType());
    final source = (await store.exportBundle(_moduleId)).toJson();

    for (final entryPoints in [
      <String>[],
      ['Unknown'],
      ['Asset', 'Asset'],
    ]) {
      final malformed = Map<String, dynamic>.from(source);
      malformed['manifest'] = Map<String, dynamic>.from(
        source['manifest'] as Map<String, dynamic>,
      )..['entryPoints'] = entryPoints;
      expect(
        () => ExtensionBundle.fromJson(malformed),
        throwsA(isA<ContractError>()),
      );
    }
    final reservedModule = Map<String, dynamic>.from(source);
    reservedModule['manifest'] = Map<String, dynamic>.from(
      source['manifest'] as Map<String, dynamic>,
    )..['moduleId'] = 'platform.records';
    expect(
      () => ExtensionBundle.fromJson(reservedModule),
      throwsA(isA<ContractError>()),
    );
    final executable = Map<String, dynamic>.from(source);
    executable['manifest'] =
        Map<String, dynamic>.from(source['manifest'] as Map<String, dynamic>)
          ..['commands'] = [
            {'type': 'external.run', 'version': 1},
          ];
    expect(
      () => ExtensionBundle.fromJson(executable),
      throwsA(isA<ContractError>()),
    );
  });
}
