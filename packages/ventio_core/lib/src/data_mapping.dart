import 'business_rules.dart';
import 'contracts.dart';

const int maxDataMappingRules = 32;
const int maxDataMappingResources = 32;

final _mappingId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _mappingDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _mappingField = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');

/// Declarative, inert S074 mapping definition. This contract describes data
/// selection and copy policy only; Native must resolve rows and authorize each
/// current read/write under the active identity when it executes a mapping.
class DataMappingDefinition {
  DataMappingDefinition._({
    required this.id,
    required Iterable<DataMappingRule> rules,
  }) : rules = List.unmodifiable(rules) {
    if (!_mappingId.hasMatch(id) ||
        this.rules.isEmpty ||
        this.rules.length > maxDataMappingRules) {
      _invalidMapping('Mapping identity or rule count is invalid.');
    }
    final ruleIds = this.rules.map((rule) => rule.id).toSet();
    final targets = this.rules.map((rule) => _fieldKey(rule.target)).toSet();
    if (ruleIds.length != this.rules.length ||
        targets.length != this.rules.length) {
      _invalidMapping('Mapping rule IDs and target fields must be unique.');
    }
    _rejectDependencyCycles(this.rules);
  }

  final String id;
  final List<DataMappingRule> rules;

  factory DataMappingDefinition.fromJson(Map<String, dynamic> json) {
    _rejectMappingKeys(json, const {'id', 'version', 'rules'});
    if (requireInt(json, 'version', min: 1) != 1) {
      _invalidMapping('Only mapping contract version 1 is supported.');
    }
    final rawRules = requireList(json, 'rules');
    if (rawRules.length > maxDataMappingRules) {
      _invalidMapping('Mapping rule count exceeds its bound.');
    }
    return DataMappingDefinition._(
      id: requireString(json, 'id'),
      rules: rawRules.map(DataMappingRule.fromJson),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': 1,
        'rules': rules.map((rule) => rule.toJson()).toList(growable: false),
      };
}

/// A scalar copy from a field on the selected referenced record to one target.
/// `reference` must be a reference field declared on the source resource; its
/// related module and DocType must match `source`.
class DataMappingRule {
  const DataMappingRule({
    required this.id,
    required this.reference,
    required this.source,
    required this.target,
    required this.cardinality,
    required this.semantics,
    required this.refresh,
  });

  final String id;
  final BusinessRuleFieldReference reference;
  final BusinessRuleFieldReference source;
  final BusinessRuleFieldReference target;
  final DataMappingCardinality cardinality;
  final DataMappingSemantics semantics;
  final DataMappingRefresh refresh;

  factory DataMappingRule.fromJson(Object? value) {
    final json = requireMap(value, 'rules[]');
    _rejectMappingKeys(json, const {
      'id',
      'reference',
      'source',
      'target',
      'cardinality',
      'semantics',
      'refresh',
    });
    final cardinality = DataMappingCardinality.parse(json['cardinality']);
    final semantics = DataMappingSemantics.parse(json['semantics']);
    final refresh = DataMappingRefresh.parse(json['refresh']);
    final rule = DataMappingRule(
      id: requireString(json, 'id'),
      reference: BusinessRuleFieldReference.fromJson(json['reference']),
      source: BusinessRuleFieldReference.fromJson(json['source']),
      target: BusinessRuleFieldReference.fromJson(json['target']),
      cardinality: cardinality,
      semantics: semantics,
      refresh: refresh,
    );
    if (!_mappingId.hasMatch(rule.id))
      _invalidMapping('Mapping rule ID is invalid.');
    if (rule.semantics == DataMappingSemantics.snapshot &&
        rule.refresh != DataMappingRefresh.onReferenceSelection) {
      _invalidMapping(
        'Snapshot values refresh only when a reference is selected.',
      );
    }
    if (rule.semantics == DataMappingSemantics.live &&
        rule.refresh == DataMappingRefresh.onReferenceSelection) {
      _invalidMapping(
        'Live values require an explicit change or manual refresh policy.',
      );
    }
    return rule;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'reference': reference.toJson(),
        'source': source.toJson(),
        'target': target.toJson(),
        'cardinality': cardinality.wireName,
        'semantics': semantics.wireName,
        'refresh': refresh.wireName,
      };
}

enum DataMappingCardinality {
  one('one'),
  many('many');

  const DataMappingCardinality(this.wireName);
  final String wireName;

