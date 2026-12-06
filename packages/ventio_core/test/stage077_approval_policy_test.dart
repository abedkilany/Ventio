import '../lib/src/contracts.dart';
import '../lib/src/workflows.dart';
import 'support/wave2_cases.dart';

void main() async {
  final cases = W2Cases();
  const policy = WorkflowApprovalPolicy(
    requiredRoleIds: {'approver'},
    allowRequesterDecision: false,
  );

  await cases.run('S077-CORE01', 'S077', 'Current authorized role can decide; unrelated role cannot', () {
    policy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'checker',
        currentRoleIds: {'approver'},
      );
    w2Contract(() => policy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'checker',
        currentRoleIds: {'viewer'},
      ), code: 'WORKFLOW_APPROVAL_DENIED');
  });

  await cases.run('S077-CORE02', 'S077', 'Self approval is denied when separation of duties is configured', () {
    w2Contract(() => policy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'maker',
        currentRoleIds: {'approver'},
      ), code: 'WORKFLOW_APPROVAL_DENIED');
  });

  await cases.run('S077-CORE03', 'S077', 'Self approval is permitted only when explicitly configured', () {
    const permissivePolicy = WorkflowApprovalPolicy(
      requiredRoleIds: {'approver'},
      allowRequesterDecision: true,
    );
    permissivePolicy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'maker',
        currentRoleIds: {'approver'},
      );
  });

  await cases.run('S077-CORE04', 'S077', 'Approval decision is durable-shaped, role-bound, reasoned and revision-checked', () {
    final request = WorkflowApprovalRequest(
      requestId: 'approval_001',
      workflowInstanceId: 'instance_001',
      workflowVersion: 3,
      transitionId: 'approve',
      requesterUserId: 'maker',
      requestComment: 'Please review the invoice.',
      assignedRoleId: 'approver',
      createdAtUtc: DateTime.utc(2026, 1, 1),
    );
    final decided = request.decide(
      decision: WorkflowApprovalDecision.approve,
      actorUserId: 'checker',
      actorRoleIds: {'approver'},
      policy: policy,
      expectedRevision: 1,
      decidedAtUtc: DateTime.utc(2026, 1, 2),
      reason: 'Verified totals.',
    );
    w2Equal(decided.status, WorkflowApprovalStatus.approved, 'Approval status changed.');
    w2Equal(WorkflowApprovalRequest.fromJson(decided.toJson()).toJson(), decided.toJson(), 'Approval decision did not round trip.');
    w2Contract(
      () => request.decide(
        decision: WorkflowApprovalDecision.approve,
        actorUserId: 'checker',
        actorRoleIds: {'approver'},
        policy: policy,
        expectedRevision: 2,
        decidedAtUtc: DateTime.utc(2026, 1, 3),
      ),
      code: 'STALE_WORKFLOW_APPROVAL',
    );
    w2Contract(
      () => request.decide(
        decision: WorkflowApprovalDecision.reject,
        actorUserId: 'checker',
        actorRoleIds: {'approver'},
        policy: policy,
        expectedRevision: 1,
        decidedAtUtc: DateTime.utc(2026, 1, 3),
      ),
      code: 'WORKFLOW_APPROVAL_REASON_REQUIRED',
    );
  });

  await cases.run('S077-CORE05', 'S077', 'Requester may cancel a pending request once; competing decisions remain rejected', () {
    final request = WorkflowApprovalRequest(
      requestId: 'approval_002',
      workflowInstanceId: 'instance_001',
      workflowVersion: 3,
      transitionId: 'approve',
      requesterUserId: 'maker',
      assignedUserId: 'checker',
      createdAtUtc: DateTime.utc(2026, 1, 1),
    );
    final cancelled = request.cancel(actorUserId: 'maker', expectedRevision: 1);
    w2Equal(cancelled.status, WorkflowApprovalStatus.cancelled, 'Cancellation was not persisted in the value state.');
    w2Equal(WorkflowApprovalRequest.fromJson(cancelled.toJson()).status,
        WorkflowApprovalStatus.cancelled, 'Cancelled request did not round trip.');
    w2Contract(
      () => request.cancel(actorUserId: 'maker', expectedRevision: 2),
      code: 'STALE_WORKFLOW_APPROVAL',
    );
  });

  await cases.run('S077-CORE06', 'S077', 'Approval identity fields accept real UUID values', () {
    final request = WorkflowApprovalRequest(
      requestId: '550e8400-e29b-41d4-a716-446655440000',
      workflowInstanceId: '550e8400-e29b-41d4-a716-446655440001',
      workflowVersion: 3,
      transitionId: 'approve',
      requesterUserId: '550e8400-e29b-41d4-a716-446655440002',
      assignedUserId: '550e8400-e29b-41d4-a716-446655440003',
      createdAtUtc: DateTime.utc(2026, 1, 1),
    );

    request.validate();
    final restored = WorkflowApprovalRequest.fromJson(request.toJson());
    w2Equal(
      restored.toJson(),
      request.toJson(),
      'Approval request with UUID request, workflow-instance, requester and assignee IDs did not round trip.',
    );
    final decided = request.decide(
      decision: WorkflowApprovalDecision.approve,
      actorUserId: '550e8400-e29b-41d4-a716-446655440003',
      actorRoleIds: {'approver'},
      policy: policy,
      expectedRevision: 1,
      decidedAtUtc: DateTime.utc(2026, 1, 2),
    );
    w2Equal(
      decided.decidedByUserId,
      '550e8400-e29b-41d4-a716-446655440003',
      'Generated UUID decider identity was rejected or lost.',
    );
  });
}
