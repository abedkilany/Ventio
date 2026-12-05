import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_application_cloning.dart';
import 'package:ventio_native_client/src/application_manager/local_customization_package.dart';
import 'package:ventio_native_client/src/application_manager/local_application_templates.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _sourceId = 'com.example.clone_source';
const _dependencyId = 'com.example.clone_dependency';
const _scope = RecordScope(
  organizationId: 'clone-org',
  companyId: 'clone-company',
  branchId: 'clone-branch',
);

Map<String, dynamic> _type(
  String name, {
  List<Map<String, Object?>> relations = const [],
}) => {
  'name': name,
  'moduleId': _sourceId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': name,
  'labelKey':
      'extension.com_example_clone_source.doctype.${name.toLowerCase()}',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_clone_source.${name.toLowerCase()}.read',
    'create': 'extension.com_example_clone_source.${name.toLowerCase()}.create',
    'update': 'extension.com_example_clone_source.${name.toLowerCase()}.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey':
          'extension.com_example_clone_source.${name.toLowerCase()}.title',
    },
  ],
  'relationships': relations,
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage036_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
    await store.installBundle(
      LocalApplicationTemplateCatalog.byId('inventory_starter').instantiate(
        moduleId: _dependencyId,
        displayName: 'External dependency',
      ),
    );
    await store.activate(_dependencyId);
    await store.createExtension(
      moduleId: _sourceId,
      displayName: 'Clone source',
      description: 'Contains local records and an external dependency.',
      dependencies: const {_dependencyId: '0.1.0'},
    );
    await store.saveDocType(_type('Asset'));
    await store.saveDocType(
      _type(
        'Container',
        relations: [
          {
            'id': 'asset_link',
            'name': 'asset_link',
            'targetDocType': 'Asset',
            'cardinality': 'oneToMany',
            'onDelete': 'restrict',
          },
        ],
      ),
    );
    await store.activate(_sourceId);
    await store.createRecord(
      moduleId: _sourceId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'title': 'Source only'},
      recordId: 'source-asset',
    );
  });
  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'clone remaps internal identity, retains dependencies and excludes records',
    () async {
      final originalSource = await store.exportBundle(_sourceId);
      final sourceJsonValue = originalSource.toJson();
      final sourceManifest =
          Map<String, dynamic>.from(sourceJsonValue['manifest'] as Map)
            ..['description'] =
                'extension.com_example_clone_source.description text';
      sourceJsonValue['manifest'] = sourceManifest;
      final sourceTypes = (sourceJsonValue['docTypes'] as List)
          .map((type) => Map<String, dynamic>.from(type as Map))
          .toList();
      final firstType = sourceTypes.first;
      final sourceFields = (firstType['fields'] as List)
          .map((field) => Map<String, dynamic>.from(field as Map))
          .toList();
      firstType['fields'] = sourceFields;
      sourceJsonValue['docTypes'] = sourceTypes;
      final firstField = sourceFields.first;
      firstField['label'] = 'extension.com_example_clone_source.field label';
      firstField['default'] = 'extension.com_example_clone_source.default text';
      final sourceCatalog = Map<String, dynamic>.from(
        sourceJsonValue['englishCatalog'] as Map,
      );
      sourceCatalog['extension.com_example_clone_source.asset.title'] =
          'extension.com_example_clone_source.catalog text';
      sourceJsonValue['englishCatalog'] = sourceCatalog;
      final source = ExtensionBundle.fromJson(sourceJsonValue);
      final sourceJson = canonicalJson(originalSource.toJson());
      final clone = LocalApplicationCloner.clone(
        source: source,
        moduleId: 'com.example.clone_copy',
        displayName: 'Clone copy',
      );
      final bundle = clone.bundle;

      expect(bundle.moduleId, 'com.example.clone_copy');
      expect(bundle.dependencyVersions, {_dependencyId: '0.1.0'});
      expect(bundle.docTypeJson, hasLength(2));
      expect(
        bundle.docTypeJson.every(
          (definition) => definition['moduleId'] == 'com.example.clone_copy',
        ),
        isTrue,
      );
      final cloneContainer = bundle.docTypeJson.singleWhere(
        (definition) => definition['name'] == 'Container',
      );
      expect(
        (cloneContainer['relationships'] as List).single['targetDocType'],
        'Asset',
      );
      expect(
        cloneContainer['permissions'],
        containsPair('read', 'extension.com_example_clone_copy.container.read'),
      );
      expect(
        bundle.englishCatalog.keys,
        everyElement(startsWith('extension.com_example_clone_copy.')),
      );
      expect(
        bundle.manifestJson['description'],
        'extension.com_example_clone_source.description text',
      );
      final clonedAsset = bundle.docTypeJson.singleWhere(
        (definition) => definition['name'] == 'Asset',
      );
      final clonedTitle = (clonedAsset['fields'] as List).cast<Map>().single;
      expect(
        clonedTitle['label'],
        'extension.com_example_clone_source.field label',
      );
      expect(
        clonedTitle['default'],
        'extension.com_example_clone_source.default text',
      );
      expect(
        bundle.englishCatalog['extension.com_example_clone_copy.asset.title'],
        'extension.com_example_clone_source.catalog text',
      );
      expect(bundle.toJson(), isNot(contains('records')));
      expect(clone.identifierRemaps[_sourceId], 'com.example.clone_copy');

      await store.installBundle(bundle);
      expect(
        (await store.getExtension(bundle.moduleId))!.state,
        ExtensionState.draft,
      );
      await store.activate(bundle.moduleId);
      expect(
        (await store.listExtensions()).map((item) => item.moduleId),
        containsAll([_sourceId, _dependencyId, 'com.example.clone_copy']),
      );
      expect(
        await store.getRecord(
          moduleId: bundle.moduleId,
          docTypeName: 'Asset',
          recordId: 'source-asset',
          scope: _scope,
        ),
        isNull,
      );
      expect(
        (await store.getRecord(
          moduleId: _sourceId,
          docTypeName: 'Asset',
          recordId: 'source-asset',
          scope: _scope,
        ))!.values,
        {'title': 'Source only'},
      );
      expect(
        canonicalJson((await store.exportBundle(_sourceId)).toJson()),
        sourceJson,
      );
    },
  );

  test('local clone preserves explicitly sensitive DocTypes', () async {
    final sourceJson =
        jsonDecode(jsonEncode((await store.exportBundle(_sourceId)).toJson()))
            as Map<String, dynamic>;
    (sourceJson['docTypes'] as List).first['kind'] = 'sensitive';
    final source = ExtensionBundle.fromJson(
      sourceJson,
      allowSensitiveDocTypes: true,
    );

    final clone = LocalApplicationCloner.clone(
      source: source,
      moduleId: 'com.example.clone_sensitive_copy',
      displayName: 'Sensitive clone copy',
    );

    expect(
      clone.bundle.docTypeJson.singleWhere(
        (definition) => definition['name'] == 'Asset',
      )['kind'],
      'sensitive',
    );
  });

  testWidgets(
    'Extension Details reviews clone identity and creates an empty draft',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: store,
            moduleId: _sourceId,
            scope: _scope,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clone application'));
      await tester.pumpAndSettle();

      final inputs = find.byType(TextField);
      await tester.enterText(inputs.at(0), 'Cloned source');
      await tester.enterText(inputs.at(1), 'com.example.clone_ui');
      await tester.tap(find.text('Review clone'));
      await tester.pumpAndSettle();

      expect(find.text('Review application clone'), findsOneWidget);
      expect(
        find.textContaining('Business records are not copied.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Create clone'));
      await tester.pumpAndSettle();

      expect(
        (await store.getExtension('com.example.clone_ui'))!.state,
        ExtensionState.draft,
      );
      await store.activate('com.example.clone_ui');
      expect(
        await store.getRecord(
          moduleId: 'com.example.clone_ui',
          docTypeName: 'Asset',
          recordId: 'source-asset',
          scope: _scope,
        ),
        isNull,
      );
      expect(
        (await store.getRecord(
          moduleId: _sourceId,
          docTypeName: 'Asset',
          recordId: 'source-asset',
          scope: _scope,
        ))!.values,
        {'title': 'Source only'},
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'namespace collisions and invalid clone targets fail before mutation',
    () async {
      final source = await store.exportBundle(_sourceId);
      expect(
        () => LocalApplicationCloner.clone(
          source: source,
          moduleId: _sourceId,
          displayName: 'Same app',
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => LocalApplicationCloner.clone(
          source: source,
          moduleId: 'not an id',
          displayName: 'Bad clone',
        ),
        throwsA(isA<ContractError>()),
      );
      final candidate = LocalApplicationCloner.clone(
        source: source,
        moduleId: 'com.example.clone_copy',
        displayName: 'Clone copy',
      );
      await store.installBundle(candidate.bundle);
      final conflicting = LocalApplicationCloner.clone(
        source: source,
        moduleId: 'com.example.clone_copy',
        displayName: 'Different name',
      );
      await expectLater(
        store.installBundle(conflicting.bundle),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await store.getExtension('com.example.clone_copy'))!.displayName,
        'Clone copy',
      );
      expect(
        (await store.listDocTypes('com.example.clone_copy')),
        hasLength(2),
      );
    },
  );

  test('clone persistence rejects an existing identity atomically', () async {
    final candidate = LocalApplicationCloner.clone(
      source: await store.exportBundle(_sourceId),
      moduleId: 'com.example.clone_collision',
      displayName: 'First clone',
    );
    await store.installBundle(candidate.bundle);
    final before = canonicalJson(
      (await store.exportBundle('com.example.clone_collision')).toJson(),
    );
    await expectLater(
      LocalApplicationService(store).cloneApplication(
        sourceModuleId: _sourceId,
        moduleId: 'com.example.clone_collision',
        displayName: 'Replacement clone',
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
      (await store.getExtension('com.example.clone_collision'))!.displayName,
      'First clone',
    );
    expect(
      canonicalJson(
        (await store.exportBundle('com.example.clone_collision')).toJson(),
      ),
      before,
    );
  });

  test(
    'clone preview reports separately stored customization overlays',
    () async {
      final base = await store.exportBundle(_sourceId);
      await store.installBundle(base);
      final digest = sha256
          .convert(utf8.encode(canonicalJson(base.toJson())))
          .toString();
      final overlay = MetadataCustomization.fromJson({
        'contractVersion': 1,
        'moduleId': _sourceId,
        'moduleVersion': base.version,
        'docType': 'Asset',
        'baseSha256': digest,
        'fields': [
          {
            'name': 'custom_color',
            'type': 'text',
            'required': false,
            'maxLength': 40,
            'label': 'Color',
            'labelKey': 'extension.com_example_clone_source.custom.asset.color',
            'readPermission': 'extension.com_example_clone_source.asset.read',
            'writePermission':
                'extension.com_example_clone_source.asset.update',
          },
        ],
        'properties': <String, dynamic>{},
        'ui': <String, dynamic>{},
      });
      final package = LocalCustomizationPackage.create(
        overlay: overlay,
        createdAtUtc: DateTime.utc(2026, 11, 29),
      );
      await store.importCustomization(package.toJson());

      final preview = await LocalApplicationService(store)
          .previewApplicationClone(
            sourceModuleId: _sourceId,
            moduleId: 'com.example.clone_with_overlay',
            displayName: 'Clone with overlay',
          );
      expect(preview.bundle.moduleId, 'com.example.clone_with_overlay');
      expect(preview.unsupportedMappings, hasLength(1));
      expect(preview.unsupportedMappings.single, contains('S032 overlay flow'));
    },
  );
}
