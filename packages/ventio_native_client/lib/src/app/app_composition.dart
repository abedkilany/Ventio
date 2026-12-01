import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/local_command_queue.dart';
import '../diagnostics/local_diagnostics.dart';
import '../diagnostics/performance_probe.dart';
import '../platform/backup/local_workspace_restore_service.dart';
import '../application_manager/local_extension_store.dart';
import '../host/host_credentials.dart';
import '../../host_credentials_flutter.dart';

/// Fully opened application dependencies and startup mode, ready for UI mount.
class LocalApplicationRuntime {
  const LocalApplicationRuntime({
    required this.queue,
    required this.extensionStore,
    required this.credentialVault,
    required this.diagnosticEventSource,
    required this.forceHostSetup,
    required this.standaloneMode,
  });

  final LocalCommandQueue queue;
  final LocalExtensionStore extensionStore;
  final HostCredentialVault? credentialVault;
  final DiagnosticEventSource? diagnosticEventSource;
  final bool forceHostSetup;
  final bool standaloneMode;
}

/// Owns native startup ordering through the point where the UI can mount.
/// The process lock intentionally remains open for process lifetime.
class LocalApplicationComposition {
  LocalApplicationComposition._();

  static RandomAccessFile? _workspaceProcessLock;

  static Future<LocalApplicationRuntime> compose(
    List<String> args, {
    required DiagnosticEventSource? diagnosticEventSource,
  }) async {
    final supportDirectory = await ventioApplicationSupportDirectory();
    await supportDirectory.create(recursive: true);
    final lockFile = File(
      p.join(supportDirectory.path, '.ventio-workspace.lock'),
    );
    final lockType = await FileSystemEntity.type(
      lockFile.path,
      followLinks: false,
    );
    if (lockType != FileSystemEntityType.notFound &&
        lockType != FileSystemEntityType.file) {
      throw StateError('The Ventio workspace lock path is unsafe.');
    }
    final workspaceLock = await lockFile.open(mode: FileMode.append);
    _workspaceProcessLock = workspaceLock;
    try {
      final retainedLock = _workspaceProcessLock;
      if (retainedLock == null) {
        throw StateError('The workspace process lock was not retained.');
      }
      await retainedLock.lock(FileLock.exclusive);
    } on Object catch (error, stackTrace) {
      final failedLock = _workspaceProcessLock;
      _workspaceProcessLock = null;
      try {
        await failedLock?.close().timeout(const Duration(seconds: 2));
      } on Object {
        // The original lock error remains authoritative. Startup will exit
        // after a bounded best-effort close if the handle cannot be released.
      }
      final denial = WorkspaceLockDeniedException.from(
        error,
        isWindows: Platform.isWindows,
      );
      if (denial != null) throw denial;
      Error.throwWithStackTrace(error, stackTrace);
    }
    VentioPerformanceProbe.event('startup.workspace_lock.acquired');

    final restoreService = LocalWorkspaceRestoreService(
      factory: databaseFactoryForCurrentPlatform(),
    );
    await restoreService.recoverInterrupted(supportDirectory: supportDirectory);
    final restorePath = parseLocalRestoreArgument(args);
    if (restorePath != null && args.contains('--host-setup')) {
      throw ArgumentError(
        'Local restore cannot start the Host setup workflow.',
      );
    }
    if (restorePath != null) {
      await restoreService.restore(
        backup: Directory(restorePath),
        supportDirectory: supportDirectory,
        workspaceLockAlreadyHeld: true,
      );
    }
    final standaloneMode = !args.contains('--host-setup');
    final queueFuture = VentioPerformanceProbe.measure(
      'startup.command_queue.open',
      standaloneMode ? openStandaloneCommandQueue : openDefaultCommandQueue,
    );
    final extensionStoreFuture = VentioPerformanceProbe.measure(
      'startup.extension_store.open',
      () => openDefaultExtensionStore(enforceLocalIdentity: standaloneMode),
    );
    final queue = await queueFuture;
    final extensionStore = await extensionStoreFuture;
    VentioPerformanceProbe.event('startup.databases.ready');
    return LocalApplicationRuntime(
      queue: queue,
      extensionStore: extensionStore,
      credentialVault: standaloneMode
          ? null
          : HostCredentialVault(PlatformHostCredentialBackend()),
      diagnosticEventSource: diagnosticEventSource,
      forceHostSetup: !standaloneMode,
      standaloneMode: standaloneMode,
    );
  }
}

/// A process already owns the standalone workspace lock on Windows.
/// This exception intentionally carries no path or raw operating-system text.
class WorkspaceLockDeniedException implements Exception {
  const WorkspaceLockDeniedException();

  static const diagnostic =
      'Close every Ventio window before restoring this workspace.';

  static WorkspaceLockDeniedException? from(
    Object failure, {
    required bool isWindows,
  }) {
    if (isWindows &&
        failure is FileSystemException &&
        failure.osError?.errorCode == 33) {
      return const WorkspaceLockDeniedException();
    }
    return null;
  }

  @override
  String toString() => diagnostic;
}

String? parseLocalRestoreArgument(List<String> args) {
  for (var index = 0; index < args.length; index++) {
    final argument = args[index];
    if (argument.startsWith('--restore-local-backup=')) {
      final path = argument.substring('--restore-local-backup='.length).trim();
      if (path.isEmpty) {
        throw ArgumentError('A backup folder path is required.');
      }
      return path;
    }
    if (argument == '--restore-local-backup') {
      if (index + 1 >= args.length || args[index + 1].trim().isEmpty) {
        throw ArgumentError('A backup folder path is required.');
      }
      return args[index + 1];
    }
  }
  return null;
}
