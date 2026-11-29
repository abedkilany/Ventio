part of '../local_extension_store.dart';

String _numberingScopeKey(DocumentNamingSeries series, RecordScope scope) =>
    switch (series.scope) {
      'organization' => 'organization:${scope.organizationId}',
      'company' => 'company:${scope.organizationId}:${scope.companyId}',
      'branch' =>
        'branch:${scope.organizationId}:${scope.companyId}:${scope.branchId}',
      _ => 'global',
    };

String _numberingPeriodKey(
  DocumentNamingSeries series,
  DateTime date,
) => switch (series.resetPolicy) {
  'yearly' => date.year.toString().padLeft(4, '0'),
  'monthly' =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}',
  _ => '',
};

String _numberingFingerprint(DocumentNamingSeries series) => canonicalJson({
  'seriesId': series.seriesId,
  'field': series.field,
  'prefix': series.prefix,
  'padding': series.padding,
  'dateFormat': series.dateFormat,
  'resetPolicy': series.resetPolicy,
  'gapPolicy': series.gapPolicy,
  'scope': series.scope,
});

extension LocalNumbering on LocalExtensionStore {
  Future<void> _validateNumberingHistory(
    DatabaseExecutor executor, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
  }) async {
    final workspaceRows = await executor.query(
      _localWorkspaceTable,
      columns: const ['workspace_id'],
      where: 'singleton = 1',
      limit: 1,
    );
    final workspaceId = workspaceRows.isEmpty
        ? 'uninitialized-workspace'
        : workspaceRows.single['workspace_id']! as String;
    final rows = await executor.query(
      _localNumberingTable,
      columns: const ['config_fingerprint'],
      where: 'workspace_id = ? AND module_id = ? AND doctype_name = ?',
      whereArgs: [workspaceId, moduleId, docTypeName],
    );
    if (rows.any(
      (row) => row['config_fingerprint'] != _numberingFingerprint(series),
    )) {
      throw const ExtensionStoreException(
        'NUMBERING_CONFIGURATION_CONFLICT',
        'The numbering configuration changed after values were allocated.',
      );
    }
  }

  Future<void> _validateExistingNumberingRecords(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
  ) async {
    final series = definition.namingSeries;
    if (series == null) return;
    final rows = await executor.query(
      _recordsTable,
      columns: const [
        'record_id',
        'organization_id',
        'company_id',
        'branch_id',
        'data_json',
      ],
      where: 'module_id = ? AND doctype_name = ? AND is_deleted = 0',
      whereArgs: [definition.moduleId, definition.name],
    );
    final seen = <String>{};
    for (final row in rows) {
      final raw = jsonDecode(row['data_json']! as String);
      if (raw is! Map || raw[series.field] is! String) continue;
      final value = raw[series.field] as String;
      if (value.startsWith('LOCAL-')) continue;
      final key = switch (series.scope) {
        'organization' => '${row['organization_id']}:$value',
        'company' => '${row['organization_id']}:${row['company_id']}:$value',
        'branch' =>
          '${row['organization_id']}:${row['company_id']}:${row['branch_id']}:$value',
        _ => value,
      };
      if (!seen.add(key)) {
        throw const ExtensionStoreException(
          'NUMBERING_EXISTING_COLLISION',
          'Existing records contain duplicate assigned numbers in the configured sequence scope.',
        );
      }
    }
  }

  Future<void> _reclaimLatestDeletedNumber(
    Transaction transaction, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, Object?> deletedRow,
    required String recordId,
  }) async {
    final raw = deletedRow['data_json'];
    if (raw is! String) return;
    final data = jsonDecode(raw);
    if (data is! Map || data[series.field] is! String) return;
    final createdAt = DateTime.parse(
      deletedRow['created_at_utc']! as String,
    ).toUtc();
    final workspaceRows = await transaction.query(
      _localWorkspaceTable,
      columns: const ['workspace_id'],
      where: 'singleton = 1',
      limit: 1,
    );
    final workspaceId = workspaceRows.isEmpty
        ? 'uninitialized-workspace'
        : workspaceRows.single['workspace_id']! as String;
    final scopeKey = _numberingScopeKey(series, scope);
    final periodKey = _numberingPeriodKey(series, createdAt);
    final counterRows = await transaction.query(
      _localNumberingTable,
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND series_id = ? AND scope_key = ? AND period_key = ?''',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        series.seriesId,
        scopeKey,
        periodKey,
      ],
      limit: 1,
    );
    if (counterRows.isEmpty ||
        counterRows.single['config_fingerprint'] !=
            _numberingFingerprint(series)) {
      return;
    }
    final nextValue = counterRows.single['next_value']! as int;
    final latestValue = nextValue - 1;
    if (latestValue < 1 ||
        series.formatNumber(latestValue, date: createdAt) !=
            data[series.field]) {
      return;
    }
    final scopeRows = await transaction.query(
      _recordsTable,
      columns: const ['record_id', 'data_json'],
      where:
          '''module_id = ? AND doctype_name = ? AND is_deleted = 0
        ${series.scope == 'organization' ? 'AND organization_id = ?' : ''}
        ${series.scope == 'company' ? 'AND organization_id = ? AND company_id = ?' : ''}
        ${series.scope == 'branch' ? 'AND organization_id = ? AND company_id = ? AND branch_id = ?' : ''}''',
      whereArgs: [
        moduleId,
        docTypeName,
        if (series.scope != 'doctype') scope.organizationId,
        if (series.scope == 'company' || series.scope == 'branch')
          scope.companyId,
        if (series.scope == 'branch') scope.branchId,
      ],
    );
    for (final row in scopeRows) {
      if (row['record_id'] == recordId) continue;
      final other = jsonDecode(row['data_json']! as String);
      if (other is Map && other[series.field] == data[series.field]) return;
    }
    await transaction.update(
      _localNumberingTable,
      {'next_value': latestValue},
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND series_id = ? AND scope_key = ? AND period_key = ?
        AND next_value = ?''',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        series.seriesId,
        scopeKey,
        periodKey,
        nextValue,
      ],
    );
  }

  /// Resets a sequence only before any record of that DocType exists. This
  /// prevents an operator reset from reissuing a previously assigned number.
  Future<void> resetDocumentNumberSequence({
    required String moduleId,
    required String docTypeName,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.update');
    await _runLocalWriteTransaction((transaction) async {
      final metadata = await _loadActiveDocType(
        transaction,
        moduleId,
        docTypeName,
      );
      final series = DocTypeDefinition.fromJson(metadata).namingSeries;
      if (series == null) return;
      final records = await transaction.query(
        _recordsTable,
        columns: const ['record_id'],
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [moduleId, docTypeName],
        limit: 1,
      );
      if (records.isNotEmpty) {
        throw const ExtensionStoreException(
          'NUMBERING_RESET_NOT_SAFE',
          'The sequence cannot be reset while records with assigned numbers exist.',
        );
      }
      final workspaceRows = await transaction.query(
        _localWorkspaceTable,
        columns: const ['workspace_id'],
        where: 'singleton = 1',
        limit: 1,
      );
      final workspaceId = workspaceRows.isEmpty
          ? 'uninitialized-workspace'
          : workspaceRows.single['workspace_id']! as String;
      await transaction.delete(
        _localNumberingTable,
        where:
            'workspace_id = ? AND module_id = ? AND doctype_name = ? AND series_id = ?',
        whereArgs: [workspaceId, moduleId, docTypeName, series.seriesId],
      );
    });
  }

  Future<String> _allocateNumber(
    Transaction transaction, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required DateTime at,
  }) async {
    final workspaceRows = await transaction.query(
      _localWorkspaceTable,
      columns: const ['workspace_id'],
      where: 'singleton = 1',
      limit: 1,
    );
    // Legacy disposable stores without an initialized workspace still keep
    // counters in their own SQLite file. A real standalone workspace always
    // has a durable UUID here.
    final workspaceId = workspaceRows.isEmpty
        ? 'uninitialized-workspace'
        : workspaceRows.single['workspace_id']! as String;
    final scopeKey = _numberingScopeKey(series, scope);
    final periodKey = _numberingPeriodKey(series, at.toUtc());
    final fingerprint = _numberingFingerprint(series);
    final configuredRows = await transaction.query(
      _localNumberingTable,
      columns: const ['config_fingerprint'],
      where: 'workspace_id = ? AND module_id = ? AND doctype_name = ?',
      whereArgs: [workspaceId, moduleId, docTypeName],
    );
    if (configuredRows.any((row) => row['config_fingerprint'] != fingerprint)) {
      throw const ExtensionStoreException(
        'NUMBERING_CONFIGURATION_CONFLICT',
        'The numbering configuration changed after values were allocated.',
      );
    }
    final identity = '''workspace_id = ? AND module_id = ? AND doctype_name = ?
      AND series_id = ? AND scope_key = ? AND period_key = ?''';
    final args = [
      workspaceId,
      moduleId,
      docTypeName,
      series.seriesId,
      scopeKey,
      periodKey,
    ];
    final rows = await transaction.query(
      _localNumberingTable,
      where: identity,
      whereArgs: args,
      limit: 1,
    );
    final maximum = pow(10, series.padding).toInt() - 1;
    await _validateNumberingHistory(
      transaction,
      series: series,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    // Legacy records and allocations from earlier periods can predate this counter.
    // Preview calls this same selector without advancing the counter.
    final number = await _selectAvailableNumber(
      transaction,
      series: series,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      at: at,
      start: rows.isEmpty ? 1 : rows.single['next_value']! as int,
    );
    if (number > maximum) {
      throw const ExtensionStoreException(
        'NUMBERING_SEQUENCE_EXHAUSTED',
        'The configured document number sequence is exhausted.',
      );
    }
    if (rows.isNotEmpty && rows.single['config_fingerprint'] != fingerprint) {
      throw const ExtensionStoreException(
        'NUMBERING_CONFIGURATION_CONFLICT',
        'The numbering configuration changed after values were allocated.',
      );
    }
    if (rows.isEmpty) {
      await transaction.insert(_localNumberingTable, {
        'workspace_id': workspaceId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'series_id': series.seriesId,
        'scope_key': scopeKey,
        'period_key': periodKey,
        'next_value': number + 1,
        'config_fingerprint': fingerprint,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    } else {
      await transaction.update(
        _localNumberingTable,
        {'next_value': number + 1},
        where: identity,
        whereArgs: args,
      );
    }
    return series.formatNumber(number, date: at);
  }

  Future<int> _peekNumber(
    DatabaseExecutor executor, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required DateTime at,
  }) async {
    final workspaceRows = await executor.query(
      _localWorkspaceTable,
      columns: const ['workspace_id'],
      where: 'singleton = 1',
      limit: 1,
    );
    final workspaceId = workspaceRows.isEmpty
        ? 'uninitialized-workspace'
        : workspaceRows.single['workspace_id']! as String;
    await _validateNumberingHistory(
      executor,
      series: series,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    final rows = await executor.query(
      _localNumberingTable,
      columns: const ['next_value', 'config_fingerprint'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND series_id = ? AND scope_key = ? AND period_key = ?''',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        series.seriesId,
        _numberingScopeKey(series, scope),
        _numberingPeriodKey(series, at.toUtc()),
      ],
      limit: 1,
    );
    if (rows.isNotEmpty &&
        rows.single['config_fingerprint'] != _numberingFingerprint(series)) {
      throw const ExtensionStoreException(
        'NUMBERING_CONFIGURATION_CONFLICT',
        'The numbering configuration changed after values were allocated.',
      );
    }
    return _selectAvailableNumber(
      executor,
      series: series,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      at: at,
      start: rows.isEmpty ? 1 : rows.single['next_value']! as int,
    );
  }

  Future<int> _selectAvailableNumber(
    DatabaseExecutor executor, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required DateTime at,
    required int start,
  }) async {
    final existing = await executor.query(
      _recordsTable,
      columns: const [
        'organization_id',
        'company_id',
        'branch_id',
        'data_json',
      ],
      where: 'module_id = ? AND doctype_name = ? AND is_deleted = 0',
      whereArgs: [moduleId, docTypeName],
    );
    bool isUsed(int candidate) {
      final display = series.formatNumber(candidate, date: at);
      return existing.any((row) {
        final sameScope = switch (series.scope) {
          'organization' => row['organization_id'] == scope.organizationId,
          'company' =>
            row['organization_id'] == scope.organizationId &&
                row['company_id'] == scope.companyId,
          'branch' =>
            row['organization_id'] == scope.organizationId &&
                row['company_id'] == scope.companyId &&
                row['branch_id'] == scope.branchId,
          _ => true,
        };
        if (!sameScope) return false;
        final values = jsonDecode(row['data_json']! as String);
        return values is Map && values[series.field] == display;
      });
    }

    var candidate = start;
    final maximum = pow(10, series.padding).toInt() - 1;
    while (candidate <= maximum && isUsed(candidate)) {
      candidate++;
    }
    return candidate;
  }

  /// Shows the next local number without advancing its persistent counter.
  Future<String?> previewDocumentNumber({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    DateTime? at,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    scope.validate();
    final metadata = await _loadActiveDocType(_database, moduleId, docTypeName);
    final series = DocTypeDefinition.fromJson(metadata).namingSeries;
    if (series == null) return null;
    final now = (at ?? _clock()).toUtc();
    final next = await _peekNumber(
      _database,
      series: series,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      at: now,
    );
    final maximum = pow(10, series.padding).toInt() - 1;
    if (next > maximum) {
      throw const ExtensionStoreException(
        'NUMBERING_SEQUENCE_EXHAUSTED',
        'The configured document number sequence is exhausted.',
      );
    }
    return series.formatNumber(next, date: now);
  }
}
