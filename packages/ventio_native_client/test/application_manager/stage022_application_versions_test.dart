import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:crypto/crypto.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage022';

Map<String, dynamic> _docType({String name = 'Asset'}) => {
  'name': name,
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': name,
  'labelKey': 'extension.com_example_stage022.${name.toLowerCase()}.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_stage022.asset.read',
    'create': 'extension.com_example_stage022.asset.create',
    'update': 'extension.com_example_stage022.asset.update',
    'delete': 'extension.com_example_stage022.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage022.asset.field.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
  },
};

Object? _reverseMapKeys(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.fromEntries(
      value.entries.toList().reversed.map(
        (entry) => MapEntry(entry.key as String, _reverseMapKeys(entry.value)),
      ),
    );
  }
  if (value is List) return value.map(_reverseMapKeys).toList();
  return value;
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  late String databasePath;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: databasePath,
    );
  }

  Future<void> createDraft({String version = '1.0.0'}) async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Asset Register',
      description: 'Local asset metadata.',
      version: version,
    );
    await store.saveDocType(_docType());
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage022_');
    databasePath =
        '${directory.path}${Platform.pathSeparator}extensions.sqlite3';
    await openStore();
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'versions sort numerically and invalid semantic versions fail closed',
    () async {
      expect(compareSemver('1.0.2', '1.0.10'), lessThan(0));
      expect(compareSemver('2.0.0', '1.99.99'), greaterThan(0));
      await expectLater(
        store.createExtension(
          moduleId: _moduleId,
          displayName: 'Invalid version',
          description: '',
          version: '1.0',
        ),
        throwsA(isA<ContractError>()),
      );
      expect(await store.getExtension(_moduleId), isNull);
    },
  );

  test(
    'canonical release digest is stable and release rows are immutable',
    () async {
      await createDraft();
      final first = await store.releaseExtensionVersion(_moduleId);
      final repeated = await store.releaseExtensionVersion(_moduleId);
      expect(first.releaseId, '$_moduleId@1.0.0');
      expect(repeated.contentSha256, first.contentSha256);
      expect(repeated.snapshotJson, first.snapshotJson);
      expect(
        sha256
            .convert(
              utf8.encode(canonicalJson(_reverseMapKeys(first.snapshotJson))),
            )
            .toString(),
        first.contentSha256,
      );
      expect(await store.listExtensionVersions(_moduleId), hasLength(1));

      await store.close();
      var database = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: 22),
      );
      await expectLater(
        database.update(
          'local_extension_versions',
          {'snapshot_json': '{}'},
          where: 'module_id = ? AND version = ?',
          whereArgs: [_moduleId, '1.0.0'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      await database.execute('DROP TRIGGER local_extension_versions_immutable');
      await database.update(
        'local_extension_versions',
        {'snapshot_json': '{}'},
        where: 'module_id = ? AND version = ?',
        whereArgs: [_moduleId, '1.0.0'],
      );
      await database.close();

      await openStore();
      await expectLater(
        store.getExtensionVersion(_moduleId, '1.0.0'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'RELEASE_INTEGRITY_FAILURE',
          ),
        ),
      );
    },
  );

  test(
    'draft edits preserve released identity and higher versions append',
    () async {
      await createDraft();
      final original = await store.releaseExtensionVersion(_moduleId);

      await store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Changed draft',
        description: 'Edited after release.',
        version: '1.0.0',
        dependencies: const {},
      );
      await expectLater(
        store.releaseExtensionVersion(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'RELEASE_VERSION_IMMUTABLE',
          ),
        ),
      );
      final stillReleased = await store.getExtensionVersion(_moduleId, '1.0.0');
      expect(stillReleased?.contentSha256, original.contentSha256);
      expect(
        stillReleased?.snapshotJson['manifest']['displayName'],
        'Asset Register',
      );

      for (final version in ['1.0.2', '1.0.10']) {
        await store.updateExtensionDetails(
          moduleId: _moduleId,
          displayName: 'Draft $version',
          description: 'Prepared $version.',
          version: version,
          dependencies: const {},
        );
        await store.releaseExtensionVersion(_moduleId);
      }
      final history = await store.listExtensionVersions(_moduleId);
      expect(history.map((release) => release.version), [
        '1.0.0',
        '1.0.2',
        '1.0.10',
      ]);
      await expectLater(
        store.updateExtensionDetails(
          moduleId: _moduleId,
          displayName: 'Downgrade',
          description: '',
          version: '1.0.2',
          dependencies: const {},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'release history and immutable snapshot survive database reopen',
    () async {
      await createDraft();
      final released = await store.releaseExtensionVersion(_moduleId);
      await store.close();
      await openStore();
      final restored = await store.getExtensionVersion(_moduleId, '1.0.0');
      expect(restored?.releaseId, released.releaseId);
      expect(restored?.contentSha256, released.contentSha256);
      expect(await store.listExtensionVersions(_moduleId), hasLength(1));
    },
  );

  test(
    'schema v21 upgrades by adding empty version history without data loss',
    () async {
      await store.close();
      databasePath =
          '${directory.path}${Platform.pathSeparator}historical-v21.sqlite3';
      final historical = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 21,
          onCreate: (database, _) async {
            await database.execute('''
            CREATE TABLE local_extensions (
              module_id TEXT PRIMARY KEY NOT NULL
            )
          ''');
            await database.insert('local_extensions', {
              'module_id': 'com.example.historical',
            });
          },
        ),
      );
      await historical.close();

      await openStore();
      expect(
        await store.listExtensionVersions('com.example.historical'),
        isEmpty,
      );
      await store.close();
      final migrated = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: 22),
      );
      final rows = await migrated.query('local_extensions');
      expect(rows.single['module_id'], 'com.example.historical');
      expect(await migrated.rawQuery('PRAGMA user_version'), [
        {'user_version': 22},
      ]);
      await migrated.close();
      await openStore();
    },
  );
}
