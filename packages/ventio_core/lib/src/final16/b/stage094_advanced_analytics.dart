import '../../contracts.dart';
import '../../data_aggregation.dart';
import '../../exact_decimal.dart';
import '../../multiple_currencies.dart';

const int stage094MaxPivotGroups = 5000;
const int stage094MaxPivotCells = 20000;

/// Bounded pivot over the output of the authorized aggregate executor.
/// This consumes aggregate groups only; it never accepts raw records, schemas,
/// expressions, or caller-supplied authorization claims.
class Stage094PivotPlan {
  Stage094PivotPlan({
    required this.rowKey,
    required this.columnKey,
    required this.measure,
    this.maxGroups = stage094MaxPivotGroups,
    this.measureShape,
  }) {
    if (!_validId(rowKey) ||
        !_validId(columnKey) ||
        !_validId(measure) ||
        rowKey == columnKey ||
        maxGroups < 1 ||
        maxGroups > stage094MaxPivotGroups ||
        (measureShape != null &&
            (measureShape!.scale < 0 ||
                measureShape!.scale > 9 ||
                (measureShape!.kind == AggregateMeasureResultKind.integer &&
                    measureShape!.scale != 0)))) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Pivot definition is invalid.',
      );
    }
  }

  final String rowKey;
  final String columnKey;
  final String measure;
  final int maxGroups;

  /// Trusted result shape from the installed aggregate plan, when available.
  final AggregateMeasureResultShape? measureShape;
}

/// Immutable pivot cells. Dimension labels are the already-authorized values
/// from the input aggregate result, never source record identities.
class Stage094PivotResult {
  Stage094PivotResult({
    required Iterable<Object?> rowValues,
    required Iterable<Object?> columnValues,
    required Map<Object?, Map<Object?, Object?>> cells,
    required Map<Object?, Object?> rowTotals,
    required Map<Object?, Object?> columnTotals,
    required this.grandTotal,
  })  : rowValues = List.unmodifiable(rowValues),
        columnValues = List.unmodifiable(columnValues),
        cells = Map.unmodifiable({
          for (final entry in cells.entries)
            entry.key: Map<Object?, Object?>.unmodifiable(entry.value),
        }),
        rowTotals = Map.unmodifiable(rowTotals),
        columnTotals = Map.unmodifiable(columnTotals);

  final List<Object?> rowValues;
  final List<Object?> columnValues;
  final Map<Object?, Map<Object?, Object?>> cells;
  final Map<Object?, Object?> rowTotals;
  final Map<Object?, Object?> columnTotals;
  final Object? grandTotal;
}

/// A declarative period comparison. Period selection stays in the producer's
/// approved filter context; callers provide one aggregate result per period.
class Stage094PeriodComparison {
  const Stage094PeriodComparison._();

  static Map<String, Object?> compare({
    required AggregateQueryResult previous,
    required AggregateQueryResult current,
    required String measure,
    required int scale,
  }) {
    if (!_validId(measure) || scale < 0 || scale > 9) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Period comparison definition is invalid.',
      );
    }
    final previousValue = _singleMeasure(previous, measure);
    final currentValue = _singleMeasure(current, measure);
    final previousCurrency =
        previousValue is MoneyAmount ? previousValue.currencyCode : null;
    final currentCurrency =
        currentValue is MoneyAmount ? currentValue.currencyCode : null;
    if (previousCurrency != currentCurrency) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Period comparison currency contexts do not match.',
      );
    }
    if (previousValue == null ||
        currentValue == null ||
        !_fitsComparisonScale(previousValue, scale) ||
        !_fitsComparisonScale(currentValue, scale)) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Period comparison values exceed the declared exact scale.',
      );
    }
    final before = _rational(previousValue, scale);
    final now = _rational(currentValue, scale);
    final difference = now.subtract(before);
    final percentChange = before.numerator == BigInt.zero
        ? null
        : difference
            .divide(before)
            .multiply(ExactRational.fromInteger(BigInt.from(100)));
    try {
      return Map.unmodifiable({
        'previous': _render(previousValue, scale),
        'current': _render(currentValue, scale),
        'difference': ExactDecimal.fromScaledInteger(
          difference.quantize(scale, halfAwayFromZero: false),
          scale,
        ),
        'percentChange': percentChange == null
            ? null
            : ExactDecimal.fromScaledInteger(
                percentChange.quantize(6, halfAwayFromZero: true),
                6,
              ),
        if (previousCurrency != null) 'currencyCode': previousCurrency,
      });
    } on FormatException {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Comparison exceeds exact numeric bounds.',
      );
    }
  }
}

