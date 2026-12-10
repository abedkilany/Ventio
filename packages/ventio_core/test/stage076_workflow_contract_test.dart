import 'package:ventio_core/ventio_core.dart';
import 'support/wave2_cases.dart';

Map<String, dynamic> workflow({int version = 1, String to = 'approved'}) => {
      'id': 'invoice_review',
      'version': version,
      'initialState': 'draft',
      'states': [
        {'id': 'draft', 'label': 'Draft', 'terminal': false},
        {'id': 'pending', 'label': 'Pending', 'terminal': false},
        {'id': 'approved', 'label': 'Approved', 'terminal': true},
        {'id': 'rejected', 'label': 'Rejected', 'terminal': true},
      ],
      'transitions': [
        {
          'id': 'submit',
          'from': 'draft',
          'to': 'pending',
          'roles': ['invoice_author'],
        },
        {
          'id': 'accept',
          'from': 'pending',
          'to': to,
          'roles': ['invoice_approver'],
          'condition': {
            'op': 'eq',
            'args': [
              {
                'field': {
                  'record': 'invoice',
                  'moduleId': 'com.example.approval',
                  'docType': 'Invoice',
                  'field': 'ready',
                },
              },
              {
                'literal': {'type': 'boolean', 'value': true},
              },
            ],
          },
          'conditionGraphId': 'invoice_approval',
          'conditionGraphVersion': 2,
          'actionGraphId': 'invoice_approval_actions',
          'actionGraphVersion': 3,
        },
        {
          'id': 'reject',
          'from': 'pending',
          'to': 'rejected',
          'roles': ['invoice_approver'],
        },
      ],
    };

