import 'dart:async';
import 'dart:io';

typedef RestoreSpaceProbe =
    FutureOr<bool> Function(Directory target, int requiredBytes);
typedef RestoreStepProbe = FutureOr<void> Function(String step);

/// Test seam representing abrupt process loss. The restore journal is retained
/// so startup recovery can exercise the same path as a terminated process.
class RestoreInterruptionSimulation implements Exception {}

class LocalWorkspaceRestoreException implements Exception {
  const LocalWorkspaceRestoreException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => '$code: $message';
}

