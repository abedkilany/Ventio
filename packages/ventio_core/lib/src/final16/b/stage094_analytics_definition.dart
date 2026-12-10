import '../../contracts.dart';

/// Typed, portable declaration for the S094 analytical transform.
///
/// The declaration contains only installed-report field and aggregate IDs;
/// it cannot supply a query, expression, authorization claim, or raw data.
enum Stage094AnalyticsKind { pivot, periodComparison, ratio, trend }

class Stage094AnalyticsDefinition {
  Stage094AnalyticsDefinition({
    required this.kind,
    this.rowField,
    this.columnField,
    this.measureId,
    this.numeratorAggregateId,
    this.denominatorAggregateId,
    Iterable<String> periods = const [],
    this.outputScale = 2,
  }) : periods = List.unmodifiable(periods) {
    if (outputScale < 0 ||
        outputScale > 9 ||
        this.periods.length > 120 ||
        this.periods.any(
              (period) => period.trim().isEmpty || period.length > 64,
            ) ||
        this.periods.toSet().length != this.periods.length) {
      _invalid();
    }
    switch (kind) {
      case Stage094AnalyticsKind.pivot:
        if (!_validField(rowField) ||
            !_validField(columnField) ||
            rowField == columnField ||
            !_validAggregate(measureId) ||
            numeratorAggregateId != null ||
            denominatorAggregateId != null ||
            this.periods.isNotEmpty) {
          _invalid();
        }
        break;
      case Stage094AnalyticsKind.periodComparison:
        if (rowField != null ||
            !_validField(columnField) ||
            !_validAggregate(measureId) ||
            numeratorAggregateId != null ||
            denominatorAggregateId != null ||
            this.periods.length != 2 ||
            this.periods[0] == this.periods[1]) {
          _invalid();
        }
        break;
      case Stage094AnalyticsKind.ratio:
        if ((rowField != null && !_validField(rowField)) ||
            columnField != null ||
            measureId != null ||
            !_validAggregate(numeratorAggregateId) ||
            !_validAggregate(denominatorAggregateId) ||
            numeratorAggregateId == denominatorAggregateId ||
            this.periods.isNotEmpty) {
          _invalid();
        }
        break;
      case Stage094AnalyticsKind.trend:
        if (rowField != null ||
            !_validField(columnField) ||
            !_validAggregate(measureId) ||
            numeratorAggregateId != null ||
            denominatorAggregateId != null ||
            this.periods.length < 2) {
          _invalid();
        }
        break;
    }
  }

  static const schemaVersion = 1;

  final Stage094AnalyticsKind kind;
  final String? rowField;

  /// Pivot column dimension or the explicit period-key dimension.
  final String? columnField;
  final String? measureId;
  final String? numeratorAggregateId;
  final String? denominatorAggregateId;

  /// Explicit, ordered period keys; comparison requires exactly two.
  final List<String> periods;
  final int outputScale;

  factory Stage094AnalyticsDefinition.fromJson(Map<String, dynamic> json) {
    const allowed = {
      'schemaVersion',
      'kind',
      'rowField',
      'columnField',
      'measureId',
      'numeratorAggregateId',
      'denominatorAggregateId',
      'periods',
      'outputScale',
    };
    if (json.keys.any((key) => !allowed.contains(key)) ||
        json['schemaVersion'] != schemaVersion ||
        json['kind'] is! String) {
      _invalid();
    }
    final rawPeriods = json['periods'] ?? const <Object>[];
    if (rawPeriods is! List || rawPeriods.any((item) => item is! String)) {
      _invalid();
    }
    final scale = json['outputScale'] ?? 2;
    if (scale is! int) _invalid();
    String? optionalString(String name) {
      final value = json[name];
      if (value == null) return null;
      if (value is! String) _invalid();
      return value;
    }

    final kind = switch (json['kind']) {
      'pivot' => Stage094AnalyticsKind.pivot,
      'periodComparison' => Stage094AnalyticsKind.periodComparison,
      'ratio' => Stage094AnalyticsKind.ratio,
      'trend' => Stage094AnalyticsKind.trend,
      _ => null,
    };
    if (kind == null) _invalid();
    return Stage094AnalyticsDefinition(
      kind: kind,
      rowField: optionalString('rowField'),
      columnField: optionalString('columnField'),
      measureId: optionalString('measureId'),
      numeratorAggregateId: optionalString('numeratorAggregateId'),
      denominatorAggregateId: optionalString('denominatorAggregateId'),
      periods: rawPeriods.cast<String>(),
      outputScale: scale,
    );
  }

