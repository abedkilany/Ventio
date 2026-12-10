import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

const _target = LocalRecordSharingTarget(
  workspaceId: 'workspace-one',
  moduleId: 'example.assets',
  docTypeName: 'Asset',
  recordId: 'asset-one',
  scope: RecordScope(
    organizationId: 'org-one',
    companyId: 'company-one',
    branchId: 'branch-one',
  ),
);

class _SharingAudit implements LocalAuditEventPort {
  final actions = <String>[];
  final targetIds = <String?>[];

  @override
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  }) async {
    actions.add(action);
    targetIds.add(targetId);
  }

  @override
  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  }) async {}

  @override
  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  }) async => [];
}

class _SharingAuthorization implements LocalRecordSharingAuthorizationPort {
  String actor = 'owner';
  final Set<String> eligibleUsers = {'member', 'disabled'};
  final Set<String> eligibleRoles = {'reviewers'};
  final Map<String, Set<String>> rolesByUser = {
    'member': {'reviewers'},
  };
  final Set<String> blockedTargets = {};
  final Set<String> ineligibleGrantors = {};
  final List<LocalRecordShareAccess> requestedGrantAccesses = [];
  bool mayManageShares = true;

  @override
  Object? captureSessionToken() => actor;

  @override
  bool isSessionCurrent(Object token, String workspaceId, String userId) =>
      token == actor && userId == actor && workspaceId == _target.workspaceId;

  @override
  Future<String> requireAuthenticatedUserId(DatabaseExecutor executor) async =>
      actor;

