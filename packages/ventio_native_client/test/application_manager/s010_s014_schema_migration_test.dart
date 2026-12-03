import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_attachment_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';

const _moduleId = 'com.example.schema_integration';
const _ownerPassword = 'S010-S014-migration-owner-2026!';
const _scope = RecordScope(
  organizationId: 'migration-organization',
  companyId: 'migration-company',
  branchId: 'migration-branch',
);
final _attachmentBytes = utf8.encode('preserve-this-attachment-across-v21');

Map<String, Object?> _assetDefinition({
  bool withNaming = true,
  bool withRelationships = true,
  int schemaVersion = 1,
}) => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': schemaVersion,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.schema_integration.asset.title',
    },
    {
      'name': 'documentNumber',
      'type': 'text',
      'required': false,
      'readOnly': true,
      'maxLength': 80,
      'label': 'Document number',
      'labelKey': 'extension.schema_integration.asset.document_number',
    },
  ],
  if (withNaming)
    'naming': {
      'seriesId': 'asset',
      'field': 'documentNumber',
      'prefix': 'AST-',
      'padding': 4,
      'resetPolicy': 'never',
      'gapPolicy': 'preserve',
      'scope': 'doctype',
    },
  if (withRelationships)
    'relationships': [
      {
        'id': 'relatedAssets',
        'name': 'Related assets',
        'targetDocType': 'Asset',
        'cardinality': 'manyToMany',
        'onDelete': 'restrict',
      },
    ],
  'permissions': {
    'read': 'extension.com_example_schema_integration.asset.read',
    'create': 'extension.com_example_schema_integration.asset.create',
    'update': 'extension.com_example_schema_integration.asset.update',
    'delete': 'extension.com_example_schema_integration.asset.delete',
  },
  'ui': {
    'listColumns': ['title', 'documentNumber'],
    'formFields': ['title', 'documentNumber'],
    'detailFields': ['title', 'documentNumber'],
  },
  'label': 'Asset',
  'labelKey': 'extension.schema_integration.asset.label',
};

