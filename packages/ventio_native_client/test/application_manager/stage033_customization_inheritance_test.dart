import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_customization_package.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage033_overlays';
const _scope = RecordScope(
  organizationId: 'overlay-org',
  companyId: 'overlay-company',
  branchId: 'overlay-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage033_overlays.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage033_overlays.asset.read',
    'create': 'extension.com_example_stage033_overlays.asset.create',
    'update': 'extension.com_example_stage033_overlays.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage033_overlays.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

LocalCustomizationPackage _overlay(ExtensionBundle base, String suffix) {
  final digest = sha256
      .convert(utf8.encode(canonicalJson(base.toJson())))
      .toString();
  return LocalCustomizationPackage.create(
    overlay: MetadataCustomization.fromJson({
      'contractVersion': 1,
      'moduleId': _moduleId,
      'moduleVersion': base.version,
      'docType': 'Asset',
      'baseSha256': digest,
      'fields': [
        {
          'name': 'custom_$suffix',
          'type': 'text',
          'required': false,
          'maxLength': 40,
          'label': suffix,
          'labelKey':
              'extension.com_example_stage033_overlays.custom.asset.$suffix',
          'readPermission':
              'extension.com_example_stage033_overlays.asset.read',
          'writePermission':
              'extension.com_example_stage033_overlays.asset.update',
        },
      ],
      'properties': <String, dynamic>{},
      'ui': <String, dynamic>{},
    }),
    createdAtUtc: DateTime.utc(2026, 11, 29),
  );
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  late ExtensionBundle base;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage033_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Overlay fixture',
      description: 'A local base package.',
    );
    await store.saveDocType(_docType());
    base = await store.exportBundle(_moduleId);
    await store.installBundle(base);
    await store.activate(_moduleId);
  });
  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'two overlays compose and disabling one restores only its base behavior',
    () async {
      final first = await store.importCustomization(
        _overlay(base, 'color').toJson(),
      );
      final second = await store.importCustomization(
        _overlay(base, 'location').toJson(),
      );
      final originalDigest = sha256
          .convert(utf8.encode(canonicalJson(base.toJson())))
          .toString();

      expect(
        (await store.getDocType(_moduleId, 'Asset'))!['fields'],
        hasLength(3),
      );
      expect(
        canonicalJson((await store.exportBundle(_moduleId)).toJson()),
        canonicalJson(base.toJson()),
      );
      final composedRecord = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {
          'name': 'Both overlays active',
          'custom_color': 'blue',
          'custom_location': 'Shelf',
        },
        recordId: 'asset-both-overlays-active',
      );
      expect(composedRecord.values, {
        'name': 'Both overlays active',
        'custom_color': 'blue',
        'custom_location': 'Shelf',
      });
      await store.setCustomizationEnabled(
        moduleId: _moduleId,
        customizationId: first.customizationId,
        enabled: false,
      );
      expect(
        (await store.listCustomizations(_moduleId))
            .singleWhere(
              (entry) => entry.customizationId == second.customizationId,
            )
            .enabled,
        isTrue,
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Retained asset', 'custom_location': 'Shelf'},
        recordId: 'asset-retained',
      );

      final effective = await store.getDocType(_moduleId, 'Asset');
      final names = (effective!['fields'] as List)
          .map((field) => (field as Map)['name'])
          .toSet();
      expect(names, {'name', 'custom_location'});
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-retained',
          scope: _scope,
        ))!.values,
        {'name': 'Retained asset', 'custom_location': 'Shelf'},
      );
      await store.setCustomizationEnabled(
        moduleId: _moduleId,
        customizationId: second.customizationId,
        enabled: false,
      );
      expect(
        (await store.getDocType(_moduleId, 'Asset'))!['fields'],
        hasLength(1),
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-retained',
          scope: _scope,
        ))!.values['custom_location'],
        'Shelf',
      );
      expect((await store.listCustomizations(_moduleId)), hasLength(2));
      final catalog = await store.listCustomizations(_moduleId);
      expect(
        catalog
            .singleWhere(
              (entry) => entry.customizationId == first.customizationId,
            )
            .enabled,
        isFalse,
      );
      expect(
        catalog
            .singleWhere(
              (entry) => entry.customizationId == second.customizationId,
            )
            .enabled,
        isFalse,
      );
      expect(
        sha256
            .convert(
              utf8.encode(
                canonicalJson(
                  (await store.readInstalledBundle(_moduleId)).toJson(),
                ),
              ),
            )
            .toString(),
        originalDigest,
      );
      expect(second.enabled, isTrue);
    },
  );

  test('competing field IDs are reported and failed import is atomic', () async {
    final first = await store.importCustomization(
      _overlay(base, 'color').toJson(),
    );
    final conflict = _overlay(base, 'color');
    final conflictingOverlay = MetadataCustomization.fromJson({
      ...conflict.overlay.json,
      'fields': [
        {
          ...((conflict.overlay.json['fields'] as List).single
              as Map<String, dynamic>),
          'label': 'Different color label',
          'labelKey':
              'extension.com_example_stage033_overlays.custom.asset.other_color',
        },
      ],
    });
    final conflictingPackage = LocalCustomizationPackage.create(
      overlay: conflictingOverlay,
      createdAtUtc: DateTime.utc(2026, 11, 29),
    );

    await expectLater(
      store.importCustomization(conflictingPackage.toJson()),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'CUSTOMIZATION_CONFLICT',
        ),
      ),
    );
    expect((await store.listCustomizations(_moduleId)), hasLength(1));
    expect(
      (await store.getDocType(_moduleId, 'Asset'))!['fields'],
      hasLength(2),
    );
    expect(first.enabled, isTrue);
  });

  test('active overlays block unsafe upstream version updates', () async {
    final originalEntry = await store.importCustomization(
      _overlay(base, 'color').toJson(),
    );
    final source =
        jsonDecode(canonicalJson(base.toJson())) as Map<String, dynamic>;
    source['manifest'] = {
      ...source['manifest'] as Map<String, dynamic>,
      'version': '0.2.0',
    };
    final next = ExtensionBundle.fromJson(source);

    await expectLater(
      store.installBundle(next),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'CUSTOMIZATION_REBASE_REQUIRED',
        ),
      ),
    );
    expect((await store.readInstalledBundle(_moduleId)).version, base.version);
    expect((await store.listCustomizations(_moduleId)).single.enabled, isTrue);

    await store.setCustomizationEnabled(
      moduleId: _moduleId,
      customizationId: originalEntry.customizationId,
      enabled: false,
    );
    await store.disable(_moduleId);
    await store.installBundle(next);
    expect((await store.readInstalledBundle(_moduleId)).version, '0.2.0');
    await store.rebaseCustomizations(_moduleId);
    final rebased = (await store.listCustomizations(_moduleId)).single;
    expect(rebased.enabled, isFalse);
    expect(rebased.package.overlay.moduleVersion, '0.2.0');
    await store.setCustomizationEnabled(
      moduleId: _moduleId,
      customizationId: rebased.customizationId,
      enabled: true,
    );
    await store.activate(_moduleId);
    expect(
      (await store.getDocType(_moduleId, 'Asset'))!['fields'],
      hasLength(2),
    );
  });

  test('security metadata overrides are rejected', () async {
    final valid = _overlay(base, 'color');
    final source = Map<String, dynamic>.from(valid.overlay.json)
      ..['operations'] = ['delete'];
    expect(
      () => MetadataCustomization.fromJson(source),
      throwsA(isA<ContractError>()),
    );
  });
}
