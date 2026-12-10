// S077 Native approval cases. Authored, NOT_RUN under D-W02-010.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/workflows/local_workflow_repository.dart';
import 'package:ventio_native_client/src/workflows/local_workflow_approval_repository.dart';

Map<String, dynamic> _definition({
  int version = 1,
  bool allowRequesterDecision = false,
}) => {
  'id': 's077_review',
  'version': version,
  'initialState': 'pending',
  'states': [
    {'id': 'pending', 'label': 'Pending', 'terminal': false},
    {'id': 'approved', 'label': 'Approved', 'terminal': true},
    {'id': 'rejected', 'label': 'Rejected', 'terminal': true},
  ],
  'transitions': [
    {
      'id': 'approve',
      'from': 'pending',
      'to': 'approved',
      'roles': ['approver'],
      if (allowRequesterDecision) 'allowRequesterDecision': true,
    },
    {
      'id': 'reject',
      'from': 'pending',
      'to': 'rejected',
      'roles': ['approver'],
    },
  ],
};

class _TestWorkflowAccess implements LocalWorkflowAccessPort {
  String? deniedRecordPermission;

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
  ) async {}

  @override
  Future<Set<String>> currentRoleIds(
    DatabaseExecutor transaction,
    String currentUserId,
  ) async => currentUserId == 'checker' || currentUserId == 'maker'
      ? {'approver'}
      : <String>{};

  @override
  Future<void> requireRecordPermission(
    DatabaseExecutor transaction,
    WorkflowInstanceReference instance,
    String permission,
  ) async {
    if (permission == deniedRecordPermission) {
      throw const ContractError(
        'RECORD_ACCESS_DENIED',
        'Actor cannot access the workflow target.',
      );
    }
  }
}