enum _HistoricalLayout { v16, s010v17, s014v17, s010v18, v20 }

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late Directory attachmentRoot;
  LocalExtensionStore? store;
  LocalRecordAttachmentService? attachments;
  AttachmentMetadata? savedAttachment;

  Future<LocalExtensionStore> openStore() => LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: databasePath,
    enforceLocalIdentity: true,
    singleInstance: false,
  );

  Future<void> seed() async {
    store = await openStore();
    await store!.createLocalWorkspace(
      workspaceName: 'Schema migration workspace',
      ownerDisplayName: 'Migration owner',
      username: 'migration-owner',
      password: _ownerPassword,
    );
    await store!.createExtension(
      moduleId: _moduleId,
      displayName: 'Schema integration',
      description: 'Disposable schema 21 migration fixture.',
    );
    await store!.saveDocType(_assetDefinition());
    await store!.activate(_moduleId);
    final source = await store!.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'seed-source',
      values: const {'title': 'Seed source'},
    );
    await store!.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'seed-target',
      values: const {'title': 'Seed target'},
    );
    await store!.addRelationshipLink(
      moduleId: _moduleId,
      sourceDocType: 'Asset',
      relationshipId: 'relatedAssets',
      sourceRecordId: 'seed-source',
      targetRecordId: 'seed-target',
      scope: _scope,
    );
    attachmentRoot = Directory('${temporary.path}/managed-attachments');
    attachments = await LocalRecordAttachmentService.open(
      records: store!,
      factory: databaseFactoryFfi,
      root: attachmentRoot,
    );
    savedAttachment = await attachments!.upload(
      record: source,
      scope: _scope,
      filename: 'schema-fixture.txt',
      contentType: 'text/plain',
      bytes: _attachmentBytes,
    );
  }

  Future<void> closeOpenHandles() async {
    await attachments?.close();
    attachments = null;
    await store?.close();
    store = null;
  }

  Future<Database> openRawDatabase() => databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );

  Future<void> setHistoricalMetadata(
    Database database, {
    required bool withNaming,
    required bool withRelationships,
    bool legacyProvisionalValues = false,
  }) async {
    final rows = await database.query(
      'local_extension_doctypes',
      columns: const ['metadata_json'],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: const [_moduleId, 'Asset'],
      limit: 1,
    );
    final metadata = Map<String, dynamic>.from(
      jsonDecode(rows.single['metadata_json']! as String) as Map,
    );
    if (!withNaming) metadata.remove('naming');
    if (!withRelationships) metadata.remove('relationships');
    await database.update(
      'local_extension_doctypes',
      {'metadata_json': canonicalJson(metadata)},
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: const [_moduleId, 'Asset'],
    );

    if (legacyProvisionalValues) {
      for (final recordId in const ['seed-source', 'seed-target']) {
        final recordRows = await database.query(
          'local_extension_records',
          columns: const ['data_json'],
          where: 'record_id = ?',
          whereArgs: [recordId],
          limit: 1,
        );
        final values = Map<String, dynamic>.from(
          jsonDecode(recordRows.single['data_json']! as String) as Map,
        );
        values['documentNumber'] = 'LOCAL-legacy-$recordId';
        await database.update(
          'local_extension_records',
          {'data_json': canonicalJson(values)},
          where: 'record_id = ?',
          whereArgs: [recordId],
        );
      }
    }
  }

  Future<void> configureHistoricalLayout(_HistoricalLayout layout) async {
    await closeOpenHandles();
    final database = await openRawDatabase();
    try {
      final targetVersion = switch (layout) {
        _HistoricalLayout.v16 => 16,
        _HistoricalLayout.s010v17 || _HistoricalLayout.s014v17 => 17,
        _HistoricalLayout.s010v18 => 18,
        _HistoricalLayout.v20 => 20,
      };
      // v28 adds password-attempt and recovery storage. Historical layouts
      // must not inherit those tables from the current-schema seed.
      await database.execute('DROP TABLE IF EXISTS local_owner_recovery');
      await database.execute('DROP TABLE IF EXISTS local_auth_attempts');
      if (targetVersion < 25) {
        await database.execute(
          'DROP TABLE IF EXISTS local_extension_customizations',
        );
      }
      if (targetVersion < 23) {
        await database.execute(
          'DROP TABLE IF EXISTS local_extension_update_recovery_points',
        );
      }
      if (targetVersion < 22) {
        await database.execute('DROP TABLE IF EXISTS local_extension_versions');
      }
      if (targetVersion < 21) {
        await database.execute(
          'DROP TABLE IF EXISTS local_schema_migration_history',
        );
      }
      if (targetVersion < 19) {
        await database.execute('DROP TABLE IF EXISTS local_numbering_counters');
      }
      if (targetVersion < 24) {
        await database.execute(
          'ALTER TABLE local_extensions DROP COLUMN installation_state',
        );
      }
      switch (layout) {
        case _HistoricalLayout.v16:
          await setHistoricalMetadata(
            database,
            withNaming: false,
            withRelationships: false,
            legacyProvisionalValues: true,
          );
          await database.execute('DROP TABLE local_relationship_links');
          await database.execute(
            'DROP TABLE IF EXISTS local_numbering_counters',
          );
          await database.execute('PRAGMA user_version = 16');
          break;
        case _HistoricalLayout.s010v17:
          await setHistoricalMetadata(
            database,
            withNaming: false,
            withRelationships: true,
            legacyProvisionalValues: true,
          );
          final rows = await database.query(
            'local_relationship_links',
            columns: const [
              'module_id',
              'relationship_id',
              'source_record_id',
              'target_record_id',
              'organization_id',
              'company_id',
              'branch_id',
              'created_at_utc',
            ],
          );
          await database.execute(
            'DROP INDEX IF EXISTS local_relationship_links_target',
          );
          await database.execute(
            'ALTER TABLE local_relationship_links '
            'RENAME TO local_relationship_links_final_fixture',
          );
          await database.execute('''
            CREATE TABLE local_relationship_links (
              module_id TEXT NOT NULL,
              relationship_id TEXT NOT NULL,
              source_record_id TEXT NOT NULL,
              target_record_id TEXT NOT NULL,
              organization_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              created_at_utc TEXT NOT NULL,
              PRIMARY KEY (module_id, relationship_id, source_record_id,
                target_record_id),
              FOREIGN KEY (source_record_id)
                REFERENCES local_extension_records(record_id) ON DELETE RESTRICT,
              FOREIGN KEY (target_record_id)
                REFERENCES local_extension_records(record_id) ON DELETE RESTRICT
            )
          ''');
          for (final row in rows) {
            await database.insert('local_relationship_links', row);
          }
          await database.execute(
            'DROP TABLE local_relationship_links_final_fixture',
          );
          await database.execute('''
            CREATE INDEX local_relationship_links_target
            ON local_relationship_links(module_id, relationship_id,
              target_record_id)
          ''');
          await database.execute(
            'DROP TABLE IF EXISTS local_numbering_counters',
          );
          await database.execute('PRAGMA user_version = 17');
          break;
        case _HistoricalLayout.s014v17:
          await setHistoricalMetadata(
            database,
            withNaming: true,
            withRelationships: false,
          );
          await database.execute('DROP TABLE local_relationship_links');
          await database.execute('PRAGMA user_version = 17');
          break;
        case _HistoricalLayout.s010v18:
          await setHistoricalMetadata(
            database,
            withNaming: false,
            withRelationships: true,
            legacyProvisionalValues: true,
          );
          await database.execute(
            'DROP TABLE IF EXISTS local_numbering_counters',
          );
          await database.execute('PRAGMA user_version = 18');
          break;
        case _HistoricalLayout.v20:
          await database.execute(
            'DROP TABLE IF EXISTS local_schema_migration_history',
          );
          await database.execute('PRAGMA user_version = 20');
          break;
      }
    } finally {
      await database.close();
    }
  }

  Future<void> expectSchema28() async {
    final database = await openRawDatabase();
    try {
      expect(
        (await database.rawQuery('PRAGMA user_version')).single['user_version'],
        28,
      );
      final tables = await database.rawQuery('''
        SELECT name FROM sqlite_master WHERE type = 'table'
          AND name IN (
            'local_relationship_links', 'local_numbering_counters',
            'local_schema_migration_history', 'local_extension_versions',
            'local_roles', 'local_role_assignments', 'local_role_permissions',
            'local_auth_attempts', 'local_owner_recovery'
          )
        ORDER BY name
      ''');
      expect(tables.map((row) => row['name']).toList(), [
        'local_auth_attempts',
        'local_extension_versions',
        'local_numbering_counters',
        'local_owner_recovery',
        'local_relationship_links',
        'local_role_assignments',
        'local_role_permissions',
        'local_roles',
        'local_schema_migration_history',
      ]);
      final columns = await database.rawQuery(
        'PRAGMA table_info(local_relationship_links)',
      );
      expect(
        columns.any((column) => column['name'] == 'source_doctype'),
        isTrue,
      );
    } finally {
      await database.close();
    }
  }

  Future<void> signIn() async {
    expect(
      await store!.authenticateLocalOwner(
        username: 'migration-owner',
        password: _ownerPassword,
      ),
      isNotNull,
    );
  }

  Future<void> assertAttachmentPreserved() async {
    final record = await store!.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'seed-source',
      scope: _scope,
    );
    expect(record, isNotNull);
    attachments = await LocalRecordAttachmentService.open(
      records: store!,
      factory: databaseFactoryFfi,
      root: attachmentRoot,
    );
    final listed = await attachments!.list(record: record!, scope: _scope);
    expect(listed, hasLength(1));
    expect(listed.single.id, savedAttachment!.id);
    expect(listed.single.filename, 'schema-fixture.txt');
    final content = await attachments!.read(
      record: record,
      scope: _scope,
      id: savedAttachment!.id,
    );
    expect(content.bytes, _attachmentBytes);
  }

  Future<void> verifyMigratedData(_HistoricalLayout layout) async {
    store = await openStore();
    await signIn();
    await expectSchema28();

    final records = await store!.listRecords(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
    );
    expect(records.map((record) => record.recordId).toSet(), {
      'seed-source',
      'seed-target',
    });
    final source = records.singleWhere(
      (record) => record.recordId == 'seed-source',
    );
    final target = records.singleWhere(
      (record) => record.recordId == 'seed-target',
    );
    final numberingExisted =
        layout == _HistoricalLayout.s014v17 || layout == _HistoricalLayout.v20;
    if (numberingExisted) {
      expect(source.values['documentNumber'], 'AST-0001');
      expect(target.values['documentNumber'], 'AST-0002');
    } else {
      expect(source.values['documentNumber'], 'LOCAL-legacy-seed-source');
      expect(target.values['documentNumber'], 'LOCAL-legacy-seed-target');
    }

    final hadRelationships =
        layout == _HistoricalLayout.s010v17 ||
        layout == _HistoricalLayout.s010v18 ||
        layout == _HistoricalLayout.v20;
    if (hadRelationships) {
      final links = await store!.getRelationshipTargets(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'seed-source',
        scope: _scope,
      );
      expect(links.map((record) => record.recordId), ['seed-target']);
    }

    await assertAttachmentPreserved();

    final previous = await store!.getDocType(_moduleId, 'Asset');
    expect(previous, isNotNull);
    final upgradedDefinition = _assetDefinition(schemaVersion: 2);
    await store!.saveDocType(upgradedDefinition);
    final created = await store!.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'created-after-migration',
      values: const {'title': 'Created after migration'},
    );
    expect(
      created.values['documentNumber'],
      numberingExisted ? 'AST-0003' : 'AST-0001',
    );
    await store!.addRelationshipLink(
      moduleId: _moduleId,
      sourceDocType: 'Asset',
      relationshipId: 'relatedAssets',
      sourceRecordId: created.recordId,
      targetRecordId: 'seed-target',
      scope: _scope,
    );
    expect(
      (await store!.getRelationshipTargets(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: created.recordId,
        scope: _scope,
      )).map((record) => record.recordId),
      ['seed-target'],
    );

    final database = await openRawDatabase();
    try {
      final counters = await database.query(
        'local_numbering_counters',
        columns: const ['next_value'],
        where: 'module_id = ? AND doctype_name = ? AND series_id = ?',
        whereArgs: const [_moduleId, 'Asset', 'asset'],
      );
      expect(counters, hasLength(1));
      expect(counters.single['next_value'], numberingExisted ? 4 : 2);
    } finally {
      await database.close();
    }

    await closeOpenHandles();
    store = await openStore();
    await signIn();
    final reopened = await store!.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'created-after-migration',
      scope: _scope,
    );
    expect(
      reopened?.values['documentNumber'],
      created.values['documentNumber'],
    );
    expect(
      (await store!.getRelationshipTargets(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'created-after-migration',
        scope: _scope,
      )).map((record) => record.recordId),
      ['seed-target'],
    );
    await assertAttachmentPreserved();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('s010-s014-schema19-');
    databasePath = '${temporary.path}/extensions.sqlite3';
    savedAttachment = null;
    store = null;
    attachments = null;
  });

  tearDown(() async {
    await closeOpenHandles();
    await temporary.delete(recursive: true);
  });

  test('fresh local store creates the combined v28 schema', () async {
    store = await openStore();
    await expectSchema28();
  });

  for (final testCase in <(_HistoricalLayout, String)>[
    (_HistoricalLayout.v16, 'v16'),
    (_HistoricalLayout.s010v17, 'independent S010 v17'),
    (_HistoricalLayout.s014v17, 'independent S014 v17'),
    (_HistoricalLayout.s010v18, 'S010-only v18'),
    (_HistoricalLayout.v20, 'v20'),
  ]) {
    test(
      'upgrades ${testCase.$2} to v28 without losing local data',
      () async {
        await seed();
        await configureHistoricalLayout(testCase.$1);
        await verifyMigratedData(testCase.$1);
      },
      // Real password derivation and migration/reopen checks exceeded 30s
      // on the local Windows runner. Keep the full migration assertions.
      timeout: const Timeout(Duration(seconds: 90)),
    );
  }
}
