import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';

const _password = 'r006-disposable-fixture-only-2026';
const _moduleId = 'com.example.r006_b4_fixture';
const _attachmentModuleId = 'com.example.r006_b4_attachments';
const _recordId = 'r006-b4-record-001';
const _attachmentRecordId = 'r006-b4-attachment-record-001';
const _pendingCommandId = 'r006-b4-pending-marker-001';
const _scope = RecordScope(
  organizationId: 'r006-b4-org',
  companyId: 'r006-b4-company',
  branchId: 'r006-b4-branch',
);

Map<String, dynamic> _docType(String moduleId) {
  final namespace = moduleId.replaceAll('.', '_');
  return {
    'name': 'Item',
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'B4 fixture item',
    'labelKey': 'extension.$namespace.item.label',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': 'extension.$namespace.item.read',
      'create': 'extension.$namespace.item.create',
      'update': 'extension.$namespace.item.update',
    },
    'fields': [
      {
        'name': 'label',
        'type': 'text',
        'required': true,
        'maxLength': 100,
        'label': 'Label',
        'labelKey': 'extension.$namespace.item.field.label',
      },
    ],
    'ui': {
      'listColumns': ['label'],
      'formFields': ['label'],
      'detailFields': ['label'],
    },
  };
}

Future<Map<String, String>> _createWorkspace({
  required Directory support,
  required String workspaceName,
  required String ownerName,
  required String username,
  required String moduleId,
  required String attachmentModuleId,
  required String recordId,
  required String attachmentRecordId,
  required String recordLabel,
  required String attachmentName,
  required List<int> attachmentBytes,
  String? pendingCommandId,
}) async {
  await support.create(recursive: true);
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(support.path, 'ventio_extensions.sqlite3'),
    // Fixture seeding must retain dormant Host pending state; production
    // standalone Host-operation guards remain unchanged.
    enforceLocalIdentity: false,
    singleInstance: false,
  );
  LocalRecordAttachmentService? attachments;
  try {
    final identity = await store.createLocalWorkspace(
      workspaceName: workspaceName,
      ownerDisplayName: ownerName,
      username: username,
      password: _password,
    );
    final session = await store.authenticateLocalOwner(
      username: username,
      password: _password,
    );
    if (session == null) {
      throw StateError('The synthetic workspace owner could not authenticate.');
    }
    await store.createExtension(
      moduleId: moduleId,
      displayName: 'R006 B4 fixture',
      description: 'Synthetic disposable workspace acceptance data.',
    );
    await store.saveDocType(_docType(moduleId));
    final package = await store.exportLocalPackage(moduleId);
    await store.remove(moduleId);
    await store.installLocalPackage(package);
    await store.activate(moduleId);
    await store.createExtension(
      moduleId: attachmentModuleId,
      displayName: 'R006 B4 attachment fixture',
      description: 'Second synthetic S020 declarative package.',
    );
    await store.saveDocType(_docType(attachmentModuleId));
    final attachmentPackage = await store.exportLocalPackage(
      attachmentModuleId,
    );
    await store.remove(attachmentModuleId);
    await store.installLocalPackage(attachmentPackage);
    await store.activate(attachmentModuleId);
    await store.createRecord(
      moduleId: moduleId,
      docTypeName: 'Item',
      scope: _scope,
      values: {'label': recordLabel},
      recordId: recordId,
    );
    if (pendingCommandId != null) {
      await store.markRecordPending(
        recordId: recordId,
        scope: _scope,
        commandId: pendingCommandId,
      );
      final pendingRecord = await store.getRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: recordId,
        scope: _scope,
      );
      if (pendingRecord?.pendingCommandId != pendingCommandId ||
          pendingRecord?.authorityState != 'PENDING') {
        throw StateError(
          'The pending marker did not reach the S020 PENDING state.',
        );
      }
    }
    final attachmentRecord = await store.createRecord(
      moduleId: attachmentModuleId,
      docTypeName: 'Item',
      scope: _scope,
      values: {'label': 'attachment belongs to a separate record'},
      recordId: attachmentRecordId,
    );
    attachments = await LocalRecordAttachmentService.open(
      records: store,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory(p.join(support.path, 'ventio_attachments')),
    );
    await attachments.upload(
      record: attachmentRecord,
      scope: _scope,
      filename: attachmentName,
      contentType: 'text/plain',
      bytes: attachmentBytes,
    );
    return {
      'workspaceId': identity.workspaceId,
      'ownerUserId': identity.userId,
      'recordId': recordId,
      'attachmentRecordId': attachmentRecord.recordId,
    };
  } finally {
    try {
      await attachments?.close();
    } finally {
      await store.close();
    }
  }
}

Future<String> _sha256(File file) async =>
    sha256.convert(await file.readAsBytes()).toString();

