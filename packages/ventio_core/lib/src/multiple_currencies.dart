import 'contracts.dart';

const int maxCurrencyScale = 9;
const int maxCurrencyRateScale = 12;

final RegExp _currencyCode = RegExp(r'^[A-Z]{3}$');
final RegExp _currencyRateId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');

Never _invalidCurrency(String details) =>
    throw ContractError('INVALID_CURRENCY', details);

void _validateCurrencyCode(String code) {
  if (!_currencyCode.hasMatch(code)) {
    _invalidCurrency('Currency codes must be three uppercase letters.');
  }
}

DateTime _utcDateTime(Object? value, String field) {
  if (value is! String) _invalidCurrency('$field must be an ISO timestamp.');
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) {
    _invalidCurrency('$field must include a UTC offset.');
  }
  return parsed.toUtc();
}

/// Configured currency identity and the decimal scale used for posted amounts.
class CurrencyDefinition {
  factory CurrencyDefinition({
    required String code,
    required int decimalScale,
  }) {
    _validateCurrencyCode(code);
    if (decimalScale < 0 || decimalScale > maxCurrencyScale) {
      _invalidCurrency(
        'Currency decimal scale is outside the supported range.',
      );
    }
    return CurrencyDefinition._(code, decimalScale);
  }

  const CurrencyDefinition._(this.code, this.decimalScale);

  final String code;
  final int decimalScale;

  factory CurrencyDefinition.fromJson(Object? value) {
    final json = requireMap(value, 'currency');
    if (json.keys.toSet().difference(const {
          'code',
          'decimalScale',
        }).isNotEmpty ||
        json.length != 2 ||
        json['code'] is! String ||
        json['decimalScale'] is! int) {
      _invalidCurrency('Currency definition has an invalid shape.');
    }
    return CurrencyDefinition(
      code: json['code'] as String,
      decimalScale: json['decimalScale'] as int,
    );
  }

  Map<String, Object> toJson() => {'code': code, 'decimalScale': decimalScale};
}

/// Immutable currency settings indexed by their configured currency code.
class CurrencyCatalog {
  CurrencyCatalog(Iterable<CurrencyDefinition> currencies) {
    final byCode = <String, CurrencyDefinition>{};
    for (final currency in currencies) {
      if (byCode.containsKey(currency.code)) {
        _invalidCurrency('Currency codes must be unique.');
      }
      byCode[currency.code] = currency;
    }
    if (byCode.isEmpty) _invalidCurrency('At least one currency is required.');
    _currencies = Map.unmodifiable(byCode);
  }

  late final Map<String, CurrencyDefinition> _currencies;

  List<CurrencyDefinition> get currencies =>
      List.unmodifiable(_currencies.values);

  CurrencyDefinition require(String code) =>
      _currencies[code] ??
      (throw ContractError(
        'UNKNOWN_CURRENCY',
        'Currency $code is not configured.',
      ));

  /// Returns a new configuration with [currency]. Existing codes and scales
  /// are immutable so registering a code cannot reinterpret posted amounts.
  CurrencyCatalog withRegisteredCurrency(CurrencyDefinition currency) =>
      CurrencyCatalog([..._currencies.values, currency]);
}

/// A posted amount stored as signed integer minor units, never a binary float.
class MoneyAmount {
  factory MoneyAmount({
    required String currencyCode,
    required int decimalScale,
    required BigInt minorUnits,
  }) {
    _validateCurrencyCode(currencyCode);
    if (decimalScale < 0 || decimalScale > maxCurrencyScale) {
      _invalidCurrency('Money amount scale is outside the supported range.');
    }
    return MoneyAmount._(currencyCode, decimalScale, minorUnits);
  }

