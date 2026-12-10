// S076 Native workflow lifecycle cases. Authored, NOT_RUN under D-W02-010.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/workflows/local_workflow_repository.dart';

Map<String, dynamic> _workflow(
  int version, {
  bool graphOnlyCondition = false,
}) => {
  'id': 's076_invoice',
  'version': version,
  'initialState': 'draft',
  'states': [
    {'id': 'draft', 'label': 'Draft', 'terminal': false},
    {'id': 'approved', 'label': 'Approved', 'terminal': true},
    {'id': 'rejected', 'label': 'Rejected', 'terminal': true},
  ],
  'transitions': [
    {
      'id': 'approve',
      'from': 'draft',
      'to': 'approved',
      'roles': ['approver'],
      if (!graphOnlyCondition)
        'condition': {
          'op': 'eq',
          'args': [
            {
              'field': {
                'record': 'invoice',
                'moduleId': 'com.example.s076',
                'docType': 'Invoice',
                'field': 'ready',
              },
            },
            {
              'literal': {'type': 'boolean', 'value': true},
            },
          ],
        },
      if (graphOnlyCondition) 'conditionGraphId': 's076_ready_check',
      if (graphOnlyCondition) 'conditionGraphVersion': 1,
    },
    {
      'id': 'reject',
      'from': 'draft',
      'to': 'rejected',
      'roles': ['approver'],
    },
  ],
};

class _TestWorkflowAccess implements LocalWorkflowAccessPort {
  final permissions = <String>[];
  final validatedConditionGraphs = <(String, int)>[];
  String? deniedPermission;
  String? invalidConditionGraphId;

  @override
  Future<void> requireCurrentUser(
    DatabaseExecutor transaction,
    String userId,
  ) async {
    if (userId.trim().isEmpty) throw StateError('No active user.');
  }

  @override
  Future<void> requirePermission(
    DatabaseExecutor transaction,
    String permission,
  ) async {
    permissions.add(permission);
    if (permission == deniedPermission) {
      throw const ContractError(
        'LOCAL_PERMISSION_DENIED',
        'Actor lacks the required workflow permission.',
      );
    }
  }

  @override
  Future<Set<String>> currentRoleIds(
    DatabaseExecutor transaction,
    String currentUserId,
  ) async => currentUserId == 'checker' ? {'approver'} : {'viewer'};

  @override
  Future<void> requireRecordPermission(
    DatabaseExecutor transaction,
    WorkflowInstanceReference instance,
    String permission,
  ) async {}
}