Future<Map<String, String>> _treeHashes(Directory root) async {
  final result = <String, String>{};
  final entities = root.listSync(recursive: true, followLinks: false)
    ..sort((left, right) => left.path.compareTo(right.path));
  for (final entity in entities) {
    if (entity is Link) {
      throw StateError('A fixture tree contains a symbolic link.');
    }
    if (entity is Directory) continue;
    if (entity is! File) {
      throw StateError('A fixture tree contains a special file.');
    }
    final relative = p.relative(entity.path, from: root.path);
    result[relative.replaceAll('\\', '/')] = await _sha256(entity);
  }
  return result;
}

String _normalizedPath(String path) =>
    p.normalize(p.absolute(path)).toLowerCase();

Map<String, String> _safeChildEnvironment() {
  final environment = Map<String, String>.from(Platform.environment);
  environment.removeWhere((key, _) => key.toUpperCase() == 'GH_TOKEN');
  return environment;
}

Future<void> _rejectReparsePoints(
  Directory root, {
  bool recursive = true,
}) async {
  if (!await root.exists()) {
    throw StateError('A required fixture directory is missing.');
  }
  final scriptFile = File(
    p.join(
      Directory.systemTemp.path,
      'Ventio-R006-reparse-${DateTime.now().microsecondsSinceEpoch}.ps1',
    ),
  );
  await scriptFile.create(exclusive: true);
  try {
    await scriptFile.writeAsString(
      r'''param([Parameter(Mandatory=$true)][string]$Root, [switch]$RootOnly)
$pending = [System.Collections.Generic.Stack[string]]::new()
$pending.Push($Root)
while ($pending.Count -gt 0) {
  $path = $pending.Pop()
  $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
  if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { exit 3 }
  if (-not $RootOnly -and $item.PSIsContainer) {
    foreach ($child in Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction Stop) {
      $pending.Push($child.FullName)
    }
  }
}
exit 0
''',
    );
    final arguments = [
      '-NoLogo',
      '-NoProfile',
      '-NonInteractive',
      '-File',
      scriptFile.path,
      root.path,
    ];
    if (!recursive) arguments.add('-RootOnly');
    final result = await Process.run(
      'pwsh',
      arguments,
      runInShell: false,
      environment: _safeChildEnvironment(),
    );
    if (result.exitCode != 0) {
      throw StateError('PowerShell reparse-point validation failed.');
    }
  } finally {
    if (await scriptFile.exists()) await scriptFile.delete();
  }
}

Future<Directory> _validatedFixtureRoot(
  String path, {
  required bool mustExist,
}) async {
  final root = Directory(path);
  final tempPath = _normalizedPath(Directory.systemTemp.path);
  final fullPath = _normalizedPath(root.path);
  final resolvedTemp = _normalizedPath(
    await Directory.systemTemp.resolveSymbolicLinks(),
  );
  if (resolvedTemp != tempPath) {
    throw StateError('Windows TEMP resolves through a reparse point.');
  }
  await _rejectReparsePoints(Directory.systemTemp, recursive: false);
  final leaf = p.basename(fullPath);
  if (_normalizedPath(p.dirname(fullPath)) != tempPath ||
      !RegExp(r'^ventio-r006-b4-followup-[0-9a-f]{32}$').hasMatch(leaf)) {
    throw StateError(
      'Fixture root must be a direct Ventio-R006-B4-followup-<guid> child of Windows TEMP.',
    );
  }
  if (mustExist != await root.exists()) {
    throw StateError(
      mustExist
          ? 'The selected disposable fixture root does not exist.'
          : 'The selected disposable fixture root already exists.',
    );
  }
  if (mustExist) {
    await _rejectReparsePoints(root);
    final resolvedRoot = _normalizedPath(await root.resolveSymbolicLinks());
    if (_normalizedPath(p.dirname(resolvedRoot)) != resolvedTemp) {
      throw StateError('Fixture root resolves outside Windows TEMP.');
    }
  }
  return root;
}

Future<int> _protectedTargetBytes(Directory target) async {
  var total = 0;
  for (final name in [
    'ventio_extensions.sqlite3',
    'ventio_extensions.sqlite3-wal',
    'ventio_extensions.sqlite3-shm',
    'ventio_extensions.sqlite3-journal',
  ]) {
    final file = File(p.join(target.path, name));
    if (await file.exists()) total += await file.length();
  }
  final attachments = Directory(p.join(target.path, 'ventio_attachments'));
  if (await attachments.exists()) {
    for (final entity in attachments.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is Link) throw StateError('Target contains a symbolic link.');
      if (entity is File) total += await entity.length();
      if (entity is! Link && entity is! File && entity is! Directory) {
        throw StateError('Target contains a special file.');
      }
    }
  }
  return total;
}

