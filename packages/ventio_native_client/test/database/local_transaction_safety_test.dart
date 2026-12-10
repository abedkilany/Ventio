import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.ventio.inventory_operations';
const _scope = RecordScope(
  organizationId: 'transaction-organization',
  companyId: 'transaction-company',
  branchId: 'transaction-branch',
);
const _writerOwner = 's003-writer-owner';
const _writerPassword = 'S003-Writer-Owner-Password-2026!';

@pragma('vm:entry-point')
Future<void> _independentStoreWriter(List<Object?> args) async {
  final path = args[0]! as String;
  final readyPort = args[1]! as SendPort;
  final username = args[2]! as String;
  final password = args[3]! as String;
  sqfliteFfiInit();
  final requests = ReceivePort();
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    singleInstance: false,
    enforceLocalIdentity: true,
  );
  await store.authenticateLocalOwner(username: username, password: password);
  readyPort.send(requests.sendPort);
  await for (final request in requests) {
    final message = request as Map;
    final reply = message['replyTo']! as SendPort;
    final operation = message['operation']! as String;
    if (operation == 'close') {
      await store.close();
      reply.send({'ok': true});
      requests.close();
      break;
    }
    try {
      if (operation == 'report') {
        await store.saveReportDefinition(
          moduleId: _moduleId,
          metadata: Map<String, dynamic>.from(message['metadata'] as Map),
        );
        reply.send({'ok': true});
      } else if (operation == 'print') {
        await store.savePrintFormatDefinition(
          moduleId: _moduleId,
          metadata: Map<String, dynamic>.from(message['metadata'] as Map),
        );
        reply.send({'ok': true});
      } else if (operation == 'update') {
        final record = await store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Product',
          recordId: 'concurrent_product',
          scope: _scope,
          expectedRevision: 1,
          values: {'quantity': message['quantity'] as double},
        );
        reply.send({
          'ok': true,
          'revision': record.revision,
          'quantity': record.values['quantity'],
        });
      } else {
        throw StateError('Unknown writer operation: $operation');
      }
    } catch (error) {
      reply.send({
        'ok': false,
        'error': error.toString(),
        'code': error is ExtensionStoreException ? error.code : null,
      });
    }
  }
}

class _IndependentWriter {
  _IndependentWriter(this._commands, this._isolate);

  final SendPort _commands;
  final Isolate _isolate;
  bool _closed = false;

  static Future<_IndependentWriter> start(
    String path, {
    required String username,
    required String password,
  }) async {
    final ready = ReceivePort();
    final isolate = await Isolate.spawn(_independentStoreWriter, [
      path,
      ready.sendPort,
      username,
      password,
    ]);
    final commands = await ready.first.timeout(const Duration(seconds: 15));
    ready.close();
    return _IndependentWriter(commands! as SendPort, isolate);
  }

  Future<Map<String, Object?>> invoke(
    String operation, {
    Map<String, dynamic>? metadata,
    double? quantity,
  }) async {
    final response = ReceivePort();
    _commands.send({
      'operation': operation,
      'replyTo': response.sendPort,
      'metadata': ?metadata,
      'quantity': ?quantity,
    });
    final result = await response.first.timeout(const Duration(seconds: 20));
    response.close();
    return Map<String, Object?>.from(result as Map);
  }

  Future<void> close() async {
    if (_closed) return;
    final response = ReceivePort();
    _commands.send({'operation': 'close', 'replyTo': response.sendPort});
    await response.first.timeout(const Duration(seconds: 15));
    response.close();
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
  }
}

