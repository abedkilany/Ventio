import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/local_data/sqlite_factory.dart';
import 'package:ventio_native_client/main.dart' as app;
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _moduleId = 'com.example.standalone_records';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);
const _ownerPassword = 'maple-river-window-stone-2026';

class _NoNetworkHttpOverrides extends HttpOverrides {
  var clientCreations = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clientCreations++;
    throw StateError('Network access is disabled for this test.');
  }
}

Map<String, dynamic> _textField({
  String name = 'name',
  bool required = true,
  String? defaultValue,
}) => {
  'name': name,
  'type': 'text',
  'required': required,
  'maxLength': 120,
  'label': name,
  'labelKey': 'standalone.asset.${name.toLowerCase()}',
  'defaultValue': ?defaultValue,
};

Map<String, dynamic> _docType({
  int schemaVersion = 1,
  List<Map<String, dynamic>>? fields,
}) {
  final selectedFields = fields ?? [_textField()];
  final names = selectedFields.map((field) => field['name'] as String);
  return {
    'name': 'Asset',
    'moduleId': _moduleId,
    'schemaVersion': schemaVersion,
    'kind': 'operational',
    'fields': selectedFields,
    'permissions': {
      'read': 'extension.com_example_standalone_records.asset.read',
      'create': 'extension.com_example_standalone_records.asset.create',
      'update': 'extension.com_example_standalone_records.asset.update',
    },
    'operations': ['read', 'create', 'update'],
    'ui': {
      'listColumns': names.take(2).toList(),
      'formFields': names.toList(),
      'detailFields': names.toList(),
    },
    'label': 'Asset',
    'labelKey': 'standalone.asset.name',
  };
}

