import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';

// S046 record no-op/audit source assertions remain NOT_RUN under D-005.
const _ownerUsername = 's046-record-noop-owner';
const _ownerPassword = 'S046-record-noop-owner-password-2026!';
const _moduleId = 'com.example.s046_record_noop';
const _recordId = '04600000-0000-4000-8000-000000000001';
const _scope = RecordScope(
  organizationId: 's046-record-noop-org',
  companyId: 's046-record-noop-company',
  branchId: 's046-record-noop-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s046_record_noop.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s046_record_noop.asset.read',
    'create': 'extension.com_example_s046_record_noop.asset.create',
    'update': 'extension.com_example_s046_record_noop.asset.update',
  },
  'fields': [
    {
      'name': 'label',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Label',
      'labelKey': 'extension.com_example_s046_record_noop.asset.label',
    },
  ],
  'ui': {
    'listColumns': ['label'],
    'formFields': ['label'],
    'detailFields': ['label'],
  },
};

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalAuditTrailService audit;
  late DateTime now;

  Future<void> installFixturePackage() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S046 record no-op package',
      description: 'Synthetic fixture for semantic record updates.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const ['Asset'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s046_record_noop_',
    );
    now = DateTime.utc(2026, 12, 2, 12);
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(temporary.path, 'workspace.sqlite3'),
      clock: () => now,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S046 record no-op workspace',
      ownerDisplayName: 'Record No-op Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    audit = LocalAuditTrailService(store);
    await installFixturePackage();
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'same-value record update is a no-op while a meaningful update audits once',
    () async {
      final owner = await store.authenticateLocalOwner(
        username: _ownerUsername,
        password: _ownerPassword,
      );
      expect(owner, isNotNull);

      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _recordId,
        values: const {'label': 'Unchanged label'},
      );
      final beforeNoOpEvents = await audit.readRecent(limit: 10000);

      now = now.add(const Duration(minutes: 5));
      final noOp = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: const {'label': 'Unchanged label'},
      );
      expect(noOp.revision, created.revision);
      expect(noOp.updatedAtUtc, created.updatedAtUtc);
      expect(noOp.values['label'], 'Unchanged label');

      final afterNoOpEvents = await audit.readRecent(limit: 10000);
      expect(
        afterNoOpEvents.map((event) => event.eventId),
        orderedEquals(beforeNoOpEvents.map((event) => event.eventId)),
      );
      expect(
        afterNoOpEvents.where(
          (event) =>
              event.action == 'record.update' && event.targetId == _recordId,
        ),
        isEmpty,
      );

      now = now.add(const Duration(minutes: 5));
      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
        expectedRevision: noOp.revision,
        values: const {'label': 'Meaningfully changed label'},
      );
      expect(updated.revision, created.revision + 1);
      expect(updated.updatedAtUtc, now);
      expect(updated.values['label'], 'Meaningfully changed label');

      final afterMeaningfulUpdate = await audit.readRecent(limit: 10000);
      final updateEvents = afterMeaningfulUpdate
          .where(
            (event) =>
                event.action == 'record.update' && event.targetId == _recordId,
          )
          .toList(growable: false);
      expect(updateEvents, hasLength(1));
      expect(updateEvents.single.actorUserId, owner!.userId);
      expect(updateEvents.single.outcome, LocalAuditOutcome.success);
    },
  );
}
