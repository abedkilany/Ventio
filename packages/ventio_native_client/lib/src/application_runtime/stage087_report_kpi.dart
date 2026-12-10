import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

enum Stage087MetricFormat { number, currency, percent }

enum Stage087MetricStatus { ready, empty, invalidData, zeroDenominator, stale }

/// One caller-owned report execution and its period interpretation.
/// `result.appliedFilters` is the immutable filter context returned by this
/// S083 execution; period bounds remain caller-owned because the report result
/// does not assign period semantics.
class Stage087ReportRunContext {
  Stage087ReportRunContext({
    required this.moduleId,
    required this.packageVersion,
    required this.reportId,
    required this.result,
    required this.executedAt,
    Map<String, CurrencyConversionResult> currencyConversions = const {},
    this.periodStartInclusive,
    this.periodEndExclusive,
  }) : currencyConversions = Map.unmodifiable(currencyConversions);

  final String moduleId;
  final String packageVersion;
  final String reportId;
  final LocalSampleReportResult result;
  final DateTime executedAt;

  /// Caller-owned conversions keyed by declared aggregate ID. S083 returns
  /// source-currency totals and does not select or convert currency rates.
  final Map<String, CurrencyConversionResult> currencyConversions;
  final DateTime? periodStartInclusive;
  final DateTime? periodEndExclusive;

  bool get hasValidPeriod =>
      (periodStartInclusive == null && periodEndExclusive == null) ||
      (periodStartInclusive != null &&
          periodEndExclusive != null &&
          periodStartInclusive!.isBefore(periodEndExclusive!));
}

/// Component configuration only; the report query remains owned by S084.
class Stage087ReportKpiDefinition {
  Stage087ReportKpiDefinition({
    required this.id,
    required this.moduleId,
    required this.packageVersion,
    required this.reportId,
    required this.title,
    required this.aggregateId,
    required this.format,
    this.denominatorAggregateId,
    this.currencyCode,
    this.unit,
    this.periodLabel,
    Map<String, Object?> filters = const {},
    List<String> periodFilterFields = const [],
    this.periodStartInclusive,
    this.periodEndExclusive,
    this.comparisonAggregateId,
    this.comparisonLabel,
    Map<String, Object?> comparisonFilters = const {},
    this.comparisonPeriodStartInclusive,
    this.comparisonPeriodEndExclusive,
    this.targetValue,
    this.fractionDigits = 2,
  }) : filters = Map.unmodifiable(filters),
       comparisonFilters = Map.unmodifiable(comparisonFilters),
       periodFilterFields = List.unmodifiable(periodFilterFields);

  final String id;
  final String moduleId;
  final String packageVersion;
  final String reportId;
  final String title;
  final String aggregateId;
  final Stage087MetricFormat format;
  final String? denominatorAggregateId;
  final String? currencyCode;
  final String? unit;

  /// Display label for the already-filtered result; this widget does not run
  /// the report query itself.
  final String? periodLabel;

  /// Declarative query selection. The consumed S083 result must echo these
  /// filters and period bounds in its run context exactly.
  final Map<String, Object?> filters;

