// S073 LocalExtensionStore dispatch-composition cases. Authored source-only;
// every identity in this file is NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';

const _username = 's073_dispatch_owner';
const _password = 'S073-dispatch-owner-password-2026!';

Future<LocalExtensionStore> _openStore(
  Directory directory, {
  bool enforceLocalIdentity = true,
}) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
  singleInstance: false,
  enforceLocalIdentity: enforceLocalIdentity,
);

Future<void> _createWorkspace(LocalExtensionStore store) async {
  await store.createLocalWorkspace(
    workspaceName: 'S073 manual dispatch workspace',
    ownerDisplayName: 'S073 Dispatch Owner',
    username: _username,
    password: _password,
  );
}

Future<void> _seedPendingEvent(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: DateTime.now,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  final outbox = LocalLifecycleEventOutboxRepository(
    transactions: transactions,
    identity: identity,
    identityIds: identity,
  );
  await transactions.runRetryingWrite(
    (transaction) => outbox.enqueueAfterCommit(
      transaction,
      LocalLifecycleEventOutboxRequest(
        logicalEventId: 's073-store-no-autostart-event',
        correlationId: 's073-store-no-autostart-correlation',
        kind: LocalLifecycleEventKind.recordUpdated,
        target: LocalLifecycleEventTarget(
          organizationId: 's073-dispatch-org',
          companyId: 's073-dispatch-company',
          branchId: 's073-dispatch-branch',
          moduleId: 'com.example.s073_dispatch',
          docTypeName: 'Ticket',
          recordId: 'ticket-no-autostart',
        ),
        triggerId: 'ticket_after_update',
      ),
    ),
  );
  await transactions.close();
}

Future<String> _outboxState(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    final rows = await database.query(
      localLifecycleEventOutboxTableName,
      columns: ['state'],
      where: 'logical_event_id = ?',
      whereArgs: ['s073-store-no-autostart-event'],
      limit: 1,
    );
    return rows.single['state']! as String;
  } finally {
    await database.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE32 store exposes explicit bounded recovery and stops on no work',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_dispatch_',
      );
      final store = await _openStore(directory);
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await _createWorkspace(store);

      final summary = await store.recoverPendingLifecycleEvents(
        maxDeliveries: 3,
      );

      expect(summary.maxDeliveries, 3);
      expect(summary.dispatchCalls, 1);
      expect(summary.outcomes, [LocalLifecycleDispatchResult.noWork]);
      expect(summary.stopReason, LocalLifecycleRecoveryStopReason.noWork);
    },
  );

  test(
    'S073-NATIVE33 store recovery rejects bounds outside the dispatcher cap',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_dispatch_bounds_',
      );
      final store = await _openStore(directory);
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await _createWorkspace(store);

      await expectLater(
        store.recoverPendingLifecycleEvents(maxDeliveries: 0),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        store.recoverPendingLifecycleEvents(maxDeliveries: 101),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  test(
    'S073-NATIVE34 compatibility mode cannot dispatch lifecycle work',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_dispatch_compat_',
      );
      final store = await _openStore(directory, enforceLocalIdentity: false);
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });

      expect(
        () => store.recoverPendingLifecycleEvents(maxDeliveries: 1),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_IDENTITY_REQUIRED',
          ),
        ),
      );
    },
  );

  test(
    'S073-NATIVE35 store open leaves pending events untouched until explicit recovery',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_no_autostart_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final initialStore = await _openStore(directory);
      await _createWorkspace(initialStore);
      await initialStore.close();
      await _seedPendingEvent(path);

      final store = await _openStore(directory);
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });

      expect(await _outboxState(path), 'PENDING');
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      final summary = await store.recoverPendingLifecycleEvents(
        maxDeliveries: 1,
      );
      expect(summary.outcomes, [LocalLifecycleDispatchResult.deadLettered]);
      expect(await _outboxState(path), 'DEAD');
    },
  );
}
