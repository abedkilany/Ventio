import 'contracts.dart';
import 'exact_decimal.dart';
import 'multiple_currencies.dart';

const int maxAggregateJoinDepth = 4;
const int maxAggregatePlanItems = 16;
const int maxAggregateInputRows = 50000;
const int maxAggregateOutputGroups = 5000;

/// Reserved internal join target key backed by [AggregateInputRow.id]. It is
/// valid only as a trusted schema join's `toField`, never as a declared field
/// or a filter/group/measure reference.
const String aggregateRecordIdJoinKey = '__record_id';

final RegExp _aggregateName = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

Never _invalidAggregate(String details) =>
    throw ContractError('INVALID_AGGREGATE', details);

Never _aggregateLimit(String details) =>
    throw ContractError('AGGREGATE_LIMIT', details);

enum AggregateFieldType { text, integer, decimal, boolean, money }

enum AggregateOperation { count, sum, min, max, average }

/// A schema field used by a typed aggregate plan. Decimal scale is fixed by
/// the source metadata; money values use [MoneyAmount]'s currency and scale.
class AggregateFieldDefinition {
  factory AggregateFieldDefinition({
    required String name,
    required AggregateFieldType type,
    int? decimalScale,
  }) {
    if (!_aggregateName.hasMatch(name) ||
        (type == AggregateFieldType.decimal &&
            (decimalScale == null || decimalScale < 0 || decimalScale > 9)) ||
        (type != AggregateFieldType.decimal && decimalScale != null)) {
      _invalidAggregate('Aggregate field definition is invalid.');
    }
    return AggregateFieldDefinition._(name, type, decimalScale);
  }

  const AggregateFieldDefinition._(this.name, this.type, this.decimalScale);

  final String name;
  final AggregateFieldType type;
  final int? decimalScale;
}

/// One declared local table. Row identifiers are carried separately from
/// values so a query cannot aggregate or expose an internal record key.
class AggregateTableDefinition {
  AggregateTableDefinition({
    required this.name,
    required Iterable<AggregateFieldDefinition> fields,
  }) : fields = List.unmodifiable(fields) {
    if (!_aggregateName.hasMatch(name) ||
        this.fields.isEmpty ||
        this.fields.map((field) => field.name).toSet().length !=
            this.fields.length) {
      _invalidAggregate('Aggregate table definition is invalid.');
    }
  }

  final String name;
  final List<AggregateFieldDefinition> fields;

  AggregateFieldDefinition? field(String name) {
    for (final field in fields) {
      if (field.name == name) return field;
    }
    return null;
  }
}

/// An allowlisted equijoin with a schema-declared fan-out bound. A trusted
/// schema may target [aggregateRecordIdJoinKey] to match a typed source
/// reference value against the target row's internal ID. Join endpoints come
/// from trusted metadata; an AggregateQueryPlan can select only this `id`.
class AggregateJoinDefinition {
  factory AggregateJoinDefinition({
    required String id,
    required String fromTable,
    required String fromField,
    required String toTable,
    required String toField,
    int maxMatches = 1,
  }) {
    if (!_aggregateName.hasMatch(id) ||
        fromTable == toTable ||
        !_aggregateName.hasMatch(fromTable) ||
        !_aggregateName.hasMatch(toTable) ||
        !_aggregateName.hasMatch(fromField) ||
        (toField != aggregateRecordIdJoinKey &&
            !_aggregateName.hasMatch(toField)) ||
        maxMatches < 1 ||
        maxMatches > 100) {
      _invalidAggregate('Aggregate join definition is invalid.');
    }
    return AggregateJoinDefinition._(
      id,
      fromTable,
      fromField,
      toTable,
      toField,
      maxMatches,
    );
  }

  const AggregateJoinDefinition._(
    this.id,
    this.fromTable,
    this.fromField,
    this.toTable,
    this.toField,
    this.maxMatches,
  );

  final String id;
  final String fromTable;
  final String fromField;
  final String toTable;
  final String toField;
  final int maxMatches;
}

