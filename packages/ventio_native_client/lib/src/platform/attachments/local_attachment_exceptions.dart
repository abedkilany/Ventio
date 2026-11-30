/// The record deletion committed, but attachment cleanup remains journaled for
/// a later retry or startup recovery.
class AttachmentCleanupPendingException implements Exception {
  const AttachmentCleanupPendingException();
}