Future<int> _backupPayloadBytes(Directory backup) async {
  final decoded = jsonDecode(
    await File(p.join(backup.path, 'manifest.json')).readAsString(),
  );
  if (decoded is! Map<String, dynamic> || decoded['files'] is! List) {
    throw const FormatException('Backup manifest has no file list.');
  }
  var total = 0;
  final seen = <String>{};
  var sawExtensionsDatabase = false;
  var sawAttachmentsDatabase = false;
  for (final entry in decoded['files'] as List) {
    if (entry is! Map<String, dynamic> ||
        entry['size'] is! int ||
        entry['path'] is! String ||
        entry['sha256'] is! String) {
      throw const FormatException(
        'Backup manifest contains a malformed file entry.',
      );
    }
    final relative = entry['path']! as String;
    final size = entry['size']! as int;
    final digest = entry['sha256']! as String;
    if (!relative.startsWith('data/') ||
        p.posix.isAbsolute(relative) ||
        relative.contains('\\') ||
        relative.contains(':') ||
        p.posix
            .split(relative)
            .any((part) => part.isEmpty || part == '.' || part == '..') ||
        size < 0 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
        !seen.add(relative)) {
      throw const FormatException(
        'Backup manifest contains an unsafe or duplicate file.',
      );
    }
    final dataPath = relative.substring('data/'.length);
    final file = File(
      p.joinAll([backup.path, 'data', ...p.posix.split(dataPath)]),
    );
    if (!p.isWithin(backup.path, file.path)) {
      throw const FormatException(
        'Backup manifest file escapes its backup root.',
      );
    }
    if (!await file.exists() ||
        await file.length() != size ||
        await _sha256(file) != digest) {
      throw StateError(
        'Synthetic backup entry failed its manifest hash: $relative.',
      );
    }
    sawExtensionsDatabase |= dataPath == 'ventio_extensions.sqlite3';
    sawAttachmentsDatabase |=
        dataPath == 'ventio_attachments/attachments.sqlite3';
    total += size;
  }
  if (!sawExtensionsDatabase || !sawAttachmentsDatabase) {
    throw const FormatException(
      'Backup manifest omits a required workspace database.',
    );
  }
  return total;
}

const _generatedWindowsPluginPaths = {
  'packages/ventio_native_client/windows/flutter/generated_plugin_registrant.cc',
  'packages/ventio_native_client/windows/flutter/generated_plugin_registrant.h',
  'packages/ventio_native_client/windows/flutter/generated_plugins.cmake',
};

Future<Map<String, Object>> _currentSourceRevision({
  required String expectedRevision,
  required String expectedGeneratedDiffSha256,
}) async {
  if (!RegExp(r'^[0-9a-f]{40}$').hasMatch(expectedRevision) ||
      !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(expectedGeneratedDiffSha256)) {
    throw const FormatException(
      'Supply the independently reviewed 40-character source revision and generated-diff SHA-256.',
    );
  }
  final packageRoot = p.normalize(p.absolute(Directory.current.path));
  if (p.basename(packageRoot).toLowerCase() != 'ventio_native_client') {
    throw StateError(
      'Run the fixture helper from packages/ventio_native_client.',
    );
  }
  final rootResult = await Process.run(
    'git',
    ['rev-parse', '--show-toplevel'],
    workingDirectory: packageRoot,
    runInShell: false,
    environment: _safeChildEnvironment(),
  );
  if (rootResult.exitCode != 0) {
    throw StateError('Fixture helper checkout is not in a Git worktree.');
  }
  final repositoryRoot = p.normalize(
    p.absolute((rootResult.stdout as String).trim()),
  );
  final expectedPackageRoot = p.normalize(
    p.join(repositoryRoot, 'packages', 'ventio_native_client'),
  );
  if (packageRoot.toLowerCase() != expectedPackageRoot.toLowerCase()) {
    throw StateError(
      'Fixture helper is outside the reviewed native-client checkout.',
    );
  }
  final revisionResult = await Process.run(
    'git',
    ['rev-parse', 'HEAD'],
    workingDirectory: repositoryRoot,
    runInShell: false,
    environment: _safeChildEnvironment(),
  );
  final revision = (revisionResult.stdout as String).trim();
  if (revisionResult.exitCode != 0 || revision != expectedRevision) {
    throw StateError(
      'Checkout HEAD does not match the reviewed source revision.',
    );
  }
  final changedResult = await Process.run(
    'git',
    ['diff', '--name-only', 'HEAD'],
    workingDirectory: repositoryRoot,
    runInShell: false,
    environment: _safeChildEnvironment(),
  );
  if (changedResult.exitCode != 0) {
    throw StateError('Could not inspect source checkout changes.');
  }
  final changedPaths = (changedResult.stdout as String)
      .split(RegExp(r'\r?\n'))
      .where((path) => path.isNotEmpty)
      .toSet();
  if (!changedPaths.every(_generatedWindowsPluginPaths.contains)) {
    throw StateError(
      'Checkout has changes outside generated Windows plugin files.',
    );
  }
  final untrackedResult = await Process.run(
    'git',
    ['ls-files', '--others', '--exclude-standard'],
    workingDirectory: repositoryRoot,
    runInShell: false,
    environment: _safeChildEnvironment(),
  );
  if (untrackedResult.exitCode != 0 ||
      (untrackedResult.stdout as String).trim().isNotEmpty) {
    throw StateError('Checkout has untracked files.');
  }
  final diffFile = File(
    p.join(
      Directory.systemTemp.path,
      'Ventio-R006-generated-diff-${DateTime.now().microsecondsSinceEpoch}.bin',
    ),
  );
  await diffFile.create(exclusive: true);
  try {
    final diffResult = await Process.run(
      'git',
      ['diff', '--binary', 'HEAD', '--output=${diffFile.path}'],
      workingDirectory: repositoryRoot,
      runInShell: false,
      environment: _safeChildEnvironment(),
    );
    if (diffResult.exitCode != 0) {
      throw StateError('Could not fingerprint generated checkout changes.');
    }
    final diffSha = await _sha256(diffFile);
    if (diffSha != expectedGeneratedDiffSha256.toLowerCase()) {
      throw StateError(
        'Generated-file diff does not match Lead-reviewed evidence.',
      );
    }
  } finally {
    if (await diffFile.exists()) await diffFile.delete();
  }
  return {
    'revision': revision,
    'diffSha256': expectedGeneratedDiffSha256.toLowerCase(),
    'changedPaths': changedPaths.toList()..sort(),
  };
}

