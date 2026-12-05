import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';

const _ownerPassword = 'S046-owner-fixture-password-2026!';
const _memberPassword = 'S046-member-fixture-password-2026!';
const _moduleId = 'com.example.s046_audit_fixture';
const _scope = RecordScope(
  organizationId: 's046-audit-org',
  companyId: 's046-audit-company',
  branchId: 's046-audit-branch',
);
const _ownerUsername = 's046-owner';
const _memberUsername = 's046-member';
const _secretSentinel = 'S046-DO-NOT-AUDIT-secret-field-value';
const _passwordSentinel = 'S046-DO-NOT-AUDIT-password-value';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s046_audit_fixture.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s046_audit_fixture.asset.read',
    'create': 'extension.com_example_s046_audit_fixture.asset.create',
    'update': 'extension.com_example_s046_audit_fixture.asset.update',
    'delete': 'extension.com_example_s046_audit_fixture.asset.delete',
  },
  'fields': [
    {
      'name': 'label',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Label',
      'labelKey': 'extension.com_example_s046_audit_fixture.asset.label',
    },
    {
      'name': 'private_note',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Private note',
      'labelKey': 'extension.com_example_s046_audit_fixture.asset.private_note',
    },
  ],
  'ui': {
    'listColumns': ['label'],
    'formFields': ['label', 'private_note'],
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

Map<String, Object?> _eventJson(LocalAuditEvent event) => {
  'sequence': event.sequence,
  'eventId': event.eventId,
  'occurredAtUtc': event.occurredAtUtc.toIso8601String(),
  'actorUserId': event.actorUserId,
  'action': event.action,
  'targetKind': event.targetKind,
  'targetId': event.targetId,
  'outcome': event.outcome.name,
  'reasonCode': event.reasonCode,
  'correlationId': event.correlationId,
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalAuditTrailService audit;
  late DateTime now;
  late String ownerUserId;

  Future<void> authenticateOwner() async {
    final session = await store.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    expect(session, isNotNull);
    ownerUserId = session!.userId;
  }

  Future<void> installFixturePackage() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S046 synthetic audit package',
      description: 'Disposable local audit fixture.',
    );
    await store.saveDocType(_docType());
    final package = await store.exportLocalPackage(_moduleId);
    await store.remove(_moduleId);
    await store.installLocalPackage(package);
    await store.activate(_moduleId);
  }

  Future<void> openFixtureStore({bool enforceLocalIdentity = true}) async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      clock: () => now,
      enforceLocalIdentity: enforceLocalIdentity,
    );
    audit = LocalAuditTrailService(store);
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s046_audit_');
    final databaseRoot = Directory(p.join(temporary.path, 'source'));
    await databaseRoot.create();
    databasePath = p.join(databaseRoot.path, 'ventio_extensions.sqlite3');
    now = DateTime.utc(2026, 12, 2, 12);
    await openFixtureStore();
    final owner = await store.createLocalWorkspace(
      workspaceName: 'S046 synthetic audit workspace',
      ownerDisplayName: 'Audit Fixture Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    ownerUserId = owner.userId;
    await installFixturePackage();
  });

  tearDown(() async {
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'real record, identity, role, permission, and package mutations append durable correlated events',
    () async {
      final member = await store.createLocalUser(
        username: _memberUsername,
        displayName: 'S046 Member Label',
        password: _passwordSentinel,
      );
      final role = await store.createLocalRole(name: 'S046 synthetic role');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.update',
        effect: LocalPermissionEffect.deny,
      );
      await store.removeLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
      );
      await store.renameLocalRole(
        roleId: role.roleId,
        name: 'S046 renamed role',
      );

      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: '04600000-0000-4000-8000-000000000010',
        values: {'label': 'Visible label', 'private_note': _secretSentinel},
      );
      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'label': 'Updated visible label'},
      );

      final packageUpdate = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(await store.exportLocalPackage(_moduleId)))
            as Map,
      );
      (packageUpdate['manifest'] as Map<String, dynamic>)['version'] = '0.2.0';
      await store.disable(_moduleId);
      await store.installLocalPackage(_seal(packageUpdate));
      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: updated.recordId,
        scope: _scope,
      );
      await store.revokeLocalRole(userId: member.userId, roleId: role.roleId);
      await store.deleteLocalRole(roleId: role.roleId);
      await store.setLocalUserEnabled(userId: member.userId, enabled: false);
      await store.setLocalUserEnabled(userId: member.userId, enabled: true);

      final events = await audit.readRecent(limit: 100);
      final chronological = events.toList()
        ..sort((left, right) => left.sequence.compareTo(right.sequence));
      final actions = chronological.map((event) => event.action).toList();

      expect(
        actions,
        containsAll([
          'record.create',
          'record.update',
          'record.delete',
          'user.create',
          'user.disable',
          'user.enable',
          'role.create',
          'role.update',
          'role.delete',
          'role.assign',
          'role.revoke',
          'permission.grant',
          'permission.deny',
          'permission.remove',
          'package.install',
          'package.activate',
          'package.disable',
          'package.update',
        ]),
      );
      final enabledEvents = chronological.where(
        (event) =>
            event.action == 'user.enable' && event.targetId == member.userId,
      );
      expect(enabledEvents, hasLength(1));
      expect(enabledEvents.single.outcome, LocalAuditOutcome.success);
      // Bootstrap events precede the authenticated owner session.
      final bootstrap = chronological.take(4).toList();
      expect(bootstrap.map((event) => event.action), [
        'user.create',
        'role.create',
        'role.create',
        'role.assign',
      ]);
      expect(bootstrap.first.targetId, ownerUserId);
      expect(bootstrap.map((event) => event.actorUserId), everyElement(isNull));
      expect(
        bootstrap.map((event) => event.correlationId).toSet(),
        hasLength(1),
      );
      expect(
        chronological.skip(4).map((event) => event.actorUserId),
        everyElement(ownerUserId),
      );
      expect(chronological.every((event) => event.occurredAtUtc.isUtc), isTrue);
      expect(
        chronological.map((event) => event.occurredAtUtc),
        everyElement(now),
      );
      expect(
        chronological.map((event) => event.sequence).toSet(),
        hasLength(chronological.length),
      );
      for (var index = 1; index < chronological.length; index++) {
        expect(
          chronological[index].sequence,
          greaterThan(chronological[index - 1].sequence),
        );
      }
      expect(chronological.every((event) => event.eventId.isNotEmpty), isTrue);
      expect(
        chronological.every((event) => event.correlationId.isNotEmpty),
        isTrue,
      );
      expect(
        chronological.map((event) => event.correlationId).toSet(),
        isNotEmpty,
      );
      final reread = await audit.readRecent(limit: 100);
      final correlationByEventId = {
        for (final event in chronological) event.eventId: event.correlationId,
      };
      expect({
        for (final event in reread) event.eventId: event.correlationId,
      }, equals(correlationByEventId));
      expect(chronological.every((event) => event.sequence > 0), isTrue);

      final firstPage = await audit.readRecent(limit: 5);
      final secondPage = await audit.readRecent(
        limit: 5,
        beforeSequence: firstPage.last.sequence,
      );
      expect(firstPage, hasLength(5));
      expect(secondPage, isNotEmpty);
      for (final page in [firstPage, secondPage]) {
        for (var index = 1; index < page.length; index++) {
          expect(page[index - 1].sequence, greaterThan(page[index].sequence));
        }
      }
      expect(
        secondPage.every((event) => event.sequence < firstPage.last.sequence),
        isTrue,
      );
      expect(
        secondPage
            .map((event) => event.sequence)
            .toSet()
            .intersection(firstPage.map((event) => event.sequence).toSet()),
        isEmpty,
      );

      final serialized = jsonEncode(chronological.map(_eventJson).toList());
      expect(serialized, contains('"outcome":"success"'));
      expect(serialized, isNot(contains(_secretSentinel)));
      expect(serialized, isNot(contains(_passwordSentinel)));
      expect(serialized, isNot(contains('S046 Member Label')));
      final recordEvents = chronological.where(
        (event) => event.action.startsWith('record.'),
      );
      expect(recordEvents, hasLength(3));
      expect(
        recordEvents.map((event) => event.targetKind),
        everyElement('record'),
      );
      expect(
        recordEvents.map((event) => event.targetId),
        everyElement(created.recordId),
      );

      await store.close();
      await openFixtureStore();
      await authenticateOwner();
      final reopenedEvents = await audit.readRecent(limit: 100);
      expect(
        reopenedEvents.map((event) => event.eventId).toSet(),
        containsAll(chronological.map((event) => event.eventId)),
      );
      expect(
        reopenedEvents.map((event) => event.sequence).toSet(),
        containsAll(chronological.map((event) => event.sequence)),
      );
    },
  );

  test(
    'real package install and update transactions append once while failed and no-op imports append none',
    () async {
      final before = await audit.readRecent(limit: 10000);
      final initialInstalls = before
          .where((event) => event.action == 'package.install')
          .toList();
      expect(initialInstalls, hasLength(1));
      expect(initialInstalls.single.outcome, LocalAuditOutcome.success);
      expect(initialInstalls.single.targetKind, 'package');
      expect(initialInstalls.single.reasonCode, isNull);

      final updatedPackage = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(await store.exportLocalPackage(_moduleId)))
            as Map,
      );
      (updatedPackage['manifest'] as Map<String, dynamic>)['version'] = '0.2.0';
      final sealedUpdate = _seal(updatedPackage);

      await store.disable(_moduleId);
      final beforeUpdate = await audit.readRecent(limit: 10000);
      final beforeUpdateIds = beforeUpdate
          .map((event) => event.eventId)
          .toSet();
      await store.installLocalPackage(sealedUpdate);
      final afterUpdate = await audit.readRecent(limit: 10000);
      final updateEvents = afterUpdate
          .where((event) => event.action == 'package.update')
          .toList();
      expect(updateEvents, hasLength(1));
      final updateAppend = afterUpdate
          .where((event) => !beforeUpdateIds.contains(event.eventId))
          .toList();
      expect(updateAppend, hasLength(1));
      expect(updateAppend.single.action, 'package.update');
      expect(updateAppend.single.outcome, LocalAuditOutcome.success);
      expect(updateAppend.single.targetKind, 'package');
      expect(updateAppend.single.reasonCode, isNull);

      final beforeNoOpIds = afterUpdate.map((event) => event.eventId).toSet();
      await store.installLocalPackage(sealedUpdate);
      final afterNoOp = await audit.readRecent(limit: 10000);
      expect(
        afterNoOp.map((event) => event.eventId).toSet(),
        equals(beforeNoOpIds),
      );

      final invalidPackage = Map<String, dynamic>.from(sealedUpdate)
        ..['description'] = 'checksum does not cover this mutation';
      await expectLater(
        store.installLocalPackage(invalidPackage),
        throwsA(anything),
      );
      final afterFailure = await audit.readRecent(limit: 10000);
      expect(
        afterFailure.map((event) => event.eventId).toSet(),
        equals(beforeNoOpIds),
      );

      await store.uninstall(_moduleId);
      final beforeReinstallIds = (await audit.readRecent(
        limit: 10000,
      )).map((event) => event.eventId).toSet();
      await store.installLocalPackage(sealedUpdate);
      final afterReinstall = await audit.readRecent(limit: 10000);
      final reinstallAppend = afterReinstall
          .where((event) => !beforeReinstallIds.contains(event.eventId))
          .toList();
      expect(reinstallAppend, hasLength(1));
      expect(reinstallAppend.single.action, 'package.install');
      expect(reinstallAppend.single.outcome, LocalAuditOutcome.success);
      expect(reinstallAppend.single.targetKind, 'package');
      expect(reinstallAppend.single.reasonCode, isNull);

      final beforeRemovalIds = afterReinstall
          .map((event) => event.eventId)
          .toSet();
      await store.uninstall(_moduleId);
      final afterRemoval = await audit.readRecent(limit: 10000);
      final removalAppend = afterRemoval
          .where((event) => !beforeRemovalIds.contains(event.eventId))
          .toList();
      expect(removalAppend, hasLength(1));
      expect(removalAppend.single.action, 'package.remove');
      expect(removalAppend.single.outcome, LocalAuditOutcome.success);
      expect(removalAppend.single.targetKind, 'package');
      // Package identifiers are not opaque UUIDs and must not leak into audit targets.
      expect(removalAppend.single.targetId, isNull);
      expect(removalAppend.single.reasonCode, isNull);
    },
  );

  test(
    'audit reads require the live owner and denied mutations record only safe metadata',
    () async {
      final member = await store.createLocalUser(
        username: _memberUsername,
        displayName: 'Audit member sentinel label',
        password: _passwordSentinel,
      );

      final memberSession = await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _passwordSentinel,
      );
      expect(memberSession, isNotNull);
      expect(memberSession!.userId, member.userId);
      await expectLater(
        audit.readRecent(),
        throwsA(isA<ExtensionStoreException>()),
      );
      // The internal service surface used here exposes the owner read only;
      // the production mutation writer is never called by a test fixture.
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's046-denied-record-opaque',
          values: {
            'label': 'Denied request label sentinel',
            'private_note': _secretSentinel,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      await authenticateOwner();
      final events = await audit.readRecent(limit: 100);
      final denied = events.where(
        (event) => event.outcome == LocalAuditOutcome.denied,
      );
      expect(denied, isNotEmpty);
      expect(
        denied.every((event) => event.action == 'authorization.denied'),
        isTrue,
      );
      const safeReasons = {
        'local_permission_denied',
        'local_identity_required',
        'local_owner_required',
        'local_policy_unavailable',
      };
      expect(
        denied.every((event) => safeReasons.contains(event.reasonCode)),
        isTrue,
      );
      expect(denied.map((event) => event.actorUserId), contains(member.userId));
      final serialized = jsonEncode(events.map(_eventJson).toList());
      expect(serialized, isNot(contains(_secretSentinel)));
      expect(serialized, isNot(contains(_passwordSentinel)));
      expect(serialized, isNot(contains('Denied request label sentinel')));
      expect(serialized, isNot(contains('Audit member sentinel label')));

      store.signOutLocalOwner();
      final beforeIdentityDenial = events.map((event) => event.eventId).toSet();
      await expectLater(
        audit.readRecent(),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's046-unresolved-actor-record',
          values: const {'label': 'No active identity'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await authenticateOwner();
      final afterIdentityDenial = await audit.readRecent(limit: 100);
      final identityDenials = afterIdentityDenial
          .where(
            (event) =>
                !beforeIdentityDenial.contains(event.eventId) &&
                event.action == 'authorization.denied',
          )
          .toList();
      expect(identityDenials, hasLength(1));
      expect(identityDenials.single.reasonCode, 'local_identity_required');
      expect(identityDenials.single.actorUserId, isNull);
    },
  );

  test(
    'audit insert failure rolls back the protected record write and no-op creates no event',
    () async {
      final member = await store.createLocalUser(
        username: _memberUsername,
        displayName: 'No-op member',
        password: _memberPassword,
      );
      final record = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 's046-atomic-record-opaque',
        values: {'label': 'Before audit failure'},
      );
      final injector = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await injector.execute('''
          CREATE TRIGGER s046_abort_audit_insert
          BEFORE INSERT ON local_audit_events
          BEGIN
            SELECT RAISE(ABORT, 's046-fixture-audit-insert-failure');
          END
        ''');
        await expectLater(
          store.updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: record.recordId,
            scope: _scope,
            expectedRevision: record.revision,
            values: {'label': 'Must roll back with audit'},
          ),
          throwsA(anything),
        );
        await injector.execute('DROP TRIGGER s046_abort_audit_insert');
      } finally {
        await injector.close();
      }

      final unchanged = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
      );
      expect(unchanged!.values['label'], 'Before audit failure');
      expect(unchanged.revision, record.revision);
      expect(
        (await audit.readRecent(limit: 100)).where(
          (event) =>
              event.action == 'record.update' &&
              event.targetId == record.recordId,
        ),
        isEmpty,
      );

      final beforeNoOp = await audit.readRecent(limit: 100);
      await store.setLocalUserEnabled(userId: member.userId, enabled: true);
      final afterNoOp = await audit.readRecent(limit: 100);
      expect(
        afterNoOp.map((event) => event.eventId),
        orderedEquals(beforeNoOp.map((event) => event.eventId)),
      );
    },
  );

  test(
    'SQLite writer contention leaves one committed correlated record update',
    () async {
      final record = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: '04600000-0000-4000-8000-000000000011',
        values: const {'label': 'Before contention'},
      );
      final before = await audit.readRecent(limit: 10000);
      final beforeIds = before.map((event) => event.eventId).toSet();
      final lockConnection = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await lockConnection.execute('BEGIN IMMEDIATE');
        var updateCompleted = false;
        final pendingUpdate = store
            .updateRecord(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: record.recordId,
              scope: _scope,
              expectedRevision: record.revision,
              values: const {'label': 'After contention'},
            )
            .then((updated) {
              updateCompleted = true;
              return updated;
            });
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(
          updateCompleted,
          isFalse,
          reason: 'The update completed while SQLite BEGIN IMMEDIATE was held.',
        );
        await lockConnection.execute('COMMIT');
        final updated = await pendingUpdate;
        expect(updateCompleted, isTrue);
        expect(updated.revision, record.revision + 1);
        expect(updated.values['label'], 'After contention');
        final persisted = await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(persisted!.revision, record.revision + 1);
        expect(persisted.values['label'], 'After contention');
      } finally {
        await lockConnection.close();
      }

      final after = await audit.readRecent(limit: 10000);
      final appended = after
          .where((event) => !beforeIds.contains(event.eventId))
          .where(
            (event) =>
                event.action == 'record.update' &&
                event.targetId == record.recordId,
          )
          .toList();
      expect(appended, hasLength(1));
      expect(appended.single.outcome, LocalAuditOutcome.success);
      expect(appended.single.correlationId, isNotEmpty);
      final reread = await audit.readRecent(limit: 10000);
      expect(
        reread
            .firstWhere((event) => event.eventId == appended.single.eventId)
            .correlationId,
        appended.single.correlationId,
      );
      // The public service exposes committed events only, so this exercises
      // contention and checks the committed identity/correlation but cannot
      // inspect IDs allocated inside any rolled-back SQLite attempt.
    },
  );

  test('retention prunes events older than the frozen UTC age limit', () async {
    await store.createLocalRole(name: 'S046 retained old role');
    final original = await audit.readRecent(limit: 100);
    expect(original, isNotEmpty);

    now = now.add(const Duration(days: 366));
    await authenticateOwner();
    final recentRole = await store.createLocalRole(
      name: 'S046 retained new role',
    );
    final retained = await audit.readRecent(limit: 100);

    expect(retained, isNotEmpty);
    expect(retained.map((event) => event.action), contains('role.create'));
    expect(
      retained.map((event) => event.targetId),
      contains(recentRole.roleId),
    );
    expect(
      retained.every(
        (event) =>
            event.occurredAtUtc.isAfter(
              now.subtract(const Duration(days: 365)),
            ) ||
            event.occurredAtUtc.isAtSameMomentAs(
              now.subtract(const Duration(days: 365)),
            ),
      ),
      isTrue,
    );
    expect(
      retained.map((event) => event.eventId),
      isNot(contains(original.first.eventId)),
    );
  });

  test(
    'one real append retains exactly the newest 10,000 events in sequence order',
    () async {
      const firstSeedSequence = 100000;
      const seedCount = 10000;
      final fixtureDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await fixtureDatabase.transaction((transaction) async {
          for (var offset = 0; offset < seedCount; offset++) {
            final sequence = firstSeedSequence + offset;
            await transaction.insert('local_audit_events', {
              'sequence': sequence,
              'event_id': 's046-fixture-event-$sequence',
              'occurred_at_utc': now.toIso8601String(),
              'actor_user_id': ownerUserId,
              'action': 'record.create',
              'target_kind': 'record',
              'target_id': 's046-fixture-record-$sequence',
              'outcome': 'success',
              'reason_code': null,
              'correlation_id': 's046-fixture-correlation-$sequence',
            });
          }
        });
      } finally {
        await fixtureDatabase.close();
      }

      final newRole = await store.createLocalRole(
        name: 'S046 count-retention trigger',
      );
      final retained = await audit.readRecent(limit: 10000);
      final sequences = retained.map((event) => event.sequence).toList();

      expect(retained, hasLength(10000));
      expect(sequences.first, firstSeedSequence + seedCount);
      expect(sequences.last, firstSeedSequence + 1);
      expect(
        sequences,
        orderedEquals(
          List<int>.generate(
            seedCount,
            (index) => firstSeedSequence + seedCount - index,
          ),
        ),
      );
      expect(retained.first.action, 'role.create');
      expect(retained.first.targetId, newRole.roleId);
      expect(
        retained.any(
          (event) => event.eventId == 's046-fixture-event-$firstSeedSequence',
        ),
        isFalse,
      );

      final lowerClamped = await audit.readRecent(limit: 0);
      expect(lowerClamped, hasLength(1));
      expect(lowerClamped.single.sequence, firstSeedSequence + seedCount);

      final upperClamped = await audit.readRecent(limit: 10001);
      expect(upperClamped, hasLength(10000));
      expect(
        upperClamped.map((event) => event.sequence),
        orderedEquals(sequences),
      );
    },
  );

  test(
    'backup restore preserves audit identity and Host-pending metadata behind owner reauthentication',
    () async {
      await store.close();
      await openFixtureStore(enforceLocalIdentity: false);
      await authenticateOwner();
      final record = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 's046-restore-record-opaque',
        values: {'label': 'S020 pending record'},
      );
      await store.markRecordPending(
        recordId: record.recordId,
        scope: _scope,
        commandId: 's020-s046-pending-marker',
      );
      final sourceEvents = await audit.readRecent(limit: 100);

      final sourceRoot = Directory(p.join(temporary.path, 'source'));
      final backupParent = Directory(p.join(temporary.path, 'backups'));
      final targetRoot = Directory(p.join(temporary.path, 'target'));
      final attachmentRoot = Directory(
        p.join(sourceRoot.path, 'ventio_attachments'),
      );
      await backupParent.create();
      await targetRoot.create();
      final attachments = await LocalRecordAttachmentService.open(
        records: store,
        factory: databaseFactoryFfiNoIsolate,
        root: attachmentRoot,
      );
      final backup =
          await LocalWorkspaceBackupService(
            factory: databaseFactoryFfiNoIsolate,
          ).create(
            records: store,
            attachments: attachments,
            destinationParent: backupParent,
            clock: () => now,
          );
      await attachments.close();
      await store.close();

      final restore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        spaceProbe: (_, _) async => true,
      );
      await restore.preflight(
        backup: backup.directory,
        supportDirectory: targetRoot,
      );
      await restore.restore(
        backup: backup.directory,
        supportDirectory: targetRoot,
      );
      final restoredPath = p.join(targetRoot.path, 'ventio_extensions.sqlite3');
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        clock: () => now,
      );
      audit = LocalAuditTrailService(store);
      expect(await store.requiresLocalOwnerReauthentication(), isTrue);
      await expectLater(
        audit.readRecent(),
        throwsA(isA<ExtensionStoreException>()),
      );
      await store.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'S046 Restored Owner',
        username: 's046-restored-owner',
        password: 'S046-restored-owner-password-2026!',
      );
      await store.close();

      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        clock: () => now,
      );
      await store.authenticateLocalOwner(
        username: 's046-restored-owner',
        password: 'S046-restored-owner-password-2026!',
      );
      audit = LocalAuditTrailService(store);
      expect(await store.requiresLocalOwnerReauthentication(), isFalse);
      final restoredEvents = await audit.readRecent(limit: 100);
      expect(
        restoredEvents.map((event) => event.eventId).toSet(),
        containsAll(sourceEvents.map((event) => event.eventId)),
      );
      expect(
        restoredEvents.map((event) => event.sequence).toSet(),
        containsAll(sourceEvents.map((event) => event.sequence)),
      );
      await store.close();
      // Normal reads intentionally hide Host-pending records. Reopen in the
      // compatibility fixture mode only for this metadata-preservation check;
      // owner reauthentication and the owner-gated audit read were asserted
      // above with identity enforcement enabled.
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        clock: () => now,
        enforceLocalIdentity: false,
      );
      final pending = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
      );
      expect(pending!.pendingCommandId, 's020-s046-pending-marker');
      expect(pending.authorityState, 'PENDING');
    },
  );
}
