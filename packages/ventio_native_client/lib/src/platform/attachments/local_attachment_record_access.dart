import 'dart:io';

import '../../application_manager/local_extension_store.dart';
import 'local_attachment_store.dart';

/// Authenticated identity used to scope local attachment metadata queries.
final class LocalAttachmentOwner {
  const LocalAttachmentOwner({
    required this.workspaceId,
    required this.ownerId,
  });

  final String workspaceId;
  final String ownerId;
}

/// Narrow internal record capability required by attachment operations.
///
/// The implementation revalidates the authenticated owner and current record
/// on every operation. It deliberately exposes no database handle or store
/// internals to the attachment repository.
abstract interface class LocalAttachmentRecordAccess {
  Future<LocalAttachmentOwner> requireOwner();

  Future<void> requireDeletePermission();

  Future<bool> authorize(AttachmentAction action, AttachmentScope scope);

  Future<AttachmentScope> requireCurrentLocalRecord({
    required LocalExtensionRecord snapshot,
    required RecordScope scope,
    required String permission,
  });

  Future<void> deleteLocalRecord({
    required LocalExtensionRecord record,
    required RecordScope scope,
  });

  Future<bool> hasActiveLocalRecord(AttachmentScope scope);

  Future<T> withWorkspaceSnapshotLock<T>(
    Future<T> Function(File databaseFile) action,
  );
}

/// Adapter over the frozen LocalExtensionStore compatibility facade.
final class LocalStoreAttachmentRecordAccess
    implements LocalAttachmentRecordAccess {
  LocalStoreAttachmentRecordAccess(this._records);

  final LocalExtensionStore _records;

  @override
  Future<LocalAttachmentOwner> requireOwner() async {
    await _records.requireLocalOwnerAuthority();
    final session = _records.requireAuthenticatedLocalOwner();
    return LocalAttachmentOwner(
      workspaceId: session.workspaceId,
      ownerId: session.userId,
    );
  }

  @override
  Future<void> requireDeletePermission() =>
      _records.requireLocalPermission('platform.records.delete');

  @override
  Future<bool> authorize(AttachmentAction action, AttachmentScope scope) async {
    final session = _records.authenticatedLocalSession;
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
      await _records.requireLocalOwnerAuthority();
      await _records.requireLocalPermission(permission);
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<AttachmentScope> requireCurrentLocalRecord({
    required LocalExtensionRecord snapshot,
    required RecordScope scope,
    required String permission,
  }) async {
    final owner = await requireOwner();
    await _records.requireLocalPermission(permission);
    // Store lookup is the common direct-ID boundary and applies the S042
    // policy to the current persisted row before attachment access continues.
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
      workspaceId: owner.workspaceId,
      applicationId: current.moduleId,
      docTypeId: current.docTypeName,
      recordId: current.recordId,
      ownerId: owner.ownerId,
    );
  }

  @override
  Future<void> deleteLocalRecord({
    required LocalExtensionRecord record,
    required RecordScope scope,
  }) => _records.deleteLocalRecord(
    moduleId: record.moduleId,
    docTypeName: record.docTypeName,
    recordId: record.recordId,
    scope: scope,
    expectedRevision: record.revision,
  );

  @override
  Future<bool> hasActiveLocalRecord(AttachmentScope scope) =>
      _records.hasActiveLocalRecordForAttachments(
        moduleId: scope.applicationId,
        docTypeName: scope.docTypeId,
        recordId: scope.recordId,
      );

  @override
  Future<T> withWorkspaceSnapshotLock<T>(
    Future<T> Function(File databaseFile) action,
  ) => _records.withBackupSnapshotLock(action);
}
