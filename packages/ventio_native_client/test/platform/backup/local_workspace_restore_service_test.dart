import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';
import 'package:ventio_native_client/src/platform/onboarding/local_workspace_gate_page.dart';
import 'package:ventio_native_client/src/platform/workspaces/local_workspace_service.dart';

const _password = 'restore-fixture-password-with-2026';
const _scope = RecordScope(
  organizationId: 'restore-org',
  companyId: 'restore-company',
  branchId: 'restore-branch',
);
const _modules = ['com.example.restore_alpha', 'com.example.restore_beta'];

String _namespace(String moduleId) => moduleId.replaceAll('.', '_');

Map<String, dynamic> _docType(String moduleId) {
  final namespace = _namespace(moduleId);
  return {
    'name': 'Item',
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Item',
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

void main() {
  late Directory temporary;
  late Directory sourceRoot;
  late Directory backupParent;
  late Directory targetRoot;
  late LocalExtensionStore source;
  late LocalRecordAttachmentService sourceAttachments;
  late LocalWorkspaceRestoreService restoreService;
  late Directory backup;
  late Map<String, LocalExtensionRecord> sourceRecords;
  late String hostQueueSentinelDigest;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_restore_s020_');
    sourceRoot = Directory(p.join(temporary.path, 'source'));
    backupParent = Directory(p.join(temporary.path, 'backups'));
    targetRoot = Directory(p.join(temporary.path, 'target'));
    await sourceRoot.create();
    await backupParent.create();
    await targetRoot.create();
    source = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(sourceRoot.path, 'ventio_extensions.sqlite3'),
      enforceLocalIdentity: false,
    );
    await source.createLocalWorkspace(
      workspaceName: 'Restored workspace fixture',
      ownerDisplayName: 'Old owner name',
      username: 'old-owner',
      password: _password,
    );
    sourceRecords = {};
    for (final moduleId in _modules) {
      await source.createExtension(
        moduleId: moduleId,
        displayName: moduleId.endsWith('alpha') ? 'Alpha' : 'Beta',
        description: 'Installed restore fixture.',
      );
      await source.saveDocType(_docType(moduleId));
      final package = await source.exportLocalPackage(moduleId);
      await source.remove(moduleId);
      await source.installLocalPackage(package);
      await source.activate(moduleId);
      sourceRecords[moduleId] = await source.createRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        scope: _scope,
        values: {'label': 'Record for $moduleId'},
        recordId: 'restore-${moduleId.endsWith('alpha') ? 'alpha' : 'beta'}',
      );
    }
    await source.markRecordPending(
      recordId: sourceRecords[_modules.first]!.recordId,
      scope: _scope,
      commandId: 'host-command-preserved-001',
    );
    sourceAttachments = await LocalRecordAttachmentService.open(
      records: source,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory(p.join(sourceRoot.path, 'ventio_attachments')),
    );
    await sourceAttachments.upload(
      record: sourceRecords[_modules.last]!,
      scope: _scope,
      filename: 'proof.txt',
      contentType: 'text/plain',
      bytes: utf8.encode('restore attachment payload'),
    );
    final created =
        await LocalWorkspaceBackupService(
          factory: databaseFactoryFfiNoIsolate,
        ).create(
          records: source,
          attachments: sourceAttachments,
          destinationParent: backupParent,
        );
    backup = created.directory;

    final hostQueue = File(
      p.join(targetRoot.path, 'ventio_native_client.sqlite3'),
    );
    await hostQueue.writeAsString('pending host queue sentinel');
    hostQueueSentinelDigest = sha256
        .convert(await hostQueue.readAsBytes())
        .toString();
    final prior = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
      enforceLocalIdentity: false,
    );
    await prior.createExtension(
      moduleId: 'com.example.old_target',
      displayName: 'Old target package',
      description: 'Must be replaced.',
    );
    await prior.close();
    restoreService = LocalWorkspaceRestoreService(
      factory: databaseFactoryFfiNoIsolate,
    );
    // Restore source handles are not part of the target workspace.
  });

  tearDown(() async {
    await sourceAttachments.close();
    await source.close();
    await temporary.delete(recursive: true);
  });

  test(
    'round-trips packages, records, attachments, pending markers and owner setup',
    () async {
      await restoreService.preflight(
        backup: backup,
        supportDirectory: targetRoot,
      );
      await restoreService.restore(
        backup: backup,
        supportDirectory: targetRoot,
      );

      final extensionPath = p.join(
        targetRoot.path,
        'ventio_extensions.sqlite3',
      );
      var restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: extensionPath,
        enforceLocalIdentity: false,
      );
      expect(await restored.listExtensions(), hasLength(2));
      for (final moduleId in _modules) {
        final package = await restored.readInstalledBundle(moduleId);
        expect(package.manifest.moduleId, moduleId);
        expect(
          await restored.listRecords(
            moduleId: moduleId,
            docTypeName: 'Item',
            scope: _scope,
          ),
          hasLength(1),
        );
      }
      final pending = await restored.getRecord(
        moduleId: _modules.first,
        docTypeName: 'Item',
        recordId: sourceRecords[_modules.first]!.recordId,
        scope: _scope,
      );
      expect(pending?.pendingCommandId, 'host-command-preserved-001');
      expect(await restored.requiresLocalOwnerReauthentication(), isTrue);
      final session = await restored.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'New owner name',
        username: 'restored-owner',
        password: 'new-restored-password-with-2026',
      );
      expect(session.workspaceId, isNotEmpty);
      await restored.close();

      restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: extensionPath,
        enforceLocalIdentity: true,
      );
      final authenticated = await restored.authenticateLocalOwner(
        username: 'restored-owner',
        password: 'new-restored-password-with-2026',
      );
      expect(authenticated, isNotNull);
      expect(await restored.requiresLocalOwnerReauthentication(), isFalse);
      await restored.close();

      final attachmentDb = await databaseFactoryFfiNoIsolate.openDatabase(
        p.join(targetRoot.path, 'ventio_attachments', 'attachments.sqlite3'),
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final rows = await attachmentDb.query('attachments');
        expect(rows, hasLength(1));
        final bytes = await File(
          p.join(
            targetRoot.path,
            'ventio_attachments',
            'files',
            '${rows.single['id']}.blob',
          ),
        ).readAsBytes();
        expect(utf8.decode(bytes), 'restore attachment payload');
      } finally {
        await attachmentDb.close();
      }
      final hostQueue = File(
        p.join(targetRoot.path, 'ventio_native_client.sqlite3'),
      );
      expect(
        sha256.convert(await hostQueue.readAsBytes()).toString(),
        hostQueueSentinelDigest,
      );
      expect(
        await targetRoot
            .list()
            .where((entry) => p.basename(entry.path).startsWith('.restore-'))
            .isEmpty,
        isTrue,
      );
    },
  );

  test(
    'preflight rejects tampering, incompatible schema, unsafe and inaccessible paths',
    () async {
      final originalManifest = File(p.join(backup.path, 'manifest.json'));
      final manifestBytes = await originalManifest.readAsBytes();
      final decoded =
          jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
      decoded['sqliteSchemaVersion'] = 999;
      final unsupported = Directory(p.join(backupParent.path, 'unsupported'));
      await _copyDirectory(backup, unsupported);
      final unsupportedManifest = File(
        p.join(unsupported.path, 'manifest.json'),
      );
      final bytes = utf8.encode(jsonEncode(decoded));
      await unsupportedManifest.writeAsBytes(bytes);
      await File(
        p.join(unsupported.path, 'manifest.sha256'),
      ).writeAsString('${sha256.convert(bytes)}\n');
      await expectLater(
        restoreService.preflight(
          backup: unsupported,
          supportDirectory: targetRoot,
        ),
        throwsA(
          isA<LocalWorkspaceRestoreException>().having(
            (error) => error.code,
            'code',
            'INCOMPATIBLE_WORKSPACE_SCHEMA',
          ),
        ),
      );
      final priorTarget = File(
        p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
      );
      final priorTargetDigest = sha256
          .convert(await priorTarget.readAsBytes())
          .toString();
      await originalManifest.writeAsBytes([...manifestBytes, 0x20]);
      await expectLater(
        restoreService.preflight(backup: backup, supportDirectory: targetRoot),
        throwsA(isA<LocalWorkspaceBackupException>()),
      );
      await expectLater(
        restoreService.restore(backup: backup, supportDirectory: targetRoot),
        throwsA(isA<LocalWorkspaceBackupException>()),
      );
      expect(
        sha256.convert(await priorTarget.readAsBytes()).toString(),
        priorTargetDigest,
      );
      await originalManifest.writeAsBytes(manifestBytes);
      await expectLater(
        restoreService.preflight(
          backup: targetRoot,
          supportDirectory: targetRoot,
        ),
        throwsA(isA<LocalWorkspaceRestoreException>()),
      );
      await expectLater(
        restoreService.preflight(
          backup: Directory(p.join(temporary.path, 'missing')),
          supportDirectory: targetRoot,
        ),
        throwsA(isA<LocalWorkspaceRestoreException>()),
      );
      final noSpace = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        spaceProbe: (_, _) => false,
      );
      await expectLater(
        noSpace.preflight(backup: backup, supportDirectory: targetRoot),
        throwsA(
          isA<LocalWorkspaceRestoreException>().having(
            (error) => error.code,
            'code',
            'INSUFFICIENT_SPACE',
          ),
        ),
      );
    },
  );

  test(
    'interrupted replacement recovers original databases and attachments',
    () async {
      final original = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
        enforceLocalIdentity: false,
      );
      await original.createLocalWorkspace(
        workspaceName: 'Original target',
        ownerDisplayName: 'Target owner',
        username: 'target-owner',
        password: _password,
      );
      const oldModule = 'com.example.old_target';
      await original.saveDocType(_docType(oldModule));
      await original.activate(oldModule);
      final oldRecord = await original.createRecord(
        moduleId: oldModule,
        docTypeName: 'Item',
        scope: _scope,
        values: const {'label': 'Target record before restore'},
        recordId: 'old-target-record',
      );
      final oldAttachments = await LocalRecordAttachmentService.open(
        records: original,
        factory: databaseFactoryFfiNoIsolate,
        root: Directory(p.join(targetRoot.path, 'ventio_attachments')),
      );
      await oldAttachments.upload(
        record: oldRecord,
        scope: _scope,
        filename: 'old-target.txt',
        contentType: 'text/plain',
        bytes: utf8.encode('original target attachment'),
      );
      await oldAttachments.close();
      await original.close();
      final interrupting = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        stepProbe: (step) {
          if (step == 'replaced:ventio_attachments') {
            throw RestoreInterruptionSimulation();
          }
        },
      );
      await expectLater(
        interrupting.restore(backup: backup, supportDirectory: targetRoot),
        throwsA(isA<RestoreInterruptionSimulation>()),
      );
      expect(
        await File(
          p.join(targetRoot.path, '.ventio-restore-journal.json'),
        ).exists(),
        isTrue,
      );
      await restoreService.recoverInterrupted(supportDirectory: targetRoot);
      final recovered = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
        enforceLocalIdentity: false,
      );
      expect(await recovered.getLocalWorkspaceInfo(), isNotNull);
      expect(await recovered.listExtensions(), hasLength(1));
      expect(
        (await recovered.listExtensions()).single.moduleId,
        'com.example.old_target',
      );
      expect(
        await recovered.getRecord(
          moduleId: 'com.example.old_target',
          docTypeName: 'Item',
          recordId: 'old-target-record',
          scope: _scope,
        ),
        isNotNull,
      );
      await recovered.close();
      final oldAttachmentDb = await databaseFactoryFfiNoIsolate.openDatabase(
        p.join(targetRoot.path, 'ventio_attachments', 'attachments.sqlite3'),
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final rows = await oldAttachmentDb.query('attachments');
        expect(rows, hasLength(1));
        expect(
          utf8.decode(
            await File(
              p.join(
                targetRoot.path,
                'ventio_attachments',
                'files',
                '${rows.single['id']}.blob',
              ),
            ).readAsBytes(),
          ),
          'original target attachment',
        );
      } finally {
        await oldAttachmentDb.close();
      }
    },
  );
  test(
    'staged restore files are rechecked against the backup manifest',
    () async {
      final targetDb = File(
        p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
      );
      final priorDigest = sha256
          .convert(await targetDb.readAsBytes())
          .toString();
      final manifest =
          jsonDecode(
                await File(p.join(backup.path, 'manifest.json')).readAsString(),
              )
              as Map<String, dynamic>;
      final files = (manifest['files'] as List).cast<Map<String, dynamic>>();
      final attachmentPath =
          files.singleWhere(
                (entry) => (entry['path'] as String).endsWith('.blob'),
              )['path']
              as String;
      final tamperedBackupFile = File(
        p.joinAll([backup.path, ...attachmentPath.split('/')]),
      );
      final mutatingRestore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        stepProbe: (step) async {
          if (step == 'preflight-complete') {
            await tamperedBackupFile.writeAsString('changed after preflight');
          }
        },
      );

      await expectLater(
        mutatingRestore.restore(backup: backup, supportDirectory: targetRoot),
        throwsA(
          isA<LocalWorkspaceRestoreException>().having(
            (error) => error.code,
            'code',
            'STAGED_CONTENT_MISMATCH',
          ),
        ),
      );
      expect(
        sha256.convert(await targetDb.readAsBytes()).toString(),
        priorDigest,
      );
      expect(
        await Directory(p.join(targetRoot.path, 'ventio_attachments')).exists(),
        isFalse,
      );
    },
  );

  test(
    'restore cleanup interruption keeps committed state recoverable',
    () async {
      final interruptedCleanup = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        stepProbe: (step) {
          if (step == 'cleanup:rollback') throw RestoreInterruptionSimulation();
        },
      );
      await expectLater(
        interruptedCleanup.restore(
          backup: backup,
          supportDirectory: targetRoot,
        ),
        throwsA(isA<RestoreInterruptionSimulation>()),
      );
      final journal = File(
        p.join(targetRoot.path, '.ventio-restore-journal.json'),
      );
      expect(await journal.exists(), isTrue);
      final journalJson = jsonDecode(await journal.readAsString()) as Map;
      final marker = File(
        p.join(targetRoot.path, '.restore-committed-${journalJson['token']}'),
      );
      expect(await marker.exists(), isTrue);

      await restoreService.recoverInterrupted(supportDirectory: targetRoot);
      final recovered = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
        enforceLocalIdentity: false,
      );
      expect(
        (await recovered.listExtensions()).map((item) => item.moduleId),
        containsAll(_modules),
      );
      await recovered.close();
      expect(await journal.exists(), isFalse);
      expect(await marker.exists(), isFalse);
    },
  );

  test(
    'recovery validates every rollback file before changing live files',
    () async {
      final interruptedReplacement = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        stepProbe: (step) {
          if (step == 'replaced:ventio_extensions.sqlite3') {
            throw RestoreInterruptionSimulation();
          }
        },
      );
      await expectLater(
        interruptedReplacement.restore(
          backup: backup,
          supportDirectory: targetRoot,
        ),
        throwsA(isA<RestoreInterruptionSimulation>()),
      );
      final journal =
          jsonDecode(
                await File(
                  p.join(targetRoot.path, '.ventio-restore-journal.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final rollback = Directory(
        p.join(targetRoot.path, '.restore-rollback-${journal['token']}'),
      );
      await File(p.join(rollback.path, 'ventio_extensions.sqlite3')).delete();
      final liveDb = File(p.join(targetRoot.path, 'ventio_extensions.sqlite3'));
      final beforeRecovery = sha256
          .convert(await liveDb.readAsBytes())
          .toString();

      await expectLater(
        restoreService.recoverInterrupted(supportDirectory: targetRoot),
        throwsA(
          isA<LocalWorkspaceRestoreException>().having(
            (error) => error.code,
            'code',
            'ROLLBACK_DATA_MISSING',
          ),
        ),
      );
      expect(
        sha256.convert(await liveDb.readAsBytes()).toString(),
        beforeRecovery,
      );
    },
  );

  testWidgets('restored workspace gate requires setting owner credentials', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await restoreService.restore(
        backup: backup,
        supportDirectory: targetRoot,
      );
      final restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: p.join(targetRoot.path, 'ventio_extensions.sqlite3'),
        enforceLocalIdentity: true,
      );
      try {
        // Keep SQLite and credential hashing in the real async zone. Pump
        // frames while waiting for the actual widget state, not fake time.
        Future<void> waitFor(Finder finder) async {
          final deadline = DateTime.now().add(const Duration(seconds: 15));
          while (finder.evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 20));
          }
          expect(finder, findsOneWidget);
        }

        LocalWorkspaceSession? authenticated;
        await tester.pumpWidget(
          MaterialApp(
            home: LocalWorkspaceGatePage(
              service: LocalWorkspaceService(restored),
              onAuthenticated: (session) => authenticated = session,
            ),
          ),
        );
        await waitFor(find.text('Restore workspace access'));
        expect(find.text('Set new owner credentials'), findsOneWidget);
        expect(find.byType(TextFormField), findsNWidgets(4));
        expect(authenticated, isNull);
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Restored owner');
        await tester.enterText(fields.at(1), 'new-owner');
        await tester.enterText(
          fields.at(2),
          'reconfigured-owner-password-2026',
        );
        await tester.enterText(
          fields.at(3),
          'reconfigured-owner-password-2026',
        );
        final button = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Set new owner credentials'),
            matching: find.byType(FilledButton),
          ),
        );
        // Submission deliberately awaits the recovery-code dialog. Start the
        // real callback, then drive that dialog before awaiting completion.
        final submission = Function.apply(button.onPressed!, const []);
        await waitFor(find.text('Save your owner recovery code'));
        expect(authenticated, isNull);
        await tester.pumpAndSettle();
        await tester.tap(find.text('I saved it'));
        await tester.pumpAndSettle();
        if (submission is Future) await submission;
        await tester.pump();
        expect(authenticated, isNotNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await restored.close();
      }
    });
  });
}

Future<void> _copyDirectory(Directory source, Directory target) async {
  await target.create(recursive: true);
  await for (final entry in source.list(followLinks: false)) {
    if (entry is File) {
      await entry.copy(p.join(target.path, p.basename(entry.path)));
    } else if (entry is Directory) {
      await _copyDirectory(
        entry,
        Directory(p.join(target.path, p.basename(entry.path))),
      );
    }
  }
}