void main() {
  late Directory directory;
  LocalExtensionStore? store;
  LocalCommandQueue? queue;

  setUpAll(() {
    databaseFactoryForCurrentPlatform();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage000_');
  });

  tearDown(() async {
    await store?.close();
    await queue?.close();
    await directory.delete(recursive: true);
  });

  String extensionsPath() =>
      '${directory.path}${Platform.pathSeparator}extensions.sqlite3';

  String queuePath() =>
      '${directory.path}${Platform.pathSeparator}host-commands.sqlite3';

  Future<LocalExtensionStore> openStore({bool enforceIdentity = true}) =>
      LocalExtensionStore.open(
        factory: databaseFactoryForCurrentPlatform(),
        path: extensionsPath(),
        enforceLocalIdentity: enforceIdentity,
      );

  Future<void> createLocalApplication(LocalExtensionStore target) async {
    await target.createExtension(
      moduleId: _moduleId,
      displayName: 'Standalone Assets',
      description: 'A disposable Stage 000 test extension.',
    );
    await target.saveDocType(_docType());
    await target.activate(_moduleId);
  }

  test(
    'store factory preserves the selected backend and identity gate',
    () async {
      store = await LocalExtensionStoreFactory.open(
        factory: databaseFactoryForCurrentPlatform(),
        path: extensionsPath(),
        enforceLocalIdentity: true,
      );
      await expectLater(
        store!.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
    },
  );

  test(
    'standalone in-memory queue permits a second local SQLite file',
    () async {
      queue = await openStandaloneCommandQueue();
      expect(await Directory(directory.path).list().toList(), isEmpty);
      final secondDatabase = await databaseFactoryForCurrentPlatform()
          .openDatabase(
            '${directory.path}${Platform.pathSeparator}second.sqlite3',
          );
      await secondDatabase.close();
    },
  );

  test(
    'local application service enforces owner authorization and records survive restart',
    () async {
      store = await openStore();
      final applications = LocalApplicationService(store!);

      await expectLater(
        applications.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      await expectLater(
        store!.listUnqueuedRecords(scope: _scope),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      await expectLater(
        applications.createExtension(
          moduleId: 'com.example.unauthorized',
          displayName: 'Unauthorized extension',
          description: 'Must be rejected before local sign-in.',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );

      final owner = await store!.createLocalWorkspace(
        workspaceName: 'Local workspace',
        ownerDisplayName: 'Local owner',
        username: 'owner',
        password: _ownerPassword,
      );
      expect(owner.permissions, contains('*'));
      expect(await store!.getLocalWorkspaceInfo(), isNotNull);

      await createLocalApplication(store!);
      final saved = await store!.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Desk lamp'},
        recordId: 'local-asset-1',
      );
      expect(saved.authorityState, 'LOCAL_ONLY');
      expect(saved.pendingCommandId, isNull);

      await store!.close();
      store = await openStore();
      await expectLater(
        store!.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'local-asset-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        await store!.authenticateLocalOwner(
          username: 'owner',
          password: 'incorrect-password-is-long-enough',
        ),
        isNull,
      );
      expect(
        await store!.authenticateLocalOwner(
          username: 'owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );
      expect(
        (await store!.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'local-asset-1',
          scope: _scope,
        ))?.values,
        {'name': 'Desk lamp'},
      );
    },
  );

  test('owner session revocation stays bound to its store handle', () async {
    store = await openStore();
    final session = await store!.createLocalWorkspace(
      workspaceName: 'Session workspace',
      ownerDisplayName: 'Session owner',
      username: 'owner',
      password: _ownerPassword,
    );
    expect(store!.authenticatedLocalSession, same(session));

    store!.signOutLocalOwner();
    expect(store!.authenticatedLocalSession, isNull);
    expect(
      () => store!.requireAuthenticatedLocalOwner(),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_AUTH_REQUIRED',
        ),
      ),
    );
  });

  testWidgets('cold app creates a local owner without Host or network', (
    tester,
  ) async {
    final noNetwork = _NoNetworkHttpOverrides();
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = noNetwork;
    addTearDown(() => HttpOverrides.global = previousOverrides);

    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      queue = await openStandaloneCommandQueue();
      store = await openStore();

      Future<void> waitFor(bool Function() ready, String description) async {
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(ready(), isTrue, reason: description);
      }

      try {
        await tester.pumpWidget(
          app.VentioClientApp(
            queue: queue!,
            extensionStore: store!,
            standaloneMode: true,
          ),
        );

        final setupTitle = find.text('Create your local workspace');

        await waitFor(
          () => setupTitle.evaluate().length == 1,
          'Local workspace setup must load',
        );

        expect(setupTitle, findsOneWidget);
        expect(find.text('Configure Host connection'), findsNothing);
        expect(find.byType(TextFormField), findsNWidgets(5));
        expect(noNetwork.clientCreations, 0);
        expect(store!.authenticatedLocalSession, isNull);

        final fields = find.byType(TextFormField);

        await tester.enterText(fields.at(0), 'UI-created workspace');
        await tester.enterText(fields.at(1), 'Local owner');
        await tester.enterText(fields.at(2), 'owner');
        await tester.enterText(fields.at(3), _ownerPassword);
        await tester.enterText(fields.at(4), _ownerPassword);

        final createButton = find.ancestor(
          of: find.text('Create workspace'),
          matching: find.byType(FilledButton),
        );

        expect(tester.widget<FilledButton>(createButton).onPressed, isNotNull);

        await tester.ensureVisible(createButton);
        await tester.pumpAndSettle();
        await tester.tap(createButton.hitTestable());
        await tester.pump();

        final recoveryDialog = find.text('Save your owner recovery code');

        await waitFor(
          () => recoveryDialog.evaluate().length == 1,
          'Owner recovery dialog must appear',
        );

        expect(recoveryDialog, findsOneWidget);
        expect(noNetwork.clientCreations, 0);

        await tester.pumpAndSettle();

        final acknowledge = find.text('I saved it');
        expect(acknowledge, findsOneWidget);

        await tester.tap(acknowledge.hitTestable());

        await waitFor(
          () =>
              setupTitle.evaluate().isEmpty &&
              recoveryDialog.evaluate().isEmpty,
          'Workspace setup must complete after recovery acknowledgement',
        );

        await tester.pumpAndSettle();

        expect(setupTitle, findsNothing);
        expect(recoveryDialog, findsNothing);
        expect(find.text('Configure Host connection'), findsNothing);

        final workspace = await store!.getLocalWorkspaceInfo();

        expect(workspace?.workspaceName, 'UI-created workspace');
        expect(workspace?.ownerUsername, 'owner');
        expect(store!.authenticatedLocalSession, isNotNull);
        expect(noNetwork.clientCreations, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  test(
    'v14 migration preserves Host-pending data and never opens its queue',
    () async {
      store = await openStore(enforceIdentity: false);
      await createLocalApplication(store!);
      await store!.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Pending Host draft'},
        recordId: 'pending-host-record',
      );
      const hostProfile = HostConnectionProfile(
        endpoint: 'https://host.example.test',
        tenantId: 'historical-tenant',
        companyId: 'historical-company',
        branchId: 'historical-branch',
        actorId: 'historical-owner',
        deviceId: 'historical-device',
      );
      await store!.saveHostProfile(hostProfile);
      await store!.markRecordPending(
        recordId: 'pending-host-record',
        scope: _scope,
        commandId: 'pending-host-command',
        operation: 'create',
      );
      await store!.close();

      queue = await LocalCommandQueue.open(
        factory: databaseFactoryFfi,
        path: queuePath(),
      );
      final fixture =
          jsonDecode(
                await File(
                  '../../spec/v1.2/examples/create_maintenance_command.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      await queue!.enqueue(CommandEnvelope.fromJson(fixture));
      final before = await _queueSnapshot(queue!);
      await queue!.close();
      queue = null;

      // Turn the disposable v15-created fixture into the same pre-identity v14
      // layout. The table data itself remains untouched.
      final legacyFixture = await databaseFactoryFfi.openDatabase(
        extensionsPath(),
        options: OpenDatabaseOptions(
          version: 15,
          onOpen: (database) async {
            await database.execute('DROP TABLE local_extension_customizations');
            await database.execute(
              'DROP TABLE local_extension_update_recovery_points',
            );
            await database.execute('DROP TABLE local_extension_versions');
            await database.execute('DROP TABLE local_schema_migration_history');
            await database.execute('DROP TABLE local_numbering_counters');
            await database.execute('DROP TABLE local_relationship_links');
            await database.execute(
              'ALTER TABLE local_extension_doctypes DROP COLUMN custom_fields_json',
            );
            await database.execute(
              'ALTER TABLE local_extensions DROP COLUMN installation_state',
            );
            await database.execute('DROP TABLE local_users');
            await database.execute('DROP TABLE local_workspace');
            await database.execute('PRAGMA user_version = 14');
          },
        ),
      );
      await legacyFixture.close();

      // A deliberately conflicting object forces migration to fail after it
      // has attempted the first new table. SQLite must roll back that table
      // and keep the original v14 user_version and business data.
      final failingFixture = await databaseFactoryFfi.openDatabase(
        extensionsPath(),
        options: OpenDatabaseOptions(
          version: 14,
          onOpen: (database) async {
            await database.execute(
              'CREATE TABLE local_users (injected_collision INTEGER)',
            );
          },
        ),
      );
      await failingFixture.close();
      await expectLater(openStore(), throwsA(isA<DatabaseException>()));

      final recoveryProbe = await databaseFactoryFfi.openDatabase(
        extensionsPath(),
        options: OpenDatabaseOptions(version: 14, onOpen: (database) async {}),
      );
      expect(
        (await recoveryProbe.rawQuery(
          'PRAGMA user_version',
        )).single['user_version'],
        14,
      );
      expect(
        await recoveryProbe.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='local_workspace'",
        ),
        isEmpty,
      );
      await recoveryProbe.execute('DROP TABLE local_users');
      await recoveryProbe.close();

      store = await openStore();
      expect(await store!.getLocalWorkspaceInfo(), isNull);
      await store!.createLocalWorkspace(
        workspaceName: 'Migrated workspace',
        ownerDisplayName: 'Owner',
        username: 'owner',
        password: _ownerPassword,
      );
      expect((await store!.listExtensions()).single.moduleId, _moduleId);
      expect((await store!.listDocTypes(_moduleId)).single['name'], 'Asset');
      expect(
        await store!.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'pending-host-record',
          scope: _scope,
        ),
        isNull,
        reason: 'Host-pending work must not appear as finalized local data.',
      );
      expect((await store!.getHostProfile())?.endpoint, hostProfile.endpoint);
      expect((await store!.getHostProfile())?.deviceId, hostProfile.deviceId);
      await store!.close();

      // Open the same disposable fixture without the local read filter only for
      // verification; the historical pending marker and payload must remain.
      store = await openStore(enforceIdentity: false);
      final pending = await store!.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'pending-host-record',
        scope: _scope,
      );
      expect(pending?.authorityState, 'PENDING');
      expect(pending?.pendingCommandId, 'pending-host-command');
      expect(pending?.values, {'name': 'Pending Host draft'});
      expect((await store!.getHostProfile())?.endpoint, hostProfile.endpoint);
      expect((await store!.getHostProfile())?.deviceId, hostProfile.deviceId);

      final isolatedQueue = await openStandaloneCommandQueue();
      expect(await isolatedQueue.list(limit: 1000), isEmpty);
      await isolatedQueue.close();
      queue = await LocalCommandQueue.open(
        factory: databaseFactoryFfi,
        path: queuePath(),
      );
      expect(await _queueSnapshot(queue!), before);
    },
  );

  test(
    'SQLite transaction rolls back record and schema changes on failure',
    () async {
      store = await openStore();
      await store!.createLocalWorkspace(
        workspaceName: 'Rollback workspace',
        ownerDisplayName: 'Owner',
        username: 'owner',
        password: _ownerPassword,
      );
      await createLocalApplication(store!);
      await store!.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Preserve me'},
        recordId: 'rollback-record',
      );
      final oldExtensionVersion = (await store!.getExtension(
        _moduleId,
      ))!.version;

      await store!.close();
      final fixtureDb = await databaseFactoryFfi.openDatabase(
        extensionsPath(),
        options: OpenDatabaseOptions(
          singleInstance: false,
          onOpen: (database) async {
            await database.execute('''
            CREATE TRIGGER force_doctype_update_failure
            BEFORE UPDATE ON local_extension_doctypes
            BEGIN SELECT RAISE(ABORT, 'stage000 rollback fixture'); END
          ''');
          },
        ),
      );
      await fixtureDb.close();
      store = await openStore();
      await store!.authenticateLocalOwner(
        username: 'owner',
        password: _ownerPassword,
      );

      await expectLater(
        store!.saveDocType(
          _docType(
            schemaVersion: 2,
            fields: [
              _textField(),
              _textField(
                name: 'category',
                required: false,
                defaultValue: 'general',
              ),
            ],
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        (await store!.getDocType(_moduleId, 'Asset'))!['schemaVersion'],
        1,
      );
      await store!.close();

      final triggerDb = await databaseFactoryFfi.openDatabase(
        extensionsPath(),
        options: OpenDatabaseOptions(
          singleInstance: false,
          onOpen: (database) async {
            await database.execute('DROP TRIGGER force_doctype_update_failure');
          },
        ),
      );
      await triggerDb.close();

      store = await openStore();
      await store!.authenticateLocalOwner(
        username: 'owner',
        password: _ownerPassword,
      );
      expect(
        (await store!.getDocType(_moduleId, 'Asset'))!['schemaVersion'],
        1,
      );
      expect(
        (await store!.getExtension(_moduleId))!.version,
        oldExtensionVersion,
      );
      final restored = await store!.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'rollback-record',
        scope: _scope,
      );
      expect(restored?.revision, 1);
      expect(restored?.values, {'name': 'Preserve me'});
    },
  );
}

Future<String> _queueSnapshot(LocalCommandQueue queue) async {
  final entries = await queue.list(limit: 1000);
  return canonicalJson([
    for (final entry in entries)
      {
        'commandId': entry.envelope.commandId,
        'original': entry.envelope.original,
        'status': entry.hostStatus.databaseValue,
        'attemptCount': entry.attemptCount,
      },
  ]);
}