/// Frozen schema and explicitly permitted join graph for one evaluation.
class AggregateSchema {
  AggregateSchema({
    required Iterable<AggregateTableDefinition> tables,
    Iterable<AggregateJoinDefinition> joins = const [],
  })  : tables = List.unmodifiable(tables),
        joins = List.unmodifiable(joins) {
    if (this.tables.isEmpty ||
        this.tables.map((table) => table.name).toSet().length !=
            this.tables.length ||
        this.joins.map((join) => join.id).toSet().length != this.joins.length) {
      _invalidAggregate('Aggregate schema table or join IDs are duplicated.');
    }
    for (final join in this.joins) {
      final source = table(join.fromTable);
      final target = table(join.toTable);
      final from = source?.field(join.fromField);
      final targetsRecordId = join.toField == aggregateRecordIdJoinKey;
      final to = targetsRecordId ? null : target?.field(join.toField);
      if (from == null ||
          (targetsRecordId
              ? target == null ||
                  from.type != AggregateFieldType.text ||
                  join.maxMatches != 1
              : to == null ||
                  from.type != to.type ||
                  from.decimalScale != to.decimalScale ||
                  from.type == AggregateFieldType.money)) {
        _invalidAggregate(
          'Aggregate join fields must exist and have matching non-money types.',
        );
      }
    }
  }

  final List<AggregateTableDefinition> tables;
  final List<AggregateJoinDefinition> joins;

  AggregateTableDefinition? table(String name) {
    for (final table in tables) {
      if (table.name == name) return table;
    }
    return null;
  }

  AggregateJoinDefinition? join(String id) {
    for (final join in joins) {
      if (join.id == id) return join;
    }
    return null;
  }
}

/// One stored row in a supplied dataset. Input maps are detached and immutable.
/// [id] remains a row-authorization identity and is not a queryable field;
/// only trusted schema joins may read it through [aggregateRecordIdJoinKey].
class AggregateInputRow {
  AggregateInputRow({required this.id, required Map<String, Object?> values})
      : values = Map.unmodifiable(values) {
    if (id.trim().isEmpty || id.length > 128) {
      _invalidAggregate('Aggregate row identity is invalid.');
    }
  }

  final String id;
  final Map<String, Object?> values;
}

class AggregateTableData {
  AggregateTableData({
    required this.tableName,
    required Iterable<AggregateInputRow> rows,
  }) : rows = List.unmodifiable(rows) {
    if (!_aggregateName.hasMatch(tableName) ||
        this.rows.map((row) => row.id).toSet().length != this.rows.length) {
      _invalidAggregate('Aggregate input table name or row IDs are invalid.');
    }
  }

  final String tableName;
  final List<AggregateInputRow> rows;
}

/// Explicit, identity-scoped authorization applied before filtering, joining,
/// grouping, or aggregation. Missing table grants deny all rows and fields.
class AggregateAccessScope {
  AggregateAccessScope({
    required Map<String, Set<String>> allowedRowIds,
    required Map<String, Set<String>> readableFields,
  })  : allowedRowIds = Map.unmodifiable({
          for (final entry in allowedRowIds.entries)
            entry.key: Set<String>.unmodifiable(entry.value),
        }),
        readableFields = Map.unmodifiable({
          for (final entry in readableFields.entries)
            entry.key: Set<String>.unmodifiable(entry.value),
        });

  final Map<String, Set<String>> allowedRowIds;
  final Map<String, Set<String>> readableFields;

  bool allowsRow(String table, String rowId) =>
      allowedRowIds[table]?.contains(rowId) ?? false;

  bool canRead(String table, String field) =>
      readableFields[table]?.contains(field) ?? false;
}

class AggregateFieldRef {
  const AggregateFieldRef({required this.table, required this.field});

  final String table;
  final String field;

  String get key => '$table.$field';
}

class AggregateFilter {
  const AggregateFilter({required this.field, required this.equals});

  final AggregateFieldRef field;
  final Object? equals;
}

class AggregateGroupKey {
  const AggregateGroupKey({required this.id, required this.field});

  final String id;
  final AggregateFieldRef field;
}

enum MoneyAggregateMode { sameCurrency, convert }

/// Monetary aggregation must declare either a single currency or a target plus
/// caller-supplied historical rates. Conversion uses the S082 exact contract.
class MoneyAggregatePolicy {
  MoneyAggregatePolicy.sameCurrency({required this.currencyCode})
      : mode = MoneyAggregateMode.sameCurrency,
        targetCurrency = null,
        rateSnapshots = const {},
        roundingMode = null;

  MoneyAggregatePolicy.convert({
    required CurrencyDefinition targetCurrency,
    required Map<String, CurrencyRateSnapshot> rateSnapshots,
    required CurrencyRoundingMode roundingMode,
  })  : mode = MoneyAggregateMode.convert,
        currencyCode = null,
        targetCurrency = targetCurrency,
        rateSnapshots = Map.unmodifiable(rateSnapshots),
        roundingMode = roundingMode;