String _requiredString(Map<String, dynamic> values, String key) {
  final value = values[key];
  if (value is! String || value.isEmpty) throw StateError('Missing $key.');
  return value;
}

Future<Map<String, dynamic>> _readManifest(Directory root) async {
  final file = File(p.join(root.path, 'fixture-manifest.json'));
  if (!await file.exists()) throw StateError('Fixture manifest is missing.');
  final decoded = jsonDecode(await file.readAsString());
  if (decoded is! Map<String, dynamic> ||
      decoded['formatVersion'] != 1 ||
      decoded['fixtureRootLeaf'] != p.basename(root.path)) {
    throw const FormatException('Fixture manifest is invalid.');
  }
  _requiredString(decoded, 'sourceRevision');
  _requiredString(decoded, 'generatedDiffSha256');
  final diffPaths = decoded['generatedDiffPaths'];
  if (diffPaths is! List || diffPaths.any((path) => path is! String)) {
    throw const FormatException(
      'Fixture generated-file provenance is malformed.',
    );
  }
  final backupFiles = decoded['backupFiles'];
  if (backupFiles is! Map<String, dynamic> || backupFiles.isEmpty) {
    throw const FormatException('Fixture backup-file manifest is malformed.');
  }
  for (final entry in backupFiles.entries) {
    if (p.posix.isAbsolute(entry.key) ||
        entry.key.contains('\\') ||
        entry.key.contains(':') ||
        p.posix
            .split(entry.key)
            .any((part) => part.isEmpty || part == '.' || part == '..') ||
        entry.value is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(entry.value as String)) {
      throw const FormatException(
        'Fixture backup-file manifest contains an unsafe entry.',
      );
    }
  }
  return decoded;
}

Directory _backupDirectory(Directory root, Map<String, dynamic> expected) {
  final backupRoot = Directory(p.join(root.path, 'Backups'));
  final backupLeaf = _requiredString(expected, 'backupLeaf');
  if (backupLeaf.contains('/') ||
      backupLeaf.contains('\\') ||
      backupLeaf == '.' ||
      backupLeaf == '..') {
    throw StateError('Manifest backup name is not a single path segment.');
  }
  final backup = Directory(p.join(backupRoot.path, backupLeaf));
  if (_normalizedPath(p.dirname(backup.path)) !=
      _normalizedPath(backupRoot.path)) {
    throw StateError(
      'Manifest backup path escapes the fixture Backups directory.',
    );
  }
  return backup;
}

Future<void> _requireCurrentManifestRevision(
  Map<String, dynamic> expected,
) async {
  final revision = _requiredString(expected, 'sourceRevision');
  final diff = _requiredString(expected, 'generatedDiffSha256');
  final checkout = await _currentSourceRevision(
    expectedRevision: revision,
    expectedGeneratedDiffSha256: diff,
  );
  final expectedPaths = expected['generatedDiffPaths'];
  if (expectedPaths is! List ||
      jsonEncode(expectedPaths) != jsonEncode(checkout['changedPaths'])) {
    throw StateError(
      'Generated plugin file list differs from fixture provenance.',
    );
  }
}

