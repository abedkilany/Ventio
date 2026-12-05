// S073 Native outbox source cases. Authored only; all identities are NOT_RUN.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';

const _username = 's073_outbox_owner';
const _password = 'S073-outbox-owner-password-2026!';
const _scope = RecordScope(
  organizationId: 's073-outbox-org',
  companyId: 's073-outbox-company',
  branchId: 's073-outbox-branch',
);

class _OutboxFixture {
  const _OutboxFixture({
    required this.directory,
    required this.path,
    required this.database,
    required this.transactions,
    required this.identity,
    required this.repository,
  });

  final Directory directory;
  final String path;
  final Database database;
  final LocalStoreTransactionCoordinator transactions;
  final LocalIdentityRepository identity;
  final LocalLifecycleEventOutboxRepository repository;
}

Future<_OutboxFixture> _openFixture({DateTime Function()? clock}) async {
  final directory = await Directory.systemTemp.createTemp('s073_outbox_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final ownerStore = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    singleInstance: false,
  );
  await ownerStore.createLocalWorkspace(
    workspaceName: 'S073 outbox workspace',
    ownerDisplayName: 'S073 Outbox Owner',
    username: _username,
    password: _password,
  );
  await ownerStore.close();

  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: clock ?? DateTime.now,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  final repository = LocalLifecycleEventOutboxRepository(
    transactions: transactions,
    identity: identity,
    identityIds: identity,
    clock: clock ?? DateTime.now,
  );
  await transactions.runRetryingWrite(
    (transaction) => LocalLifecycleEventOutboxRepository.createTable(
      transaction,
    ),
  );
  return _OutboxFixture(
    directory: directory,
    path: path,
    database: database,
    transactions: transactions,
    identity: identity,
    repository: repository,
  );
}

