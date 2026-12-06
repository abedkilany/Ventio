import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../records/local_record_field_permissions_repository.dart';

/// SQLite table to create in the store's next schema migration.
const stage091PrintTemplateStatesTableName =
    'local_print_template_states';

/// Loads the current installed package and active schema using the supplied
/// transaction. Implementations must not retain [executor].
abstract interface class Stage091PrintTemplateContextPort {
  Future<Stage091PrintTemplateContext> loadWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
  });
}

class Stage091PrintTemplateContext {
  const Stage091PrintTemplateContext({
    required this.catalog,
    required this.docTypes,
  });

  final PrintTemplateCatalog catalog;
  final List<DocTypeDefinition> docTypes;
}

/// Persisted user copies and the user's selected default for one DocType.
/// Packaged catalog templates remain immutable in the imported extension.
class Stage091PrintTemplateState {
  Stage091PrintTemplateState({
    required this.docTypeName,
    required List<PrintTemplateInstance> instances,
    required this.defaultInstanceId,
  }) : instances = List.unmodifiable(instances) {
    if (!RegExp(r'^[A-Z][A-Za-z0-9_]*$').hasMatch(docTypeName) ||
        instances.length > PrintFormatDefinition.maxFormatsPerBundle ||
        instances.any((instance) => instance.format.docType != docTypeName) ||
        instances.map((instance) => instance.format.id).toSet().length !=
            instances.length ||
        (defaultInstanceId != null &&
            !instances.any((instance) =>
                instance.format.id == defaultInstanceId))) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_STATE',
        'The saved template instances or default are incompatible.',
      );
    }
  }

  final String docTypeName;
  final List<PrintTemplateInstance> instances;
  final String? defaultInstanceId;

  factory Stage091PrintTemplateState.empty(String docTypeName) =>
      Stage091PrintTemplateState(
        docTypeName: docTypeName,
        instances: const [],
        defaultInstanceId: null,
      );

  factory Stage091PrintTemplateState.fromJson(
    Map<String, dynamic> json, {
    required String docTypeName,
    required PrintTemplateCatalog catalog,
    required List<DocTypeDefinition> currentDocTypes,
  }) {
    if (json.keys.any((key) => !{'instances', 'defaultInstanceId'}.contains(key))) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_STATE',
        'The saved template state contains unsupported properties.',
      );
    }
    final rawInstances = requireList(json, 'instances');
    final rawDefault = json['defaultInstanceId'];
    if (rawDefault != null && rawDefault is! String) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_STATE',
        'The selected template default is invalid.',
      );
    }
    final instances = rawInstances
        .map(
          (raw) => PrintTemplateInstance.fromJson(
            requireMap(raw, 'instances[]'),
            catalog: catalog,
            currentDocTypes: currentDocTypes,
          ),
        )
        .toList(growable: false);
    return Stage091PrintTemplateState(
      docTypeName: docTypeName,
      instances: instances,
      defaultInstanceId: rawDefault as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'instances': instances.map((instance) => instance.toJson()).toList(),
    'defaultInstanceId': defaultInstanceId,
  };

  Stage091PrintTemplateState withInstance(PrintTemplateInstance instance) {
    if (instance.format.docType != docTypeName) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE',
        'The template copy targets another DocType.',
      );
    }
    final next = [...instances];
    final index = next.indexWhere(
      (item) => item.format.id == instance.format.id,
    );
    if (index < 0) {
      if (next.length >= PrintFormatDefinition.maxFormatsPerBundle) {
        throw const ContractError(
          'INVALID_PRINT_TEMPLATE_STATE',
          'The DocType has reached its template instance limit.',
        );
      }
      next.add(instance);
    } else {
      next[index] = instance;
    }
    return Stage091PrintTemplateState(
      docTypeName: docTypeName,
      instances: next,
      defaultInstanceId: defaultInstanceId,
    );
  }

  Stage091PrintTemplateState withDefault(String? instanceId) =>
      Stage091PrintTemplateState(
        docTypeName: docTypeName,
        instances: instances,
        defaultInstanceId: instanceId,
      );

  Stage091PrintTemplateState withoutInstance(String instanceId) =>
      Stage091PrintTemplateState(
        docTypeName: docTypeName,
        instances: instances
            .where((instance) => instance.format.id != instanceId)
            .toList(growable: false),
        defaultInstanceId:
            defaultInstanceId == instanceId ? null : defaultInstanceId,
      );
}