  final MoneyAggregateMode mode;
  final String? currencyCode;
  final CurrencyDefinition? targetCurrency;
  final Map<String, CurrencyRateSnapshot> rateSnapshots;
  final CurrencyRoundingMode? roundingMode;
}

class AggregateMeasure {
  const AggregateMeasure({
    required this.id,
    required this.operation,
    this.field,
    this.moneyPolicy,
    this.averageScale,
    this.roundingMode,
  });

  final String id;
  final AggregateOperation operation;
  final AggregateFieldRef? field;
  final MoneyAggregatePolicy? moneyPolicy;
  final int? averageScale;
  final CurrencyRoundingMode? roundingMode;
}

enum AggregateMeasureResultKind { integer, decimal }

/// Canonical result representation derived from trusted measure metadata.
/// Decimal scale is the source field scale, not a display setting.
class AggregateMeasureResultShape {
  const AggregateMeasureResultShape.integer()
      : kind = AggregateMeasureResultKind.integer,
        scale = 0;

  const AggregateMeasureResultShape.decimal({required this.scale})
      : kind = AggregateMeasureResultKind.decimal;

  final AggregateMeasureResultKind kind;
  final int scale;
}

/// Typed declarative aggregate request. It contains identifiers and literals,
/// never SQL, code, or string expressions.
class AggregateQueryPlan {
  AggregateQueryPlan({
    required this.sourceTable,
    Iterable<String> joinPath = const [],
    Iterable<AggregateFilter> filters = const [],
    Iterable<AggregateGroupKey> groupBy = const [],
    required Iterable<AggregateMeasure> measures,
    Map<String, String> analyticsGroupKeyIdsByField = const {},
    Map<String, AggregateMeasureResultShape> analyticsMeasureShapesById =
        const {},
    Iterable<String> canonicalDateTimeFields = const [],
  })  : joinPath = List.unmodifiable(joinPath),
        filters = List.unmodifiable(filters),
        groupBy = List.unmodifiable(groupBy),
        measures = List.unmodifiable(measures),
        analyticsGroupKeyIdsByField = Map.unmodifiable(
          analyticsGroupKeyIdsByField,
        ),
        analyticsMeasureShapesById = Map.unmodifiable(
          analyticsMeasureShapesById,
        ),
        canonicalDateTimeFields = Set.unmodifiable(canonicalDateTimeFields) {
    if (!_aggregateName.hasMatch(sourceTable) ||
        this.joinPath.length > maxAggregateJoinDepth ||
        this.filters.length > maxAggregatePlanItems ||
        this.groupBy.length > maxAggregatePlanItems ||
        this.measures.isEmpty ||
        this.measures.length > maxAggregatePlanItems ||
        this.measures.map((measure) => measure.id).toSet().length !=
            this.measures.length ||
        this.groupBy.map((key) => key.id).toSet().length !=
            this.groupBy.length) {
      _invalidAggregate('Aggregate plan exceeds its structural bounds.');
    }
    final groupIds = this.groupBy.map((key) => key.id).toSet();
    if (this.analyticsGroupKeyIdsByField.keys.toSet().length !=
            this.analyticsGroupKeyIdsByField.length ||
        this.analyticsGroupKeyIdsByField.values.any(
              (id) => !groupIds.contains(id),
            ) ||
        this.analyticsGroupKeyIdsByField.values.toSet().length !=
            this.analyticsGroupKeyIdsByField.length) {
      _invalidAggregate(
        'Analytics group keys do not match the aggregate plan.',
      );
    }
    final measureIds = this.measures.map((measure) => measure.id).toSet();
    final measuresById = {
      for (final measure in this.measures) measure.id: measure,
    };
    if (this.analyticsMeasureShapesById.keys.any(
              (id) => !measureIds.contains(id),
            ) ||
        this.analyticsMeasureShapesById.values.any(
              (shape) =>
                  shape.scale < 0 ||
                  shape.scale > 9 ||
                  (shape.kind == AggregateMeasureResultKind.integer &&
                      shape.scale != 0),
            )) {
      _invalidAggregate(
        'Analytics measure shapes do not match the aggregate plan.',
      );
    }
    if (this.analyticsMeasureShapesById.entries.any(
          (entry) =>
              measuresById[entry.key]!.operation == AggregateOperation.count &&
              entry.value.kind != AggregateMeasureResultKind.integer,
        )) {
      _invalidAggregate(
        'Count measures must have an integer analytics result shape.',
      );
    }
    final referencedSourceFields = <String>{
      for (final filter in this.filters)
        if (filter.field.table == sourceTable) filter.field.field,
      for (final group in this.groupBy)
        if (group.field.table == sourceTable) group.field.field,
      for (final measure in this.measures)
        if (measure.field?.table == sourceTable) measure.field!.field,
    };
    if (this.canonicalDateTimeFields.any(
          (field) =>
              !_aggregateName.hasMatch(field) ||
              !referencedSourceFields.contains(field),
        )) {
      _invalidAggregate(
        'Datetime normalization fields do not match the source plan.',
      );
    }
  }