LocalLifecycleEventOutboxRequest _request({
  String logicalEventId = 's073-event-01',
  String triggerId = 'invoice_approval',
  String recordId = 'invoice-01',
  List<String> ancestry = const [],
}) => LocalLifecycleEventOutboxRequest(
  logicalEventId: logicalEventId,
  correlationId: 's073-correlation-01',
  kind: LocalLifecycleEventKind.recordUpdated,
  target: LocalLifecycleEventTarget(
    organizationId: _scope.organizationId,
    companyId: _scope.companyId,
    branchId: _scope.branchId,
    moduleId: 'com.example.s073_outbox',
    docTypeName: 'Invoice',
    recordId: recordId,
  ),
  triggerId: triggerId,
  ancestry: ancestry,
);

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE01 enqueues metadata with authenticated actor and stable-key idempotency',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final request = _request();

      final first = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.enqueueAfterCommit(
          transaction,
          request,
        ),
      );
      final duplicate = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.enqueueAfterCommit(
          transaction,
          request,
        ),
      );
      expect(first, isTrue);
      expect(duplicate, isFalse);

      final rows = await fixture.database.query(
        localLifecycleEventOutboxTableName,
      );
      expect(rows, hasLength(1));
      final payload =
          jsonDecode(rows.single['payload_json']! as String) as Map;
      final event = payload['event'] as Map;
      expect(
        event['actorUserId'],
        fixture.identity.authenticatedLocalSession!.userId,
      );
      expect(event.containsKey('recordValues'), isFalse);
      expect(payload.keys.toSet(), {'event', 'chain'});

      await expectLater(
        fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.enqueueAfterCommit(
            transaction,
            _request(recordId: 'invoice-02'),
          ),
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S073-NATIVE02 expired leases retry, reject stale completion, and complete once',
    () async {
      var now = DateTime.utc(2026, 12, 5, 18);
      final fixture = await _openFixture(clock: () => now);
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.enqueueAfterCommit(
          transaction,
          _request(),
        ),
      );
      final first = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.claimNext(
          transaction,
          leaseDuration: const Duration(seconds: 30),
        ),
      );
      expect(first?.attempt, 1);
      expect(first?.state, LocalLifecycleOutboxState.leased);
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.claimNext(transaction),
        ),
        isNull,
      );

      final afterExpiry = now.add(const Duration(seconds: 31));
      now = afterExpiry;
      final second = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.claimNext(
          transaction,
          leaseDuration: const Duration(seconds: 30),
        ),
      );
      expect(second?.attempt, 2);
      expect(second?.leaseToken, isNot(first?.leaseToken));
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.complete(
            transaction,
            first!,
          ),
        ),
        isFalse,
      );
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.retry(
            transaction,
            second!,
            failureCode: 'HANDLER_RETRYABLE',
            delay: const Duration(seconds: 5),
          ),
        ),
        isTrue,
      );
      now = afterExpiry.add(const Duration(seconds: 5));
      final retryClaim = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.claimNext(transaction),
      );
      expect(retryClaim?.attempt, 3);
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.complete(
            transaction,
            retryClaim!,
          ),
        ),
        isTrue,
      );
      now = afterExpiry.add(const Duration(seconds: 7));
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.claimNext(transaction),
        ),
        isNull,
      );
    },
  );

  test(
    'S073-NATIVE03 enqueue shares caller transaction rollback and validates bounded ancestry',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await expectLater(
        fixture.transactions.runRetryingWrite((transaction) async {
          await fixture.repository.enqueueAfterCommit(
            transaction,
            _request(),
          );
          throw StateError('rollback fixture');
        }),
        throwsA(isA<StateError>()),
      );
      expect(
        await fixture.database.query(localLifecycleEventOutboxTableName),
        isEmpty,
      );

      await expectLater(
        fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.enqueueAfterCommit(
            transaction,
            _request(
              logicalEventId: 's073-event-over-depth',
              ancestry: const [
                'trigger_1',
                'trigger_2',
                'trigger_3',
                'trigger_4',
                'trigger_5',
                'trigger_6',
                'trigger_7',
                'trigger_8',
              ],
            ),
          ),
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        await fixture.database.query(localLifecycleEventOutboxTableName),
        isEmpty,
      );
    },
  );

  test(
    'S073-NATIVE04 pending delivery survives database close and authenticated reopen',
    () async {
      final fixture = await _openFixture();
      await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.enqueueAfterCommit(
          transaction,
          _request(),
        ),
      );
      final path = fixture.path;
      final directory = fixture.directory;
      await fixture.transactions.close();
      addTearDown(() => directory.delete(recursive: true));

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
      final repository = LocalLifecycleEventOutboxRepository(
        transactions: transactions,
        identity: identity,
        identityIds: identity,
      );
      await transactions.runRetryingWrite(
        (transaction) => LocalLifecycleEventOutboxRepository.createTable(
          transaction,
        ),
      );
      addTearDown(transactions.close);

      final delivery = await transactions.runRetryingWrite(
        (transaction) => repository.claimNext(transaction),
      );
      expect(delivery?.key.logicalEventId, 's073-event-01');
      expect(
        delivery?.workspaceId,
        identity.authenticatedLocalSession?.workspaceId,
      );
      expect(
        delivery?.event.actorUserId,
        identity.authenticatedLocalSession?.userId,
      );
      expect(delivery?.attempt, 1);
    },
  );

  test(
    'S073-NATIVE05 exhausted delivery attempts become terminal',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.repository.enqueueAfterCommit(
          transaction,
          _request(),
        ),
      );

      LocalLifecycleOutboxDelivery? delivery;
      for (
        var attempt = 1;
        attempt <= maxLocalLifecycleOutboxAttempts;
        attempt++
      ) {
        delivery = await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.claimNext(transaction),
        );
        expect(delivery?.attempt, attempt);
        expect(
          await fixture.transactions.runRetryingWrite(
            (transaction) => fixture.repository.retry(
              transaction,
              delivery!,
              failureCode: 'HANDLER_UNAVAILABLE',
              delay: Duration.zero,
            ),
          ),
          isTrue,
        );
      }
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'DEAD');
      expect(row['attempts'], maxLocalLifecycleOutboxAttempts);
      expect(
        await fixture.transactions.runRetryingWrite(
          (transaction) => fixture.repository.claimNext(transaction),
        ),
        isNull,
      );
    },
  );
}