void main() {
  late Directory directory;
  final stores = <LocalExtensionStore>[];
  final writers = <_IndependentWriter>[];

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_s003_');
    stores.clear();
    writers.clear();
  });

  tearDown(() async {
    for (final writer in writers.reversed) {
      await writer.close();
    }
    for (final store in stores.reversed) {
      await store.close();
    }
    await directory.delete(recursive: true);
  });

  String dbPath(String name) =>
      '${directory.path}${Platform.pathSeparator}$name.sqlite3';

  Future<LocalExtensionStore> openStore(
    String name, {
    bool singleInstance = true,
  }) async {
    final store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: dbPath(name),
      singleInstance: singleInstance,
      enforceLocalIdentity: false,
    );
    stores.add(store);
    return store;
  }

  Future<ExtensionBundle> inventoryBundle() async {
    final json =
        jsonDecode(
              await File(
                '../../examples/ventio_inventory_operations/extension.json',
              ).readAsString(),
            )
            as Map<String, dynamic>;
    return ExtensionBundle.fromJson(json);
  }

  Future<void> installFailureTrigger(
    String path, {
    required String triggerName,
    required String table,
    String? condition,
  }) async {
    final database = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await database.execute('''
        CREATE TRIGGER $triggerName AFTER INSERT ON $table
        ${condition == null ? '' : 'WHEN $condition'}
        BEGIN SELECT RAISE(ABORT, 's003 injected failure'); END
      ''');
    } finally {
      await database.close();
    }
  }

  Future<String> integrityCheck(Database database) async =>
      (await database.rawQuery('PRAGMA integrity_check')).single.values.single
          as String;

  test(
    'local connection applies durable SQLite configuration and foreign keys',
    () async {
      final store = await openStore('pragmas');
      // Opening with the default single-instance option returns the store's live
      // connection, so these connection-local PRAGMAs are read from the actual
      // configured handle rather than from an unrelated probe connection.
      final database = await databaseFactoryFfi.openDatabase(dbPath('pragmas'));
      expect(
        (await database.rawQuery('PRAGMA user_version')).single.values.single,
        28,
      );
      expect(
        (await database.rawQuery('PRAGMA foreign_keys')).single.values.single,
        1,
      );
      expect(
        (await database.rawQuery('PRAGMA journal_mode')).single.values.single,
        'wal',
      );
      expect(
        (await database.rawQuery('PRAGMA synchronous')).single.values.single,
        2,
      );
      expect(
        (await database.rawQuery('PRAGMA busy_timeout')).single.values.single,
        5000,
      );
      await expectLater(
        database.insert('local_extension_doctypes', {
          'module_id': 'com.example.missing_parent',
          'doctype_name': 'Orphan',
          'schema_version': 1,
          'metadata_json': '{}',
        }),
        throwsA(isA<DatabaseException>()),
      );
      expect(await integrityCheck(database), 'ok');
      expect(await store.listExtensions(), isEmpty);
    },
  );

  test(
    'workspace and owner writes roll back after each constituent insert',
    () async {
      for (final failurePoint in ['workspace', 'owner']) {
        final path = dbPath('workspace_$failurePoint');
        final initial = await LocalExtensionStore.open(
          factory: databaseFactoryFfi,
          path: path,
          enforceLocalIdentity: false,
        );
        stores.add(initial);
        final table = failurePoint == 'workspace'
            ? 'local_workspace'
            : 'local_users';
        await installFailureTrigger(
          path,
          triggerName: 'fail_after_$failurePoint',
          table: table,
        );
        await expectLater(
          initial.createLocalWorkspace(
            workspaceName: 'Disposable workspace',
            ownerDisplayName: 'Local owner',
            username: 'local.owner',
            password: 's003 disposable password 2026',
          ),
          throwsA(isA<DatabaseException>()),
        );
        await initial.close();

        final reopened = await LocalExtensionStore.open(
          factory: databaseFactoryFfi,
          path: path,
          enforceLocalIdentity: false,
        );
        stores.add(reopened);
        expect(await reopened.getLocalWorkspaceInfo(), isNull);
        final database = await databaseFactoryFfi.openDatabase(path);
        expect(await integrityCheck(database), 'ok');
        await reopened.close();
      }
    },
  );

  test(
    'package install rolls back after extension and each DocType write',
    () async {
      for (final failurePoint in ['extension', 'Product', 'Movement']) {
        final path = dbPath('bundle_$failurePoint');
        final target = await LocalExtensionStore.open(
          factory: databaseFactoryFfi,
          path: path,
          enforceLocalIdentity: false,
        );
        stores.add(target);
        if (failurePoint == 'extension') {
          await installFailureTrigger(
            path,
            triggerName: 'fail_after_extension',
            table: 'local_extensions',
          );
        } else {
          await installFailureTrigger(
            path,
            triggerName: 'fail_after_$failurePoint',
            table: 'local_extension_doctypes',
            condition: "NEW.doctype_name = '$failurePoint'",
          );
        }
        await expectLater(
          target.installBundle(await inventoryBundle()),
          throwsA(isA<DatabaseException>()),
        );
        await target.close();

        final reopened = await LocalExtensionStore.open(
          factory: databaseFactoryFfi,
          path: path,
          enforceLocalIdentity: false,
        );
        stores.add(reopened);
        expect(await reopened.getExtension(_moduleId), isNull);
        expect(await reopened.listDocTypes(_moduleId), isEmpty);
        final database = await databaseFactoryFfi.openDatabase(path);
        expect(await integrityCheck(database), 'ok');
        await reopened.close();
      }
    },
  );

  test(
    'bound SQL values remain literal and invalid metadata leaves rows intact',
    () async {
      final store = await openStore('bound_values');
      const literal = "note'); DROP TABLE local_extensions; --";
      await store.createExtension(
        moduleId: 'com.example.sql_literal',
        displayName: 'SQL literal check',
        description: literal,
      );
      expect(
        (await store.getExtension('com.example.sql_literal'))!.description,
        literal,
      );
      await expectLater(
        store.saveDocType({
          'name': 'Invalid Type',
          'moduleId': 'com.example.sql_literal',
          'schemaVersion': 1,
          'kind': 'operational',
          'fields': <Object>[],
          'operations': <String>['read'],
          'permissions': <String, String>{'read': 'invalid.permission'},
          'label': 'Invalid Type',
          'labelKey': 'extension.com_example_sql_literal.invalid',
        }),
        throwsA(anything),
      );
      expect(await store.listDocTypes('com.example.sql_literal'), isEmpty);
      expect(await store.countRecords('com.example.sql_literal'), 0);
    },
  );

  test(
    'independent writers preserve definitions and reject stale record revisions',
    () async {
      final path = dbPath('concurrent');
      final first = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      stores.add(first);
      await first.createLocalWorkspace(
        workspaceName: 'S003 independent writer workspace',
        ownerDisplayName: 'S003 independent writer owner',
        username: _writerOwner,
        password: _writerPassword,
      );
      await first.authenticateLocalOwner(
        username: _writerOwner,
        password: _writerPassword,
      );
      final bundle = await inventoryBundle();
      await first.installBundle(bundle);
      await first.activate(_moduleId);
      await first.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Product',
        scope: _scope,
        recordId: 'concurrent_product',
        values: const {'quantity': 4.0},
      );
      await first.close();

      Map<String, dynamic> definitionWithId(
        Map<String, dynamic> source,
        String id,
        String label,
        String definitionKind,
      ) => {
        ...source,
        'id': id,
        'label': label,
        'labelKey':
            'extension.com_ventio_inventory_operations.$definitionKind.$id',
      };

      final writerOne = await _IndependentWriter.start(
        path,
        username: _writerOwner,
        password: _writerPassword,
      );
      writers.add(writerOne);
      final writerTwo = await _IndependentWriter.start(
        path,
        username: _writerOwner,
        password: _writerPassword,
      );
      writers.add(writerTwo);
      final reportResults = await Future.wait([
        writerOne.invoke(
          'report',
          metadata: definitionWithId(
            bundle.reportJson.single,
            'parallel_report_one',
            'Parallel report one',
            'report',
          ),
        ),
        writerTwo.invoke(
          'report',
          metadata: definitionWithId(
            bundle.reportJson.single,
            'parallel_report_two',
            'Parallel report two',
            'report',
          ),
        ),
      ]);
      expect(reportResults.every((result) => result['ok'] == true), isTrue);
      final printResults = await Future.wait([
        writerOne.invoke(
          'print',
          metadata: definitionWithId(
            bundle.printFormatJson.single,
            'parallel_print_one',
            'Parallel print one',
            'print',
          ),
        ),
        writerTwo.invoke(
          'print',
          metadata: definitionWithId(
            bundle.printFormatJson.single,
            'parallel_print_two',
            'Parallel print two',
            'print',
          ),
        ),
      ]);
      expect(
        printResults.every((result) => result['ok'] == true),
        isTrue,
        reason: 'Independent print writers failed: $printResults',
      );
      final updateResults = await Future.wait([
        writerOne.invoke('update', quantity: 6.0),
        writerTwo.invoke('update', quantity: 9.0),
      ]);
      expect(
        updateResults.where((result) => result['ok'] == true),
        hasLength(1),
      );
      expect(
        updateResults.where((result) => result['code'] == 'REVISION_CONFLICT'),
        hasLength(1),
      );
      await writerOne.close();
      await writerTwo.close();

      final reopened = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      stores.add(reopened);
      await reopened.authenticateLocalOwner(
        username: _writerOwner,
        password: _writerPassword,
      );
      final extension = (await reopened.getExtension(_moduleId))!;
      expect(
        extension.reportDefinitions.map((item) => item['id']),
        containsAll([
          'movement_totals',
          'parallel_report_one',
          'parallel_report_two',
        ]),
      );
      expect(
        extension.printFormatDefinitions.map((item) => item['id']),
        containsAll([
          'inventory_movement',
          'parallel_print_one',
          'parallel_print_two',
        ]),
      );
      final record = (await reopened.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Product',
        recordId: 'concurrent_product',
        scope: _scope,
      ))!;
      expect(record.revision, 2);
      expect([6.0, 9.0], contains(record.values['quantity']));
      final database = await databaseFactoryFfi.openDatabase(
        dbPath('concurrent'),
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        expect(await integrityCheck(database), 'ok');
      } finally {
        await database.close();
      }
    },
  );

  test(
    'same-path store handles share the write queue and close idempotently',
    () async {
      final path = dbPath('same_process_writers');
      final first = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        singleInstance: false,
        enforceLocalIdentity: false,
      );
      stores.add(first);
      final second = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
        singleInstance: false,
        enforceLocalIdentity: false,
      );
      stores.add(second);

      await Future.wait([
        first.createExtension(
          moduleId: 'com.example.same_process_one',
          displayName: 'Same process one',
          description: 'First same-path writer.',
        ),
        second.createExtension(
          moduleId: 'com.example.same_process_two',
          displayName: 'Same process two',
          description: 'Second same-path writer.',
        ),
      ]);

      final ids = (await first.listExtensions()).map(
        (extension) => extension.moduleId,
      );
      expect(
        ids,
        containsAll([
          'com.example.same_process_one',
          'com.example.same_process_two',
        ]),
      );

      await first.close();
      await first.close();
      await expectLater(first.listExtensions(), throwsA(isA<StateError>()));
    },
  );
}