void main() async {
  final cases = W2Cases();
  await cases.run(
    'S076-CORE01',
    'S076',
    'Workflow graph round-trips with version and condition/action references',
    () {
      final definition = WorkflowDefinition.fromJson(workflow());

      w2Equal(definition.version, 1, 'Workflow version changed.');
      w2Equal(
        definition.state('approved')?.terminal,
        true,
        'Terminal state was lost.',
      );
      w2Equal(
        definition.transition('accept')?.requiredRoleIds,
        ['invoice_approver'],
        'Transition roles changed.',
      );
      w2Equal(
        definition.transition('accept')?.conditionGraphId,
        'invoice_approval',
        'Condition graph ID changed.',
      );
      w2Equal(
        definition.transition('accept')?.conditionGraphVersion,
        2,
        'Condition graph version changed.',
      );
      w2Equal(
        definition.transition('accept')?.actionGraphId,
        'invoice_approval_actions',
        'Action graph ID changed.',
      );
      w2Equal(
        definition.transition('accept')?.actionGraphVersion,
        3,
        'Action graph version changed.',
      );
      w2Expect(
        definition.transition('accept')?.condition != null,
        'Declarative workflow condition was not retained.',
      );
      w2Equal(
        WorkflowDefinition.fromJson(definition.toJson()).toJson(),
        definition.toJson(),
        'Workflow round trip changed its definition.',
      );
    },
  );

  await cases.run(
    'S076-CORE02',
    'S076',
    'Unreachable states, invalid targets and terminal outgoing edges fail closed',
    () {
      final unreachable = workflow();
      unreachable['states'] = [
        ...(unreachable['states'] as List),
        {'id': 'orphan', 'label': 'Orphan', 'terminal': true},
      ];
      w2Contract(
        () => WorkflowDefinition.fromJson(unreachable),
        code: 'INVALID_WORKFLOW',
      );

      final invalidTarget = workflow(to: 'missing');
      w2Contract(
        () => WorkflowDefinition.fromJson(invalidTarget),
        code: 'INVALID_WORKFLOW',
      );

      final terminalEdge = workflow();
      (terminalEdge['transitions'] as List).add({
        'id': 'leave_approved',
        'from': 'approved',
        'to': 'draft',
        'roles': ['invoice_admin'],
      });
      w2Contract(
        () => WorkflowDefinition.fromJson(terminalEdge),
        code: 'INVALID_WORKFLOW',
      );
    },
  );

  await cases.run(
    'S076-CORE03',
    'S076',
    'Invalid roles, duplicate IDs and executable keys fail closed',
    () {
      final noRole = workflow();
      ((noRole['transitions'] as List).first as Map)['roles'] = <String>[];
      w2Contract(
        () => WorkflowDefinition.fromJson(noRole),
        code: 'INVALID_WORKFLOW',
      );

      final duplicate = workflow();
      ((duplicate['transitions'] as List).last as Map)['id'] = 'submit';
      w2Contract(
        () => WorkflowDefinition.fromJson(duplicate),
        code: 'INVALID_WORKFLOW',
      );

      final invalidActionGraphId = workflow();
      ((invalidActionGraphId['transitions'] as List)[1]
          as Map)['actionGraphId'] = 'INVALID GRAPH ID';
      w2Contract(
        () => WorkflowDefinition.fromJson(invalidActionGraphId),
        code: 'INVALID_WORKFLOW',
      );

      final invalidActionGraphVersion = workflow();
      ((invalidActionGraphVersion['transitions'] as List)[1]
          as Map)['actionGraphVersion'] = 0;
      w2Contract(
        () => WorkflowDefinition.fromJson(invalidActionGraphVersion),
        code: 'INVALID_WORKFLOW',
      );

      final executable = workflow();
      ((executable['transitions'] as List).first as Map)['script'] =
          'Process.Start()';
      w2Contract(
        () => WorkflowDefinition.fromJson(executable),
        code: 'INVALID_WORKFLOW',
      );
    },
  );

  await cases.run(
    'S076-CORE04',
    'S076',
    'New deployment version does not alter an in-flight version',
    () {
      final inFlight = WorkflowDefinition.fromJson(workflow(version: 1));
      final nextDeployment = WorkflowDefinition.fromJson(workflow(version: 2));

      w2Equal(inFlight.version, 1, 'The in-flight deployment version changed.');
      w2Equal(
        nextDeployment.version,
        2,
        'New deployment version was not retained.',
      );
      w2Equal(
        inFlight.toJson()['version'],
        1,
        'The old instance snapshot changed.',
      );
    },
  );

  await cases.run(
    'S076-CORE05',
    'S076',
    'Workflow instance references accept generated UUID identities',
    () {
      final reference = WorkflowInstanceReference(
        instanceId: '550e8400-e29b-41d4-a716-446655440001',
        workflowId: 'invoice_review',
        workflowVersion: 1,
        stateId: 'draft',
        revision: 1,
        moduleId: 'com.example.approval',
        docTypeName: 'Invoice',
        recordId: '550e8400-e29b-41d4-a716-446655440002',
        organizationId: 'org-1',
        companyId: 'company-1',
        branchId: 'branch-1',
      );
      reference.validate();
      w2Equal(
        WorkflowInstanceReference.fromJson(reference.toJson()).toJson(),
        reference.toJson(),
        'Workflow instance reference did not round trip generated UUID values.',
      );
    },
  );

  await cases.run(
    'S076-CORE06',
    'S076',
    'Legacy and partial action graph references are handled safely',
    () {
      final legacy = workflow();
      final legacyTransition = (legacy['transitions'] as List)[1] as Map;
      legacyTransition.remove('actionGraphId');
      legacyTransition.remove('actionGraphVersion');

      final parsedLegacy = WorkflowDefinition.fromJson(legacy);
      final transition = parsedLegacy.transition('accept')!;
      w2Equal(
        transition.actionGraphId,
        null,
        'Legacy workflow gained an action graph ID.',
      );
      w2Equal(
        transition.actionGraphVersion,
        null,
        'Legacy workflow gained an action graph version.',
      );
      final serializedLegacyTransition =
          (parsedLegacy.toJson()['transitions'] as List)[1] as Map;
      w2Expect(
        !serializedLegacyTransition.containsKey('actionGraphId') &&
            !serializedLegacyTransition.containsKey('actionGraphVersion'),
        'Legacy serialization unexpectedly added action graph metadata.',
      );

      final idOnly = workflow();
      ((idOnly['transitions'] as List)[1] as Map).remove('actionGraphVersion');
      w2Contract(
        () => WorkflowDefinition.fromJson(idOnly),
        code: 'INVALID_WORKFLOW',
      );

      final versionOnly = workflow();
      ((versionOnly['transitions'] as List)[1] as Map).remove('actionGraphId');
      w2Contract(
        () => WorkflowDefinition.fromJson(versionOnly),
        code: 'INVALID_WORKFLOW',
      );
    },
  );
}
