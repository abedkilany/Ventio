import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';

const localRecordSharingGrantsTableName = 'local_record_sharing_grants';

enum LocalRecordShareAccess { read, write }

enum LocalRecordShareRecipientKind { user, role }

/// Complete local record context. A bare record id is never a share key.
class LocalRecordSharingTarget {
  const LocalRecordSharingTarget({
    required this.workspaceId,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.scope,
  });

  final String workspaceId;
  final String moduleId;
  final String docTypeName;
  final String recordId;
  final RecordScope scope;

  void validate() {
    for (final value in [workspaceId, moduleId, docTypeName, recordId]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('A complete local record context is required.');
      }
    }
    scope.validate();
  }

  List<Object?> get databaseKey => [
    workspaceId,
    moduleId,
    docTypeName,
    recordId,
    scope.organizationId,
    scope.companyId,
    scope.branchId,
  ];
}

class LocalRecordSharingGrant {
  const LocalRecordSharingGrant({
    required this.grantId,
    required this.target,
    required this.grantorUserId,
    required this.recipientKind,
    required this.recipientId,
    required this.access,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.expiresAtUtc,
    this.revokedAtUtc,
  });

  final String grantId;
  final LocalRecordSharingTarget target;
  final String grantorUserId;
  final LocalRecordShareRecipientKind recipientKind;
  final String recipientId;
  final LocalRecordShareAccess access;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final DateTime? expiresAtUtc;
  final DateTime? revokedAtUtc;

  bool isActiveAt(DateTime nowUtc) =>
      revokedAtUtc == null &&
      (expiresAtUtc == null || expiresAtUtc!.isAfter(nowUtc));
}

/// Security adapter backed by the current local session, record/field policy,
/// and owner/delegation rules. Implementations must resolve actors from the
/// authenticated session and recheck mutable policy in [executor].
abstract interface class LocalRecordSharingAuthorizationPort {
  Object? captureSessionToken();
  bool isSessionCurrent(Object token, String workspaceId, String userId);

  Future<String> requireAuthenticatedUserId(DatabaseExecutor executor);

  /// Enforces record-owner or explicitly delegated share-management rights.
  Future<void> requireGrantAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId, {
    LocalRecordShareAccess requestedAccess = LocalRecordShareAccess.read,
  });

  /// Owner-only grant metadata management, separate from record access.
  Future<void> requireGrantManagementAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId,
  );

  /// Revalidates the original grantor without switching to that user's
  /// session. Implementations must check active workspace membership and the
  /// same owner/delegated authority class that permitted [requestedAccess].
  Future<bool> originalGrantorStillEligible(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String grantorUserId,
    required LocalRecordShareAccess requestedAccess,
  });

  /// Requires an active same-workspace local user; disabled or unknown users
  /// must not be accepted as share recipients.
  Future<void> requireEligibleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
  });

  Future<void> requireEligibleRoleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientRoleId,
  });

  /// Resolve assigned workspace roles from the current identity store, never
  /// from UI supplied role labels or IDs.
  Future<Set<String>> activeRoleIdsForUser(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
  });

  /// Rechecks immutable record restrictions and current row/field policy for a
  /// proposed use of a share. A grant can never override this decision.
  Future<bool> permitsSharedOperation(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  });

  /// Evaluates a read share for another verified active user in the same
  /// executor without switching the authenticated session. Intended only for
  /// trusted in-transaction audience checks such as S097 mentions.
  Future<bool> permitsSharedOperationForUser(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  });
}

