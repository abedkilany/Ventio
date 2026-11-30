import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../application_manager/local_extension_store.dart';
import '../application_manager/local_data/local_extension_store_factory.dart';
import 'local_command_queue.dart';

enum VentioPlatformTarget { windows, android, linux, macos, ios, unsupported }

enum LocalDatabaseBackend { ffi, native }

LocalDatabaseBackend localDatabaseBackendFor(VentioPlatformTarget target) =>
    switch (target) {
      VentioPlatformTarget.android ||
      VentioPlatformTarget.ios => LocalDatabaseBackend.native,
      VentioPlatformTarget.windows ||
      VentioPlatformTarget.linux ||
      VentioPlatformTarget.macos => LocalDatabaseBackend.ffi,
      VentioPlatformTarget.unsupported => throw UnsupportedError(
        'Ventio has no SQLite backend for this target.',
      ),
    };

VentioPlatformTarget _currentPlatformTarget() =>
    switch (Platform.operatingSystem) {
      'windows' => VentioPlatformTarget.windows,
      'android' => VentioPlatformTarget.android,
      'linux' => VentioPlatformTarget.linux,
      'macos' => VentioPlatformTarget.macos,
      'ios' => VentioPlatformTarget.ios,
      _ => VentioPlatformTarget.unsupported,
    };

DatabaseFactory databaseFactoryForCurrentPlatform() {
  return switch (localDatabaseBackendFor(_currentPlatformTarget())) {
    LocalDatabaseBackend.native => sqflite.databaseFactory,
    LocalDatabaseBackend.ffi => _ffiDatabaseFactory(),
  };
}

DatabaseFactory? _initializedFfiDatabaseFactory;

DatabaseFactory _ffiDatabaseFactory() =>
    _initializedFfiDatabaseFactory ??= _initializeFfiDatabaseFactory();

DatabaseFactory _initializeFfiDatabaseFactory() {
  sqfliteFfiInit();
  return databaseFactoryFfi;
}

/// Explicitly isolates local application data for release-build profiling.
/// Normal launches continue to use the platform's application-support folder.
Future<Directory> ventioApplicationSupportDirectory() async {
  final override = Platform.environment['VENTIO_APP_SUPPORT_DIRECTORY']?.trim();
  if (override == null || override.isEmpty) {
    return getApplicationSupportDirectory();
  }
  final directory = Directory(override);
  if (!directory.isAbsolute) {
    throw const FormatException(
      'VENTIO_APP_SUPPORT_DIRECTORY must be an absolute path.',
    );
  }
  await directory.create(recursive: true);
  return directory;
}

Future<LocalCommandQueue> openDefaultCommandQueue() async {
  final directory = await ventioApplicationSupportDirectory();
  return LocalCommandQueue.open(
    factory: databaseFactoryForCurrentPlatform(),
    path: p.join(directory.path, 'ventio_native_client.sqlite3'),
  );
}

Future<LocalExtensionStore> openDefaultExtensionStore({
  bool enforceLocalIdentity = false,
}) async {
  final directory = await ventioApplicationSupportDirectory();
  return LocalExtensionStoreFactory.open(
    factory: databaseFactoryForCurrentPlatform(),
    path: p.join(directory.path, 'ventio_extensions.sqlite3'),
    enforceLocalIdentity: enforceLocalIdentity,
  );
}

/// Opens an in-memory queue for the standalone UI. The durable Host command
/// queue is intentionally left unopened so pending distributed work remains
/// preserved and is never replayed or projected into local records.
Future<LocalCommandQueue> openStandaloneCommandQueue() async =>
    LocalCommandQueue.open(
      factory: databaseFactoryForCurrentPlatform(),
      path: ':memory:',
    );