  factory MoneyAmount.fromMajorUnits(num value, CurrencyDefinition currency) {
    if (!value.isFinite) _invalidCurrency('Money amount must be finite.');
    final digits = value.toString().toLowerCase();
    final pattern = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?(?:e([+-]?\d+))?$');
    final match = pattern.firstMatch(digits);
    if (match == null) _invalidCurrency('Money amount is invalid.');
    final fraction = match.group(3) ?? '';
    final exponent = int.tryParse(match.group(4) ?? '0');
    if (exponent == null || exponent.abs() > 64) {
      _invalidCurrency('Money amount exponent is outside the supported range.');
    }
    var units = BigInt.parse('${match.group(2)}$fraction');
    if (match.group(1) == '-') units = -units;
    final sourceScale = fraction.length - exponent;
    if (sourceScale < currency.decimalScale) {
      units *= BigInt.from(10).pow(currency.decimalScale - sourceScale);
    } else if (sourceScale > currency.decimalScale) {
      final divisor = BigInt.from(10).pow(sourceScale - currency.decimalScale);
      if (units.remainder(divisor) != BigInt.zero) {
        _invalidCurrency('Money amount exceeds the configured currency scale.');
      }
      units ~/= divisor;
    }
    return MoneyAmount(
      currencyCode: currency.code,
      decimalScale: currency.decimalScale,
      minorUnits: units,
    );
  }

  const MoneyAmount._(this.currencyCode, this.decimalScale, this.minorUnits);

  final String currencyCode;
  final int decimalScale;
  final BigInt minorUnits;

  Map<String, Object> toJson() => {
        'currencyCode': currencyCode,
        'decimalScale': decimalScale,
        'minorUnits': minorUnits.toString(),
      };

  factory MoneyAmount.fromJson(Object? value) {
    final json = requireMap(value, 'money');
    if (json.keys.toSet().difference(const {
          'currencyCode',
          'decimalScale',
          'minorUnits',
        }).isNotEmpty ||
        json.length != 3 ||
        json['currencyCode'] is! String ||
        json['decimalScale'] is! int ||
        json['minorUnits'] is! String ||
        !RegExp(
          r'^-?(0|[1-9][0-9]*)$',
        ).hasMatch(json['minorUnits'] as String)) {
      _invalidCurrency('Money amount has an invalid shape.');
    }
    return MoneyAmount(
      currencyCode: json['currencyCode'] as String,
      decimalScale: json['decimalScale'] as int,
      minorUnits: BigInt.parse(json['minorUnits'] as String),
    );
  }
}

/// The explicit rounding policy used when a conversion needs a target minor
/// unit. No conversion path selects or changes this policy implicitly.
enum CurrencyRoundingMode { halfAwayFromZero, towardZero, floor, ceiling }

/// A quote in units of [quoteCurrency] for one unit of [baseCurrency].
/// Rates are positive exact decimal coefficients with a declared scale.
class CurrencyRateRecord {
  factory CurrencyRateRecord({
    required String id,
    required String baseCurrency,
    required String quoteCurrency,
    required BigInt rateCoefficient,
    required int rateScale,
    required DateTime effectiveAt,
    required String source,
  }) {
    _validateCurrencyCode(baseCurrency);
    _validateCurrencyCode(quoteCurrency);
    if (!_currencyRateId.hasMatch(id) ||
        baseCurrency == quoteCurrency ||
        rateCoefficient <= BigInt.zero ||
        rateScale < 0 ||
        rateScale > maxCurrencyRateScale ||
        !effectiveAt.isUtc ||
        source.trim().isEmpty ||
        source.length > 200) {
      _invalidCurrency('Exchange rate record is invalid.');
    }
    return CurrencyRateRecord._(
      id,
      baseCurrency,
      quoteCurrency,
      rateCoefficient,
      rateScale,
      effectiveAt,
      source,
    );
  }

  const CurrencyRateRecord._(
    this.id,
    this.baseCurrency,
    this.quoteCurrency,
    this.rateCoefficient,
    this.rateScale,
    this.effectiveAt,
    this.source,
  );

  final String id;
  final String baseCurrency;
  final String quoteCurrency;
  final BigInt rateCoefficient;
  final int rateScale;
  final DateTime effectiveAt;
  final String source;