void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  late Database database;
  late LocalWorkflowRepository workflows;
  late LocalWorkflowApprovalRepository approvals;
  late _TestWorkflowAccess access;

  setUp(() async {
    database = await factory.openDatabase(inMemoryDatabasePath);
    await createWorkflowTables(database);
    access = _TestWorkflowAccess();
    workflows = LocalWorkflowRepository(
      database: database,
      access: access,
      evaluateCondition: (txn, instance, edge) async => true,
      evaluateConditionGraph: (txn, instance, edge) async => true,
      validateConditionGraphProfile: (txn, graphId, graphVersion) async {
        throw const ContractError(
          'INVALID_WORKFLOW_CONDITION_GRAPH',
          'This fixture does not admit condition graphs.',
        );
      },
      runAction: (txn, before, after, edge, eventId) async {},
    );
    approvals = LocalWorkflowApprovalRepository(
      database: database,
      access: access,
    );
    final definition = WorkflowDefinition.fromJson(_definition());
    await workflows.publish(
      definition: definition,
      actorUserId: 'owner',
      publishedAtUtc: DateTime.utc(2026, 1, 1),
    );
    await workflows.start(
      instanceId: 'approval_instance',
      workflowId: definition.id,
      workflowVersion: 1,
      moduleId: 'com.example.s077',
      docTypeName: 'Request',
      recordId: 'request_001',
      organizationId: 'org_001',
      companyId: 'company_001',
      branchId: 'branch_001',
      actorUserId: 'maker',
      startedAtUtc: DateTime.utc(2026, 1, 2),
    );
  });
  tearDown(() async => database.close());

  test(
    'S077-NATIVE01 persists assigned maker checker decision and history atomically',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_001',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        requestComment: 'Review the amount.',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      final decided = await approvals.decide(
        requestId: request.requestId,
        decision: WorkflowApprovalDecision.approve,
        actorUserId: 'checker',
        expectedRevision: 1,
        decidedAtUtc: DateTime.utc(2026, 1, 4),
        eventId: 'approval_event_2',
        reason: 'Verified.',
      );
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.status,
        WorkflowApprovalStatus.approved,
      );
      expect(decided.decidedByUserId, 'checker');
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).map((row) => row['event_type']),
        ['submitted', 'approved'],
      );
    },
  );

  test(
    'S077-NATIVE02 enforces current assignee role and separation of duties',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_002',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'viewer',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_denied',
        ),
        throwsA(isA<ContractError>()),
      );
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'maker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_self',
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'WORKFLOW_APPROVAL_DENIED',
          ),
        ),
      );
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.status,
        WorkflowApprovalStatus.pending,
      );
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).length,
        1,
      );
    },
  );

  test(
    'S077-NATIVE03 rejection reason, cancel, and competing stale decisions are protected',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_003',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'reject',
        requesterUserId: 'maker',
        assignedUserId: 'checker',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.reject,
          actorUserId: 'checker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_missing_reason',
        ),
        throwsA(isA<ContractError>()),
      );
      access.deniedRecordPermission = 'platform.records.update';
      await expectLater(
        approvals.cancel(
          requestId: request.requestId,
          actorUserId: 'maker',
          expectedRevision: 1,
          occurredAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_cancel_denied',
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'RECORD_ACCESS_DENIED',
          ),
        ),
      );
      access.deniedRecordPermission = null;
      final cancelled = await approvals.cancel(
        requestId: request.requestId,
        actorUserId: 'maker',
        expectedRevision: 1,
        occurredAtUtc: DateTime.utc(2026, 1, 4),
        eventId: 'approval_event_cancelled',
      );
      expect(cancelled.status, WorkflowApprovalStatus.cancelled);
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'checker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 5),
          eventId: 'approval_event_stale',
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S077-NATIVE05 decision rejects invalid event identity and non-UTC time',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_invalid_decision_identity',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      for (final invalid in [
        (eventId: '   ', decidedAtUtc: DateTime.utc(2026, 1, 4)),
        (eventId: 'approval_event_non_utc', decidedAtUtc: DateTime(2026, 1, 4)),
      ]) {
        await expectLater(
          approvals.decide(
            requestId: request.requestId,
            decision: WorkflowApprovalDecision.approve,
            actorUserId: 'checker',
            expectedRevision: 1,
            decidedAtUtc: invalid.decidedAtUtc,
            eventId: invalid.eventId,
          ),
          throwsA(
            isA<ContractError>().having(
              (error) => error.code,
              'code',
              'INVALID_WORKFLOW_APPROVAL',
            ),
          ),
        );
      }
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.status,
        WorkflowApprovalStatus.pending,
      );
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).length,
        1,
      );
    },
  );

  test(
    'S077-NATIVE04 get and event history require actor and target read access',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_read_auth',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.requestId,
        request.requestId,
      );
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).length,
        1,
      );

      access.deniedRecordPermission = 'platform.records.read';
      await expectLater(
        approvals.get(requestId: request.requestId, actorUserId: 'viewer'),
        throwsA(isA<ContractError>()),
      );
      await expectLater(
        approvals.events(requestId: request.requestId, actorUserId: 'viewer'),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S077-NATIVE05 decision rechecks target permission and current transition state',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_decision_recheck',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );

      access.deniedRecordPermission = 'platform.records.update';
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'checker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_revoked',
          reason: 'Verified.',
        ),
        throwsA(isA<ContractError>()),
      );
      access.deniedRecordPermission = null;

      await database.update(
        'local_workflow_instances',
        {'state_id': 'approved'},
        where: 'instance_id = ?',
        whereArgs: ['approval_instance'],
      );
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'checker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 5),
          eventId: 'approval_event_stale_state',
          reason: 'Verified.',
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.status,
        WorkflowApprovalStatus.pending,
      );
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).length,
        1,
      );
    },
  );

  test(
    'S077-NATIVE06 legacy pinned policy defaults false for self-approval',
    () async {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_missing_policy',
        workflowInstanceId: 'approval_instance',
        workflowVersion: 1,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 3),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 3),
      );
      await expectLater(
        approvals.decide(
          requestId: request.requestId,
          decision: WorkflowApprovalDecision.approve,
          actorUserId: 'maker',
          expectedRevision: 1,
          decidedAtUtc: DateTime.utc(2026, 1, 4),
          eventId: 'approval_event_self_legacy',
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'WORKFLOW_APPROVAL_DENIED',
          ),
        ),
      );
      expect(
        (await approvals.get(
          requestId: request.requestId,
          actorUserId: 'checker',
        ))!.status,
        WorkflowApprovalStatus.pending,
      );
      expect(
        (await approvals.events(
          requestId: request.requestId,
          actorUserId: 'checker',
        )).length,
        1,
      );
    },
  );

  test(
    'S077-NATIVE07 explicit requester policy comes from the pinned workflow',
    () async {
      final optedIn = WorkflowDefinition.fromJson(
        _definition(version: 2, allowRequesterDecision: true),
      );
      await workflows.publish(
        definition: optedIn,
        actorUserId: 'owner',
        publishedAtUtc: DateTime.utc(2026, 1, 5),
      );
      await workflows.start(
        instanceId: 'approval_instance_opted_in',
        workflowId: optedIn.id,
        workflowVersion: 2,
        moduleId: 'com.example.s077',
        docTypeName: 'Request',
        recordId: 'request_opted_in',
        organizationId: 'org_001',
        companyId: 'company_001',
        branchId: 'branch_001',
        actorUserId: 'maker',
        startedAtUtc: DateTime.utc(2026, 1, 6),
      );
      final request = WorkflowApprovalRequest(
        requestId: 'approval_opted_in',
        workflowInstanceId: 'approval_instance_opted_in',
        workflowVersion: 2,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedRoleId: 'approver',
        createdAtUtc: DateTime.utc(2026, 1, 7),
      );
      await approvals.submit(
        request: request,
        actorUserId: 'maker',
        occurredAtUtc: DateTime.utc(2026, 1, 7),
      );
      final decided = await approvals.decide(
        requestId: request.requestId,
        decision: WorkflowApprovalDecision.approve,
        actorUserId: 'maker',
        expectedRevision: 1,
        decidedAtUtc: DateTime.utc(2026, 1, 8),
        eventId: 'approval_event_requester_allowed',
      );
      expect(decided.status, WorkflowApprovalStatus.approved);
      expect(decided.decidedByUserId, 'maker');
      expect(decided.workflowVersion, 2);
    },
  );
}
