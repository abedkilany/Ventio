// S074 pure Core mapping contract cases. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';

const _module = 'com.example.mapping';

Map<String, dynamic> _field(
  String record,
  String name, {
  String? module,
  String? docType,
}) =>
    {
      'record': record,
      'moduleId': module ?? _module,
      'docType': docType ??
          switch (record) {
            'order' => 'Order',
            'customer' => 'Customer',
            _ => 'Invoice',
          },
      'field': name,
    };

Map<String, dynamic> _rule({
  String id = 'copy_title',
  String sourceField = 'title',
  String targetField = 'customer_title',
  String semantics = 'snapshot',
  String refresh = 'onReferenceSelection',
  String cardinality = 'one',
  String source = 'customer',
  String target = 'invoice',
}) =>
    {
      'id': id,
      'reference': _field('invoice', 'customer'),
      'source': _field(source, sourceField),
      'target': _field(target, targetField),
      'cardinality': cardinality,
      'semantics': semantics,
      'refresh': refresh,
    };

Map<String, dynamic> _definition({List<Map<String, dynamic>>? rules}) => {
      'id': 'copy_customer_details',
      'version': 1,
      'rules': rules ?? [_rule()],
    };

DataMappingResourceDefinition _resource(
  String alias,
  String docType,
  List<DataMappingFieldDefinition> fields,
) =>
    DataMappingResourceDefinition(
      recordAlias: alias,
      moduleId: _module,
      docTypeName: docType,
      fields: fields,
    );

