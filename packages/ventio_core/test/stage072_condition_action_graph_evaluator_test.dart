// S072 pure Core graph evaluator cases. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';

const _module = 'com.example.rules';

Map<String, dynamic> _field(String alias, String name) => {
      'record': alias,
      'moduleId': _module,
      'docType': alias == 'invoice' ? 'Invoice' : 'Customer',
      'field': name,
    };

Map<String, dynamic> _literal(String type, Object? value) => {
      'literal': {'type': type, 'value': value},
    };

Map<String, dynamic> _messageAction(String key) => {
      'kind': 'showMessage',
      'messageKey': key,
    };

Map<String, dynamic> _graph() => {
      'version': 1,
      'entry': 'root',
      'nodes': [
        {
          'id': 'root',
          'kind': 'branch',
          'condition': {'field': _field('invoice', 'active')},
          'whenTrue': 'first',
          'whenFalse': 'root_false',
          'whenNull': 'root_null',
        },
        {
          'id': 'first',
          'kind': 'action',
          'action': _messageAction('rules.invoice.first'),
          'next': 'nested',
        },
        {
          'id': 'nested',
          'kind': 'branch',
          'condition': {
            'op': 'gte',
            'args': [
              {'field': _field('invoice', 'amount')},
              _literal('integer', 5),
            ],
          },
          'whenTrue': 'nested_true',
          'whenFalse': 'nested_false',
          'whenNull': 'nested_null',
        },
        {
          'id': 'nested_true',
          'kind': 'action',
          'action': _messageAction('rules.invoice.nested_true'),
          'next': 'end',
        },
        {
          'id': 'nested_false',
          'kind': 'action',
          'action': _messageAction('rules.invoice.nested_false'),
          'next': 'end',
        },
        {
          'id': 'nested_null',
          'kind': 'action',
          'action': _messageAction('rules.invoice.nested_null'),
          'next': 'end',
        },
        {
          'id': 'root_false',
          'kind': 'action',
          'action': _messageAction('rules.invoice.root_false'),
          'next': 'end',
        },
        {
          'id': 'root_null',
          'kind': 'action',
          'action': _messageAction('rules.invoice.root_null'),
          'next': 'end',
        },
        {'id': 'end', 'kind': 'end'},
      ],
    };

List<BusinessRuleFieldDefinition> _invoiceFields() => [
      BusinessRuleFieldDefinition(
          name: 'active', type: 'boolean', writable: false),
      BusinessRuleFieldDefinition(
          name: 'amount', type: 'integer', writable: false),
    ];

ConditionActionGraphEvaluator _evaluator({
  List<BusinessRuleFieldDefinition>? fields,
}) =>
    ConditionActionGraphEvaluator([
      BusinessRuleResourceDefinition(
        recordAlias: 'invoice',
        moduleId: _module,
        docTypeName: 'Invoice',
        fields: fields ?? _invoiceFields(),
      ),
    ]);

ConditionActionGraph _parsedGraph() => ConditionActionGraph.fromJson(_graph());

