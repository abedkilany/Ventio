import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';

import '../../application_manager/local_extension_store.dart';
import '../../database/local_command_queue.dart';
import '../attachments/local_record_attachment_service.dart';

final Set<String> _activeSandboxIds = <String>{};

/// Creates empty, isolated local workspaces for disposable application tests.
/// No live workspace records or files are copied into a sandbox.
class LocalSandboxService {
  LocalSandboxService({
    required this.factory,
    required this.root,
    Random? random,
  }) : _random = random ?? Random.secure();

  final DatabaseFactory factory;
  final Directory root;
  final Random _random;

  Future<LocalSandboxSession> create() async {
    await _ensureSafeRoot();
    await _cleanupAbandonedSandboxes();
    final id = _randomId();
    final directory = Directory(p.join(root.absolute.path, 'sandbox-$id'));
    await directory.create();
    RandomAccessFile? activeLock;
    LocalExtensionStore? store;
    LocalCommandQueue? queue;
    LocalRecordAttachmentService? attachments;
    try {
      await File(p.join(directory.path, _markerName)).writeAsString(
        jsonEncode({
          'formatVersion': 1,
          'sandboxId': id,
          'copyPolicy': 'EMPTY_WORKSPACE_NO_RECORDS_OR_FILES',
        }),
        flush: true,
      );
      activeLock = await File(
        p.join(directory.path, _activeLockName),
      ).open(mode: FileMode.append);
      activeLock = await activeLock.lock(FileLock.exclusive);
      _activeSandboxIds.add(id);
      store = await LocalExtensionStore.open(
        factory: factory,
        path: p.join(directory.path, 'ventio_extensions.sqlite3'),
        enforceLocalIdentity: true,
      );
      final suffix = id.substring(0, 18);
      await store.createLocalWorkspace(
        workspaceName: 'Disposable sandbox',
        ownerDisplayName: 'Sandbox Owner',
        username: 'sandbox_$suffix',
        password: 'VentioSandbox-$id-OnlyForThisRun',
      );
      queue = await LocalCommandQueue.open(
        factory: factory,
        path: p.join(directory.path, 'sandbox_commands.sqlite3'),
      );
      final attachmentRoot = Directory(p.join(directory.path, 'attachments'));
      attachments = await LocalRecordAttachmentService.open(
        records: store,
        factory: factory,
        root: attachmentRoot,
      );
      return LocalSandboxSession._(
        service: this,
        id: id,
        directory: directory,
        store: store,
        queue: queue,
        attachments: attachments,
        activeLock: activeLock,
      );
    } on Object {
      _activeSandboxIds.remove(id);
      await activeLock?.close();
      await _quietClose(attachments?.close);
      await _quietClose(queue?.close);
      await _quietClose(store?.close);
      await _deleteOwnedDirectory(directory, id, allowUninitialized: true);
      rethrow;
    }
  }

  Future<LocalSandboxSession> reset(LocalSandboxSession session) async {
    _requireOwner(session);
    final id = session.id;
    final directory = session.directory;
    await session._closeStores();
    await _deleteOwnedDirectory(directory, id);
    session._deleted = true;
    _activeSandboxIds.remove(id);
    return create();
  }

  Future<void> delete(LocalSandboxSession session) async {
    _requireOwner(session);
    await session._closeStores();
    await _deleteOwnedDirectory(session.directory, session.id);
    session._deleted = true;
    _activeSandboxIds.remove(session.id);
  }

  void _requireOwner(LocalSandboxSession session) {
    if (!identical(session.service, this) || session._deleted) {
      throw const LocalSandboxException(
        'INVALID_SANDBOX_HANDLE',
        'This sandbox handle is no longer valid.',
      );
    }
  }

