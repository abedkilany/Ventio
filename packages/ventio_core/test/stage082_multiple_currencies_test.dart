import 'package:ventio_core/ventio_core.dart';
// S082 multiple-currency Core contract tests. Source-only; NOT_RUN.
import 'support/wave2_cases.dart';

final _usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
final _jpy = CurrencyDefinition(code: 'JPY', decimalScale: 0);
final _eur = CurrencyDefinition(code: 'EUR', decimalScale: 2);

CurrencyRateRecord _rate({
  String id = 'usd_eur_2026',
  BigInt? coefficient,
  int scale = 2,
  DateTime? effectiveAt,
}) =>
    CurrencyRateRecord(
      id: id,
      baseCurrency: 'USD',
      quoteCurrency: 'EUR',
      rateCoefficient: coefficient ?? BigInt.from(92),
      rateScale: scale,
      effectiveAt: effectiveAt ?? DateTime.utc(2026, 1, 1),
      source: 'approved ledger import',
    );

Future<void> main() async {
  final cases = W2Cases();

  await cases.run(
    'S082-CORE01',
    'S082',
    'Currency definitions and posted money retain configurable scale and exact minor units',
    () {
      final currency = CurrencyDefinition.fromJson(_usd.toJson());
      final amount = MoneyAmount.fromMajorUnits(1234.56, currency);
      w2Equal(
        amount.minorUnits.toString(),
        '123456',
        'Money must use integer minor units.',
      );
      w2Equal(
        MoneyAmount.fromJson(amount.toJson()).toJson(),
        amount.toJson(),
        'Money export/import changed its exact amount.',
      );
      w2Expect(
        CurrencyCatalog([_usd, _jpy]).require('JPY').decimalScale == 0,
        'Configured zero-scale currency was lost.',
      );
      final registered = CurrencyCatalog([_usd]).withRegisteredCurrency(_eur);
      w2Expect(
        registered.require('EUR').decimalScale == 2,
        'New configured currency was not registered.',
      );
      final moneyField = FieldDefinition(
        name: 'total',
        type: 'currency',
        required: true,
        label: 'Total',
        labelKey: 'extension.s082.total',
        maxLength: null,
        enumValues: const [],
        referenceTo: null,
      );
      w2Expect(
        moneyField.validate(amount.toJson()) == null,
        'Currency DocType fields must accept exact S082 money values.',
      );
      w2Expect(
        moneyField.validate({'currencyCode': 'USD', 'minorUnits': 1}) ==
            'INVALID_CURRENCY',
        'Currency DocType fields must reject malformed money values.',
      );
      w2Contract(
        () => registered.withRegisteredCurrency(_eur),
        code: 'INVALID_CURRENCY',
      );
      w2Contract(
        () => MoneyAmount.fromMajorUnits(1.001, _usd),
        code: 'INVALID_CURRENCY',
      );
      w2Contract(() => CurrencyCatalog([_usd, _usd]), code: 'INVALID_CURRENCY');
    },
  );

  await cases.run(
    'S082-CORE02',
    'S082',
    'Rate snapshots convert with exact decimals and explicit signed rounding',
    () {
      final rate = _rate(coefficient: BigInt.from(35), scale: 1);
      final snapshot = rate.snapshot(capturedAt: DateTime.utc(2026, 1, 2));
      final source = MoneyAmount.fromMajorUnits(1.23, _usd);
      final converted = CurrencyConversionResult.convert(
        amount: source,
        targetCurrency: _eur,
        rate: snapshot,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      w2Equal(
        converted.converted.minorUnits.toString(),
        '431',
        'Exact 4.305 conversion must round to 4.31.',
      );

      final oneMinor = MoneyAmount.fromMajorUnits(0.01, _usd);
      // 0.01 USD × 0.5 EUR/USD = 0.005 EUR (half a minor unit).
      final halfCentRate = _rate(
        coefficient: BigInt.from(50),
        scale: 2,
      ).snapshot(capturedAt: DateTime.utc(2026, 1, 2));
      final positiveHalf = CurrencyConversionResult.convert(
        amount: oneMinor,
        targetCurrency: _eur,
        rate: halfCentRate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      w2Equal(
        positiveHalf.converted.minorUnits.toString(),
        '1',
        'Positive half minor unit must round away from zero.',
      );
      final negativeHalf = CurrencyConversionResult.convert(
        amount: MoneyAmount.fromMajorUnits(-0.01, _usd),
        targetCurrency: _eur,
        rate: halfCentRate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      w2Equal(
        negativeHalf.converted.minorUnits.toString(),
        '-1',
        'Negative half minor unit must round away from zero.',
      );
      final towardZero = CurrencyConversionResult.convert(
        amount: oneMinor,
        targetCurrency: _eur,
        rate: halfCentRate,
        roundingMode: CurrencyRoundingMode.towardZero,
      );
      w2Equal(
        towardZero.converted.minorUnits.toString(),
        '0',
        'Toward-zero rounding must be explicit and deterministic.',
      );
    },
  );

  await cases.run(
    'S082-CORE03',
    'S082',
    'Rate book resolves only an effective configured rate and rejects absent invalid or mismatched rates',
    () {
      final book = CurrencyRateBook([
        _rate(id: 'usd_eur_old', coefficient: BigInt.from(90)),
        _rate(
          id: 'usd_eur_new',
          coefficient: BigInt.from(95),
          effectiveAt: DateTime.utc(2026, 2, 1),
        ),
      ]);
      final old = book.resolve(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 15),
        capturedAt: DateTime.utc(2026, 2, 2),
      );
      final newer = book.resolve(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 2, 3),
        capturedAt: DateTime.utc(2026, 2, 4),
      );
      w2Equal(
        old.rateCoefficient.toString(),
        '90',
        'Historical transaction must resolve the older effective rate.',
      );
      w2Equal(
        newer.rateCoefficient.toString(),
        '95',
        'Later transaction must resolve the newer rate.',
      );
      w2Equal(
        old.rateCoefficient.toString(),
        '90',
        'A rate update must not mutate an existing snapshot.',
      );
      w2Contract(
        () => CurrencyRateBook(const []).resolve(
          baseCurrency: 'USD',
          quoteCurrency: 'EUR',
          effectiveAt: DateTime.utc(2026, 3),
          capturedAt: DateTime.utc(2026, 3, 2),
        ),
        code: 'CURRENCY_RATE_MISSING',
      );
      w2Contract(
        () => _rate(coefficient: BigInt.zero),
        code: 'INVALID_CURRENCY',
      );
      w2Contract(
        () => _rate(coefficient: -BigInt.one),
        code: 'INVALID_CURRENCY',
      );
      w2Contract(
        () => CurrencyConversionResult.convert(
          amount: MoneyAmount.fromMajorUnits(1, _usd),
          targetCurrency: _jpy,
          rate: old,
          roundingMode: CurrencyRoundingMode.floor,
        ),
        code: 'INVALID_CURRENCY',
      );
    },
  );

  await cases.run(
    'S082-CORE04',
    'S082',
    'Rate and transaction conversion snapshots preserve source provenance across serialization',
    () {
      final record = _rate();
      w2Equal(
        CurrencyRateRecord.fromJson(record.toJson()).toJson(),
        record.toJson(),
        'Rate record import/export must preserve its effective time and source.',
      );
      final conversion = CurrencyConversionResult.convert(
        amount: MoneyAmount.fromMajorUnits(10.25, _usd),
        targetCurrency: _eur,
        rate: record.snapshot(capturedAt: DateTime.utc(2026, 1, 2)),
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      final restored = CurrencyConversionResult.fromJson(conversion.toJson());
      w2Equal(
        restored.toJson(),
        conversion.toJson(),
        'Conversion import/export must preserve the posted value and rate snapshot.',
      );
      w2Equal(
        restored.converted.minorUnits.toString(),
        '943',
        'Historical converted amount changed after import/export.',
      );
      w2Contract(
        () => CurrencyRateSnapshot.fromJson({
          ...record.snapshot(capturedAt: DateTime.utc(2026, 1, 2)).toJson(),
          'automaticFetch': true,
        }),
        code: 'INVALID_CURRENCY',
      );
    },
  );

  await cases.run(
    'S082-CORE05',
    'S082',
    'Historical revaluation is explicit audited and leaves the posted conversion unchanged',
    () {
      final previous = CurrencyConversionResult.convert(
        amount: MoneyAmount.fromMajorUnits(10.25, _usd),
        targetCurrency: _eur,
        rate: _rate(
          coefficient: BigInt.from(92),
          id: 'usd_eur_previous',
        ).snapshot(capturedAt: DateTime.utc(2026, 1, 2)),
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      final newRate = _rate(
        coefficient: BigInt.from(95),
        id: 'usd_eur_revalued',
        effectiveAt: DateTime.utc(2026, 2, 1),
      ).snapshot(capturedAt: DateTime.utc(2026, 2, 2));
      final audit = CurrencyRevaluationAudit.create(
        id: 'revalue_invoice_1',
        transactionId: 'invoice-1',
        actorId: 'owner-1',
        revaluedAt: DateTime.utc(2026, 2, 3),
        reason: 'Approved period-end revaluation',
        previous: previous,
        replacementRate: newRate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      w2Equal(
        previous.converted.minorUnits.toString(),
        '943',
        'Revaluation mutated the posted historical value.',
      );
      w2Equal(
        audit.replacement.converted.minorUnits.toString(),
        '974',
        'Replacement value did not use the new rate.',
      );
      w2Equal(
        CurrencyRevaluationAudit.fromJson(audit.toJson()).toJson(),
        audit.toJson(),
        'Revaluation audit import/export changed the actor, reason or historical values.',
      );
      w2Contract(
        () => CurrencyRevaluationAudit.create(
          id: 'revalue_invoice_2',
          transactionId: 'invoice-1',
          actorId: 'owner-1',
          revaluedAt: DateTime.utc(2026, 2, 3),
          reason: '   ',
          previous: previous,
          replacementRate: newRate,
          roundingMode: CurrencyRoundingMode.halfAwayFromZero,
        ),
        code: 'INVALID_CURRENCY',
      );
    },
  );
}