  /// Filter fields whose values select the period being compared. These are
  /// explicitly separated from shared filters such as company or region.
  final List<String> periodFilterFields;
  final DateTime? periodStartInclusive;
  final DateTime? periodEndExclusive;
  final String? comparisonAggregateId;
  final String? comparisonLabel;
  final Map<String, Object?> comparisonFilters;
  final DateTime? comparisonPeriodStartInclusive;
  final DateTime? comparisonPeriodEndExclusive;
  final num? targetValue;
  final int fractionDigits;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(id) &&
      RegExp(r'^[a-z][a-z0-9_.-]{0,127}$').hasMatch(moduleId) &&
      packageVersion.trim().isNotEmpty &&
      packageVersion.length <= 64 &&
      RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(reportId) &&
      title.trim().isNotEmpty &&
      title.length <= 120 &&
      RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(aggregateId) &&
      (denominatorAggregateId == null ||
          RegExp(
            r'^[a-z][a-z0-9_]{0,63}$',
          ).hasMatch(denominatorAggregateId!)) &&
      (comparisonAggregateId == null ||
          RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(comparisonAggregateId!)) &&
      (format == Stage087MetricFormat.percent
          ? denominatorAggregateId != null
          : denominatorAggregateId == null) &&
      (format != Stage087MetricFormat.currency ||
          RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode ?? '')) &&
      (unit == null || unit!.length <= 64) &&
      (periodLabel == null || periodLabel!.length <= 64) &&
      (comparisonLabel == null || comparisonLabel!.length <= 64) &&
      (periodLabel == null ||
          filters.isNotEmpty ||
          periodStartInclusive != null) &&
      (comparisonLabel == null || comparisonAggregateId != null) &&
      _isValidFilterSnapshot(filters) &&
      _isValidFilterSnapshot(comparisonFilters) &&
      periodFilterFields.length <= ReportDefinition.maxFilters &&
      periodFilterFields.toSet().length == periodFilterFields.length &&
      periodFilterFields.every(
        (field) =>
            RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(field) &&
            filters.containsKey(field),
      ) &&
      _hasValidPeriod(periodStartInclusive, periodEndExclusive) &&
      _hasValidPeriod(
        comparisonPeriodStartInclusive,
        comparisonPeriodEndExclusive,
      ) &&
      (comparisonAggregateId != null ||
          (comparisonFilters.isEmpty &&
              comparisonPeriodStartInclusive == null &&
              comparisonPeriodEndExclusive == null)) &&
      (comparisonAggregateId == null ||
          (periodStartInclusive != null &&
              periodEndExclusive != null &&
              comparisonPeriodStartInclusive != null &&
              comparisonPeriodEndExclusive != null &&
              filters.keys.toSet().containsAll(comparisonFilters.keys) &&
              comparisonFilters.keys.toSet().containsAll(filters.keys) &&
              periodFilterFields.every(comparisonFilters.containsKey) &&
              _sameNonPeriodFilters(
                filters,
                comparisonFilters,
                periodFilterFields.toSet(),
              ) &&
              (periodFilterFields.isEmpty ||
                  periodFilterFields.any(
                    (field) => filters[field] != comparisonFilters[field],
                  )) &&
              (comparisonPeriodStartInclusive != periodStartInclusive ||
                  comparisonPeriodEndExclusive != periodEndExclusive))) &&
      (comparisonAggregateId != null || periodFilterFields.isEmpty) &&
      (targetValue == null || targetValue!.isFinite) &&
      fractionDigits >= 0 &&
      fractionDigits <= 6;

  factory Stage087ReportKpiDefinition.fromJson(Map<String, dynamic> json) {
    const allowedKeys = {
      'id',
      'moduleId',
      'packageVersion',
      'reportId',
      'title',
      'aggregateId',
      'format',
      'denominatorAggregateId',
      'currencyCode',
      'unit',
      'periodLabel',
      'filters',
      'periodFilterFields',
      'periodStartInclusive',
      'periodEndExclusive',
      'comparisonAggregateId',
      'comparisonLabel',
      'comparisonFilters',
      'comparisonPeriodStartInclusive',
      'comparisonPeriodEndExclusive',
      'targetValue',
      'fractionDigits',
    };
    if (json.keys.any((key) => !allowedKeys.contains(key))) {
      throw const FormatException('Unsupported KPI definition property.');
    }
    final format = switch (json['format']) {
      'number' => Stage087MetricFormat.number,
      'currency' => Stage087MetricFormat.currency,
      'percent' => Stage087MetricFormat.percent,
      _ => throw const FormatException('Unsupported KPI format.'),
    };
    final fractionDigitsValue = json['fractionDigits'] ?? 2;
    if (fractionDigitsValue is! int) {
      throw const FormatException('Invalid KPI precision.');
    }
    final definition = Stage087ReportKpiDefinition(
      id: _requiredString(json, 'id'),
      moduleId: _requiredString(json, 'moduleId'),
      packageVersion: _requiredString(json, 'packageVersion'),
      reportId: _requiredString(json, 'reportId'),
      title: _requiredString(json, 'title'),
      aggregateId: _requiredString(json, 'aggregateId'),
      format: format,
      denominatorAggregateId: _optionalString(json, 'denominatorAggregateId'),
      currencyCode: _optionalString(json, 'currencyCode'),
      unit: _optionalString(json, 'unit'),
      periodLabel: _optionalString(json, 'periodLabel'),
      filters: _optionalFilterSnapshot(json['filters']),
      periodFilterFields: _optionalStringList(json['periodFilterFields']),
      periodStartInclusive: _optionalDateTime(json, 'periodStartInclusive'),
      periodEndExclusive: _optionalDateTime(json, 'periodEndExclusive'),
      comparisonAggregateId: _optionalString(json, 'comparisonAggregateId'),
      comparisonLabel: _optionalString(json, 'comparisonLabel'),
      comparisonFilters: _optionalFilterSnapshot(json['comparisonFilters']),
      comparisonPeriodStartInclusive: _optionalDateTime(
        json,
        'comparisonPeriodStartInclusive',
      ),
      comparisonPeriodEndExclusive: _optionalDateTime(
        json,
        'comparisonPeriodEndExclusive',
      ),
      targetValue: json['targetValue'] is num
          ? json['targetValue'] as num
          : null,
      fractionDigits: fractionDigitsValue,
    );
    if ((json.containsKey('targetValue') && json['targetValue'] is! num) ||
        !definition.isValid) {
      throw const FormatException('Invalid KPI definition.');
    }
    return definition;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'moduleId': moduleId,
    'packageVersion': packageVersion,
    'reportId': reportId,
    'title': title,
    'aggregateId': aggregateId,
    'format': format.name,
    if (denominatorAggregateId != null)
      'denominatorAggregateId': denominatorAggregateId,
    if (currencyCode != null) 'currencyCode': currencyCode,
    if (unit != null) 'unit': unit,
    if (periodLabel != null) 'periodLabel': periodLabel,
    if (filters.isNotEmpty) 'filters': filters,
    if (periodFilterFields.isNotEmpty) 'periodFilterFields': periodFilterFields,
    if (periodStartInclusive != null)
      'periodStartInclusive': periodStartInclusive!.toIso8601String(),
    if (periodEndExclusive != null)
      'periodEndExclusive': periodEndExclusive!.toIso8601String(),
    if (comparisonAggregateId != null)
      'comparisonAggregateId': comparisonAggregateId,
    if (comparisonLabel != null) 'comparisonLabel': comparisonLabel,
    if (comparisonFilters.isNotEmpty) 'comparisonFilters': comparisonFilters,
    if (comparisonPeriodStartInclusive != null)
      'comparisonPeriodStartInclusive': comparisonPeriodStartInclusive!
          .toIso8601String(),
    if (comparisonPeriodEndExclusive != null)
      'comparisonPeriodEndExclusive': comparisonPeriodEndExclusive!
          .toIso8601String(),
    if (targetValue != null) 'targetValue': targetValue,
    'fractionDigits': fractionDigits,
  };
}

