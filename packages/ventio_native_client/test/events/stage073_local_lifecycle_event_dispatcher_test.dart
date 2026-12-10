// S073 Native dispatcher cases. Source-only; NOT_RUN.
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
const _scope = RecordScope(
  organizationId: 's073-dispatch-org',
  companyId: 's073-dispatch-company',
  branchId: 's073-dispatch-branch',
);

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.database,
    required this.transactions,
    required this.identity,
    required this.outbox,
  });

  final Directory directory;
  final Database database;
  final LocalStoreTransactionCoordinator transactions;
  final LocalIdentityRepository identity;
  final LocalLifecycleEventOutboxRepository outbox;
}

Future<_Fixture> _openFixture({DateTime Function()? clock}) async {
  final directory = await Directory.systemTemp.createTemp('s073_dispatch_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S073 dispatcher workspace',
    ownerDisplayName: 'S073 Dispatcher Owner',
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
    clock: clock ?? DateTime.now,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  final outbox = LocalLifecycleEventOutboxRepository(
    transactions: transactions,
    identity: identity,
    identityIds: identity,
    clock: clock ?? DateTime.now,
  );
  await transactions.runRetryingWrite((transaction) async {
    await LocalLifecycleEventOutboxRepository.createTable(transaction);
    await transaction.execute(
      'CREATE TABLE dispatch_effects (id INTEGER PRIMARY KEY, event_id TEXT NOT NULL)',
    );
  });
  return _Fixture(
    directory: directory,
    database: database,
    transactions: transactions,
    identity: identity,
    outbox: outbox,
  );
}

LocalLifecycleEventOutboxRequest _request() => LocalLifecycleEventOutboxRequest(
  logicalEventId: 's073-dispatch-event-01',
  correlationId: 's073-dispatch-operation-01',
  kind: LocalLifecycleEventKind.recordUpdated,
  target: LocalLifecycleEventTarget(
    organizationId: _scope.organizationId,
    companyId: _scope.companyId,
    branchId: _scope.branchId,
    moduleId: 'com.example.s073_dispatch',
    docTypeName: 'Invoice',
    recordId: 'invoice-01',
  ),
  triggerId: 'invoice_approval',
);

LocalLifecycleActiveAutomation _automation() {
  final binding = AutomaticActionDefinition.fromJson({
    'id': 'invoice_approval_auto',
    'version': 1,
    'triggerId': 'invoice_approval',
    'graph': {'id': 'approve_invoice', 'version': 1},
    'event': {'kind': 'record.updated', 'phase': 'afterCommit'},
    'executionIdentity': 'eventActor',
    'enabled': true,
    'retry': {'maxAttempts': 3, 'initialDelaySeconds': 1, 'maxDelaySeconds': 4},
  });
  return LocalLifecycleActiveAutomation(
    definition: binding,
    approvedGraph: binding.graph,
    graph: ConditionActionGraph.fromJson({
      'version': 1,
      'entry': 'end',
      'nodes': [
        {'id': 'end', 'kind': 'end'},
      ],
    }),
    scope: _scope,
    moduleId: 'com.example.s073_dispatch',
    docTypeName: 'Invoice',
  );
}

class _Resolver implements LocalLifecycleAutomationResolverPort {
  _Resolver(this.automation, {this.sequence}) : missing = false;
  final LocalLifecycleActiveAutomation automation;
  final bool missing;
  final List<String>? sequence;

  @override
  Future<LocalLifecycleActiveAutomation?> resolveCurrentWithin(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery,
  ) async {
    sequence?.add('resolve');
    return missing ? null : automation;
  }
}

class _Authorization implements LocalLifecycleEventReauthorizationPort {
  _Authorization({
    this.deny = false,
    this.failureCode = 'PERMISSION_DENIED',
    this.sequence,
  });
  final bool deny;
  final String failureCode;
  final List<String>? sequence;

  @override
  Future<LocalLifecycleAuthorizedExecution> reauthorizeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
  }) async {
    sequence?.add('authorize');
    if (deny) {
      throw LocalLifecycleDispatchFailure(failureCode, retryable: false);
    }
    return LocalLifecycleAuthorizedExecution(
      actorUserId: delivery.event.actorUserId,
      workspaceId: delivery.workspaceId,
      scope: automation.scope,
    );
  }
}

class _Executor implements LocalLifecycleActionExecutorPort {
  _Executor({this.afterInsert, this.failureCode, this.sequence});
  final void Function()? afterInsert;
  final String? failureCode;
  final List<String>? sequence;
  int callCount = 0;
  final List<String> observedKeys = [];