Future<void> _prepare(
  Directory root,
  String expectedRevision,
  String expectedGeneratedDiffSha256,
) async {
  if (!Platform.isWindows ||
      !Platform.version.toLowerCase().contains('windows_x64')) {
    throw UnsupportedError('Fixture preparation requires actual Windows x64.');
  }
  root = await _validatedFixtureRoot(root.path, mustExist: false);
  final sourceCheckout = await _currentSourceRevision(
    expectedRevision: expectedRevision,
    expectedGeneratedDiffSha256: expectedGeneratedDiffSha256,
  );

  final source = Directory(p.join(root.path, 'Source'));
  final target = Directory(p.join(root.path, 'Target'));
  final recoveryTarget = Directory(p.join(root.path, 'RecoveryTarget'));
  final backups = Directory(p.join(root.path, 'Backups'));
  await root.create(recursive: true);
  await _rejectReparsePoints(root);
  await backups.create();
  const attachment = 'r006-b4-attachment.txt';
  final sourceIdentity = await _createWorkspace(
    support: source,
    workspaceName: 'R006 B4 source fixture',
    ownerName: 'Fixture Source Owner',
    username: 'r006-source-owner',
    moduleId: _moduleId,
    attachmentModuleId: _attachmentModuleId,
    recordId: _recordId,
    attachmentRecordId: _attachmentRecordId,
    recordLabel: 'source record remains pending',
    attachmentName: attachment,
    attachmentBytes: utf8.encode('R006 B4 synthetic attachment payload'),
    pendingCommandId: _pendingCommandId,
  );
  await _rejectReparsePoints(root);
  final sourceStore = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(source.path, 'ventio_extensions.sqlite3'),
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  LocalRecordAttachmentService? sourceAttachments;
  late Directory backup;
  try {
    final sourceSession = await sourceStore.authenticateLocalOwner(
      username: 'r006-source-owner',
      password: _password,
    );
    if (sourceSession == null) {
      throw StateError('The synthetic source owner could not authenticate.');
    }
    sourceAttachments = await LocalRecordAttachmentService.open(
      records: sourceStore,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory(p.join(source.path, 'ventio_attachments')),
    );
    backup =
        (await LocalWorkspaceBackupService(
              factory: databaseFactoryFfiNoIsolate,
            ).create(
              records: sourceStore,
              attachments: sourceAttachments,
              destinationParent: backups,
            ))
            .directory;
  } finally {
    try {
      await sourceAttachments?.close();
    } finally {
      await sourceStore.close();
    }
  }
  await _rejectReparsePoints(root);

  final targetIdentity = await _createWorkspace(
    support: target,
    workspaceName: 'R006 B4 prior target fixture',
    ownerName: 'Fixture Target Owner',
    username: 'r006-target-owner',
    moduleId: 'com.example.r006_b4_old_target',
    attachmentModuleId: 'com.example.r006_b4_old_target_attachments',
    recordId: 'r006-b4-old-record',
    attachmentRecordId: 'r006-b4-old-attachment-record',
    recordLabel: 'target data before restore',
    attachmentName: 'target-before-restore.txt',
    attachmentBytes: utf8.encode('old target attachment'),
  );
  await _rejectReparsePoints(root);
  final specPath = p.normalize(
    p.join(
      Directory.current.path,
      '..',
      '..',
      'spec/v1.2/examples/create_maintenance_command.json',
    ),
  );
  final commandJson = jsonDecode(await File(specPath).readAsString());
  if (commandJson is! Map<String, dynamic>) {
    throw const FormatException(
      'The synthetic command contract example is invalid.',
    );
  }
  final command = CommandEnvelope.fromJson(commandJson);
  final queuePath = p.join(target.path, 'ventio_native_client.sqlite3');
  final queue = await LocalCommandQueue.open(
    factory: databaseFactoryFfiNoIsolate,
    path: queuePath,
  );
  try {
    await queue.enqueue(command);
    await queue.recordAttempt(command.commandId);
  } finally {
    await queue.close();
  }
  await _rejectReparsePoints(root);

  final recoveryIdentity = await _createWorkspace(
    support: recoveryTarget,
    workspaceName: 'R006 B4 recovery prior state',
    ownerName: 'Fixture Recovery Owner',
    username: 'r006-recovery-owner',
    moduleId: 'com.example.r006_b4_recovery_old',
    attachmentModuleId: 'com.example.r006_b4_recovery_attachments',
    recordId: 'r006-b4-recovery-record',
    attachmentRecordId: 'r006-b4-recovery-attachment-record',
    recordLabel: 'must return after interrupted startup recovery',
    attachmentName: 'recovery-before-restore.txt',
    attachmentBytes: utf8.encode('recovery target attachment'),
  );
  await _rejectReparsePoints(root);
  final recoveryBefore = {
    'extensionsDatabaseSha256': await _sha256(
      File(p.join(recoveryTarget.path, 'ventio_extensions.sqlite3')),
    ),
    'attachmentTreeSha256': await _treeHashes(
      Directory(p.join(recoveryTarget.path, 'ventio_attachments')),
    ),
  };
  final interruptionService = LocalWorkspaceRestoreService(
    factory: databaseFactoryFfiNoIsolate,
    stepProbe: (step) {
      if (step == 'replaced:ventio_extensions.sqlite3') {
        throw RestoreInterruptionSimulation();
      }
    },
  );
  var interrupted = false;
  try {
    await interruptionService.restore(
      backup: backup,
      supportDirectory: recoveryTarget,
    );
  } on RestoreInterruptionSimulation {
    interrupted = true;
  }
  await _rejectReparsePoints(root);
  if (!interrupted ||
      !await File(
        p.join(recoveryTarget.path, '.ventio-restore-journal.json'),
      ).exists()) {
    throw StateError(
      'Could not prepare the disposable interrupted-recovery fixture.',
    );
  }

  final expectedQueueSha = await _sha256(File(queuePath));
  final backupPayloadBytes = await _backupPayloadBytes(backup);
  final priorTargetProtectedBytes = await _protectedTargetBytes(target);
  final safetyMarginBytes = backupPayloadBytes ~/ 10 + 1024 * 1024;
  final manifest = <String, dynamic>{
    'formatVersion': 1,
    'sourceRevision': sourceCheckout['revision'],
    'generatedDiffSha256': sourceCheckout['diffSha256'],
    'generatedDiffPaths': sourceCheckout['changedPaths'],
    'fixtureRootLeaf': p.basename(root.path),
    'backupLeaf': p.basename(backup.path),
    'source': sourceIdentity,
    'targetBeforeRestore': targetIdentity,
    'recoveryBeforeInterruption': recoveryIdentity,
    'recoveryBeforeFiles': recoveryBefore,
    'moduleId': _moduleId,
    'recordId': _recordId,
    'attachmentModuleId': _attachmentModuleId,
    'attachmentRecordId': _attachmentRecordId,
    'pendingCommandId': _pendingCommandId,
    'queueCommandId': command.commandId,
    'queueSha256BeforeRestore': expectedQueueSha,
    'backupManifestSha256': await _sha256(
      File(p.join(backup.path, 'manifest.json')),
    ),
    'backupFiles': await _treeHashes(backup),
    'backupPayloadBytes': backupPayloadBytes,
    'priorTargetProtectedBytes': priorTargetProtectedBytes,
    'safetyMarginBytes': safetyMarginBytes,
    'requiredRestoreBytes':
        backupPayloadBytes + priorTargetProtectedBytes + safetyMarginBytes,
  };
  await _rejectReparsePoints(root);
  await File(p.join(root.path, 'fixture-manifest.json')).writeAsString(
    const JsonEncoder.withIndent('  ').convert(manifest),
    flush: true,
  );
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'status': 'PREPARED_NOT_RUN',
      'fixtureRootLeaf': p.basename(root.path),
      'backupLeaf': p.basename(backup.path),
      'moduleId': _moduleId,
      'recordId': _recordId,
      'pendingMarkerSeeded': true,
      'validDurableQueueSeeded': true,
      'interruptedRecoveryJournalSeeded': true,
    }),
  );
}