  final String sourceTable;
  final List<String> joinPath;
  final List<AggregateFilter> filters;
  final List<AggregateGroupKey> groupBy;
  final List<AggregateMeasure> measures;

  /// Exact field-to-group-key IDs selected by validated installed analytics
  /// metadata; the result runtime forwards this mapping without regeneration.
  final Map<String, String> analyticsGroupKeyIdsByField;
  final Map<String, AggregateMeasureResultShape> analyticsMeasureShapesById;

  /// Trusted source-field names whose stored datetime text must be normalized
  /// to UTC before matching filters or forming aggregate groups.
  final Set<String> canonicalDateTimeFields;
}

class AggregateExecutionLimits {
  AggregateExecutionLimits({
    int maxRows = maxAggregateInputRows,
    int maxGroups = maxAggregateOutputGroups,
  })  : maxRows = maxRows,
        maxGroups = maxGroups {
    if (maxRows < 1 ||
        maxRows > maxAggregateInputRows ||
        maxGroups < 1 ||
        maxGroups > maxAggregateOutputGroups) {
      _aggregateLimit(
        'Requested aggregate limits exceed the supported bounds.',
      );
    }
  }

  final int maxRows;
  final int maxGroups;
}

/// Exact scaled decimal output for sums and averages.
class AggregateDecimal {
  const AggregateDecimal(this.coefficient, this.scale);

  final BigInt coefficient;
  final int scale;

  Map<String, Object> toJson() => {
        'coefficient': coefficient.toString(),
        'scale': scale,
      };
}

class AggregateQueryResult {
  AggregateQueryResult(Iterable<Map<String, Object?>> groups)
      : groups = List.unmodifiable(
          groups.map((group) => Map<String, Object?>.unmodifiable(group)),
        );

  final List<Map<String, Object?>> groups;
}

/// Bounded in-memory executor for already-resolved local rows. The caller is
/// responsible for supplying the current database view and identity scope.
class AggregateQueryExecutor {
  const AggregateQueryExecutor();