bool _isValidFilterSnapshot(Map<String, Object?> filters) =>
    filters.length <= ReportDefinition.maxFilters &&
    filters.keys.every(
      (key) => RegExp(r'^[a-z][a-zA-Z0-9_]{0,63}$').hasMatch(key),
    ) &&
    filters.values.every(
      (value) =>
          value is String || value is bool || (value is num && value.isFinite),
    );

List<String> _optionalStringList(Object? value) {
  if (value == null) return const [];
  if (value is! List || value.any((item) => item is! String)) {
    throw const FormatException('Invalid KPI period filter fields.');
  }
  return List.unmodifiable(value.cast<String>());
}

bool _sameNonPeriodFilters(
  Map<String, Object?> current,
  Map<String, Object?> comparison,
  Set<String> periodFields,
) {
  final currentShared = Map<String, Object?>.from(current)
    ..removeWhere((key, _) => periodFields.contains(key));
  final comparisonShared = Map<String, Object?>.from(comparison)
    ..removeWhere((key, _) => periodFields.contains(key));
  return _sameAppliedFilters(currentShared, comparisonShared);
}

Map<String, Object?> _optionalFilterSnapshot(Object? value) {
  if (value == null) return const {};
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw const FormatException('Invalid KPI filters.');
  }
  return {for (final entry in value.entries) entry.key as String: entry.value};
}

DateTime? _optionalDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('Invalid KPI $key.');
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.toIso8601String() != value) {
    throw FormatException('Invalid KPI $key.');
  }
  return parsed;
}

bool _hasValidPeriod(DateTime? start, DateTime? end) =>
    (start == null && end == null) ||
    (start != null && end != null && start.isBefore(end));

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('Invalid KPI $key.');
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('Invalid KPI $key.');
  return value;
}

