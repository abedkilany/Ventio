import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_customization_package.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage032_customization';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage032_customization.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage032_customization.asset.read',
    'create': 'extension.com_example_stage032_customization.asset.create',
    'update': 'extension.com_example_stage032_customization.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage032_customization.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Map<String, dynamic> _overlay(
  ExtensionBundle base, {
  String name = 'custom_color',
}) {
  final digest = sha256
      .convert(utf8.encode(canonicalJson(base.toJson())))
      .toString();
  return {
    'contractVersion': 1,
    'moduleId': base.moduleId,
    'moduleVersion': base.version,
    'docType': 'Asset',
    'baseSha256': digest,
    'fields': [
      {
        'name': name,
        'type': 'text',
        'required': false,
        'maxLength': 40,
        'label': 'Color',
        'labelKey':
            'extension.com_example_stage032_customization.custom.asset.color',
        'readPermission':
            'extension.com_example_stage032_customization.asset.read',
        'writePermission':
            'extension.com_example_stage032_customization.asset.update',
      },
    ],
    'properties': <String, dynamic>{},
    'ui': <String, dynamic>{},
  };
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage032_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Customization fixture',
      description: 'No business data is serialized.',
    );
    await store.saveDocType(_docType());
  });
  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'canonical overlay package round-trips and applies without changing base',
    () async {
      final base = await store.exportBundle(_moduleId);
      final baseJson = canonicalJson(base.toJson());
      final overlay = MetadataCustomization.fromJson(_overlay(base));
      final package = LocalCustomizationPackage.create(
        overlay: overlay,
        createdAtUtc: DateTime.utc(2026, 11, 29),
      );
      final encoded = canonicalJson(package.toJson());
      final imported = LocalCustomizationPackage.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );
      final customized = imported.previewApply(base);

      expect(
        canonicalJson(
          LocalCustomizationPackage.fromJson(
            jsonDecode(canonicalJson(imported.toJson()))
                as Map<String, dynamic>,
          ).toJson(),
        ),
        encoded,
      );
      expect(customized.docTypeJson.single['fields'], hasLength(2));
      expect(canonicalJson(base.toJson()), baseJson);
      expect(
        (await store.listDocTypes(_moduleId)).single['fields'],
        hasLength(1),
      );
      expect(package.toJson(), isNot(contains('records')));
    },
  );

  test('field ID conflict fails before base or local metadata changes', () async {
    final originalBase = await store.exportBundle(_moduleId);
    final rawBase =
        jsonDecode(canonicalJson(originalBase.toJson()))
            as Map<String, dynamic>;
    final definition =
        (rawBase['docTypes'] as List).single as Map<String, dynamic>;
    (definition['fields'] as List).add({
      'name': 'custom_color',
      'type': 'text',
      'required': false,
      'maxLength': 40,
      'label': 'Base custom color',
      'labelKey':
          'extension.com_example_stage032_customization.asset.custom_color',
      'readPermission':
          'extension.com_example_stage032_customization.asset.read',
      'writePermission':
          'extension.com_example_stage032_customization.asset.update',
    });
    (rawBase['englishCatalog']
            as Map<
              String,
              dynamic
            >)['extension.com_example_stage032_customization.asset.custom_color'] =
        'Base custom color';
    final base = ExtensionBundle.fromJson(rawBase);
    final baseJson = canonicalJson(base.toJson());
    final package = LocalCustomizationPackage.create(
      overlay: MetadataCustomization.fromJson(_overlay(base)),
      createdAtUtc: DateTime.utc(2026, 11, 29),
    );

    expect(() => package.previewApply(base), throwsA(isA<ContractError>()));
    expect(canonicalJson(base.toJson()), baseJson);
    expect(
      (await store.listDocTypes(_moduleId)).single['fields'],
      hasLength(1),
    );
  });

  test('rejects tampering and incompatible base digest', () async {
    final base = await store.exportBundle(_moduleId);
    final package = LocalCustomizationPackage.create(
      overlay: MetadataCustomization.fromJson(_overlay(base)),
      createdAtUtc: DateTime.utc(2026, 11, 29),
    );
    final tampered = Map<String, dynamic>.from(package.toJson())
      ..['moduleVersion'] = '99.0.0';
    expect(
      () => LocalCustomizationPackage.fromJson(tampered),
      throwsA(isA<ContractError>()),
    );
    final otherBase = ExtensionBundle.fromJson({
      ...base.toJson(),
      'manifest': {
        ...base.toJson()['manifest'] as Map<String, dynamic>,
        'version': '0.2.0',
      },
    });
    expect(
      () => package.previewApply(otherBase),
      throwsA(isA<ContractError>()),
    );
    expect(
      (await store.listDocTypes(_moduleId)).single['fields'],
      hasLength(1),
    );
  });
}
