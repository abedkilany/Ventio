import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';

const _password = 'r006-disposable-fixture-only-2026';
const _moduleId = 'com.example.r006_b4_fixture';
const _recordId = 'r006-b4-record-001';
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
  required String recordId,
  required String recordLabel,
  required String attachmentName,
  required List<int> attachmentBytes,
  String? pendingCommandId,
}) async {
  await support.create(recursive: true);
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(support.path, 'ventio_extensions.sqlite3'),
    enforceLocalIdentity: true,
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
    final record = await store.createRecord(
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
    }
    attachments = await LocalRecordAttachmentService.open(
      records: store,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory(p.join(support.path, 'ventio_attachments')),
    );
    await attachments.upload(
      record: record,
      scope: _scope,
      filename: attachmentName,
      contentType: 'text/plain',
      bytes: attachmentBytes,
    );
    return {
      'workspaceId': identity.workspaceId,
      'ownerUserId': identity.userId,
      'recordId': recordId,
    };
  } finally {
    await attachments?.close();
    await store.close();
  }
}

Future<String> _sha256(File file) async =>
    sha256.convert(await file.readAsBytes()).toString();

Future<Map<String, String>> _treeHashes(Directory root) async {
  final result = <String, String>{};
  final entities = root.listSync(recursive: true, followLinks: false)
    ..sort((left, right) => left.path.compareTo(right.path));
  for (final entity in entities) {
    if (entity is! File) continue;
    final relative = p.relative(entity.path, from: root.path);
    result[relative.replaceAll('\\', '/')] = await _sha256(entity);
  }
  return result;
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
  if (decoded is! Map<String, dynamic> || decoded['formatVersion'] != 1) {
    throw const FormatException('Fixture manifest is invalid.');
  }
  return decoded;
}

Future<void> _prepare(Directory root) async {
  if (!Platform.isWindows || !Platform.version.toLowerCase().contains('windows_x64')) {
    throw UnsupportedError('Fixture preparation requires actual Windows x64.');
  }
  final temp = p.normalize(p.absolute(Directory.systemTemp.path));
  final fullRoot = p.normalize(p.absolute(root.path));
  if (p.dirname(fullRoot) != temp ||
      !p.basename(fullRoot).startsWith('Ventio-R006-B4-followup-') ||
      await root.exists()) {
    throw StateError(
      'Choose a new, absent Ventio-R006-B4-followup-<guid> path directly under Windows TEMP.',
    );
  }

  final source = Directory(p.join(root.path, 'Source'));
  final target = Directory(p.join(root.path, 'Target'));
  final recoveryTarget = Directory(p.join(root.path, 'RecoveryTarget'));
  final backups = Directory(p.join(root.path, 'Backups'));
  await root.create(recursive: true);
  await backups.create();
  const attachment = 'r006-b4-attachment.txt';
  final sourceIdentity = await _createWorkspace(
    support: source,
    workspaceName: 'R006 B4 source fixture',
    ownerName: 'Fixture Source Owner',
    username: 'r006-source-owner',
    moduleId: _moduleId,
    recordId: _recordId,
    recordLabel: 'source record remains pending',
    attachmentName: attachment,
    attachmentBytes: utf8.encode('R006 B4 synthetic attachment payload'),
    pendingCommandId: _pendingCommandId,
  );
  final sourceStore = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(source.path, 'ventio_extensions.sqlite3'),
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  final sourceAttachments = await LocalRecordAttachmentService.open(
    records: sourceStore,
    factory: databaseFactoryFfiNoIsolate,
    root: Directory(p.join(source.path, 'ventio_attachments')),
  );
  late Directory backup;
  try {
    backup = (await LocalWorkspaceBackupService(
      factory: databaseFactoryFfiNoIsolate,
    ).create(
      records: sourceStore,
      attachments: sourceAttachments,
      destinationParent: backups,
    )).directory;
  } finally {
    await sourceAttachments.close();
    await sourceStore.close();
  }

  final targetIdentity = await _createWorkspace(
    support: target,
    workspaceName: 'R006 B4 prior target fixture',
    ownerName: 'Fixture Target Owner',
    username: 'r006-target-owner',
    moduleId: 'com.example.r006_b4_old_target',
    recordId: 'r006-b4-old-record',
    recordLabel: 'target data before restore',
    attachmentName: 'target-before-restore.txt',
    attachmentBytes: utf8.encode('old target attachment'),
  );
  final specPath = p.normalize(
    p.join(Directory.current.path, '..', '..', 'spec/v1.2/examples/create_maintenance_command.json'),
  );
  final commandJson = jsonDecode(await File(specPath).readAsString());
  if (commandJson is! Map<String, dynamic>) {
    throw const FormatException('The synthetic command contract example is invalid.');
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

  final recoveryIdentity = await _createWorkspace(
    support: recoveryTarget,
    workspaceName: 'R006 B4 recovery prior state',
    ownerName: 'Fixture Recovery Owner',
    username: 'r006-recovery-owner',
    moduleId: 'com.example.r006_b4_recovery_old',
    recordId: 'r006-b4-recovery-record',
    recordLabel: 'must return after interrupted startup recovery',
    attachmentName: 'recovery-before-restore.txt',
    attachmentBytes: utf8.encode('recovery target attachment'),
  );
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
  if (!interrupted ||
      !await File(
        p.join(recoveryTarget.path, '.ventio-restore-journal.json'),
      ).exists()) {
    throw StateError('Could not prepare the disposable interrupted-recovery fixture.');
  }

  final expectedQueueSha = await _sha256(File(queuePath));
  final manifest = <String, dynamic>{
    'formatVersion': 1,
    'sourceRevision': '7efa5afe208fc824715685ff1a8b903f8c4e7c77',
    'fixtureRootLeaf': p.basename(root.path),
    'backupLeaf': p.basename(backup.path),
    'source': sourceIdentity,
    'targetBeforeRestore': targetIdentity,
    'recoveryBeforeInterruption': recoveryIdentity,
    'recoveryBeforeFiles': recoveryBefore,
    'moduleId': _moduleId,
    'recordId': _recordId,
    'pendingCommandId': _pendingCommandId,
    'queueCommandId': command.commandId,
    'queueSha256BeforeRestore': expectedQueueSha,
    'backupManifestSha256': await _sha256(
      File(p.join(backup.path, 'manifest.json')),
    ),
    'backupFiles': await _treeHashes(backup),
  };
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
    if (rows.length != 1) throw StateError('Expected exactly one local workspace identity.');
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
      if (table == 'local_users') continue;
      final values = await db.query(table);
      final normalizedRows = values.map(jsonEncode).toList()..sort();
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
        RegExp(r'^\.restore-(stage|rollback|committed)-[0-9a-f]{24}$').hasMatch(name)) {
      return true;
    }
  }
  return false;
}