Future<Database> _openReadOnly(File file) async =>
    databaseFactoryFfiNoIsolate.openDatabase(
      file.path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );

Future<Map<String, String>> _identity(Directory support) async {
  final db = await _openReadOnly(
    File(p.join(support.path, 'ventio_extensions.sqlite3')),
  );
  try {
    final rows = await db.rawQuery('''
      SELECT w.workspace_id, w.owner_user_id, u.user_id AS local_user_id
      FROM local_workspace w
      LEFT JOIN local_users u ON u.user_id = w.owner_user_id
      WHERE w.singleton = 1
    ''');
    if (rows.length != 1) {
      throw StateError('Expected exactly one local workspace identity.');
    }
    return {
      'workspaceId': rows.single['workspace_id']! as String,
      'ownerUserId': rows.single['owner_user_id']! as String,
      'localUserId': (rows.single['local_user_id'] as String?) ?? '',
    };
  } finally {
    await db.close();
  }
}

Future<String> _logicalWorkspaceSnapshot(Directory support) async {
  final db = await _openReadOnly(
    File(p.join(support.path, 'ventio_extensions.sqlite3')),
  );
  try {
    final tables = await db.rawQuery('''
      SELECT name FROM sqlite_master WHERE type = 'table'
      AND name NOT LIKE 'sqlite_%' ORDER BY name
    ''');
    final snapshot = <String, Object?>{};
    for (final row in tables) {
      final table = row['name']! as String;
      if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(table)) {
        throw StateError('Workspace contains an unexpected table name.');
      }
      if (table == 'local_users') continue;
      final values = await db.query(table);
      final normalizedRows = values.map((value) {
        final keys = value.keys.toList()..sort();
        return jsonEncode({for (final key in keys) key: value[key]});
      }).toList()..sort();
      snapshot[table] = normalizedRows;
    }
    final schema = await db.rawQuery('PRAGMA user_version');
    snapshot['__user_version__'] = schema.single.values.single;
    return jsonEncode(snapshot);
  } finally {
    await db.close();
  }
}

Future<bool> _hasRestoreResidue(Directory support) async {
  for (final entity in support.listSync(followLinks: false)) {
    final name = p.basename(entity.path);
    if (name == '.ventio-restore-journal.json' ||
        name == '.ventio-restore-journal.json.tmp' ||
        RegExp(
          r'^\.restore-(stage|rollback|committed)-[0-9a-f]{24}$',
        ).hasMatch(name)) {
      return true;
    }
  }
  return false;
}

