import '../../contracts.dart';
import '../../data_aggregation.dart';
import '../../exact_decimal.dart';
import '../../multiple_currencies.dart';

const int stage094MaxTrendPoints = 120;

/// Exact bounded ratio over two already-authorized aggregate outputs.
/// Division has no implicit rounding: the result must fit [outputScale].
class Stage094RatioDefinition {
  Stage094RatioDefinition({
    required this.numerator,
    required this.denominator,
    this.outputScale = 6,
  }) {
    if (!_stage094Id.hasMatch(numerator) ||
        !_stage094Id.hasMatch(denominator) ||
        numerator == denominator ||
        outputScale < 0 ||
        outputScale > 9) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Ratio definition is invalid.',
      );
    }
  }

  final String numerator;
  final String denominator;
  final int outputScale;
}

/// A trend is an explicitly ordered list of caller-selected period results.
/// The component never infers periods or queries records itself.
class Stage094TrendDefinition {
  Stage094TrendDefinition({
    required this.measure,
    required Iterable<String> periods,
    this.valueScale = 2,
  }) : periods = List.unmodifiable(periods) {
    if (!_stage094Id.hasMatch(measure) ||
        valueScale < 0 ||
        valueScale > 9 ||
        this.periods.length < 2 ||
        this.periods.length > stage094MaxTrendPoints ||
        this.periods.any(
              (period) => period.trim().isEmpty || period.length > 64,
            ) ||
        this.periods.toSet().length != this.periods.length) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Trend definition is invalid.',
      );
    }
  }

  final String measure;
  final List<String> periods;
  final int valueScale;
}

class Stage094TrendPoint {
  const Stage094TrendPoint({
    required this.period,
    required this.value,
    required this.change,
    required this.percentChange,
    this.currencyCode,
  });

  final String period;
  final AggregateDecimal value;
  final AggregateDecimal change;

  /// Percent change is rounded half away from zero to six decimal places.
  /// Null when the prior period is zero, matching period-comparison output.
  final AggregateDecimal? percentChange;

  /// Null for unitless values; otherwise retains the common source currency.
  final String? currencyCode;
}

/// Exact declarative calculations over bounded, authorized aggregate outputs.
/// No raw records, filters, expressions, or currency rates are accepted here.
class Stage094RatioTrendCalculator {
  const Stage094RatioTrendCalculator();

  AggregateDecimal ratio({
    required AggregateQueryResult result,
    required Stage094RatioDefinition definition,
  }) {
    final numerator = _readSingle(result, definition.numerator);
    final denominator = _readSingle(result, definition.denominator);
    _requireSameCurrency(numerator, denominator);
    if (denominator.value.numerator == BigInt.zero) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Ratio denominator is zero.',
      );
    }
    try {
      final quotient = numerator.value.divide(denominator.value);
      final scaled = quotient.multiply(
        ExactRational.fromInteger(BigInt.from(10).pow(definition.outputScale)),
      );
      if (scaled.denominator != BigInt.one) {
        throw const FormatException('Ratio exceeds exact output scale.');
      }
      return AggregateDecimal(scaled.numerator, definition.outputScale);
    } on FormatException {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Ratio cannot be represented at the declared precision.',
      );
    }
  }

  List<Stage094TrendPoint> trend({
    required Iterable<AggregateQueryResult> results,
    required Stage094TrendDefinition definition,
  }) {
    final snapshots = results.toList(growable: false);
    if (snapshots.length != definition.periods.length) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Trend period and result counts do not match.',
      );
    }
    final values = <_Stage094Numeric>[];
    for (final result in snapshots) {
      values.add(_readSingle(result, definition.measure));
    }
    final first = values.first;
    for (final value in values.skip(1)) {
      _requireSameCurrency(first, value);
    }
    if (values.any((value) => !_fitsScale(value, definition.valueScale))) {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Trend values exceed the declared exact scale.',
      );
    }
    final output = <Stage094TrendPoint>[];
    for (var i = 0; i < values.length; i++) {
      final change = i == 0
          ? ExactRational.fromInteger(BigInt.zero)
          : values[i].value.subtract(values[i - 1].value);
      final percent = i == 0 || values[i - 1].value.numerator == BigInt.zero
          ? null
          : _percentChange(change, values[i - 1].value);
      try {
        output.add(
          Stage094TrendPoint(
            period: definition.periods[i],
            value: AggregateDecimal(
              values[i].value.quantize(
                    definition.valueScale,
                    halfAwayFromZero: false,
                  ),
              definition.valueScale,
            ),
            change: AggregateDecimal(
              change.quantize(definition.valueScale, halfAwayFromZero: false),
              definition.valueScale,
            ),
            percentChange: percent == null
                ? null
                : AggregateDecimal(
                    percent.quantize(6, halfAwayFromZero: true),
                    6,
                  ),
            currencyCode: first.currencyCode,
          ),
        );
      } on FormatException {
        throw const ContractError(
          'INVALID_ANALYTICS',
          'Trend value exceeds the declared precision.',
        );
      }
    }
    return List.unmodifiable(output);
  }
}