Future<void> _verifyRestored(Directory root) async {
  final expected = await _readManifest(root);
  final source = Directory(p.join(root.path, 'Source'));
  final target = Directory(p.join(root.path, 'Target'));
  final backup = Directory(p.join(root.path, 'Backups', _requiredString(expected, 'backupLeaf')));
  final sourceIdentity = await _identity(source);
  final targetIdentity = await _identity(target);
  if (sourceIdentity['workspaceId'] != targetIdentity['workspaceId'] ||
      sourceIdentity['ownerUserId'] != targetIdentity['ownerUserId'] ||
      targetIdentity['localUserId'] != targetIdentity['ownerUserId']) {
    throw StateError('Restored identity or owner reconfiguration did not preserve the original IDs.');
  }
  if (await _logicalWorkspaceSnapshot(source) !=
      await _logicalWorkspaceSnapshot(target)) {
    throw StateError('Restored workspace logical tables differ from the closed source.');
  }
  final backupManifestFile = File(p.join(backup.path, 'manifest.json'));
  if (await _sha256(backupManifestFile) != expected['backupManifestSha256']) {
    throw StateError('The preserved synthetic backup manifest changed.');
  }
  final backupTree = await _treeHashes(backup);
  if (jsonEncode(backupTree) != jsonEncode(expected['backupFiles'])) {
    throw StateError('The preserved synthetic backup files changed.');
  }
  final decodedBackupManifest = jsonDecode(await backupManifestFile.readAsString());
  if (decodedBackupManifest is! Map<String, dynamic> ||
      decodedBackupManifest['files'] is! List) {
    throw const FormatException('The verified backup manifest is malformed.');
  }
  final manifestFiles = decodedBackupManifest['files'] as List;
  for (final item in manifestFiles) {
    if (item is! Map<String, dynamic>) {
      throw const FormatException('A backup file entry is malformed.');
    }
    final relative = item['path'];
    final digest = item['sha256'];
    if (relative is! String || digest is! String ||
        !relative.startsWith('data/') ||
        relative.contains('..') ||
        relative == 'data/ventio_extensions.sqlite3') {
      continue;
    }
    final targetRelative = relative.substring('data/'.length);
    final targetFile = File(p.join(target.path, targetRelative));
    if (!await targetFile.exists() || await _sha256(targetFile) != digest) {
      throw StateError('Restored file hash differs from backup manifest: $targetRelative.');
    }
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
      throw StateError('The synthetic pending record marker did not survive restore.');
    }
  } finally {
    await db.close();
  }
  final queueFile = File(p.join(target.path, 'ventio_native_client.sqlite3'));
  if (!await queueFile.exists() ||
      await _sha256(queueFile) != expected['queueSha256BeforeRestore']) {
    throw StateError('The durable command queue changed during standalone restore.');
  }
  final queueDb = await _openReadOnly(queueFile);
  try {
    final rows = await queueDb.query(
      'local_commands',
      columns: const ['command_id', 'host_status', 'attempt_count', 'host_receipt_json'],
      where: 'command_id = ?',
      whereArgs: [expected['queueCommandId']],
    );
    if (rows.length != 1 ||
        rows.single['host_status'] != 'PENDING' ||
        rows.single['attempt_count'] != 1 ||
        rows.single['host_receipt_json'] != null) {
      throw StateError('The synthetic durable command is not unchanged and pending.');
    }
  } finally {
    await queueDb.close();
  }
  if (await _hasRestoreResidue(target)) {
    throw StateError('Successful restore left journal/stage/rollback residue.');
  }
  stdout.writeln(jsonEncode({
    'status': 'PASS_READ_ONLY_POSTCHECK',
    'workspaceAndOwnerIdsPreserved': true,
    'ownerReconfiguredUnderSameUserId': true,
    'backupPayloadHashesMatchTarget': true,
    'pendingMarkerPreserved': true,
    'validDurableQueueHashAndPendingEntryPreserved': true,
    'restoreResidueAbsent': true,
  }));
}