  @override
  Future<void> executeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    callCount++;
    sequence?.add('execute');
    observedKeys.add(idempotencyKey.toJson().toString());
    await transaction.insert('dispatch_effects', {
      'event_id': delivery.event.logicalEventId,
    });
    afterInsert?.call();
    if (failureCode != null) {
      throw LocalLifecycleDispatchFailure(failureCode!, retryable: true);
    }
  }
}

LocalLifecycleEventDispatcher _dispatcher(
  _Fixture fixture, {
  required _Resolver resolver,
  required _Authorization authorization,
  required _Executor executor,
  DateTime Function()? clock,
  Duration leaseDuration = const Duration(seconds: 30),
}) => LocalLifecycleEventDispatcher(
  transactions: fixture.transactions,
  outbox: fixture.outbox,
  automationResolver: resolver,
  authorization: authorization,
  executor: executor,
  clock: clock,
  leaseDuration: leaseDuration,
);

Future<void> _enqueue(_Fixture fixture) async {
  await fixture.transactions.runRetryingWrite(
    (transaction) => fixture.outbox.enqueueAfterCommit(transaction, _request()),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE06 dispatches one item manually after current trigger and actor reauthorization',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _enqueue(fixture);
      final sequence = <String>[];
      final resolver = _Resolver(_automation(), sequence: sequence);
      final authorization = _Authorization(sequence: sequence);
      final executor = _Executor(sequence: sequence);
      final dispatcher = _dispatcher(
        fixture,
        resolver: resolver,
        authorization: authorization,
        executor: executor,
      );

      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.completed,
      );
      expect(sequence, ['resolve', 'authorize', 'execute']);
      expect(executor.callCount, 1);
      expect(await fixture.database.query('dispatch_effects'), hasLength(1));
      expect(
        (await fixture.database.query(
          localLifecycleEventOutboxTableName,
        )).single['state'],
        'COMPLETED',
      );
      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.noWork,
      );
    },
  );

  test(
    'S073-NATIVE07 permission revocation dead-letters before action effects',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _enqueue(fixture);
      final executor = _Executor();
      final dispatcher = _dispatcher(
        fixture,
        resolver: _Resolver(_automation()),
        authorization: _Authorization(deny: true),
        executor: executor,
      );

      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.deadLettered,
      );
      expect(executor.callCount, 0);
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'DEAD');
      expect(row['last_error_code'], 'PERMISSION_DENIED');
    },
  );

  test(
    'S073-NATIVE08 expired lease cannot acknowledge or commit stale action effects',
    () async {
      var now = DateTime.utc(2026, 12, 5, 18);
      final fixture = await _openFixture(clock: () => now);
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _enqueue(fixture);
      final executor = _Executor(
        afterInsert: () {
          now = now.add(const Duration(seconds: 31));
        },
      );
      final dispatcher = _dispatcher(
        fixture,
        resolver: _Resolver(_automation()),
        authorization: _Authorization(),
        executor: executor,
        clock: () => now,
      );

      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.leaseLost,
      );
      expect(executor.callCount, 1);
      expect(await fixture.database.query('dispatch_effects'), isEmpty);
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'LEASED');
      expect(row['completed_at_ms'], isNull);
    },
  );

  test(
    'S073-NATIVE09 unsafe port failure codes are reduced to a bounded visible code',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _enqueue(fixture);
      final dispatcher = _dispatcher(
        fixture,
        resolver: _Resolver(_automation()),
        authorization: _Authorization(
          deny: true,
          failureCode: 'permission denied: secret',
        ),
        executor: _Executor(),
      );

      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.deadLettered,
      );
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'DEAD');
      expect(row['last_error_code'], 'DISPATCH_FAILED');
    },
  );

  test(
    'S073-NATIVE10 retryable action failure rolls back effects and schedules one bounded retry',
    () async {
      var now = DateTime.utc(2026, 12, 5, 18);
      final fixture = await _openFixture(clock: () => now);
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _enqueue(fixture);
      final dispatcher = _dispatcher(
        fixture,
        resolver: _Resolver(_automation()),
        authorization: _Authorization(),
        executor: _Executor(failureCode: 'ACTION_TRANSIENT'),
        clock: () => now,
      );

      expect(
        await dispatcher.dispatchNext(),
        LocalLifecycleDispatchResult.retryScheduled,
      );
      expect(await fixture.database.query('dispatch_effects'), isEmpty);
      final row = (await fixture.database.query(
        localLifecycleEventOutboxTableName,
      )).single;
      expect(row['state'], 'PENDING');
      expect(row['attempts'], 1);
      expect(row['last_error_code'], 'ACTION_TRANSIENT');
      expect(
        row['available_at_ms'],
        now.add(const Duration(seconds: 1)).millisecondsSinceEpoch,
      );
    },
  );
}