  AggregateQueryResult execute({
    required AggregateSchema schema,
    required AggregateQueryPlan plan,
    required Iterable<AggregateTableData> data,
    required AggregateAccessScope access,
    AggregateExecutionLimits? limits,
  }) {
    final executionLimits = limits ?? AggregateExecutionLimits();
    final tables = {for (final table in schema.tables) table.name: table};
    final inputTables = data.toList(growable: false);
    final tableData = {for (final item in inputTables) item.tableName: item};
    if (tableData.length != inputTables.length ||
        tableData.keys.any((name) => !tables.containsKey(name))) {
      _invalidAggregate(
        'Aggregate input table set is duplicated or undeclared.',
      );
    }
    _validatePlan(schema, plan, access);

    final accessible = <String, List<AggregateInputRow>>{};
    for (final tableName in _tablesUsed(schema, plan)) {
      final rows = tableData[tableName]?.rows;
      if (rows == null)
        _invalidAggregate('Aggregate input is missing table $tableName.');
      final allowed =
          rows.where((row) => access.allowsRow(tableName, row.id)).toList();
      if (allowed.length > executionLimits.maxRows) {
        _aggregateLimit('Authorized source rows exceed the input row limit.');
      }
      accessible[tableName] = allowed;
    }

    var joined = <Map<String, AggregateInputRow>>[
      for (final row in accessible[plan.sourceTable]!) {plan.sourceTable: row},
    ];
    for (final joinId in plan.joinPath) {
      final relation = schema.join(joinId)!;
      final targets = accessible[relation.toTable]!;
      final index = <String, List<AggregateInputRow>>{};
      for (final target in targets) {
        final value = relation.toField == aggregateRecordIdJoinKey
            ? target.id
            : target.values[relation.toField];
        if (value == null) continue;
        index
            .putIfAbsent(
              _typedKey(
                relation.toField == aggregateRecordIdJoinKey
                    ? _recordIdJoinField
                    : schema.table(relation.toTable)!.field(relation.toField)!,
                value,
              ),
              () => [],
            )
            .add(target);
      }
      final next = <Map<String, AggregateInputRow>>[];
      for (final rowSet in joined) {
        final sourceRow = rowSet[relation.fromTable]!;
        final value = sourceRow.values[relation.fromField];
        if (value == null) continue;
        final matches = index[_typedKey(
              schema.table(relation.fromTable)!.field(relation.fromField)!,
              value,
            )] ??
            const <AggregateInputRow>[];
        if (matches.length > relation.maxMatches) {
          _aggregateLimit('Declared join fan-out bound was exceeded.');
        }
        for (final target in matches) {
          next.add({...rowSet, relation.toTable: target});
          if (next.length > executionLimits.maxRows) {
            _aggregateLimit('Joined rows exceed the input row limit.');
          }
        }
      }
      joined = next;
    }

    final filtered =
        joined.where((rows) => _matchesFilters(schema, plan, rows)).toList();
    final buckets = <String, _AggregateBucket>{};
    for (final rowSet in filtered) {
      final groupValues = <String, Object?>{};
      for (final key in plan.groupBy) {
        final def = schema.table(key.field.table)!.field(key.field.field)!;
        groupValues[key.id] = _readPlanValue(
          plan,
          key.field,
          def,
          rowSet[key.field.table]!.values[key.field.field],
        );
      }
      final bucketKey = _canonicalGroupKey(plan, groupValues);
      final bucket = buckets.putIfAbsent(
        bucketKey,
        () => _AggregateBucket(groupValues, plan.measures),
      );
      for (final measure in plan.measures) {
        bucket.add(
          measure,
          measure.field == null
              ? null
              : rowSet[measure.field!.table]!.values[measure.field!.field],
          measure.field == null
              ? null
              : schema
                  .table(measure.field!.table)!
                  .field(measure.field!.field)!,
        );
      }
      if (buckets.length > executionLimits.maxGroups) {
        _aggregateLimit('Aggregate output groups exceed the configured limit.');
      }
    }
    if (buckets.isEmpty && plan.groupBy.isEmpty) {
      buckets['[]'] = _AggregateBucket(const {}, plan.measures);
    }
    final orderedBuckets = buckets.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));
    return AggregateQueryResult(
      orderedBuckets.map((entry) => entry.value.finish(plan.measures)),
    );
  }
}