bool _fitsComparisonScale(Object value, int scale) {
  final sourceScale = value is MoneyAmount
      ? value.decimalScale
      : value is AggregateDecimal
          ? value.scale
          : scale;
  if (sourceScale <= scale) return true;
  final coefficient = value is MoneyAmount
      ? value.minorUnits
      : (value as AggregateDecimal).coefficient;
  return coefficient.remainder(BigInt.from(10).pow(sourceScale - scale)) ==
      BigInt.zero;
}

/// Performs only bounded transformations on authorized aggregate output.
/// Authorization, protected-field projection, and currency conversion belong
/// to the upstream S083/S085 producer boundaries.
class Stage094AdvancedAnalytics {
  const Stage094AdvancedAnalytics();

  Stage094PivotResult pivot({
    required AggregateQueryResult input,
    required Stage094PivotPlan plan,
  }) {
    if (input.groups.length > maxAggregateOutputGroups) {
      throw const ContractError(
        'ANALYTICS_LIMIT',
        'Pivot input exceeds the authorized aggregate output bound.',
      );
    }
    final rows = <Object?>{};
    final columns = <Object?>{};
    final cells = <Object?, Map<Object?, Object>>{};
    var measureShape = _pivotMeasureShapeKey(plan.measureShape);
    for (final group in input.groups) {
      if (!group.containsKey(plan.rowKey) ||
          !group.containsKey(plan.columnKey) ||
          !group.containsKey(plan.measure)) {
        throw const ContractError(
          'INVALID_ANALYTICS',
          'Pivot references an unavailable aggregate output.',
        );
      }
      final row = group[plan.rowKey];
      final column = group[plan.columnKey];
      final value = group[plan.measure];
      _validatePivotScalar(row);
      _validatePivotScalar(column);
      rows.add(row);
      columns.add(column);
      if (rows.length > plan.maxGroups ||
          columns.length > plan.maxGroups ||
          rows.length * columns.length > stage094MaxPivotCells) {
        throw const ContractError(
          'ANALYTICS_LIMIT',
          'Pivot output exceeds its configured bound.',
        );
      }
      final rowCells = cells.putIfAbsent(row, () => <Object?, Object>{});
      if (value == null) continue;
      if (value is MoneyAmount) {
        throw const ContractError(
          'INVALID_ANALYTICS',
          'Pivot money values require a single converted currency.',
        );
      }
      final numeric = _pivotNumber(value);
      final shape =
          numeric is AggregateDecimal ? 'decimal:${numeric.scale}' : 'integer';
      if (measureShape != null && measureShape != shape) {
        throw const ContractError(
          'INVALID_ANALYTICS',
          'Pivot measures must use one exact numeric type and scale.',
        );
      }
      measureShape = shape;
      final existing = rowCells[column];
      rowCells[column] =
          existing == null ? numeric : _addPivot(existing, numeric);
    }
    final orderedRows = rows.toList()..sort(_compareDimension);
    final orderedColumns = columns.toList()..sort(_compareDimension);
    final completedCells = <Object?, Map<Object?, Object?>>{
      for (final row in orderedRows)
        row: {
          for (final column in orderedColumns)
            column: cells[row]?[column] ?? _zeroFor(measureShape),
        },
    };
    final rowTotals = <Object?, Object?>{};
    final columnTotals = <Object?, Object?>{};
    for (final row in orderedRows) {
      Object? total = _zeroFor(measureShape);
      for (final column in orderedColumns) {
        total = _addPivot(total!, completedCells[row]![column]!);
      }
      rowTotals[row] = total;
    }
    for (final column in orderedColumns) {
      Object? total = _zeroFor(measureShape);
      for (final row in orderedRows) {
        total = _addPivot(total!, completedCells[row]![column]!);
      }
      columnTotals[column] = total;
    }
    Object? grandTotal = _zeroFor(measureShape);
    for (final total in rowTotals.values) {
      grandTotal = _addPivot(grandTotal!, total!);
    }
    return Stage094PivotResult(
      rowValues: orderedRows,
      columnValues: orderedColumns,
      cells: completedCells,
      rowTotals: rowTotals,
      columnTotals: columnTotals,
      grandTotal: grandTotal,
    );
  }
}