void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  late Database database;
  late LocalWorkflowRepository repository;
  late _TestWorkflowAccess access;
  var conditionResult = true;
  final evaluatedConditionGraphIds = <String?>[];
  late String? lastActionEventId;

  setUp(() async {
    database = await factory.openDatabase(inMemoryDatabasePath);
    await createWorkflowTables(database);
    access = _TestWorkflowAccess();
    conditionResult = true;
    evaluatedConditionGraphIds.clear();
    lastActionEventId = null;
    repository = LocalWorkflowRepository(
      database: database,
      access: access,
      evaluateCondition: (txn, instance, edge) async {
        return true;
      },
      evaluateConditionGraph: (txn, instance, edge) async {
        evaluatedConditionGraphIds.add(edge.conditionGraphId);
        return conditionResult;
      },
      validateConditionGraphProfile: (txn, graphId, graphVersion) async {
        access.validatedConditionGraphs.add((graphId, graphVersion));
        if (graphId == access.invalidConditionGraphId) {
          throw const ContractError(
            'INVALID_WORKFLOW_CONDITION_GRAPH',
            'The graph does not match the condition-only profile.',
          );
        }
      },
      runAction: (txn, before, after, edge, eventId) async {
        lastActionEventId = eventId;
      },
    );
  });
  tearDown(() async => database.close());

  test(
    'S076-NATIVE01 publishes immutable versions and pins running instances',
    () async {
      final v1 = WorkflowDefinition.fromJson(_workflow(1));
      await repository.publish(
        definition: v1,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 1),
      );
      final instance = await repository.start(
        instanceId: 'instance_001',
        workflowId: v1.id,
        workflowVersion: 1,
        moduleId: 'com.example.s076',
        docTypeName: 'Invoice',
        recordId: 'invoice_001',
        organizationId: 'org_001',
        companyId: 'company_001',
        branchId: 'branch_001',
        actorUserId: 'maker',
        startedAtUtc: DateTime.utc(2026, 1, 2),
      );
      await repository.publish(
        definition: WorkflowDefinition.fromJson(_workflow(2)),
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 3),
      );

      expect(instance.workflowVersion, 1);
      expect(
        (await repository.definition(
          id: v1.id,
          version: 1,
          actorUserId: 'reader',
        ))!.version,
        1,
      );
      expect(
        (await repository.definition(
          id: v1.id,
          version: 2,
          actorUserId: 'reader',
        ))!.version,
        2,
      );
    },
  );

  test(
    'S076-NATIVE02 rejects stale and unauthorized transitions without changing state',
    () async {
      final definition = WorkflowDefinition.fromJson(_workflow(1));
      await repository.publish(
        definition: definition,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 1),
      );
      await repository.start(
        instanceId: 'instance_002',
        workflowId: definition.id,
        workflowVersion: 1,
        moduleId: 'com.example.s076',
        docTypeName: 'Invoice',
        recordId: 'invoice_002',
        organizationId: 'org_001',
        companyId: 'company_001',
        branchId: 'branch_001',
        actorUserId: 'maker',
        startedAtUtc: DateTime.utc(2026, 1, 2),
      );

      await expectLater(
        repository.transition(
          instanceId: 'instance_002',
          transitionId: 'approve',
          expectedRevision: 1,
          actorUserId: 'viewer',
          eventId: 'event_denied',
          occurredAtUtc: DateTime.utc(2026, 1, 3),
        ),
        throwsA(isA<ContractError>()),
      );
      final approved = await repository.transition(
        instanceId: 'instance_002',
        transitionId: 'approve',
        expectedRevision: 1,
        actorUserId: 'checker',
        eventId: 'event_approved',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      expect(approved.stateId, 'approved');
      expect(lastActionEventId, 'event_approved');
      expect(access.permissions, contains('platform.records.update'));
      expect(
        (await repository.events(
          instanceId: 'instance_002',
          actorUserId: 'checker',
        )).single['actor_user_id'],
        'checker',
      );
      await expectLater(
        repository.transition(
          instanceId: 'instance_002',
          transitionId: 'reject',
          expectedRevision: 1,
          actorUserId: 'checker',
          eventId: 'event_stale',
          occurredAtUtc: DateTime.utc(2026, 1, 4),
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S076-NATIVE03 a failing effect rolls back state and its audit event',
    () async {
      final definition = WorkflowDefinition.fromJson(_workflow(1));
      await repository.publish(
        definition: definition,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 1),
      );
      await repository.start(
        instanceId: 'instance_003',
        workflowId: definition.id,
        workflowVersion: 1,
        moduleId: 'com.example.s076',
        docTypeName: 'Invoice',
        recordId: 'invoice_003',
        organizationId: 'org_001',
        companyId: 'company_001',
        branchId: 'branch_001',
        actorUserId: 'maker',
        startedAtUtc: DateTime.utc(2026, 1, 2),
      );
      final failing = LocalWorkflowRepository(
        database: database,
        access: _TestWorkflowAccess(),
        evaluateCondition: (txn, instance, edge) async => true,
        evaluateConditionGraph: (txn, instance, edge) async => true,
        validateConditionGraphProfile: (txn, graphId, graphVersion) async {
          throw const ContractError(
            'INVALID_WORKFLOW_CONDITION_GRAPH',
            'This fixture does not admit condition graphs.',
          );
        },
        runAction: (txn, before, after, edge, eventId) async =>
            throw StateError('effect failed'),
      );

      await expectLater(
        failing.transition(
          instanceId: 'instance_003',
          transitionId: 'approve',
          expectedRevision: 1,
          actorUserId: 'checker',
          eventId: 'event_rollback',
          occurredAtUtc: DateTime.utc(2026, 1, 3),
        ),
        throwsStateError,
      );
      expect(
        (await database.query('local_workflow_instances')).single['state_id'],
        'draft',
      );
      expect(
        await repository.events(
          instanceId: 'instance_003',
          actorUserId: 'checker',
        ),
        isEmpty,
      );
    },
  );

  test(
    'S076-NATIVE04 evaluates graph-only conditions before a transition',
    () async {
      final definition = WorkflowDefinition.fromJson(
        _workflow(1, graphOnlyCondition: true),
      );
      await repository.publish(
        definition: definition,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 1),
      );
      await repository.start(
        instanceId: 'instance_graph_condition',
        workflowId: definition.id,
        workflowVersion: 1,
        moduleId: 'com.example.s076',
        docTypeName: 'Invoice',
        recordId: 'invoice_graph_condition',
        organizationId: 'org_001',
        companyId: 'company_001',
        branchId: 'branch_001',
        actorUserId: 'maker',
        startedAtUtc: DateTime.utc(2026, 1, 2),
      );
      conditionResult = false;
      await expectLater(
        repository.transition(
          instanceId: 'instance_graph_condition',
          transitionId: 'approve',
          expectedRevision: 1,
          actorUserId: 'checker',
          eventId: 'event_graph_condition',
          occurredAtUtc: DateTime.utc(2026, 1, 3),
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'WORKFLOW_CONDITION_FAILED',
          ),
        ),
      );
      expect(evaluatedConditionGraphIds, ['s076_ready_check']);
      expect(
        (await database.query('local_workflow_instances')).single['state_id'],
        'draft',
      );
    },
  );

  test(
    'S076-NATIVE05 gates transition lookup and workflow reads by live permission',
    () async {
      access.deniedPermission = 'platform.records.update';
      await expectLater(
        repository.transition(
          instanceId: 'missing_instance',
          transitionId: 'approve',
          expectedRevision: 1,
          actorUserId: 'viewer',
          eventId: 'event_auth_first',
          occurredAtUtc: DateTime.utc(2026, 1, 3),
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );

      access.deniedPermission = 'platform.records.read';
      await expectLater(
        repository.definition(
          id: 'missing_workflow',
          version: 1,
          actorUserId: 'viewer',
        ),
        throwsA(isA<ContractError>()),
      );
      await expectLater(
        repository.events(
          instanceId: 'missing_instance',
          actorUserId: 'viewer',
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S076-CONDITION-PUBLISH-01 validates the pinned condition profile before saving',
    () async {
      final definition = WorkflowDefinition.fromJson(
        _workflow(1, graphOnlyCondition: true),
      );
      await repository.publish(
        definition: definition,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 1),
      );
      expect(access.validatedConditionGraphs, [('s076_ready_check', 1)]);

      access.invalidConditionGraphId = 's076_ready_check';
      await expectLater(
        repository.publish(
          definition: WorkflowDefinition.fromJson(
            _workflow(2, graphOnlyCondition: true),
          ),
          actorUserId: 'owner',
          publishedAtUtc: DateTime.utc(2026, 1, 2),
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        await database.query(
          'local_workflow_definitions',
          where: 'workflow_id = ? AND version = ?',
          whereArgs: ['s076_invoice', 2],
        ),
        isEmpty,
      );
    },
  );
}