  static DataMappingCardinality parse(Object? value) => switch (value) {
        'one' => DataMappingCardinality.one,
        'many' => DataMappingCardinality.many,
        _ => throw const ContractError(
            'INVALID_DATA_MAPPING',
            'Unknown source cardinality.',
          ),
      };
}

enum DataMappingSemantics {
  snapshot('snapshot'),
  live('live');

  const DataMappingSemantics(this.wireName);
  final String wireName;

  static DataMappingSemantics parse(Object? value) => switch (value) {
        'snapshot' => DataMappingSemantics.snapshot,
        'live' => DataMappingSemantics.live,
        _ => throw const ContractError(
            'INVALID_DATA_MAPPING',
            'Unknown value semantics.',
          ),
      };
}

enum DataMappingRefresh {
  onReferenceSelection('onReferenceSelection'),
  onSourceChange('onSourceChange'),
  manual('manual');

  const DataMappingRefresh(this.wireName);
  final String wireName;

  static DataMappingRefresh parse(Object? value) => switch (value) {
        'onReferenceSelection' => DataMappingRefresh.onReferenceSelection,
        'onSourceChange' => DataMappingRefresh.onSourceChange,
        'manual' => DataMappingRefresh.manual,
        _ => throw const ContractError(
            'INVALID_DATA_MAPPING',
            'Unknown refresh policy.',
          ),
      };
}

/// Schema and current access facts supplied by a trusted Native validation
/// boundary. `readable` must represent current field-level read authorization;
/// the Core validator does not authenticate this catalog or grant access.
class DataMappingResourceDefinition {
  DataMappingResourceDefinition({
    required this.recordAlias,
    required this.moduleId,
    required this.docTypeName,
    required Iterable<DataMappingFieldDefinition> fields,
  }) : fields = List.unmodifiable(fields) {
    if (!_mappingId.hasMatch(recordAlias) ||
        !isValidModuleId(moduleId) ||
        !_mappingDocType.hasMatch(docTypeName) ||
        this.fields.isEmpty ||
        this.fields.length > 256 ||
        this.fields.map((field) => field.name).toSet().length !=
            this.fields.length) {
      _invalidMapping('Resource declaration or field count is invalid.');
    }
    for (final field in this.fields) {
      final valueType = BusinessRuleValueType.fromFieldType(field.type);
      if (!_mappingField.hasMatch(field.name) ||
          valueType == null ||
          (field.type == 'reference' &&
              (field.relatedModuleId == null ||
                  !isValidModuleId(field.relatedModuleId!) ||
                  field.relatedDocTypeName == null ||
                  !_mappingDocType.hasMatch(field.relatedDocTypeName!))) ||
          (field.type != 'reference' &&
              (field.relatedModuleId != null ||
                  field.relatedDocTypeName != null)) ||
          (field.type == 'enum' &&
              (field.enumValues.isEmpty ||
                  field.enumValues.length > 256 ||
                  field.enumValues.toSet().length !=
                      field.enumValues.length)) ||
          (field.type != 'enum' && field.enumValues.isNotEmpty)) {
        _invalidMapping('A resource field declaration is invalid.');
      }
    }
  }

  final String recordAlias;
  final String moduleId;
  final String docTypeName;
  final List<DataMappingFieldDefinition> fields;

  DataMappingFieldDefinition? field(String name) {
    for (final item in fields) {
      if (item.name == name) return item;
    }
    return null;
  }
}

class DataMappingFieldDefinition {
  DataMappingFieldDefinition({
    required this.name,
    required this.type,
    required this.readable,
    required this.writable,
    this.relatedModuleId,
    this.relatedDocTypeName,
    Iterable<String> enumValues = const [],
  }) : enumValues = List.unmodifiable(enumValues);

  final String name;
  final String type;
  final bool readable;
  final bool writable;
  final String? relatedModuleId;
  final String? relatedDocTypeName;
  final List<String> enumValues;
}

class ValidatedDataMappingRule {
  const ValidatedDataMappingRule({
    required this.definition,
    required this.valueType,
  });
  final DataMappingRule definition;
  final BusinessRuleValueType valueType;
}

class ValidatedDataMappingPlan {
  ValidatedDataMappingPlan({
    required this.mappingId,
    required Iterable<ValidatedDataMappingRule> rules,
  }) : rules = List.unmodifiable(rules);
  final String mappingId;
  final List<ValidatedDataMappingRule> rules;
}

/// Performs bounded schema/type/access-catalog validation only. It does not
/// fetch, resolve rows, authorize independently, or write target values.
class DataMappingValidator {
  DataMappingValidator(Iterable<DataMappingResourceDefinition> resources)
      : _resources = List.unmodifiable(resources) {
    if (_resources.isEmpty ||
        _resources.length > maxDataMappingResources ||
        _resources.map((resource) => resource.recordAlias).toSet().length !=
            _resources.length) {
      _invalidMapping(
        'Resource catalog is empty, duplicated, or over its bound.',
      );
    }
  }