Future<void> _verifyRecovered(Directory root) async {
  final expected = await _readManifest(root);
  final recoveryTarget = Directory(p.join(root.path, 'RecoveryTarget'));
  final identity = await _identity(recoveryTarget);
  final recovery = expected['recoveryBeforeFiles'] as Map<String, dynamic>;
  final extensions = File(p.join(recoveryTarget.path, 'ventio_extensions.sqlite3'));
  if (await _sha256(extensions) != recovery['extensionsDatabaseSha256']) {
    throw StateError('Interrupted startup did not restore the prior workspace database bytes.');
  }
  final attachments = await _treeHashes(
    Directory(p.join(recoveryTarget.path, 'ventio_attachments')),
  );
  final expectedAttachments = Map<String, String>.from(
    recovery['attachmentTreeSha256'] as Map,
  );
  if (jsonEncode(attachments) != jsonEncode(expectedAttachments)) {
    throw StateError('Interrupted startup did not restore prior attachment bytes.');
  }
  final priorIdentity = expected['recoveryBeforeInterruption'] as Map<String, dynamic>;
  if (identity['workspaceId'] != priorIdentity['workspaceId'] ||
      identity['ownerUserId'] != priorIdentity['ownerUserId']) {
    throw StateError('Interrupted startup recovered different workspace identity.');
  }
  if (await _hasRestoreResidue(recoveryTarget)) {
    throw StateError('Interrupted startup left journal/stage/rollback residue.');
  }
  stdout.writeln(jsonEncode({
    'status': 'PASS_READ_ONLY_POSTCHECK',
    'priorWorkspaceAndAttachmentBytesRecovered': true,
    'priorWorkspaceAndOwnerIdsPreserved': true,
    'recoveryResidueAbsent': true,
  }));
}

Future<void> main(List<String> args) async {
  sqfliteFfiInit();
  if (args.length != 2) {
    stderr.writeln(
      'Usage: dart run tool/r006_b4_fixture.dart <prepare|verify-restored|verify-recovered> <fixture-root>',
    );
    exitCode = 64;
    return;
  }
  final root = Directory(args[1]);
  switch (args[0]) {
    case 'prepare':
      await _prepare(root);
      return;
    case 'verify-restored':
      await _verifyRestored(root);
      return;
    case 'verify-recovered':
      await _verifyRecovered(root);
      return;
    default:
      stderr.writeln('Unknown fixture operation.');
      exitCode = 64;
  }
}