  /// Call after parsing a report, against its actual installed schema.
  void validateForReport({
    required Set<String> supportedDimensionFields,
    required Set<String> periodLabelFields,
    required Set<String> aggregateIds,
    Map<String, String> periodFieldTypes = const {},
  }) {
    final fields = {
      if (rowField != null) rowField!,
      if (columnField != null) columnField!,
    };
    final aggregates = {
      if (measureId != null) measureId!,
      if (numeratorAggregateId != null) numeratorAggregateId!,
      if (denominatorAggregateId != null) denominatorAggregateId!,
    };
    final periodField = kind == Stage094AnalyticsKind.periodComparison ||
            kind == Stage094AnalyticsKind.trend
        ? columnField
        : null;
    if (!supportedDimensionFields.containsAll(fields) ||
        (periodField != null && !periodLabelFields.contains(periodField)) ||
        !aggregateIds.containsAll(aggregates)) {
      _invalid();
    }
    if (periodField != null) {
      final type = periodFieldTypes[periodField];
      if (type == null ||
          !const {'text', 'date', 'datetime'}.contains(type) ||
          !periodLabelFields.contains(periodField) ||
          (type == 'date' &&
              periods.any((period) => !_validDatePeriod(period))) ||
          (type == 'datetime' &&
              periods.any((period) => !_validDateTimePeriod(period)))) {
        _invalid();
      }
    }
  }

  /// Returns an execution-only copy whose datetime period labels use the same
  /// UTC form as the trusted aggregate grouping boundary.
  Stage094AnalyticsDefinition canonicalizedPeriods(
    Map<String, String> periodFieldTypes,
  ) {
    final periodField = kind == Stage094AnalyticsKind.periodComparison ||
            kind == Stage094AnalyticsKind.trend
        ? columnField
        : null;
    final periodType = periodFieldTypes[periodField];
    if ((periodType == 'date' &&
            periods.any((period) => !_validDatePeriod(period))) ||
        (periodType == 'datetime' &&
            periods.any((period) => !_validDateTimePeriod(period)))) {
      _invalid();
    }
    final canonicalPeriods = periodType == 'datetime'
        ? periods.map(
            (period) => DateTime.parse(period).toUtc().toIso8601String(),
          )
        : periods;
    return Stage094AnalyticsDefinition(
      kind: kind,
      rowField: rowField,
      columnField: columnField,
      measureId: measureId,
      numeratorAggregateId: numeratorAggregateId,
      denominatorAggregateId: denominatorAggregateId,
      periods: canonicalPeriods,
      outputScale: outputScale,
    );
  }

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'kind': switch (kind) {
          Stage094AnalyticsKind.pivot => 'pivot',
          Stage094AnalyticsKind.periodComparison => 'periodComparison',
          Stage094AnalyticsKind.ratio => 'ratio',
          Stage094AnalyticsKind.trend => 'trend',
        },
        if (rowField != null) 'rowField': rowField,
        if (columnField != null) 'columnField': columnField,
        if (measureId != null) 'measureId': measureId,
        if (numeratorAggregateId != null)
          'numeratorAggregateId': numeratorAggregateId,
        if (denominatorAggregateId != null)
          'denominatorAggregateId': denominatorAggregateId,
        if (periods.isNotEmpty) 'periods': periods,
        'outputScale': outputScale,
      };

  /// Deterministic result-key IDs shared by the trusted plan builder and the
  /// Native result runner. [occupiedIds] contains report aggregate IDs.
  static Map<String, String> groupKeyIds({
    required Iterable<String> fields,
    required Iterable<String> occupiedIds,
  }) {
    final orderedFields = fields.toList(growable: false);
    if (orderedFields.toSet().length != orderedFields.length ||
        orderedFields.any((field) => !_validField(field))) {
      _invalid();
    }
    final used = occupiedIds.toSet();
    final result = <String, String>{};
    for (var index = 0; index < orderedFields.length; index++) {
      var id = 'ventio_group_${index + 1}';
      while (used.contains(id)) {
        id = '${id}_';
      }
      used.add(id);
      result[orderedFields[index]] = id;
    }
    return Map.unmodifiable(result);
  }
}

Never _invalid() => throw const ContractError(
      'INVALID_ANALYTICS',
      'Advanced analytics metadata is invalid.',
    );

bool _validField(String? value) =>
    value != null && RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(value);

bool _validAggregate(String? value) =>
    value != null && RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(value);

bool _validDatePeriod(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

bool _validDateTimePeriod(String value) =>
    value.contains('T') &&
    RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value) &&
    DateTime.tryParse(value) != null;
