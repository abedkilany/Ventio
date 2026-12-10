// S073 Native terminal outbox transition cases. Source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';

const _username = 's073_terminal_owner';
const _password = 'S073-terminal-owner-password-2026!';

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.database,
    required this.transactions,
    required this.repository,
  });

  final Directory directory;
  final Database database;
  final LocalStoreTransactionCoordinator transactions;
  final LocalLifecycleEventOutboxRepository repository;
}

Future<_Fixture> _openFixture({required DateTime Function() clock}) async {
  final directory = await Directory.systemTemp.createTemp('s073_terminal_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S073 terminal workspace',
    ownerDisplayName: 'S073 Terminal Owner',
    username: _username,
    password: _password,
  );
  await store.close();

  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: clock,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  final repository = LocalLifecycleEventOutboxRepository(
    transactions: transactions,
    identity: identity,
    identityIds: identity,
    clock: clock,
  );
  await transactions.runRetryingWrite(
    (transaction) =>
        LocalLifecycleEventOutboxRepository.createTable(transaction),
  );
  return _Fixture(
    directory: directory,
    database: database,
    transactions: transactions,
    repository: repository,
  );
}

LocalLifecycleEventOutboxRequest _request() => LocalLifecycleEventOutboxRequest(
  logicalEventId: 's073-terminal-event-01',
  correlationId: 's073-terminal-operation-01',
  kind: LocalLifecycleEventKind.recordUpdated,
  target: LocalLifecycleEventTarget(
    organizationId: 's073-terminal-org',
    companyId: 's073-terminal-company',
    branchId: 's073-terminal-branch',
    moduleId: 'com.example.s073_terminal',
    docTypeName: 'Invoice',
    recordId: 'invoice-01',
  ),
  triggerId: 'invoice_terminal',
);

Future<LocalLifecycleOutboxDelivery> _enqueueAndClaim(_Fixture fixture) async {
  await fixture.transactions.runRetryingWrite(
    (transaction) =>
        fixture.repository.enqueueAfterCommit(transaction, _request()),
  );
  final delivery = await fixture.transactions.runRetryingWrite(
    (transaction) => fixture.repository.claimNext(
      transaction,
      leaseDuration: const Duration(seconds: 30),
    ),
  );
  return delivery!;
}

LocalLifecycleOutboxDelivery _withToken(
  LocalLifecycleOutboxDelivery delivery,
  String token,
) => LocalLifecycleOutboxDelivery(
  key: delivery.key,
  workspaceId: delivery.workspaceId,
  event: delivery.event,
  chain: delivery.chain,
  state: delivery.state,
  attempt: delivery.attempt,
  availableAtUtc: delivery.availableAtUtc,
  leaseToken: token,
  leaseExpiresAtUtc: delivery.leaseExpiresAtUtc,
);

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE15 current unexpired lease transitions to DEAD and clears lease fields',
    () async {
      final now = DateTime.utc(2026, 12, 5, 19);
      final fixture = await _openFixture(clock: () => now);
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final delivery = await _enqueueAndClaim(fixture);

      final changed = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.markDead(
          transaction,
          delivery,
          failureCode: 'PERMISSION_DENIED',
        ),
      );
      expect(changed, isTrue);
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'DEAD');
      expect(row['last_error_code'], 'PERMISSION_DENIED');
      expect(row['lease_token'], isNull);
      expect(row['lease_expires_at_ms'], isNull);
      expect(row['completed_at_ms'], isNull);
    },
  );

  test(
    'S073-NATIVE16 mismatched token and expired lease cannot mark delivery DEAD',
    () async {
      var now = DateTime.utc(2026, 12, 5, 19);
      final fixture = await _openFixture(clock: () => now);
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final delivery = await _enqueueAndClaim(fixture);

      final wrongToken = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.markDead(
          transaction,
          _withToken(delivery, 'stale-lease-token'),
          failureCode: 'PERMISSION_DENIED',
        ),
      );
      expect(wrongToken, isFalse);

      now = delivery.leaseExpiresAtUtc!.add(const Duration(milliseconds: 1));
      final expired = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.markDead(
          transaction,
          delivery,
          failureCode: 'PERMISSION_DENIED',
        ),
      );
      expect(expired, isFalse);
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'LEASED');
      expect(row['lease_token'], delivery.leaseToken);
      expect(row['completed_at_ms'], isNull);
    },
  );

  test('S073-NATIVE17 malformed terminal failure code is rejected', () async {
    final now = DateTime.utc(2026, 12, 5, 19);
    final fixture = await _openFixture(clock: () => now);
    addTearDown(() async {
      await fixture.transactions.close();
      await fixture.directory.delete(recursive: true);
    });
    final delivery = await _enqueueAndClaim(fixture);

    await expectLater(
      fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.markDead(
          transaction,
          delivery,
          failureCode: 'permission denied: private detail',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
    final row = (await fixture.database.query(
      localLifecycleEventOutboxTableName,
    )).single;
    expect(row['state'], 'LEASED');
  });
}
