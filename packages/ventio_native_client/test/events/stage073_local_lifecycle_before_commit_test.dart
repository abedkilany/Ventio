// S073 before-commit source cases. Authored only; all NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_before_commit_handler.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _scope = RecordScope(
  organizationId: 's073-before-org',
  companyId: 's073-before-company',
  branchId: 's073-before-branch',
);
const _moduleId = 'com.example.s073_before_commit';
final _target = LocalLifecycleEventTarget(
  organizationId: _scope.organizationId,
  companyId: _scope.companyId,
  branchId: _scope.branchId,
  moduleId: _moduleId,
  docTypeName: 'Invoice',
  recordId: 'invoice-001',
);

LocalLifecycleEventEnvelope _event() => LocalLifecycleEventEnvelope(
  logicalEventId: 's073-before-event-1',
  correlationId: 's073-before-event-1',
  kind: LocalLifecycleEventKind.recordUpdated,
  actorUserId: 's073-user',
  target: _target,
);

AutomaticActionDefinition _definition() => AutomaticActionDefinition.fromJson({
  'id': 'before_commit_action',
  'version': 1,
  'triggerId': 'before_commit_trigger',
  'graph': {'id': 'before_commit_graph', 'version': 1},
  'event': {'kind': 'record.updated', 'phase': 'beforeCommit'},
  'executionIdentity': 'eventActor',
  'enabled': true,
  'retry': {'maxAttempts': 1, 'initialDelaySeconds': 1, 'maxDelaySeconds': 4},
});

ConditionActionGraph _graph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'end',
  'nodes': [{'id': 'end', 'kind': 'end'}],
});

class _FakeAutomations implements LocalLifecycleBeforeCommitAutomationPort {
  _FakeAutomations(this.automation);

  final LocalLifecycleActiveAutomation automation;

  @override
  Future<List<String>> listBeforeCommitTriggerIdsWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request,
  ) async => const ['before_commit_trigger'];

  @override
  Future<LocalLifecycleActiveAutomation?> resolveBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required String triggerId,
  }) async => triggerId == automation.definition.triggerId ? automation : null;
}

class _FakeAuthorization implements LocalLifecycleBeforeCommitAuthorizationPort {
  @override
  Future<LocalLifecycleAuthorizedExecution> reauthorizeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
  }) async => LocalLifecycleAuthorizedExecution(
    actorUserId: request.event.actorUserId,
    workspaceId: request.workspaceId,
    scope: automation.scope,
  );
}

class _RecordingAction implements LocalLifecycleBeforeCommitActionPort {
  AutomaticActionIdempotencyKey? key;
  List<String>? ancestry;

  @override
  Future<void> executeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    key = idempotencyKey;
    ancestry = request.ancestry.triggerIds;
  }
}

class _FailingAction implements LocalLifecycleBeforeCommitActionPort {
  @override
  Future<void> executeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    await transaction.insert('handler_effect', {'id': 'effect-1'});
    throw StateError('injected before-commit failure');
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE39 before-commit action failure rolls its effect and source mutation back together',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_before_commit_rollback_',
      );
      final path = '${directory.path}${Platform.pathSeparator}events.sqlite3';
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1, singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      addTearDown(() async {
        await transactions.close();
        await directory.delete(recursive: true);
      });
      await database.execute('CREATE TABLE source_mutation(id TEXT PRIMARY KEY)');
      await database.execute('CREATE TABLE handler_effect(id TEXT PRIMARY KEY)');
      final definition = _definition();
      final automation = LocalLifecycleActiveAutomation(
        definition: definition,
        approvedGraph: definition.graph,
        graph: _graph(),
        scope: _scope,
        moduleId: _moduleId,
        docTypeName: 'Invoice',
      );
      final handler = LocalLifecycleBeforeCommitHandler(
        automations: _FakeAutomations(automation),
        authorization: _FakeAuthorization(),
        actions: _FailingAction(),
      );

      await expectLater(
        transactions.runRetryingWrite((transaction) async {
          await transaction.insert('source_mutation', {'id': 'source-1'});
          await handler.runWithin(
            transaction,
            LocalLifecycleBeforeCommitRequest(
              workspaceId: 's073-workspace',
              event: _event(),
              ancestry: const [],
            ),
          );
        }),
        throwsA(isA<StateError>()),
      );
      expect(await database.query('source_mutation'), isEmpty);
      expect(await database.query('handler_effect'), isEmpty);
    },
  );

  test(
    'S073-NATIVE40 before-commit execution uses one stable key and bounded trigger ancestry',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_before_commit_key_',
      );
      final path = '${directory.path}${Platform.pathSeparator}events.sqlite3';
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1, singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      addTearDown(() async {
        await transactions.close();
        await directory.delete(recursive: true);
      });
      final definition = _definition();
      final automation = LocalLifecycleActiveAutomation(
        definition: definition,
        approvedGraph: definition.graph,
        graph: _graph(),
        scope: _scope,
        moduleId: _moduleId,
        docTypeName: 'Invoice',
      );
      final action = _RecordingAction();
      final handler = LocalLifecycleBeforeCommitHandler(
        automations: _FakeAutomations(automation),
        authorization: _FakeAuthorization(),
        actions: action,
      );
      await transactions.runRetryingWrite(
        (transaction) => handler.runWithin(
          transaction,
          LocalLifecycleBeforeCommitRequest(
            workspaceId: 's073-workspace',
            event: _event(),
            ancestry: const [],
          ),
        ),
      );
      expect(action.key?.logicalEventId, 's073-before-event-1');
      expect(action.key?.triggerId, 'before_commit_trigger');
      expect(action.ancestry, ['before_commit_trigger']);
    },
  );

  test(
    'S073-NATIVE41 before-commit ancestry rejects a repeated trigger before effects',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_before_commit_cycle_',
      );
      final path = '${directory.path}${Platform.pathSeparator}events.sqlite3';
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1, singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      addTearDown(() async {
        await transactions.close();
        await directory.delete(recursive: true);
      });
      final definition = _definition();
      final automation = LocalLifecycleActiveAutomation(
        definition: definition,
        approvedGraph: definition.graph,
        graph: _graph(),
        scope: _scope,
        moduleId: _moduleId,
        docTypeName: 'Invoice',
      );
      final action = _RecordingAction();
      final handler = LocalLifecycleBeforeCommitHandler(
        automations: _FakeAutomations(automation),
        authorization: _FakeAuthorization(),
        actions: action,
      );
      await expectLater(
        transactions.runRetryingWrite(
          (transaction) => handler.runWithin(
            transaction,
            LocalLifecycleBeforeCommitRequest(
              workspaceId: 's073-workspace',
              event: _event(),
              ancestry: const ['before_commit_trigger'],
            ),
          ),
        ),
        throwsA(isA<ContractError>()),
      );
      expect(action.key, isNull);
    },
  );
}
