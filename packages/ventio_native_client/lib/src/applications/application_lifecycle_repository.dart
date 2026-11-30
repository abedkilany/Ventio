import 'package:sqflite_common/sqlite_api.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import 'application_catalog_repository.dart';
import 'local_extension.dart';


/// Owns the independent enabled/disabled/uninstalled catalog state changes.
/// Install/update/rollback remain a separate atomic use case until their
/// schema and record-data ports are wired as one transaction unit.
class LocalApplicationLifecycleRepository {
  const LocalApplicationLifecycleRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalIdentityStorePort identity,
    required LocalApplicationCatalogRepository catalog,
    required DateTime Function() clock,
  }) : _transactions = transactions,
       _identity = identity,
       _catalog = catalog,
       _clock = clock;

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;
  final LocalApplicationCatalogRepository _catalog;
  final DateTime Function() _clock;

  Future<void> disable(String moduleId) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.extensions.manage');
    await _transactions.runRetryingWrite((transaction) async {
      final modules = await transaction.query(
        localExtensionsTableName,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
      await _catalog.ensureNoActiveDependents(transaction, moduleId);
      await transaction.update(
        localExtensionsTableName,
        {
          'state': ExtensionState.disabled.databaseValue,
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  Future<void> uninstall(String moduleId) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.extensions.manage');
    await _transactions.runRetryingWrite((transaction) async {
      final modules = await transaction.query(
        localExtensionsTableName,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
      if (modules.single['installation_state'] == 'UNINSTALLED') return;
      await _catalog.ensureNoDependents(transaction, moduleId);
      await transaction.update(
        localExtensionsTableName,
        {
          'state': ExtensionState.disabled.databaseValue,
          'installation_state': 'UNINSTALLED',
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }
}
