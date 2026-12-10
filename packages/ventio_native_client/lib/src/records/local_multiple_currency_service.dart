import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';

/// The store adapts its verified identity and permission policy to this port.
/// Callers cannot choose an audit actor or bypass permission checks.
abstract interface class LocalCurrencyAuthorizationPort {
  String? get localAuditActorUserId;
  Future<void> requirePermission(DatabaseExecutor executor, String permission);
}

/// Currency catalog, rate book and posted conversion persistence on the
/// existing local store transaction boundary. No second database is opened.
class LocalMultipleCurrencyService {
  LocalMultipleCurrencyService({
    required this._transactions,
    required this._authorization,
    required this._utcNow,
  });

  static const maxCatalogRows = 1000;
  static const _readPermission = 'platform.extensions.read';
  static const _managePermission = 'platform.extensions.manage';
  // DateTime.toIso8601String persists UTC fractions as absent, 3 digits, or
  // 6 digits. Normalize every stored value to a fixed-width microsecond key so
  // SQLite compares instants rather than the variable-width serialized text.
  // This expression index also covers existing v28 history without a rewrite.
  static const _effectiveAtOrderKey = """
    substr(effective_at_utc, 1, 19) ||
    substr((CASE WHEN substr(effective_at_utc, 20, 1) = '.'
      THEN substr(effective_at_utc, 21, instr(effective_at_utc, 'Z') - 21)
      ELSE '' END) || '000000', 1, 6)
  """;

  final LocalStoreTransactionBoundary _transactions;
  final LocalCurrencyAuthorizationPort _authorization;
  final DateTime Function() _utcNow;

