// S082 store wiring and reopen coverage. Source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S082-STORE01 currency service persists through local store reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ventio-currency-',
      );
      final path = '${directory.path}/workspace.db';
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await store.createLocalWorkspace(
        workspaceName: 'Currency workspace',
        ownerDisplayName: 'Local owner',
        username: 'owner',
        password: 'A-secure-local-password-123!',
      );
      final usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
      final eur = CurrencyDefinition(code: 'EUR', decimalScale: 2);
      await store.currencies.registerCurrency(currency: usd);
      await store.currencies.registerCurrency(currency: eur);
      await store.currencies.recordRate(
        rate: CurrencyRateRecord(
          id: 'usd_eur_store_test',
          baseCurrency: 'USD',
          quoteCurrency: 'EUR',
          rateCoefficient: BigInt.from(92),
          rateScale: 2,
          effectiveAt: DateTime.utc(2026, 1, 1),
          source: 'approved rate sheet',
        ),
      );
      final snapshot = await store.currencies.resolveRate(
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        effectiveAt: DateTime.utc(2026, 1, 15),
      );
      final conversion = CurrencyConversionResult.convert(
        amount: MoneyAmount.fromMajorUnits(10.25, usd),
        targetCurrency: eur,
        rate: snapshot,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      await store.currencies.postConversion(
        transactionId: 'invoice-store-test',
        conversion: conversion,
      );
      await store.close();

      final reopened = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await reopened.authenticateLocalOwner(
        username: 'owner',
        password: 'A-secure-local-password-123!',
      );
      expect(
        (await reopened.currencies.listCurrencies()).map((item) => item.code),
        containsAll(['USD', 'EUR']),
      );
      expect(
        (await reopened.currencies.getConversion(
          'invoice-store-test',
        ))?.toJson(),
        conversion.toJson(),
      );
      await reopened.close();
      await directory.delete(recursive: true);
    },
  );
}