DataMappingValidator _validator({
  bool sourceReadable = true,
  bool targetWritable = true,
  bool includeOrder = false,
  String sourceType = 'text',
  String targetType = 'text',
  List<DataMappingFieldDefinition>? extraFields,
}) =>
    DataMappingValidator([
      _resource('invoice', 'Invoice', [
        DataMappingFieldDefinition(
          name: 'customer',
          type: 'reference',
          readable: true,
          writable: false,
          relatedModuleId: _module,
          relatedDocTypeName: 'Customer',
        ),
        DataMappingFieldDefinition(
          name: 'customer_title',
          type: targetType,
          readable: true,
          writable: targetWritable,
        ),
        ...?extraFields,
      ]),
      _resource('customer', 'Customer', [
        DataMappingFieldDefinition(
          name: 'title',
          type: sourceType,
          readable: sourceReadable,
          writable: false,
        ),
        DataMappingFieldDefinition(
          name: 'id',
          type: 'text',
          readable: true,
          writable: false,
        ),
      ]),
      if (includeOrder)
        _resource('order', 'Order', [
          DataMappingFieldDefinition(
            name: 'customer',
            type: 'reference',
            readable: true,
            writable: true,
            relatedModuleId: _module,
            relatedDocTypeName: 'Customer',
          ),
          DataMappingFieldDefinition(
            name: 'customer_title',
            type: 'text',
            readable: true,
            writable: true,
          ),
        ]),
    ]);

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S074-CORE01',
    'S074',
    'selected reference resolves the declared source and typed scalar copy round-trips',
    () {
      final definition = DataMappingDefinition.fromJson(_definition());
      final plan = _validator().validate(definition);
      w2Equal(
        definition.toJson(),
        _definition(),
        'Mapping JSON should round-trip deterministically.',
      );
      w2Expect(
        plan.rules.single.valueType == BusinessRuleValueType.text,
        'Copy type must be explicit and validated.',
      );
      w2Expect(
        plan.rules.single.definition.reference.fieldName == 'customer',
        'Reference selection must be retained.',
      );
    },
  );

  await cases.run(
    'S074-CORE02',
    'S074',
    'missing source or target and mismatched reference target are rejected',
    () {
      final missingTarget = _validator();
      w2Contract(
        () => missingTarget.validate(
          DataMappingDefinition.fromJson(
            _definition(rules: [_rule(targetField: 'absent')]),
          ),
        ),
        code: 'INVALID_DATA_MAPPING',
      );

      final mismatch = _validator();
      final wrongReference = _definition();
      (wrongReference['rules'] as List<Map<String, dynamic>>)
          .single['reference'] = _field(
        'invoice',
        'customer',
        docType: 'Other',
      );
      w2Contract(
        () => mismatch.validate(DataMappingDefinition.fromJson(wrongReference)),
        code: 'INVALID_DATA_MAPPING',
      );

      final missingSource = _definition(rules: [_rule(sourceField: 'absent')]);
      w2Contract(
        () => _validator().validate(
          DataMappingDefinition.fromJson(missingSource),
        ),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );

  await cases.run(
    'S074-CORE03',
    'S074',
    'changed-source policies distinguish immutable snapshots from explicitly refreshed live copies',
    () {
      final snapshot = DataMappingDefinition.fromJson(_definition());
      final live = DataMappingDefinition.fromJson(
        _definition(
          rules: [_rule(semantics: 'live', refresh: 'onSourceChange')],
        ),
      );
      _validator().validate(snapshot);
      _validator().validate(live);
      w2Expect(
        snapshot.rules.single.semantics == DataMappingSemantics.snapshot &&
            snapshot.rules.single.refresh ==
                DataMappingRefresh.onReferenceSelection,
        'Snapshot contract must retain the value captured at reference selection.',
      );
      w2Expect(
        live.rules.single.semantics == DataMappingSemantics.live &&
            live.rules.single.refresh == DataMappingRefresh.onSourceChange,
        'Live contract must declare how source changes cause refresh.',
      );
      w2Contract(
        () => DataMappingDefinition.fromJson(
          _definition(
            rules: [_rule(semantics: 'live', refresh: 'onReferenceSelection')],
          ),
        ),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );

  await cases.run(
    'S074-CORE04',
    'S074',
    'null-capable scalar fields share an explicit type while incompatible types and cardinality fail closed',
    () {
      _validator().validate(DataMappingDefinition.fromJson(_definition()));
      w2Contract(
        () => _validator(
          sourceType: 'integer',
        ).validate(DataMappingDefinition.fromJson(_definition())),
        code: 'INVALID_DATA_MAPPING',
      );
      w2Contract(
        () => _validator().validate(
          DataMappingDefinition.fromJson(
            _definition(rules: [_rule(cardinality: 'many')]),
          ),
        ),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );

  await cases.run(
    'S074-CORE05',
    'S074',
    'protected source fields, protected targets, and unauthorized source projections cannot be copied',
    () {
      w2Contract(
        () => _validator(
          sourceReadable: false,
        ).validate(DataMappingDefinition.fromJson(_definition())),
        code: 'INVALID_DATA_MAPPING',
      );
      w2Contract(
        () => _validator(
          targetWritable: false,
        ).validate(DataMappingDefinition.fromJson(_definition())),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );

  await cases.run(
    'S074-CORE06',
    'S074',
    'dependency cycles and unknown or duplicate mapping fields are rejected',
    () {
      w2Contract(
        () => DataMappingDefinition.fromJson(
          _definition(
            rules: [
              _rule(
                id: 'a',
                sourceField: 'title',
                targetField: 'customer_title',
                source: 'customer',
                target: 'invoice',
              ),
              _rule(
                id: 'b',
                sourceField: 'customer_title',
                targetField: 'title',
                source: 'invoice',
                target: 'customer',
              ),
            ],
          ),
        ),
        code: 'INVALID_DATA_MAPPING',
      );

      final unknown = _definition()..['script'] = 'copy anything';
      w2Contract(
        () => DataMappingDefinition.fromJson(unknown),
        code: 'INVALID_DATA_MAPPING',
      );
      w2Contract(
        () => DataMappingDefinition.fromJson(
          _definition(rules: [_rule(), _rule()]),
        ),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );

  await cases.run(
    'S074-CORE07',
    'S074',
    'a selected reference cannot copy values into an unrelated target record alias',
    () {
      final crossAlias = _definition(rules: [_rule(target: 'order')]);
      w2Contract(
        () => _validator(
          includeOrder: true,
        ).validate(DataMappingDefinition.fromJson(crossAlias)),
        code: 'INVALID_DATA_MAPPING',
      );
    },
  );
}