  CurrencyRateSnapshot snapshot({required DateTime capturedAt}) {
    if (!capturedAt.isUtc || capturedAt.isBefore(effectiveAt)) {
      _invalidCurrency(
        'Rate snapshot capture time precedes its effective time.',
      );
    }
    return CurrencyRateSnapshot._(
      rateId: id,
      baseCurrency: baseCurrency,
      quoteCurrency: quoteCurrency,
      rateCoefficient: rateCoefficient,
      rateScale: rateScale,
      effectiveAt: effectiveAt,
      source: source,
      capturedAt: capturedAt,
    );
  }

  Map<String, Object> toJson() => {
        'id': id,
        'baseCurrency': baseCurrency,
        'quoteCurrency': quoteCurrency,
        'rateCoefficient': rateCoefficient.toString(),
        'rateScale': rateScale,
        'effectiveAt': effectiveAt.toIso8601String(),
        'source': source,
      };

  factory CurrencyRateRecord.fromJson(Object? value) {
    final json = requireMap(value, 'rateRecord');
    const keys = {
      'id',
      'baseCurrency',
      'quoteCurrency',
      'rateCoefficient',
      'rateScale',
      'effectiveAt',
      'source',
    };
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        json.length != keys.length ||
        json['id'] is! String ||
        json['baseCurrency'] is! String ||
        json['quoteCurrency'] is! String ||
        json['rateCoefficient'] is! String ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(json['rateCoefficient'] as String) ||
        json['rateScale'] is! int ||
        json['source'] is! String) {
      _invalidCurrency('Exchange rate record has an invalid shape.');
    }
    return CurrencyRateRecord(
      id: json['id'] as String,
      baseCurrency: json['baseCurrency'] as String,
      quoteCurrency: json['quoteCurrency'] as String,
      rateCoefficient: BigInt.parse(json['rateCoefficient'] as String),
      rateScale: json['rateScale'] as int,
      effectiveAt: _utcDateTime(json['effectiveAt'], 'effectiveAt'),
      source: json['source'] as String,
    );
  }
}

/// Read-only collection of explicit rates. Resolution is deterministic: for a
/// requested transaction time it uses the latest matching effective record,
/// and rejects absent or ambiguous records instead of fetching a rate.
class CurrencyRateBook {
  CurrencyRateBook(Iterable<CurrencyRateRecord> records)
      : records = List.unmodifiable(records) {
    final ids = <String>{};
    final effectiveKeys = <(String, String, DateTime)>{};
    for (final rate in this.records) {
      if (!ids.add(rate.id) ||
          !effectiveKeys.add((
            rate.baseCurrency,
            rate.quoteCurrency,
            rate.effectiveAt,
          ))) {
        _invalidCurrency(
          'Rate IDs and currency/effective-time pairs must be unique.',
        );
      }
    }
  }

  final List<CurrencyRateRecord> records;

  CurrencyRateSnapshot resolve({
    required String baseCurrency,
    required String quoteCurrency,
    required DateTime effectiveAt,
    required DateTime capturedAt,
  }) {
    _validateCurrencyCode(baseCurrency);
    _validateCurrencyCode(quoteCurrency);
    if (!effectiveAt.isUtc ||
        !capturedAt.isUtc ||
        capturedAt.isBefore(effectiveAt)) {
      _invalidCurrency('Rate resolution timestamps must be valid UTC times.');
    }
    final eligible = records
        .where(
          (record) =>
              record.baseCurrency == baseCurrency &&
              record.quoteCurrency == quoteCurrency &&
              !record.effectiveAt.isAfter(effectiveAt),
        )
        .toList()
      ..sort(
        (left, right) => right.effectiveAt.compareTo(left.effectiveAt),
      );
    if (eligible.isEmpty) {
      throw const ContractError(
        'CURRENCY_RATE_MISSING',
        'No effective rate exists for the requested currency pair and time.',
      );
    }
    return eligible.first.snapshot(capturedAt: capturedAt);
  }
}

/// Copied rate provenance attached to a transaction/conversion at posting time.
/// Later rate records cannot mutate this value.
class CurrencyRateSnapshot {
  const CurrencyRateSnapshot._({
    required this.rateId,
    required this.baseCurrency,
    required this.quoteCurrency,
    required this.rateCoefficient,
    required this.rateScale,
    required this.effectiveAt,
    required this.source,
    required this.capturedAt,
  });

