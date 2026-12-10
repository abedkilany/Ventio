// S071 typed business rule contract tests. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';

const _module = 'com.example.rules';
const _rulePermission = 'extension.example.rules.approve';

Map<String, dynamic> _field(
  String alias,
  String name, {
  String? docType,
  String moduleId = _module,
}) =>
    {
      'record': alias,
      'moduleId': moduleId,
      'docType': docType ?? (alias == 'customer' ? 'Customer' : 'Invoice'),
      'field': name,
    };

Map<String, dynamic> _literal(String type, Object? value) => {
      'literal': {'type': type, 'value': value},
    };

Map<String, dynamic> _eq(Object left, Object right) => {
      'op': 'eq',
      'args': [left, right],
    };

BusinessRuleValidator _validator() => BusinessRuleValidator([
      BusinessRuleResourceDefinition(
        recordAlias: 'invoice',
        moduleId: _module,
        docTypeName: 'Invoice',
        fields: [
          BusinessRuleFieldDefinition(
            name: 'amount',
            type: 'decimal',
            writable: false,
          ),
          BusinessRuleFieldDefinition(
            name: 'state',
            type: 'enum',
            writable: true,
            enumValues: const ['draft', 'approved'],
          ),
          BusinessRuleFieldDefinition(
            name: 'approved',
            type: 'boolean',
            writable: true,
          ),
          BusinessRuleFieldDefinition(
            name: 'summary',
            type: 'text',
            writable: false,
          ),
        ],
      ),
      BusinessRuleResourceDefinition(
        recordAlias: 'customer',
        moduleId: _module,
        docTypeName: 'Customer',
        fields: [
          BusinessRuleFieldDefinition(
            name: 'active',
            type: 'boolean',
            writable: false,
          ),
        ],
      ),
    ]);

