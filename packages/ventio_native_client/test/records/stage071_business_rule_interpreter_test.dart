// S071 Native evaluator source cases. Authored, NOT_RUN under D-W02-003.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/records/local_business_rule_interpreter.dart';

const _moduleId = 'com.example.s071_rules';
const _interpreter = LocalBusinessRuleInterpreter();

BusinessRuleFieldReference _field(String name, {String alias = 'asset'}) =>
    BusinessRuleFieldReference(
      recordAlias: alias,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldName: name,
    );

BusinessRuleExpression _fieldExpr(String name, {String alias = 'asset'}) =>
    BusinessRuleFieldExpression(_field(name, alias: alias));

BusinessRuleExpression _literal(BusinessRuleValueType type, Object? value) =>
    BusinessRuleLiteralExpression(type, value);

BusinessRuleExpression _call(
  BusinessRuleOperator operator,
  List<BusinessRuleExpression> arguments,
) => BusinessRuleCallExpression(operator, arguments);

BusinessRuleResourceDefinition _assetResource({
  String alias = 'asset',
}) => BusinessRuleResourceDefinition(
  recordAlias: alias,
  moduleId: _moduleId,
  docTypeName: 'Asset',
  fields: [
    BusinessRuleFieldDefinition(name: 'name', type: 'text', writable: true),
    BusinessRuleFieldDefinition(
      name: 'amount',
      type: 'integer',
      writable: true,
    ),
    BusinessRuleFieldDefinition(
      name: 'active',
      type: 'boolean',
      writable: false,
    ),
    BusinessRuleFieldDefinition(name: 'maybe', type: 'text', writable: true),
    BusinessRuleFieldDefinition(
      name: 'occurredAt',
      type: 'datetime',
      writable: false,
    ),
    BusinessRuleFieldDefinition(name: 'dueDate', type: 'date', writable: false),
  ],
);

BusinessRuleOperation _passAssertion() => BusinessRuleAssertOperation(
  _literal(BusinessRuleValueType.boolean, true),
  'assertion_passed',
);

TypedBusinessRuleOperation _passTypedAssertion() =>
    const TypedBusinessRuleAssert(
      TypedBusinessRuleExpression(
        valueType: BusinessRuleValueType.boolean,
        node: BusinessRuleLiteralExpression(
          BusinessRuleValueType.boolean,
          true,
        ),
        literal: true,
      ),
      'assertion_passed',
    );

ValidatedBusinessRulePlan _plan(
  BusinessRuleExpression condition, {
  List<BusinessRuleOperation>? operations,
  List<BusinessRuleResourceDefinition>? resources,
}) {
  final definition = BusinessRuleDefinition(
    id: 's071_rule',
    version: 1,
    condition: condition,
    operations: operations ?? [_passAssertion()],
  );
  return BusinessRuleValidator(
    resources ?? [_assetResource()],
  ).validate(definition);
}

const _snapshot = <String, Map<String, dynamic>>{
  'asset': {
    'name': 'Ventio equipment',
    'amount': 4,
    'active': true,
    'maybe': 'present',
    'occurredAt': '2026-06-01T12:00:00-05:00',
    'dueDate': '2026-06-02',
  },
};

