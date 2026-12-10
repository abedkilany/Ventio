import 'package:ventio_core/ventio_core.dart';
import 'support/wave2_cases.dart';

Map<String, dynamic> _workflowJson({
  int version = 1,
  bool includeRequesterDecision = false,
  Object? requesterDecision,
}) =>
    {
      'id': 'invoice_approval',
      'version': version,
      'initialState': 'draft',
      'states': [
        {'id': 'draft', 'label': 'Draft', 'terminal': false},
        {'id': 'approved', 'label': 'Approved', 'terminal': true},
      ],
      'transitions': [
        {
          'id': 'approve',
          'from': 'draft',
          'to': 'approved',
          'roles': ['approver'],
          if (includeRequesterDecision)
            'allowRequesterDecision': requesterDecision,
        },
      ],
    };

void main() async {
  final cases = W2Cases();
  const policy = WorkflowApprovalPolicy(
    requiredRoleIds: {'approver'},
    allowRequesterDecision: false,
  );

  await cases.run(
    'S077-CORE01',
    'S077',
    'Current authorized role can decide; unrelated role cannot',
    () {
      policy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'checker',
        currentRoleIds: {'approver'},
      );
      w2Contract(
        () => policy.authorizeDecision(
          requesterUserId: 'maker',
          approverUserId: 'checker',
          currentRoleIds: {'viewer'},
        ),
        code: 'WORKFLOW_APPROVAL_DENIED',
      );
    },
  );

  await cases.run(
    'S077-CORE02',
    'S077',
    'Self approval is denied when separation of duties is configured',
    () {
      w2Contract(
        () => policy.authorizeDecision(
          requesterUserId: 'maker',
          approverUserId: 'maker',
          currentRoleIds: {'approver'},
        ),
        code: 'WORKFLOW_APPROVAL_DENIED',
      );
    },
  );

  await cases.run(
    'S077-CORE03',
    'S077',
    'Self approval is permitted only when explicitly configured',
    () {
      const permissivePolicy = WorkflowApprovalPolicy(
        requiredRoleIds: {'approver'},
        allowRequesterDecision: true,
      );
      permissivePolicy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'maker',
        currentRoleIds: {'approver'},
      );
    },
  );

  await cases.run(
    'S077-CORE04',
    'S077',
    'Approval decision is durable-shaped, role-bound, reasoned and revision-checked',
    () {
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
      w2Expect(
        decided.status == WorkflowApprovalStatus.approved,
        'Approval status changed.',
      );
      w2Equal(
        WorkflowApprovalRequest.fromJson(decided.toJson()).toJson(),
        decided.toJson(),
        'Approval decision did not round trip.',
      );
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
    },
  );

  await cases.run(
    'S077-CORE05',
    'S077',
    'Requester may cancel a pending request once; competing decisions remain rejected',
    () {
      final request = WorkflowApprovalRequest(
        requestId: 'approval_002',
        workflowInstanceId: 'instance_001',
        workflowVersion: 3,
        transitionId: 'approve',
        requesterUserId: 'maker',
        assignedUserId: 'checker',
        createdAtUtc: DateTime.utc(2026, 1, 1),
      );
      final cancelled = request.cancel(
        actorUserId: 'maker',
        expectedRevision: 1,
      );
      w2Expect(
        cancelled.status == WorkflowApprovalStatus.cancelled,
        'Cancellation was not persisted in the value state.',
      );
      w2Expect(
        WorkflowApprovalRequest.fromJson(cancelled.toJson()).status ==
            WorkflowApprovalStatus.cancelled,
        'Cancelled request did not round trip.',
      );
      w2Contract(
        () => request.cancel(actorUserId: 'maker', expectedRevision: 2),
        code: 'STALE_WORKFLOW_APPROVAL',
      );
    },
  );

  await cases.run(
    'S077-CORE06',
    'S077',
    'Approval identity fields accept real UUID values',
    () {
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
    },
  );

  await cases.run(
    'S077-CORE07',
    'S077',
    'Legacy workflow transitions default requester decisions to false',
    () {
      final legacy = WorkflowDefinition.fromJson(_workflowJson());
      final transition = legacy.transition('approve')!;
      w2Equal(
        transition.allowRequesterDecision,
        false,
        'Legacy transition omission must preserve separation of duties.',
      );

      final serialized = legacy.toJson();
      final serializedTransition =
          (serialized['transitions'] as List).single as Map<String, dynamic>;
      w2Equal(
        serializedTransition.containsKey('allowRequesterDecision'),
        false,
        'False must remain omitted so legacy workflow readers stay compatible.',
      );
      final restored = WorkflowDefinition.fromJson(serialized);
      w2Equal(
        restored.transition('approve')!.allowRequesterDecision,
        false,
        'Legacy omission must remain false after round-trip.',
      );
    },
  );

  await cases.run(
    'S077-CORE08',
    'S077',
    'Explicit requester decision metadata is version-pinned and true only when opted in',
    () {
      final explicitFalse = WorkflowDefinition.fromJson(
        _workflowJson(includeRequesterDecision: true, requesterDecision: false),
      );
      final falseTransition = explicitFalse.transition('approve')!;
      w2Equal(
        falseTransition.allowRequesterDecision,
        false,
        'An explicit false transition must deny requester decisions.',
      );
      final falseJson = explicitFalse.toJson();
      final serializedFalseTransition =
          (falseJson['transitions'] as List).single as Map<String, dynamic>;
      w2Equal(
        serializedFalseTransition.containsKey('allowRequesterDecision'),
        false,
        'Explicit false must serialize compatibly as the default.',
      );
      w2Equal(
        WorkflowDefinition.fromJson(
          falseJson,
        ).transition('approve')!.allowRequesterDecision,
        false,
        'Explicit false must remain false after canonical round-trip.',
      );

      final explicitTrue = WorkflowDefinition.fromJson(
        _workflowJson(
          version: 7,
          includeRequesterDecision: true,
          requesterDecision: true,
        ),
      );
      final trueTransition = explicitTrue.transition('approve')!;
      w2Equal(
        trueTransition.allowRequesterDecision,
        true,
        'Explicit true must be accepted on a validated workflow.',
      );
      final trueJson = explicitTrue.toJson();
      final serializedTrueTransition =
          (trueJson['transitions'] as List).single as Map<String, dynamic>;
      w2Equal(
        trueJson['version'],
        7,
        'The workflow version must be preserved.',
      );
      w2Equal(
        serializedTrueTransition['allowRequesterDecision'],
        true,
        'Explicit true must be serialized into its workflow version.',
      );
      final restoredTrue = WorkflowDefinition.fromJson(trueJson);
      w2Equal(
        restoredTrue.version,
        7,
        'The opted-in policy must remain on the pinned workflow version.',
      );
      w2Equal(
        restoredTrue.transition('approve')!.allowRequesterDecision,
        true,
        'Explicit true must survive round-trip.',
      );

      final policy = WorkflowApprovalPolicy(
        requiredRoleIds: trueTransition.requiredRoleIds.toSet(),
        allowRequesterDecision: trueTransition.allowRequesterDecision,
      );
      policy.authorizeDecision(
        requesterUserId: 'maker',
        approverUserId: 'maker',
        currentRoleIds: const {'approver'},
      );
    },
  );

  await cases.run(
    'S077-CORE09',
    'S077',
    'Requester decision metadata rejects invalid types and workflow versions',
    () {
      for (final invalidValue in <Object?>[null, 'true', 1]) {
        w2Contract(
          () => WorkflowDefinition.fromJson(
            _workflowJson(
              includeRequesterDecision: true,
              requesterDecision: invalidValue,
            ),
          ),
          code: 'INVALID_WORKFLOW',
        );
      }
      w2Contract(
        () => WorkflowDefinition.fromJson(
          _workflowJson(
            version: 2147483648,
            includeRequesterDecision: true,
            requesterDecision: true,
          ),
        ),
        code: 'INVALID_WORKFLOW',
      );
    },
  );
}
