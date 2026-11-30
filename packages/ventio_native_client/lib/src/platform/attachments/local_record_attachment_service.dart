import 'dart:io';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import '../../application_manager/local_extension_store.dart';
import 'local_attachment_exceptions.dart';
import 'local_attachment_record_access.dart';
import 'local_attachment_store.dart';
import 'local_record_deletion_recovery.dart';

export 'local_attachment_exceptions.dart' show AttachmentCleanupPendingException;

typedef LocalRecordAttachmentServiceFactory =
    Future<LocalRecordAttachmentService> Function(LocalExtensionStore records);

/// Application boundary that derives attachment ownership from the current
/// local owner session and revalidates the parent record for every operation.
class LocalRecordAttachmentService {
  LocalRecordAttachmentService._(this._records, this._attachments);

  final LocalAttachmentRecordAccess _records;
  final LocalAttachmentStore _attachments;

  LocalRecordDeletionRecovery get _deletionRecovery =>
      LocalRecordDeletionRecovery(records: _records, attachments: _attachments);

  static AttachmentAuthorizer _authorizer(
    LocalAttachmentRecordAccess records,
  ) => (action, scope) => records.authorize(action, scope);

  static Future<LocalRecordAttachmentService> openDefault({
    required LocalExtensionStore records,
  }) async {
    final recordAccess = LocalStoreAttachmentRecordAccess(records);
    recordAccess.requireOwner();
    final attachments = await LocalAttachmentStore.openDefault(
      authorize: _authorizer(recordAccess),
    );
    return LocalRecordAttachmentService._(recordAccess, attachments);
  }

  static Future<LocalRecordAttachmentService> open({
    required LocalExtensionStore records,
    required DatabaseFactory factory,
    required Directory root,
    int maxFileBytes = LocalAttachmentStore.defaultMaxFileBytes,
    int maxTotalBytes = LocalAttachmentStore.defaultMaxTotalBytes,
  }) async {
    final recordAccess = LocalStoreAttachmentRecordAccess(records);
    recordAccess.requireOwner();
    final attachments = await LocalAttachmentStore.open(
      factory: factory,
      root: root,
      authorize: _authorizer(recordAccess),
      maxFileBytes: maxFileBytes,
      maxTotalBytes: maxTotalBytes,
    );
    return LocalRecordAttachmentService._(recordAccess, attachments);
  }

  Future<AttachmentScope> _scopeForRecord(
    LocalExtensionRecord snapshot,
    RecordScope scope, {
    required String permission,
  }) => _records.requireCurrentLocalRecord(
    snapshot: snapshot,
    scope: scope,
    permission: permission,
  );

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
    final owner = _records.requireOwner();
    return _attachments.countForApplication(
      workspaceId: owner.workspaceId,
      applicationId: applicationId,
      ownerId: owner.ownerId,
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
  /// Startup recovery resolves ambiguous outcomes against the parent record.
  Future<void> deleteLocalRecord({
    required LocalExtensionRecord record,
    required RecordScope scope,
  }) => _deletionRecovery.delete(record: record, scope: scope);

  Future<int> recoverPendingRecordDeletions() =>
      _deletionRecovery.recoverPending();

  Future<void> close() => _attachments.close();

  Future<T> withWorkspaceSnapshotLock<T>(
    Future<T> Function(File databaseFile) action,
  ) => _records.withWorkspaceSnapshotLock(action);

  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(Directory root) action,
  ) => _attachments.withBackupSnapshotLock(action);
}