void main() {
  test(
    'S071-NATIVE-EVAL01 evaluates typed boolean logic and scalar operators',
    () {
      final condition = _call(BusinessRuleOperator.and, [
        _call(BusinessRuleOperator.greaterThan, [
          _fieldExpr('amount'),
          _literal(BusinessRuleValueType.integer, 2),
        ]),
        _call(BusinessRuleOperator.contains, [
          _fieldExpr('name'),
          _literal(BusinessRuleValueType.text, 'equipment'),
        ]),
        _call(BusinessRuleOperator.not, [
          _call(BusinessRuleOperator.isNull, [_fieldExpr('maybe')]),
        ]),
        _call(BusinessRuleOperator.or, [
          _call(BusinessRuleOperator.equal, [
            _fieldExpr('active'),
            _literal(BusinessRuleValueType.boolean, true),
          ]),
          _call(BusinessRuleOperator.lessThan, [
            _fieldExpr('amount'),
            _literal(BusinessRuleValueType.integer, 0),
          ]),
        ]),
        _call(BusinessRuleOperator.lessThanOrEqual, [
          _fieldExpr('amount'),
          _literal(BusinessRuleValueType.integer, 4),
        ]),
      ]);
      final result = _interpreter.evaluate(_plan(condition), _snapshot);

      expect(result.conditionMatched, isTrue);
      expect(result.patchesByAlias, isEmpty);
    },
  );

  test('S071-NATIVE-EVAL02 false top-level condition skips every effect', () {
    final plan = _plan(
      _call(BusinessRuleOperator.equal, [
        _fieldExpr('amount'),
        _literal(BusinessRuleValueType.integer, 0),
      ]),
      operations: [
        BusinessRuleSetFieldOperation(
          target: _field('amount'),
          value: _literal(BusinessRuleValueType.integer, 99),
          permission: 'extension.com_example_s071_rules.asset.update',
        ),
      ],
    );

    final result = _interpreter.evaluate(plan, _snapshot);
    expect(result.conditionMatched, isFalse);
    expect(result.patchesByAlias, isEmpty);
  });

  test(
    'S071-NATIVE-EVAL03 ordered assertions and setField compose deterministically',
    () {
      final plan = _plan(
        _literal(BusinessRuleValueType.boolean, true),
        operations: [
          BusinessRuleAssertOperation(
            _call(BusinessRuleOperator.equal, [
              _fieldExpr('amount'),
              _literal(BusinessRuleValueType.integer, 4),
            ]),
            'original_amount_required',
          ),
          BusinessRuleSetFieldOperation(
            target: _field('amount'),
            value: _literal(BusinessRuleValueType.integer, 6),
            permission: 'extension.com_example_s071_rules.asset.update',
          ),
          BusinessRuleAssertOperation(
            _call(BusinessRuleOperator.equal, [
              _fieldExpr('name'),
              _literal(BusinessRuleValueType.text, 'Ventio equipment'),
            ]),
            'original_name_required',
          ),
          BusinessRuleSetFieldOperation(
            target: _field('amount'),
            value: _literal(BusinessRuleValueType.integer, 7),
            permission: 'extension.com_example_s071_rules.asset.update',
          ),
          BusinessRuleSetFieldOperation(
            target: _field('name'),
            value: _literal(BusinessRuleValueType.text, 'Updated'),
            permission: 'extension.com_example_s071_rules.asset.update',
          ),
        ],
      );

      final result = _interpreter.evaluate(plan, _snapshot);
      expect(result.conditionMatched, isTrue);
      expect(result.patchesByAlias, {
        'asset': {'amount': 7, 'name': 'Updated'},
      });
    },
  );

  test(
    'S071-NATIVE-EVAL04 failed assertion exposes code and no patch result',
    () {
      final plan = _plan(
        _literal(BusinessRuleValueType.boolean, true),
        operations: [
          BusinessRuleSetFieldOperation(
            target: _field('amount'),
            value: _literal(BusinessRuleValueType.integer, 77),
            permission: 'extension.com_example_s071_rules.asset.update',
          ),
          BusinessRuleAssertOperation(
            _literal(BusinessRuleValueType.boolean, false),
            'amount_must_remain_unchanged',
          ),
        ],
      );

      expect(
        () => _interpreter.evaluate(plan, _snapshot),
        throwsA(
          isA<LocalBusinessRuleEvaluationException>().having(
            (error) => error.code,
            'code',
            'amount_must_remain_unchanged',
          ),
        ),
      );
    },
  );

  test('S071-NATIVE-EVAL05 isNull and nullable equality are deterministic', () {
    final snapshots = <String, Map<String, dynamic>>{
      'asset': {..._snapshot['asset']!, 'maybe': null},
    };
    final plan = _plan(
      _call(BusinessRuleOperator.and, [
        _call(BusinessRuleOperator.isNull, [_fieldExpr('maybe')]),
        _call(BusinessRuleOperator.equal, [
          _fieldExpr('maybe'),
          _literal(BusinessRuleValueType.text, 'no value'),
        ]),
      ]),
    );

    final result = _interpreter.evaluate(plan, snapshots);
    expect(result.conditionMatched, isFalse);
    expect(result.patchesByAlias, isEmpty);
  });

  test('S071-NATIVE-EVAL06 missing and type-invalid snapshots fail closed', () {
    final plan = _plan(
      _call(BusinessRuleOperator.greaterThan, [
        _fieldExpr('amount'),
        _literal(BusinessRuleValueType.integer, 1),
      ]),
    );

    expect(
      () => _interpreter.evaluate(plan, const {
        'asset': {'name': 'missing amount'},
      }),
      throwsA(isA<LocalBusinessRuleEvaluationException>()),
    );
    expect(
      () => _interpreter.evaluate(plan, const {
        'asset': {'amount': 'four'},
      }),
      throwsA(isA<LocalBusinessRuleEvaluationException>()),
    );
    final datePlan = _plan(
      _call(BusinessRuleOperator.isNull, [_fieldExpr('dueDate')]),
    );
    expect(
      () => _interpreter.evaluate(datePlan, const {
        'asset': {'dueDate': '2026-02-30'},
      }),
      throwsA(isA<LocalBusinessRuleEvaluationException>()),
    );
  });

  test('S071-NATIVE-EVAL07 datetime comparisons use equivalent instants', () {
    final plan = _plan(
      _call(BusinessRuleOperator.equal, [
        _fieldExpr('occurredAt'),
        _literal(BusinessRuleValueType.datetime, '2026-06-01T17:00:00Z'),
      ]),
    );

    expect(_interpreter.evaluate(plan, _snapshot).conditionMatched, isTrue);
  });

  test('S071-NATIVE-EVAL08 deterministic replay returns immutable patches', () {
    final plan = _plan(
      _literal(BusinessRuleValueType.boolean, true),
      operations: [
        BusinessRuleSetFieldOperation(
          target: _field('name'),
          value: _literal(BusinessRuleValueType.text, 'Replayed'),
          permission: 'extension.com_example_s071_rules.asset.update',
        ),
        BusinessRuleSetFieldOperation(
          target: _field('amount', alias: 'secondary'),
          value: _literal(BusinessRuleValueType.integer, 12),
          permission: 'extension.com_example_s071_rules.asset.update',
        ),
        BusinessRuleSetFieldOperation(
          target: _field('amount'),
          value: _literal(BusinessRuleValueType.integer, 10),
          permission: 'extension.com_example_s071_rules.asset.update',
        ),
      ],
      resources: [
        _assetResource(),
        _assetResource(alias: 'secondary'),
      ],
    );

    final snapshots = <String, Map<String, dynamic>>{
      ..._snapshot,
      'secondary': {..._snapshot['asset']!, 'amount': 8},
    };
    final first = _interpreter.evaluate(plan, snapshots);
    final second = _interpreter.evaluate(plan, snapshots);
    expect(first.patchesByAlias, second.patchesByAlias);
    expect(first.patchesByAlias.keys.toList(), ['asset', 'secondary']);
    expect(first.patchesByAlias['asset']!.keys.toList(), ['name', 'amount']);
    expect(first.patchesByAlias['secondary'], {'amount': 12});
    expect(
      () => first.patchesByAlias['asset']!['name'] = 'tampered',
      throwsUnsupportedError,
    );
  });

  test(
    'S071-NATIVE-EVAL09 expression and operation budgets reject forged plans',
    () {
      var expression = const TypedBusinessRuleExpression(
        valueType: BusinessRuleValueType.boolean,
        node: BusinessRuleLiteralExpression(
          BusinessRuleValueType.boolean,
          true,
        ),
        literal: true,
      );
      for (var depth = 0; depth < maxBusinessRuleExpressionDepth; depth++) {
        expression = TypedBusinessRuleExpression(
          valueType: BusinessRuleValueType.boolean,
          node: BusinessRuleCallExpression(BusinessRuleOperator.not, [
            expression.node,
          ]),
          operator: BusinessRuleOperator.not,
          arguments: [expression],
        );
      }
      final deepPlan = ValidatedBusinessRulePlan(
        ruleId: 's071_rule',
        ruleVersion: 1,
        condition: expression,
        operations: [_passTypedAssertion()],
      );
      expect(
        () => _interpreter.evaluate(deepPlan, _snapshot),
        throwsA(isA<LocalBusinessRuleEvaluationException>()),
      );

      final tooManyOperations = ValidatedBusinessRulePlan(
        ruleId: 's071_rule',
        ruleVersion: 1,
        condition: const TypedBusinessRuleExpression(
          valueType: BusinessRuleValueType.boolean,
          node: BusinessRuleLiteralExpression(
            BusinessRuleValueType.boolean,
            true,
          ),
          literal: true,
        ),
        operations: List.generate(33, (_) => _passTypedAssertion()),
      );
      expect(
        () => _interpreter.evaluate(tooManyOperations, _snapshot),
        throwsA(isA<LocalBusinessRuleEvaluationException>()),
      );

      TypedBusinessRuleExpression booleanTree(int remainingDepth) {
        if (remainingDepth == 0) {
          return const TypedBusinessRuleExpression(
            valueType: BusinessRuleValueType.boolean,
            node: BusinessRuleLiteralExpression(
              BusinessRuleValueType.boolean,
              true,
            ),
            literal: true,
          );
        }
        final left = booleanTree(remainingDepth - 1);
        final right = booleanTree(remainingDepth - 1);
        final node = BusinessRuleCallExpression(BusinessRuleOperator.and, [
          left.node,
          right.node,
        ]);
        return TypedBusinessRuleExpression(
          valueType: BusinessRuleValueType.boolean,
          node: node,
          operator: BusinessRuleOperator.and,
          arguments: [left, right],
        );
      }

      final nodeOverflow = ValidatedBusinessRulePlan(
        ruleId: 's071_rule',
        ruleVersion: 1,
        condition: booleanTree(8),
        operations: [_passTypedAssertion()],
      );
      expect(
        () => _interpreter.evaluate(nodeOverflow, _snapshot),
        throwsA(isA<LocalBusinessRuleEvaluationException>()),
      );
    },
  );
}