final _stage094Id = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

class _Stage094Numeric {
  const _Stage094Numeric(
    this.value,
    this.currencyCode,
    this.coefficient,
    this.sourceScale,
  );
  final ExactRational value;
  final String? currencyCode;
  final BigInt coefficient;
  final int sourceScale;
}

_Stage094Numeric _readSingle(AggregateQueryResult result, String measure) {
  if (result.groups.length != 1 || !result.groups.single.containsKey(measure)) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Calculation requires one declared aggregate value.',
    );
  }
  final raw = result.groups.single[measure];
  if (raw == null) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Calculation input is missing.',
    );
  }
  if (raw is MoneyAmount) {
    return _Stage094Numeric(
      ExactRational.fromInteger(raw.minorUnits).divide(
        ExactRational.fromInteger(BigInt.from(10).pow(raw.decimalScale)),
      ),
      raw.currencyCode,
      raw.minorUnits,
      raw.decimalScale,
    );
  }
  if (raw is AggregateDecimal) {
    return _Stage094Numeric(
      ExactRational.fromInteger(
        raw.coefficient,
      ).divide(ExactRational.fromInteger(BigInt.from(10).pow(raw.scale))),
      null,
      raw.coefficient,
      raw.scale,
    );
  }
  if (raw is BigInt)
    return _Stage094Numeric(ExactRational.fromInteger(raw), null, raw, 0);
  if (raw is int) {
    return _Stage094Numeric(
      ExactRational.fromInteger(BigInt.from(raw)),
      null,
      BigInt.from(raw),
      0,
    );
  }
  if (raw is num) {
    try {
      return _Stage094Numeric(
        ExactRational.fromScaledJson(raw, 9),
        null,
        ExactDecimal.toScaledInteger(raw, 9),
        9,
      );
    } on FormatException {
      throw const ContractError(
        'INVALID_ANALYTICS',
        'Calculation input is not an exact supported decimal.',
      );
    }
  }
  throw const ContractError(
    'INVALID_ANALYTICS',
    'Calculation input is not numeric.',
  );
}

bool _fitsScale(_Stage094Numeric value, int scale) {
  if (value.sourceScale <= scale) return true;
  return value.coefficient.remainder(
        BigInt.from(10).pow(value.sourceScale - scale),
      ) ==
      BigInt.zero;
}

void _requireSameCurrency(_Stage094Numeric left, _Stage094Numeric right) {
  if (left.currencyCode != right.currencyCode) {
    throw const ContractError(
      'INVALID_ANALYTICS',
      'Calculation currency contexts do not match.',
    );
  }
}

ExactRational _percentChange(ExactRational change, ExactRational baseline) {
  return change
      .divide(baseline)
      .multiply(ExactRational.fromInteger(BigInt.from(100)));
}
