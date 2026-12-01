import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage024_compatibility';

Map<String, dynamic> _docType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_stage024_compatibility.item.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage024_compatibility.item.read',
    'create': 'extension.com_example_stage024_compatibility.item.create',
    'update': 'extension.com_example_stage024_compatibility.item.update',
  },
  'fields': [
    {
      'name': 'label',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Label',
      'labelKey': 'extension.com_example_stage024_compatibility.item.label',
    },
  ],
  'ui': {
    'listColumns': ['label'],
    'formFields': ['label'],
    'detailFields': ['label'],
  },
};

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage024_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      platformApiVersion: '0.2.0',
      enforceLocalIdentity: false,
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<Map<String, dynamic>> packageSource() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Compatibility Fixture',
      description: '',
    );
    await store.saveDocType(_docType());
    return jsonDecode(
          jsonEncode((await store.exportBundle(_moduleId)).toJson()),
        )
        as Map<String, dynamic>;
  }

  test(
    'accepts boundary and older supported platform API requirements',
    () async {
      final source = await packageSource();
      final manifest = source['manifest'] as Map<String, dynamic>;
      manifest['minPlatformApi'] = '0.2.0';
      await store.remove(_moduleId);

      await store.installBundle(ExtensionBundle.fromJson(source));
      expect((await store.getExtension(_moduleId))?.version, '0.1.0');

      await store.remove(_moduleId);
      manifest['minPlatformApi'] = '0.1.0';
      await store.installBundle(ExtensionBundle.fromJson(source));
      expect(
        (await store.getExtension(_moduleId))?.state,
        ExtensionState.draft,
      );
    },
  );

  test(
    'rejects newer API requirement before changing an installed package',
    () async {
      final source = await packageSource();
      final manifest = source['manifest'] as Map<String, dynamic>;
      manifest['minPlatformApi'] = '0.2.0';
      await store.remove(_moduleId);
      await store.installBundle(ExtensionBundle.fromJson(source));

      manifest['version'] = '0.2.0';
      manifest['displayName'] = 'Must Not Replace Existing Package';
      manifest['minPlatformApi'] = '0.3.0';
      await expectLater(
        store.installBundle(ExtensionBundle.fromJson(source)),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INCOMPATIBLE_PLATFORM',
          ),
        ),
      );
      final installed = (await store.getExtension(_moduleId))!;
      expect(installed.version, '0.1.0');
      expect(installed.displayName, 'Compatibility Fixture');
      expect((await store.listDocTypes(_moduleId)).single['name'], 'Item');
    },
  );

  test(
    'fails closed for future formats, unknown capabilities and malformed packages',
    () async {
      final source = await packageSource();
      final manifest = source['manifest'] as Map<String, dynamic>;
      await store.remove(_moduleId);

      manifest['manifestVersion'] = 1;
      expect(
        () => ExtensionBundle.fromJson(source),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'UNSUPPORTED_VERSION',
          ),
        ),
      );

      manifest['manifestVersion'] = 0;
      manifest['requiredCapabilities'] = ['platform.unknown_capability'];
      expect(
        () => ExtensionBundle.fromJson(source),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'UNTRUSTED_EXECUTABLE_SURFACE',
          ),
        ),
      );

      manifest['requiredCapabilities'] = <String>[];
      source['unknownFormatField'] = true;
      expect(
        () => ExtensionBundle.fromJson(source),
        throwsA(isA<ContractError>()),
      );
      expect(await store.getExtension(_moduleId), isNull);
    },
  );
}