class Stage087MetricValue {
  const Stage087MetricValue({
    required this.status,
    this.value,
    this.errorMessage,
  });

  final Stage087MetricStatus status;
  final double? value;
  final String? errorMessage;

  factory Stage087MetricValue.fromResult({
    required Stage087ReportRunContext run,
    required Stage087ReportKpiDefinition definition,
    required ExtensionBundle resolvedPackage,
    required ReportDefinition report,
    Stage087ReportRunContext? comparisonRun,
  }) {
    if (!_matchesResolvedReport(
      run: run,
      definition: definition,
      resolvedPackage: resolvedPackage,
      report: report,
    )) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI data is unavailable.',
      );
    }
    if (report.groupBy != null ||
        !_matchesRunSelection(
          run,
          report,
          filters: definition.filters,
          periodStartInclusive: definition.periodStartInclusive,
          periodEndExclusive: definition.periodEndExclusive,
        )) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The selected KPI report context is unavailable.',
      );
    }
    if (run.result.groups.isEmpty) {
      if (run.result.rowCount != 0) {
        return const Stage087MetricValue(
          status: Stage087MetricStatus.invalidData,
          errorMessage: 'The KPI data is unavailable.',
        );
      }
      return const Stage087MetricValue(status: Stage087MetricStatus.empty);
    }
    if (run.result.rowCount < 0 ||
        run.result.groups.length != 1 ||
        run.result.groups.single.key != null) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'A KPI requires one authorized report group.',
      );
    }
    final aggregateIds = report.aggregates.map((item) => item.id).toSet();
    if (!definition.isValid ||
        !aggregateIds.contains(definition.aggregateId) ||
        (definition.denominatorAggregateId != null &&
            !aggregateIds.contains(definition.denominatorAggregateId)) ||
        (definition.comparisonAggregateId != null &&
            !aggregateIds.contains(definition.comparisonAggregateId)) ||
        (definition.format == Stage087MetricFormat.percent &&
            definition.denominatorAggregateId == null)) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI definition is unavailable.',
      );
    }
    final aggregates = run.result.groups.single.aggregates;
    if (run.currencyConversions.keys.any((id) => !aggregateIds.contains(id))) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI currency context is unavailable.',
      );
    }
    if (!_hasExactlyDeclaredAggregates(aggregates, aggregateIds)) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI data is unavailable.',
      );
    }
    final aggregate = _declaredAggregate(report, definition.aggregateId);
    final rawValue = aggregates[definition.aggregateId];
    if (aggregate == null || !_isSupportedNumericAggregate(aggregate)) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI data is unavailable.',
      );
    }
    final comparisonId = definition.comparisonAggregateId;
    if (comparisonId != null) {
      final comparison = comparisonRun;
      final comparisonAggregate = _declaredAggregate(report, comparisonId);
      if (comparison == null ||
          comparisonAggregate == null ||
          !_isSupportedNumericAggregate(comparisonAggregate) ||
          !_matchesResolvedReport(
            run: comparison,
            definition: definition,
            resolvedPackage: resolvedPackage,
            report: report,
          ) ||
          comparison.result.rowCount < 0 ||
          comparison.result.groups.length != 1 ||
          comparison.result.groups.single.key != null ||
          comparison.currencyConversions.keys.any(
            (id) => !aggregateIds.contains(id),
          ) ||
          !_distinctPeriods(
            run,
            comparison,
            periodFilterFields: definition.periodFilterFields,
          ) ||
          report.groupBy != null ||
          !_matchesRunSelection(
            comparison,
            report,
            filters: definition.comparisonFilters,
            periodStartInclusive: definition.comparisonPeriodStartInclusive,
            periodEndExclusive: definition.comparisonPeriodEndExclusive,
          ) ||
          !_hasExactlyDeclaredAggregates(
            comparison.result.groups.single.aggregates,
            aggregateIds,
          )) {
        return const Stage087MetricValue(
          status: Stage087MetricStatus.invalidData,
          errorMessage: 'The KPI comparison is unavailable.',
        );
      }
      final comparisonValue =
          comparison.result.groups.single.aggregates[comparisonId];
      if (_metricNumber(
            comparisonValue,
            definition: definition,
            aggregateId: comparisonId,
            run: comparison,
          ) ==
          null) {
        return const Stage087MetricValue(
          status: Stage087MetricStatus.invalidData,
          errorMessage: 'The KPI comparison is unavailable.',
        );
      }
    }
    if (definition.format != Stage087MetricFormat.percent) {
      final value = _metricNumber(
        rawValue,
        definition: definition,
        aggregateId: definition.aggregateId,
        run: run,
      );
      if (value == null) {
        return const Stage087MetricValue(
          status: Stage087MetricStatus.invalidData,
          errorMessage: 'The KPI data is unavailable.',
        );
      }
      return Stage087MetricValue(
        status: Stage087MetricStatus.ready,
        value: value,
      );
    }
    final denominatorId = definition.denominatorAggregateId!;
    final denominatorDefinition = _declaredAggregate(report, denominatorId);
    final rawDenominator = aggregates[denominatorId];
    if (denominatorDefinition == null ||
        !_isSupportedNumericAggregate(denominatorDefinition)) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI denominator is unavailable.',
      );
    }
    final denominatorValue = _metricNumber(
      rawDenominator,
      definition: definition,
      aggregateId: denominatorId,
      run: run,
      allowMoney: false,
    );
    if (denominatorValue == null) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI denominator is unavailable.',
      );
    }
    if (denominatorValue == 0) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.zeroDenominator,
      );
    }
    final numeratorValue = _metricNumber(
      rawValue,
      definition: definition,
      aggregateId: definition.aggregateId,
      run: run,
      allowMoney: false,
    );
    if (numeratorValue == null) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI numerator is unavailable.',
      );
    }
    final percentage = numeratorValue / denominatorValue * 100;
    if (!percentage.isFinite) {
      return const Stage087MetricValue(
        status: Stage087MetricStatus.invalidData,
        errorMessage: 'The KPI percentage is unavailable.',
      );
    }
    return Stage087MetricValue(
      status: Stage087MetricStatus.ready,
      value: percentage,
    );
  }
}

