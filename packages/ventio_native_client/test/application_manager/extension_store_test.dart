import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

const _moduleId = 'com.example.asset_register';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _textField({
  String name = 'name',
  bool required = true,
  int maxLength = 120,
}) => {
  'name': name,
  'type': 'text',
  'required': required,
  'maxLength': maxLength,
  'label': name,
  'labelKey': 'asset_register.asset.${name.toLowerCase()}',
};

Map<String, dynamic> _customField({
  String moduleId = _moduleId,
  String docTypeName = 'Asset',
  String name = 'custom_serial_number',
  String type = 'text',
  bool required = false,
  String? readPermission,
  String? writePermission,
}) {
  final namespace = moduleId.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '_',
  );
  return {
    'name': name,
    'type': type,
    'required': required,
    if (type == 'text') 'maxLength': 80,
    'label': name,
    'labelKey':
        'extension.$namespace.custom.${docTypeName.toLowerCase()}.field.$name.label',
    'readPermission': ?readPermission,
    'writePermission': ?writePermission,
  };
}

Map<String, dynamic> _withCustomFields(
  Map<String, dynamic> metadata,
  List<Map<String, dynamic>> customFields,
) {
  final result = jsonDecode(jsonEncode(metadata)) as Map<String, dynamic>;
  final previousCustomRaw = result['customFields'];
  final previousCustom = previousCustomRaw is List
      ? previousCustomRaw
            .whereType<Map>()
            .map((field) => field['name'])
            .whereType<String>()
            .toSet()
      : <String>{};
  final baseFields = (result['fields'] as List)
      .cast<Map>()
      .where((field) => !previousCustom.contains(field['name']))
      .map((field) => Map<String, dynamic>.from(field))
      .toList();
  final nextCustomNames = customFields.map((field) => field['name']).toSet();
  result['fields'] = [
    ...baseFields,
    ...customFields.map((field) => Map<String, dynamic>.from(field)),
  ];
  result['customFields'] = customFields
      .map((field) => Map<String, dynamic>.from(field))
      .toList();
  final rawUi = result['ui'];
  final ui = Map<String, dynamic>.from(
    rawUi is Map ? rawUi : const <String, dynamic>{},
  );
  final baseNames = baseFields.map((field) => field['name'] as String).toList();
  for (final key in const ['listColumns', 'formFields', 'detailFields']) {
    final configuredRaw = ui[key];
    final List<dynamic> configuredSource;
    if (configuredRaw is List) {
      configuredSource = configuredRaw;
    } else if (key == 'listColumns') {
      configuredSource = baseNames.take(4).toList();
    } else {
      configuredSource = baseNames;
    }
    final configured = configuredSource
        .whereType<String>()
        .where((name) => !previousCustom.contains(name))
        .toList();
    for (final name in nextCustomNames) {
      if (!configured.contains(name)) configured.add(name);
    }
    ui[key] = configured;
  }
  result['ui'] = ui;
  return result;
}

