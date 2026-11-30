import '../../application_manager/local_extension_store.dart';
import 'local_attachment_exceptions.dart';
import 'local_attachment_record_access.dart';
import 'local_attachment_store.dart';

/// Coordinates the separately committed record and attachment deletion stores.
/// The durable attachment intent is written before the record soft-delete.
final class LocalRecordDeletionRecovery {
  const LocalRecordDeletionRecovery({
    required LocalAttachmentRecordAccess records,
    required LocalAttachmentStore attachments,
  }) : _records = records,
       _attachments = attachments;

  final LocalAttachmentRecordAccess _records;
  final LocalAttachmentStore _attachments;

  Future<void> delete({
    required LocalExtensionRecord record,
    required RecordScope scope,
  }) async {
    final attachmentScope = await _records.requireCurrentLocalRecord(
      snapshot: record,
      scope: scope,
      permission: 'platform.records.delete',
    );
    await _attachments.prepareRecordDeletion(attachmentScope);
    try {
      await _records.deleteLocalRecord(record: record, scope: scope);
    } on Object {
      // Preserve the intent until recovery can read the committed parent state.
      rethrow;
    }
    try {
      await _attachments.removeForRecord(attachmentScope);
      await _attachments.completeRecordDeletion(attachmentScope);
    } on Object {
      throw const AttachmentCleanupPendingException();
    }
  }

  Future<int> recoverPending() async {
    final owner = _records.requireOwner();
    _records.requireDeletePermission();
    var removed = 0;
    while (true) {
      final pending = await _attachments.pendingRecordDeletions(
        workspaceId: owner.workspaceId,
        ownerId: owner.ownerId,
      );
      if (pending.isEmpty) return removed;
      for (final scope in pending) {
        final parentIsActive = await _records.hasActiveLocalRecord(scope);
        if (parentIsActive) {
          await _attachments.cancelRecordDeletion(scope);
          continue;
        }
        removed += await _attachments.removeForRecord(scope);
        await _attachments.completeRecordDeletion(scope);
      }
    }
  }
}
