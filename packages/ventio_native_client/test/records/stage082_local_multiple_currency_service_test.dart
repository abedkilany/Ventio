// S082 local currency persistence coverage. Source-only; NOT_RUN.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_multiple_currency_service.dart';

class _Authorization implements LocalCurrencyAuthorizationPort {
  bool denied = false;
  final permissions = <String>[];

  @override
  String? get localAuditActorUserId => 'currency-owner';

  @override
  Future<void> requirePermission(
    DatabaseExecutor executor,
    String permission,
  ) async {
    permissions.add(permission);
    if (denied) {
      throw const ContractError('PERMISSION_DENIED', 'Denied by test policy.');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'S082-SVC01 registers currencies and persists immutable rate snapshots',
    () async {
      final database = await _openTestDatabase();
      final transactions = LocalStoreTransactionCoordinator(
        database,
        ':memory:',
      );
      final authorization = _Authorization();
      final service = LocalMultipleCurrencyService(
        transactions: transactions,
        authorization: authorization,
        utcNow: () => DateTime.utc(2026, 2, 4),
      );
      await LocalMultipleCurrencyService.createTables(database);
      final usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
      final eur = CurrencyDefinition(code: 'EUR', decimalScale: 2);
      await service.registerCurrency(currency: usd);
      await service.registerCurrency(currency: eur);
      expect(
        (await service.listCurrencies()).map((item) => item.code).toList(),
        ['EUR', 'USD'],
      );

      final rate = CurrencyRateRecord(
        id: 'usd_eur_initial',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(92),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1),
        source: 'approved rate sheet',
      );
      await service.recordRate(rate: rate);
      final oldSnapshot = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 15),
      );
      final conversion = CurrencyConversionResult.convert(
        amount: MoneyAmount.fromMajorUnits(10.25, usd),
        targetCurrency: eur,
        rate: oldSnapshot,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      await service.postConversion(
        transactionId: 'invoice-1',
        conversion: conversion,
      );

      final newRate = CurrencyRateRecord(
        id: 'usd_eur_period_end',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(95),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 2, 1),
        source: 'approved period close',
      );
      await service.recordRate(rate: newRate);
      final replacement = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 2, 2),
      );
      final audit = await service.revalueTransaction(
        transactionId: 'invoice-1',
        auditId: 'invoice_1_reval_1',
        replacementRate: replacement,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
        reason: 'Approved period-end revaluation',
      );
      expect(audit.previous.converted.minorUnits, BigInt.from(943));
      expect(audit.replacement.converted.minorUnits, BigInt.from(974));
      expect(
        (await service.getConversion('invoice-1'))!.converted.minorUnits,
        BigInt.from(974),
      );
      final history = await service.listRevaluations('invoice-1');
      expect(history, hasLength(1));
      expect(history.single.toJson(), audit.toJson());
      await expectLater(
        database.update(
          'local_currency_rates',
          const {'rate_json': '{}'},
          where: 'id = ?',
          whereArgs: ['usd_eur_initial'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      final auditRows = await database.query('local_currency_revaluations');
      expect(auditRows, hasLength(1));
      await expectLater(
        database.update(
          'local_currency_revaluations',
          const {'revision': 9},
          where: 'audit_id = ?',
          whereArgs: ['invoice_1_reval_1'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(authorization.permissions.toSet(), {
        'platform.extensions.read',
        'platform.extensions.manage',
      });
      await transactions.close();
    },
  );

  test(
    'S082-SVC02 enforces store authorization before currency mutation',
    () async {
      final database = await _openTestDatabase();
      final transactions = LocalStoreTransactionCoordinator(
        database,
        ':memory:',
      );
      final authorization = _Authorization()..denied = true;
      final service = LocalMultipleCurrencyService(
        transactions: transactions,
        authorization: authorization,
        utcNow: () => DateTime.utc(2026, 2, 4),
      );
      await LocalMultipleCurrencyService.createTables(database);
      await expectLater(
        service.registerCurrency(
          currency: CurrencyDefinition(code: 'USD', decimalScale: 2),
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      expect(await database.query('local_currencies'), isEmpty);
      await transactions.close();
    },
  );

  test(
    'S082-SVC03 rejects a forged inconsistent conversion before posting',
    () async {
      final database = await _openTestDatabase();
      final transactions = LocalStoreTransactionCoordinator(
        database,
        ':memory:',
      );
      final authorization = _Authorization();
      final service = LocalMultipleCurrencyService(
        transactions: transactions,
        authorization: authorization,
        utcNow: () => DateTime.utc(2026, 2, 4),
      );
      await LocalMultipleCurrencyService.createTables(database);
      final usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
      final eur = CurrencyDefinition(code: 'EUR', decimalScale: 2);
      await service.registerCurrency(currency: usd);
      await service.registerCurrency(currency: eur);
      final rate = CurrencyRateRecord(
        id: 'usd_eur_forged_test',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(92),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1),
        source: 'approved rate sheet',
      );
      await service.recordRate(rate: rate);
      final snapshot = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 15),
      );
      final forged = CurrencyConversionResult(
        source: MoneyAmount.fromMajorUnits(10.25, usd),
        converted: MoneyAmount.fromMajorUnits(999.99, eur),
        rateSnapshot: snapshot,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      await expectLater(
        service.postConversion(
          transactionId: 'forged-invoice',
          conversion: forged,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_CURRENCY',
          ),
        ),
      );
      expect(await database.query('local_currency_transactions'), isEmpty);
      await transactions.close();
    },
  );

  test(
    'S082-SVC04 resolves effective rates by UTC instant at subsecond boundaries',
    () async {
      final database = await _openTestDatabase();
      final transactions = LocalStoreTransactionCoordinator(
        database,
        ':memory:',
      );
      final service = LocalMultipleCurrencyService(
        transactions: transactions,
        authorization: _Authorization(),
        utcNow: () => DateTime.utc(2026, 2, 4),
      );
      await LocalMultipleCurrencyService.createTables(database);
      await service.registerCurrency(
        currency: CurrencyDefinition(code: 'USD', decimalScale: 2),
      );
      await service.registerCurrency(
        currency: CurrencyDefinition(code: 'EUR', decimalScale: 2),
      );

      // Simulate a valid preexisting v28 row whose UTC timestamp has no fraction.
      // It is the same instant as DateTime's `.000Z`; the index must equate them
      // without rewriting rate history.
      final legacyRate = CurrencyRateRecord(
        id: 'legacy_whole_second',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(80),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1),
        source: 'legacy rate',
      );
      await database.insert('local_currency_rates', {
        'id': legacyRate.id,
        'base_currency': legacyRate.baseCurrency,
        'quote_currency': legacyRate.quoteCurrency,
        'effective_at_utc': '2026-01-01T00:00:00Z',
        'rate_json': jsonEncode(legacyRate.toJson()),
        'created_at_utc': '2026-01-01T00:00:00Z',
        'created_by': 'currency-owner',
      });

      final beforeBoundary = CurrencyRateRecord(
        id: 'before_subsecond_boundary',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(91),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1, 0, 0, 1, 900),
        source: 'before fractional boundary',
      );
      final afterBoundary = CurrencyRateRecord(
        id: 'after_subsecond_boundary',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(92),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1, 0, 0, 1, 900, 500),
        source: 'after fractional boundary',
      );
      await service.recordRate(rate: beforeBoundary);
      await service.recordRate(rate: afterBoundary);

      final legacyEligible = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 1),
      );
      expect(legacyEligible.rateId, legacyRate.id);

      final beforeBoundaryEligible = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 1, 0, 0, 1, 900, 250),
      );
      expect(beforeBoundaryEligible.rateId, beforeBoundary.id);

      final equalBoundary = await service.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: afterBoundary.effectiveAt,
      );
      expect(equalBoundary.rateId, afterBoundary.id);
      expect(await database.query('local_currency_rates'), hasLength(3));
      await transactions.close();
    },
  );
}

Future<Database> _openTestDatabase() => databaseFactoryFfi.openDatabase(
  inMemoryDatabasePath,
  options: OpenDatabaseOptions(singleInstance: false),
);