void _validatePlan(
  AggregateSchema schema,
  AggregateQueryPlan plan,
  AggregateAccessScope access,
) {
  final tables = <String>{plan.sourceTable};
  var current = plan.sourceTable;
  for (final joinId in plan.joinPath) {
    final join = schema.join(joinId);
    if (join == null ||
        join.fromTable != current ||
        tables.contains(join.toTable)) {
      _invalidAggregate(
        'Aggregate join path is undeclared, disconnected, or cyclic.',
      );
    }
    tables.add(join.toTable);
    current = join.toTable;
    _requireReadable(
      schema,
      access,
      AggregateFieldRef(table: join.fromTable, field: join.fromField),
    );
    if (join.toField != aggregateRecordIdJoinKey) {
      _requireReadable(
        schema,
        access,
        AggregateFieldRef(table: join.toTable, field: join.toField),
      );
    }
  }
  if (schema.table(plan.sourceTable) == null)
    _invalidAggregate('Aggregate source table is undeclared.');
  for (final filter in plan.filters) {
    _requirePlanTable(tables, filter.field);
    final field = _requireReadable(schema, access, filter.field);
    _readValue(field, filter.equals);
  }
  for (final group in plan.groupBy) {
    _requirePlanTable(tables, group.field);
    final field = _requireReadable(schema, access, group.field);
    if (field.type == AggregateFieldType.money) {
      _invalidAggregate('Money fields cannot be group keys.');
    }
  }
  for (final measure in plan.measures) {
    if (!_aggregateName.hasMatch(measure.id))
      _invalidAggregate('Aggregate measure ID is invalid.');
    if (measure.operation == AggregateOperation.count &&
        measure.field == null) {
      if (measure.moneyPolicy != null ||
          measure.averageScale != null ||
          measure.roundingMode != null) {
        _invalidAggregate(
          'Count-all cannot declare numeric or currency policy.',
        );
      }
      continue;
    }
    final ref = measure.field;
    if (ref == null) _invalidAggregate('Aggregate measure requires a field.');
    _requirePlanTable(tables, ref);
    final field = _requireReadable(schema, access, ref);
    if (measure.operation == AggregateOperation.count) {
      if (measure.moneyPolicy != null ||
          measure.averageScale != null ||
          measure.roundingMode != null) {
        _invalidAggregate(
          'Count-field cannot declare numeric or currency policy.',
        );
      }
      continue;
    }
    if (![
      AggregateFieldType.integer,
      AggregateFieldType.decimal,
      AggregateFieldType.money,
    ].contains(field.type)) {
      _invalidAggregate(
        'Numeric aggregate requires an integer, decimal, or money field.',
      );
    }
    if (field.type == AggregateFieldType.money) {
      if (measure.moneyPolicy == null ||
          measure.averageScale != null ||
          measure.roundingMode != null) {
        _invalidAggregate(
          'Money aggregates require only an explicit money policy.',
        );
      }
      _validateMoneyPolicy(measure.moneyPolicy!);
    } else {
      if (measure.moneyPolicy != null)
        _invalidAggregate('Non-money aggregate cannot use a currency policy.');
      if (measure.operation == AggregateOperation.average) {
        if (measure.averageScale == null ||
            measure.averageScale! < 0 ||
            measure.averageScale! > 9 ||
            measure.roundingMode == null) {
          _invalidAggregate(
            'Numeric average requires an output scale and explicit rounding.',
          );
        }
      } else if (measure.averageScale != null || measure.roundingMode != null) {
        _invalidAggregate(
          'Only average measures declare output scale or rounding.',
        );
      }
    }
  }
}

void _validateMoneyPolicy(MoneyAggregatePolicy policy) {
  if (policy.mode == MoneyAggregateMode.sameCurrency) {
    if (policy.currencyCode == null ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(policy.currencyCode!) ||
        policy.targetCurrency != null ||
        policy.rateSnapshots.isNotEmpty ||
        policy.roundingMode != null) {
      _invalidAggregate('Same-currency policy is invalid.');
    }
  } else if (policy.targetCurrency == null ||
      policy.currencyCode != null ||
      policy.roundingMode == null) {
    _invalidAggregate(
      'Currency-conversion policy requires a target and rounding.',
    );
  }
}

Set<String> _tablesUsed(AggregateSchema schema, AggregateQueryPlan plan) => {
      plan.sourceTable,
      for (final joinId in plan.joinPath) schema.join(joinId)!.toTable,
    };

void _requirePlanTable(Set<String> tables, AggregateFieldRef ref) {
  if (!tables.contains(ref.table))
    _invalidAggregate('Field reference is outside the declared join path.');
}

AggregateFieldDefinition _requireReadable(
  AggregateSchema schema,
  AggregateAccessScope access,
  AggregateFieldRef ref,
) {
  final definition = schema.table(ref.table)?.field(ref.field);
  if (definition == null || !access.canRead(ref.table, ref.field)) {
    _invalidAggregate(
      'Aggregate plan references an unknown or non-readable field.',
    );
  }
  return definition;
}

Object? _readValue(AggregateFieldDefinition field, Object? value) {
  if (value == null) return null;
  switch (field.type) {
    case AggregateFieldType.text:
      if (value is! String)
        _invalidAggregate('Text aggregate input has the wrong type.');
      return value;
    case AggregateFieldType.boolean:
      if (value is! bool)
        _invalidAggregate('Boolean aggregate input has the wrong type.');
      return value;
    case AggregateFieldType.integer:
      if (value is! int && value is! BigInt)
        _invalidAggregate('Integer aggregate input has the wrong type.');
      return value is int ? BigInt.from(value) : value;
    case AggregateFieldType.decimal:
      if (value is! num || !value.isFinite)
        _invalidAggregate('Decimal aggregate input has the wrong type.');
      return ExactDecimal.toScaledInteger(value, field.decimalScale!);
    case AggregateFieldType.money:
      if (value is! MoneyAmount)
        _invalidAggregate('Money aggregate input has the wrong type.');
      return value;
  }
}