  final String rateId;
  final String baseCurrency;
  final String quoteCurrency;
  final BigInt rateCoefficient;
  final int rateScale;
  final DateTime effectiveAt;
  final String source;
  final DateTime capturedAt;

  Map<String, Object> toJson() => {
        'rateId': rateId,
        'baseCurrency': baseCurrency,
        'quoteCurrency': quoteCurrency,
        'rateCoefficient': rateCoefficient.toString(),
        'rateScale': rateScale,
        'effectiveAt': effectiveAt.toIso8601String(),
        'source': source,
        'capturedAt': capturedAt.toIso8601String(),
      };

  factory CurrencyRateSnapshot.fromJson(Object? value) {
    final json = requireMap(value, 'rateSnapshot');
    const keys = {
      'rateId',
      'baseCurrency',
      'quoteCurrency',
      'rateCoefficient',
      'rateScale',
      'effectiveAt',
      'source',
      'capturedAt',
    };
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        json.length != keys.length ||
        json['rateId'] is! String ||
        json['baseCurrency'] is! String ||
        json['quoteCurrency'] is! String ||
        json['rateCoefficient'] is! String ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(json['rateCoefficient'] as String) ||
        json['rateScale'] is! int ||
        json['source'] is! String) {
      _invalidCurrency('Rate snapshot has an invalid shape.');
    }
    return CurrencyRateSnapshot._(
      rateId: json['rateId'] as String,
      baseCurrency: json['baseCurrency'] as String,
      quoteCurrency: json['quoteCurrency'] as String,
      rateCoefficient: BigInt.parse(json['rateCoefficient'] as String),
      rateScale: json['rateScale'] as int,
      effectiveAt: _utcDateTime(json['effectiveAt'], 'effectiveAt'),
      source: json['source'] as String,
      capturedAt: _utcDateTime(json['capturedAt'], 'capturedAt'),
    )._validated();
  }

  CurrencyRateSnapshot _validated() {
    _validateCurrencyCode(baseCurrency);
    _validateCurrencyCode(quoteCurrency);
    if (!_currencyRateId.hasMatch(rateId) ||
        baseCurrency == quoteCurrency ||
        rateCoefficient <= BigInt.zero ||
        rateScale < 0 ||
        rateScale > maxCurrencyRateScale ||
        capturedAt.isBefore(effectiveAt) ||
        source.trim().isEmpty ||
        source.length > 200) {
      _invalidCurrency('Rate snapshot values are invalid.');
    }
    return this;
  }
}

/// Deterministic conversion using a caller-selected immutable rate snapshot.
class CurrencyConversionResult {
  const CurrencyConversionResult({
    required this.source,
    required this.converted,
    required this.rateSnapshot,
    required this.roundingMode,
  });

  final MoneyAmount source;
  final MoneyAmount converted;
  final CurrencyRateSnapshot rateSnapshot;
  final CurrencyRoundingMode roundingMode;

  static CurrencyConversionResult convert({
    required MoneyAmount amount,
    required CurrencyDefinition targetCurrency,
    required CurrencyRateSnapshot rate,
    required CurrencyRoundingMode roundingMode,
  }) {
    if (amount.currencyCode != rate.baseCurrency ||
        targetCurrency.code != rate.quoteCurrency ||
        amount.decimalScale > maxCurrencyScale) {
      _invalidCurrency('Rate currencies do not match the conversion amounts.');
    }
    final numerator = amount.minorUnits *
        rate.rateCoefficient *
        BigInt.from(10).pow(targetCurrency.decimalScale);
    final denominator = BigInt.from(10).pow(amount.decimalScale) *
        BigInt.from(10).pow(rate.rateScale);
    final minorUnits = _roundRational(numerator, denominator, roundingMode);
    return CurrencyConversionResult(
      source: amount,
      converted: MoneyAmount(
        currencyCode: targetCurrency.code,
        decimalScale: targetCurrency.decimalScale,
        minorUnits: minorUnits,
      ),
      rateSnapshot: rate,
      roundingMode: roundingMode,
    );
  }

