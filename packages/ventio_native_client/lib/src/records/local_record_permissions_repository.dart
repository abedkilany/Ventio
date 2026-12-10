import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';

const localRecordPoliciesTableName = 'local_record_policies';

/// Owns the workspace-local S042 declarative row policy contract.
///
/// This repository is intentionally internal. Its policy authoring API is
/// owner-session-only and is not wired to application UI controls.
class LocalRecordPermissionsRepository {
  const LocalRecordPermissionsRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
  });

  static const int maxBooleanDepth = 8;
  static const int maxAstNodes = 128;
  static const int maxInValues = 100;
  static const int maxStringLiteralUtf8Bytes = 4096;
  static const int maxSerializedPolicyBytes = 32768;
  static const Set<String> operations = {'read', 'create', 'update', 'delete'};
  static const Set<String> effects = {'ALLOW', 'DENY'};

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalSchemaReadPort _schema;

  /// Owner-managed. Role IDs are validated against this workspace and are
  /// never accepted from package/application imports.
  Future<void> setPolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String effect,
    required Map<String, dynamic> predicate,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    _validateKeys(
      roleId: roleId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      operation: operation,
      effect: effect,
    );
    await _transactions.runRetryingWrite((transaction) async {
      await _requireCurrentOwner(transaction);
      final session = _identity.authenticatedLocalSession;
      if (session == null) throw _denied();
      await _requireRoleInWorkspace(transaction, session.workspaceId, roleId);
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      final canonicalPredicate = _validatePredicate(predicate, definition);
      final document = <String, dynamic>{
        'version': 1,
        'effect': effect,
        'predicate': canonicalPredicate,
      };
      final encoded = canonicalJson(document);
      if (utf8.encode(encoded).length > maxSerializedPolicyBytes) {
        throw const ExtensionStoreException(
          'INVALID_RECORD_POLICY',
          'The record policy exceeds the supported size.',
        );
      }
      await transaction.insert(localRecordPoliciesTableName, {
        'workspace_id': session.workspaceId,
        'role_id': roleId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'operation': operation,
        'policy_json': encoded,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  /// Owner-managed removal. A missing policy is not an implicit grant.
  Future<void> removePolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    _validateKeys(
      roleId: roleId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      operation: operation,
      effect: 'ALLOW',
    );
    await _transactions.runRetryingWrite((transaction) async {
      await _requireCurrentOwner(transaction);
      final session = _identity.authenticatedLocalSession;
      if (session == null) throw _denied();
      await transaction.delete(
        localRecordPoliciesTableName,
        where: '''workspace_id = ? AND role_id = ? AND module_id = ?
          AND doctype_name = ? AND operation = ?''',
        whereArgs: [
          session.workspaceId,
          roleId,
          moduleId,
          docTypeName,
          operation,
        ],
      );
    });
  }

  /// Evaluates all assigned-role policies against the live session in the
  /// caller-provided database executor or active write transaction.
  Future<void> requireRowAccess(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
  }) => requireRowAccessWithUnknownFields(
    executor,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
    values: values,
    unknownFields: const {},
  );

  /// Evaluates a prospective row when a malformed condition source prevents
  /// some defaulted or calculated values from being safely computed. Unknown
  /// fields use three-valued policy evaluation; only a definite true decision
  /// can authorize the operation.
  Future<void> requireRowAccessWithUnknownFields(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
    required Set<String> unknownFields,
  }) async {
    if (!await rowAccessAllowsShareWithUnknownFields(
      executor,
      moduleId: moduleId,
      docTypeName: docTypeName,
      operation: operation,
      values: values,
      unknownFields: unknownFields,
    )) {
      throw _denied();
    }
  }

  /// Returns false only when valid assigned-role policies contain no matching
  /// ALLOW. Explicit DENY, malformed policies and incomplete identity context
  /// still throw a generic denial so a grant cannot override them.
  Future<bool> rowAccessAllowsShareWithUnknownFields(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
    required Set<String> unknownFields,
  }) async {
    if (!operations.contains(operation)) throw _denied();
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw _denied();
    final workspaceRows = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    if (workspaceRows.isEmpty) throw _denied();
    if (workspaceRows.single['owner_user_id'] == session.userId) return true;

    final assignments = await executor.query(
      localRoleAssignmentsTableName,
      columns: const ['role_id'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
    );
    if (assignments.isEmpty) return false;
    final roleIds = assignments
        .map((row) => row['role_id'])
        .whereType<String>()
        .toSet();
    if (roleIds.isEmpty) return false;
    final policies = await executor.query(
      localRecordPoliciesTableName,
      columns: const ['role_id', 'policy_json'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND operation = ?''',
      whereArgs: [session.workspaceId, moduleId, docTypeName, operation],
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(executor, moduleId, docTypeName),
    );
    final fields = {for (final field in definition.fields) field.name: field};
    if (unknownFields.any(
      (name) =>
          fields[name] == null ||
          fields[name]!.childDocType != null ||
          fields[name]!.type == 'table',
    )) {
      throw _denied();
    }
    var allowed = false;
    for (final row in policies) {
      final roleId = row['role_id'];
      if (roleId is! String || !roleIds.contains(roleId)) continue;
      try {
        final policy = _decodePolicy(row['policy_json'], definition);
        final decision = unknownFields.isEmpty
            ? (_evaluate(
                    policy.predicate,
                    values,
                    session.userId,
                    roleIds,
                    definition,
                  )
                  ? _RowPolicyTruth.trueValue
                  : _RowPolicyTruth.falseValue)
            : _evaluateWithUnknownFields(
                policy.predicate,
                values,
                unknownFields,
                session.userId,
                roleIds,
                definition,
              );
        if (policy.effect == 'DENY') {
          if (decision != _RowPolicyTruth.falseValue) throw _denied();
        } else if (policy.effect == 'ALLOW') {
          if (decision == _RowPolicyTruth.trueValue) allowed = true;
        } else {
          throw _denied();
        }
      } on ExtensionStoreException {
        // Runtime policy corruption and unsupported versions are a generic
        // denial so a direct identifier cannot distinguish hidden rows.
        throw _denied();
      }
    }
    return allowed;
  }

  /// Resolves a complete row policy for a separate active workspace member.
  /// The subject is supplied by a trusted store adapter and checked against
  /// current identity tables; no authenticated-session switch occurs.
  Future<bool> allowsUserRowWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
  }) async {
    if (!operations.contains(operation) ||
        userId.trim().isEmpty ||
        userId.length > 256) {
      return false;
    }
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final user = await executor.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId],
      limit: 1,
    );
    if (workspace.isEmpty || user.isEmpty || user.single['state'] != 'ACTIVE') {
      return false;
    }
    if (workspace.single['owner_user_id'] == userId) return true;
    final assignmentRows = await executor.rawQuery(
      '''
      SELECT a.role_id FROM $localRoleAssignmentsTableName a
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND r.role_kind IN ('MEMBER', 'CUSTOM')
      ORDER BY a.role_id ASC LIMIT 65
    ''',
      [workspaceId, userId],
    );
    if (assignmentRows.isEmpty || assignmentRows.length > 64) return false;
    final roleIds = assignmentRows
        .map((row) => row['role_id'])
        .whereType<String>()
        .toSet();
    if (roleIds.length != assignmentRows.length) return false;
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(executor, moduleId, docTypeName),
    );
    final policies = await executor.query(
      localRecordPoliciesTableName,
      columns: const ['role_id', 'policy_json'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND operation = ?''',
      whereArgs: [workspaceId, moduleId, docTypeName, operation],
      orderBy: 'role_id ASC',
      limit: 257,
    );
    if (policies.length > 256) return false;
    var allowed = false;
    for (final row in policies) {
      if (row['role_id'] is! String || !roleIds.contains(row['role_id'])) {
        continue;
      }
      try {
        final policy = _decodePolicy(row['policy_json'], definition);
        final decision =
            _evaluate(policy.predicate, values, userId, roleIds, definition)
            ? _RowPolicyTruth.trueValue
            : _RowPolicyTruth.falseValue;
        if (policy.effect == 'DENY') {
          if (decision != _RowPolicyTruth.falseValue) throw _denied();
        } else if (policy.effect == 'ALLOW') {
          if (decision == _RowPolicyTruth.trueValue) allowed = true;
        } else {
          throw _denied();
        }
      } on ExtensionStoreException {
        throw _denied();
      }
    }
    return allowed;
  }

  static void _validateKeys({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String effect,
  }) {
    if (roleId.isEmpty ||
        moduleId.isEmpty ||
        docTypeName.isEmpty ||
        !operations.contains(operation) ||
        !effects.contains(effect)) {
      throw const ExtensionStoreException(
        'INVALID_RECORD_POLICY',
        'The record policy key or operation is unsupported.',
      );
    }
  }

  static Future<void> _requireRoleInWorkspace(
    DatabaseExecutor executor,
    String workspaceId,
    String roleId,
  ) async {
    final rows = await executor.query(
      localRolesTableName,
      columns: const ['role_id', 'role_kind'],
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, roleId],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['role_kind'] == 'OWNER') {
      throw const ExtensionStoreException(
        'INVALID_RECORD_POLICY_ROLE',
        'Record policies require a non-owner role in the current workspace.',
      );
    }
  }

  Future<void> _requireCurrentOwner(DatabaseExecutor executor) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw _denied();
    final rows = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    final users = await executor.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (rows.isEmpty ||
        rows.single['owner_user_id'] != session.userId ||
        users.isEmpty ||
        users.single['state'] != 'ACTIVE') {
      throw _denied();
    }
  }

  static Map<String, dynamic> _validatePredicate(
    Map<String, dynamic> predicate,
    DocTypeDefinition definition,
  ) {
    var nodes = 0;
    final fields = {for (final field in definition.fields) field.name: field};
    Map<String, dynamic> visit(Map<String, dynamic> node, int booleanDepth) {
      nodes++;
      if (nodes > maxAstNodes) {
        throw _invalidPolicy();
      }
      final op = node['op'];
      if (op == 'true' && node.keys.length == 1) return {'op': 'true'};
      if ((op == 'and' || op == 'or') && node.keys.length == 2) {
        final childDepth = booleanDepth + 1;
        if (childDepth > maxBooleanDepth) throw _invalidPolicy();
        final rawChildren = node['children'];
        if (rawChildren is! List ||
            rawChildren.isEmpty ||
            rawChildren.length > maxAstNodes) {
          throw _invalidPolicy();
        }
        return {
          'op': op,
          'children': rawChildren
              .map((child) {
                if (child is! Map) throw _invalidPolicy();
                return visit(Map<String, dynamic>.from(child), childDepth);
              })
              .toList(growable: false),
        };
      }
      if (node.keys.length < 2 || node['field'] is! String) {
        throw _invalidPolicy();
      }
      final fieldName = node['field']! as String;
      final field = fields[fieldName];
      if (field == null ||
          field.childDocType != null ||
          !{
            'text',
            'enum',
            'reference',
            'date',
            'datetime',
            'integer',
            'decimal',
            'boolean',
          }.contains(field.type)) {
        throw _invalidPolicy();
      }
      if ((op == 'isNull' || op == 'notNull') && node.keys.length == 2) {
        return {'op': op, 'field': fieldName};
      }
      if (!{'eq', 'ne', 'in'}.contains(op) ||
          node.keys.length != 3 ||
          !node.containsKey('value')) {
        throw _invalidPolicy();
      }
      final value = node['value'];
      if (value is Map && value.length == 1 && value['context'] is String) {
        final context = value['context'];
        if (op == 'in' &&
            (context == 'session.roleIds' || context == 'session.userId') &&
            field.type == 'text') {
          return {
            'op': op,
            'field': fieldName,
            'value': {'context': context},
          };
        }
        if (op != 'in' && context == 'session.userId' && field.type == 'text') {
          return {
            'op': op,
            'field': fieldName,
            'value': {'context': context},
          };
        }
        throw _invalidPolicy();
      }
      if (op == 'in') {
        if (value is! List ||
            value.isEmpty ||
            value.length > maxInValues ||
            value.any(
              (item) => item == null || !_literalMatches(field, item),
            )) {
          throw _invalidPolicy();
        }
        return {'op': op, 'field': fieldName, 'value': List<Object?>.of(value)};
      }
      if (value == null || !_literalMatches(field, value)) {
        throw _invalidPolicy();
      }
      return {'op': op, 'field': fieldName, 'value': value};
    }

    try {
      final result = visit(predicate, 0);
      if (utf8.encode(canonicalJson(result)).length >
          maxSerializedPolicyBytes) {
        throw _invalidPolicy();
      }
      return result;
    } on ExtensionStoreException {
      rethrow;
    } on Object {
      throw _invalidPolicy();
    }
  }

  static bool _literalMatches(dynamic field, Object? value) {
    if (value == null) return false;
    final typed = switch (field.type as String) {
      'text' || 'reference' =>
        value is String &&
            utf8.encode(value).length <= maxStringLiteralUtf8Bytes,
      'enum' =>
        value is String &&
            field.enumValues.contains(value) &&
            utf8.encode(value).length <= maxStringLiteralUtf8Bytes,
      'date' =>
        value is String &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
            DateTime.tryParse(value) != null &&
            utf8.encode(value).length <= maxStringLiteralUtf8Bytes,
      'datetime' =>
        value is String &&
            DateTime.tryParse(value) != null &&
            utf8.encode(value).length <= maxStringLiteralUtf8Bytes,
      'integer' => value is int,
      'decimal' => value is num && value.isFinite,
      'boolean' => value is bool,
      _ => false,
    };
    return typed && field.validate(value) == null;
  }

  static bool _storedValueMatches(dynamic field, Object? value) {
    if (value == null) return true;
    final typed = switch (field.type as String) {
      'text' || 'reference' || 'date' || 'datetime' => value is String,
      'enum' => value is String && field.enumValues.contains(value),
      'integer' => value is int,
      'decimal' => value is num && value.isFinite,
      'boolean' => value is bool,
      _ => false,
    };
    return typed && field.validate(value) == null;
  }

  static _DecodedPolicy _decodePolicy(
    Object? raw,
    DocTypeDefinition definition,
  ) {
    try {
      if (raw is! String ||
          utf8.encode(raw).length > maxSerializedPolicyBytes) {
        throw _invalidPolicy();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw _invalidPolicy();
      final map = Map<String, dynamic>.from(decoded);
      if (map.length != 3 ||
          map['version'] != 1 ||
          !effects.contains(map['effect']) ||
          map['predicate'] is! Map) {
        throw _invalidPolicy();
      }
      final predicate = _validatePredicate(
        Map<String, dynamic>.from(map['predicate'] as Map),
        definition,
      );
      return _DecodedPolicy(map['effect'] as String, predicate);
    } on ExtensionStoreException {
      rethrow;
    } on Object {
      throw _invalidPolicy();
    }
  }

  static bool _evaluate(
    Map<String, dynamic> node,
    Map<String, dynamic> values,
    String userId,
    Set<String> roleIds,
    DocTypeDefinition definition,
  ) {
    final op = node['op'];
    if (op == 'true') return true;
    if (op == 'and') {
      return (node['children'] as List).every(
        (child) => _evaluate(
          Map<String, dynamic>.from(child as Map),
          values,
          userId,
          roleIds,
          definition,
        ),
      );
    }
    if (op == 'or') {
      return (node['children'] as List).any(
        (child) => _evaluate(
          Map<String, dynamic>.from(child as Map),
          values,
          userId,
          roleIds,
          definition,
        ),
      );
    }
    final field = node['field'] as String;
    if (!values.containsKey(field)) throw _invalidPolicy();
    final fieldDefinition = definition.fields.firstWhere(
      (candidate) => candidate.name == field,
      orElse: () => throw _invalidPolicy(),
    );
    final actual = values[field];
    if (!_storedValueMatches(fieldDefinition, actual)) {
      throw _invalidPolicy();
    }
    if (op == 'isNull') return actual == null;
    if (op == 'notNull') return actual != null;
    Object? expected = node['value'];
    if (expected is Map) {
      expected = switch (expected['context']) {
        'session.userId' when op == 'in' => <String>{userId},
        'session.userId' => userId,
        'session.roleIds' => roleIds,
        _ => throw _invalidPolicy(),
      };
    }
    if (op == 'in') {
      final candidates = expected is Set ? expected : expected as List;
      return candidates.contains(actual);
    }
    if (op == 'eq') return actual == expected;
    if (op == 'ne') return actual != expected;
    throw _invalidPolicy();
  }

  static _RowPolicyTruth _evaluateWithUnknownFields(
    Map<String, dynamic> node,
    Map<String, dynamic> values,
    Set<String> unknownFields,
    String userId,
    Set<String> roleIds,
    DocTypeDefinition definition,
  ) {
    final op = node['op'];
    if (op == 'true') return _RowPolicyTruth.trueValue;
    if (op == 'and' || op == 'or') {
      var sawUnknown = false;
      for (final child in node['children'] as List) {
        final childResult = _evaluateWithUnknownFields(
          Map<String, dynamic>.from(child as Map),
          values,
          unknownFields,
          userId,
          roleIds,
          definition,
        );
        if (op == 'and' && childResult == _RowPolicyTruth.falseValue) {
          return _RowPolicyTruth.falseValue;
        }
        if (op == 'or' && childResult == _RowPolicyTruth.trueValue) {
          return _RowPolicyTruth.trueValue;
        }
        if (childResult == _RowPolicyTruth.unknown) sawUnknown = true;
      }
      if (sawUnknown) return _RowPolicyTruth.unknown;
      return op == 'and'
          ? _RowPolicyTruth.trueValue
          : _RowPolicyTruth.falseValue;
    }

    final field = node['field'] as String;
    if (unknownFields.contains(field)) return _RowPolicyTruth.unknown;
    if (!values.containsKey(field)) throw _invalidPolicy();
    final fieldDefinition = definition.fields.firstWhere(
      (candidate) => candidate.name == field,
      orElse: () => throw _invalidPolicy(),
    );
    final actual = values[field];
    if (!_storedValueMatches(fieldDefinition, actual)) {
      throw _invalidPolicy();
    }
    if (op == 'isNull') {
      return actual == null
          ? _RowPolicyTruth.trueValue
          : _RowPolicyTruth.falseValue;
    }
    if (op == 'notNull') {
      return actual != null
          ? _RowPolicyTruth.trueValue
          : _RowPolicyTruth.falseValue;
    }
    Object? expected = node['value'];
    if (expected is Map) {
      expected = switch (expected['context']) {
        'session.userId' when op == 'in' => <String>{userId},
        'session.userId' => userId,
        'session.roleIds' => roleIds,
        _ => throw _invalidPolicy(),
      };
    }
    final matches = switch (op) {
      'in' => (expected is Set ? expected : expected as List).contains(actual),
      'eq' => actual == expected,
      'ne' => actual != expected,
      _ => throw _invalidPolicy(),
    };
    return matches ? _RowPolicyTruth.trueValue : _RowPolicyTruth.falseValue;
  }

  static ExtensionStoreException _denied() => const ExtensionStoreException(
    'LOCAL_RECORD_PERMISSION_DENIED',
    'The record is not available.',
  );

  static ExtensionStoreException _invalidPolicy() =>
      const ExtensionStoreException(
        'INVALID_RECORD_POLICY',
        'The local record policy is invalid or unsupported.',
      );
}

final class _DecodedPolicy {
  const _DecodedPolicy(this.effect, this.predicate);
  final String effect;
  final Map<String, dynamic> predicate;
}

enum _RowPolicyTruth { trueValue, falseValue, unknown }
