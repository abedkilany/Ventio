// S072 Core graph contract cases. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';

const _module = 'com.example.rules';
const _permission = 'extension.example.rules.write';

Map<String, dynamic> _field(String record, String name) => {
      'record': record,
      'moduleId': _module,
      'docType': record == 'invoice' ? 'Invoice' : 'Customer',
      'field': name,
    };

Map<String, dynamic> _literal(String type, Object? value) => {
      'literal': {'type': type, 'value': value},
    };

Map<String, dynamic> _setField(String field, Object value) => {
      'kind': 'setField',
      'target': _field('invoice', field),
      'value': value,
      'permission': _permission,
    };

Map<String, dynamic> _baseGraph({List<Map<String, dynamic>>? nodes}) => {
      'version': 1,
      'entry': nodes?.first['id'] ?? 'branch',
      'nodes': nodes ??
          [
            {
              'id': 'branch',
              'kind': 'branch',
              'condition': {
                'op': 'and',
                'args': [
                  _literal('boolean', true),
                  {
                    'op': 'not',
                    'args': [_literal('boolean', false)],
                  },
                ],
              },
              'whenTrue': 'set_approved',
              'whenFalse': 'message',
              'whenNull': 'end',
            },
            {
              'id': 'set_approved',
              'kind': 'action',
              'action': _setField('approved', _literal('boolean', true)),
              'next': 'message',
            },
            {
              'id': 'message',
              'kind': 'action',
              'action': {
                'kind': 'showMessage',
                'messageKey': 'rules.invoice.approved',
              },
              'next': 'end',
            },
            {'id': 'end', 'kind': 'end'},
          ],
    };