/// Local, transactional grant lifecycle. Its access resolver only returns a
/// grant after the current authorization adapter rechecks record and field
/// restrictions; callers must still apply the standard field projection and
/// operation authorization paths.
class LocalRecordSharingRepository {
  LocalRecordSharingRepository({
    required this._transactions,
    required this._authorization,
    required this._auditEvents,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? _newId;

  final LocalStoreTransactionBoundary _transactions;
  final LocalRecordSharingAuthorizationPort _authorization;
  final LocalAuditEventPort _auditEvents;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  static String _newId() => _newOpaqueUuid();

  static String _newOpaqueUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  static Future<void> createSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localRecordSharingGrantsTableName (
        grant_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        organization_id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        grantor_user_id TEXT NOT NULL,
        recipient_kind TEXT NOT NULL CHECK (recipient_kind IN ('USER', 'ROLE')),
        recipient_id TEXT NOT NULL,
        access TEXT NOT NULL CHECK (access IN ('READ', 'WRITE')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        expires_at_utc TEXT,
        expiry_observed_at_utc TEXT,
        revoked_at_utc TEXT,
        CHECK (grantor_user_id <> recipient_id OR recipient_kind = 'ROLE')
      )
    ''');
    final columns = await executor.rawQuery(
      'PRAGMA table_info($localRecordSharingGrantsTableName)',
    );
    if (!columns.any((row) => row['name'] == 'expiry_observed_at_utc')) {
      await executor.execute(
        'ALTER TABLE $localRecordSharingGrantsTableName '
        'ADD COLUMN expiry_observed_at_utc TEXT',
      );
    }
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_record_sharing_active_target
      ON $localRecordSharingGrantsTableName (
        workspace_id, module_id, doctype_name, record_id,
        organization_id, company_id, branch_id, recipient_kind, recipient_id,
        revoked_at_utc, expires_at_utc
      )
    ''');
  }

  Future<LocalRecordSharingGrant> createGrant({
    required LocalRecordSharingTarget target,
    required String recipientUserId,
    required LocalRecordShareAccess access,
    DateTime? expiresAtUtc,
  }) {
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) {
      return Future.error(
        StateError('An authenticated local session is required.'),
      );
    }
    _transactions.ensureOpen();
    target.validate();
    _requireIdentity(recipientUserId, 'A local recipient is required.');
    final now = _now();
    if (expiresAtUtc != null && !expiresAtUtc.isAfter(now)) {
      throw ArgumentError.value(
        expiresAtUtc,
        'expiresAtUtc',
        'Expiry must be in the future.',
      );
    }
    final expiry = expiresAtUtc?.toUtc();
    return _transactions.runRetryingWrite((transaction) async {
      final grantor = await _authorization.requireAuthenticatedUserId(
        transaction,
      );
      _requireIdentity(grantor, 'An authenticated local user is required.');
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      if (grantor == recipientUserId) {
        throw ArgumentError('A user cannot grant a record to themselves.');
      }
      await _authorization.requireGrantAuthority(
        transaction,
        target,
        grantor,
        requestedAccess: access,
      );
      await _observeExpiredGrants(transaction, target);
      await _authorization.requireEligibleRecipient(
        transaction,
        workspaceId: target.workspaceId,
        recipientUserId: recipientUserId,
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      final existing = await transaction.query(
        localRecordSharingGrantsTableName,
        columns: const ['grant_id'],
        where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND recipient_kind = 'USER' AND recipient_id = ? AND revoked_at_utc IS NULL
          AND expiry_observed_at_utc IS NULL
          AND (expires_at_utc IS NULL OR expires_at_utc > ?)''',
        whereArgs: [
          ...target.databaseKey,
          recipientUserId,
          now.toIso8601String(),
        ],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('An active share already exists for this recipient.');
      }
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      final grant = LocalRecordSharingGrant(
        grantId: _newIdChecked(),
        target: target,
        grantorUserId: grantor,
        recipientKind: LocalRecordShareRecipientKind.user,
        recipientId: recipientUserId,
        access: access,
        createdAtUtc: now,
        updatedAtUtc: now,
        expiresAtUtc: expiry,
      );
      await transaction.insert(localRecordSharingGrantsTableName, {
        ..._targetValues(target),
        'grant_id': grant.grantId,
        'grantor_user_id': grantor,
        'recipient_kind': 'USER',
        'recipient_id': recipientUserId,
        'access': _accessName(access),
        'created_at_utc': now.toIso8601String(),
        'updated_at_utc': now.toIso8601String(),
        'expires_at_utc': expiry?.toIso8601String(),
        'revoked_at_utc': null,
      });
      await _auditEvents.appendSuccess(
        transaction,
        action: 'record.share.grant',
        targetKind: 'record',
        targetId: grant.grantId,
        correlationId: _newOpaqueUuid(),
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      return grant;
    });
  }

  /// Creates an explicit workspace-role grant. The identity adapter must
  /// reject unknown/reserved roles and later resolve live membership for each
  /// access decision; this row is never a role-membership snapshot.
  Future<LocalRecordSharingGrant> createRoleGrant({
    required LocalRecordSharingTarget target,
    required String recipientRoleId,
    required LocalRecordShareAccess access,
    DateTime? expiresAtUtc,
  }) {
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) {
      return Future.error(
        StateError('An authenticated local session is required.'),
      );
    }
    _transactions.ensureOpen();
    target.validate();
    _requireIdentity(recipientRoleId, 'A local role is required.');
    final now = _now();
    if (expiresAtUtc != null && !expiresAtUtc.isAfter(now)) {
      throw ArgumentError.value(
        expiresAtUtc,
        'expiresAtUtc',
        'Expiry must be in the future.',
      );
    }
    final expiry = expiresAtUtc?.toUtc();
    return _transactions.runRetryingWrite((transaction) async {
      final grantor = await _authorization.requireAuthenticatedUserId(
        transaction,
      );
      _requireIdentity(grantor, 'An authenticated local user is required.');
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      await _authorization.requireGrantAuthority(
        transaction,
        target,
        grantor,
        requestedAccess: access,
      );
      await _observeExpiredGrants(transaction, target);
      await _authorization.requireEligibleRoleRecipient(
        transaction,
        workspaceId: target.workspaceId,
        recipientRoleId: recipientRoleId,
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      final existing = await transaction.query(
        localRecordSharingGrantsTableName,
        columns: const ['grant_id'],
        where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND recipient_kind = 'ROLE' AND recipient_id = ?
          AND revoked_at_utc IS NULL
          AND expiry_observed_at_utc IS NULL
          AND (expires_at_utc IS NULL OR expires_at_utc > ?)''',
        whereArgs: [
          ...target.databaseKey,
          recipientRoleId,
          now.toIso8601String(),
        ],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('An active share already exists for this role.');
      }
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      final grant = LocalRecordSharingGrant(
        grantId: _newIdChecked(),
        target: target,
        grantorUserId: grantor,
        recipientKind: LocalRecordShareRecipientKind.role,
        recipientId: recipientRoleId,
        access: access,
        createdAtUtc: now,
        updatedAtUtc: now,
        expiresAtUtc: expiry,
      );
      await transaction.insert(localRecordSharingGrantsTableName, {
        ..._targetValues(target),
        'grant_id': grant.grantId,
        'grantor_user_id': grantor,
        'recipient_kind': 'ROLE',
        'recipient_id': recipientRoleId,
        'access': _accessName(access),
        'created_at_utc': now.toIso8601String(),
        'updated_at_utc': now.toIso8601String(),
        'expires_at_utc': expiry?.toIso8601String(),
        'revoked_at_utc': null,
      });
      await _auditEvents.appendSuccess(
        transaction,
        action: 'record.share.grant',
        targetKind: 'record',
        targetId: grant.grantId,
        correlationId: _newOpaqueUuid(),
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, grantor);
      return grant;
    });
  }

  Future<void> revokeGrant({
    required LocalRecordSharingTarget target,
    required String grantId,
  }) {
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) {
      return Future.error(
        StateError('An authenticated local session is required.'),
      );
    }
    _transactions.ensureOpen();
    target.validate();
    _requireIdentity(grantId, 'A share grant is required.');
    return _transactions.runRetryingWrite((transaction) async {
      final actor = await _authorization.requireAuthenticatedUserId(
        transaction,
      );
      _requireIdentity(actor, 'An authenticated local user is required.');
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      await _authorization.requireGrantManagementAuthority(
        transaction,
        target,
        actor,
      );
      await _observeExpiredGrants(transaction, target);
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      final rows = await transaction.query(
        localRecordSharingGrantsTableName,
        columns: const ['grant_id', 'grantor_user_id'],
        where: '''grant_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND revoked_at_utc IS NULL''',
        whereArgs: [grantId, ...target.databaseKey],
        limit: 1,
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      if (rows.isEmpty || rows.single['grantor_user_id'] != actor) {
        throw StateError('The share is unavailable.');
      }
      final now = _now().toIso8601String();
      await transaction.update(
        localRecordSharingGrantsTableName,
        {'revoked_at_utc': now, 'updated_at_utc': now},
        where: '''grant_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND revoked_at_utc IS NULL''',
        whereArgs: [grantId, ...target.databaseKey],
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      await _auditEvents.appendSuccess(
        transaction,
        action: 'record.share.revoke',
        targetKind: 'record',
        targetId: grantId,
        correlationId: _newOpaqueUuid(),
      );
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
    });
  }

  /// Lists unexpired, unrevoked metadata for exact-target owner cleanup.
  /// A listed grant can be ineffective when its record is no longer local.
  /// Listing never grants record access.
  Future<List<LocalRecordSharingGrant>> listActiveGrants(
    LocalRecordSharingTarget target,
  ) {
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) {
      return Future.error(
        StateError('An authenticated local session is required.'),
      );
    }
    _transactions.ensureOpen();
    target.validate();
    return _transactions.runRetryingWrite((executor) async {
      final actor = await _authorization.requireAuthenticatedUserId(executor);
      _requireIdentity(actor, 'An authenticated local user is required.');
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      await _authorization.requireGrantManagementAuthority(
        executor,
        target,
        actor,
      );
      await _observeExpiredGrants(executor, target);
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      final rows = await executor.query(
        localRecordSharingGrantsTableName,
        where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND grantor_user_id = ?
          AND revoked_at_utc IS NULL
          AND expiry_observed_at_utc IS NULL
          AND (expires_at_utc IS NULL OR expires_at_utc > ?)''',
        whereArgs: [...target.databaseKey, actor, _now().toIso8601String()],
        orderBy: 'created_at_utc ASC, grant_id ASC',
        limit: 100,
      );
      if (rows.length == 100) {
        throw StateError(
          'The active share list exceeds its safe display bound.',
        );
      }
      _ensureSessionCurrent(sessionToken, target.workspaceId, actor);
      return List.unmodifiable(rows.map(_grantFromRow));
    });
  }

  /// Records expiry once, when the owner next manages the exact target.
  /// Authorization denies expired shares independently of this audit write.
  Future<void> _observeExpiredGrants(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
  ) async {
    final now = _now().toIso8601String();
    final rows = await executor.query(
      localRecordSharingGrantsTableName,
      columns: const ['grant_id'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND record_id = ? AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND revoked_at_utc IS NULL AND expiry_observed_at_utc IS NULL
        AND expires_at_utc IS NOT NULL AND expires_at_utc <= ?''',
      whereArgs: [...target.databaseKey, now],
      orderBy: 'expires_at_utc, grant_id',
      limit: 100,
    );
    for (final row in rows) {
      final id = row['grant_id']! as String;
      final changed = await executor.update(
        localRecordSharingGrantsTableName,
        {'expiry_observed_at_utc': now, 'updated_at_utc': now},
        where:
            'grant_id = ? AND expiry_observed_at_utc IS NULL AND revoked_at_utc IS NULL',
        whereArgs: [id],
      );
      if (changed == 1) {
        await _auditEvents.appendSuccess(
          executor,
          action: 'record.share.expire',
          targetKind: 'record',
          targetId: id,
          correlationId: _newOpaqueUuid(),
        );
      }
    }
  }

  /// Resolves an operation for the authenticated local account. It never
  /// accepts a caller-supplied recipient identity and always rechecks current
  /// record restrictions after finding a matching, unexpired grant.
  Future<bool> permitsSharedOperation({
    required LocalRecordSharingTarget target,
    required String operation,
  }) {
    _transactions.ensureOpen();
    target.validate();
    if (operation != 'read' && operation != 'write') {
      throw ArgumentError.value(operation, 'operation');
    }
    return _transactions.runReadTransaction(
      (transaction) => permitsSharedOperationWithin(
        transaction,
        target: target,
        operation: operation,
      ),
    );
  }

  /// Evaluates an additional share grant using the caller's existing executor.
  /// Record reads/writes must use this form so grant lookup, current roles and
  /// row authorization share the canonical operation transaction.
  Future<bool> permitsSharedOperationWithin(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String operation,
  }) async {
    target.validate();
    if (operation != 'read' && operation != 'write') {
      throw ArgumentError.value(operation, 'operation');
    }
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) return false;
    final userId = await _authorization.requireAuthenticatedUserId(executor);
    _requireIdentity(userId, 'An authenticated local user is required.');
    _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
    final roleIds = await _authorization.activeRoleIdsForUser(
      executor,
      workspaceId: target.workspaceId,
      userId: userId,
    );
    _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
    if (roleIds.length > 64 ||
        roleIds.any((roleId) => roleId.trim().isEmpty || roleId.length > 256)) {
      _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
      return false;
    }
    final roleClause = roleIds.isEmpty
        ? ''
        : ' OR (recipient_kind = \'ROLE\' AND recipient_id IN (${List.filled(roleIds.length, '?').join(',')}))';
    final rows = await executor.query(
      localRecordSharingGrantsTableName,
      columns: const [
        'access',
        'expires_at_utc',
        'recipient_kind',
        'recipient_id',
        'grantor_user_id',
      ],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND revoked_at_utc IS NULL
          AND expiry_observed_at_utc IS NULL
        AND ((recipient_kind = 'USER' AND recipient_id = ?) $roleClause)''',
      whereArgs: [...target.databaseKey, userId, ...roleIds],
      orderBy: 'created_at_utc DESC, grant_id DESC',
      limit: 256,
    );
    // The canonical resolver fails closed rather than silently ignoring a
    // large or malformed grant set.
    if (rows.length == 256) {
      _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
      return false;
    }
    final now = _now();
    for (final row in rows) {
      final access = _parseAccess(row['access']);
      final grantorUserId = row['grantor_user_id'];
      if (access == null ||
          grantorUserId is! String ||
          grantorUserId.trim().isEmpty ||
          grantorUserId.length > 256 ||
          !{'USER', 'ROLE'}.contains(row['recipient_kind']) ||
          row['recipient_id'] is! String) {
        _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
        return false;
      }
      final expiresAt = _parseUtc(row['expires_at_utc']);
      if (expiresAt != null && !expiresAt.isAfter(now)) continue;
      if (operation == 'write' && access != LocalRecordShareAccess.write) {
        continue;
      }
      if (!await _authorization.originalGrantorStillEligible(
        executor,
        target: target,
        grantorUserId: grantorUserId,
        requestedAccess: access,
      )) {
        _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
        continue;
      }
      _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
      if (await _authorization.permitsSharedOperation(
        executor,
        target: target,
        userId: userId,
        operation: operation,
        grantAccess: access,
        recipientRoleId: row['recipient_kind'] == 'ROLE'
            ? row['recipient_id']! as String
            : null,
      )) {
        _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
        return true;
      }
      _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
    }
    _ensureSessionCurrent(sessionToken, target.workspaceId, userId);
    return false;
  }

  Future<bool> permitsSharedOperationForUserWithin(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
  }) async {
    target.validate();
    if (operation != 'read' || userId.trim().isEmpty || userId.length > 256) {
      return false;
    }
    try {
      await _authorization.requireEligibleRecipient(
        executor,
        workspaceId: target.workspaceId,
        recipientUserId: userId,
      );
    } on Object {
      return false;
    }
    final roleIds = await _authorization.activeRoleIdsForUser(
      executor,
      workspaceId: target.workspaceId,
      userId: userId,
    );
    if (roleIds.length > 64 ||
        roleIds.any((roleId) => roleId.trim().isEmpty || roleId.length > 256)) {
      return false;
    }
    final roleClause = roleIds.isEmpty
        ? ''
        : ' OR (recipient_kind = \'ROLE\' AND recipient_id IN (${List.filled(roleIds.length, '?').join(',')}))';
    final rows = await executor.query(
      localRecordSharingGrantsTableName,
      columns: const [
        'access',
        'expires_at_utc',
        'recipient_kind',
        'recipient_id',
        'grantor_user_id',
      ],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ? AND revoked_at_utc IS NULL
        AND expiry_observed_at_utc IS NULL
        AND ((recipient_kind = 'USER' AND recipient_id = ?) $roleClause)''',
      whereArgs: [...target.databaseKey, userId, ...roleIds],
      orderBy: 'created_at_utc DESC, grant_id DESC',
      limit: 257,
    );
    if (rows.length > 256) return false;
    final now = _now();
    for (final row in rows) {
      final access = _parseAccess(row['access']);
      final grantor = row['grantor_user_id'];
      final recipientKind = row['recipient_kind'];
      final recipientId = row['recipient_id'];
      if (access == null ||
          grantor is! String ||
          grantor.trim().isEmpty ||
          !{'USER', 'ROLE'}.contains(recipientKind) ||
          recipientId is! String ||
          (recipientKind == 'USER' && recipientId != userId) ||
          (recipientKind == 'ROLE' && !roleIds.contains(recipientId))) {
        return false;
      }
      // WRITE also implies READ, matching the authenticated resolver.
      final expiresAt = _parseUtc(row['expires_at_utc']);
      if (expiresAt != null && !expiresAt.isAfter(now)) continue;
      if (!await _authorization.originalGrantorStillEligible(
        executor,
        target: target,
        grantorUserId: grantor,
        requestedAccess: access,
      )) {
        continue;
      }
      if (await _authorization.permitsSharedOperationForUser(
        executor,
        target: target,
        userId: userId,
        operation: operation,
        grantAccess: access,
        recipientRoleId: recipientKind == 'ROLE' ? recipientId : null,
      )) {
        return true;
      }
    }
    return false;
  }

  DateTime _now() => _clock().toUtc();

  void _ensureSessionCurrent(Object token, String workspaceId, String userId) {
    if (!_authorization.isSessionCurrent(token, workspaceId, userId)) {
      throw StateError('The sharing session changed.');
    }
  }

  String _newIdChecked() {
    final value = _idGenerator();
    if (!_opaqueUuid.hasMatch(value)) {
      throw ArgumentError('The share grant id is invalid.');
    }
    return value;
  }

  static final _opaqueUuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static void _requireIdentity(String value, String message) {
    if (value.trim().isEmpty || value.length > 256) {
      throw ArgumentError(message);
    }
  }

  static String _accessName(LocalRecordShareAccess access) => switch (access) {
    LocalRecordShareAccess.read => 'READ',
    LocalRecordShareAccess.write => 'WRITE',
  };

  static LocalRecordShareAccess? _parseAccess(Object? value) => switch (value) {
    'READ' => LocalRecordShareAccess.read,
    'WRITE' => LocalRecordShareAccess.write,
    _ => null,
  };

  static DateTime? _parseUtc(Object? value) {
    if (value == null) return null;
    if (value is! String) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null || !parsed.isUtc) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return parsed;
  }