Map<String, dynamic> _program({
  Object? condition,
  List<Map<String, dynamic>>? operations,
}) =>
    {
      'id': 'approve_invoice',
      'version': 1,
      'condition': condition ??
          {
            'op': 'and',
            'args': [
              {
                'op': 'gte',
                'args': [
                  {'field': _field('invoice', 'amount')},
                  _literal('decimal', 100.0),
                ],
              },
              _eq({
                'field': _field('customer', 'active'),
              }, _literal('boolean', true)),
            ],
          },
      'operations': operations ??
          [
            {
              'kind': 'assert',
              'condition': _eq({
                'field': _field('invoice', 'state'),
              }, _literal('enum', 'draft')),
              'errorCode': 'invoice_not_draft',
            },
            {
              'kind': 'setField',
              'target': _field('invoice', 'approved'),
              'value': _literal('boolean', true),
              'permission': _rulePermission,
            },
          ],
    };

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S071-CORE01',
    'S071',
    'Typed rule parses, round-trips and produces an ordered cross-record plan',
    () {
      final definition = BusinessRuleDefinition.fromJson(_program());
      w2Equal(
        definition.toJson(),
        _program(),
        'Rule serialization changed its declared structure',
      );
      final plan = _validator().validate(definition);
      w2Expect(
        plan.ruleId == 'approve_invoice',
        'Validated rule identity lost',
      );
      w2Expect(
        plan.condition.valueType == BusinessRuleValueType.boolean,
        'Cross-record condition was not typed as boolean',
      );
      w2Expect(plan.operations.length == 2, 'Operation order or count changed');
      w2Expect(
        plan.operations.first is TypedBusinessRuleAssert &&
            plan.operations.last is TypedBusinessRuleSetField,
        'Validated operation order was not deterministic',
      );
      final update = plan.operations.last as TypedBusinessRuleSetField;
      w2Expect(
        update.permission == _rulePermission,
        'Write permission was lost',
      );
      w2Expect(
        update.target.recordAlias == 'invoice' &&
            update.target.fieldName == 'approved',
        'Typed plan target was not preserved',
      );
    },
  );

  await cases.run(
    'S071-CORE02',
    'S071',
    'Unknown properties, operators and unsafe operation kinds are rejected',
    () {
      final unknownProperty = _program()..['runtimeScript'] = 'do anything';
      w2Contract(
        () => BusinessRuleDefinition.fromJson(unknownProperty),
        code: 'INVALID_BUSINESS_RULE',
      );
      final unknownOperator = _program(
        condition: {'op': 'executeSql', 'args': []},
      );
      w2Contract(
        () => BusinessRuleDefinition.fromJson(unknownOperator),
        code: 'INVALID_BUSINESS_RULE',
      );
      final unsafeOperation = _program(
        operations: [
          {'kind': 'rawSql', 'sql': 'update records'},
        ],
      );
      w2Contract(
        () => BusinessRuleDefinition.fromJson(unsafeOperation),
        code: 'UNSAFE_BUSINESS_RULE_OPERATION',
      );
    },
  );

  await cases.run(
    'S071-CORE03',
    'S071',
    'Field resolution, operand typing and protected writes fail closed',
    () {
      final unboundField = _program(
        condition: _eq({
          'field': _field('missing', 'active'),
        }, _literal('boolean', true)),
      );
      w2Contract(
        () => _validator().validate(
          BusinessRuleDefinition.fromJson(unboundField),
        ),
        code: 'INVALID_BUSINESS_RULE',
      );
      final wrongTypes = _program(
        condition: _eq({
          'field': _field('invoice', 'amount'),
        }, _literal('text', '100')),
      );
      w2Contract(
        () =>
            _validator().validate(BusinessRuleDefinition.fromJson(wrongTypes)),
        code: 'INVALID_BUSINESS_RULE',
      );
      final protectedTarget = _program(
        operations: [
          {
            'kind': 'setField',
            'target': _field('invoice', 'summary'),
            'value': _literal('text', 'approved'),
            'permission': _rulePermission,
          },
        ],
      );
      w2Contract(
        () => _validator().validate(
          BusinessRuleDefinition.fromJson(protectedTarget),
        ),
        code: 'INVALID_BUSINESS_RULE',
      );
      final badPermission = _program(
        operations: [
          {
            'kind': 'setField',
            'target': _field('invoice', 'approved'),
            'value': _literal('boolean', true),
            'permission': 'platform.records.update',
          },
        ],
      );
      w2Contract(
        () => _validator().validate(
          BusinessRuleDefinition.fromJson(badPermission),
        ),
        code: 'INVALID_BUSINESS_RULE',
      );
    },
  );

  await cases.run(
    'S071-CORE04',
    'S071',
    'Expression depth, total nodes, operation count and resource count are bounded',
    () {
      Object deep = _literal('boolean', true);
      for (var i = 0; i < maxBusinessRuleExpressionDepth + 1; i++) {
        deep = {
          'op': 'not',
          'args': [deep],
        };
      }
      w2Contract(
        () => BusinessRuleDefinition.fromJson(_program(condition: deep)),
        code: 'INVALID_BUSINESS_RULE',
      );

      final wide = {
        'op': 'and',
        'args': List.generate(
          16,
          (_) => {
            'op': 'and',
            'args': List.generate(16, (_) => _literal('boolean', true)),
          },
        ),
      };
      w2Contract(
        () => BusinessRuleDefinition.fromJson(_program(condition: wide)),
        code: 'INVALID_BUSINESS_RULE',
      );

      final tooManyOperations = List.generate(
        maxBusinessRuleOperations + 1,
        (_) => <String, dynamic>{
          'kind': 'assert',
          'condition': _literal('boolean', true),
          'errorCode': 'rule_check_failed',
        },
      );
      w2Contract(
        () => BusinessRuleDefinition.fromJson(
          _program(operations: tooManyOperations),
        ),
        code: 'INVALID_BUSINESS_RULE',
      );

      final resources = List.generate(
        maxBusinessRuleResources + 1,
        (index) => BusinessRuleResourceDefinition(
          recordAlias: 'record_$index',
          moduleId: _module,
          docTypeName: 'Invoice',
          fields: [
            BusinessRuleFieldDefinition(
              name: 'approved',
              type: 'boolean',
              writable: true,
            ),
          ],
        ),
      );
      w2Contract(
        () => BusinessRuleValidator(resources),
        code: 'INVALID_BUSINESS_RULE',
      );
    },
  );

  await cases.run(
    'S071-CORE05',
    'S071',
    'Enum assignments must stay inside the target enum domain',
    () {
      final invalidEnum = _program(
        operations: [
          {
            'kind': 'setField',
            'target': _field('invoice', 'state'),
            'value': _literal('enum', 'cancelled'),
            'permission': _rulePermission,
          },
        ],
      );
      w2Contract(
        () =>
            _validator().validate(BusinessRuleDefinition.fromJson(invalidEnum)),
        code: 'INVALID_BUSINESS_RULE',
      );
    },
  );
}