  Map<String, Object> toJson() => {
        'source': source.toJson(),
        'converted': converted.toJson(),
        'rateSnapshot': rateSnapshot.toJson(),
        'roundingMode': roundingMode.name,
      };

  factory CurrencyConversionResult.fromJson(Object? value) {
    final json = requireMap(value, 'currencyConversion');
    const keys = {'source', 'converted', 'rateSnapshot', 'roundingMode'};
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        json.length != keys.length ||
        json['roundingMode'] is! String) {
      _invalidCurrency('Currency conversion snapshot has an invalid shape.');
    }
    final mode = CurrencyRoundingMode.values.where(
      (value) => value.name == json['roundingMode'],
    );
    if (mode.length != 1) _invalidCurrency('Unknown currency rounding mode.');
    final result = CurrencyConversionResult(
      source: MoneyAmount.fromJson(json['source']),
      converted: MoneyAmount.fromJson(json['converted']),
      rateSnapshot: CurrencyRateSnapshot.fromJson(json['rateSnapshot']),
      roundingMode: mode.single,
    );
    if (result.source.currencyCode != result.rateSnapshot.baseCurrency ||
        result.converted.currencyCode != result.rateSnapshot.quoteCurrency) {
      _invalidCurrency('Conversion snapshot currencies do not match the rate.');
    }
    final recomputed = CurrencyConversionResult.convert(
      amount: result.source,
      targetCurrency: CurrencyDefinition(
        code: result.converted.currencyCode,
        decimalScale: result.converted.decimalScale,
      ),
      rate: result.rateSnapshot,
      roundingMode: result.roundingMode,
    );
    if (recomputed.converted.minorUnits != result.converted.minorUnits) {
      _invalidCurrency('Stored conversion does not match its rate snapshot.');
    }
    return result;
  }
}

/// Immutable audit detail for a deliberate historical conversion change.
/// [previous] remains unchanged; persisting this value as an append-only event
/// is the caller's responsibility.
class CurrencyRevaluationAudit {
  factory CurrencyRevaluationAudit.create({
    required String id,
    required String transactionId,
    required String actorId,
    required DateTime revaluedAt,
    required String reason,
    required CurrencyConversionResult previous,
    required CurrencyRateSnapshot replacementRate,
    required CurrencyRoundingMode roundingMode,
  }) {
    _validateRevaluationFields(
      id: id,
      transactionId: transactionId,
      actorId: actorId,
      revaluedAt: revaluedAt,
      reason: reason,
    );
    if (replacementRate.baseCurrency != previous.source.currencyCode ||
        replacementRate.quoteCurrency != previous.converted.currencyCode ||
        replacementRate.capturedAt.isAfter(revaluedAt)) {
      _invalidCurrency(
        'Replacement rate does not match the transaction or audit time.',
      );
    }
    if (_sameRate(replacementRate, previous.rateSnapshot)) {
      _invalidCurrency('Revaluation must use a changed rate snapshot.');
    }
    final replacement = CurrencyConversionResult.convert(
      amount: previous.source,
      targetCurrency: CurrencyDefinition(
        code: previous.converted.currencyCode,
        decimalScale: previous.converted.decimalScale,
      ),
      rate: replacementRate,
      roundingMode: roundingMode,
    );
    return CurrencyRevaluationAudit._(
      id: id,
      transactionId: transactionId,
      actorId: actorId,
      revaluedAt: revaluedAt,
      reason: reason,
      previous: previous,
      replacement: replacement,
    );
  }

  const CurrencyRevaluationAudit._({
    required this.id,
    required this.transactionId,
    required this.actorId,
    required this.revaluedAt,
    required this.reason,
    required this.previous,
    required this.replacement,
  });

  final String id;
  final String transactionId;
  final String actorId;
  final DateTime revaluedAt;
  final String reason;
  final CurrencyConversionResult previous;
  final CurrencyConversionResult replacement;