Future<void> _verifyRestored(Directory root) async {
  final expected = await _readManifest(root);
  await _requireCurrentManifestRevision(expected);
  final source = Directory(p.join(root.path, 'Source'));
  final target = Directory(p.join(root.path, 'Target'));
  final backup = _backupDirectory(root, expected);
  final sourceIdentity = await _identity(source);
  final targetIdentity = await _identity(target);
  if (sourceIdentity['workspaceId'] != targetIdentity['workspaceId'] ||
      sourceIdentity['ownerUserId'] != targetIdentity['ownerUserId'] ||
      targetIdentity['localUserId'] != targetIdentity['ownerUserId']) {
    throw StateError(
      'Restored identity or owner reconfiguration did not preserve the original IDs.',
    );
  }
  if (await _logicalWorkspaceSnapshot(source) !=
      await _logicalWorkspaceSnapshot(target)) {
    throw StateError(
      'Restored workspace logical tables differ from the closed source.',
    );
  }
  final backupManifestFile = File(p.join(backup.path, 'manifest.json'));
  if (await _sha256(backupManifestFile) != expected['backupManifestSha256']) {
    throw StateError('The preserved synthetic backup manifest changed.');
  }
  final backupTree = await _treeHashes(backup);
  if (jsonEncode(backupTree) != jsonEncode(expected['backupFiles'])) {
    throw StateError('The preserved synthetic backup files changed.');
  }
  final decodedBackupManifest = jsonDecode(
    await backupManifestFile.readAsString(),
  );
  if (decodedBackupManifest is! Map<String, dynamic> ||
      decodedBackupManifest['files'] is! List) {
    throw const FormatException('The verified backup manifest is malformed.');
  }
  final manifestFiles = decodedBackupManifest['files'] as List;
  if (manifestFiles.isEmpty) {
    throw const FormatException(
      'Backup manifest has no workspace file entries.',
    );
  }
  final seenPaths = <String>{};
  var sawExtensionsDatabase = false;
  var sawAttachmentsDatabase = false;
  for (final item in manifestFiles) {
    if (item is! Map<String, dynamic>) {
      throw const FormatException('A backup file entry is malformed.');
    }
    final relative = item['path'];
    final digest = item['sha256'];
    final size = item['size'];
    if (relative is! String ||
        digest is! String ||
        size is! int ||
        size < 0 ||
        !relative.startsWith('data/') ||
        p.posix.isAbsolute(relative) ||
        relative.contains('\\') ||
        relative.contains(':') ||
        p.posix
            .split(relative)
            .any((part) => part.isEmpty || part == '.' || part == '..') ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
        !seenPaths.add(relative)) {
      throw const FormatException(
        'Backup manifest contains an unsafe or duplicate entry.',
      );
    }
    final targetRelative = relative.substring('data/'.length);
    final backupFile = File(
      p.joinAll([backup.path, 'data', ...p.posix.split(targetRelative)]),
    );
    if (!p.isWithin(backup.path, backupFile.path)) {
      throw const FormatException(
        'Backup manifest entry escapes the backup directory.',
      );
    }
    if (!await backupFile.exists() ||
        await backupFile.length() != size ||
        await _sha256(backupFile) != digest) {
      throw StateError('Backup payload differs from its manifest: $relative.');
    }
    if (targetRelative == 'ventio_extensions.sqlite3') {
      sawExtensionsDatabase = true;
      continue; // Owner reauthentication changes the local_users row by design.
    }
    if (targetRelative == 'ventio_attachments/attachments.sqlite3') {
      sawAttachmentsDatabase = true;
    }
    final targetFile = File(
      p.joinAll([target.path, ...p.posix.split(targetRelative)]),
    );
    if (!p.isWithin(target.path, targetFile.path)) {
      throw const FormatException(
        'Backup manifest entry escapes the target workspace.',
      );
    }
    if (!await targetFile.exists() ||
        await targetFile.length() != size ||
        await _sha256(targetFile) != digest) {
      throw StateError(
        'Restored file hash differs from backup manifest: $targetRelative.',
      );
    }
  }
  if (!sawExtensionsDatabase || !sawAttachmentsDatabase) {
    throw const FormatException(
      'Backup manifest omits a required workspace database.',
    );
  }
  final db = await _openReadOnly(
    File(p.join(target.path, 'ventio_extensions.sqlite3')),
  );
  try {
    final records = await db.rawQuery(
      'SELECT pending_command_id, authority_state FROM local_extension_records WHERE record_id = ?',
      [_requiredString(expected, 'recordId')],
    );
    if (records.length != 1 ||
        records.single['pending_command_id'] != expected['pendingCommandId'] ||
        records.single['authority_state'] != 'PENDING') {
      throw StateError(
        'The synthetic pending record marker did not survive restore.',
      );
    }
  } finally {
    await db.close();
  }
  final queueFile = File(p.join(target.path, 'ventio_native_client.sqlite3'));
  if (!await queueFile.exists() ||
      await _sha256(queueFile) != expected['queueSha256BeforeRestore']) {
    throw StateError(
      'The durable command queue changed during standalone restore.',
    );
  }
  final queueDb = await _openReadOnly(queueFile);
  try {
    final rows = await queueDb.query(
      'local_commands',
      columns: const [
        'command_id',
        'host_status',
        'attempt_count',
        'host_receipt_json',
      ],
      where: 'command_id = ?',
      whereArgs: [expected['queueCommandId']],
    );
    if (rows.length != 1 ||
        rows.single['host_status'] != 'PENDING' ||
        rows.single['attempt_count'] != 1 ||
        rows.single['host_receipt_json'] != null) {
      throw StateError(
        'The synthetic durable command is not unchanged and pending.',
      );
    }
  } finally {
    await queueDb.close();
  }
  if (await _hasRestoreResidue(target)) {
    throw StateError('Successful restore left journal/stage/rollback residue.');
  }
  stdout.writeln(
    jsonEncode({
      'status': 'PASS_RESTORE_POSTCHECK',
      'workspaceAndOwnerIdsPreserved': true,
      'ownerReconfiguredUnderSameUserId': true,
      'backupPayloadHashesMatchTarget': true,
      'extensionDatabasePhysicalHashCompared': false,
      'extensionDatabaseLogicalTablesMatch': true,
      'pendingMarkerPreserved': true,
      'validDurableQueueHashAndPendingEntryPreserved': true,
      'restoreResidueAbsent': true,
    }),
  );
}