  static Map<String, Object?> _targetValues(LocalRecordSharingTarget target) =>
      {
        'workspace_id': target.workspaceId,
        'module_id': target.moduleId,
        'doctype_name': target.docTypeName,
        'record_id': target.recordId,
        'organization_id': target.scope.organizationId,
        'company_id': target.scope.companyId,
        'branch_id': target.scope.branchId,
      };

  static LocalRecordSharingGrant _grantFromRow(Map<String, Object?> row) {
    final kind = switch (row['recipient_kind']) {
      'USER' => LocalRecordShareRecipientKind.user,
      'ROLE' => LocalRecordShareRecipientKind.role,
      _ => throw const FormatException(
        'Stored share recipient kind is invalid.',
      ),
    };
    final access = _parseAccess(row['access']);
    if (access == null) {
      throw const FormatException('Stored share access is invalid.');
    }
    return LocalRecordSharingGrant(
      grantId: row['grant_id']! as String,
      target: LocalRecordSharingTarget(
        workspaceId: row['workspace_id']! as String,
        moduleId: row['module_id']! as String,
        docTypeName: row['doctype_name']! as String,
        recordId: row['record_id']! as String,
        scope: RecordScope(
          organizationId: row['organization_id']! as String,
          companyId: row['company_id']! as String,
          branchId: row['branch_id']! as String,
        ),
      ),
      grantorUserId: row['grantor_user_id']! as String,
      recipientKind: kind,
      recipientId: row['recipient_id']! as String,
      access: access,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
      updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String).toUtc(),
      expiresAtUtc: (row['expires_at_utc'] as String?) == null
          ? null
          : DateTime.parse(row['expires_at_utc']! as String).toUtc(),
      revokedAtUtc: (row['revoked_at_utc'] as String?) == null
          ? null
          : DateTime.parse(row['revoked_at_utc']! as String).toUtc(),
    );
  }
}