  /// Must be invoked from the owning store's existing schema migration.
  static Future<void> createTables(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS local_currencies (
        code TEXT PRIMARY KEY,
        decimal_scale INTEGER NOT NULL CHECK(decimal_scale BETWEEN 0 AND 9),
        registered_at_utc TEXT NOT NULL,
        registered_by TEXT NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS local_currency_rates (
        id TEXT PRIMARY KEY,
        base_currency TEXT NOT NULL REFERENCES local_currencies(code),
        quote_currency TEXT NOT NULL REFERENCES local_currencies(code),
        effective_at_utc TEXT NOT NULL,
        rate_json TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        created_by TEXT NOT NULL,
        UNIQUE(base_currency, quote_currency, effective_at_utc),
        CHECK(base_currency <> quote_currency)
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_currency_rates_effective
      ON local_currency_rates(base_currency, quote_currency, effective_at_utc)
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_currency_rates_effective_ordered
      ON local_currency_rates(
        base_currency,
        quote_currency,
        ($_effectiveAtOrderKey) DESC,
        id DESC
      )
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_currency_rates_no_update
      BEFORE UPDATE ON local_currency_rates
      BEGIN
        SELECT RAISE(ABORT, 'currency rate history is immutable');
      END
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_currency_rates_no_delete
      BEFORE DELETE ON local_currency_rates
      BEGIN
        SELECT RAISE(ABORT, 'currency rate history is immutable');
      END
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS local_currency_transactions (
        transaction_id TEXT PRIMARY KEY,
        conversion_json TEXT NOT NULL,
        revision INTEGER NOT NULL CHECK(revision >= 1),
        posted_at_utc TEXT NOT NULL,
        posted_by TEXT NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS local_currency_revaluations (
        audit_id TEXT PRIMARY KEY,
        transaction_id TEXT NOT NULL REFERENCES local_currency_transactions(transaction_id),
        revision INTEGER NOT NULL CHECK(revision >= 2),
        audit_json TEXT NOT NULL,
        UNIQUE(transaction_id, revision)
      )
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_currency_revaluations_no_update
      BEFORE UPDATE ON local_currency_revaluations
      BEGIN
        SELECT RAISE(ABORT, 'currency revaluation history is immutable');
      END
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_currency_revaluations_no_delete
      BEFORE DELETE ON local_currency_revaluations
      BEGIN
        SELECT RAISE(ABORT, 'currency revaluation history is immutable');
      END
    ''');
  }

  Future<List<CurrencyDefinition>> listCurrencies() async =>
      _transactions.runReadTransaction((transaction) async {
        await _authorization.requirePermission(transaction, _readPermission);
        final rows = await transaction.query(
          'local_currencies',
          columns: const ['code', 'decimal_scale'],
          orderBy: 'code ASC',
          limit: maxCatalogRows,
        );
        return List.unmodifiable(rows.map(_currencyFromRow));
      });

  Future<CurrencyDefinition> registerCurrency({
    required CurrencyDefinition currency,
  }) => _transactions.runRetryingWrite((transaction) async {
    await _authorization.requirePermission(transaction, _managePermission);
    final actor = _actor();
    final now = _now();
    await transaction.insert('local_currencies', {
      'code': currency.code,
      'decimal_scale': currency.decimalScale,
      'registered_at_utc': now.toIso8601String(),
      'registered_by': actor,
    }, conflictAlgorithm: ConflictAlgorithm.abort);
    return currency;
  });

  Future<CurrencyRateRecord> recordRate({required CurrencyRateRecord rate}) =>
      _transactions.runRetryingWrite((transaction) async {
        await _authorization.requirePermission(transaction, _managePermission);
        final actor = _actor();
        final currencies = await transaction.query(
          'local_currencies',
          columns: const ['code'],
          where: 'code IN (?, ?)',
          whereArgs: [rate.baseCurrency, rate.quoteCurrency],
          limit: 2,
        );
        if (currencies.length != 2) {
          throw const ContractError(
            'UNKNOWN_CURRENCY',
            'Both rate currencies must be registered.',
          );
        }
        await transaction.insert('local_currency_rates', {
          'id': rate.id,
          'base_currency': rate.baseCurrency,
          'quote_currency': rate.quoteCurrency,
          'effective_at_utc': rate.effectiveAt.toIso8601String(),
          'rate_json': jsonEncode(rate.toJson()),
          'created_at_utc': _now().toIso8601String(),
          'created_by': actor,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
        return rate;
      });

  Future<CurrencyRateSnapshot> resolveRate({
    required String baseCurrency,
    required String quoteCurrency,
    required DateTime effectiveAt,
  }) => _transactions.runReadTransaction((transaction) async {
    await _authorization.requirePermission(transaction, _readPermission);
    if (!effectiveAt.isUtc) {
      throw const ContractError('INVALID_CURRENCY', 'Rate time must be UTC.');
    }
    final effectiveAtKey = _canonicalUtcOrderKey(effectiveAt);
    final rows = await transaction.query(
      'local_currency_rates',
      columns: const ['rate_json'],
      where:
          'base_currency = ? AND quote_currency = ? AND ($_effectiveAtOrderKey) <= ?',
      whereArgs: [baseCurrency, quoteCurrency, effectiveAtKey],
      orderBy: '($_effectiveAtOrderKey) DESC, id DESC',
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ContractError(
        'CURRENCY_RATE_MISSING',
        'No effective rate is registered.',
      );
    }
    final record = CurrencyRateRecord.fromJson(
      jsonDecode(rows.single['rate_json'] as String),
    );
    return record.snapshot(capturedAt: _now());
  });

  Future<CurrencyConversionResult> postConversion({
    required String transactionId,
    required CurrencyConversionResult conversion,
  }) => _transactions.runRetryingWrite((transaction) async {
    await _authorization.requirePermission(transaction, _managePermission);
    final actor = _actor();
    final postedAt = _now();
    final validatedConversion = CurrencyConversionResult.fromJson(
      conversion.toJson(),
    );
    if (validatedConversion.rateSnapshot.capturedAt.isAfter(postedAt)) {
      throw const ContractError(
        'INVALID_CURRENCY',
        'Conversion snapshot is from the future.',
      );
    }
    await _requireConfiguredAmount(transaction, validatedConversion.source);
    await _requireConfiguredAmount(transaction, validatedConversion.converted);
    await _requirePersistedSnapshot(
      transaction,
      validatedConversion.rateSnapshot,
    );
    await transaction.insert('local_currency_transactions', {
      'transaction_id': _requireId(transactionId),
      'conversion_json': jsonEncode(validatedConversion.toJson()),
      'revision': 1,
      'posted_at_utc': postedAt.toIso8601String(),
      'posted_by': actor,
    }, conflictAlgorithm: ConflictAlgorithm.abort);
    return validatedConversion;
  });

  Future<CurrencyRevaluationAudit> revalueTransaction({
    required String transactionId,
    required String auditId,
    required CurrencyRateSnapshot replacementRate,
    required CurrencyRoundingMode roundingMode,
    required String reason,
  }) => _transactions.runRetryingWrite((transaction) async {
    await _authorization.requirePermission(transaction, _managePermission);
    final actor = _actor();
    final rows = await transaction.query(
      'local_currency_transactions',
      columns: const ['conversion_json', 'revision'],
      where: 'transaction_id = ?',
      whereArgs: [_requireId(transactionId)],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ContractError(
        'CURRENCY_TRANSACTION_MISSING',
        'Posted conversion was not found.',
      );
    }
    final previous = CurrencyConversionResult.fromJson(
      jsonDecode(rows.single['conversion_json'] as String),
    );
    await _requireConfiguredAmount(transaction, previous.source);
    await _requireConfiguredAmount(transaction, previous.converted);
    await _requirePersistedSnapshot(transaction, replacementRate);
    final revision = rows.single['revision'] as int;
    final audit = CurrencyRevaluationAudit.create(
      id: _requireId(auditId),
      transactionId: transactionId,
      actorId: actor,
      revaluedAt: _now(),
      reason: reason,
      previous: previous,
      replacementRate: replacementRate,
      roundingMode: roundingMode,
    );
    final nextRevision = revision + 1;
    await transaction.insert('local_currency_revaluations', {
      'audit_id': audit.id,
      'transaction_id': transactionId,
      'revision': nextRevision,
      'audit_json': jsonEncode(audit.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.abort);
    final updatedRows = await transaction.update(
      'local_currency_transactions',
      {
        'conversion_json': jsonEncode(audit.replacement.toJson()),
        'revision': nextRevision,
      },
      where: 'transaction_id = ? AND revision = ?',
      whereArgs: [transactionId, revision],
    );
    if (updatedRows != 1) {
      throw const ContractError(
        'CURRENCY_REVISION_CONFLICT',
        'The posted conversion changed during revaluation.',
      );
    }
    return audit;
  });

  Future<CurrencyConversionResult?> getConversion(String transactionId) async =>
      _transactions.runReadTransaction((transaction) async {
        await _authorization.requirePermission(transaction, _readPermission);
        final rows = await transaction.query(
          'local_currency_transactions',
          columns: const ['conversion_json'],
          where: 'transaction_id = ?',
          whereArgs: [_requireId(transactionId)],
          limit: 1,
        );
        if (rows.isEmpty) return null;
        return CurrencyConversionResult.fromJson(
          jsonDecode(rows.single['conversion_json'] as String),
        );
      });

  Future<List<CurrencyRevaluationAudit>> listRevaluations(
    String transactionId, {
    int limit = 100,
  }) async {
    if (limit < 1 || limit > 500) {
      throw const ContractError(
        'INVALID_CURRENCY',
        'Revaluation history limit is outside the supported range.',
      );
    }
    return _transactions.runReadTransaction((transaction) async {
      await _authorization.requirePermission(transaction, _readPermission);
      final rows = await transaction.query(
        'local_currency_revaluations',
        columns: const ['audit_json'],
        where: 'transaction_id = ?',
        whereArgs: [_requireId(transactionId)],
        orderBy: 'revision ASC',
        limit: limit,
      );
      return List.unmodifiable(
        rows.map(
          (row) => CurrencyRevaluationAudit.fromJson(
            jsonDecode(row['audit_json'] as String),
          ),
        ),
      );
    });
  }

  String _actor() {
    final actor = _authorization.localAuditActorUserId;
    if (actor == null || actor.trim().isEmpty) {
      throw const ContractError(
        'AUTHENTICATION_REQUIRED',
        'A verified local actor is required.',
      );
    }
    return actor;
  }

  DateTime _now() {
    final now = _utcNow();
    if (!now.isUtc) throw StateError('The injected clock must return UTC.');
    return now;
  }

  static String _requireId(String value) {
    if (value.trim().isEmpty || value.length > 128) {
      throw const ContractError(
        'INVALID_CURRENCY',
        'Currency record ID is invalid.',
      );
    }
    return value;
  }

  static CurrencyDefinition _currencyFromRow(Map<String, Object?> row) =>
      CurrencyDefinition(
        code: row['code'] as String,
        decimalScale: row['decimal_scale'] as int,
      );

  Future<void> _requireConfiguredAmount(
    DatabaseExecutor executor,
    MoneyAmount amount,
  ) async {
    final rows = await executor.query(
      'local_currencies',
      columns: const ['decimal_scale'],
      where: 'code = ?',
      whereArgs: [amount.currencyCode],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['decimal_scale'] != amount.decimalScale) {
      throw const ContractError(
        'UNKNOWN_CURRENCY',
        'Posted money must match a registered currency and scale.',
      );
    }
  }

  Future<void> _requirePersistedSnapshot(
    DatabaseExecutor executor,
    CurrencyRateSnapshot snapshot,
  ) async {
    final rows = await executor.query(
      'local_currency_rates',
      columns: const ['rate_json'],
      where: 'id = ?',
      whereArgs: [snapshot.rateId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ContractError(
        'CURRENCY_RATE_MISSING',
        'Rate snapshot is not registered.',
      );
    }
    final record = CurrencyRateRecord.fromJson(
      jsonDecode(rows.single['rate_json'] as String),
    );
    if (record.baseCurrency != snapshot.baseCurrency ||
        record.quoteCurrency != snapshot.quoteCurrency ||
        record.rateCoefficient != snapshot.rateCoefficient ||
        record.rateScale != snapshot.rateScale ||
        record.effectiveAt != snapshot.effectiveAt ||
        record.source != snapshot.source) {
      throw const ContractError(
        'INVALID_CURRENCY',
        'Rate snapshot differs from the registered rate.',
      );
    }
  }

  static String _canonicalUtcOrderKey(DateTime value) {
    final serialized = value.toIso8601String();
    final fractionStart = serialized.indexOf('.');
    final wholeSecond = fractionStart < 0
        ? serialized.substring(0, 19)
        : serialized.substring(0, fractionStart);
    final fraction = fractionStart < 0
        ? ''
        : serialized.substring(fractionStart + 1, serialized.length - 1);
    return '$wholeSecond${fraction.padRight(6, '0')}';
  }
}
