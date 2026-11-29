import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';

const _module = 'com.example.relationships';
const _scope = RecordScope(
  organizationId: 'org',
  companyId: 'company',
  branchId: 'branch',
);

Map<String, Object?> _field(String name) => {
  'name': name,
  'type': 'text',
  'required': false,
  'maxLength': 80,
  'label': name,
  'labelKey': 'extension.relationships.field.$name',
};

Map<String, Object?> _type(
  String name, {
  List<Map<String, Object?>> relationships = const [],
}) => {
  'name': name,
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [_field('title')],
  'relationships': relationships,
  'permissions': {
    'read': 'extension.com_example_relationships.${name.toLowerCase()}.read',
    'create':
        'extension.com_example_relationships.${name.toLowerCase()}.create',
    'update':
        'extension.com_example_relationships.${name.toLowerCase()}.update',
    'delete':
        'extension.com_example_relationships.${name.toLowerCase()}.delete',
  },
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
  },
  'label': name,
  'labelKey': 'extension.relationships.doctype.${name.toLowerCase()}',
};

Map<String, Object?> _relation(
  String id,
  String target, {
  String cardinality = 'manyToMany',
  String onDelete = 'restrict',
}) => {
  'id': id,
  'name': id,
  'targetDocType': target,
  'cardinality': cardinality,
  'onDelete': onDelete,
};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String path;
  late LocalExtensionStore store;

  Future<LocalExtensionStore> open({bool singleInstance = true}) =>
      LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        singleInstance: singleInstance,
      );

  Future<void> setup(List<Map<String, Object?>> types) async {
    await store.createExtension(
      moduleId: _module,
      displayName: 'Relationships',
      description: '',
    );
    for (final type in types) {
      await store.saveDocType(type);
    }
    await store.activate(_module);
  }

  Future<void> makeRecord(String type, String id) => store.createRecord(
    moduleId: _module,
    docTypeName: type,
    scope: _scope,
    recordId: id,
    values: {'title': id},
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s010-');
    path = '${temp.path}/relationships.sqlite3';
    store = await open();
  });

  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test('many-to-many CRUD persists stable target IDs across reopen', () async {
    await setup([
      _type('Tag'),
      _type('Group', relationships: [_relation('tags', 'Tag')]),
    ]);
    await makeRecord('Group', 'g1');
    await makeRecord('Tag', 't1');
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Group',
      relationshipId: 'tags',
      sourceRecordId: 'g1',
      targetRecordId: 't1',
      scope: _scope,
    );
    await expectLater(
      store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'g1',
        targetRecordId: 't1',
        scope: _scope,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'stable duplicate code',
          'DUPLICATE_RELATIONSHIP',
        ),
      ),
    );
    await store.close();
    store = await open();
    expect(
      (await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'g1',
        scope: _scope,
      )).map((record) => record.recordId),
      ['t1'],
    );
    await store.removeRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Group',
      relationshipId: 'tags',
      sourceRecordId: 'g1',
      targetRecordId: 't1',
      scope: _scope,
    );
    expect(
      await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'g1',
        scope: _scope,
      ),
      isEmpty,
    );
  });

  test(
    'S010-RC01: package export and import preserve relationship metadata',
    () async {
      await setup([
        _type('Tag'),
        _type('Group', relationships: [_relation('tags', 'Tag')]),
      ]);
      final exported = await store.exportBundle(_module);
      final roundTripped = ExtensionBundle.fromJson(exported.toJson());
      expect(
        roundTripped.docTypeJson.singleWhere(
          (type) => type['name'] == 'Group',
        )['relationships'],
        [_relation('tags', 'Tag')],
      );
      final invalidPackage =
          jsonDecode(jsonEncode(exported.toJson())) as Map<String, dynamic>;
      final group = (invalidPackage['docTypes'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((type) => type['name'] == 'Group');
      group['relationships'] = [_relation('badTarget', 'Missing')];
      expect(
        () => ExtensionBundle.fromJson(invalidPackage),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'invalid package relationship code',
            'INVALID_RELATIONSHIP',
          ),
        ),
      );

      final mirrorPath = '${temp.path}/import.sqlite3';
      final mirror = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: mirrorPath,
      );
      try {
        await mirror.installBundle(roundTripped);
        expect((await mirror.getDocType(_module, 'Group'))!['relationships'], [
          _relation('tags', 'Tag'),
        ]);
        expect(
          (await mirror.exportBundle(_module)).toJson()['docTypes'],
          roundTripped.toJson()['docTypes'],
        );
      } finally {
        await mirror.close();
      }
    },
  );

  test('S010-RC02: relationship IDs are scoped by source DocType', () async {
    await setup([
      _type('Target'),
      _type(
        'Left',
        relationships: [_relation('shared', 'Target', onDelete: 'restrict')],
      ),
      _type(
        'Right',
        relationships: [_relation('shared', 'Target', onDelete: 'cascade')],
      ),
    ]);
    await makeRecord('Left', 'left');
    await makeRecord('Right', 'right');
    await makeRecord('Target', 'target-both');
    await makeRecord('Target', 'target');
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Right',
      relationshipId: 'shared',
      sourceRecordId: 'right',
      targetRecordId: 'target-both',
      scope: _scope,
    );
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Left',
      relationshipId: 'shared',
      sourceRecordId: 'left',
      targetRecordId: 'target-both',
      scope: _scope,
    );
    expect(
      await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Left',
        relationshipId: 'shared',
        sourceRecordId: 'left',
        scope: _scope,
      ),
      hasLength(1),
    );
    expect(
      await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Right',
        relationshipId: 'shared',
        sourceRecordId: 'right',
        scope: _scope,
      ),
      hasLength(1),
    );
    await store.removeRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Left',
      relationshipId: 'shared',
      sourceRecordId: 'left',
      targetRecordId: 'target-both',
      scope: _scope,
    );
    await store.removeRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Right',
      relationshipId: 'shared',
      sourceRecordId: 'right',
      targetRecordId: 'target-both',
      scope: _scope,
    );
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Right',
      relationshipId: 'shared',
      sourceRecordId: 'right',
      targetRecordId: 'target',
      scope: _scope,
    );
    await store.deleteLocalRecord(
      moduleId: _module,
      docTypeName: 'Target',
      recordId: 'target',
      scope: _scope,
    );
    expect(
      (await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Left',
        relationshipId: 'shared',
        sourceRecordId: 'left',
        scope: _scope,
      )),
      isEmpty,
    );
    expect(
      await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Right',
        relationshipId: 'shared',
        sourceRecordId: 'right',
        scope: _scope,
      ),
      isEmpty,
    );
  });

  test(
    'S010-RC04: schema changes ignore links owned by another source DocType',
    () async {
      await setup([
        _type('Target'),
        _type('Left', relationships: [_relation('shared', 'Target')]),
        _type('Right', relationships: [_relation('shared', 'Target')]),
      ]);
      await makeRecord('Left', 'left');
      await makeRecord('Right', 'right');
      await makeRecord('Target', 'target');
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Right',
        relationshipId: 'shared',
        sourceRecordId: 'right',
        targetRecordId: 'target',
        scope: _scope,
      );

      await store.saveDocType(_type('Left')..['schemaVersion'] = 2);
      expect(
        await store.getRelationshipTargets(
          moduleId: _module,
          sourceDocType: 'Right',
          relationshipId: 'shared',
          sourceRecordId: 'right',
          scope: _scope,
        ),
        hasLength(1),
      );
    },
  );

  test('S010-RC03: unlink authorizes both live local endpoints', () async {
    await setup([
      _type('Target'),
      _type('Source', relationships: [_relation('targets', 'Target')]),
    ]);
    await makeRecord('Source', 'source');
    await makeRecord('Target', 'target');
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Source',
      relationshipId: 'targets',
      sourceRecordId: 'source',
      targetRecordId: 'target',
      scope: _scope,
    );
    final database = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      for (final id in ['source', 'target']) {
        await database.update(
          'local_extension_records',
          {'authority_state': 'HOST_ACCEPTED'},
          where: 'record_id = ?',
          whereArgs: [id],
        );
        await expectLater(
          store.removeRelationshipLink(
            moduleId: _module,
            sourceDocType: 'Source',
            relationshipId: 'targets',
            sourceRecordId: 'source',
            targetRecordId: 'target',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'unauthorized endpoint code',
              'INVALID_RELATIONSHIP_TARGET',
            ),
          ),
        );
        await database.update(
          'local_extension_records',
          {'authority_state': 'LOCAL_ONLY'},
          where: 'record_id = ?',
          whereArgs: [id],
        );
      }
    } finally {
      await database.close();
    }
    expect(
      await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Source',
        relationshipId: 'targets',
        sourceRecordId: 'source',
        scope: _scope,
      ),
      hasLength(1),
    );
  });

  test('version sixteen database upgrade creates relationship storage', () async {
    await setup([_type('Item')]);
    await makeRecord('Item', 'item-before-upgrade');
    await store.close();
    final oldDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        onOpen: (database) async {
          await database.execute('DROP TABLE local_relationship_links');
          await database.execute('PRAGMA user_version = 16');
        },
      ),
    );
    await oldDatabase.close();
    store = await open();
    expect(
      await store.getRecord(
        moduleId: _module,
        docTypeName: 'Item',
        recordId: 'item-before-upgrade',
        scope: _scope,
      ),
      isNotNull,
    );
    final upgraded = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      expect(
        await upgraded.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_relationship_links'",
        ),
        hasLength(1),
      );
      expect(
        await upgraded.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_numbering_counters'",
        ),
        hasLength(1),
      );
      expect(
        (await upgraded.rawQuery('PRAGMA user_version')).single['user_version'],
        19,
      );
    } finally {
      await upgraded.close();
    }
  });

  test('version seventeen links migrate with source DocType identity', () async {
    await setup([
      _type('Target'),
      _type('Source', relationships: [_relation('targets', 'Target')]),
    ]);
    await makeRecord('Source', 'migration-source');
    await makeRecord('Target', 'migration-target');
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Source',
      relationshipId: 'targets',
      sourceRecordId: 'migration-source',
      targetRecordId: 'migration-target',
      scope: _scope,
    );
    await store.close();
    final oldDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        onOpen: (database) async {
          await database.execute('DROP INDEX local_relationship_links_target');
          await database.execute(
            'ALTER TABLE local_relationship_links RENAME TO relationship_links_v18_test',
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
              PRIMARY KEY (module_id, relationship_id, source_record_id, target_record_id),
              FOREIGN KEY (source_record_id) REFERENCES local_extension_records(record_id) ON DELETE RESTRICT,
              FOREIGN KEY (target_record_id) REFERENCES local_extension_records(record_id) ON DELETE RESTRICT
            )
          ''');
          await database.execute('''
            INSERT INTO local_relationship_links
            SELECT module_id, relationship_id, source_record_id, target_record_id,
              organization_id, company_id, branch_id, created_at_utc
            FROM relationship_links_v18_test
          ''');
          await database.execute('DROP TABLE relationship_links_v18_test');
          await database.execute('''
            CREATE INDEX local_relationship_links_target
            ON local_relationship_links(module_id, relationship_id, target_record_id)
          ''');
          await database.execute('PRAGMA user_version = 17');
        },
      ),
    );
    await oldDatabase.close();
    store = await open();
    expect(
      (await store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Source',
        relationshipId: 'targets',
        sourceRecordId: 'migration-source',
        scope: _scope,
      )).single.recordId,
      'migration-target',
    );
  });

  test(
    'integrated version 19 creates both feature tables for every lineage',
    () async {
      await setup([_type('Item')]);
      await makeRecord('Item', 'record-preserved-across-lineages');
      Future<void> verifyLineage({
        required int version,
        required bool dropRelationships,
        required bool dropNumbering,
      }) async {
        await store.close();
        final legacy = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          if (dropRelationships) {
            await legacy.execute(
              'DROP TABLE IF EXISTS local_relationship_links',
            );
          }
          if (dropNumbering) {
            await legacy.execute(
              'DROP TABLE IF EXISTS local_numbering_counters',
            );
          }
          await legacy.execute('PRAGMA user_version = $version');
        } finally {
          await legacy.close();
        }
        store = await open();
        expect(
          await store.getRecord(
            moduleId: _module,
            docTypeName: 'Item',
            recordId: 'record-preserved-across-lineages',
            scope: _scope,
          ),
          isNotNull,
        );
        final upgraded = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          for (final table in [
            'local_relationship_links',
            'local_numbering_counters',
          ]) {
            expect(
              await upgraded.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                [table],
              ),
              hasLength(1),
              reason: 'missing $table after upgrading version $version',
            );
          }
          expect(
            (await upgraded.rawQuery(
              'PRAGMA user_version',
            )).single['user_version'],
            19,
          );
        } finally {
          await upgraded.close();
        }
      }

      await verifyLineage(
        version: 17,
        dropRelationships: false,
        dropNumbering: true,
      );
      await verifyLineage(
        version: 17,
        dropRelationships: true,
        dropNumbering: false,
      );
      await verifyLineage(
        version: 18,
        dropRelationships: false,
        dropNumbering: true,
      );
      await verifyLineage(
        version: 19,
        dropRelationships: false,
        dropNumbering: false,
      );
    },
  );

  test(
    'one-to-one and one-to-many enforce bounded endpoint cardinality',
    () async {
      await setup([
        _type('Item'),
        _type(
          'Pair',
          relationships: [
            _relation('unique', 'Item', cardinality: 'oneToOne'),
            _relation('children', 'Item', cardinality: 'oneToMany'),
          ],
        ),
      ]);
      await makeRecord('Pair', 'p1');
      await makeRecord('Pair', 'p2');
      await makeRecord('Item', 'i1');
      await makeRecord('Item', 'i2');
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Pair',
        relationshipId: 'unique',
        sourceRecordId: 'p1',
        targetRecordId: 'i1',
        scope: _scope,
      );
      await expectLater(
        store.addRelationshipLink(
          moduleId: _module,
          sourceDocType: 'Pair',
          relationshipId: 'unique',
          sourceRecordId: 'p1',
          targetRecordId: 'i2',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'one-to-one source limit',
            'RELATIONSHIP_CARDINALITY',
          ),
        ),
      );
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Pair',
        relationshipId: 'children',
        sourceRecordId: 'p1',
        targetRecordId: 'i1',
        scope: _scope,
      );
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Pair',
        relationshipId: 'children',
        sourceRecordId: 'p1',
        targetRecordId: 'i2',
        scope: _scope,
      );
      await expectLater(
        store.addRelationshipLink(
          moduleId: _module,
          sourceDocType: 'Pair',
          relationshipId: 'children',
          sourceRecordId: 'p2',
          targetRecordId: 'i1',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'one-to-many target limit',
            'RELATIONSHIP_CARDINALITY',
          ),
        ),
      );
    },
  );

  test(
    'restrict and configured cascade are atomic on endpoint deletion',
    () async {
      await setup([
        _type('Target'),
        _type(
          'Owner',
          relationships: [
            _relation('restricted', 'Target'),
            _relation('cascading', 'Target', onDelete: 'cascade'),
          ],
        ),
      ]);
      await makeRecord('Owner', 'o1');
      await makeRecord('Target', 't1');
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Owner',
        relationshipId: 'restricted',
        sourceRecordId: 'o1',
        targetRecordId: 't1',
        scope: _scope,
      );
      await expectLater(
        store.deleteLocalRecord(
          moduleId: _module,
          docTypeName: 'Owner',
          recordId: 'o1',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'restrict code',
            'RELATIONSHIP_IN_USE',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Owner',
          recordId: 'o1',
          scope: _scope,
        ),
        isNotNull,
      );
      await store.removeRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Owner',
        relationshipId: 'restricted',
        sourceRecordId: 'o1',
        targetRecordId: 't1',
        scope: _scope,
      );
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Owner',
        relationshipId: 'cascading',
        sourceRecordId: 'o1',
        targetRecordId: 't1',
        scope: _scope,
      );
      await store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Owner',
        recordId: 'o1',
        scope: _scope,
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Target',
          recordId: 't1',
          scope: _scope,
        ),
        isNotNull,
        reason: 'cascade removes links, not related business records',
      );
      await store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Target',
        recordId: 't1',
        scope: _scope,
      );
    },
  );

  test(
    'relationship rollback preserves attachments and successful cascade cleans both',
    () async {
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
      );
      await store.createLocalWorkspace(
        workspaceName: 'Disposable relationships workspace',
        ownerDisplayName: 'Local owner',
        username: 'owner',
        password: 'willow-stone-river-window-2026',
      );
      await setup([
        _type('Target'),
        _type(
          'Owner',
          relationships: [
            _relation('cascading', 'Target', onDelete: 'cascade'),
            _relation('restricted', 'Target', onDelete: 'restrict'),
          ],
        ),
      ]);
      await makeRecord('Owner', 'owner-one');
      final target = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Target',
        scope: _scope,
        recordId: 'target-one',
        values: {'title': 'Attached target'},
      );
      final root = Directory('${temp.path}/attachments');
      final attachments = await LocalRecordAttachmentService.open(
        records: store,
        factory: databaseFactoryFfiNoIsolate,
        root: root,
      );
      try {
        final content = utf8.encode('Relationship deletion attachment bytes');
        final metadata = await attachments.upload(
          record: target,
          scope: _scope,
          filename: 'relation-note.txt',
          contentType: 'text/plain',
          bytes: content,
        );
        for (final relationshipId in const ['cascading', 'restricted']) {
          await store.addRelationshipLink(
            moduleId: _module,
            sourceDocType: 'Owner',
            relationshipId: relationshipId,
            sourceRecordId: 'owner-one',
            targetRecordId: 'target-one',
            scope: _scope,
          );
        }
        await expectLater(
          attachments.deleteLocalRecord(record: target, scope: _scope),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'restrict deletion code',
              'RELATIONSHIP_IN_USE',
            ),
          ),
        );
        await attachments.recoverPendingRecordDeletions();
        expect(
          (await attachments.read(
            record: target,
            scope: _scope,
            id: metadata.id,
          )).bytes,
          orderedEquals(content),
        );
        final relationDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
          path,
          options: OpenDatabaseOptions(version: 18, singleInstance: false),
        );
        try {
          expect(
            await relationDatabase.rawQuery(
              'SELECT relationship_id FROM local_relationship_links WHERE source_record_id = ?',
              ['owner-one'],
            ),
            hasLength(2),
          );
        } finally {
          await relationDatabase.close();
        }
        await store.removeRelationshipLink(
          moduleId: _module,
          sourceDocType: 'Owner',
          relationshipId: 'restricted',
          sourceRecordId: 'owner-one',
          targetRecordId: 'target-one',
          scope: _scope,
        );
        await attachments.deleteLocalRecord(record: target, scope: _scope);
        expect(
          await Directory(
            '${root.path}/files',
          ).list(followLinks: false).toList(),
          isEmpty,
        );
        final relationDatabaseAfterDelete = await databaseFactoryFfiNoIsolate
            .openDatabase(
              path,
              options: OpenDatabaseOptions(version: 18, singleInstance: false),
            );
        try {
          expect(
            await relationDatabaseAfterDelete.rawQuery(
              'SELECT relationship_id FROM local_relationship_links WHERE source_record_id = ?',
              ['owner-one'],
            ),
            isEmpty,
          );
        } finally {
          await relationDatabaseAfterDelete.close();
        }
      } finally {
        await attachments.close();
      }
    },
  );

  test(
    'wrong-type, missing, deleted and cross-scope targets are rejected',
    () async {
      await setup([
        _type('Target'),
        _type('Other'),
        _type('Source', relationships: [_relation('targets', 'Target')]),
      ]);
      await makeRecord('Source', 's1');
      await makeRecord('Target', 't1');
      await makeRecord('Target', 't2');
      await makeRecord('Other', 'x1');
      Future<void> link(String target) => store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Source',
        relationshipId: 'targets',
        sourceRecordId: 's1',
        targetRecordId: target,
        scope: _scope,
      );
      await expectLater(
        link('x1'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'wrong type code',
            'INVALID_RELATIONSHIP_TARGET',
          ),
        ),
      );
      await expectLater(
        link('missing'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'missing target code',
            'INVALID_RELATIONSHIP_TARGET',
          ),
        ),
      );
      await store.deleteLocalRecord(
        moduleId: _module,
        docTypeName: 'Target',
        recordId: 't1',
        scope: _scope,
      );
      await expectLater(
        link('t1'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'deleted target code',
            'INVALID_RELATIONSHIP_TARGET',
          ),
        ),
      );
      final database = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await database.update(
        'local_extension_records',
        {'authority_state': 'HOST_ACCEPTED'},
        where: 'record_id = ?',
        whereArgs: ['t2'],
      );
      await database.close();
      await expectLater(
        link('t2'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'unauthorized state code',
            'INVALID_RELATIONSHIP_TARGET',
          ),
        ),
      );
    },
  );

  test('cross-scope reads cannot reveal relationship targets', () async {
    await setup([
      _type('Target'),
      _type('Source', relationships: [_relation('targets', 'Target')]),
    ]);
    await makeRecord('Source', 's1');
    await makeRecord('Target', 't1');
    await store.addRelationshipLink(
      moduleId: _module,
      sourceDocType: 'Source',
      relationshipId: 'targets',
      sourceRecordId: 's1',
      targetRecordId: 't1',
      scope: _scope,
    );
    const otherScope = RecordScope(
      organizationId: 'org',
      companyId: 'different',
      branchId: 'branch',
    );
    await expectLater(
      store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Source',
        relationshipId: 'targets',
        sourceRecordId: 's1',
        scope: otherScope,
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
  });

  test('concurrent one-to-one writers cannot both commit', () async {
    await setup([
      _type('Item'),
      _type(
        'Pair',
        relationships: [_relation('onlyOne', 'Item', cardinality: 'oneToOne')],
      ),
    ]);
    await makeRecord('Pair', 'p1');
    await makeRecord('Item', 'i1');
    await makeRecord('Item', 'i2');
    final other = await open(singleInstance: false);
    try {
      final outcomes = await Future.wait([
        store
            .addRelationshipLink(
              moduleId: _module,
              sourceDocType: 'Pair',
              relationshipId: 'onlyOne',
              sourceRecordId: 'p1',
              targetRecordId: 'i1',
              scope: _scope,
            )
            .then<Object?>((_) => null, onError: (Object error) => error),
        other
            .addRelationshipLink(
              moduleId: _module,
              sourceDocType: 'Pair',
              relationshipId: 'onlyOne',
              sourceRecordId: 'p1',
              targetRecordId: 'i2',
              scope: _scope,
            )
            .then<Object?>((_) => null, onError: (Object error) => error),
      ]);
      expect(outcomes.where((outcome) => outcome == null), hasLength(1));
      expect(
        outcomes.whereType<ExtensionStoreException>().single.code,
        'RELATIONSHIP_CARDINALITY',
      );
      expect(
        await store.getRelationshipTargets(
          moduleId: _module,
          sourceDocType: 'Pair',
          relationshipId: 'onlyOne',
          sourceRecordId: 'p1',
          scope: _scope,
        ),
        hasLength(1),
      );
    } finally {
      await other.close();
    }
  });

  testWidgets('native relationship selector displays and links local targets', (
    tester,
  ) async {
    late LocalExtensionRecord source;
    await tester.runAsync(() async {
      await setup([
        _type('Tag'),
        _type('Group', relationships: [_relation('tags', 'Tag')]),
      ]);
      await makeRecord('Tag', 'tag-one');
      source = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Group',
        scope: _scope,
        recordId: 'group-one',
        values: {'title': 'Group One'},
      );
      expect(
        await store.listLocalRelationships(
          moduleId: _module,
          sourceDocType: 'Group',
        ),
        hasLength(1),
      );
    });
    await tester.runAsync(() async {
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordDetailsPage(
          store: store,
          moduleId: _module,
          definition: DocTypeDefinition.fromJson(
            _type('Group', relationships: [_relation('tags', 'Tag')]),
          ),
          scope: _scope,
          record: source,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('tags'), findsOneWidget);
    await tester.tap(find.text('Add related record'));
    await tester.pumpAndSettle();
    expect(find.text('tag-one'), findsOneWidget);
    await tester.tap(find.text('tag-one'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(find.text('tag-one'), findsNWidgets(2));
    final targets = await tester.runAsync(
      () => store.getRelationshipTargets(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'group-one',
        scope: _scope,
      ),
    );
    expect(targets!.map((record) => record.recordId), ['tag-one']);
  });

  testWidgets('DocType Builder authors and persists a named relationship', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await setup([_type('Tag'), _type('Group')]);
      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: DocTypeBuilderPage(
          store: store,
          moduleId: _module,
          existing: Map<String, dynamic>.from(_type('Group')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage relationships'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add relationship'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final inputs = find.descendant(
      of: dialog,
      matching: find.byType(TextFormField),
    );
    await tester.enterText(inputs.at(0), 'members');
    await tester.enterText(inputs.at(1), 'Members');
    final selectors = find.descendant(
      of: dialog,
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await tester.tap(selectors.at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tag').last);
    await tester.pumpAndSettle();
    await tester.tap(selectors.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One to many'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save relationship'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save DocType'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save DocType'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(
      () => store.getDocType(_module, 'Group'),
    );
    expect((saved!['relationships'] as List).single, {
      'id': 'members',
      'name': 'Members',
      'targetDocType': 'Tag',
      'cardinality': 'oneToMany',
      'onDelete': 'restrict',
    });
  });

  test(
    'saved links prevent relationship removal or structural changes',
    () async {
      await setup([
        _type('Tag'),
        _type('Group', relationships: [_relation('tags', 'Tag')]),
      ]);
      await makeRecord('Group', 'g1');
      await makeRecord('Tag', 't1');
      await store.addRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'g1',
        targetRecordId: 't1',
        scope: _scope,
      );

      for (final changed in [
        _type('Group')..['schemaVersion'] = 2,
        _type(
          'Group',
          relationships: [_relation('tags', 'Tag', cardinality: 'oneToMany')],
        )..['schemaVersion'] = 2,
      ]) {
        await expectLater(
          store.saveDocType(changed),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'schema in use code',
              'RELATIONSHIP_SCHEMA_IN_USE',
            ),
          ),
        );
      }
      expect(
        (await store.getRelationshipTargets(
          moduleId: _module,
          sourceDocType: 'Group',
          relationshipId: 'tags',
          sourceRecordId: 'g1',
          scope: _scope,
        )).single.recordId,
        't1',
      );

      await store.removeRelationshipLink(
        moduleId: _module,
        sourceDocType: 'Group',
        relationshipId: 'tags',
        sourceRecordId: 'g1',
        targetRecordId: 't1',
        scope: _scope,
      );
      await store.saveDocType(_type('Group')..['schemaVersion'] = 2);
      expect(
        await store.listLocalRelationships(
          moduleId: _module,
          sourceDocType: "Group",
        ),
        isEmpty,
      );
    },
  );

  test(
    'malformed declarations and cross-extension targets fail closed',
    () async {
      await store.createExtension(
        moduleId: _module,
        displayName: 'Relationships',
        description: '',
      );
      await store.saveDocType(_type('Target'));
      await expectLater(
        store.saveDocType(
          _type(
            'Source',
            relationships: [
              _relation('bad-policy', 'Target', onDelete: 'ignore'),
            ],
          ),
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        store.saveDocType(
          _type(
            'Source',
            relationships: [_relation('unknownTarget', 'Outside')],
          ),
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'unknown target code',
            'UNKNOWN_RELATION_TARGET',
          ),
        ),
      );
    },
  );
}