ConditionActionGraphValidator _validator() => ConditionActionGraphValidator([
      BusinessRuleResourceDefinition(
        recordAlias: 'invoice',
        moduleId: _module,
        docTypeName: 'Invoice',
        fields: [
          BusinessRuleFieldDefinition(
            name: 'approved',
            type: 'boolean',
            writable: true,
          ),
          BusinessRuleFieldDefinition(
            name: 'amount',
            type: 'decimal',
            writable: false,
          ),
          BusinessRuleFieldDefinition(
              name: 'title', type: 'text', writable: true),
        ],
      ),
      BusinessRuleResourceDefinition(
        recordAlias: 'customer',
        moduleId: _module,
        docTypeName: 'Customer',
        fields: [
          BusinessRuleFieldDefinition(
              name: 'title', type: 'text', writable: true),
          BusinessRuleFieldDefinition(
            name: 'active',
            type: 'boolean',
            writable: true,
          ),
        ],
      ),
    ]);

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S072-CORE01',
    'S072',
    'bounded branch graph round-trips with explicit true/false/null paths and ordered actions',
    () {
      final graph = ConditionActionGraph.fromJson(_baseGraph());
      _validator().validate(graph);
      w2Equal(
        graph.toJson(),
        ConditionActionGraph.fromJson(graph.toJson()).toJson(),
        'Graph JSON is deterministic.',
      );
      w2Equal(
          graph.nodes.first.nextNodeIds,
          [
            'set_approved',
            'message',
            'end',
          ],
          'All three branch targets are explicit.');
      w2Equal(
        graph.nodes
            .whereType<ConditionActionPerformNode>()
            .map((node) => node.action.toJson()['kind'])
            .toList(),
        ['setField', 'showMessage'],
        'Action order is declared by graph order.',
      );
    },
  );

  await cases.run(
    'S072-CORE02',
    'S072',
    'graph parser rejects cycles, unreachable nodes, unknown keys, and unsupported executable actions',
    () {
      final cycle = _baseGraph();
      (cycle['nodes'] as List<Map<String, dynamic>>)[0]['whenTrue'] = 'branch';
      w2Contract(
        () => ConditionActionGraph.fromJson(cycle),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );

      final unreachable = _baseGraph();
      (unreachable['nodes'] as List<Map<String, dynamic>>).add({
        'id': 'orphan',
        'kind': 'end',
      });
      w2Contract(
        () => ConditionActionGraph.fromJson(unreachable),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );

      final extraKey = _baseGraph()..['unexpected'] = true;
      w2Contract(
        () => ConditionActionGraph.fromJson(extraKey),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );

      final unsafe = _baseGraph();
      (unsafe['nodes'] as List<Map<String, dynamic>>)[1]['action'] = {
        'kind': 'runScript',
        'source': 'x',
      };
      w2Contract(
        () => ConditionActionGraph.fromJson(unsafe),
        code: 'UNSAFE_CONDITION_ACTION',
      );
    },
  );

  await cases.run(
    'S072-CORE03',
    'S072',
    'typed validation accepts explicit create/update targets and rejects wrong types or protected fields',
    () {
      final createGraph = ConditionActionGraph.fromJson(
        _baseGraph(
          nodes: [
            {
              'id': 'create',
              'kind': 'action',
              'action': {
                'kind': 'createRecord',
                'target': {
                  'record': 'customer',
                  'moduleId': _module,
                  'docType': 'Customer',
                },
                'assignments': [
                  {
                    'field': _field('customer', 'title'),
                    'value': _literal('text', 'Acme'),
                  },
                ],
                'permission': _permission,
              },
              'next': 'update',
            },
            {
              'id': 'update',
              'kind': 'action',
              'action': {
                'kind': 'updateRecord',
                'target': {
                  'record': 'invoice',
                  'moduleId': _module,
                  'docType': 'Invoice',
                },
                'recordId': _literal('reference', 'invoice-id'),
                'assignments': [
                  {
                    'field': _field('invoice', 'approved'),
                    'value': _literal('boolean', true),
                  },
                ],
                'permission': _permission,
              },
              'next': 'end',
            },
            {'id': 'end', 'kind': 'end'},
          ],
        ),
      );
      _validator().validate(createGraph);

      final invalid = _baseGraph();
      ((invalid['nodes'] as List<Map<String, dynamic>>)[1]['action']
          as Map<String, dynamic>)['value'] = _literal(
        'text',
        'wrong type',
      );
      w2Contract(
        () => _validator().validate(ConditionActionGraph.fromJson(invalid)),
      );

      final protected = _baseGraph();
      (protected['nodes'] as List<Map<String, dynamic>>)[1]['action'] =
          _setField('amount', _literal('decimal', 12));
      w2Contract(
        () => _validator().validate(ConditionActionGraph.fromJson(protected)),
      );

      final unknownTarget = ConditionActionGraph.fromJson(
        _baseGraph(
          nodes: [
            {
              'id': 'create',
              'kind': 'action',
              'action': {
                'kind': 'createRecord',
                'target': {
                  'record': 'unknown',
                  'moduleId': _module,
                  'docType': 'Customer',
                },
                'assignments': [
                  {
                    'field': _field('customer', 'title'),
                    'value': _literal('text', 'Acme'),
                  },
                ],
                'permission': _permission,
              },
              'next': 'end',
            },
            {'id': 'end', 'kind': 'end'},
          ],
        ),
      );
      w2Contract(
        () => _validator().validate(unknownTarget),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );
    },
  );

  await cases.run(
    'S072-CORE04',
    'S072',
    'operation and assignment budgets reject oversized plans deterministically',
    () {
      final tooManyAssignments = _baseGraph(
        nodes: [
          {
            'id': 'create',
            'kind': 'action',
            'action': {
              'kind': 'createRecord',
              'target': {
                'record': 'customer',
                'moduleId': _module,
                'docType': 'Customer',
              },
              'assignments': List.generate(
                33,
                (index) => {
                  'field': _field(
                    'customer',
                    index.isEven ? 'title' : 'active',
                  ),
                  'value': index.isEven
                      ? _literal('text', 'x')
                      : _literal('boolean', true),
                },
              ),
              'permission': _permission,
            },
            'next': 'end',
          },
          {'id': 'end', 'kind': 'end'},
        ],
      );
      w2Contract(
        () => ConditionActionGraph.fromJson(tooManyAssignments),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );

      final tooManyOperations = <Map<String, dynamic>>[];
      for (var index = 0; index < 32; index++) {
        tooManyOperations.add({
          'id': 'action_$index',
          'kind': 'action',
          'action': {
            'kind': 'createRecord',
            'target': {
              'record': 'customer',
              'moduleId': _module,
              'docType': 'Customer',
            },
            'assignments': [
              {
                'field': _field('customer', 'title'),
                'value': _literal('text', 'x'),
              },
              {
                'field': _field('customer', 'active'),
                'value': _literal('boolean', true),
              },
            ],
            'permission': _permission,
          },
          'next': index == 31 ? 'end' : 'action_${index + 1}',
        });
      }
      tooManyOperations.add({'id': 'end', 'kind': 'end'});
      w2Contract(
        () => ConditionActionGraph.fromJson({
          'version': 1,
          'entry': 'action_0',
          'nodes': tooManyOperations,
        }),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );
    },
  );

  await cases.run(
    'S072-CORE05',
    'S072',
    'message actions accept stable keys only and reject arbitrary text payloads',
    () {
      final valid = ConditionActionGraph.fromJson(_baseGraph());
      w2Equal(
        valid.nodes
            .whereType<ConditionActionPerformNode>()
            .last
            .action
            .toJson(),
        {'kind': 'showMessage', 'messageKey': 'rules.invoice.approved'},
        'Only a stable message key is carried.',
      );
      final invalid = _baseGraph();
      (invalid['nodes'] as List<Map<String, dynamic>>)[2]['action'] = {
        'kind': 'showMessage',
        'messageKey': 'Approval complete',
      };
      w2Contract(
        () => ConditionActionGraph.fromJson(invalid),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );
    },
  );

  await cases.run(
    'S072-CORE06',
    'S072',
    'duplicate physical field targets within one record action are rejected',
    () {
      final duplicateTarget = ConditionActionGraph.fromJson(
        _baseGraph(
          nodes: [
            {
              'id': 'branch',
              'kind': 'action',
              'action': {
                'kind': 'createRecord',
                'target': {
                  'record': 'customer',
                  'moduleId': _module,
                  'docType': 'Customer',
                },
                'assignments': [
                  {
                    'field': _field('customer', 'title'),
                    'value': _literal('text', 'Acme'),
                  },
                  {
                    'field': _field('customer', 'title'),
                    'value': _literal('text', 'Acme Incorporated'),
                  },
                ],
                'permission': _permission,
              },
              'next': 'end',
            },
            {'id': 'end', 'kind': 'end'},
          ],
        ),
      );

      w2Contract(
        () => _validator().validate(duplicateTarget),
        code: 'INVALID_CONDITION_ACTION_GRAPH',
      );
    },
  );
}