Map<String, dynamic> _docType({
  String moduleId = _moduleId,
  String name = 'Asset',
  int schemaVersion = 1,
  List<Map<String, dynamic>>? fields,
  String? referenceTo,
  String? createPermission,
}) {
  final selectedFields =
      fields ??
      [
        _textField(),
        if (referenceTo != null)
          {
            'name': 'parentAsset',
            'type': 'reference',
            'referenceTo': referenceTo,
            'required': false,
            'label': 'Parent asset',
            'labelKey': 'asset_register.asset.parent_asset',
          },
      ];
  final fieldNames = selectedFields.map((field) => field['name'] as String);
  final permissionNamespace = moduleId.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '_',
  );
  return {
    'name': name,
    'moduleId': moduleId,
    'schemaVersion': schemaVersion,
    'kind': 'operational',
    'fields': selectedFields,
    'permissions': {
      'read': 'extension.$permissionNamespace.${name.toLowerCase()}.read',
      'create':
          createPermission ??
          'extension.$permissionNamespace.${name.toLowerCase()}.create',
      'update': 'extension.$permissionNamespace.${name.toLowerCase()}.update',
    },
    'ui': {
      'listColumns': fieldNames.take(2).toList(),
      'formFields': fieldNames.toList(),
    },
    'label': name,
    'labelKey': 'asset_register.${name.toLowerCase()}.name',
  };
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  var sequence = 0;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      clock: () => DateTime.utc(2026, 10, 24, 2, sequence++),
      enforceLocalIdentity: false,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_extensions_');
    sequence = 0;
    await openStore();
  });

  test('store construction defaults to enforced local identity', () async {
    final enforced = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path:
          '${directory.path}${Platform.pathSeparator}default-enforcement.sqlite3',
    );
    try {
      await expectLater(
        enforced.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      await expectLater(
        enforced.createExtension(
          moduleId: 'com.example.s041_denied',
          displayName: 'Denied application',
          description: 'Must remain absent after anonymous denial.',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
    } finally {
      await enforced.close();
    }
    final observer = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path:
          '${directory.path}${Platform.pathSeparator}default-enforcement.sqlite3',
      enforceLocalIdentity: false,
    );
    try {
      expect(await observer.getExtension('com.example.s041_denied'), isNull);
    } finally {
      await observer.close();
    }
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> createActiveExtension({
    String moduleId = _moduleId,
    Map<String, dynamic>? docType,
  }) async {
    await store.createExtension(
      moduleId: moduleId,
      displayName: 'Asset Register',
      description: 'Track equipment assigned to each branch.',
    );
    await store.saveDocType(docType ?? _docType());
    await store.activate(moduleId);
  }

  test('Extension metadata and lifecycle survive database reopen', () async {
    await createActiveExtension();
    final beforeClose = (await store.getExtension(_moduleId))!;
    expect(beforeClose.state, ExtensionState.active);
    expect(beforeClose.authorityState, 'LOCAL_ONLY');

    await store.close();
    await openStore();

    final restored = (await store.getExtension(_moduleId))!;
    expect(restored.displayName, 'Asset Register');
    expect(restored.version, '0.1.0');
    expect(restored.state, ExtensionState.active);
    expect((await store.listDocTypes(_moduleId)).single['name'], 'Asset');
  });

  test(
    'Supported field values and explicit null survive SQLite reopen',
    () async {
      Map<String, dynamic> typedField(
        String name,
        String type, {
        bool required = false,
        Map<String, dynamic> extra = const {},
      }) => {
        'name': name,
        'type': type,
        'required': required,
        'label': name,
        'labelKey': 'asset_register.typed.${name.toLowerCase()}',
        ...extra,
      };

      const targetId = 'directory-record-1';
      const recordId = 'typed-record-1';
      final target = _docType(name: 'Directory', fields: [_textField()]);
      final typed = _docType(
        name: 'TypedAsset',
        fields: [
          typedField('name', 'text', required: true, extra: {'maxLength': 80}),
          typedField('notes', 'long_text', extra: {'maxLength': 2000}),
          typedField('quantity', 'integer', required: true),
          typedField(
            'amount',
            'decimal',
            required: true,
            extra: {'precision': 9},
          ),
          typedField('legacyAmount', 'decimal'),
          typedField('enabled', 'boolean'),
          typedField('unsetFlag', 'boolean'),
          typedField('dueDate', 'date', required: true),
          typedField('occurredAt', 'datetime', required: true),
          typedField(
            'status',
            'enum',
            required: true,
            extra: {
              'enumValues': ['active', 'retired'],
              'enumLabels': {
                'active': {
                  'label': 'Active',
                  'labelKey': 'asset_register.typed.status.active',
                },
                'retired': {
                  'label': 'Retired',
                  'labelKey': 'asset_register.typed.status.retired',
                },
              },
            },
          ),
          typedField(
            'directory',
            'reference',
            required: true,
            extra: {'referenceTo': 'Directory'},
          ),
          typedField('lines', 'table'),
          typedField(
            'defaultedText',
            'text',
            extra: {'maxLength': 80, 'default': 'Configured'},
          ),
          typedField(
            'nullableText',
            'text',
            extra: {
              'maxLength': 80,
              'default': 'Must not replace explicit null',
            },
          ),
          typedField('omittedText', 'text', extra: {'maxLength': 80}),
        ],
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );
      await store.saveDocType(target);
      await store.saveDocType(typed);
      await store.activate(_moduleId);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Directory',
        scope: _scope,
        recordId: targetId,
        values: const {'name': 'Workshop'},
      );
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'TypedAsset',
        scope: _scope,
        recordId: recordId,
        values: {
          'name': 'Pump',
          'notes': 'First line\nSecond line',
          'quantity': 0,
          'amount': 0.123456789,
          'legacyAmount': 123.456789,
          'enabled': false,
          'unsetFlag': null,
          'dueDate': '2024-02-29',
          'occurredAt': '2026-11-28T12:15:00-04:00',
          'status': 'active',
          'directory': targetId,
          'lines': const [
            {'code': 'SEAL-1', 'quantity': 2},
          ],
          'nullableText': null,
        },
      );
      expect(created.values['defaultedText'], 'Configured');
      expect(created.values.containsKey('omittedText'), isFalse);
      expect(created.values.containsKey('nullableText'), isTrue);
      expect(created.values['nullableText'], isNull);

      await store.close();
      await openStore();
      final reopened = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'TypedAsset',
        recordId: recordId,
        scope: _scope,
      ))!;
      expect(reopened.values, {
        'name': 'Pump',
        'notes': 'First line\nSecond line',
        'quantity': 0,
        'amount': 0.123456789,
        'legacyAmount': 123.456789,
        'enabled': false,
        'unsetFlag': null,
        'dueDate': '2024-02-29',
        'occurredAt': '2026-11-28T12:15:00-04:00',
        'status': 'active',
        'directory': targetId,
        'lines': [
          {'code': 'SEAL-1', 'quantity': 2},
        ],
        'defaultedText': 'Configured',
        'nullableText': null,
      });

      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'TypedAsset',
          scope: _scope,
          recordId: 'invalid-typed-record',
          values: {
            'name': 'Bad precision',
            'quantity': 1,
            'amount': 0.1234567891,
            'dueDate': '2026-02-29',
            'occurredAt': '2026-11-28T12:15:00',
            'status': 'active',
            'directory': targetId,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'TypedAsset',
          recordId: 'invalid-typed-record',
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'currentDate defaults are deterministic on record and child creation',
    () async {
      final metadata = _docType(
        name: 'DatedAsset',
        fields: [
          _textField(),
          {
            'name': 'createdOn',
            'type': 'date',
            'required': false,
            'default': {'context': currentDateDefaultContext},
            'label': 'Created on',
            'labelKey': 'asset_register.dated_asset.created_on',
          },
          {
            'name': 'selectedOn',
            'type': 'date',
            'required': false,
            'default': {'context': currentDateDefaultContext},
            'label': 'Selected on',
            'labelKey': 'asset_register.dated_asset.selected_on',
          },
          {
            'name': 'nullableText',
            'type': 'text',
            'required': false,
            'maxLength': 80,
            'default': 'Fallback',
            'label': 'Nullable text',
            'labelKey': 'asset_register.dated_asset.nullable_text',
          },
          {
            'name': 'lines',
            'type': 'table',
            'required': false,
            'label': 'Lines',
            'labelKey': 'asset_register.dated_asset.lines',
            'childDocType': {
              'name': 'DatedAssetLine',
              'label': 'Dated asset line',
              'labelKey': 'asset_register.dated_asset.line',
              'fields': [
                {
                  'name': 'effectiveOn',
                  'type': 'date',
                  'required': false,
                  'default': {'context': currentDateDefaultContext},
                  'label': 'Effective on',
                  'labelKey': 'asset_register.dated_asset.line.effective_on',
                },
              ],
            },
          },
        ],
      );
      await createActiveExtension(docType: metadata);
      final definition = DocTypeDefinition.fromJson(metadata);
      expect(store.defaultValuesForNewRecord(definition), {
        'createdOn': '2026-10-24',
        'selectedOn': '2026-10-24',
        'nullableText': 'Fallback',
      });

      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'DatedAsset',
        scope: _scope,
        recordId: 'dated-asset-1',
        values: {
          'name': 'Press',
          'selectedOn': '2030-05-06',
          'nullableText': null,
          'lines': [{}],
        },
      );
      expect(created.values['createdOn'], '2026-10-24');
      expect(created.values['selectedOn'], '2030-05-06');
      expect(created.values.containsKey('nullableText'), isTrue);
      expect(created.values['nullableText'], isNull);
      expect(
        (created.values['lines'] as List).single['effectiveOn'],
        '2026-10-24',
      );
      final exported = await store.exportBundle(_moduleId);
      expect(
        exported.docTypes
            .singleWhere((docType) => docType.name == 'DatedAsset')
            .fields
            .singleWhere((field) => field.name == 'createdOn')
            .defaultContext,
        currentDateDefaultContext,
      );

      await store.close();
      await openStore();
      final reopened = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'DatedAsset',
        recordId: 'dated-asset-1',
        scope: _scope,
      ))!;
      expect(reopened.values, created.values);
    },
  );

  test(
    'Adding a default does not rewrite historical records during reads or edits',
    () async {
      await createActiveExtension(docType: _docType());
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'asset-before-default',
        values: {'name': 'Before default'},
      );
      final next = _docType(
        schemaVersion: 2,
        fields: [
          _textField(),
          {
            'name': 'effectiveOn',
            'type': 'date',
            'required': false,
            'default': {'context': currentDateDefaultContext},
            'label': 'Effective on',
            'labelKey': 'asset_register.asset.effective_on',
          },
        ],
      );
      await store.saveDocType(next);
      var historical = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-before-default',
        scope: _scope,
      ))!;
      expect(historical.values.containsKey('effectiveOn'), isFalse);

      await store.close();
      await openStore();
      historical = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-before-default',
        scope: _scope,
      ))!;
      expect(historical.values.containsKey('effectiveOn'), isFalse);
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: historical.recordId,
        scope: _scope,
        expectedRevision: historical.revision,
        values: const {'name': 'Renamed'},
      );
      final edited = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-before-default',
        scope: _scope,
      ))!;
      expect(edited.values, {'name': 'Renamed'});
      expect(edited.values.containsKey('effectiveOn'), isFalse);
    },
  );

  test(
    'Official inventory package stores provisional offline creates and edits across SQLite restart',
    () async {
      const moduleId = 'com.ventio.inventory_operations';
      const productId = 'inventory-product-offline';
      const movementId = 'inventory-movement-offline';
      const productCommandId = '84000000-0000-4000-8000-000000000001';
      const movementCommandId = '84000000-0000-4000-8000-000000000002';
      const updateCommandId = '84000000-0000-4000-8000-000000000003';
      var queue = await LocalCommandQueue.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}commands.sqlite3',
      );
      try {
        final bundleJson = Map<String, dynamic>.from(
          jsonDecode(
                await File(
                  '../../examples/ventio_inventory_operations/extension.json',
                ).readAsString(),
              )
              as Map,
        );
        final bundle = ExtensionBundle.fromJson(bundleJson);
        await store.installBundle(bundle);
        await store.activate(moduleId);

        final product = await store.createRecord(
          moduleId: moduleId,
          docTypeName: 'Product',
          scope: _scope,
          recordId: productId,
          values: const {'quantity': 12.0},
        );
        final movement = await store.createRecord(
          moduleId: moduleId,
          docTypeName: 'Movement',
          scope: _scope,
          recordId: movementId,
          values: const {
            'lines': [
              {'product': productId, 'amount': 2.0, 'unitPrice': 0.5},
              {'product': productId, 'amount': 1.5, 'unitPrice': 0.4},
            ],
          },
        );
        expect(movement.values['documentNumber'], 'LOCAL-$movementId');
        expect(movement.values['total'], 1.6);
        expect(movement.values['lines'], [
          {
            'product': productId,
            'amount': 2.0,
            'unitPrice': 0.5,
            'lineTotal': 1.0,
          },
          {
            'product': productId,
            'amount': 1.5,
            'unitPrice': 0.4,
            'lineTotal': 0.6,
          },
        ]);

        final productCommand = ExtensionRecordCommand.create(
          commandId: productCommandId,
          tenantId: _scope.organizationId,
          companyId: _scope.companyId,
          branchId: _scope.branchId,
          recordId: productId,
          actorId: 'inventory-operator',
          deviceId: 'inventory-desktop',
          moduleId: moduleId,
          moduleVersion: '1.0.0',
          docType: 'Product',
          schemaVersion: 1,
          values: product.values,
        );
        await queue.enqueue(productCommand.envelope);
        await store.markRecordPending(
          recordId: productId,
          scope: _scope,
          commandId: productCommandId,
          operation: 'create',
        );

        final movementValues = Map<String, dynamic>.of(movement.values)
          ..remove('documentNumber');
        final movementCommand = ExtensionRecordCommand.create(
          commandId: movementCommandId,
          tenantId: _scope.organizationId,
          companyId: _scope.companyId,
          branchId: _scope.branchId,
          recordId: movementId,
          actorId: 'inventory-operator',
          deviceId: 'inventory-desktop',
          moduleId: moduleId,
          moduleVersion: '1.0.0',
          docType: 'Movement',
          schemaVersion: 1,
          values: movementValues,
          dependsOn: const [productCommandId],
        );
        await queue.enqueue(movementCommand.envelope);
        await store.markRecordPending(
          recordId: movementId,
          scope: _scope,
          commandId: movementCommandId,
          operation: 'create',
        );

        const hostMovementId = 'inventory-movement-host-accepted';
        await store.applyHostRecord(
          moduleId: moduleId,
          docTypeName: 'Movement',
          scope: _scope,
          recordId: hostMovementId,
          revision: 4,
          updatedAtUtc: DateTime.utc(2026, 10, 28),
          readableFields: const [
            'lines',
            'total',
            'documentNumber',
            'amendedFrom',
          ],
          writableFields: const ['lines'],
          creatableFields: const ['lines'],
          values: const {
            'documentNumber': 'INV-000021',
            'lines': [
              {'product': productId, 'amount': 2.0, 'unitPrice': 0.5},
            ],
          },
        );
        final edited = await store.updateRecord(
          moduleId: moduleId,
          docTypeName: 'Movement',
          recordId: hostMovementId,
          scope: _scope,
          expectedRevision: 4,
          values: const {
            'lines': [
              {'product': productId, 'amount': 3.0, 'unitPrice': 0.5},
            ],
          },
        );
        expect(edited.values['total'], 1.5);
        final updateCommand = ExtensionRecordCommand.update(
          commandId: updateCommandId,
          tenantId: _scope.organizationId,
          companyId: _scope.companyId,
          branchId: _scope.branchId,
          recordId: hostMovementId,
          expectedRevision: 4,
          actorId: 'inventory-operator',
          deviceId: 'inventory-desktop',
          moduleId: moduleId,
          moduleVersion: '1.0.0',
          docType: 'Movement',
          schemaVersion: 1,
          values: {'lines': edited.values['lines']},
        );
        await queue.enqueue(updateCommand.envelope);
        await store.markRecordPending(
          recordId: hostMovementId,
          scope: _scope,
          commandId: updateCommandId,
        );

        await queue.close();
        await store.close();
        await openStore();
        queue = await LocalCommandQueue.open(
          factory: databaseFactoryFfi,
          path: '${directory.path}${Platform.pathSeparator}commands.sqlite3',
        );
        final restoredMovement = await store.getRecord(
          moduleId: moduleId,
          docTypeName: 'Movement',
          recordId: movementId,
          scope: _scope,
        );
        final restoredEdit = await store.getRecord(
          moduleId: moduleId,
          docTypeName: 'Movement',
          recordId: hostMovementId,
          scope: _scope,
        );
        final pending = await queue.list(limit: 10);
        final pendingById = {
          for (final entry in pending) entry.envelope.commandId: entry,
        };
        expect(
          (await store.getExtension(moduleId))?.state,
          ExtensionState.active,
        );
        expect(restoredMovement?.values['documentNumber'], 'LOCAL-$movementId');
        expect(restoredMovement?.values['total'], 1.6);
        expect(restoredMovement?.pendingCommandId, movementCommandId);
        expect(restoredEdit?.values['total'], 1.5);
        expect(restoredEdit?.pendingCommandId, updateCommandId);
        expect(pendingById.keys, {
          productCommandId,
          movementCommandId,
          updateCommandId,
        });
        expect(pendingById[movementCommandId]!.envelope.dependsOn, [
          productCommandId,
        ]);
        expect(
          (pendingById[movementCommandId]!.envelope.payload['values']
                  as Map<String, dynamic>)
              .containsKey('documentNumber'),
          isFalse,
        );
        expect(pending.every((entry) => entry.isPending), isTrue);
      } finally {
        await queue.close();
      }
    },
  );

  test(
    'Saved report definitions persist and export with package labels',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Track assets.',
      );
      final asset = _docType();
      asset['labelKey'] = 'extension.com_example_asset_register.asset.name';
      (asset['fields'] as List).first['labelKey'] =
          'extension.com_example_asset_register.asset.field_name';
      await store.saveDocType(asset);
      final report = {
        'id': 'asset_count',
        'docType': 'Asset',
        'label': 'Asset count',
        'labelKey': 'extension.com_example_asset_register.report.asset_count',
        'filters': ['name'],
        'groupBy': 'name',
        'sortBy': 'asset_count',
        'descending': false,
        'aggregates': [
          {
            'id': 'asset_count',
            'operation': 'count',
            'label': 'Count',
            'labelKey':
                'extension.com_example_asset_register.report.asset_count.count',
          },
        ],
      };
      await store.saveReportDefinition(moduleId: _moduleId, metadata: report);
      final saved = (await store.getExtension(_moduleId))!;
      expect(saved.version, '0.1.1');
      expect(saved.reportDefinitions.single['id'], 'asset_count');
      await store.close();
      await openStore();
      final restored = (await store.getExtension(_moduleId))!;
      expect(restored.reportDefinitions.single['filters'], ['name']);
      final bundle = await store.exportBundle(_moduleId);
      final roundTrip = ExtensionBundle.fromJson(bundle.toJson());
      expect(roundTrip.reports.single.id, 'asset_count');
      expect(
        roundTrip
            .englishCatalog['extension.com_example_asset_register.report.asset_count.count'],
        'Count',
      );
    },
  );

  test(
    'Saved print formats persist and export with English package labels',
    () async {
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
        clock: () => DateTime.utc(2026, 10, 24, 2, sequence++),
        enforceLocalIdentity: true,
      );
      await store.createLocalWorkspace(
        workspaceName: 'Print format authoring workspace',
        ownerDisplayName: 'Print format owner',
        username: 'print-owner',
        password: 'Print-Owner-Password-2026!',
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Track assets.',
      );
      final asset = _docType();
      asset['labelKey'] = 'extension.com_example_asset_register.asset.name';
      (asset['fields'] as List).first['labelKey'] =
          'extension.com_example_asset_register.asset.field_name';
      await store.saveDocType(asset);
      await store.savePrintFormatDefinition(
        moduleId: _moduleId,
        metadata: const {
          'id': 'asset_receipt',
          'docType': 'Asset',
          'label': 'Asset receipt',
          'labelKey':
              'extension.com_example_asset_register.print.asset_receipt',
          'pageSize': 'a4',
          'orientation': 'portrait',
          'blocks': [
            {'type': 'field', 'field': 'name'},
            {'type': 'page_break'},
            {'type': 'field', 'field': 'name'},
          ],
        },
      );
      expect(
        (await store.getExtension(_moduleId))!.printFormatDefinitions,
        hasLength(1),
      );
      await store.close();
      await openStore();
      final bundle = await store.exportBundle(_moduleId);
      expect(bundle.printFormats.single.id, 'asset_receipt');
      expect(
        bundle
            .englishCatalog['extension.com_example_asset_register.print.asset_receipt'],
        'Asset receipt',
      );
      final installed = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}installed.sqlite3',
        enforceLocalIdentity: false,
      );
      await installed.installBundle(bundle);
      expect(
        (await installed.getExtension(
          _moduleId,
        ))!.printFormatDefinitions.single['id'],
        'asset_receipt',
      );
      await installed.close();
    },
  );

  test(
    'Accepted governed operation receipt reconciles status and official number',
    () async {
      final definition =
          _docType(
              fields: [
                _textField(),
                {
                  ..._textField(
                    name: 'documentNumber',
                    required: false,
                    maxLength: 64,
                  ),
                  'readOnly': true,
                },
              ],
            )
            ..['naming'] = {
              'seriesId': 'asset',
              'field': 'documentNumber',
              'prefix': 'AST-',
              'padding': 4,
            };
      await createActiveExtension(docType: definition);
      final local = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Pump'},
        recordId: 'operation-result-record',
      );
      await store.applyHostRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: local.recordId,
        revision: 1,
        values: const {'name': 'Pump', 'documentNumber': 'LOCAL-PUMP'},
        updatedAtUtc: DateTime.utc(2026, 10, 24),
      );
      await store.markRecordPending(
        recordId: local.recordId,
        scope: _scope,
        commandId: 'submit-command',
      );
      await store.applyHostReceipt(
        recordId: local.recordId,
        scope: _scope,
        commandId: 'submit-command',
        receipt: CommandReceipt(
          commandId: 'submit-command',
          status: 'ACCEPTED',
          hostRevision: 2,
          scopeCursor: 'scope-v1-2',
        ),
        documentStatus: 1,
        valueUpdates: const {'documentNumber': 'AST-0001'},
      );
      final reconciled = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: local.recordId,
        scope: _scope,
      ))!;
      expect(reconciled.documentStatus, 1);
      expect(reconciled.values['documentNumber'], 'AST-0001');
      expect(reconciled.hostRevision, 2);
      expect(reconciled.pendingCommandId, isNull);
      expect(reconciled.authorityState, 'HOST_ACCEPTED');
    },
  );

  test('Amend stores and reconciles a durable local draft copy', () async {
    final definition =
        _docType(
            name: 'Movement',
            fields: [
              _textField(),
              {
                ..._textField(
                  name: 'documentNumber',
                  required: false,
                  maxLength: 64,
                ),
                'readOnly': true,
              },
              {
                'name': 'amendedFrom',
                'type': 'reference',
                'referenceTo': 'Movement',
                'required': false,
                'readOnly': true,
                'label': 'Amended From',
                'labelKey': 'asset_register.movement.amended_from',
              },
              {
                'name': 'lines',
                'type': 'table',
                'required': true,
                'label': 'Lines',
                'labelKey': 'asset_register.movement.lines',
                'childDocType': {
                  'name': 'MovementLine',
                  'label': 'Movement line',
                  'labelKey': 'asset_register.movement.line',
                  'fields': [
                    {
                      'name': 'description',
                      'type': 'text',
                      'required': true,
                      'label': 'Description',
                      'labelKey': 'asset_register.movement.description',
                    },
                  ],
                },
              },
            ],
          )
          ..['naming'] = {
            'seriesId': 'movement',
            'field': 'documentNumber',
            'prefix': 'MOV-',
            'padding': 4,
          };
    await createActiveExtension(docType: definition);
    final source = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      scope: _scope,
      values: const {
        'name': 'Original movement',
        'lines': [
          {'description': 'First line'},
          {'description': 'Second line'},
        ],
      },
      recordId: 'movement-source',
    );
    await store.applyHostRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      scope: _scope,
      recordId: source.recordId,
      revision: 1,
      values: const {
        'name': 'Original movement',
        'documentNumber': 'MOV-0001',
        'lines': [
          {'description': 'First line'},
          {'description': 'Second line'},
        ],
      },
      updatedAtUtc: DateTime.utc(2026, 10, 24),
    );
    await store.markRecordPending(
      recordId: source.recordId,
      scope: _scope,
      commandId: 'submit-source',
    );
    await store.applyHostReceipt(
      recordId: source.recordId,
      scope: _scope,
      commandId: 'submit-source',
      receipt: CommandReceipt(
        commandId: 'submit-source',
        status: 'ACCEPTED',
        hostRevision: 2,
      ),
      documentStatus: 1,
    );
    await expectLater(
      store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Movement',
        recordId: source.recordId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Must remain immutable'},
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'DOCUMENT_NOT_DRAFT',
        ),
      ),
    );
    await store.markRecordPending(
      recordId: source.recordId,
      scope: _scope,
      commandId: 'cancel-source',
    );
    await store.applyHostReceipt(
      recordId: source.recordId,
      scope: _scope,
      commandId: 'cancel-source',
      receipt: CommandReceipt(
        commandId: 'cancel-source',
        status: 'ACCEPTED',
        hostRevision: 3,
      ),
      documentStatus: 2,
    );

    final amendment = await store.createAmendmentDraft(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      sourceRecordId: source.recordId,
      scope: _scope,
      expectedSourceRevision: 3,
      commandId: 'amend-local-copy',
      linkField: 'amendedFrom',
    );
    expect(amendment.recordId, 'amend-local-copy');
    expect(amendment.documentStatus, 0);
    expect(amendment.authorityState, 'PENDING');
    expect(amendment.pendingCommandId, 'amend-local-copy');
    expect(amendment.values['amendedFrom'], source.recordId);
    expect(amendment.values['documentNumber'], 'LOCAL-amend-local-copy');
    expect(amendment.values['lines'], source.values['lines']);
    final retriedAmendment = await store.createAmendmentDraft(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      sourceRecordId: source.recordId,
      scope: _scope,
      expectedSourceRevision: 3,
      commandId: 'amend-local-copy',
      linkField: 'amendedFrom',
    );
    expect(retriedAmendment.recordId, amendment.recordId);
    expect(retriedAmendment.values['amendedFrom'], source.recordId);
    await expectLater(
      store.createAmendmentDraft(
        moduleId: _moduleId,
        docTypeName: 'Movement',
        sourceRecordId: source.recordId,
        scope: _scope,
        expectedSourceRevision: 3,
        commandId: 'another-local-amendment',
        linkField: 'amendedFrom',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'AMENDMENT_ALREADY_ACTIVE',
        ),
      ),
    );

    await store.close();
    await openStore();
    final persisted = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      recordId: amendment.recordId,
      scope: _scope,
    ))!;
    expect(persisted.values['lines'], amendment.values['lines']);
    expect(persisted.pendingCommandId, amendment.pendingCommandId);
    expect(persisted.documentStatus, 0);

    await store.applyHostReceipt(
      recordId: source.recordId,
      scope: _scope,
      commandId: amendment.recordId,
      receipt: CommandReceipt(
        commandId: amendment.recordId,
        status: 'ACCEPTED',
        hostRevision: 3,
      ),
    );
    await store.applyHostReceipt(
      recordId: amendment.recordId,
      scope: _scope,
      commandId: amendment.recordId,
      receipt: CommandReceipt(
        commandId: amendment.recordId,
        status: 'ACCEPTED',
        hostRevision: 1,
        output: const {'amendedRecordId': 'amend-local-copy'},
      ),
      operation: 'amend',
      documentStatus: 0,
    );
    final acceptedSource = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      recordId: source.recordId,
      scope: _scope,
    ))!;
    final acceptedAmendment = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      recordId: amendment.recordId,
      scope: _scope,
    ))!;
    expect(acceptedSource.documentStatus, 2);
    expect(acceptedSource.hostRevision, 3);
    expect(acceptedSource.pendingCommandId, isNull);
    expect(acceptedAmendment.authorityState, 'HOST_ACCEPTED');
    expect(acceptedAmendment.hostRevision, 1);
    expect(acceptedAmendment.documentStatus, 0);

    await store.markRecordPending(
      recordId: amendment.recordId,
      scope: _scope,
      commandId: 'cancel-amendment-copy',
    );
    final amendmentReplayDuringFollowUp = await store.createAmendmentDraft(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      sourceRecordId: source.recordId,
      scope: _scope,
      expectedSourceRevision: 3,
      commandId: amendment.recordId,
      linkField: 'amendedFrom',
    );
    expect(amendmentReplayDuringFollowUp.recordId, amendment.recordId);
    expect(
      amendmentReplayDuringFollowUp.pendingCommandId,
      'cancel-amendment-copy',
    );
    await store.applyHostReceipt(
      recordId: amendment.recordId,
      scope: _scope,
      commandId: 'cancel-amendment-copy',
      receipt: CommandReceipt(
        commandId: 'cancel-amendment-copy',
        status: 'ACCEPTED',
        hostRevision: 2,
      ),
      documentStatus: 2,
    );
    final rejectedDraft = await store.createAmendmentDraft(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      sourceRecordId: source.recordId,
      scope: _scope,
      expectedSourceRevision: 3,
      commandId: 'amend-rejected-copy',
      linkField: 'amendedFrom',
    );
    final rejectedReceipt = CommandReceipt(
      commandId: 'amend-rejected-copy',
      status: 'REJECTED',
      reasonCode: 'PERMISSION_DENIED',
    );
    await store.applyHostReceipt(
      recordId: source.recordId,
      scope: _scope,
      commandId: 'amend-rejected-copy',
      receipt: rejectedReceipt,
    );
    await store.applyHostReceipt(
      recordId: rejectedDraft.recordId,
      scope: _scope,
      commandId: 'amend-rejected-copy',
      receipt: rejectedReceipt,
      operation: 'amend',
    );
    final rejectedAmendment = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Movement',
      recordId: rejectedDraft.recordId,
      scope: _scope,
    ))!;
    expect(rejectedAmendment.authorityState, 'REJECTED');
    expect(rejectedAmendment.hostRevision, isNull);
    expect(rejectedAmendment.values['lines'], amendment.values['lines']);
  });

  test(
    'Draft delete tombstones are hidden and rejected pending deletes restore',
    () async {
      final definition = _docType();
      definition['operations'] = ['read', 'create', 'update', 'delete'];
      (definition['permissions'] as Map<String, dynamic>)['delete'] =
          'extension.com_example_asset_register.asset.delete';
      await createActiveExtension(docType: definition);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Pump'},
        recordId: 'asset-delete-queued',
      );
      await store.markRecordPending(
        recordId: 'asset-delete-queued',
        scope: _scope,
        commandId: 'delete-command-1',
        operation: 'delete',
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-delete-queued',
          scope: _scope,
        ),
        isNull,
      );
      await store.applyHostReceipt(
        recordId: 'asset-delete-queued',
        scope: _scope,
        commandId: 'delete-command-1',
        operation: 'delete',
        receipt: CommandReceipt(
          commandId: 'delete-command-1',
          status: 'REJECTED',
          reasonCode: 'PERMISSION_DENIED',
        ),
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-delete-queued',
          scope: _scope,
        ))?.values['name'],
        'Pump',
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Valve'},
        recordId: 'asset-delete-stale-receipt',
      );
      await store.markRecordPending(
        recordId: 'asset-delete-stale-receipt',
        scope: _scope,
        commandId: 'delete-command-2',
        operation: 'delete',
      );
      await store.applyHostReceipt(
        recordId: 'asset-delete-stale-receipt',
        scope: _scope,
        commandId: 'older-update-command',
        receipt: CommandReceipt(
          commandId: 'older-update-command',
          status: 'ACCEPTED',
          hostRevision: 2,
          scopeCursor: 'scope-v1-2',
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-delete-stale-receipt',
          scope: _scope,
        ),
        isNull,
      );
      await store.applyHostReceipt(
        recordId: 'asset-delete-stale-receipt',
        scope: _scope,
        commandId: 'delete-command-2',
        operation: 'delete',
        receipt: CommandReceipt(
          commandId: 'delete-command-2',
          status: 'REJECTED',
          reasonCode: 'PERMISSION_DENIED',
        ),
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-delete-stale-receipt',
          scope: _scope,
        ))?.values['name'],
        'Valve',
      );
      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-delete-queued',
        scope: _scope,
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-delete-queued',
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'Module identifiers are validated and duplicate installs fail closed',
    () async {
      await expectLater(
        store.createExtension(
          moduleId: 'Invalid Module ID',
          displayName: 'Invalid',
          description: '',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_MODULE_ID',
          ),
        ),
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );
      await expectLater(
        store.createExtension(
          moduleId: _moduleId,
          displayName: 'Duplicate Asset Register',
          description: '',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'DUPLICATE_MODULE',
          ),
        ),
      );
      expect((await store.listExtensions()).map((item) => item.moduleId), [
        _moduleId,
      ]);
    },
  );

  test('Long text and table values survive SQLite record restart', () async {
    final metadata = _docType(
      fields: [
        _textField(),
        {
          'name': 'notes',
          'type': 'long_text',
          'required': true,
          'maxLength': 2000,
          'label': 'Notes',
          'labelKey': 'extension.com_example_asset_register.asset.notes',
        },
        {
          'name': 'lines',
          'type': 'table',
          'required': false,
          'label': 'Lines',
          'labelKey': 'extension.com_example_asset_register.asset.lines',
        },
      ],
    );
    metadata['labelKey'] = 'extension.com_example_asset_register.asset.name';
    (metadata['fields'] as List).first['labelKey'] =
        'extension.com_example_asset_register.asset.field.name.label';
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await store.saveDocType(metadata);
    await store.activate(_moduleId);
    final values = <String, dynamic>{
      'name': 'Pump',
      'notes': 'Long service description',
      'lines': [
        {'itemCode': 'SEAL-1', 'quantity': 2},
      ],
    };
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: values,
      recordId: 'asset-typed-fields',
    );
    final roundTrip = ExtensionBundle.fromJson(
      (await store.exportBundle(_moduleId)).toJson(),
    );
    expect(roundTrip.docTypes.single.fields.map((field) => field.type), [
      'text',
      'long_text',
      'table',
    ]);

    await store.close();
    await openStore();
    final restored = await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-typed-fields',
      scope: _scope,
    );
    expect(restored!.values, values);
  });

  test(
    'Typed child rows validate references and survive SQLite restart',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );
      final product = _docType(name: 'Product');
      product['labelKey'] =
          'extension.com_example_asset_register.product.label';
      (product['fields'] as List).first['labelKey'] =
          'extension.com_example_asset_register.product.name';
      await store.saveDocType(product);

      final order = _docType(
        name: 'Order',
        fields: [
          _textField(),
          {
            'name': 'lines',
            'type': 'table',
            'required': true,
            'label': 'Lines',
            'labelKey': 'extension.com_example_asset_register.order.lines',
            'childDocType': {
              'name': 'OrderLine',
              'label': 'Order line',
              'labelKey':
                  'extension.com_example_asset_register.order.order_line',
              'fields': [
                {
                  'name': 'product',
                  'type': 'reference',
                  'referenceTo': 'Product',
                  'required': true,
                  'label': 'Product',
                  'labelKey':
                      'extension.com_example_asset_register.order.line_product',
                },
                {
                  'name': 'quantity',
                  'type': 'integer',
                  'required': true,
                  'default': 1,
                  'minValue': 1,
                  'label': 'Quantity',
                  'labelKey':
                      'extension.com_example_asset_register.order.line_quantity',
                },
                {
                  'name': 'unitPrice',
                  'type': 'decimal',
                  'required': false,
                  'precision': 2,
                  'default': 0.25,
                  'label': 'Unit price',
                  'labelKey':
                      'extension.com_example_asset_register.order.unit_price',
                },
                {
                  'name': 'lineTotal',
                  'type': 'decimal',
                  'required': true,
                  'precision': 2,
                  'calculation': {
                    'type': 'multiply',
                    'leftField': 'quantity',
                    'rightField': 'unitPrice',
                  },
                  'label': 'Line total',
                  'labelKey':
                      'extension.com_example_asset_register.order.line_total',
                },
              ],
            },
          },
          {
            'name': 'total',
            'type': 'decimal',
            'required': true,
            'precision': 2,
            'readOnly': true,
            'calculation': {
              'type': 'sum',
              'rowsField': 'lines',
              'valueField': 'lineTotal',
            },
            'label': 'Total',
            'labelKey': 'extension.com_example_asset_register.order.total',
          },
        ],
      );
      order['labelKey'] = 'extension.com_example_asset_register.order.label';
      (order['fields'] as List).first['labelKey'] =
          'extension.com_example_asset_register.order.name';
      await store.saveDocType(order);
      await store.activate(_moduleId);
      final childBundle = await store.exportBundle(_moduleId);
      final childRoundTrip = ExtensionBundle.fromJson(
        ExtensionBundle.fromJson(childBundle.toJson()).toJson(),
      );
      expect(
        childRoundTrip.docTypes
            .singleWhere((docType) => docType.name == 'Order')
            .fields
            .singleWhere((field) => field.name == 'lines')
            .childDocType
            ?.fields
            .singleWhere((field) => field.name == 'product')
            .labelKey,
        'extension.com_example_asset_register.order.line_product',
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Product',
        scope: _scope,
        recordId: 'product-1',
        values: {'name': 'Gear'},
      );
      final values = {
        'name': 'Order A',
        'lines': [
          {'product': 'product-1'},
        ],
      };
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-1',
        values: values,
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-1',
        expectedRevision: 1,
        values: {
          'lines': [
            {'product': 'product-1', 'quantity': 2, 'unitPrice': 0.25},
          ],
        },
      );
      final restoredValue = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-1',
      ))!.values;
      expect(restoredValue['lines'], [
        {
          'product': 'product-1',
          'quantity': 2,
          'unitPrice': 0.25,
          'lineTotal': 0.5,
        },
      ]);
      expect(restoredValue['total'], 0.5);

      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
          recordId: 'order-bad-reference',
          values: {
            'name': 'Invalid',
            'lines': [
              {'product': 'missing-product'},
            ],
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_REFERENCE',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
          recordId: 'order-bad-reference',
        ),
        isNull,
      );

      await store.close();
      await openStore();
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
          recordId: 'order-1',
        ))!.values,
        restoredValue,
      );
    },
  );

  test(
    'Field defaults persist and read-only fields reject client changes',
    () async {
      final definition = _docType(
        fields: [
          _textField(),
          {
            'name': 'status',
            'type': 'text',
            'required': true,
            'maxLength': 40,
            'default': 'Pending review',
            'readOnly': true,
            'label': 'Status',
            'labelKey': 'extension.com_example_asset_register.asset.status',
          },
        ],
      );
      await createActiveExtension(docType: definition);
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Pump'},
        recordId: 'asset-default-field',
      );
      expect(created.values['status'], 'Pending review');
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: const {'name': 'Unsafe', 'status': 'Approved'},
          recordId: 'asset-readonly-create',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'READ_ONLY_FIELD',
          ),
        ),
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: const {'status': 'Approved'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'READ_ONLY_FIELD',
          ),
        ),
      );
      await store.close();
      await openStore();
      final restored = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      );
      expect(restored!.values['status'], 'Pending review');
    },
  );

  test(
    'Naming series drafts use a provisional label without client input',
    () async {
      final definition =
          _docType(
              fields: [
                _textField(),
                {
                  'name': 'documentNumber',
                  'type': 'text',
                  'required': false,
                  'readOnly': true,
                  'maxLength': 64,
                  'label': 'Document Number',
                  'labelKey': 'asset_register.asset.document_number',
                },
              ],
            )
            ..['naming'] = {
              'seriesId': 'asset-series',
              'field': 'documentNumber',
              'prefix': 'AST-',
              'padding': 6,
            };
      await createActiveExtension(docType: definition);
      const recordId = 'a1000000-0000-4000-8000-000000000001';
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Pump'},
        recordId: recordId,
      );
      expect(created.values['documentNumber'], 'LOCAL-$recordId');
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: const {'name': 'Forged', 'documentNumber': 'AST-000001'},
          recordId: 'a1000000-0000-4000-8000-000000000002',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'READ_ONLY_FIELD',
          ),
        ),
      );
      await store.close();
      await openStore();
      final restored = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: recordId,
        scope: _scope,
      );
      expect(restored!.values['documentNumber'], 'LOCAL-$recordId');
    },
  );

  test('Host scope profile persists across a database reopen', () async {
    const profile = HostConnectionProfile(
      endpoint: 'https://host.example.test:8443',
      tenantId: 'tenant-west',
      companyId: 'company-west',
      branchId: 'branch-7',
      actorId: 'user-west',
      deviceId: 'desktop-west',
    );
    await store.saveHostProfile(profile);
    await store.close();
    await openStore();

    final restored = await store.getHostProfile();
    expect(restored?.endpoint, profile.endpoint);
    expect(restored?.tenantId, profile.tenantId);
    expect(restored?.companyId, profile.companyId);
    expect(restored?.branchId, profile.branchId);
    expect(restored?.actorId, profile.actorId);
    expect(restored?.deviceId, profile.deviceId);
    await store.clearHostProfile();
    expect(await store.getHostProfile(), isNull);
  });

  test('Version-five stores migrate scoped Host record denial state', () async {
    final legacyPath =
        '${directory.path}${Platform.pathSeparator}legacy_v5.sqlite3';
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyPath,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE local_extensions (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              dependencies_json TEXT NOT NULL DEFAULT '{}',
              state TEXT NOT NULL,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    await legacy.close();

    const profile = HostConnectionProfile(
      endpoint: 'https://host.example.test',
      tenantId: 'tenant-west',
      companyId: 'company-west',
      branchId: 'branch-7',
      actorId: 'user-west',
      deviceId: 'desktop-west',
    );
    var migrated = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: legacyPath,
      enforceLocalIdentity: false,
    );
    await migrated.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await migrated.markHostRecordReadDenied(
      profile: profile,
      moduleId: _moduleId,
      reasonCode: 'PERMISSION_DENIED',
    );
    expect(
      await migrated.hasHostRecordReadDenial(
        profile: profile,
        moduleId: _moduleId,
      ),
      isTrue,
    );
    await migrated.close();

    migrated = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: legacyPath,
      enforceLocalIdentity: false,
    );
    try {
      expect(
        await migrated.hasHostRecordReadDenial(
          profile: profile,
          moduleId: _moduleId,
        ),
        isTrue,
      );
      expect(
        await migrated.hasHostRecordReadDenial(
          profile: const HostConnectionProfile(
            endpoint: 'https://host.example.test',
            tenantId: 'tenant-west',
            companyId: 'company-west',
            branchId: 'branch-7',
            actorId: 'another-user',
            deviceId: 'desktop-west',
          ),
          moduleId: _moduleId,
        ),
        isFalse,
      );
      await migrated.clearHostRecordReadDenial(
        profile: profile,
        moduleId: _moduleId,
      );
      expect(
        await migrated.hasHostRecordReadDenial(
          profile: profile,
          moduleId: _moduleId,
        ),
        isFalse,
      );
    } finally {
      await migrated.close();
    }
  });

  test(
    'Host receipts and refreshes preserve provisional offline edits',
    () async {
      await createActiveExtension();
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Host accepted'},
        recordId: 'host-record-1',
      );
      await store.markRecordPending(
        recordId: created.recordId,
        scope: _scope,
        commandId: 'create-command',
      );
      await store.applyHostReceipt(
        recordId: created.recordId,
        scope: _scope,
        commandId: 'create-command',
        receipt: CommandReceipt(
          commandId: 'create-command',
          status: 'ACCEPTED',
          hostRevision: 1,
        ),
      );
      final accepted = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(accepted.authorityState, 'HOST_ACCEPTED');
      expect(accepted.hostRevision, 1);

      final edited = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Offline edit'},
      );
      expect(edited.authorityState, 'LOCAL_ONLY');
      expect(edited.hostRevision, 1);
      await store.applyHostRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: created.recordId,
        revision: 1,
        values: const {'name': 'Host accepted'},
        updatedAtUtc: DateTime.utc(2026, 10, 24, 1),
      );
      final preserved = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(preserved.values['name'], 'Offline edit');
      expect(preserved.hostRevision, 1);

      await store.markRecordPending(
        recordId: created.recordId,
        scope: _scope,
        commandId: 'update-command',
      );
      await store.applyHostReceipt(
        recordId: created.recordId,
        scope: _scope,
        commandId: 'update-command',
        receipt: CommandReceipt(
          commandId: 'update-command',
          status: 'ACCEPTED',
          hostRevision: 2,
        ),
      );
      final resolved = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(resolved.authorityState, 'HOST_ACCEPTED');
      expect(resolved.pendingCommandId, isNull);
      expect(resolved.hostRevision, 2);
    },
  );

  test(
    'Host field masks scrub cached values and constrain partial edits',
    () async {
      final protected = _textField(name: 'secret', required: false)
        ..['readPermission'] =
            'extension.com_example_asset_register.asset.secret_read'
        ..['writePermission'] =
            'extension.com_example_asset_register.asset.secret_write';
      await createActiveExtension(
        docType: _docType(
          fields: [
            _textField(name: 'name'),
            _textField(name: 'description', required: false),
            protected,
          ],
        ),
      );
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {
          'name': 'Visible value',
          'description': 'Preserve this value',
          'secret': 'cached private value',
        },
        recordId: 'field-masked-record',
      );
      await store.applyHostFieldPermissions(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        readableFields: const ['name', 'description'],
        writableFields: const ['name'],
        creatableFields: const ['name'],
      );
      final masked = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(masked.values, {
        'name': 'Visible value',
        'description': 'Preserve this value',
      });
      expect(masked.readableFields, {'name', 'description'});
      expect(masked.writableFields, {'name'});
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: masked.revision,
          values: const {'secret': 'forged local edit'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: masked.revision,
        values: const {'name': 'Updated visible value'},
      );
      expect(updated.values, {
        'name': 'Updated visible value',
        'description': 'Preserve this value',
      });
      expect(
        await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          search: 'cached private value',
        ),
        isEmpty,
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          filterField: 'secret',
          filterContains: 'cached',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          sortField: 'secret',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          filterField: 'description',
          filterContains: 'Preserve',
          readableFields: const {'name'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          filterField: 'unknown_field',
          filterContains: 'value',
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          sortField: 'unknown_field',
        ),
        throwsArgumentError,
      );
      final visible = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        filterField: 'name',
        filterContains: 'Updated',
        sortField: 'name',
      );
      expect(visible, hasLength(1));
      expect(visible.single.values, {
        'name': 'Updated visible value',
        'description': 'Preserve this value',
      });
    },
  );

  test(
    'calculation masks hide outputs or reject missing inputs atomically',
    () async {
      final quantity = {
        'name': 'quantity',
        'type': 'integer',
        'required': true,
        'label': 'Quantity',
        'labelKey': 'asset_register.asset.quantity',
      };
      final description = _textField(name: 'description', required: false);
      final total = {
        'name': 'total',
        'type': 'integer',
        'required': true,
        'readOnly': true,
        'calculation': {
          'type': 'expression',
          'version': 1,
          'expression': {
            'op': 'add',
            'left': {'op': 'field', 'name': 'quantity'},
            'right': {'op': 'literal', 'value': '1'},
          },
          'rounding': 'reject',
        },
        'label': 'Total',
        'labelKey': 'asset_register.asset.total',
      };
      await createActiveExtension(
        docType: _docType(fields: [quantity, description, total]),
      );

      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'masked-calculation-create',
          readableFields: const ['description', 'total'],
          writableFields: const ['description'],
          creatableFields: const ['description'],
          values: const {
            'quantity': 4,
            'description': 'should not be stored',
            'total': 999,
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'masked-calculation-create',
          scope: _scope,
        ),
        isNull,
      );

      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'masked-calculation-update',
        values: const {'quantity': 4, 'description': 'Original', 'total': 999},
      );
      expect(created.values['total'], 5);
      final recomputed = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: const {'quantity': 5, 'total': -999},
      );
      expect(recomputed.values['total'], 6);
      final projected = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: recomputed.revision,
        readableFields: const ['quantity', 'description'],
        writableFields: const ['quantity', 'description'],
        creatableFields: const ['quantity', 'description'],
        values: const {'quantity': 6},
      );
      expect(projected.values, {'quantity': 6, 'description': 'Original'});
      expect(projected.values, isNot(contains('total')));

      await store.applyHostFieldPermissions(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        readableFields: const ['description', 'total'],
        writableFields: const ['description'],
        creatableFields: const ['description'],
      );
      final before = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(before.values.containsKey('quantity'), isFalse);
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: before.revision,
          values: const {'description': 'must remain unchanged'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      final after = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(after.revision, before.revision);
      expect(after.values, before.values);
    },
  );

  test('Conflict and rejection receipts preserve the local draft', () async {
    await createActiveExtension();
    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Host value'},
      recordId: 'conflicted-record',
    );
    await store.markRecordPending(
      recordId: created.recordId,
      scope: _scope,
      commandId: 'create-command',
    );
    await store.applyHostReceipt(
      recordId: created.recordId,
      scope: _scope,
      commandId: 'create-command',
      receipt: CommandReceipt(
        commandId: 'create-command',
        status: 'ACCEPTED',
        hostRevision: 1,
      ),
    );
    final localEdit = await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
      expectedRevision: 1,
      values: const {'name': 'Local edit'},
    );
    await store.markRecordPending(
      recordId: localEdit.recordId,
      scope: _scope,
      commandId: 'update-command',
    );
    await store.applyHostReceipt(
      recordId: created.recordId,
      scope: _scope,
      commandId: 'update-command',
      receipt: CommandReceipt(
        commandId: 'update-command',
        status: 'CONFLICT',
        reasonCode: 'REVISION_CONFLICT',
        currentRevision: 2,
      ),
    );
    await expectLater(
      store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: localEdit.revision,
        values: const {'name': 'Unsafe automatic rebase'},
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'CONFLICT_SNAPSHOT_REQUIRED',
        ),
      ),
    );
    await store.applyHostRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: created.recordId,
      revision: 1,
      values: const {'name': 'Stale Host value'},
      updatedAtUtc: DateTime.utc(2026, 10, 23),
    );
    var conflicted = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    ))!;
    expect(conflicted.conflictValues, isNull);
    await store.applyHostRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: created.recordId,
      revision: 2,
      values: const {'name': 'Concurrent Host value'},
      updatedAtUtc: DateTime.utc(2026, 10, 24),
    );
    conflicted = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    ))!;
    expect(conflicted.authorityState, 'CONFLICT');
    expect(conflicted.hostRevision, 2);
    expect(conflicted.values['name'], 'Local edit');
    expect(conflicted.conflictRevision, 2);
    expect(conflicted.conflictValues?['name'], 'Concurrent Host value');

    final rebased = await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
      expectedRevision: conflicted.revision,
      values: const {'name': 'Reviewed local draft'},
    );
    expect(rebased.hostRevision, 2);
    expect(rebased.authorityState, 'LOCAL_ONLY');
    await store.markRecordPending(
      recordId: rebased.recordId,
      scope: _scope,
      commandId: 'rebased-command',
    );
    await store.applyHostReceipt(
      recordId: rebased.recordId,
      scope: _scope,
      commandId: 'rebased-command',
      receipt: CommandReceipt(
        commandId: 'rebased-command',
        status: 'REJECTED',
        reasonCode: 'PERMISSION_DENIED',
      ),
    );
    conflicted = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    ))!;
    expect(conflicted.authorityState, 'REJECTED');
    expect(conflicted.pendingCommandId, isNull);
    expect(conflicted.hostRevision, 2);
    expect(conflicted.values['name'], 'Reviewed local draft');
  });

  test('Conflict can explicitly adopt the latest Host snapshot', () async {
    await createActiveExtension();
    final record = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Local draft'},
      recordId: 'host-adoption-record',
    );
    await store.markRecordPending(
      recordId: record.recordId,
      scope: _scope,
      commandId: 'host-adoption-command',
    );
    await store.applyHostReceipt(
      recordId: record.recordId,
      scope: _scope,
      commandId: 'host-adoption-command',
      receipt: CommandReceipt(
        commandId: 'host-adoption-command',
        status: 'CONFLICT',
        reasonCode: 'REVISION_CONFLICT',
        currentRevision: 4,
      ),
    );
    await store.applyHostRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: record.recordId,
      revision: 4,
      values: const {'name': 'Authoritative Host value'},
      updatedAtUtc: DateTime.utc(2026, 10, 24),
    );

    final accepted = await store.resolveConflictWithHostSnapshot(
      recordId: record.recordId,
      scope: _scope,
    );
    expect(accepted.authorityState, 'HOST_ACCEPTED');
    expect(accepted.revision, 4);
    expect(accepted.hostRevision, 4);
    expect(accepted.values['name'], 'Authoritative Host value');
    expect(accepted.conflictValues, isNull);
  });

  test('Host record imports remain isolated by exact branch scope', () async {
    await createActiveExtension();
    const otherBranch = RecordScope(
      organizationId: 'org-one',
      companyId: 'company-one',
      branchId: 'branch-two',
    );
    await store.applyHostRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: otherBranch,
      recordId: 'remote-branch-two',
      revision: 4,
      values: const {'name': 'Branch two'},
      updatedAtUtc: DateTime.utc(2026, 10, 24),
    );
    expect(
      await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
      ),
      isEmpty,
    );
    final imported = await store.listRecords(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: otherBranch,
    );
    expect(imported.single.values['name'], 'Branch two');
    expect(imported.single.authorityState, 'HOST_ACCEPTED');
    expect(imported.single.hostRevision, 4);
  });

  test('A local extension exports a bounded declarative package', () async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: 'Track equipment by branch.',
    );
    final metadata = _docType();
    metadata['labelKey'] = 'extension.com_example_asset_register.asset.name';
    final fields = (metadata['fields'] as List).cast<Map<String, dynamic>>();
    fields.single['labelKey'] =
        'extension.com_example_asset_register.asset.name';
    fields.add({
      'name': 'status',
      'type': 'enum',
      'required': false,
      'label': 'Status',
      'labelKey': 'extension.com_example_asset_register.asset.status',
      'enumValues': ['active', 'retired'],
      'enumLabels': {
        'active': {
          'label': 'Active',
          'labelKey':
              'extension.com_example_asset_register.asset.status_active',
        },
        'retired': {
          'label': 'Retired',
          'labelKey':
              'extension.com_example_asset_register.asset.status_retired',
        },
      },
    });
    (metadata['ui'] as Map<String, dynamic>)['listColumns'] = [
      'name',
      'status',
    ];
    (metadata['ui'] as Map<String, dynamic>)['formFields'] = ['name', 'status'];
    await store.saveDocType(metadata);

    final bundle = await store.exportBundle(_moduleId);
    expect(bundle.moduleId, _moduleId);
    expect(bundle.docTypes.single.name, 'Asset');
    final exportedType = bundle.docTypeJson.single;
    final exportedField = (exportedType['fields'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((field) => field['name'] == 'name');
    expect(
      exportedField['labelKey'],
      'extension.com_example_asset_register.asset.field.name.label',
    );
    expect(
      bundle.englishCatalog['extension.com_example_asset_register.asset.name'],
      'Asset',
    );
    expect(bundle.englishCatalog[exportedField['labelKey']], 'name');
    final persistedType = await store.getDocType(_moduleId, 'Asset');
    expect(
      (persistedType!['fields'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((field) => field['name'] == 'name')['labelKey'],
      'extension.com_example_asset_register.asset.name',
    );
    expect(bundle.manifest.commands, isEmpty);
    expect(bundle.manifest.requiredCapabilities, isEmpty);
    expect(
      bundle.englishCatalog['extension.com_example_asset_register.module.name'],
      'Asset Register',
    );
    expect(
      bundle
          .englishCatalog['extension.com_example_asset_register.asset.status_active'],
      'Active',
    );
    expect(
      () => (bundle.toJson()['docTypes'] as List).clear(),
      throwsUnsupportedError,
    );
  });

  test(
    'A declarative package installs atomically and upgrades saved records',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Track equipment by branch.',
      );
      final metadata = _docType();
      metadata['labelKey'] = 'extension.com_example_asset_register.asset.name';
      final fields = (metadata['fields'] as List).cast<Map<String, dynamic>>();
      fields.single['labelKey'] =
          'extension.com_example_asset_register.asset.name_value';
      await store.saveDocType(metadata);
      final bundle = await store.exportBundle(_moduleId);

      final target = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}installed.sqlite3',
        enforceLocalIdentity: false,
      );
      try {
        await target.installBundle(bundle);
        expect(
          (await target.getExtension(_moduleId))!.state,
          ExtensionState.draft,
        );
        await target.activate(_moduleId);
        await target.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': 'Workshop press'},
          recordId: 'asset-package-1',
        );

        final updateJson =
            jsonDecode(jsonEncode(bundle.toJson())) as Map<String, dynamic>;
        (updateJson['manifest'] as Map<String, dynamic>)['version'] = '0.2.0';
        final updatedType =
            (updateJson['docTypes'] as List).single as Map<String, dynamic>;
        updatedType['schemaVersion'] = 2;
        final updatedFields = (updatedType['fields'] as List)
            .cast<Map<String, dynamic>>();
        final nameField = updatedFields.singleWhere(
          (field) => field['name'] == 'name',
        );
        updatedFields[updatedFields.indexOf(nameField)] = {
          ...nameField,
          'name': 'title',
          'label': 'Title',
          'labelKey': 'extension.com_example_asset_register.asset.title',
        };
        updatedFields.add({
          'name': 'serialNumber',
          'type': 'text',
          'required': false,
          'label': 'Serial number',
          'labelKey':
              'extension.com_example_asset_register.asset.serial_number',
          'maxLength': 80,
        });
        updatedType['migrations'] = [
          {
            'fromVersion': 1,
            'toVersion': 2,
            'steps': [
              {'op': 'renameField', 'from': 'name', 'to': 'title'},
            ],
          },
        ];
        final ui = updatedType['ui'] as Map<String, dynamic>;
        ui['listColumns'] = ['title', 'serialNumber'];
        ui['formFields'] = ['title', 'serialNumber'];
        (updateJson['englishCatalog']
                as Map<
                  String,
                  dynamic
                >)['extension.com_example_asset_register.asset.title'] =
            'Title';
        (updateJson['englishCatalog']
                as Map<
                  String,
                  dynamic
                >)['extension.com_example_asset_register.asset.serial_number'] =
            'Serial number';
        final upgrade = ExtensionBundle.fromJson(updateJson);

        await expectLater(
          target.installBundle(upgrade),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DISABLE_BEFORE_UPDATE',
            ),
          ),
        );
        await target.disable(_moduleId);
        await target.installBundle(upgrade);
        await target.activate(_moduleId);
        final preserved = await target.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-package-1',
          scope: _scope,
        );
        expect(preserved!.values, {'title': 'Workshop press'});
        expect(preserved.schemaVersion, 2);
        expect((await target.getExtension(_moduleId))!.version, '0.2.0');
      } finally {
        await target.close();
      }
    },
  );

  test(
    'A package requiring a newer platform is rejected before install',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Temporary package source.',
      );
      final metadata = _docType();
      metadata['labelKey'] = 'extension.com_example_asset_register.asset.name';
      (metadata['fields'] as List).single['labelKey'] =
          'extension.com_example_asset_register.asset.name_value';
      await store.saveDocType(metadata);
      final source =
          jsonDecode(jsonEncode((await store.exportBundle(_moduleId)).toJson()))
              as Map<String, dynamic>;
      expect(
        ((source['manifest'] as Map<String, dynamic>)['minPlatformApi']),
        currentPlatformApiVersion,
      );
      await store.remove(_moduleId);
      final newRelease = ExtensionBundle.fromJson(source);
      final oldPlatformStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}${Platform.pathSeparator}old_platform.sqlite3',
        platformApiVersion: '0.1.0',
        enforceLocalIdentity: false,
      );
      try {
        await expectLater(
          oldPlatformStore.installBundle(newRelease),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'INCOMPATIBLE_PLATFORM',
            ),
          ),
        );
        expect(await oldPlatformStore.getExtension(_moduleId), isNull);
      } finally {
        await oldPlatformStore.close();
      }

      (source['manifest'] as Map<String, dynamic>)['minPlatformApi'] = '0.4.0';
      final incompatible = ExtensionBundle.fromJson(source);

      await expectLater(
        store.installBundle(incompatible),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INCOMPATIBLE_PLATFORM',
          ),
        ),
      );
      expect(await store.getExtension(_moduleId), isNull);
    },
  );

  test(
    'Version-one local databases gain an empty dependency manifest',
    () async {
      final legacyPath =
          '${directory.path}${Platform.pathSeparator}legacy_extensions.sqlite3';
      final legacy = await databaseFactoryFfi.openDatabase(
        legacyPath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (database, version) async {
            await database.execute('''
            CREATE TABLE local_extensions (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              state TEXT NOT NULL,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
            await database.insert('local_extensions', {
              'module_id': _moduleId,
              'display_name': 'Asset Register',
              'description': '',
              'version': '0.1.0',
              'state': 'DRAFT',
              'created_at_utc': '2026-10-24T00:00:00.000Z',
              'updated_at_utc': '2026-10-24T00:00:00.000Z',
            });
          },
        ),
      );
      await legacy.close();

      final migrated = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: legacyPath,
        enforceLocalIdentity: false,
      );
      try {
        expect((await migrated.getExtension(_moduleId))!.dependencies, isEmpty);
        expect(await migrated.getHostProfile(), isNull);
      } finally {
        await migrated.close();
      }
    },
  );

  test(
    'Version-four record data survives the conflict snapshot migration',
    () async {
      final legacyPath =
          '${directory.path}${Platform.pathSeparator}legacy_v4.sqlite3';
      final legacy = await databaseFactoryFfi.openDatabase(
        legacyPath,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (database, version) async {
            await database.execute('''
            CREATE TABLE local_extensions (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              state TEXT NOT NULL,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
            await database.execute('''
            CREATE TABLE local_extension_doctypes (
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              schema_version INTEGER NOT NULL,
              metadata_json TEXT NOT NULL,
              PRIMARY KEY (module_id, doctype_name)
            )
          ''');
            await database.insert('local_extensions', {
              'module_id': _moduleId,
              'display_name': 'Historical extension',
              'description': '',
              'version': '1.0.0',
              'state': 'ACTIVE',
              'created_at_utc': '2026-10-24T00:00:00.000Z',
              'updated_at_utc': '2026-10-24T00:00:00.000Z',
            });
            await database.insert('local_extension_doctypes', {
              'module_id': _moduleId,
              'doctype_name': 'Asset',
              'schema_version': 1,
              'metadata_json': canonicalJson(_docType()),
            });
            await database.execute('''
            CREATE TABLE local_extension_records (
              record_id TEXT PRIMARY KEY NOT NULL,
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              organization_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              data_json TEXT NOT NULL,
              schema_version INTEGER NOT NULL,
              revision INTEGER NOT NULL,
              sync_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
              host_revision INTEGER,
              pending_command_id TEXT,
              authority_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
            await database.insert('local_extension_records', {
              'record_id': 'preserved-record',
              'module_id': _moduleId,
              'doctype_name': 'Asset',
              'organization_id': _scope.organizationId,
              'company_id': _scope.companyId,
              'branch_id': _scope.branchId,
              'data_json': jsonEncode({'name': 'Keep this record'}),
              'schema_version': 1,
              'revision': 3,
              'host_revision': 2,
              'pending_command_id': null,
              'authority_state': 'CONFLICT',
              'created_at_utc': '2026-10-24T00:00:00.000Z',
              'updated_at_utc': '2026-10-24T00:00:00.000Z',
            });
          },
        ),
      );
      await legacy.close();

      final migrated = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: legacyPath,
        enforceLocalIdentity: false,
      );
      await migrated.close();
      final current = await databaseFactoryFfi.openDatabase(legacyPath);
      try {
        final columns = await current.rawQuery(
          'PRAGMA table_info(local_extension_records)',
        );
        final row = (await current.query(
          'local_extension_records',
          where: 'record_id = ?',
          whereArgs: ['preserved-record'],
        )).single;
        expect(
          columns.map((column) => column['name']),
          containsAll([
            'conflict_revision',
            'conflict_data_json',
            'readable_fields_json',
            'writable_fields_json',
            'creatable_fields_json',
          ]),
        );
        expect(row['data_json'], jsonEncode({'name': 'Keep this record'}));
        expect(row['host_revision'], 2);
        expect(row['conflict_revision'], isNull);
        expect(row['conflict_data_json'], isNull);
      } finally {
        await current.close();
      }
    },
  );

  test('Dependencies enforce install order and compatible versions', () async {
    const dependentId = 'com.example.asset_inspections';
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await store.saveDocType(_docType());
    await store.createExtension(
      moduleId: dependentId,
      displayName: 'Asset Inspections',
      description: '',
      dependencies: const {_moduleId: '0.1.0'},
    );
    await store.saveDocType(
      _docType(moduleId: dependentId, name: 'Inspection'),
    );

    await expectLater(
      store.activate(dependentId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'DEPENDENCY_NOT_ACTIVE',
        ),
      ),
    );
    await store.activate(_moduleId);
    await store.activate(dependentId);
    expect((await store.getExtension(dependentId))!.dependencies, {
      _moduleId: '0.1.0',
    });

    await expectLater(
      store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
        version: '0.2.0',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'BREAKING_DEPENDENCY_UPDATE',
        ),
      ),
    );
    await expectLater(
      store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
        version: '1.0.0',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'BREAKING_DEPENDENCY_UPDATE',
        ),
      ),
    );
    await store.updateExtensionDetails(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
      version: '0.1.1',
    );
    await expectLater(
      store.disable(_moduleId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'ACTIVE_DEPENDENTS',
        ),
      ),
    );
    await store.disable(dependentId);
    await store.disable(_moduleId);
    await expectLater(
      store.remove(_moduleId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'EXTENSION_IS_DEPENDENCY',
        ),
      ),
    );
  });

  test('Dependency cycles and missing versions are rejected', () async {
    const dependentId = 'com.example.asset_inspections';
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: '',
    );
    await store.createExtension(
      moduleId: dependentId,
      displayName: 'Asset Inspections',
      description: '',
      dependencies: const {_moduleId: '0.1.0'},
    );

    await expectLater(
      store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
        version: '0.1.0',
        dependencies: const {dependentId: '0.1.0'},
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'DEPENDENCY_CYCLE',
        ),
      ),
    );
    await expectLater(
      store.createExtension(
        moduleId: 'com.example.missing_dependency',
        displayName: 'Missing dependency',
        description: '',
        dependencies: const {'com.example.not_installed': '1.0.0'},
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'MISSING_DEPENDENCY',
        ),
      ),
    );
  });

  test(
    'Two independent extensions use the same generated data engine',
    () async {
      const secondModuleId = 'com.example.site_registry';
      await createActiveExtension();
      await store.createExtension(
        moduleId: secondModuleId,
        displayName: 'Site Registry',
        description: 'Track operating locations.',
      );
      await store.saveDocType(_docType(moduleId: secondModuleId, name: 'Site'));
      await store.activate(secondModuleId);

      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop 1'},
        recordId: 'asset-1',
      );
      await store.createRecord(
        moduleId: secondModuleId,
        docTypeName: 'Site',
        scope: _scope,
        values: {'name': 'Beirut Office'},
        recordId: 'site-1',
      );

      expect((await store.listDocTypes(_moduleId)).single['name'], 'Asset');
      expect((await store.listDocTypes(secondModuleId)).single['name'], 'Site');
      expect(
        (await store.listRecords(
          moduleId: secondModuleId,
          docTypeName: 'Site',
          scope: _scope,
        )).single.values,
        {'name': 'Beirut Office'},
      );
      expect(await store.countRecords(_moduleId), 1);
      expect(await store.countRecords(secondModuleId), 1);
    },
  );

  test(
    'USER and ROLE shares appear in direct, unqueued and count reads only while active',
    () async {
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path:
            '${directory.path}${Platform.pathSeparator}sharing-read-paths.sqlite3',
        clock: () => DateTime.utc(2026, 10, 24, 2, sequence++),
        enforceLocalIdentity: true,
      );
      const ownerPassword = 'Share-Owner-Password-2026!';
      const memberPassword = 'Share-Member-Password-2026!';
      await store.createLocalWorkspace(
        workspaceName: 'Record sharing workspace',
        ownerDisplayName: 'Record Owner',
        username: 'record-owner',
        password: ownerPassword,
      );
      await createActiveExtension();
      final member = await store.createLocalUser(
        username: 'share-member',
        displayName: 'Share Member',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Share Readers');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      for (final row in [
        ('asset-share-user', 'Direct share'),
        ('asset-share-role', 'Role share'),
        ('asset-share-hidden', 'No share'),
        ('asset-share-denied', 'Explicitly denied'),
      ]) {
        await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: row.$1,
          values: {'name': row.$2},
        );
      }
      final userTarget = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-share-user',
        scope: _scope,
      );
      final roleTarget = LocalRecordSharingTarget(
        workspaceId: userTarget.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-share-role',
        scope: _scope,
      );
      final userGrant = await store.recordSharing.createGrant(
        target: userTarget,
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );
      final roleGrant = await store.recordSharing.createRoleGrant(
        target: roleTarget,
        recipientRoleId: role.roleId,
        access: LocalRecordShareAccess.read,
      );
      final denyRole = await store.createLocalRole(name: 'Share Deny Readers');
      await store.assignLocalRole(
        userId: member.userId,
        roleId: denyRole.roleId,
      );
      await store.setLocalRolePermission(
        roleId: denyRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: denyRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'DENY',
        predicate: const {
          'op': 'eq',
          'field': 'name',
          'value': 'Explicitly denied',
        },
      );
      final deniedTarget = LocalRecordSharingTarget(
        workspaceId: userTarget.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-share-denied',
        scope: _scope,
      );
      final deniedGrant = await store.recordSharing.createGrant(
        target: deniedTarget,
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'share-member',
          password: memberPassword,
        ),
        isNotNull,
      );
      expect(
        (await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        )).map((record) => record.recordId).toSet(),
        {'asset-share-user', 'asset-share-role'},
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-share-denied',
          scope: _scope,
        ),
        isNull,
        reason: 'An active direct share cannot override an explicit row DENY.',
      );
      expect(
        (await store.listUnqueuedRecords(
          scope: _scope,
        )).map((record) => record.recordId).toSet(),
        {'asset-share-user', 'asset-share-role'},
      );
      expect(await store.countRecords(_moduleId), 2);
      expect(
        (await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        )).any((record) => record.recordId == 'asset-share-denied'),
        isFalse,
      );
      expect(
        (await store.listUnqueuedRecords(
          scope: _scope,
        )).any((record) => record.recordId == 'asset-share-denied'),
        isFalse,
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-share-hidden',
          scope: _scope,
        ),
        isNull,
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'record-owner',
        password: ownerPassword,
      );
      await store.revokeLocalRole(userId: member.userId, roleId: role.roleId);
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'share-member',
        password: memberPassword,
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-share-user',
          scope: _scope,
        ))?.recordId,
        'asset-share-user',
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-share-role',
          scope: _scope,
        )),
        isNull,
        reason:
            'Removing live role membership immediately removes direct access.',
      );
      expect(
        (await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        )).map((record) => record.recordId).toSet(),
        {'asset-share-user'},
        reason:
            'Removing live role membership immediately removes ROLE access.',
      );
      expect(await store.countRecords(_moduleId), 1);

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'record-owner',
        password: ownerPassword,
      );
      await store.recordSharing.revokeGrant(
        target: userTarget,
        grantId: userGrant.grantId,
      );
      await store.recordSharing.revokeGrant(
        target: roleTarget,
        grantId: roleGrant.grantId,
      );
      await store.recordSharing.revokeGrant(
        target: deniedTarget,
        grantId: deniedGrant.grantId,
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'share-member',
        password: memberPassword,
      );
      expect(
        (await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        )),
        isEmpty,
      );
      expect(await store.countRecords(_moduleId), 0);
    },
  );

  test(
    'DocType names are unique within a module and isolated across modules',
    () async {
      const secondModuleId = 'com.example.site_registry';
      await createActiveExtension();
      final original = (await store.getDocType(_moduleId, 'Asset'))!;

      final duplicate = Map<String, dynamic>.from(original)
        ..['label'] = 'Conflicting duplicate';
      await expectLater(
        store.saveDocType(duplicate),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'SCHEMA_VERSION_REQUIRED',
          ),
        ),
      );
      await expectLater(
        store.saveDocType(_docType(name: 'Invalid Type')),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_DOCTYPE',
          ),
        ),
      );

      await store.createExtension(
        moduleId: secondModuleId,
        displayName: 'Site Registry',
        description: '',
      );
      final sameNameOtherNamespace = _docType(
        moduleId: secondModuleId,
        name: 'Asset',
      );
      await store.saveDocType(sameNameOtherNamespace);
      expect(await store.listDocTypes(_moduleId), hasLength(1));
      expect(await store.listDocTypes(secondModuleId), hasLength(1));

      await store.close();
      await openStore();
      expect(await store.getDocType(_moduleId, 'Asset'), original);
      expect(
        await store.getDocType(secondModuleId, 'Asset'),
        sameNameOtherNamespace,
      );
      expect(await store.listDocTypes(_moduleId), hasLength(1));
      expect(await store.listDocTypes(secondModuleId), hasLength(1));
    },
  );

  test(
    'An extension cannot declare permissions outside its namespace',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );

      await expectLater(
        store.saveDocType(_docType(createPermission: 'system.identity.admin')),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PERMISSION_NAMESPACE',
          ),
        ),
      );
      expect(await store.listDocTypes(_moduleId), isEmpty);
    },
  );

  test('Records are scoped by organization, company and branch', () async {
    await createActiveExtension();
    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'Laptop 1'},
      recordId: 'asset-1',
    );

    expect(created.syncState, 'LOCAL_ONLY');
    expect(created.revision, 1);
    expect(
      (await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        search: 'laptop',
      )).map((record) => record.recordId),
      ['asset-1'],
    );

    expect(
      await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: const RecordScope(
          organizationId: 'org-one',
          companyId: 'company-one',
          branchId: 'branch-two',
        ),
      ),
      isNull,
    );
    expect(
      await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: const RecordScope(
          organizationId: 'org-two',
          companyId: 'company-one',
          branchId: 'branch-one',
        ),
      ),
      isNull,
    );
  });

  test('Record updates use optimistic revisions and preserve scope', () async {
    await createActiveExtension();
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'Laptop 1'},
      recordId: 'asset-1',
    );

    final updated = await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-1',
      scope: _scope,
      expectedRevision: 1,
      values: {'name': 'Laptop 2'},
    );
    expect(updated.revision, 2);
    expect(updated.values['name'], 'Laptop 2');

    await expectLater(
      store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
        expectedRevision: 1,
        values: {'name': 'stale'},
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    expect(
      (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      ))!.values['name'],
      'Laptop 2',
    );
  });

  test(
    'Search filters before paging when a DocType exceeds one thousand rows',
    () async {
      await createActiveExtension();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'needle-oldest-record'},
        recordId: 'asset-oldest',
      );
      for (var index = 0; index < 1000; index++) {
        await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': 'ordinary-record-$index'},
          recordId: 'asset-$index',
        );
      }

      final results = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        search: 'needle-oldest',
      );
      expect(results.map((record) => record.recordId), ['asset-oldest']);
    },
  );

  test(
    'Record filters and ordering run in SQLite using declared fields',
    () async {
      await createActiveExtension();
      for (final (id, name) in [
        ('asset-z', 'Zebra'),
        ('asset-a2', 'Alpine'),
        ('asset-a1', 'Atlas'),
        ('asset-other', 'Desk'),
      ]) {
        await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': name},
          recordId: id,
        );
      }

      final results = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        filterField: 'name',
        filterContains: 'a',
        sortField: 'name',
      );
      expect(results.map((record) => record.values['name']), [
        'Alpine',
        'Atlas',
        'Zebra',
      ]);
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          search: List.filled(257, 'x').join(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          filterField: 'name',
          filterContains: List.filled(257, 'x').join(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          sortField: 'name; DROP TABLE local_extension_records',
        ),
        throwsArgumentError,
      );
    },
  );

  test('Search treats user wildcards as literal text', () async {
    await createActiveExtension();
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'A%_B'},
      recordId: 'asset-special',
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'AXYZB'},
      recordId: 'asset-ordinary',
    );

    final results = await store.listRecords(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      search: 'a%_',
    );
    expect(results.map((record) => record.recordId), ['asset-special']);
  });

  test(
    'Local record engine enforces each DocType operation declaration',
    () async {
      await createActiveExtension();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop 1'},
        recordId: 'asset-operations',
      );

      final readOnly = _docType(schemaVersion: 2)
        ..['operations'] = ['read']
        ..['permissions'] = {
          'read': 'extension.com_example_asset_register.asset.read',
        };
      await store.saveDocType(readOnly);
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': 'Laptop 2'},
          recordId: 'asset-create-denied',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'OPERATION_NOT_DECLARED',
          ),
        ),
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-operations',
          scope: _scope,
          expectedRevision: 1,
          values: {'name': 'Laptop changed'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        )).single.recordId,
        'asset-operations',
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-operations',
          scope: _scope,
        ))!.recordId,
        'asset-operations',
      );

      final createOnly = _docType(schemaVersion: 3)
        ..['operations'] = ['create']
        ..['permissions'] = {
          'create': 'extension.com_example_asset_register.asset.create',
        };
      await store.saveDocType(createOnly);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop 2'},
        recordId: 'asset-create-only',
      );
      await expectLater(
        store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-create-only',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'Relationships cannot cross organization, company or branch scope',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );
      await store.saveDocType(_docType(name: 'ParentAsset'));
      await store.saveDocType(
        _docType(name: 'ChildAsset', referenceTo: 'ParentAsset'),
      );
      await store.activate(_moduleId);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'ParentAsset',
        scope: _scope,
        values: {'name': 'Head office'},
        recordId: 'parent-1',
      );

      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'ChildAsset',
          scope: const RecordScope(
            organizationId: 'org-one',
            companyId: 'company-one',
            branchId: 'branch-two',
          ),
          values: {'name': 'Child', 'parentAsset': 'parent-1'},
          recordId: 'child-1',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_REFERENCE',
          ),
        ),
      );

      final child = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'ChildAsset',
        scope: _scope,
        values: {'name': 'Child', 'parentAsset': 'parent-1'},
        recordId: 'child-1',
      );
      expect(child.values['parentAsset'], 'parent-1');
    },
  );

  test(
    'Custom fields persist in an owner-bound overlay without rewriting base metadata',
    () async {
      final baseDocType = _docType();
      baseDocType['ui'] = {
        ...(baseDocType['ui'] as Map<String, dynamic>),
        'detailFields': const ['name'],
      };
      await createActiveExtension(docType: baseDocType);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Existing press'},
        recordId: 'asset-before-customization',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
      await store.close();
      final beforeDatabase = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final baseBefore = (await beforeDatabase.query(
        'local_extension_doctypes',
        columns: const ['metadata_json'],
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [_moduleId, 'Asset'],
      )).single['metadata_json'];
      await beforeDatabase.close();
      await openStore();

      final base = (await store.getDocType(_moduleId, 'Asset'))!;
      final field = _customField();
      await store.saveDocType(_withCustomFields(base, [field]));
      final effective = (await store.getDocType(_moduleId, 'Asset'))!;
      expect(
        (effective['fields'] as List).cast<Map>().map((item) => item['name']),
        ['name', 'custom_serial_number'],
      );
      expect(effective['customFields'], [field]);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-before-customization',
          scope: _scope,
        ))!.values,
        {'name': 'Existing press'},
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'New press', 'custom_serial_number': 'SN-101'},
        recordId: 'asset-with-custom-field',
      );
      final exported = await store.exportBundle(_moduleId);
      expect(
        (exported.docTypeJson.single['fields'] as List).cast<Map>().any(
          (item) => item['name'] == 'custom_serial_number',
        ),
        isTrue,
      );

      await store.close();
      final afterDatabase = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final row = (await afterDatabase.query(
          'local_extension_doctypes',
          columns: const ['metadata_json', 'custom_fields_json'],
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [_moduleId, 'Asset'],
        )).single;
        expect(row['metadata_json'], baseBefore);
        final overlay = jsonDecode(row['custom_fields_json']! as String) as Map;
        expect(overlay['contractVersion'], 1);
        expect(overlay['moduleId'], _moduleId);
        expect(overlay['docType'], 'Asset');
        expect(
          (overlay['fields'] as List).single['name'],
          'custom_serial_number',
        );
      } finally {
        await afterDatabase.close();
      }
      await openStore();
      expect((await store.getDocType(_moduleId, 'Asset'))!['customFields'], [
        field,
      ]);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-with-custom-field',
          scope: _scope,
        ))!.values,
        {'name': 'New press', 'custom_serial_number': 'SN-101'},
      );
    },
  );

  test(
    'Custom field collisions and invalid overlays roll back atomically',
    () async {
      const collisionId = 'custom_serial_number';
      final base = _docType(
        fields: [
          _textField(),
          _textField(name: collisionId, required: false),
        ],
      );
      await createActiveExtension(docType: base);
      final extensionBefore = (await store.getExtension(_moduleId))!;
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Collision fixture', collisionId: 'base-value'},
        recordId: 'asset-custom-collision',
      );
      final original = await store.getDocType(_moduleId, 'Asset');

      await expectLater(
        store.saveDocType(
          _withCustomFields(original!, [_customField(name: collisionId)]),
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'CUSTOM_FIELD_ID_COLLISION',
          ),
        ),
      );
      final requiredField = _customField(name: 'custom_required')
        ..['required'] = true;
      await expectLater(
        store.saveDocType(_withCustomFields(original, [requiredField])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_CUSTOM_FIELD',
          ),
        ),
      );
      final permissionOverride = _customField(
        name: 'custom_permission_override',
        readPermission: 'extension.com_example_asset_register.asset.read',
        writePermission: 'extension.com_example_asset_register.asset.update',
      );
      await expectLater(
        store.saveDocType(_withCustomFields(original, [permissionOverride])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_CUSTOM_FIELD',
          ),
        ),
      );
      final unsupportedType = _customField(
        name: 'custom_reference',
        type: 'reference',
      )..['referenceTo'] = 'Asset';
      await expectLater(
        store.saveDocType(_withCustomFields(original, [unsupportedType])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_CUSTOM_FIELD',
          ),
        ),
      );
      expect(await store.getDocType(_moduleId, 'Asset'), original);
      final extensionAfter = (await store.getExtension(_moduleId))!;
      expect(
        [
          extensionAfter.moduleId,
          extensionAfter.displayName,
          extensionAfter.description,
          extensionAfter.version,
          extensionAfter.dependencies,
          extensionAfter.reportDefinitions,
          extensionAfter.printFormatDefinitions,
          extensionAfter.state,
          extensionAfter.updatedAtUtc,
        ],
        [
          extensionBefore.moduleId,
          extensionBefore.displayName,
          extensionBefore.description,
          extensionBefore.version,
          extensionBefore.dependencies,
          extensionBefore.reportDefinitions,
          extensionBefore.printFormatDefinitions,
          extensionBefore.state,
          extensionBefore.updatedAtUtc,
        ],
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-custom-collision',
          scope: _scope,
        ))!.values,
        {'name': 'Collision fixture', collisionId: 'base-value'},
      );
    },
  );

  test(
    'Custom-field overlay writes require the authenticated local owner',
    () async {
      final path =
          '${directory.path}${Platform.pathSeparator}owner-custom-fields.sqlite3';
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        clock: () => DateTime.utc(2026, 10, 24, 2, sequence++),
        enforceLocalIdentity: true,
      );
      await store.createLocalWorkspace(
        workspaceName: 'Local owner workspace',
        ownerDisplayName: 'Local Owner',
        username: 'local.owner',
        password: 'Correct-Horse-Battery-7!',
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: 'Track equipment assigned to each branch.',
      );
      await store.saveDocType(_docType());
      await store.activate(_moduleId);
      final base = (await store.getDocType(_moduleId, 'Asset'))!;

      store.signOutLocalOwner();
      await expectLater(
        store.saveDocType(_withCustomFields(base, [_customField()])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );

      expect(
        await store.authenticateLocalOwner(
          username: 'local.owner',
          password: 'Correct-Horse-Battery-7!',
        ),
        isNotNull,
      );
      expect(await store.getDocType(_moduleId, 'Asset'), base);
    },
  );

  test('Custom field order and values survive SQLite reopen', () async {
    await createActiveExtension();
    final base = (await store.getDocType(_moduleId, 'Asset'))!;
    final first = _customField(name: 'custom_first');
    final second = _customField(name: 'custom_second');
    await store.saveDocType(_withCustomFields(base, [first, second]));
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {
        'name': 'Ordered fields',
        'custom_first': 'first value',
        'custom_second': 'second value',
      },
      recordId: 'asset-custom-order',
    );

    final current = (await store.getDocType(_moduleId, 'Asset'))!;
    await store.saveDocType(_withCustomFields(current, [second, first]));
    await store.close();
    await openStore();

    final restored = (await store.getDocType(_moduleId, 'Asset'))!;
    expect(
      (restored['fields'] as List).cast<Map>().map((field) => field['name']),
      ['name', 'custom_second', 'custom_first'],
    );
    expect(
      (restored['customFields'] as List).cast<Map>().map(
        (field) => field['name'],
      ),
      ['custom_second', 'custom_first'],
    );
    expect(
      (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-custom-order',
        scope: _scope,
      ))!.values,
      {
        'name': 'Ordered fields',
        'custom_first': 'first value',
        'custom_second': 'second value',
      },
    );
  });

  test(
    'Custom-field removal permits unused fields and rejects stored keys',
    () async {
      await createActiveExtension();
      final original = (await store.getDocType(_moduleId, 'Asset'))!;
      final used = _customField(name: 'custom_used');
      final unused = _customField(name: 'custom_unused');
      await store.saveDocType(_withCustomFields(original, [used, unused]));
      final record = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Removable overlay'},
        recordId: 'asset-custom-removal',
      );

      var effective = (await store.getDocType(_moduleId, 'Asset'))!;
      await store.saveDocType(_withCustomFields(effective, [used]));
      effective = (await store.getDocType(_moduleId, 'Asset'))!;
      expect(
        (effective['customFields'] as List).cast<Map>().single['name'],
        'custom_used',
      );

      var saved = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: record.revision,
        values: {'custom_used': 'stored value'},
      );
      await expectLater(
        store.saveDocType(_withCustomFields(effective, const [])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'CUSTOM_FIELD_DATA_IN_USE',
          ),
        ),
      );
      saved = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: saved.revision,
        values: {'custom_used': null},
      );
      await expectLater(
        store.saveDocType(_withCustomFields(effective, const [])),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'CUSTOM_FIELD_DATA_IN_USE',
          ),
        ),
      );
      expect((await store.getDocType(_moduleId, 'Asset'))!['customFields'], [
        used,
      ]);
      expect(saved.values, {'name': 'Removable overlay', 'custom_used': null});
    },
  );

  test(
    'Version-fifteen local stores gain the empty custom-field overlay column',
    () async {
      final path =
          '${directory.path}${Platform.pathSeparator}legacy-v15.sqlite3';
      final metadata = _docType();
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 15,
          onCreate: (database, version) async {
            await database.execute('''
            CREATE TABLE local_extensions (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              dependencies_json TEXT NOT NULL DEFAULT '{}',
              reports_json TEXT NOT NULL DEFAULT '[]',
              print_formats_json TEXT NOT NULL DEFAULT '[]',
              installed_bundle_json TEXT,
              state TEXT NOT NULL,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
            await database.execute('''
            CREATE TABLE local_extension_doctypes (
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              schema_version INTEGER NOT NULL,
              metadata_json TEXT NOT NULL,
              PRIMARY KEY (module_id, doctype_name)
            )
          ''');
            await database.insert('local_extension_doctypes', {
              'module_id': _moduleId,
              'doctype_name': 'Asset',
              'schema_version': 1,
              'metadata_json': canonicalJson(metadata),
            });
          },
        ),
      );
      await legacy.close();

      final migrated = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        enforceLocalIdentity: false,
      );
      try {
        expect(await migrated.getDocType(_moduleId, 'Asset'), metadata);
      } finally {
        await migrated.close();
      }
      final current = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final columns = await current.rawQuery(
          'PRAGMA table_info(local_extension_doctypes)',
        );
        expect(
          columns.map((column) => column['name']),
          contains('custom_fields_json'),
        );
        final row = (await current.query('local_extension_doctypes')).single;
        expect(row['custom_fields_json'], '[]');
        expect(row['metadata_json'], canonicalJson(metadata));
      } finally {
        await current.close();
      }
    },
  );

  test(
    'Schema upgrades preserve records and reject destructive changes',
    () async {
      await createActiveExtension();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop 1'},
        recordId: 'asset-1',
      );

      await store.saveDocType(
        _docType(
          schemaVersion: 2,
          fields: [
            _textField(),
            _textField(name: 'serialNumber', required: false),
          ],
        ),
      );
      final extension = (await store.getExtension(_moduleId))!;
      expect(extension.version, '0.1.1');
      final migrated = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      ))!;
      expect(migrated.values['name'], 'Laptop 1');
      expect(migrated.schemaVersion, 2);

      await expectLater(
        store.saveDocType(
          _docType(
            schemaVersion: 3,
            fields: [_textField(name: 'serialNumber')],
          ),
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'DESTRUCTIVE_SCHEMA_CHANGE',
          ),
        ),
      );
      expect(await store.countRecords(_moduleId), 1);
    },
  );

  test(
    'Reviewed rename and default migrations transform saved records',
    () async {
      await createActiveExtension(docType: _docType());
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Workshop press'},
        recordId: 'asset-migrated',
      );
      await store.applyHostRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'asset-host-migrated',
        revision: 5,
        values: const {'name': 'Host press'},
        updatedAtUtc: DateTime.utc(2026, 10, 24),
      );

      final next =
          _docType(
              schemaVersion: 2,
              fields: [
                _textField(name: 'title'),
                _textField(name: 'category'),
              ],
            )
            ..['migrations'] = [
              {
                'fromVersion': 1,
                'toVersion': 2,
                'steps': [
                  {'op': 'renameField', 'from': 'name', 'to': 'title'},
                  {'op': 'setDefault', 'field': 'category', 'value': 'General'},
                ],
              },
            ];

      await store.saveDocType(next);
      final saved = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-migrated',
        scope: _scope,
      ))!;
      expect(saved.values, {'title': 'Workshop press', 'category': 'General'});
      expect(saved.schemaVersion, 2);
      expect(saved.revision, 2);
      final hostCopy = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-host-migrated',
        scope: _scope,
      ))!;
      expect(hostCopy.values, {'title': 'Host press', 'category': 'General'});
      expect(hostCopy.authorityState, 'CONFLICT');
      expect(hostCopy.hostRevision, 5);
      expect(hostCopy.conflictValues, isNull);
    },
  );

  test(
    'Schema preview reports record impact and blockers before applying',
    () async {
      await createActiveExtension(docType: _docType());
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Press one'},
        recordId: 'asset-preview-1',
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Press two'},
        recordId: 'asset-preview-2',
      );

      final next =
          _docType(
              schemaVersion: 2,
              fields: [
                _textField(name: 'title'),
                _textField(name: 'category'),
              ],
            )
            ..['migrations'] = [
              {
                'fromVersion': 1,
                'toVersion': 2,
                'steps': [
                  {'op': 'renameField', 'from': 'name', 'to': 'title'},
                  {'op': 'setDefault', 'field': 'category', 'value': 'General'},
                ],
              },
            ];
      final preview = await store.previewDocTypeUpgrade(next);
      expect(preview.currentVersion, 1);
      expect(preview.nextVersion, 2);
      expect(preview.recordCount, 2);
      expect(preview.changedRecordCount, 2);
      expect(preview.addedFields, ['category']);
      expect(preview.renamedFields, ['name → title']);
      expect(preview.blockingReasons, isEmpty);

      final destructive = _docType(
        schemaVersion: 2,
        fields: [_textField(name: 'category')],
      );
      final blocked = await store.previewDocTypeUpgrade(destructive);
      expect(blocked.removedFields, ['name']);
      expect(blocked.canApply, isFalse);
      expect(blocked.blockingReasons, isNotEmpty);
      expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 1);
    },
  );

  test(
    'Interrupted schema migration rolls back all records and metadata',
    () async {
      await createActiveExtension(docType: _docType());
      for (final id in ['asset-interrupt-a', 'asset-interrupt-b']) {
        await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': id},
          recordId: id,
        );
      }
      final next =
          _docType(schemaVersion: 2, fields: [_textField(name: 'title')])
            ..['migrations'] = [
              {
                'fromVersion': 1,
                'toVersion': 2,
                'steps': [
                  {'op': 'renameField', 'from': 'name', 'to': 'title'},
                ],
              },
            ];
      final raw = await databaseFactoryFfi.openDatabase(
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
        options: OpenDatabaseOptions(version: 21, singleInstance: false),
      );
      await raw.execute('CREATE TABLE migration_test_counter (count INTEGER)');
      await raw.execute('INSERT INTO migration_test_counter VALUES (0)');
      await raw.execute('''
      CREATE TRIGGER fail_second_migrated_record
      AFTER UPDATE OF data_json ON local_extension_records
      WHEN OLD.module_id = '$_moduleId' AND OLD.doctype_name = 'Asset'
      BEGIN
        UPDATE migration_test_counter SET count = count + 1;
        SELECT CASE WHEN (SELECT count FROM migration_test_counter) > 1
          THEN RAISE(ABORT, 'injected schema migration interruption') END;
      END
    ''');
      await expectLater(store.saveDocType(next), throwsA(anything));
      await raw.execute('DROP TRIGGER fail_second_migrated_record');
      await raw.execute('DROP TABLE migration_test_counter');
      await raw.close();

      expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 1);
      for (final id in ['asset-interrupt-a', 'asset-interrupt-b']) {
        final record = (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: id,
        ))!;
        expect(record.values, {'name': id});
        expect(record.schemaVersion, 1);
      }
      expect(
        await store.listSchemaMigrationHistory(_moduleId, 'Asset'),
        isEmpty,
        reason: 'A failed migration cannot leave a history receipt behind.',
      );
      await store.saveDocType(next);
      expect(
        (await store.listSchemaMigrationHistory(
          _moduleId,
          'Asset',
        )).single.recordCount,
        2,
        reason: 'The deterministic migration can be safely retried.',
      );
    },
  );

  test(
    'Reference target change is previewed and rejected without data loss',
    () async {
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'Asset Register',
        description: '',
      );
      await store.saveDocType(_docType(name: 'Category'));
      await store.saveDocType(_docType(name: 'Product'));
      Map<String, dynamic> assetDefinition(String referenceTo, int version) =>
          _docType(
            schemaVersion: version,
            fields: [
              _textField(),
              {
                'name': 'category',
                'type': 'reference',
                'referenceTo': referenceTo,
                'required': false,
                'label': 'Category',
                'labelKey': 'asset_register.asset.category',
              },
            ],
          );

      await store.saveDocType(assetDefinition('Category', 1));
      await store.activate(_moduleId);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Category',
        scope: _scope,
        values: {'name': 'Equipment'},
        recordId: 'category-1',
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Press', 'category': 'category-1'},
        recordId: 'asset-reference-migration',
      );
      final changedReference = assetDefinition('Product', 2);
      final preview = await store.previewDocTypeUpgrade(changedReference);
      expect(
        preview.typeChanges,
        contains('category: reference(Category) → reference(Product)'),
      );
      expect(preview.canApply, isFalse);
      await expectLater(
        store.saveDocType(changedReference),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'DESTRUCTIVE_SCHEMA_CHANGE',
          ),
        ),
      );
      final unchanged = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'asset-reference-migration',
      ))!;
      expect(unchanged.values, {'name': 'Press', 'category': 'category-1'});
      expect(unchanged.schemaVersion, 1);
    },
  );

  test('Migration history is checksummed, durable, and not replayed', () async {
    await createActiveExtension(docType: _docType());
    for (final id in ['asset-history-a', 'asset-history-b']) {
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': id},
        recordId: id,
      );
    }
    final versionTwo =
        _docType(
            schemaVersion: 2,
            fields: [
              _textField(name: 'title'),
              _textField(name: 'category'),
            ],
          )
          ..['migrations'] = [
            {
              'fromVersion': 1,
              'toVersion': 2,
              'steps': [
                {'op': 'renameField', 'from': 'name', 'to': 'title'},
                {'op': 'setDefault', 'field': 'category', 'value': 'General'},
              ],
            },
          ];
    await store.saveDocType(versionTwo);
    final firstHistory = await store.listSchemaMigrationHistory(
      _moduleId,
      'Asset',
    );
    expect(firstHistory, hasLength(1));
    expect(firstHistory.single.fromVersion, 1);
    expect(firstHistory.single.toVersion, 2);
    expect(firstHistory.single.recordCount, 2);
    expect(firstHistory.single.checksum, matches(RegExp(r'^[a-f0-9]{64}$')));

    await store.saveDocType(versionTwo);
    expect(
      await store.listSchemaMigrationHistory(_moduleId, 'Asset'),
      hasLength(1),
      reason:
          'Saving the installed schema cannot replay or duplicate a migration.',
    );
    await store.close();
    await openStore();
    final reopenedHistory = await store.listSchemaMigrationHistory(
      _moduleId,
      'Asset',
    );
    expect(reopenedHistory, hasLength(1));
    expect(reopenedHistory.single.checksum, firstHistory.single.checksum);

    final skipped =
        _docType(
            schemaVersion: 4,
            fields: [
              _textField(name: 'title'),
              _textField(name: 'category'),
            ],
          )
          ..['migrations'] = [
            ...(versionTwo['migrations'] as List),
            {
              'fromVersion': 2,
              'toVersion': 3,
              'steps': [
                {'op': 'setDefault', 'field': 'category', 'value': 'General'},
              ],
            },
          ];
    await expectLater(
      store.saveDocType(skipped),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'INVALID_MIGRATION_CHAIN',
        ),
      ),
    );
    expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 2);

    final raw = await databaseFactoryFfi.openDatabase(
      '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      options: OpenDatabaseOptions(version: 21, singleInstance: false),
    );
    await raw.update(
      'local_schema_migration_history',
      {'checksum': List.filled(64, '0').join()},
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [_moduleId, 'Asset'],
    );
    await raw.close();

    final versionThree =
        _docType(
            schemaVersion: 3,
            fields: [
              _textField(name: 'title'),
              _textField(name: 'category'),
            ],
          )
          ..['migrations'] = [
            ...(versionTwo['migrations'] as List),
            {
              'fromVersion': 2,
              'toVersion': 3,
              'steps': [
                {'op': 'setDefault', 'field': 'category', 'value': 'General'},
              ],
            },
          ];
    final tamperedPreview = await store.previewDocTypeUpgrade(versionThree);
    expect(tamperedPreview.canApply, isFalse);
    expect(
      tamperedPreview.blockingReasons.join(' '),
      contains('MIGRATION_CHECKSUM_MISMATCH'),
    );
    await expectLater(
      store.saveDocType(versionThree),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'MIGRATION_CHECKSUM_MISMATCH',
        ),
      ),
    );
    expect((await store.getDocType(_moduleId, 'Asset'))!['schemaVersion'], 2);
    expect(
      (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'asset-history-a',
      ))!.values,
      {'title': 'asset-history-a', 'category': 'General'},
    );
  });

  test('Data migrations wait for unresolved Host commands', () async {
    await createActiveExtension(docType: _docType());
    final record = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'Workshop press'},
      recordId: 'asset-pending-migration',
    );
    await store.markRecordPending(
      recordId: record.recordId,
      scope: _scope,
      commandId: 'cmd-pending-migration',
    );
    final next = _docType(schemaVersion: 2, fields: [_textField(name: 'title')])
      ..['migrations'] = [
        {
          'fromVersion': 1,
          'toVersion': 2,
          'steps': [
            {'op': 'renameField', 'from': 'name', 'to': 'title'},
          ],
        },
      ];

    await expectLater(
      store.saveDocType(next),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'MIGRATION_PENDING_COMMANDS',
        ),
      ),
    );
    final unchanged = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: record.recordId,
      scope: _scope,
    ))!;
    expect(unchanged.values, {'name': 'Workshop press'});
    expect(unchanged.schemaVersion, 1);
  });

  test(
    'Numeric validation and schema upgrades preserve saved records',
    () async {
      Map<String, dynamic> quantityField({
        int? minimum = 0,
        int? maximum = 100,
      }) {
        final field = <String, dynamic>{
          'name': 'quantity',
          'type': 'integer',
          'required': false,
          'label': 'Quantity',
          'labelKey': 'asset_register.asset.quantity',
        };
        if (minimum != null) field['minValue'] = minimum;
        if (maximum != null) field['maxValue'] = maximum;
        return field;
      }

      Map<String, dynamic> definition({
        required int schemaVersion,
        int? minimum = 0,
        int? maximum = 100,
      }) => _docType(
        schemaVersion: schemaVersion,
        fields: [
          _textField(),
          quantityField(minimum: minimum, maximum: maximum),
        ],
      );

      await createActiveExtension(docType: definition(schemaVersion: 1));
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop', 'quantity': 50},
        recordId: 'asset-bounded',
      );
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          values: {'name': 'Out of range', 'quantity': 101},
          recordId: 'asset-invalid',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'INVALID_RECORD',
          ),
        ),
      );

      await store.saveDocType(
        definition(schemaVersion: 2, minimum: -10, maximum: 200),
      );
      final migrated = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-bounded',
        scope: _scope,
      ))!;
      expect(migrated.values['quantity'], 50);
      expect(migrated.schemaVersion, 2);

      for (final narrowed in [
        definition(schemaVersion: 3, minimum: -10, maximum: 40),
        definition(schemaVersion: 3, minimum: 60, maximum: 200),
      ]) {
        await expectLater(
          store.saveDocType(narrowed),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DESTRUCTIVE_SCHEMA_CHANGE',
            ),
          ),
        );
      }
      expect(await store.countRecords(_moduleId), 1);
      expect((await store.getExtension(_moduleId))!.version, '0.1.1');
    },
  );

  test(
    'Patterns and cross-field rules reject direct SQLite writes atomically',
    () async {
      final definition =
          _docType(
              fields: [
                _textField(),
                {
                  'name': 'code',
                  'type': 'text',
                  'required': true,
                  'pattern': '[A-Z]+',
                  'label': 'Code',
                  'labelKey': 'asset_register.asset.code',
                },
                for (final name in ['start', 'end'])
                  {
                    'name': name,
                    'type': 'integer',
                    'required': false,
                    if (name == 'start') 'maxValue': 100,
                    if (name == 'end') 'maxValue': 3,
                    'label': name,
                    'labelKey': 'asset_register.asset.$name',
                  },
              ],
            )
            ..['crossFieldValidations'] = [
              {
                'field': 'end',
                'operator': 'greaterThanOrEqual',
                'otherField': 'start',
              },
            ];
      await createActiveExtension(docType: definition);
      final saved = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'valid-pattern-record',
        values: {'name': 'Range', 'code': 'VENTIO', 'start': 2, 'end': 3},
      );
      expect(saved.values['code'], 'VENTIO');
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'invalid-pattern-record',
          values: {
            'name': 'Bad format',
            'code': 'Ventio',
            'start': 1,
            'end': 1,
          },
        ),
        throwsA(
          isA<ExtensionStoreException>()
              .having((error) => error.code, 'code', 'INVALID_RECORD')
              .having(
                (error) => error.message,
                'details',
                contains('code:PATTERN_MISMATCH'),
              ),
        ),
      );
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'invalid-range-record',
          values: {'name': 'Bad range', 'code': 'VALID', 'start': 3, 'end': 2},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.message,
            'details',
            contains('end:CROSS_FIELD_FAILURE:greaterThanOrEqual:start'),
          ),
        ),
      );
      expect(await store.countRecords(_moduleId), 1);

      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: saved.recordId,
          scope: _scope,
          expectedRevision: saved.revision,
          values: {'start': 4},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.message,
            'details',
            contains('end:CROSS_FIELD_FAILURE:greaterThanOrEqual:start'),
          ),
        ),
      );
      expect(await store.countRecords(_moduleId), 1);
      await store.close();
      await openStore();
      final afterRollback = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: saved.recordId,
        scope: _scope,
      ))!;
      expect(afterRollback.values, {
        'name': 'Range',
        'code': 'VENTIO',
        'start': 2,
        'end': 3,
      });
      expect(afterRollback.revision, 1);
      expect(await store.countRecords(_moduleId), 1);
    },
  );

  test('Text length validation blocks destructive schema tightening', () async {
    Map<String, dynamic> titleField({int? minimum = 2, int? maximum = 10}) {
      final field = <String, dynamic>{
        'name': 'title',
        'type': 'text',
        'required': true,
        'label': 'Title',
        'labelKey': 'asset_register.asset.title',
      };
      if (minimum != null) field['minLength'] = minimum;
      if (maximum != null) field['maxLength'] = maximum;
      return field;
    }

    Map<String, dynamic> definition({
      required int schemaVersion,
      int? minimum = 2,
      int? maximum = 10,
    }) => _docType(
      schemaVersion: schemaVersion,
      fields: [titleField(minimum: minimum, maximum: maximum)],
    );

    await createActiveExtension(docType: definition(schemaVersion: 1));
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'title': 'Laptop'},
      recordId: 'asset-title',
    );
    await expectLater(
      store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'title': 'A'},
        recordId: 'asset-short-title',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'INVALID_RECORD',
        ),
      ),
    );

    await store.saveDocType(
      definition(schemaVersion: 2, minimum: 1, maximum: 20),
    );
    for (final narrowed in [
      definition(schemaVersion: 3, minimum: 7, maximum: 20),
      definition(schemaVersion: 3, minimum: 1, maximum: 4),
    ]) {
      await expectLater(
        store.saveDocType(narrowed),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'DESTRUCTIVE_SCHEMA_CHANGE',
          ),
        ),
      );
    }
    final saved = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-title',
      scope: _scope,
    ))!;
    expect(saved.values['title'], 'Laptop');
    expect(saved.schemaVersion, 2);
    expect((await store.getExtension(_moduleId))!.version, '0.1.1');
  });

  test(
    'Removal refuses to destroy data; disable keeps it readable offline',
    () async {
      await createActiveExtension();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Laptop 1'},
        recordId: 'asset-1',
      );

      await store.disable(_moduleId);
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );
      await expectLater(
        store.remove(_moduleId),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await store.countRecords(_moduleId), 1);
    },
  );
}
