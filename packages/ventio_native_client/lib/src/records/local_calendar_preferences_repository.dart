import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import '../schema/local_schema_repository.dart';
import 'local_record_field_permissions_repository.dart';

const localCalendarPreferencesTableName = 'local_calendar_preferences';

enum LocalCalendarViewMode { day, week, month }

final class LocalCalendarPreferences {
  const LocalCalendarPreferences({
    required this.mode,
    required this.startDateField,
    required this.anchorDate,
    this.endDateField,
  });

  final LocalCalendarViewMode mode;
  final String startDateField;
  final String? endDateField;

  /// A strict timezone-free YYYY-MM-DD civil date.
  final String anchorDate;
}

/// Persists a user's local calendar projection using the active workspace
/// identity, schema and S043 field permissions at each read and save.
final class LocalCalendarPreferencesRepository {
  LocalCalendarPreferencesRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    required this._fieldPermissions,
    required this._enforceLocalIdentity,
  });

  static final Expando<LocalCalendarPreferencesRepository> _byStore =
      Expando<LocalCalendarPreferencesRepository>('local-calendar-preferences');

  static void registerForStore(
    Object store,
    LocalCalendarPreferencesRepository repository,
  ) => _byStore[store] = repository;

  static LocalCalendarPreferencesRepository forStore(Object store) {
    final repository = _byStore[store];
    if (repository == null) {
      throw StateError('Local calendar preferences unavailable.');
    }
    return repository;
  }

  final LocalStoreTransactionCoordinator _transactions;
  final LocalIdentityRepository _identity;
  final LocalSchemaRepository _schema;
  final LocalRecordFieldTransactionPermissionPort _fieldPermissions;
  final bool _enforceLocalIdentity;

  static Future<void> createTable(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localCalendarPreferencesTableName (
        user_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        view_mode TEXT NOT NULL,
        start_date_field TEXT NOT NULL,
        end_date_field TEXT,
        anchor_date TEXT NOT NULL,
        PRIMARY KEY (user_id, module_id, doctype_name)
      )
    ''');
  }

  Future<LocalCalendarPreferences> read({
    required String moduleId,
    required String docTypeName,
  }) => _run(
    moduleId: moduleId,
    docTypeName: docTypeName,
    mode: null,
    startDateField: null,
    endDateField: null,
    anchorDate: null,
    persist: false,
  );

  Future<LocalCalendarPreferences> save({
    required String moduleId,
    required String docTypeName,
    required LocalCalendarViewMode mode,
    required String startDateField,
    String? endDateField,
    required String anchorDate,
  }) => _run(
    moduleId: moduleId,
    docTypeName: docTypeName,
    mode: mode,
    startDateField: startDateField,
    endDateField: endDateField,
    anchorDate: anchorDate,
    persist: true,
  );

  Future<LocalCalendarPreferences> _run({
    required String moduleId,
    required String docTypeName,
    required LocalCalendarViewMode? mode,
    required String? startDateField,
    required String? endDateField,
    required String? anchorDate,
    required bool persist,
  }) async {
    _transactions.ensureOpen();
    if (!_enforceLocalIdentity) throw _unavailable();
    if (moduleId.isEmpty || docTypeName.isEmpty) throw _unavailable();
    if (persist && !_validCivilDate(anchorDate)) throw _unavailable();
    try {
      await _identity.requireLocalPermission('platform.records.read');
      return await _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.read',
        );
        final session = _identity.authenticatedLocalSession;
        if (session == null) throw _unavailable();
        final definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
        );
        if (!definition.operations.contains('read')) throw _unavailable();
        final readableDates = <String, FieldDefinition>{};
        for (final field in definition.fields) {
          if (field.type != 'date' && field.type != 'datetime') continue;
          if (await _fieldPermissions.allowsFieldWithin(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            fieldPath: field.name,
            operation: 'read',
          )) {
            readableDates[field.name] = field;
          }
        }
        if (readableDates.isEmpty) throw _unavailable();

        final rows = await transaction.query(
          localCalendarPreferencesTableName,
          columns: const [
            'view_mode',
            'start_date_field',
            'end_date_field',
            'anchor_date',
          ],
          where: 'user_id = ? AND module_id = ? AND doctype_name = ?',
          whereArgs: [session.userId, moduleId, docTypeName],
          limit: 1,
        );

        final LocalCalendarPreferences preferences;
        if (persist) {
          final selectedMode = mode;
          final selectedStart = startDateField;
          final selectedAnchor = anchorDate;
          if (selectedMode == null ||
              selectedStart == null ||
              !readableDates.containsKey(selectedStart) ||
              (endDateField != null &&
                  (endDateField == selectedStart ||
                      !readableDates.containsKey(endDateField)))) {
            throw _unavailable();
          }
          preferences = LocalCalendarPreferences(
            mode: selectedMode,
            startDateField: selectedStart,
            endDateField: endDateField,
            anchorDate: selectedAnchor!,
          );
          await transaction.insert(
            localCalendarPreferencesTableName,
            {
              'user_id': session.userId,
              'module_id': moduleId,
              'doctype_name': docTypeName,
              'view_mode': selectedMode.name,
              'start_date_field': selectedStart,
              'end_date_field': endDateField,
              'anchor_date': selectedAnchor,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else if (rows.isNotEmpty) {
          final row = rows.single;
          final storedMode = _decodeMode(row['view_mode']);
          final storedStart = row['start_date_field'];
          final storedEnd = row['end_date_field'];
          final storedAnchor = row['anchor_date'];
          if (storedMode == null ||
              storedStart is! String ||
              !readableDates.containsKey(storedStart) ||
              (storedEnd != null &&
                  (storedEnd is! String ||
                      storedEnd == storedStart ||
                      !readableDates.containsKey(storedEnd))) ||
              storedAnchor is! String ||
              !_validCivilDate(storedAnchor)) {
            throw _unavailable();
          }
          preferences = LocalCalendarPreferences(
            mode: storedMode,
            startDateField: storedStart,
            endDateField: storedEnd as String?,
            anchorDate: storedAnchor,
          );
        } else {
          final now = DateTime.now();
          preferences = LocalCalendarPreferences(
            mode: LocalCalendarViewMode.month,
            startDateField: readableDates.keys.first,
            anchorDate: _formatCivilDate(now),
          );
        }
        return preferences;
      });
    } on Object {
      throw _unavailable();
    }
  }

  LocalCalendarViewMode? _decodeMode(Object? value) {
    if (value is! String) return null;
    for (final mode in LocalCalendarViewMode.values) {
      if (mode.name == value) return mode;
    }
    return null;
  }

  bool _validCivilDate(String? value) {
    if (value == null) return false;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return false;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    if (year == 0 || month < 1 || month > 12 || day < 1 || day > 31) {
      return false;
    }
    final utc = DateTime.utc(year, month, day);
    return utc.year == year && utc.month == month && utc.day == day;
  }

  String _formatCivilDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  ExtensionStoreException _unavailable() => const ExtensionStoreException(
    'LOCAL_CALENDAR_PREFERENCES_UNAVAILABLE',
    'Local calendar preferences are unavailable for the current session.',
  );
}