bool _matchesResolvedReport({
  required Stage087ReportRunContext run,
  required Stage087ReportKpiDefinition definition,
  required ExtensionBundle resolvedPackage,
  required ReportDefinition report,
}) {
  final matches = resolvedPackage.reports
      .where((candidate) => candidate.id == report.id)
      .toList(growable: false);
  return definition.isValid &&
      resolvedPackage.moduleId == definition.moduleId &&
      resolvedPackage.version == definition.packageVersion &&
      report.id == definition.reportId &&
      matches.length == 1 &&
      jsonEncode(matches.single.toJson()) == jsonEncode(report.toJson()) &&
      run.moduleId == resolvedPackage.moduleId &&
      run.packageVersion == resolvedPackage.version &&
      run.reportId == report.id &&
      run.result.moduleId == resolvedPackage.moduleId &&
      run.result.packageVersion == resolvedPackage.version &&
      run.result.reportId == report.id &&
      run.result.rowCount >= 0;
}

bool _matchesRunSelection(
  Stage087ReportRunContext run,
  ReportDefinition report, {
  required Map<String, Object?> filters,
  required DateTime? periodStartInclusive,
  required DateTime? periodEndExclusive,
}) {
  final actual = run.result.appliedFilters;
  if (!_hasValidPeriod(run.periodStartInclusive, run.periodEndExclusive) ||
      !_hasValidPeriod(periodStartInclusive, periodEndExclusive) ||
      !_sameAppliedFilters(actual, filters) ||
      actual.length > ReportDefinition.maxFilters ||
      actual.keys.any((field) => !report.filterFields.contains(field))) {
    return false;
  }
  return actual.values.every(
        (value) =>
            value is String ||
            value is bool ||
            (value is num && value.isFinite),
      ) &&
      run.periodStartInclusive == periodStartInclusive &&
      run.periodEndExclusive == periodEndExclusive;
}