  Future<void> _ensureSafeRoot() async {
    final absoluteRoot = root.absolute;
    await absoluteRoot.create(recursive: true);
    if (await FileSystemEntity.type(absoluteRoot.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const LocalSandboxException(
        'UNSAFE_SANDBOX_ROOT',
        'Sandbox storage must be a local directory, not a link.',
      );
    }
    final resolved = await absoluteRoot.resolveSymbolicLinks();
    if (!p.equals(p.normalize(resolved), p.normalize(absoluteRoot.path))) {
      throw const LocalSandboxException(
        'UNSAFE_SANDBOX_ROOT',
        'Sandbox storage cannot resolve through a symbolic link.',
      );
    }
  }

  Future<void> _cleanupAbandonedSandboxes() async {
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory ||
          !RegExp(
            r'^sandbox-[0-9a-f]{32}$',
          ).hasMatch(p.basename(entity.path)) ||
          await FileSystemEntity.type(entity.path, followLinks: false) !=
              FileSystemEntityType.directory) {
        continue;
      }
      final id = p.basename(entity.path).substring('sandbox-'.length);
      if (_activeSandboxIds.contains(id)) continue;
      final marker = File(p.join(entity.path, _markerName));
      if (!await marker.exists()) continue;
      try {
        final decoded = jsonDecode(await marker.readAsString());
        if (decoded is! Map ||
            decoded['formatVersion'] != 1 ||
            decoded['sandboxId'] != id ||
            decoded['copyPolicy'] != 'EMPTY_WORKSPACE_NO_RECORDS_OR_FILES') {
          continue;
        }
        final lockFile = File(p.join(entity.path, _activeLockName));
        RandomAccessFile? lock;
        try {
          lock = await lockFile.open(mode: FileMode.append);
          lock = await lock.lock(FileLock.exclusive);
          await lock.close();
          lock = null;
        } on FileSystemException {
          await lock?.close();
          continue;
        }
        await _deleteOwnedDirectory(entity, id);
      } on Object {
        // Corrupt or busy sandboxes fail closed; cleanup never broadens its
        // deletion scope when it cannot verify an ownership marker.
      }
    }
  }

  Future<void> _deleteOwnedDirectory(
    Directory directory,
    String id, {
    bool allowUninitialized = false,
  }) async {
    final normalizedRoot = p.normalize(root.absolute.path);
    final normalizedDirectory = p.normalize(directory.absolute.path);
    if (!p.isWithin(normalizedRoot, normalizedDirectory) ||
        p.equals(normalizedRoot, normalizedDirectory) ||
        p.basename(normalizedDirectory) != 'sandbox-$id' ||
        await FileSystemEntity.type(normalizedDirectory, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const LocalSandboxException(
        'UNSAFE_SANDBOX_DELETE',
        'Sandbox deletion was blocked because its directory is outside the sandbox root.',
      );
    }
    final marker = File(p.join(normalizedDirectory, _markerName));
    if (await marker.exists()) {
      try {
        final value = jsonDecode(await marker.readAsString());
        if (value is! Map ||
            value['formatVersion'] != 1 ||
            value['sandboxId'] != id ||
            value['copyPolicy'] != 'EMPTY_WORKSPACE_NO_RECORDS_OR_FILES') {
          throw const FormatException('Invalid sandbox marker.');
        }
      } on Object {
        throw const LocalSandboxException(
          'INVALID_SANDBOX_MARKER',
          'Sandbox deletion was blocked because its ownership marker is invalid.',
        );
      }
    } else if (!allowUninitialized) {
      throw const LocalSandboxException(
        'MISSING_SANDBOX_MARKER',
        'Sandbox deletion was blocked because its ownership marker is missing.',
      );
    }
    await directory.delete(recursive: true);
  }

  String _randomId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<void> _quietClose(Future<void> Function()? close) async {
    if (close == null) return;
    try {
      await close();
    } on Object {
      // Preserve the original startup failure; the isolated directory is
      // still removed below and no workspace file is ever followed outward.
    }
  }
}

const _markerName = '.ventio-sandbox.json';
const _activeLockName = '.active.lock';

class LocalSandboxSession {
  LocalSandboxSession._({
    required this.service,
    required this.id,
    required this.directory,
    required this.store,
    required this.queue,
    required this.attachments,
    required this.activeLock,
  });

  final LocalSandboxService service;
  final String id;
  final Directory directory;
  final LocalExtensionStore store;
  final LocalCommandQueue queue;
  final LocalRecordAttachmentService attachments;
  final RandomAccessFile activeLock;
  bool _deleted = false;
  bool _closed = false;

  Future<void> _closeStores() async {
    if (_closed) return;
    _closed = true;
    store.signOutLocalOwner();
    await attachments.close();
    await queue.close();
    await store.close();
    await activeLock.close();
    _activeSandboxIds.remove(id);
  }

  Future<void> closeAndDelete() => service.delete(this);
}

class LocalSandboxException implements Exception {
  const LocalSandboxException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}