Map<String, Map<String, Object?>> _snapshots({
  required Object? active,
  required Object? amount,
}) =>
    {
      'invoice': {'active': active, 'amount': amount},
    };

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S072-EVAL01',
    'S072',
    'nested branches return only the selected action nodes in path order',
    () {
      final result = _evaluator().evaluate(
        graph: _parsedGraph(),
        snapshotsByAlias: _snapshots(active: true, amount: 5),
      );
      w2Equal(
          result.visitedNodeIds,
          [
            'root',
            'first',
            'nested',
            'nested_true',
            'end',
          ],
          'Nested true routing is deterministic.');
      w2Equal(
        result.actionNodes.map((node) => node.id).toList(),
        ['first', 'nested_true'],
        'Action nodes are returned in selected path order.',
      );
      w2Equal(result.terminalNodeId, 'end', 'The selected path terminates.');
    },
  );

  await cases.run(
    'S072-EVAL02',
    'S072',
    'true false and null conditions select their declared edges',
    () {
      final evaluator = _evaluator();
      final graph = _parsedGraph();
      final trueResult = evaluator.evaluate(
        graph: graph,
        snapshotsByAlias: _snapshots(active: true, amount: 0),
      );
      final falseResult = evaluator.evaluate(
        graph: graph,
        snapshotsByAlias: _snapshots(active: false, amount: 10),
      );
      final nullResult = evaluator.evaluate(
        graph: graph,
        snapshotsByAlias: _snapshots(active: null, amount: 10),
      );
      final nestedNullResult = evaluator.evaluate(
        graph: graph,
        snapshotsByAlias: _snapshots(active: true, amount: null),
      );
      w2Equal(
        trueResult.actionNodes.map((node) => node.id).toList(),
        ['first', 'nested_false'],
        'True selects whenTrue and continues into the nested false edge.',
      );
      w2Equal(
        falseResult.actionNodes.map((node) => node.id).toList(),
        ['root_false'],
        'False selects whenFalse.',
      );
      w2Equal(
        nullResult.actionNodes.map((node) => node.id).toList(),
        ['root_null'],
        'A nullable boolean selects whenNull.',
      );
      w2Equal(
        nestedNullResult.actionNodes.map((node) => node.id).toList(),
        ['first', 'nested_null'],
        'A nested null comparison selects that branch null edge.',
      );
    },
  );

  await cases.run(
    'S072-EVAL03',
    'S072',
    'missing or type-invalid branch snapshot data fails closed',
    () {
      final evaluator = _evaluator();
      final graph = _parsedGraph();
      w2Contract(
        () => evaluator.evaluate(
          graph: graph,
          snapshotsByAlias: const {
            'invoice': {'amount': 10},
          },
        ),
        code: 'INVALID_CONDITION_ACTION_EVALUATION',
      );
      w2Contract(
        () => evaluator.evaluate(
          graph: graph,
          snapshotsByAlias: _snapshots(active: 'true', amount: 10),
        ),
        code: 'INVALID_CONDITION_ACTION_EVALUATION',
      );
      w2Contract(
        () => evaluator.evaluate(
          graph: graph,
          snapshotsByAlias: const {
            'invoice': {'active': true, 'undeclared': 'x'},
          },
        ),
        code: 'INVALID_CONDITION_ACTION_EVALUATION',
      );
    },
  );

  await cases.run(
    'S072-EVAL04',
    'S072',
    'reevaluation with changed schema rejects stale graph fields and types',
    () {
      final graph = _parsedGraph();
      final snapshots = _snapshots(active: true, amount: 10);
      final original = _evaluator().evaluate(
        graph: graph,
        snapshotsByAlias: snapshots,
      );
      w2Equal(
        original.actionNodes.map((node) => node.id).toList(),
        ['first', 'nested_true'],
        'The graph evaluates against its original resource schema.',
      );

      final missingFieldSchema = _evaluator(
        fields: [
          BusinessRuleFieldDefinition(
            name: 'amount',
            type: 'integer',
            writable: false,
          ),
        ],
      );
      w2Contract(
        () => missingFieldSchema.evaluate(
          graph: graph,
          snapshotsByAlias: snapshots,
        ),
        code: 'INVALID_BUSINESS_RULE',
      );

      final changedTypeSchema = _evaluator(
        fields: [
          BusinessRuleFieldDefinition(
            name: 'active',
            type: 'text',
            writable: false,
          ),
          BusinessRuleFieldDefinition(
            name: 'amount',
            type: 'integer',
            writable: false,
          ),
        ],
      );
      w2Contract(
        () => changedTypeSchema.evaluate(
          graph: graph,
          snapshotsByAlias: snapshots,
        ),
        code: 'INVALID_BUSINESS_RULE',
      );
    },
  );

  await cases.run(
    'S072-EVAL05',
    'S072',
    'oversized graph is rejected before evaluator budget is reachable',
    () {
      final oversized = <String, dynamic>{
        'version': 1,
        'entry': 'end_0',
        'nodes': [
          for (var index = 0; index <= maxConditionActionGraphNodes; index++)
            {'id': 'end_$index', 'kind': 'end'},
        ],
      };
      // The public graph constructor enforces the same 128-node visit bound
      // before an immutable ConditionActionGraph can reach the evaluator.
      w2Contract(
        () => _evaluator().evaluate(
          graph: ConditionActionGraph.fromJson(oversized),
          snapshotsByAlias: const {},
        ),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );
    },
  );
}
