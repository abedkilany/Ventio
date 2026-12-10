@Timeout(Duration(seconds: 90))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/platform/navigation/unified_workspace_shell.dart';
import 'package:ventio_native_client/src/platform/workspaces/local_sandbox_service.dart';

const _moduleId = 'com.example.stage027_sandbox';
const _scope = RecordScope(
  organizationId: 'sandbox-org',
  companyId: 'sandbox-company',
  branchId: 'sandbox-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Task',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Task',
  'labelKey': 'extension.com_example_stage027_sandbox.task.label',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_stage027_sandbox.task.read',
    'create': 'extension.com_example_stage027_sandbox.task.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_stage027_sandbox.task.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

Future<Map<String, String>> _snapshotTree(Directory directory) async {
  final result = <String, String>{};
  if (!await directory.exists()) return result;
  await for (final entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is File && !entity.path.endsWith('-shm')) {
      result[p.relative(entity.path, from: directory.path)] = sha256
          .convert(await entity.readAsBytes())
          .toString();
    }
  }
  return result;
}

class _FailingDatabaseFactory implements DatabaseFactory {
  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async => throw StateError('injected sandbox startup failure');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory liveDirectory;
  late Directory sandboxRoot;
  late LocalExtensionStore liveStore;
  late LocalSandboxService service;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('ventio_stage027_');
    addTearDown(() => directory.delete(recursive: true));
    liveDirectory = Directory(p.join(directory.path, 'live'));
    await liveDirectory.create();
    sandboxRoot = Directory(p.join(directory.path, 'sandbox-root'));
    final fixtureStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(liveDirectory.path, 'extensions.sqlite3'),
      enforceLocalIdentity: true,
    );
    addTearDown(fixtureStore.close);
    await fixtureStore.createLocalWorkspace(
      workspaceName: 'Main fixture',
      ownerDisplayName: 'Main Owner',
      username: 'main_owner',
      password: 'VentioMainFixturePassphrase2026',
    );
    await fixtureStore.createExtension(
      moduleId: _moduleId,
      displayName: 'Live fixture',
      description: 'Must remain unchanged.',
    );
    await fixtureStore.saveDocType(_docType());
    await fixtureStore.activate(_moduleId);
    await fixtureStore.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Task',
      scope: _scope,
      values: const {'title': 'Live task'},
      recordId: 'live-task-1',
    );
    final liveFile = File(
      p.join(liveDirectory.path, 'attachments', 'live.bin'),
    );
    await liveFile.parent.create(recursive: true);
    await liveFile.writeAsBytes([0, 1, 2, 255]);
    liveStore = fixtureStore;
    service = LocalSandboxService(
      factory: databaseFactoryFfiNoIsolate,
      root: sandboxRoot,
    );
  });

  test(
    'sandbox has separate identity, SQLite, queue and files; reset is empty',
    () async {
      final keep = File(p.join(sandboxRoot.path, 'owner-data.txt'));
      await sandboxRoot.create(recursive: true);
      await keep.writeAsString('outside the sandbox');
      final before = await _snapshotTree(liveDirectory);
      final mainIdentity = await liveStore.getLocalWorkspaceInfo();
      final sandbox = await service.create();
      final sandboxIdentity = await sandbox.store.getLocalWorkspaceInfo();
      expect(sandboxIdentity!.workspaceId, isNot(mainIdentity!.workspaceId));
      expect(sandboxIdentity.ownerUserId, isNot(mainIdentity.ownerUserId));
      expect(await sandbox.store.listExtensions(), isEmpty);
      expect(
        await File(
          p.join(sandbox.directory.path, 'sandbox_commands.sqlite3'),
        ).exists(),
        isTrue,
      );
      expect(sandbox.attachments, isNotNull);

      await sandbox.store.createExtension(
        moduleId: _moduleId,
        displayName: 'Sandbox app',
        description: 'Disposable only.',
      );
      await sandbox.store.saveDocType(_docType());
      await sandbox.store.activate(_moduleId);
      await sandbox.store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Task',
        scope: _scope,
        values: const {'title': 'Sandbox task'},
        recordId: 'sandbox-task-1',
      );
      await File(
        p.join(sandbox.directory.path, 'test-file.txt'),
      ).writeAsString('sandbox bytes');
      expect(
        (await liveStore.listExtensions()).single.displayName,
        'Live fixture',
      );
      expect(
        (await liveStore.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
        )).single.values['title'],
        'Live task',
      );
      expect(await _snapshotTree(liveDirectory), before);

      final reset = await service.reset(sandbox);
      expect(await reset.store.listExtensions(), isEmpty);
      expect(
        (await reset.store.getLocalWorkspaceInfo())!.workspaceId,
        isNot(sandboxIdentity.workspaceId),
      );
      expect(await _snapshotTree(liveDirectory), before);
      await service.delete(reset);
      expect(await keep.readAsString(), 'outside the sandbox');
      expect(await _snapshotTree(liveDirectory), before);
    },
  );

  test('invalid ownership marker blocks sandbox deletion', () async {
    final sandbox = await service.create();
    final marker = File(p.join(sandbox.directory.path, '.ventio-sandbox.json'));
    final original = await marker.readAsString();
    await marker.writeAsString(jsonEncode({'sandboxId': 'other'}));
    await expectLater(
      service.delete(sandbox),
      throwsA(
        isA<LocalSandboxException>().having(
          (error) => error.code,
          'code',
          'INVALID_SANDBOX_MARKER',
        ),
      ),
    );
    expect(await sandbox.directory.exists(), isTrue);
    await marker.writeAsString(original);
    await service.delete(sandbox);
    expect(await sandbox.directory.exists(), isFalse);
  });

  test('failed startup removes only its incomplete sandbox folder', () async {
    final failing = LocalSandboxService(
      factory: _FailingDatabaseFactory(),
      root: sandboxRoot,
    );
    await expectLater(failing.create(), throwsStateError);
    expect(await sandboxRoot.list().toList(), isEmpty);
    expect(
      (await liveStore.listExtensions()).single.displayName,
      'Live fixture',
    );
  });

  test(
    'startup removes crash leftovers but preserves active sandboxes',
    () async {
      await sandboxRoot.create(recursive: true);
      const abandonedId = '0123456789abcdef0123456789abcdef';
      final abandoned = Directory(
        p.join(sandboxRoot.path, 'sandbox-$abandonedId'),
      );
      await abandoned.create();
      await File(p.join(abandoned.path, '.ventio-sandbox.json')).writeAsString(
        jsonEncode({
          'formatVersion': 1,
          'sandboxId': abandonedId,
          'copyPolicy': 'EMPTY_WORKSPACE_NO_RECORDS_OR_FILES',
        }),
      );
      await File(p.join(abandoned.path, 'partial.txt')).writeAsString('stale');

      final first = await service.create();
      expect(await abandoned.exists(), isFalse);
      final second = await service.create();
      expect(await first.directory.exists(), isTrue);
      await service.delete(first);
      await service.delete(second);
    },
  );

  test('Windows exclusive file lock protects an active sandbox', () async {
    if (!Platform.isWindows) {
      markTestSkipped('Windows exclusive file-lock semantics require Windows.');
      return;
    }
    const abandonedId = 'fedcba9876543210fedcba9876543210';
    await sandboxRoot.create(recursive: true);
    final abandoned = Directory(
      p.join(sandboxRoot.path, 'sandbox-$abandonedId'),
    );
    await abandoned.create();
    await File(p.join(abandoned.path, '.ventio-sandbox.json')).writeAsString(
      jsonEncode({
        'formatVersion': 1,
        'sandboxId': abandonedId,
        'copyPolicy': 'EMPTY_WORKSPACE_NO_RECORDS_OR_FILES',
      }),
    );
    final lockFile = File(p.join(abandoned.path, '.active.lock'));
    final heldLock = await lockFile.open(mode: FileMode.append);
    try {
      await heldLock.lock(FileLock.exclusive);
      try {
        final active = await service.create();
        try {
          expect(await abandoned.exists(), isTrue);
        } finally {
          await service.delete(active);
        }
      } finally {
        await heldLock.unlock();
      }
    } finally {
      await heldLock.close();
    }
    final next = await service.create();
    try {
      expect(await abandoned.exists(), isFalse);
    } finally {
      await service.delete(next);
    }
  });

  testWidgets('sandbox Studio hides shared workspace and Host controls', (
    tester,
  ) async {
    final sandbox =
        await tester.runAsync(service.create) as LocalSandboxSession;
    await tester.runAsync(
      () => sandbox.store.createExtension(
        moduleId: 'com.example.sandbox_ui',
        displayName: 'Sandbox UI app',
        description: 'Owned by this disposable workspace.',
      ),
    );
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtensionStudioPage(
          store: sandbox.store,
          queue: sandbox.queue,
          standaloneMode: true,
          sandboxMode: true,
          recoverPendingAttachmentDeletions: (_) async => 0,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final shell = tester.widget<VentioWorkspaceShell>(
      find.byType(VentioWorkspaceShell),
    );
    expect(
      shell.sections.map((section) => section.id),
      isNot(contains('settings')),
    );
    expect(
      shell.sections.map((section) => section.id),
      isNot(contains('administration')),
    );
    expect(
      shell.sections.map((section) => section.id),
      isNot(contains('synchronization')),
    );
    expect(find.text('System settings'), findsNothing);
    expect(find.text('Create local backup'), findsNothing);
    expect(find.text('Open disposable sandbox'), findsNothing);
    await tester.runAsync(() async {
      expect(await sandbox.store.listExtensions(), hasLength(1));
      expect(await liveStore.listExtensions(), hasLength(1));
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => service.delete(sandbox));
  });
}
