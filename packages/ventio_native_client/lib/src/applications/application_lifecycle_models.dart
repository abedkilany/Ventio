/// Integrity-checked state retained for one committed local package update.
class LocalExtensionUpdateRecoveryPoint {
  const LocalExtensionUpdateRecoveryPoint({
    required this.recoveryId,
    required this.moduleId,
    required this.fromVersion,
    required this.toVersion,
    required this.contentSha256,
    required this.snapshot,
    required this.createdAtUtc,
  });

  final String recoveryId;
  final String moduleId;
  final String fromVersion;
  final String toVersion;
  final String contentSha256;
  final Map<String, dynamic> snapshot;
  final DateTime createdAtUtc;
}

/// Read-only decision for rolling back one committed local application update.
class LocalExtensionRollbackPreview {
  const LocalExtensionRollbackPreview({
    required this.recoveryPoint,
    required this.canRollback,
    required this.hasWritesSinceUpdate,
    required this.blockingReasons,
  });

  final LocalExtensionUpdateRecoveryPoint recoveryPoint;
  final bool canRollback;
  final bool hasWritesSinceUpdate;
  final List<String> blockingReasons;
}