  @override
  Future<void> requireGrantAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId, {
    LocalRecordShareAccess requestedAccess = LocalRecordShareAccess.read,
  }) async {
    requestedGrantAccesses.add(requestedAccess);
    if (!mayManageShares || actorUserId != 'owner') {
      throw StateError('Share management is not authorized.');
    }
  }

  @override
  Future<void> requireGrantManagementAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId,
  ) async {
    if (!mayManageShares || actorUserId != 'owner') {
      throw StateError('Share revocation is not authorized.');
    }
  }

  @override
  Future<bool> originalGrantorStillEligible(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String grantorUserId,
    required LocalRecordShareAccess requestedAccess,
  }) async =>
      grantorUserId == 'owner' &&
      !ineligibleGrantors.contains(grantorUserId) &&
      (requestedAccess != LocalRecordShareAccess.write || mayManageShares);

  @override
  Future<void> requireEligibleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
  }) async {
    if (workspaceId != _target.workspaceId ||
        !eligibleUsers.contains(recipientUserId) ||
        recipientUserId == 'disabled') {
      throw StateError('Recipient is not eligible.');
    }
  }

  @override
  Future<void> requireEligibleRoleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientRoleId,
  }) async {
    if (workspaceId != _target.workspaceId ||
        !eligibleRoles.contains(recipientRoleId)) {
      throw StateError('Role is not eligible.');
    }
  }

  @override
  Future<Set<String>> activeRoleIdsForUser(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
  }) async => workspaceId == _target.workspaceId
      ? (rolesByUser[userId] ?? const <String>{})
      : const <String>{};

  @override
  Future<bool> permitsSharedOperation(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  }) async =>
      !blockedTargets.contains(target.recordId) &&
      userId == actor &&
      (recipientRoleId == null ||
          (rolesByUser[userId] ?? const <String>{}).contains(
            recipientRoleId,
          )) &&
      (operation == 'read' || grantAccess == LocalRecordShareAccess.write);

  @override
  Future<bool> permitsSharedOperationForUser(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  }) async =>
      !blockedTargets.contains(target.recordId) &&
      eligibleUsers.contains(userId) &&
      userId != 'disabled' &&
      operation == 'read' &&
      grantAccess == LocalRecordShareAccess.read &&
      (recipientRoleId == null ||
          (rolesByUser[userId] ?? const <String>{}).contains(recipientRoleId));
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late _SharingAuthorization authorization;
  late _SharingAudit audit;
  late LocalRecordSharingRepository repository;
  var tick = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio-s098-');
    final path = '${directory.path}/sharing.sqlite';
    database = await databaseFactoryFfiNoIsolate.openDatabase(path);
    transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalRecordSharingRepository.createSchema(database);
    authorization = _SharingAuthorization();
    audit = _SharingAudit();
    tick = DateTime.utc(2026, 12, 6, 12);
    nextId = 0;
    repository = LocalRecordSharingRepository(
      transactions: transactions,
      authorization: authorization,
      auditEvents: audit,
      clock: () => tick,
      idGenerator: () =>
          '00000000-0000-4000-8000-${(nextId++).toString().padLeft(12, '0')}',
    );
  });

  tearDown(() async {
    await transactions.close();
    await directory.delete(recursive: true);
  });

  test(
    'read and write grants remain distinct and expire at the boundary',
    () async {
      final grant = await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.read,
        expiresAtUtc: tick.add(const Duration(minutes: 5)),
      );
      expect(grant.grantId, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(audit.actions, ['record.share.grant']);
      expect(audit.targetIds, [grant.grantId]);
      authorization.actor = 'member';
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isTrue,
      );
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'write',
        ),
        isFalse,
      );
      tick = tick.add(const Duration(minutes: 5));
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isFalse,
      );
    },
  );

  test(
    'revokes effective access when the original grantor becomes ineligible',
    () async {
      await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.read,
      );
      authorization.actor = 'member';
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isTrue,
      );
      authorization.ineligibleGrantors.add('owner');
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isFalse,
      );
    },
  );

  test(
    'revocation and current record restrictions take effect immediately',
    () async {
      final grant = await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.write,
      );
      expect(
        authorization.requestedGrantAccesses.last,
        LocalRecordShareAccess.write,
      );
      authorization.actor = 'member';
      authorization.blockedTargets.add(_target.recordId);
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isFalse,
      );
      authorization.blockedTargets.clear();
      authorization.actor = 'owner';
      final wrongContext = LocalRecordSharingTarget(
        workspaceId: _target.workspaceId,
        moduleId: _target.moduleId,
        docTypeName: _target.docTypeName,
        recordId: 'another-record',
        scope: _target.scope,
      );
      await expectLater(
        repository.revokeGrant(target: wrongContext, grantId: grant.grantId),
        throwsStateError,
      );
      authorization.mayManageShares = false;
      await expectLater(
        repository.revokeGrant(target: _target, grantId: grant.grantId),
        throwsStateError,
      );
      authorization.mayManageShares = true;
      await repository.revokeGrant(target: _target, grantId: grant.grantId);
      expect(audit.actions, ['record.share.grant', 'record.share.revoke']);
      expect(audit.targetIds, [grant.grantId, grant.grantId]);
      await expectLater(
        repository.revokeGrant(target: _target, grantId: grant.grantId),
        throwsStateError,
      );
      expect(audit.actions, ['record.share.grant', 'record.share.revoke']);
      expect(audit.targetIds, [grant.grantId, grant.grantId]);
      authorization.actor = 'member';
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'write',
        ),
        isFalse,
      );
    },
  );

  test(
    'rejects unauthorized grantors, disabled users, and duplicate active grants',
    () async {
      authorization.actor = 'member';
      await expectLater(
        repository.createGrant(
          target: _target,
          recipientUserId: 'owner',
          access: LocalRecordShareAccess.read,
        ),
        throwsStateError,
      );
      authorization.actor = 'owner';
      await expectLater(
        repository.createGrant(
          target: _target,
          recipientUserId: 'disabled',
          access: LocalRecordShareAccess.read,
        ),
        throwsStateError,
      );
      await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.read,
      );
      await expectLater(
        repository.createGrant(
          target: _target,
          recipientUserId: 'member',
          access: LocalRecordShareAccess.write,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'role grants follow current membership and remain read-only when granted read',
    () async {
      await expectLater(
        repository.createRoleGrant(
          target: _target,
          recipientRoleId: 'unknown-role',
          access: LocalRecordShareAccess.read,
        ),
        throwsStateError,
      );
      final grant = await repository.createRoleGrant(
        target: _target,
        recipientRoleId: 'reviewers',
        access: LocalRecordShareAccess.read,
      );
      expect(grant.recipientKind, LocalRecordShareRecipientKind.role);
      expect(grant.recipientId, 'reviewers');
      authorization.actor = 'member';
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isTrue,
      );
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'write',
        ),
        isFalse,
      );
      authorization.rolesByUser['member']!.clear();
      expect(
        await repository.permitsSharedOperation(
          target: _target,
          operation: 'read',
        ),
        isFalse,
      );
    },
  );

  test(
    'cross-user resolver observes active role membership, revocation and disabled users',
    () async {
      final userGrant = await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.read,
      );
      final roleGrant = await repository.createRoleGrant(
        target: _target,
        recipientRoleId: 'reviewers',
        access: LocalRecordShareAccess.read,
      );
      Future<bool> resolve(String userId) => database.transaction(
        (executor) => repository.permitsSharedOperationForUserWithin(
          executor,
          target: _target,
          userId: userId,
          operation: 'read',
        ),
      );

      expect(authorization.actor, 'owner');
      expect(await resolve('member'), isTrue);
      expect(authorization.actor, 'owner');
      authorization.rolesByUser['member']!.clear();
      expect(
        await resolve('member'),
        isTrue,
        reason:
            'The exact USER grant remains active after role membership changes.',
      );
      await repository.revokeGrant(target: _target, grantId: userGrant.grantId);
      expect(
        await resolve('member'),
        isFalse,
        reason:
            'The ROLE grant no longer matches after its live membership is removed.',
      );
      authorization.rolesByUser['member']!.add('reviewers');
      expect(await resolve('member'), isTrue);
      await repository.revokeGrant(target: _target, grantId: roleGrant.grantId);
      expect(await resolve('member'), isFalse);
      expect(await resolve('disabled'), isFalse);
      expect(authorization.actor, 'owner');
    },
  );

  test(
    'grant list is manager-only and omits revoked and expired entries',
    () async {
      final active = await repository.createGrant(
        target: _target,
        recipientUserId: 'member',
        access: LocalRecordShareAccess.read,
      );
      final expiring = await repository.createRoleGrant(
        target: _target,
        recipientRoleId: 'reviewers',
        access: LocalRecordShareAccess.read,
        expiresAtUtc: tick.add(const Duration(minutes: 1)),
      );
      final revoked = await repository.createRoleGrant(
        target: LocalRecordSharingTarget(
          workspaceId: _target.workspaceId,
          moduleId: _target.moduleId,
          docTypeName: _target.docTypeName,
          recordId: 'other-record',
          scope: _target.scope,
        ),
        recipientRoleId: 'reviewers',
        access: LocalRecordShareAccess.read,
      );
      await repository.revokeGrant(
        target: revoked.target,
        grantId: revoked.grantId,
      );
      expect(
        (await repository.listActiveGrants(
          _target,
        )).map((item) => item.grantId),
        [active.grantId, expiring.grantId],
      );
      authorization.mayManageShares = false;
      await expectLater(repository.listActiveGrants(_target), throwsStateError);
    },
  );
}