bool _distinctPeriods(
  Stage087ReportRunContext current,
  Stage087ReportRunContext comparison, {
  required List<String> periodFilterFields,
}) {
  final currentStart = current.periodStartInclusive;
  final currentEnd = current.periodEndExclusive;
  final comparisonStart = comparison.periodStartInclusive;
  final comparisonEnd = comparison.periodEndExclusive;
  return currentStart != null &&
      currentEnd != null &&
      comparisonStart != null &&
      comparisonEnd != null &&
      (currentStart != comparisonStart || currentEnd != comparisonEnd) &&
      _sameNonPeriodFilters(
        current.result.appliedFilters,
        comparison.result.appliedFilters,
        periodFilterFields.toSet(),
      ) &&
      (periodFilterFields.isEmpty ||
          periodFilterFields.every(
                (field) =>
                    current.result.appliedFilters.containsKey(field) &&
                    comparison.result.appliedFilters.containsKey(field),
              ) &&
              periodFilterFields.any(
                (field) =>
                    current.result.appliedFilters[field] !=
                    comparison.result.appliedFilters[field],
              ));
}

bool _sameAppliedFilters(
  Map<String, Object?> first,
  Map<String, Object?> second,
) {
  if (first.length != second.length) return false;
  return first.entries.every(
    (entry) =>
        second.containsKey(entry.key) && second[entry.key] == entry.value,
  );
}

double? _metricNumber(
  Object? value, {
  required Stage087ReportKpiDefinition definition,
  required String aggregateId,
  required Stage087ReportRunContext run,
  bool allowMoney = true,
}) {
  double? number;
  if (value is MoneyAmount) {
    if (!allowMoney || definition.format != Stage087MetricFormat.currency) {
      return null;
    }
    final conversion = run.currencyConversions[aggregateId];
    if (value.currencyCode == definition.currencyCode && conversion == null) {
      number = value.minorUnits.toDouble() / math.pow(10, value.decimalScale);
    } else {
      if (conversion == null ||
          !_sameMoney(conversion.source, value) ||
          conversion.converted.currencyCode != definition.currencyCode) {
        return null;
      }
      final CurrencyConversionResult checkedConversion;
      try {
        // Reparse to validate the immutable snapshot and deterministic amount
        // against its captured rate, rounding mode, and declared currencies.
        checkedConversion = CurrencyConversionResult.fromJson(
          conversion.toJson(),
        );
      } on ContractError {
        return null;
      } on FormatException {
        return null;
      }
      number =
          checkedConversion.converted.minorUnits.toDouble() /
          math.pow(10, checkedConversion.converted.decimalScale);
    }
  } else if (value is num &&
      definition.format != Stage087MetricFormat.currency) {
    number = value.toDouble();
  } else if (value is BigInt &&
      definition.format != Stage087MetricFormat.currency) {
    final converted = value.toDouble();
    if (!converted.isFinite || BigInt.from(converted) != value) return null;
    number = converted;
  } else if (value is String &&
      definition.format != Stage087MetricFormat.currency) {
    number = _canonicalDecimalNumber(value);
  } else {
    return null;
  }
  return number != null && number.isFinite ? number : null;
}

double? _canonicalDecimalNumber(String value) {
  if (value.length > 128 ||
      !RegExp(r'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]*[1-9])?$').hasMatch(value) ||
      value == '-0' ||
      (value.contains('.') && value.split('.').last.length > 9)) {
    return null;
  }
  final parsed = double.tryParse(value);
  return parsed != null && parsed.isFinite ? parsed : null;
}

bool _sameMoney(MoneyAmount left, MoneyAmount right) =>
    left.currencyCode == right.currencyCode &&
    left.decimalScale == right.decimalScale &&
    left.minorUnits == right.minorUnits;

ReportAggregateDefinition? _declaredAggregate(
  ReportDefinition report,
  String id,
) {
  final matches = report.aggregates.where((item) => item.id == id);
  return matches.length == 1 ? matches.single : null;
}

bool _isSupportedNumericAggregate(ReportAggregateDefinition? aggregate) =>
    aggregate != null && const {'count', 'sum'}.contains(aggregate.operation);

bool _hasExactlyDeclaredAggregates(
  Map<String, Object?> values,
  Set<String> declaredIds,
) =>
    values.length == declaredIds.length &&
    values.keys.toSet().containsAll(declaredIds) &&
    values.keys.every(declaredIds.contains);

/// Presents one aggregate from a caller-authorized report result. Identity and
/// declared outputs are checked here, while record/field authorization and the
/// period query remain with the report runner.
class Stage087ReportKpiCard extends StatelessWidget {
  const Stage087ReportKpiCard({
    super.key,
    required this.run,
    required this.definition,
    required this.resolvedPackage,
    required this.report,
    this.comparisonRun,
    this.now,
    this.maxDataAge = const Duration(minutes: 15),
  });