Future<void> _verifyRecovered(Directory root) async {
  final expected = await _readManifest(root);
  await _requireCurrentManifestRevision(expected);
  final recoveryTarget = Directory(p.join(root.path, 'RecoveryTarget'));
  final identity = await _identity(recoveryTarget);
  final recovery = expected['recoveryBeforeFiles'] as Map<String, dynamic>;
  final extensions = File(
    p.join(recoveryTarget.path, 'ventio_extensions.sqlite3'),
  );
  if (await _sha256(extensions) != recovery['extensionsDatabaseSha256']) {
    throw StateError(
      'Interrupted startup did not restore the prior workspace database bytes.',
    );
  }
  final attachments = await _treeHashes(
    Directory(p.join(recoveryTarget.path, 'ventio_attachments')),
  );
  final expectedAttachments = Map<String, String>.from(
    recovery['attachmentTreeSha256'] as Map,
  );
  if (jsonEncode(attachments) != jsonEncode(expectedAttachments)) {
    throw StateError(
      'Interrupted startup did not restore prior attachment bytes.',
    );
  }
  final priorIdentity =
      expected['recoveryBeforeInterruption'] as Map<String, dynamic>;
  if (identity['workspaceId'] != priorIdentity['workspaceId'] ||
      identity['ownerUserId'] != priorIdentity['ownerUserId']) {
    throw StateError(
      'Interrupted startup recovered different workspace identity.',
    );
  }
  if (await _hasRestoreResidue(recoveryTarget)) {
    throw StateError(
      'Interrupted startup left journal/stage/rollback residue.',
    );
  }
  stdout.writeln(
    jsonEncode({
      'status': 'PASS_RECOVERY_POSTCHECK',
      'priorWorkspaceAndAttachmentBytesRecovered': true,
      'priorWorkspaceAndOwnerIdsPreserved': true,
      'recoveryResidueAbsent': true,
    }),
  );
}

Future<void> main(List<String> args) async {
  sqfliteFfiInit();
  final preparing = args.isNotEmpty && args.first == 'prepare';
  if ((preparing && args.length != 4) || (!preparing && args.length != 2)) {
    stderr.writeln(
      'Usage: dart run tool/r006_b4_fixture.dart prepare <fixture-root> <reviewed-source-revision> <reviewed-generated-diff-sha256>\n'
      '   or: dart run tool/r006_b4_fixture.dart <verify-restored|verify-recovered> <fixture-root>',
    );
    exitCode = 64;
    return;
  }
  try {
    switch (args[0]) {
      case 'prepare':
        await _prepare(Directory(args[1]), args[2], args[3]);
        return;
      case 'verify-restored':
        final root = await _validatedFixtureRoot(args[1], mustExist: true);
        await _verifyRestored(root);
        return;
      case 'verify-recovered':
        final root = await _validatedFixtureRoot(args[1], mustExist: true);
        await _verifyRecovered(root);
        return;
      default:
        stderr.writeln('Unknown fixture operation.');
        exitCode = 64;
    }
  } on Object catch (error) {
    stderr.writeln(
      'Fixture operation failed (${error.runtimeType}); no pass was recorded.',
    );
    exitCode = 1;
  }
}
