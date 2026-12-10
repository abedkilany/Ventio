// S075 graph activation binding-replacement case. Authored source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_automation_binding_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _workspaceId = 's075-native-workspace';
const _moduleId = 'com.example.s075_native';
const _scope = RecordScope(
  organizationId: 's075-native-org',
  companyId: 's075-native-company',
  branchId: 's075-native-branch',
);

AutomaticActionDefinition _definition() => AutomaticActionDefinition.fromJson({
  'id': 'invoice_automation',
  'version': 3,
  'triggerId': 'invoice_after_update',
  'graph': {'id': 'invoice_graph', 'version': 2},
  'event': {'kind': 'record.updated', 'phase': 'afterCommit'},
  'executionIdentity': 'eventActor',
  'enabled': true,
  'retry': {'maxAttempts': 2, 'initialDelaySeconds': 2, 'maxDelaySeconds': 8},
});

ConditionActionGraph _graph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'end',
  'nodes': [
    {'id': 'end', 'kind': 'end'},
  ],
});

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S075-NATIVE11 empty replacement removes prior graph binding rows',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's075_binding_replace_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1, singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      final bindings = LocalLifecycleAutomationBindingRepository(
        transactions: transactions,
      );
      addTearDown(() async {
        await transactions.close();
        await directory.delete(recursive: true);
      });
      await transactions.runRetryingWrite(
        LocalLifecycleAutomationBindingRepository.createTables,
      );
      final definition = _definition();
      final approvedGraph = AutomaticActionGraphIdentity(
        id: 'invoice_graph',
        version: 2,
      );

      await transactions.runRetryingWrite((transaction) async {
        await bindings.activateApprovedWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
          definition: definition,
          approvedGraph: approvedGraph,
          graph: _graph(),
        );
      });
      final before = await transactions.runReadTransaction(
        (transaction) => bindings.listAfterCommitTriggerIdsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
          eventKind: LocalLifecycleEventKind.recordUpdated,
        ),
      );
      expect(before, ['invoice_after_update']);

      await transactions.runRetryingWrite((transaction) async {
        await bindings.removeGraphBindingsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          graphId: 'invoice_graph',
        );
      });
      final after = await transactions.runReadTransaction(
        (transaction) => bindings.listAfterCommitTriggerIdsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
          eventKind: LocalLifecycleEventKind.recordUpdated,
        ),
      );
      expect(after, isEmpty);
    },
  );
}