String _typedKey(AggregateFieldDefinition field, Object? value) {
  final typed = _readValue(field, value);
  if (typed == null) return 'null';
  if (typed is BigInt) return 'int:${typed.toString()}';
  if (typed is int) return 'int:$typed';
  if (typed is String) return 'text:${typed.length}:$typed';
  if (typed is bool) return 'bool:$typed';
  return 'unjoinable';
}

Object? _readPlanValue(
  AggregateQueryPlan plan,
  AggregateFieldRef ref,
  AggregateFieldDefinition field,
  Object? value,
) {
  if (value == null ||
      ref.table != plan.sourceTable ||
      !plan.canonicalDateTimeFields.contains(ref.field)) {
    return _readValue(field, value);
  }
  if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
    _invalidAggregate('Datetime aggregate input is malformed.');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null)
    _invalidAggregate('Datetime aggregate input is malformed.');
  return parsed.toUtc().toIso8601String();
}

const AggregateFieldDefinition _recordIdJoinField = AggregateFieldDefinition._(
  aggregateRecordIdJoinKey,
  AggregateFieldType.text,
  null,
);

bool _matchesFilters(
  AggregateSchema schema,
  AggregateQueryPlan plan,
  Map<String, AggregateInputRow> rows,
) {
  for (final filter in plan.filters) {
    final definition =
        schema.table(filter.field.table)!.field(filter.field.field)!;
    final actual = _readPlanValue(
      plan,
      filter.field,
      definition,
      rows[filter.field.table]!.values[filter.field.field],
    );
    final expected = _readPlanValue(
      plan,
      filter.field,
      definition,
      filter.equals,
    );
    if (_canonicalValue(actual) != _canonicalValue(expected)) return false;
  }
  return true;
}

String _canonicalGroupKey(
  AggregateQueryPlan plan,
  Map<String, Object?> values,
) =>
    plan.groupBy
        .map((key) => '${key.id}:${_canonicalValue(values[key.id])}')
        .join('|');

String _canonicalValue(Object? value) {
  if (value == null) return 'null';
  if (value is BigInt) return 'int:${value.toString()}';
  if (value is int) return 'int:$value';
  if (value is bool) return 'bool:$value';
  if (value is String) return 'text:${value.length}:$value';
  if (value is MoneyAmount) {
    return 'money:${value.currencyCode}:${value.decimalScale}:${value.minorUnits}';
  }
  return value.toString();
}

class _AggregateBucket {
  _AggregateBucket(
    Map<String, Object?> groups,
    Iterable<AggregateMeasure> measures,
  )   : groups = Map.unmodifiable(groups),
        states = {for (final measure in measures) measure.id: _MeasureState()};

  final Map<String, Object?> groups;
  final Map<String, _MeasureState> states;

  void add(
    AggregateMeasure measure,
    Object? rawValue,
    AggregateFieldDefinition? field,
  ) {
    final state = states[measure.id]!;
    if (measure.operation == AggregateOperation.count &&
        measure.field == null) {
      state.count++;
      return;
    }
    final value = _readValue(field!, rawValue);
    if (value == null) return;
    if (measure.operation == AggregateOperation.count) {
      state.count++;
      return;
    }
    state.count++;
    switch (field.type) {
      case AggregateFieldType.integer:
        final integer = value is int ? BigInt.from(value) : value as BigInt;
        state.integerTotal += integer;
        state.integerValue = _selectExtreme(
          state.integerValue,
          integer,
          measure.operation,
        );
        break;
      case AggregateFieldType.decimal:
        final decimal = value as BigInt;
        state.decimalScale = field.decimalScale!;
        state.decimalTotal += decimal;
        state.decimalValue = _selectExtreme(
          state.decimalValue,
          decimal,
          measure.operation,
        );
        break;
      case AggregateFieldType.money:
        final converted = _moneyValue(
          value as MoneyAmount,
          measure.moneyPolicy!,
        );
        state.moneyCode = converted.currencyCode;
        state.moneyScale = converted.decimalScale;
        state.moneyTotal += converted.minorUnits;
        state.moneyValue = _selectExtreme(
          state.moneyValue,
          converted.minorUnits,
          measure.operation,
        );
        break;
      case AggregateFieldType.text:
      case AggregateFieldType.boolean:
        _invalidAggregate('Non-numeric values cannot be aggregated.');
    }
  }

  Map<String, Object?> finish(Iterable<AggregateMeasure> measures) => {
        ...groups,
        for (final measure in measures)
          measure.id: states[measure.id]!.finish(measure),
      };
}

