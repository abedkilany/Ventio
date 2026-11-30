import 'package:ventio_core/ventio_core.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import 'application_catalog_repository.dart';
import 'local_extension.dart';
import '../records/local_record_models.dart';
import '../schema/schema_models.dart';


/// Owns local application activation and enabled/disabled/uninstalled state
/// changes. Install/update/rollback remain separate atomic use cases.
class LocalApplicationLifecycleRepository {
  const LocalApplicationLifecycleRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalIdentityStorePort identity,
    required LocalApplicationCatalogRepository catalog,
    required LocalRecordDataPort records,
    required LocalNumberingPort numbering,
    required DateTime Function() clock,
  }) : _transactions = transactions,
       _identity = identity,
       _catalog = catalog,
       _records = records,
       _numbering = numbering,
       _clock = clock;

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;
  final LocalApplicationCatalogRepository _catalog;
  final LocalRecordDataPort _records;
  final LocalNumberingPort _numbering;
  final DateTime Function() _clock;

  Future<void> activate(String moduleId) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.extensions.manage');
    await _transactions.runRetryingWrite((transaction) async {
      final module = await transaction.query(
        localExtensionsTableName,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (module.isEmpty) throw StateError('Unknown extension: $moduleId');
      final extension = LocalExtension.fromRow(module.single);
      if (!extension.isInstalled) {
        throw const ExtensionStoreException(
          'APPLICATION_UNINSTALLED',
          'Import the local package to reinstall this application before activation.',
        );
      }
      await _catalog.validateDependenciesActive(transaction, extension.dependencies);
      final definitions = await transaction.query(
        localDocTypesTableName,
        columns: const ['metadata_json'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      if (definitions.isEmpty) {
        throw const ExtensionStoreException(
          'EMPTY_EXTENSION',
          'Add at least one DocType before activating this extension.',
        );
      }
      for (final row in definitions) {
        final definition = DocTypeDefinition.fromJson(
          decodeStoredMap(row['metadata_json']),
        );
        await _records.validateExistingUniqueConstraints(transaction, definition);
        await _records.validateStoredHierarchyGraph(transaction, definition);
        if (definition.namingSeries != null) {
          await _numbering.validateNumberingHistory(
            transaction,
            series: definition.namingSeries!,
            moduleId: definition.moduleId,
            docTypeName: definition.name,
          );
          await _numbering.validateExistingNumberingRecords(transaction, definition);
        }
      }
      await transaction.update(
        localExtensionsTableName,
        {
          'state': ExtensionState.active.databaseValue,
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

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
