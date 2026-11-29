import 'dart:io';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import '../../application_manager/local_extension_store.dart';
import 'local_attachment_store.dart';

typedef LocalRecordAttachmentServiceFactory =
    Future<LocalRecordAttachmentService> Function(LocalExtensionStore records);

class AttachmentCleanupPendingException implements Exception {
  const AttachmentCleanupPendingException();
}

/// Application boundary that derives attachment ownership from the current
/// local owner session and revalidates the parent record for every operation.
class LocalRecordAttachmentService {
  LocalRecordAttachmentService._(this._records, this._attachments);

  final LocalExtensionStore _records;
  final LocalAttachmentStore _attachments;

  static AttachmentAuthorizer _authorizer(LocalExtensionStore records) =>
      (action, scope) {
        final session = records.authenticatedLocalSession;
        if (session == null ||
            session.workspaceId != scope.workspaceId ||
            session.userId != scope.ownerId) {
          return false;
        }
        final permission = switch (action) {
          AttachmentAction.read ||
          AttachmentAction.export => 'platform.records.read',
          AttachmentAction.upload ||
          AttachmentAction.remove => 'platform.records.update',
          AttachmentAction.deleteRecord ||
          AttachmentAction.cleanup => 'platform.records.delete',
        };
        try {
          records.requireLocalPermission(permission);
          return true;
        } on Object {
          return false;
        }
      };

  static Future<LocalRecordAttachmentService> openDefault({
    required LocalExtensionStore records,
  }) async {
    records.requireAuthenticatedLocalOwner();
    final attachments = await LocalAttachmentStore.openDefault(
      authorize: _authorizer(records),
    );
    return LocalRecordAttachmentService._(records, attachments);
  }

  static Future<LocalRecordAttachmentService> open({
    required LocalExtensionStore records,
    required DatabaseFactory factory,
    required Directory root,
    int maxFileBytes = LocalAttachmentStore.defaultMaxFileBytes,
    int maxTotalBytes = LocalAttachmentStore.defaultMaxTotalBytes,
  }) async {
    records.requireAuthenticatedLocalOwner();
    final attachments = await LocalAttachmentStore.open(
      factory: factory,
      root: root,
      authorize: _authorizer(records),
      maxFileBytes: maxFileBytes,
      maxTotalBytes: maxTotalBytes,
    );
    return LocalRecordAttachmentService._(records, attachments);
  }

  Future<AttachmentScope> _scopeForRecord(
    LocalExtensionRecord snapshot,
    RecordScope scope, {
    required String permission,
  }) async {
    final session = _records.requireAuthenticatedLocalOwner();
    _records.requireLocalPermission(permission);
    final current = await _records.getRecord(
      moduleId: snapshot.moduleId,
      docTypeName: snapshot.docTypeName,
      recordId: snapshot.recordId,
      scope: scope,
    );
    if (current == null ||
        current.hostRevision != null ||
        current.pendingCommandId != null ||
        current.authorityState != 'LOCAL_ONLY' ||
        snapshot.moduleId != current.moduleId ||
        snapshot.docTypeName != current.docTypeName ||
        snapshot.recordId != current.recordId) {
      throw const AttachmentException(AttachmentError.notFound);
    }
    return AttachmentScope(
      workspaceId: session.workspaceId,
      applicationId: current.moduleId,
      docTypeId: current.docTypeName,
      recordId: current.recordId,
      ownerId: session.userId,
    );
  }

  Future<List<AttachmentMetadata>> list({
    required LocalExtensionRecord record,
    required RecordScope scope,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.read',
    );
    return _attachments.list(attachmentScope);
  }

  Future<int> countForApplication(String applicationId) async {
    final session = _records.requireAuthenticatedLocalOwner();
    return _attachments.countForApplication(
      workspaceId: session.workspaceId,
      applicationId: applicationId,
      ownerId: session.userId,
    );
  }

  Future<AttachmentMetadata> upload({
    required LocalExtensionRecord record,
    required RecordScope scope,
    required String filename,
    required String contentType,
    required List<int> bytes,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.update',
    );
    return _attachments.upload(
      scope: attachmentScope,
      filename: filename,
      contentType: contentType,
      bytes: Uint8List.fromList(bytes),
    );
  }

  Future<AttachmentContent> read({
    required LocalExtensionRecord record,
    required RecordScope scope,
    required String id,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.read',
    );
    return _attachments.read(attachmentScope, id);
  }

  Future<File> export({
    required LocalExtensionRecord record,
    required RecordScope scope,
    required String id,
    required Directory destination,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.read',
    );
    return _attachments.export(
      scope: attachmentScope,
      id: id,
      destination: destination,
    );
  }

  Future<void> remove({
    required LocalExtensionRecord record,
    required RecordScope scope,
    required String id,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.update',
    );
    await _attachments.remove(attachmentScope, id);
  }

  /// The journal is committed before the record's soft-delete transaction.
  /// Startup recovery distinguishes a failed record delete (preserve files)
  /// from a completed delete (remove attachment metadata and managed bytes).
  Future<void> deleteLocalRecord({
    required LocalExtensionRecord record,
    required RecordScope scope,
  }) async {
    final attachmentScope = await _scopeForRecord(
      record,
      scope,
      permission: 'platform.records.delete',
    );
    await _attachments.prepareRecordDeletion(attachmentScope);
    try {
      await _records.deleteLocalRecord(
        moduleId: record.moduleId,
        docTypeName: record.docTypeName,
        recordId: record.recordId,
        scope: scope,
      );
    } on Object {
      // The SQLite transaction outcome may be ambiguous if an error surfaces
      // during commit. Keep the intent so recovery checks the committed record
      // state before deciding whether to preserve or remove attachments.
      rethrow;
    }
    try {
      await _attachments.removeForRecord(attachmentScope);
      await _attachments.completeRecordDeletion(attachmentScope);
    } on Object {
      throw const AttachmentCleanupPendingException();
    }
  }

  Future<int> recoverPendingRecordDeletions() async {
    final session = _records.requireAuthenticatedLocalOwner();
    _records.requireLocalPermission('platform.records.delete');
    var removed = 0;
    while (true) {
      final pending = await _attachments.pendingRecordDeletions(
        workspaceId: session.workspaceId,
        ownerId: session.userId,
      );
      if (pending.isEmpty) return removed;
      for (final scope in pending) {
        final parentIsActive = await _records
            .hasActiveLocalRecordForAttachments(
              moduleId: scope.applicationId,
              docTypeName: scope.docTypeId,
              recordId: scope.recordId,
            );
        if (parentIsActive) {
          await _attachments.cancelRecordDeletion(scope);
          continue;
        }
        removed += await _attachments.removeForRecord(scope);
        await _attachments.completeRecordDeletion(scope);
      }
    }
  }

  Future<void> close() => _attachments.close();

  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(Directory root) action,
  ) => _attachments.withBackupSnapshotLock(action);
}