  final Stage087ReportRunContext run;
  final Stage087ReportKpiDefinition definition;
  final ExtensionBundle resolvedPackage;
  final ReportDefinition report;
  final Stage087ReportRunContext? comparisonRun;
  final DateTime Function()? now;
  final Duration maxDataAge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final observedNow = (now ?? DateTime.now)();
    final age = observedNow.difference(run.executedAt);
    final comparison = comparisonRun;
    final comparisonAge = comparison == null
        ? null
        : observedNow.difference(comparison.executedAt);
    final comparisonIsStale =
        definition.comparisonAggregateId != null &&
        (comparisonAge == null ||
            comparisonAge.isNegative ||
            comparisonAge > maxDataAge);
    final stale =
        maxDataAge <= Duration.zero ||
        age.isNegative ||
        age > maxDataAge ||
        comparisonIsStale;
    final projected = Stage087MetricValue.fromResult(
      run: run,
      definition: definition,
      resolvedPackage: resolvedPackage,
      report: report,
      comparisonRun: comparisonRun,
    );
    final metric = stale
        ? const Stage087MetricValue(status: Stage087MetricStatus.stale)
        : projected;
    final valueText = switch (metric.status) {
      Stage087MetricStatus.ready => _format(metric.value!),
      Stage087MetricStatus.empty => 'No report data',
      Stage087MetricStatus.zeroDenominator => '—',
      Stage087MetricStatus.invalidData =>
        metric.errorMessage ?? 'The KPI data is unavailable.',
      Stage087MetricStatus.stale => 'Data may be out of date',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(definition.title, style: theme.textTheme.titleMedium),
            if (definition.periodLabel != null) Text(definition.periodLabel!),
            const SizedBox(height: 8),
            Semantics(
              label: '${definition.title}: $valueText',
              child: Text(valueText, style: theme.textTheme.headlineMedium),
            ),
            if (metric.status == Stage087MetricStatus.zeroDenominator)
              const Text('A percentage cannot be calculated from zero.'),
            if (metric.status == Stage087MetricStatus.stale)
              const Text('Refresh this report to see a current value.'),
            if (metric.status == Stage087MetricStatus.ready &&
                definition.unit != null)
              Text(definition.unit!),
            if (metric.status == Stage087MetricStatus.ready &&
                definition.comparisonAggregateId != null)
              Text(_comparisonLabel()),
            if (metric.status == Stage087MetricStatus.ready &&
                definition.targetValue != null)
              Text('Target: ${_format(definition.targetValue!.toDouble())}'),
            Text('Updated ${run.executedAt.toIso8601String()}'),
          ],
        ),
      ),
    );
  }

  String _format(double value) {
    final fixed = value.toStringAsFixed(definition.fractionDigits);
    switch (definition.format) {
      case Stage087MetricFormat.number:
        return fixed;
      case Stage087MetricFormat.currency:
        return '${definition.currencyCode!} $fixed';
      case Stage087MetricFormat.percent:
        return '$fixed%';
    }
  }

  String _comparisonLabel() {
    final aggregateId = definition.comparisonAggregateId;
    if (aggregateId == null || comparisonRun == null) {
      return 'Comparison unavailable';
    }
    final comparisonDefinition = Stage087ReportKpiDefinition(
      id: definition.id,
      moduleId: definition.moduleId,
      packageVersion: definition.packageVersion,
      reportId: definition.reportId,
      title: definition.title,
      aggregateId: aggregateId,
      format: definition.format,
      denominatorAggregateId: definition.denominatorAggregateId,
      currencyCode: definition.currencyCode,
      fractionDigits: definition.fractionDigits,
      filters: definition.comparisonFilters,
      periodStartInclusive: definition.comparisonPeriodStartInclusive,
      periodEndExclusive: definition.comparisonPeriodEndExclusive,
    );
    final comparison = Stage087MetricValue.fromResult(
      run: comparisonRun!,
      definition: comparisonDefinition,
      resolvedPackage: resolvedPackage,
      report: report,
    );
    if (comparison.status != Stage087MetricStatus.ready ||
        comparison.value == null) {
      return 'Comparison unavailable';
    }
    return '${definition.comparisonLabel ?? 'Comparison'}: '
        '${_format(comparison.value!)}';
  }
}