class _MeasureState {
  int count = 0;
  BigInt integerTotal = BigInt.zero;
  BigInt? integerValue;
  BigInt decimalTotal = BigInt.zero;
  BigInt? decimalValue;
  int? decimalScale;
  BigInt moneyTotal = BigInt.zero;
  BigInt? moneyValue;
  String? moneyCode;
  int? moneyScale;

  Object? finish(AggregateMeasure measure) {
    if (measure.operation == AggregateOperation.count) return count;
    if (count == 0) return null;
    if (moneyCode != null) {
      final minor = switch (measure.operation) {
        AggregateOperation.sum => moneyTotal,
        AggregateOperation.min => moneyValue!,
        AggregateOperation.max => moneyValue!,
        AggregateOperation.average => _roundedDivide(
            moneyTotal,
            BigInt.from(count),
            measure.moneyPolicy!.roundingMode!,
          ),
        AggregateOperation.count => BigInt.zero,
      };
      return MoneyAmount(
        currencyCode: moneyCode!,
        decimalScale: moneyScale!,
        minorUnits: minor,
      );
    }
    if (decimalScale != null) {
      final scaled = switch (measure.operation) {
        AggregateOperation.sum => decimalTotal,
        AggregateOperation.min => decimalValue!,
        AggregateOperation.max => decimalValue!,
        AggregateOperation.average => _roundedDivide(
            decimalTotal * BigInt.from(10).pow(measure.averageScale!),
            BigInt.from(count) * BigInt.from(10).pow(decimalScale!),
            measure.roundingMode!,
          ),
        AggregateOperation.count => BigInt.zero,
      };
      return AggregateDecimal(
        scaled,
        measure.operation == AggregateOperation.average
            ? measure.averageScale!
            : decimalScale!,
      );
    }
    final integer = switch (measure.operation) {
      AggregateOperation.sum => integerTotal,
      AggregateOperation.min => integerValue!,
      AggregateOperation.max => integerValue!,
      AggregateOperation.average => _roundedDivide(
          integerTotal * BigInt.from(10).pow(measure.averageScale!),
          BigInt.from(count),
          measure.roundingMode!,
        ),
      AggregateOperation.count => BigInt.zero,
    };
    if (measure.operation == AggregateOperation.average) {
      return AggregateDecimal(integer, measure.averageScale!);
    }
    return integer;
  }
}

BigInt _selectExtreme(
  BigInt? current,
  BigInt value,
  AggregateOperation operation,
) {
  if (current == null) return value;
  return switch (operation) {
    AggregateOperation.min => value < current ? value : current,
    AggregateOperation.max => value > current ? value : current,
    _ => current,
  };
}

MoneyAmount _moneyValue(MoneyAmount value, MoneyAggregatePolicy policy) {
  if (policy.mode == MoneyAggregateMode.sameCurrency) {
    if (value.currencyCode != policy.currencyCode) {
      _invalidAggregate(
        'Mixed-currency aggregate requires explicit conversion.',
      );
    }
    return value;
  }
  final target = policy.targetCurrency!;
  if (value.currencyCode == target.code) {
    if (value.decimalScale != target.decimalScale) {
      _invalidAggregate(
        'Money scale differs from the configured target currency.',
      );
    }
    return value;
  }
  final rate = policy.rateSnapshots[value.currencyCode];
  if (rate == null) {
    _invalidAggregate(
      'A historical rate snapshot is missing for a source currency.',
    );
  }
  return CurrencyConversionResult.convert(
    amount: value,
    targetCurrency: target,
    rate: rate,
    roundingMode: policy.roundingMode!,
  ).converted;
}

BigInt _roundedDivide(
  BigInt numerator,
  BigInt denominator,
  CurrencyRoundingMode mode,
) {
  var quotient = numerator ~/ denominator;
  final remainder = numerator.remainder(denominator);
  if (remainder == BigInt.zero || mode == CurrencyRoundingMode.towardZero)
    return quotient;
  final direction = numerator.isNegative ? -BigInt.one : BigInt.one;
  switch (mode) {
    case CurrencyRoundingMode.halfAwayFromZero:
      if (remainder.abs() * BigInt.two >= denominator) quotient += direction;
      break;
    case CurrencyRoundingMode.towardZero:
      break;
    case CurrencyRoundingMode.floor:
      if (direction.isNegative) quotient -= BigInt.one;
      break;
    case CurrencyRoundingMode.ceiling:
      if (!direction.isNegative) quotient += BigInt.one;
      break;
  }
  return quotient;
}
