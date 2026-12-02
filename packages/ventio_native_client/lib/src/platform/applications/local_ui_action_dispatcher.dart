import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../../applications/local_extension.dart';
import '../../applications/local_application_navigation_catalog.dart';
import '../../records/local_record_models.dart';
import '../attachments/local_record_attachment_service.dart';
import 'local_application_service.dart';

/// Validated action data passed only to the native runtime switch.
class LocalUiActionInvocation {
  const LocalUiActionInvocation({
    required this.action,
    required this.target,
    required this.label,
    this.record,
  });

  final LocalUiActionDefinition action;
  final DocTypeDefinition target;
  final String label;
  final LocalExtensionRecord? record;
}

/// Internal fixed dispatcher for L-031 declarative local CRUD/navigation
/// actions. It stores no handlers and reads no executable metadata.
class LocalUiActionDispatcher {
  const LocalUiActionDispatcher(this._store, this._scope);

  final LocalExtensionStore _store;
  final RecordScope _scope;

  static final Expando<Set<String>> _inFlightByStore =
      Expando<Set<String>>('s055LocalUiActions');

  static const unavailable = ExtensionStoreException(
    'LOCAL_ACTION_UNAVAILABLE',
    'The local action is unavailable under the current policy.',
  );

  bool _sameScope(RecordScope other) =>
      other.organizationId == _scope.organizationId &&
      other.companyId == _scope.companyId &&
      other.branchId == _scope.branchId;

  Future<LocalUiActionInvocation> prepare({
    required String moduleId,
    required String sourceDocType,
    required String placement,
    required LocalUiActionDefinition action,
    LocalExtensionRecord? record,
  }) async {
    try {
      _scope.validate();
      final routeId = LocalApplicationNavigationTarget.routeIdFor(
        moduleId,
        sourceDocType,
      );
      final catalog = LocalApplicationNavigationCatalog(_store);
      final context = await catalog.resolveTrustedPageRouteContext(
        routeId,
        scope: _scope,
      );
      if (context == null ||
          !context.belongsTo(_store) ||
          context.moduleId != moduleId ||
          context.docTypeName != sourceDocType) {
        throw unavailable;
      }

      final extension = await _store.getExtension(moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw unavailable;
      }
      final bundle = await _store.readInstalledBundle(moduleId);
      if (bundle.moduleId != moduleId || bundle.version != extension.version) {
        throw unavailable;
      }
      final source = bundle.docTypes
          .where((type) => type.name == sourceDocType)
          .firstOrNull;
      final target = bundle.docTypes
          .where((type) => type.name == action.targetDocType)
          .firstOrNull;
      if (source == null || target == null || target.moduleId != moduleId) {
        throw unavailable;
      }
      final declared = source.actions
          .where((item) => item.id == action.id)
          .firstOrNull;
      if (declared == null ||
          canonicalJson(declared.toJson()) != canonicalJson(action.toJson()) ||
          action.placement != placement) {
        throw unavailable;
      }

      final operation = switch (action.kind) {
        'openList' || 'openRecord' => 'read',
        'createRecord' => 'create',
        'editRecord' => 'update',
        'deleteRecord' => 'delete',
        _ => throw unavailable,
      };
      if (!target.operations.contains(operation)) throw unavailable;
      await _store.requireLocalPermission('platform.records.$operation');

      final needsRecord = action.kind == 'openRecord' ||
          action.kind == 'editRecord' ||
          action.kind == 'deleteRecord';
      LocalExtensionRecord? currentRecord;
      if (placement != 'listToolbar') {
        if (record == null ||
            record.moduleId != moduleId ||
            record.docTypeName != sourceDocType ||
            (needsRecord && action.targetDocType != sourceDocType) ||
            !_sameScope(record.scope) ||
            record.isDeleted) {
          throw unavailable;
        }
        currentRecord = await LocalApplicationService(_store).getRecord(
          moduleId: moduleId,
          docTypeName: sourceDocType,
          recordId: record.recordId,
          scope: _scope,
        );
        if (currentRecord == null ||
            currentRecord.revision != record.revision ||
            currentRecord.isDeleted) {
          throw unavailable;
        }
        if ((action.kind == 'editRecord' || action.kind == 'deleteRecord') &&
            (currentRecord.hostRevision != null ||
                currentRecord.authorityState != 'LOCAL_ONLY' ||
                currentRecord.pendingCommandId != null)) {
          throw unavailable;
        }
      } else if (record != null || needsRecord) {
        throw unavailable;
      }

      if (action.kind == 'openList' || action.kind == 'openRecord') {
        final targetRoute = await catalog.resolveTarget(
          LocalApplicationNavigationTarget.routeIdFor(
            moduleId,
            action.targetDocType,
          ),
        );
        if (targetRoute == null || targetRoute.moduleId != moduleId) {
          throw unavailable;
        }
      }
      final label = bundle.englishCatalog[action.labelKey];
      if (label == null || label.trim().isEmpty) throw unavailable;
      return LocalUiActionInvocation(
        action: action,
        target: target,
        label: label,
        record: currentRecord,
      );
    } on ExtensionStoreException {
      throw unavailable;
    } on Object {
      throw unavailable;
    }
  }

  /// Revalidates the declared action and record after confirmation. The local
  /// deletion transaction enforces the snapshot revision; attachment cleanup
  /// uses the existing journal and never routes through Host commands.
  Future<void> deleteConfirmed({
    required String moduleId,
    required String sourceDocType,
    required String placement,
    required LocalUiActionDefinition action,
    required LocalExtensionRecord record,
  }) async {
    final invocation = await prepare(
      moduleId: moduleId,
      sourceDocType: sourceDocType,
      placement: placement,
      action: action,
      record: record,
    );
    final current = invocation.record;
    if (action.kind != 'deleteRecord' || current == null) throw unavailable;
    if (_store.authenticatedLocalSession != null) {
      final attachments = await LocalRecordAttachmentService.openDefault(records: _store);
      try {
        await attachments.deleteLocalRecord(record: current, scope: _scope);
      } finally {
        await attachments.close();
      }
    } else {
      await LocalApplicationService(_store).deleteLocalRecord(
        moduleId: moduleId,
        docTypeName: sourceDocType,
        recordId: current.recordId,
        scope: _scope,
        expectedRevision: current.revision,
      );
    }
  }

  /// Runs fixed native action handling while suppressing an identical action
  /// already pending for this store, source page, placement and record.
  Future<T?> run<T>({
    required String moduleId,
    required String sourceDocType,
    required String placement,
    required LocalUiActionDefinition action,
    LocalExtensionRecord? record,
    required Future<T> Function(LocalUiActionInvocation invocation) perform,
  }) async {
    final recordId = record?.recordId ?? '';
    final key = '$moduleId::$sourceDocType::${_scope.organizationId}::'
        '${_scope.companyId}::${_scope.branchId}::$placement::${action.id}::$recordId';
    final active = _inFlightByStore[_store] ??= <String>{};
    if (!active.add(key)) return null;
    try {
      final invocation = await prepare(
        moduleId: moduleId,
        sourceDocType: sourceDocType,
        placement: placement,
        action: action,
        record: record,
      );
      return await perform(invocation);
    } on ExtensionStoreException {
      throw unavailable;
    } on Object {
      throw unavailable;
    } finally {
      active.remove(key);
    }
  }
}