  final List<DataMappingResourceDefinition> _resources;

  ValidatedDataMappingPlan validate(DataMappingDefinition mapping) {
    final rules = <ValidatedDataMappingRule>[];
    for (final rule in mapping.rules) {
      final reference = _resolve(rule.reference);
      final source = _resolve(rule.source);
      final target = _resolve(rule.target);
      if (reference.type != 'reference' ||
          reference.relatedModuleId != rule.source.moduleId ||
          reference.relatedDocTypeName != rule.source.docTypeName) {
        _invalidMapping(
          'Reference field does not identify the declared source resource.',
        );
      }
      if (rule.target.recordAlias != rule.reference.recordAlias ||
          rule.target.moduleId != rule.reference.moduleId ||
          rule.target.docTypeName != rule.reference.docTypeName) {
        _invalidMapping(
          'The copy target must belong to the record that owns the selected reference.',
        );
      }
      if (!source.readable)
        _invalidMapping('Source field is not authorized for reading.');
      if (!target.writable)
        _invalidMapping('Target field is protected from writing.');
      if (rule.cardinality != DataMappingCardinality.one) {
        _invalidMapping('Only one-to-one scalar copies are supported.');
      }
      final sourceType = BusinessRuleValueType.fromFieldType(source.type);
      final targetType = BusinessRuleValueType.fromFieldType(target.type);
      if (sourceType == null ||
          targetType == null ||
          sourceType != targetType ||
          sourceType == BusinessRuleValueType.reference) {
        _invalidMapping(
          'Source and target must have the same supported scalar type.',
        );
      }
      if (sourceType == BusinessRuleValueType.enumeration &&
          !target.enumValues.toSet().containsAll(source.enumValues)) {
        _invalidMapping('Target enum domain must contain every source value.');
      }
      rules.add(
        ValidatedDataMappingRule(definition: rule, valueType: sourceType),
      );
    }
    return ValidatedDataMappingPlan(mappingId: mapping.id, rules: rules);
  }

  DataMappingFieldDefinition _resolve(BusinessRuleFieldReference reference) {
    DataMappingResourceDefinition? resource;
    for (final candidate in _resources) {
      if (candidate.recordAlias == reference.recordAlias) {
        resource = candidate;
        break;
      }
    }
    if (resource == null ||
        resource.moduleId != reference.moduleId ||
        resource.docTypeName != reference.docTypeName) {
      _invalidMapping('A referenced resource is missing or mismatched.');
    }
    final field = resource.field(reference.fieldName);
    if (field == null ||
        !_mappingField.hasMatch(field.name) ||
        BusinessRuleValueType.fromFieldType(field.type) == null) {
      _invalidMapping('A referenced field is missing or unsupported.');
    }
    return field;
  }
}

String _fieldKey(BusinessRuleFieldReference field) =>
    '${field.moduleId}/${field.docTypeName}/${field.fieldName}';

void _rejectDependencyCycles(List<DataMappingRule> rules) {
  final edges = <String, List<String>>{};
  for (final rule in rules) {
    edges
        .putIfAbsent(_fieldKey(rule.source), () => [])
        .add(_fieldKey(rule.target));
  }
  final visiting = <String>{};
  final visited = <String>{};
  void visit(String node) {
    if (visiting.contains(node))
      _invalidMapping('Mapping dependencies contain a cycle.');
    if (!visited.add(node)) return;
    visiting.add(node);
    for (final target in edges[node] ?? const <String>[]) {
      visit(target);
    }
    visiting.remove(node);
  }

  for (final node in edges.keys) {
    visit(node);
  }
}

void _rejectMappingKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidMapping('Unknown mapping properties are not supported.');
  }
}

Never _invalidMapping(String details) =>
    throw ContractError('INVALID_DATA_MAPPING', details);