  Map<String, Object> toJson() => {
        'id': id,
        'transactionId': transactionId,
        'actorId': actorId,
        'revaluedAt': revaluedAt.toIso8601String(),
        'reason': reason,
        'previous': previous.toJson(),
        'replacement': replacement.toJson(),
      };

  factory CurrencyRevaluationAudit.fromJson(Object? value) {
    final json = requireMap(value, 'revaluation');
    const keys = {
      'id',
      'transactionId',
      'actorId',
      'revaluedAt',
      'reason',
      'previous',
      'replacement',
    };
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        json.length != keys.length ||
        json['id'] is! String ||
        json['transactionId'] is! String ||
        json['actorId'] is! String ||
        json['reason'] is! String) {
      _invalidCurrency('Currency revaluation audit has an invalid shape.');
    }
    final previous = CurrencyConversionResult.fromJson(json['previous']);
    final replacement = CurrencyConversionResult.fromJson(json['replacement']);
    final revaluedAt = _utcDateTime(json['revaluedAt'], 'revaluedAt');
    final reason = json['reason'] as String;
    _validateRevaluationFields(
      id: json['id'] as String,
      transactionId: json['transactionId'] as String,
      actorId: json['actorId'] as String,
      revaluedAt: revaluedAt,
      reason: reason,
    );
    final before = previous.source;
    final after = replacement.source;
    if (before.currencyCode != after.currencyCode ||
        before.decimalScale != after.decimalScale ||
        before.minorUnits != after.minorUnits ||
        previous.converted.currencyCode != replacement.converted.currencyCode ||
        previous.converted.decimalScale != replacement.converted.decimalScale ||
        replacement.rateSnapshot.capturedAt.isAfter(revaluedAt) ||
        _sameRate(previous.rateSnapshot, replacement.rateSnapshot)) {
      _invalidCurrency(
        'Revaluation audit does not describe a changed rate for the same transaction.',
      );
    }
    return CurrencyRevaluationAudit._(
      id: json['id'] as String,
      transactionId: json['transactionId'] as String,
      actorId: json['actorId'] as String,
      revaluedAt: revaluedAt,
      reason: reason,
      previous: previous,
      replacement: replacement,
    );
  }
}

bool _sameRate(CurrencyRateSnapshot left, CurrencyRateSnapshot right) =>
    left.rateId == right.rateId &&
    left.baseCurrency == right.baseCurrency &&
    left.quoteCurrency == right.quoteCurrency &&
    left.rateCoefficient == right.rateCoefficient &&
    left.rateScale == right.rateScale;

void _validateRevaluationFields({
  required String id,
  required String transactionId,
  required String actorId,
  required DateTime revaluedAt,
  required String reason,
}) {
  if (!_currencyRateId.hasMatch(id) ||
      transactionId.trim().isEmpty ||
      transactionId.length > 128 ||
      actorId.trim().isEmpty ||
      actorId.length > 128 ||
      !revaluedAt.isUtc ||
      reason.trim().isEmpty ||
      reason.length > 500) {
    _invalidCurrency('Currency revaluation audit fields are invalid.');
  }
}

BigInt _roundRational(
  BigInt numerator,
  BigInt denominator,
  CurrencyRoundingMode mode,
) {
  var quotient = numerator ~/ denominator;
  final remainder = numerator.remainder(denominator);
  if (remainder == BigInt.zero || mode == CurrencyRoundingMode.towardZero) {
    return quotient;
  }
  final direction = numerator.isNegative ? BigInt.from(-1) : BigInt.one;
  switch (mode) {
    case CurrencyRoundingMode.halfAwayFromZero:
      if (remainder.abs() * BigInt.two >= denominator) quotient += direction;
      break;
    case CurrencyRoundingMode.floor:
      if (direction.isNegative) quotient -= BigInt.one;
      break;
    case CurrencyRoundingMode.ceiling:
      if (!direction.isNegative) quotient += BigInt.one;
      break;
    case CurrencyRoundingMode.towardZero:
      break;
  }
  return quotient;
}