bool _validId(String value) =>
    RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(value);

void _validatePivotScalar(Object? value) {
  if (value != null &&
      value is! String &&
      value is! bool &&
      value is! int &&
      value is! BigInt) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Pivot dimensions must be scalar group keys.',
    );
  }
}

Object _pivotNumber(Object value) {
  if (value is AggregateDecimal) return value;
  if (value is int || value is BigInt) return value;
  throw const ContractError(
    'INVALID_ANALYTICS',
    'Pivot measure must be an exact aggregate number.',
  );
}

Object _addPivot(Object left, Object right) {
  if (left is AggregateDecimal &&
      right is AggregateDecimal &&
      left.scale == right.scale) {
    return AggregateDecimal(left.coefficient + right.coefficient, left.scale);
  }
  if ((left is int || left is BigInt) && (right is int || right is BigInt)) {
    return _integer(left) + _integer(right);
  }
  throw const ContractError(
    'INVALID_ANALYTICS',
    'Pivot cells have incompatible numeric types or scales.',
  );
}

String? _pivotMeasureShapeKey(AggregateMeasureResultShape? shape) {
  if (shape == null) return null;
  return shape.kind == AggregateMeasureResultKind.decimal
      ? 'decimal:${shape.scale}'
      : 'integer';
}

Object _zeroFor(Object? shape) =>
    shape is String && shape.startsWith('decimal:')
        ? AggregateDecimal(
            BigInt.zero,
            int.parse(shape.substring('decimal:'.length)),
          )
        : shape == 'integer'
            ? BigInt.zero
            : 0;

BigInt _integer(Object value) =>
    value is BigInt ? value : BigInt.from(value as int);

int _compareDimension(Object? left, Object? right) {
  if (left == null) return right == null ? 0 : -1;
  if (right == null) return 1;
  final leftRank = _dimensionRank(left);
  final rightRank = _dimensionRank(right);
  if (leftRank != rightRank) return leftRank.compareTo(rightRank);
  if (left is bool && right is bool) return left == right ? 0 : (left ? 1 : -1);
  if ((left is int || left is BigInt) && (right is int || right is BigInt)) {
    return _integer(left).compareTo(_integer(right));
  }
  return (left as String).compareTo(right as String);
}

int _dimensionRank(Object value) {
  if (value is bool) return 0;
  if (value is int || value is BigInt) return 1;
  return 2;
}

Object? _singleMeasure(AggregateQueryResult result, String id) {
  if (result.groups.length != 1 || !result.groups.single.containsKey(id)) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Period comparison requires one declared aggregate value.',
    );
  }
  final value = result.groups.single[id];
  if (value == null) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Period comparison requires one numeric value.',
    );
  }
  if (value is! num &&
      value is! BigInt &&
      value is! AggregateDecimal &&
      value is! MoneyAmount) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Period comparison measure is not numeric.',
    );
  }
  return value;
}

ExactRational _rational(Object? value, int scale) {
  if (value is MoneyAmount) {
    return ExactRational.fromInteger(value.minorUnits).divide(
      ExactRational.fromInteger(BigInt.from(10).pow(value.decimalScale)),
    );
  }
  if (value is AggregateDecimal) {
    return ExactRational.fromInteger(
      value.coefficient,
    ).divide(ExactRational.fromInteger(BigInt.from(10).pow(value.scale)));
  }
  if (value is BigInt) return ExactRational.fromInteger(value);
  if (value is num) return ExactRational.fromScaledJson(value, scale);
  throw const ContractError(
    'INVALID_ANALYTICS',
    'Period comparison measure is not numeric.',
  );
}

Object _render(Object? value, int scale) {
  if (value is MoneyAmount) return value;
  if (value is AggregateDecimal) {
    return ExactDecimal.fromScaledInteger(value.coefficient, value.scale);
  }
  if (value is BigInt) return value;
  if (value is num) return value;
  throw const ContractError(
    'INVALID_ANALYTICS',
    'Period comparison measure is not numeric.',
  );
}
