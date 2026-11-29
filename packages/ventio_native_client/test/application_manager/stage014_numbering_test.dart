import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _scope = RecordScope(
  organizationId: 'org',
  companyId: 'company',
  branchId: 'branch-a',
);

Map<String, Object?> _definition(
  String moduleId,
  String name, {
  int padding = 4,
  String? dateFormat,
  String resetPolicy = 'never',
  String scope = 'doctype',
  String prefix = 'INV-',
  String gapPolicy = 'preserve',
  bool includeRequiredField = true,
}) {
  final key = moduleId.replaceAll('.', '_');
  return {
    'name': name,
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'operations': ['read', 'create', 'update', 'delete'],
    'fields': [
      if (includeRequiredField)
        {
          'name': 'title',
          'type': 'text',
          'required': true,
          'maxLength': 80,
          'label': 'Title',
          'labelKey': 'extension.$key.title',
        },
      {
        'name': 'documentNumber',
        'type': 'text',
        'required': false,
        'readOnly': true,
        'maxLength': 80,
        'label': 'Document number',
        'labelKey': 'extension.$key.document_number',
      },
    ],
    'naming': {
      'seriesId': 'invoice',
      'field': 'documentNumber',
      'prefix': prefix,
      'padding': padding,
      'dateFormat': ?dateFormat,
      'resetPolicy': resetPolicy,
      'gapPolicy': gapPolicy,
      'scope': scope,
    },
    'permissions': {
      for (final op in ['read', 'create', 'update', 'delete'])
        op: 'extension.$key.${name.toLowerCase()}.$op',
    },
    'ui': {
      'listColumns': ['documentNumber', 'title'],
      'formFields': ['title'],
      'detailFields': ['documentNumber', 'title'],
    },
    'label': name,
    'labelKey': 'extension.$key.${name.toLowerCase()}',
  };
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String path;
  late LocalExtensionStore store;
  var clockValue = DateTime.utc(2026, 1, 31, 12);

  Future<LocalExtensionStore> open({bool singleInstance = true}) =>
      LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        clock: () => clockValue,
        enforceLocalIdentity: true,
        singleInstance: singleInstance,
      );

  Future<void> signIn(
    LocalExtensionStore target, {
    String username = 'numbering-owner',
    String password = 'S014-Numbering-Password-2026!',
  }) async {
    expect(
      await target.authenticateLocalOwner(
        username: username,
        password: password,
      ),
      isNotNull,
    );
  }

  Future<void> addType(
    String moduleId,
    String name, {
    int padding = 4,
    String? dateFormat,
    String resetPolicy = 'never',
    String scope = 'doctype',
    String prefix = 'INV-',
    String gapPolicy = 'preserve',
    bool includeRequiredField = true,
  }) async {
    if (await store.getExtension(moduleId) == null) {
      await store.createExtension(
        moduleId: moduleId,
        displayName: moduleId,
        description: '',
      );
    }
    await store.saveDocType(
      _definition(
        moduleId,
        name,
        padding: padding,
        dateFormat: dateFormat,
        resetPolicy: resetPolicy,
        scope: scope,
        prefix: prefix,
        gapPolicy: gapPolicy,
        includeRequiredField: includeRequiredField,
      ),
    );
    if ((await store.getExtension(moduleId))!.state != ExtensionState.active) {
      await store.activate(moduleId);
    }
  }

  Future<LocalExtensionRecord> create(
    String id, {
    String moduleId = 'com.example.numbering',
    String typeName = 'Invoice',
    RecordScope scope = _scope,
    Map<String, dynamic> values = const {'title': 'Example'},
  }) => store.createRecord(
    moduleId: moduleId,
    docTypeName: typeName,
    scope: scope,
    recordId: id,
    values: values,
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s014-');
    path = '${temp.path}/numbering.sqlite3';
    clockValue = DateTime.utc(2026, 1, 31, 12);
    store = await open();
    await store.createLocalWorkspace(
      workspaceName: 'S014 Workspace',
      ownerDisplayName: 'Test Owner',
      username: 'numbering-owner',
      password: 'S014-Numbering-Password-2026!',
    );
    await addType(
      'com.example.numbering',
      'Invoice',
      dateFormat: 'yyyy-MM',
      resetPolicy: 'monthly',
      scope: 'branch',
    );
  });

  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test('S014-AC01 prefix padding and optional date formatting', () async {
    final record = await create('date-1');
    expect(record.values['documentNumber'], 'INV-2026-01-0001');
    final bare = DocumentNamingSeries.fromJson({
      'seriesId': 'plain',
      'field': 'documentNumber',
      'prefix': 'DOC-',
      'padding': 3,
    });
    expect(bare.formatNumber(12), 'DOC-012');
    expect(
      DocumentNamingSeries.fromJson({
        'seriesId': 'dated',
        'field': 'documentNumber',
        'prefix': 'D-',
        'padding': 2,
        'dateFormat': 'yy-MM-dd',
      }).formatNumber(7, date: DateTime.utc(2026, 3, 9)),
      'D-26-03-09-07',
    );
  });

  test(
    'S014-AC02 scopes isolate branch application DocType and workspace',
    () async {
      final a = await create('branch-a-1');
      final b = await create(
        'branch-b-1',
        scope: const RecordScope(
          organizationId: 'org',
          companyId: 'company',
          branchId: 'branch-b',
        ),
      );
      expect(a.values['documentNumber'], 'INV-2026-01-0001');
      expect(b.values['documentNumber'], 'INV-2026-01-0001');

      await addType('com.example.numbering', 'CreditNote', scope: 'branch');
      expect(
        (await create(
          'credit-1',
          typeName: 'CreditNote',
        )).values['documentNumber'],
        'INV-0001',
      );
      await addType('com.example.other', 'Invoice', scope: 'branch');
      expect(
        (await create(
          'other-app-1',
          moduleId: 'com.example.other',
        )).values['documentNumber'],
        'INV-0001',
      );

      final secondPath = '${temp.path}/other-workspace.sqlite3';
      final other = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: secondPath,
        clock: () => clockValue,
        enforceLocalIdentity: true,
      );
      await other.createLocalWorkspace(
        workspaceName: 'Other S014 Workspace',
        ownerDisplayName: 'Other Owner',
        username: 'other-numbering-owner',
        password: 'S014-Other-Numbering-Password-2026!',
      );
      await signIn(
        other,
        username: 'other-numbering-owner',
        password: 'S014-Other-Numbering-Password-2026!',
      );
      await other.createExtension(
        moduleId: 'com.example.numbering',
        displayName: 'numbering',
        description: '',
      );
      await other.saveDocType(
        _definition(
          'com.example.numbering',
          'Invoice',
          scope: 'branch',
          dateFormat: 'yyyy-MM',
        ),
      );
      await other.activate('com.example.numbering');
      final separateWorkspaceRecord = await other.createRecord(
        moduleId: 'com.example.numbering',
        docTypeName: 'Invoice',
        scope: _scope,
        recordId: 'other-workspace',
        values: const {'title': 'Other workspace'},
      );
      expect(
        separateWorkspaceRecord.values['documentNumber'],
        'INV-2026-01-0001',
      );
      await other.close();
    },
  );

  test('S014-AC03 concurrent allocations are unique', () async {
    final second = await open(singleInstance: false);
    await signIn(second);
    final results = await Future.wait([
      for (var index = 0; index < 24; index++)
        (index.isEven ? store : second).createRecord(
          moduleId: 'com.example.numbering',
          docTypeName: 'Invoice',
          scope: _scope,
          recordId: 'parallel-$index',
          values: {'title': 'Parallel $index'},
        ),
    ]);
    final numbers = results
        .map((record) => record.values['documentNumber'] as String)
        .toSet();
    expect(numbers, hasLength(24));
    expect(numbers, contains('INV-2026-01-0001'));
    expect(numbers, contains('INV-2026-01-0024'));
    await second.close();
  });

  test('S014-AC04 counters persist after reopening SQLite', () async {
    expect(
      (await create('persist-1')).values['documentNumber'],
      'INV-2026-01-0001',
    );
    await store.close();
    store = await open();
    await signIn(store);
    expect(
      (await create('persist-2')).values['documentNumber'],
      'INV-2026-01-0002',
    );
  });

  test('S014-AC05 failed record transaction rolls counter back', () async {
    await expectLater(create('invalid', values: const {}), throwsA(anything));
    expect(
      (await create('after-rollback')).values['documentNumber'],
      'INV-2026-01-0001',
    );
  });

  test('S014-AC06 monthly period changes and safe explicit reset', () async {
    expect((await create('jan')).values['documentNumber'], 'INV-2026-01-0001');
    clockValue = DateTime.utc(2026, 2, 1);
    expect((await create('feb')).values['documentNumber'], 'INV-2026-02-0001');
    await expectLater(
      store.resetDocumentNumberSequence(
        moduleId: 'com.example.numbering',
        docTypeName: 'Invoice',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'NUMBERING_RESET_NOT_SAFE',
        ),
      ),
    );
    await addType('com.example.numbering', 'EmptySeries');
    await store.resetDocumentNumberSequence(
      moduleId: 'com.example.numbering',
      docTypeName: 'EmptySeries',
    );
    expect(
      (await create(
        'empty-1',
        typeName: 'EmptySeries',
      )).values['documentNumber'],
      'INV-0001',
    );
    await addType(
      'com.example.numbering',
      'Annual',
      dateFormat: 'yyyy',
      resetPolicy: 'yearly',
    );
    expect(
      (await create('annual-1', typeName: 'Annual')).values['documentNumber'],
      'INV-2026-0001',
    );
    clockValue = DateTime.utc(2027, 1, 1);
    expect(
      (await create('annual-2', typeName: 'Annual')).values['documentNumber'],
      'INV-2027-0001',
    );
  });

  test(
    'S014-AC07 invalid and changed duplicate configuration is rejected',
    () async {
      expect(
        () => DocumentNamingSeries.fromJson({
          'seriesId': 'bad',
          'field': 'documentNumber',
          'prefix': 'INV-',
          'padding': 4,
          'gapPolicy': 'reuse',
        }),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => DocumentNamingSeries.fromJson({
          'seriesId': 'bad-date',
          'field': 'documentNumber',
          'prefix': 'INV-',
          'padding': 4,
          'dateFormat': 2026,
        }),
        throwsA(isA<ContractError>()),
      );
      await create('configured');
      clockValue = DateTime.utc(2026, 2, 1);
      final changedDefinition = _definition(
        'com.example.numbering',
        'Invoice',
        dateFormat: 'yyyy-MM',
        resetPolicy: 'monthly',
        scope: 'branch',
        prefix: 'ALT-',
      )..['schemaVersion'] = 2;
      await expectLater(
        store.saveDocType(changedDefinition),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'NUMBERING_CONFIGURATION_CONFLICT',
          ),
        ),
      );
    },
  );

  test('S014-AC08 sequence exhaustion does not wrap', () async {
    await addType('com.example.numbering', 'Tiny', padding: 1);
    for (var index = 1; index <= 9; index++) {
      await create('tiny-$index', typeName: 'Tiny');
    }
    await expectLater(
      create('tiny-overflow', typeName: 'Tiny'),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'NUMBERING_SEQUENCE_EXHAUSTED',
        ),
      ),
    );
  });

  test('S014-AC09 assigned numbers are immutable on update', () async {
    final record = await create('immutable');
    await expectLater(
      store.updateRecord(
        moduleId: record.moduleId,
        docTypeName: record.docTypeName,
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'documentNumber': 'INJECTED'},
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    final updated = await store.updateRecord(
      moduleId: record.moduleId,
      docTypeName: record.docTypeName,
      recordId: record.recordId,
      scope: _scope,
      expectedRevision: 1,
      values: const {'title': 'Updated'},
    );
    expect(updated.values['documentNumber'], 'INV-2026-01-0001');
  });

  test('S014-AC10 preview does not consume the production sequence', () async {
    expect(
      await store.previewDocumentNumber(
        moduleId: 'com.example.numbering',
        docTypeName: 'Invoice',
        scope: _scope,
      ),
      'INV-2026-01-0001',
    );
    expect(
      await store.previewDocumentNumber(
        moduleId: 'com.example.numbering',
        docTypeName: 'Invoice',
        scope: _scope,
      ),
      'INV-2026-01-0001',
    );
    expect(
      (await create('preview-live')).values['documentNumber'],
      'INV-2026-01-0001',
    );
  });

  test(
    'preview and allocation both skip occupied display candidates',
    () async {
      final first = await create('occupied-preview');
      expect(first.values['documentNumber'], 'INV-2026-01-0001');
      await store.close();
      final legacy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await legacy.update(
          'local_extension_records',
          {
            'data_json':
                '{"documentNumber":"INV-2026-01-0002","title":"Occupied"}',
          },
          where: 'record_id = ?',
          whereArgs: ['occupied-preview'],
        );
      } finally {
        await legacy.close();
      }
      store = await open();
      await signIn(store);
      expect(
        await store.previewDocumentNumber(
          moduleId: 'com.example.numbering',
          docTypeName: 'Invoice',
          scope: _scope,
        ),
        'INV-2026-01-0003',
      );
      expect(
        (await create('after-occupied-preview')).values['documentNumber'],
        'INV-2026-01-0003',
      );
    },
  );

  testWidgets('authenticated standalone form previews and assigns a number', (
    tester,
  ) async {
    await tester.runAsync(() => signIn(store));
    expect(await tester.runAsync(store.getLocalWorkspaceInfo), isNotNull);
    final metadata = _definition(
      'com.example.numbering',
      'Invoice',
      dateFormat: 'yyyy-MM',
      resetPolicy: 'monthly',
      scope: 'branch',
    );
    (metadata['ui'] as Map<String, dynamic>)['formFields'] = [
      'title',
      'documentNumber',
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: 'com.example.numbering',
          definition: DocTypeDefinition.fromJson(metadata),
          scope: _scope,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    final numberField = fields.singleWhere(
      (field) => field.controller?.text == 'INV-2026-01-0001',
    );
    expect(numberField.readOnly, isTrue);
    final titleField = fields.firstWhere(
      (field) => field.controller?.text != 'INV-2026-01-0001',
    );
    await tester.enterText(find.byWidget(titleField), 'Authenticated invoice');
    final save = find.text('Save on device');
    await tester.ensureVisible(save);
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.ancestor(of: save, matching: find.byType(FilledButton)),
    );
    expect(button.onPressed, isNotNull);
    await tester.runAsync(() async {
      final result = Function.apply(button.onPressed!, const []);
      if (result is Future) await result;
    });
    await tester.pump(const Duration(milliseconds: 500));
    final records = await tester.runAsync(
      () => store.listRecords(
        moduleId: 'com.example.numbering',
        docTypeName: 'Invoice',
        scope: _scope,
      ),
    );
    final saved = records!.single;
    expect(saved.values['documentNumber'], 'INV-2026-01-0001');
    expect(saved.values['title'], 'Authenticated invoice');
  });

  test('S014-AC13 reset periods require distinguishing date components', () {
    expect(
      () => DocumentNamingSeries.fromJson({
        'seriesId': 'monthly',
        'field': 'documentNumber',
        'prefix': 'INV-',
        'padding': 4,
        'resetPolicy': 'monthly',
        'dateFormat': 'MM',
      }),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => DocumentNamingSeries.fromJson({
        'seriesId': 'annual',
        'field': 'documentNumber',
        'prefix': 'INV-',
        'padding': 4,
        'resetPolicy': 'yearly',
        'dateFormat': 'yy',
      }),
      throwsA(isA<ContractError>()),
    );
  });

  test('S014-AC14 series ID cannot bypass allocation history', () async {
    await create('identity-history');
    final changed = _definition(
      'com.example.numbering',
      'Invoice',
      dateFormat: 'yyyy-MM',
      resetPolicy: 'monthly',
      scope: 'branch',
    );
    (changed['naming'] as Map)['seriesId'] = 'replacement';
    changed['schemaVersion'] = 2;
    await expectLater(
      store.saveDocType(changed),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'NUMBERING_CONFIGURATION_CONFLICT',
        ),
      ),
    );
    expect(
      DocTypeDefinition.fromJson(
        (await store.getDocType('com.example.numbering', 'Invoice'))!,
      ).namingSeries!.seriesId,
      'invoice',
    );
  });

  test('S014-AC15 reuse_latest checks the entire organization scope', () async {
    await addType(
      'com.example.numbering',
      'ReusableOrganization',
      gapPolicy: 'reuse_latest',
      scope: 'organization',
    );
    final allocated = await create(
      'reuse-org-a',
      typeName: 'ReusableOrganization',
    );
    final otherBranch = await create(
      'reuse-org-b',
      typeName: 'ReusableOrganization',
      scope: const RecordScope(
        organizationId: 'org',
        companyId: 'company',
        branchId: 'branch-b',
      ),
    );
    expect(otherBranch.values['documentNumber'], 'INV-0002');
    // Reproduce a legacy import collision in a different branch of this shared
    // organization sequence; reclamation must not reset the counter to 1.
    final db = await databaseFactoryFfi.openDatabase(path);
    try {
      final values = Map<String, Object?>.of(otherBranch.values)
        ..['documentNumber'] = allocated.values['documentNumber'];
      await db.update(
        'local_extension_records',
        {'data_json': jsonEncode(values)},
        where: 'record_id = ?',
        whereArgs: [otherBranch.recordId],
      );
      await store.deleteLocalRecord(
        moduleId: allocated.moduleId,
        docTypeName: allocated.docTypeName,
        recordId: allocated.recordId,
        scope: _scope,
      );
      expect(
        (await create(
          'reuse-org-next',
          typeName: 'ReusableOrganization',
        )).values['documentNumber'],
        'INV-0003',
      );
    } finally {
      await db.close();
    }
  });

  test(
    'S014-AC16 schema upgrades reject legacy collisions atomically',
    () async {
      final first = await create('legacy-first');
      final second = await create('legacy-second');
      final db = await databaseFactoryFfi.openDatabase(path);
      try {
        await db.update(
          'local_extension_records',
          {
            'data_json': jsonEncode({
              ...second.values,
              'documentNumber': first.values['documentNumber'],
            }),
          },
          where: 'record_id = ?',
          whereArgs: [second.recordId],
        );
        final changed = _definition(
          'com.example.numbering',
          'Invoice',
          dateFormat: 'yyyy-MM',
          resetPolicy: 'monthly',
          scope: 'branch',
        )..['schemaVersion'] = 2;
        await expectLater(
          store.saveDocType(changed),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'NUMBERING_EXISTING_COLLISION',
            ),
          ),
        );
        final persisted = DocTypeDefinition.fromJson(
          (await store.getDocType('com.example.numbering', 'Invoice'))!,
        );
        expect(persisted.schemaVersion, 1);
        expect(
          (await store.getRecord(
            moduleId: 'com.example.numbering',
            docTypeName: 'Invoice',
            recordId: second.recordId,
            scope: _scope,
          ))!.values['documentNumber'],
          first.values['documentNumber'],
        );
        await store.disable('com.example.numbering');
        await expectLater(
          store.activate('com.example.numbering'),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'NUMBERING_EXISTING_COLLISION',
            ),
          ),
        );
        expect(
          (await store.getExtension('com.example.numbering'))!.state,
          ExtensionState.disabled,
        );
      } finally {
        await db.close();
      }
    },
  );

  test(
    'S014-AC17 legacy provisional names do not consume display numbers',
    () async {
      final legacy = await create('legacy-provisional');
      final db = await databaseFactoryFfi.openDatabase(path);
      try {
        await db.update(
          'local_extension_records',
          {
            'data_json': jsonEncode({
              ...legacy.values,
              'documentNumber': 'LOCAL-legacy-provisional',
            }),
          },
          where: 'record_id = ?',
          whereArgs: [legacy.recordId],
        );
        final next = await create('after-legacy-provisional');
        expect(next.values['documentNumber'], 'INV-2026-01-0002');
        expect(
          (await store.getRecord(
            moduleId: legacy.moduleId,
            docTypeName: legacy.docTypeName,
            recordId: legacy.recordId,
            scope: _scope,
          ))!.values['documentNumber'],
          'LOCAL-legacy-provisional',
        );
      } finally {
        await db.close();
      }
    },
  );

  test(
    'S014-AC12 reuse_latest only reclaims the latest deleted value',
    () async {
      final preserved = await create('preserved-gap');
      await store.deleteLocalRecord(
        moduleId: preserved.moduleId,
        docTypeName: preserved.docTypeName,
        recordId: preserved.recordId,
        scope: _scope,
      );
      expect(
        (await create('preserved-gap-next')).values['documentNumber'],
        'INV-2026-01-0002',
      );
      await addType(
        'com.example.numbering',
        'Reusable',
        gapPolicy: 'reuse_latest',
      );
      final first = await create('reuse-1', typeName: 'Reusable');
      expect(first.values['documentNumber'], 'INV-0001');
      await store.deleteLocalRecord(
        moduleId: first.moduleId,
        docTypeName: first.docTypeName,
        recordId: first.recordId,
        scope: _scope,
      );
      expect(
        (await create(
          'reuse-again',
          typeName: 'Reusable',
        )).values['documentNumber'],
        'INV-0001',
      );
    },
  );
}
