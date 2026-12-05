import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../events/local_lifecycle_automation_binding_repository.dart';
import '../events/local_lifecycle_before_commit_handler.dart';
import '../events/local_lifecycle_event_outbox_repository.dart';
import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../schema/schema_models.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';
import 'local_record_revision_history_repository.dart';
import 'local_record_repository.dart' show LocalLifecycleMutationContext;

/// Performs the existing atomic local-record deletion operation.
///
/// This internal boundary lets trusted callers supply their own active
/// authorization session while keeping member authentication off the public
/// store facade.
class LocalRecordDeletionRepository {
  const LocalRecordDeletionRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    required this._relationships,
    required this._numbering,
    this._permissions,
    required this._clock,
    this.auditEvents,
    this.revisionHistory,
    this.lifecycleOutbox,
    this.lifecycleBindings,
    this.lifecycleMutationContext,
    this.beforeCommitLifecycleHandler,
  });

  static const _recordsTable = localRecordsTableName;
  static const _docTypesTable = localDocTypesTableName;

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalSchemaReadPort _schema;
  final LocalRelationshipPort _relationships;
  final LocalNumberingPort _numbering;

  /// Null is reserved for the focused S041 repository-only test harness;
  /// LocalExtensionStore production composition always provides this gate.
  final LocalRecordPermissionsRepository? _permissions;
  final DateTime Function() _clock;
  final LocalAuditEventPort? auditEvents;
  final LocalRecordRevisionHistoryPort? revisionHistory;
  final LocalLifecycleEventOutboxRepository? lifecycleOutbox;
  final LocalLifecycleAutomationBindingRepository? lifecycleBindings;
  final LocalLifecycleMutationContext? lifecycleMutationContext;
  final LocalLifecycleBeforeCommitHandler? beforeCommitLifecycleHandler;

  Future<void> _enqueueDeletedEventWithin(
    Transaction transaction, {
    required String correlationId,
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    final outbox = lifecycleOutbox;
    final bindings = lifecycleBindings;
    if (outbox == null || bindings == null) return;
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ContractError(
        'LOCAL_LIFECYCLE_ACTOR_REQUIRED',
        'An authenticated local actor is required for lifecycle events.',
      );
    }
    final triggerIds = await bindings.listAfterCommitTriggerIdsWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      eventKind: LocalLifecycleEventKind.recordDeleted,
    );
    if (triggerIds.isEmpty) return;
    final target = LocalLifecycleEventTarget(
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
    );
    for (final triggerId in triggerIds) {
      await outbox.enqueueAfterCommit(
        transaction,
        LocalLifecycleEventOutboxRequest(
          logicalEventId: correlationId,
          correlationId: correlationId,
          kind: LocalLifecycleEventKind.recordDeleted,
          target: target,
          triggerId: triggerId,
          ancestry: lifecycleMutationContext?.ancestry ?? const [],
        ),
      );
    }
  }

  Future<T> _captureAuthorizationDenial<T>(
    Future<T> Function() action, {
    required String correlationId,
    required String targetId,
  }) async {
    try {
      return await action();
    } on Object catch (error) {
      final reason = localAuditDenialReason(error);
      if (reason != null) {
        await recordLocalAuditDenialBestEffort(
          auditEvents,
          targetKind: 'record',
          targetId: targetId,
          reasonCode: reason,
          correlationId: correlationId,
        );
      }
      rethrow;
    }
  }

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    int? expectedRevision,
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.records.delete'),
      correlationId: correlationId,
      targetId: recordId,
    );
    scope.validate();
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.delete',
        );
        var targetRows = await transaction.query(
          _recordsTable,
          where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0''',
          whereArgs: [
            recordId,
            moduleId,
            docTypeName,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
          ],
          limit: 1,
        );
        if (targetRows.isEmpty && _permissions != null) {
          throw const ExtensionStoreException(
            'LOCAL_RECORD_PERMISSION_DENIED',
            'The record is not available.',
          );
        }
        if (targetRows.isNotEmpty) {
          await _permissions?.requireRowAccess(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'delete',
            values: LocalExtensionRecord.fromRow(targetRows.single).values,
          );
        }
        if (expectedRevision != null &&
            (targetRows.isEmpty ||
                LocalExtensionRecord.fromRow(targetRows.single).revision !=
                    expectedRevision)) {
          throw const ExtensionStoreException(
            'RECORD_REVISION_CONFLICT',
            'The local record changed before deletion.',
          );
        }
        final definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
        );
        _schema.requireOperation(definition, 'delete');
        final lifecycle = definition.documentLifecycle;
        if (targetRows.isNotEmpty && lifecycle != null) {
          final current = LocalExtensionRecord.fromRow(targetRows.single);
          final currentStateId = current.values[lifecycle.stateField];
          final currentState = lifecycle.state(
            currentStateId is String ? currentStateId : null,
          );
          if (currentState == null) {
            throw const ExtensionStoreException(
              'DOCUMENT_LIFECYCLE_INVALID',
              'The stored document lifecycle state is unavailable.',
            );
          }
          if (!currentState.deletable) {
            throw const ExtensionStoreException(
              'DOCUMENT_DELETE_NOT_ALLOWED',
              'The current document lifecycle state does not allow deletion.',
            );
          }
        }
        final beforeCommitHandler = beforeCommitLifecycleHandler;
        if (beforeCommitHandler != null && targetRows.isNotEmpty) {
          final session = _identity.authenticatedLocalSession;
          if (session == null) {
            throw const ContractError(
              'LOCAL_LIFECYCLE_ACTOR_REQUIRED',
              'An authenticated local actor is required for lifecycle events.',
            );
          }
          await beforeCommitHandler.runWithin(
            transaction,
            LocalLifecycleBeforeCommitRequest(
              workspaceId: session.workspaceId,
              event: LocalLifecycleEventEnvelope(
                logicalEventId: correlationId,
                correlationId: correlationId,
                kind: LocalLifecycleEventKind.recordDeleted,
                actorUserId: session.userId,
                target: LocalLifecycleEventTarget(
                  organizationId: scope.organizationId,
                  companyId: scope.companyId,
                  branchId: scope.branchId,
                  moduleId: moduleId,
                  docTypeName: docTypeName,
                  recordId: recordId,
                ),
              ),
              ancestry: lifecycleMutationContext?.ancestry ?? const [],
            ),
          );
          targetRows = await transaction.query(
            _recordsTable,
            where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND is_deleted = 0''',
            whereArgs: [
              recordId,
              moduleId,
              docTypeName,
              scope.organizationId,
              scope.companyId,
              scope.branchId,
            ],
            limit: 1,
          );
          if (targetRows.isEmpty) {
            throw const ExtensionStoreException(
              'LOCAL_RECORD_PERMISSION_DENIED',
              'The record is not available.',
            );
          }
          final current = LocalExtensionRecord.fromRow(targetRows.single);
          if (expectedRevision != null &&
              current.revision != expectedRevision) {
            throw const ExtensionStoreException(
              'RECORD_REVISION_CONFLICT',
              'The local record changed before deletion.',
            );
          }
          await _permissions?.requireRowAccess(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'delete',
            values: current.values,
          );
          if (lifecycle != null) {
            final currentStateId = current.values[lifecycle.stateField];
            final currentState = lifecycle.state(
              currentStateId is String ? currentStateId : null,
            );
            if (currentState == null || !currentState.deletable) {
              throw const ExtensionStoreException(
                'DOCUMENT_DELETE_NOT_ALLOWED',
                'The current document lifecycle state does not allow deletion.',
              );
            }
          }
        }
        await _relationships.applyRelationshipDeletePolicies(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          scope: scope,
        );
        await _ensureNoReferencingRecords(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          scope: scope,
        );
        final namingSeries = definition.namingSeries;
        if (namingSeries?.gapPolicy == 'reuse_latest') {
          final rows = await transaction.query(
            _recordsTable,
            columns: const ['data_json', 'created_at_utc'],
            where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND is_deleted = 0''',
            whereArgs: [
              recordId,
              moduleId,
              docTypeName,
              scope.organizationId,
              scope.companyId,
              scope.branchId,
            ],
            limit: 1,
          );
          if (rows.isNotEmpty) {
            await _numbering.reclaimLatestDeletedNumber(
              transaction,
              series: namingSeries!,
              moduleId: moduleId,
              docTypeName: docTypeName,
              scope: scope,
              deletedRow: rows.single,
              recordId: recordId,
            );
          }
        }
        final deletedAt = _clock().toUtc().toIso8601String();
        final changed = await transaction.update(
          _recordsTable,
          {'is_deleted': 1, 'updated_at_utc': deletedAt},
          where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND is_deleted = 0''',
          whereArgs: [
            recordId,
            moduleId,
            docTypeName,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
          ],
        );
        if (changed != 1) {
          throw const ExtensionStoreException(
            'RECORD_SYNC_STATE_CHANGED',
            'Only an unshared local record with no pending command can be removed locally.',
          );
        }
        await auditEvents?.appendSuccess(
          transaction,
          action: 'record.delete',
          targetKind: 'record',
          targetId: recordId,
          correlationId: correlationId,
        );
        if (targetRows.isNotEmpty) {
          final deletedRecord = LocalExtensionRecord.fromRow(targetRows.single);
          await revisionHistory?.appendRevision(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            recordId: recordId,
            reason: 'record.delete',
            previousRevision: deletedRecord.revision,
            currentRevision: null,
            beforeValues: deletedRecord.values,
            afterValues: null,
            definition: definition,
            revisionId: generateLocalIdentityId(),
            occurredAtUtc: DateTime.parse(deletedAt).toUtc(),
          );
        }
        await _enqueueDeletedEventWithin(
          transaction,
          correlationId: correlationId,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          scope: scope,
        );
      }),
      correlationId: correlationId,
      targetId: recordId,
    );
  }

  Future<void> _ensureNoReferencingRecords(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    final definitions = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json'],
      where: 'module_id=?',
      whereArgs: [moduleId],
    );
    for (final row in definitions) {
      final definition = DocTypeDefinition.fromJson(
        Map<String, dynamic>.from(decodeStoredMap(row['metadata_json'])),
      );
      if (!definition.allFields.any(
        (field) =>
            field.type == 'reference' &&
            field.referenceModuleId == null &&
            field.referenceTo == docTypeName,
      )) {
        continue;
      }
      final records = await transaction.query(
        _recordsTable,
        columns: const ['record_id', 'data_json'],
        where: '''module_id=? AND doctype_name=? AND organization_id=?
          AND company_id=? AND branch_id=? AND is_deleted=0''',
        whereArgs: [
          moduleId,
          definition.name,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      for (final candidate in records) {
        final data = _decodeConstraintRecord(candidate['data_json']);
        final referencesTarget = definition
            .referencesIn(data)
            .any(
              (reference) =>
                  reference.targetDocType == docTypeName &&
                  reference.recordId == recordId,
            );
        if (!referencesTarget) continue;
        await _permissions?.requireRowAccess(
          transaction,
          moduleId: moduleId,
          docTypeName: definition.name,
          operation: 'read',
          values: data,
        );
        throw const ExtensionStoreException(
          'REFERENCE_IN_USE',
          'The record is referenced by another local record and cannot be deleted.',
        );
      }
    }
  }

  Map<String, dynamic> _decodeConstraintRecord(Object? raw) {
    try {
      final decoded = jsonDecode(raw! as String);
      if (decoded is! Map) throw const FormatException();
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw const ExtensionStoreException(
        'INVALID_STORED_RECORD',
        'A stored record cannot be evaluated against the declared constraints.',
      );
    }
  }
}
