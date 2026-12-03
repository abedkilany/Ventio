import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_application_templates.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

void main() {
  late Directory directory;
  late String databasePath;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  Future<LocalExtensionStore> openStore(String path) =>
      LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: false,
      );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage035_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}templates.sqlite3';
    store = await openStore(databasePath);
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'template creates editable independent drafts with unique namespaces',
    () async {
      final template = LocalApplicationTemplateCatalog.byId(
        'inventory_starter',
      );
      final source = template.instantiate(
        moduleId: 'com.example.inventory_one',
        displayName: 'Inventory One',
      );
      final second = template.instantiate(
        moduleId: 'com.example.inventory_two',
        displayName: 'Inventory Two',
      );
      final sourceJson = canonicalJson(source.toJson());
      await store.installBundle(source);
      await store.installBundle(second);

      final firstExtension = await store.getExtension(
        'com.example.inventory_one',
      );
      expect(firstExtension, isNotNull);
      expect(firstExtension!.state, ExtensionState.draft);
      await store.updateExtensionDetails(
        moduleId: 'com.example.inventory_one',
        displayName: 'Warehouse stock',
        description: 'Edited first instance only.',
        version: '0.1.0',
      );

      expect(
        (await store.getExtension('com.example.inventory_two'))!.displayName,
        'Inventory Two',
      );
      expect(
        (await store.listDocTypes('com.example.inventory_two')).single['label'],
        'Inventory item',
      );
      expect(canonicalJson(source.toJson()), sourceJson);
      expect(
        canonicalJson(
          template
              .instantiate(
                moduleId: 'com.example.inventory_one',
                displayName: 'Inventory One',
              )
              .toJson(),
        ),
        sourceJson,
      );
      expect(source.dependencyVersions, isEmpty);
      expect(source.manifest.dependencies, isEmpty);
      expect(source.docTypeJson.single['fields'], hasLength(3));
      expect(source.toJson(), isNot(contains('records')));
    },
  );

  test(
    'invalid template IDs and application placeholders are rejected',
    () async {
      expect(
        () => LocalApplicationTemplateCatalog.byId('missing_template'),
        throwsA(isA<ContractError>()),
      );
      final template = LocalApplicationTemplateCatalog.byId(
        'inventory_starter',
      );
      expect(
        () => template.instantiate(
          moduleId: 'invalid app id',
          displayName: 'Valid name',
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => template.instantiate(
          moduleId: 'com.example.valid',
          displayName: '',
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test('template creation cannot replace an existing application ID', () async {
    await store.createExtension(
      moduleId: 'com.example.existing_template_id',
      displayName: 'Existing application',
      description: 'Keep this application unchanged.',
    );
    await expectLater(
      LocalApplicationService(store).instantiateTemplate(
        templateId: 'inventory_starter',
        moduleId: 'com.example.existing_template_id',
        displayName: 'Replacement',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'APPLICATION_ID_COLLISION',
        ),
      ),
    );
    expect(
      (await store.getExtension(
        'com.example.existing_template_id',
      ))!.displayName,
      'Existing application',
    );
    expect(
      await store.listDocTypes('com.example.existing_template_id'),
      isEmpty,
    );
  });

  test('exported template instance installs and opens after restart', () async {
    final bundle = LocalApplicationTemplateCatalog.byId('inventory_starter')
        .instantiate(
          moduleId: 'com.example.inventory_restart',
          displayName: 'Restart inventory',
        );
    await store.installBundle(bundle);
    final package = await store.exportLocalPackage(bundle.moduleId);
    final targetPath =
        '${directory.path}${Platform.pathSeparator}target.sqlite3';
    var target = await openStore(targetPath);
    await target.installLocalPackage(package);
    await target.close();
    target = await openStore(targetPath);

    expect((await target.listExtensions()).single.moduleId, bundle.moduleId);
    expect(
      (await target.listDocTypes(bundle.moduleId)).single['fields'],
      hasLength(3),
    );
    await target.activate(bundle.moduleId);
    expect(
      (await target.getExtension(bundle.moduleId))!.state,
      ExtensionState.active,
    );
    await target.close();
  });
}