/// Durable, authorization-aware repository for per-DocType print copies.
///
/// The owner creates `local_print_template_states` with columns
/// `module_id TEXT`, `doctype_name TEXT`, `state_json TEXT`,
/// `updated_at_utc TEXT`, primary key `(module_id, doctype_name)`.
class Stage091PrintTemplateStateRepository {
  static Future<void> createSchema(DatabaseExecutor executor) =>
      executor.execute('''
        CREATE TABLE IF NOT EXISTS $stage091PrintTemplateStatesTableName (
          module_id TEXT NOT NULL,
          doctype_name TEXT NOT NULL,
          state_json TEXT NOT NULL,
          updated_at_utc TEXT NOT NULL,
          PRIMARY KEY (module_id, doctype_name)
        )
      ''');

  const Stage091PrintTemplateStateRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalOperationAuthorizationPort identity,
    required LocalRecordFieldTransactionPermissionPort fieldPermissions,
    required Stage091PrintTemplateContextPort context,
    required DateTime Function() clock,
  }) : _transactions = transactions,
       _identity = identity,
       _fieldPermissions = fieldPermissions,
       _context = context,
       _clock = clock;

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalRecordFieldTransactionPermissionPort _fieldPermissions;
  final Stage091PrintTemplateContextPort _context;
  final DateTime Function() _clock;

  Future<Stage091PrintTemplateState> read({
    required String moduleId,
    required String docTypeName,
  }) async {
    _transactions.ensureOpen();
    final session = _requireSession();
    await _identity.requireLocalPermission('platform.extensions.read');
    _checkSession(session);
    return _transactions.runReadTransaction((transaction) async {
      _checkSession(session);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.read',
      );
      final context = await _loadContext(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final state = await _readWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        context: context,
      );
      await _requireInstanceFields(
        transaction,
        moduleId: moduleId,
        state: state,
      );
      _checkSession(session);
      return state;
    });
  }

  Future<Stage091PrintTemplateState> saveInstance({
    required String moduleId,
    required String docTypeName,
    required Map<String, dynamic> instanceJson,
  }) async {
    _transactions.ensureOpen();
    final session = _requireSession();
    await _identity.requireLocalPermission('platform.extensions.manage');
    _checkSession(session);
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(session);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final context = await _loadContext(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final instance = PrintTemplateInstance.fromJson(
        instanceJson,
        catalog: context.catalog,
        currentDocTypes: context.docTypes,
      );
      if (instance.format.docType != docTypeName) {
        throw const ContractError(
          'INCOMPATIBLE_PRINT_TEMPLATE',
          'The template copy targets another DocType.',
        );
      }
      final current = await _readWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        context: context,
      );
      final next = current.withInstance(instance);
      await _requireInstanceFields(
        transaction,
        moduleId: moduleId,
        state: next,
      );
      await _writeWithin(transaction, moduleId: moduleId, state: next);
      _checkSession(session);
      return next;
    });
  }

  Future<Stage091PrintTemplateState> setDefault({
    required String moduleId,
    required String docTypeName,
    required String? instanceId,
  }) async {
    _transactions.ensureOpen();
    final session = _requireSession();
    await _identity.requireLocalPermission('platform.extensions.manage');
    _checkSession(session);
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(session);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final context = await _loadContext(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final current = await _readWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        context: context,
      );
      final next = current.withDefault(instanceId);
      await _requireInstanceFields(
        transaction,
        moduleId: moduleId,
        state: next,
      );
      await _writeWithin(transaction, moduleId: moduleId, state: next);
      _checkSession(session);
      return next;
    });
  }

  Future<Stage091PrintTemplateState> deleteInstance({
    required String moduleId,
    required String docTypeName,
    required String instanceId,
  }) async {
    _transactions.ensureOpen();
    final session = _requireSession();
    await _identity.requireLocalPermission('platform.extensions.manage');
    _checkSession(session);
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(session);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final context = await _loadContext(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final current = await _readWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        context: context,
      );
      final next = current.withoutInstance(instanceId);
      await _writeWithin(transaction, moduleId: moduleId, state: next);
      _checkSession(session);
      return next;
    });
  }

  /// Exports only user-authored copies and defaults; packaged templates remain
  /// part of the extension bundle's own portable catalog.
  Future<Map<String, dynamic>> exportState({
    required String moduleId,
    required String docTypeName,
  }) async => {
    'moduleId': moduleId,
    'docType': docTypeName,
    'state': (await read(moduleId: moduleId, docTypeName: docTypeName)).toJson(),
  };

  Future<Stage091PrintTemplateState> importState(
    Map<String, dynamic> source, {
    required String moduleId,
    required String docTypeName,
  }) async {
    if (source.keys.any(
          (key) => !{'moduleId', 'docType', 'state'}.contains(key),
        ) ||
        source['moduleId'] != moduleId || source['docType'] != docTypeName) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE_STATE',
        'The portable template state targets another module or DocType.',
      );
    }
    final rawState = requireMap(source['state'], 'state');
    _transactions.ensureOpen();
    final session = _requireSession();
    await _identity.requireLocalPermission('platform.extensions.manage');
    _checkSession(session);
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(session);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final context = await _loadContext(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final imported = Stage091PrintTemplateState.fromJson(
        rawState,
        docTypeName: docTypeName,
        catalog: context.catalog,
        currentDocTypes: context.docTypes,
      );
      await _requireInstanceFields(
        transaction,
        moduleId: moduleId,
        state: imported,
      );
      await _writeWithin(transaction, moduleId: moduleId, state: imported);
      _checkSession(session);
      return imported;
    });
  }

  Future<Stage091PrintTemplateContext> _loadContext(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
  }) async {
    final context = await _context.loadWithin(
      executor,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    if (!context.docTypes.any((type) =>
            type.name == docTypeName && type.moduleId == moduleId) ||
        context.catalog.templates.any((template) =>
            template.moduleId != moduleId)) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE_STATE',
        'The current template package or DocType is unavailable.',
      );
    }
    return context;
  }

  Future<Stage091PrintTemplateState> _readWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required Stage091PrintTemplateContext context,
  }) async {
    final rows = await executor.query(
      stage091PrintTemplateStatesTableName,
      columns: const ['state_json'],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
      limit: 1,
    );
    if (rows.isEmpty) return Stage091PrintTemplateState.empty(docTypeName);
    final raw = rows.single['state_json'];
    if (raw is! String) throw _unavailable();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded.keys.any((key) => key is! String)) {
        throw const FormatException();
      }
      return Stage091PrintTemplateState.fromJson(
        decoded.cast<String, dynamic>(),
        docTypeName: docTypeName,
        catalog: context.catalog,
        currentDocTypes: context.docTypes,
      );
    } on Object {
      throw _unavailable();
    }
  }

  Future<void> _requireInstanceFields(
    DatabaseExecutor executor, {
    required String moduleId,
    required Stage091PrintTemplateState state,
  }) async {
    for (final instance in state.instances) {
      for (final block in instance.format.blocks) {
        final paths = <String>{
          if (block.field != null) block.field!,
          if (block.type == 'table' && block.field != null)
            for (final column in block.columns) '${block.field}.$column',
        };
        for (final path in paths) {
          if (!await _fieldPermissions.allowsFieldWithin(
            executor,
            moduleId: moduleId,
            docTypeName: state.docTypeName,
            fieldPath: path,
            operation: 'read',
          )) {
            throw _unavailable();
          }
        }
      }
    }
  }

  Future<void> _writeWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required Stage091PrintTemplateState state,
  }) async {
    await executor.insert(
      stage091PrintTemplateStatesTableName,
      {
        'module_id': moduleId,
        'doctype_name': state.docTypeName,
        'state_json': canonicalJson(state.toJson()),
        'updated_at_utc': _clock().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  ExtensionStoreException _unavailable() =>
      const ExtensionStoreException(
        'PRINT_TEMPLATE_STATE_UNAVAILABLE',
        'The saved print template state is unavailable under current policy.',
      );

  Object _requireSession() =>
      _identity.authenticatedLocalSession ?? (throw _unavailable());

  void _checkSession(Object session) {
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw _unavailable();
    }
  }
}
