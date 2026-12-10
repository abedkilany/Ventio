import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import '../records/local_record_permissions_repository.dart';
import 'local_task_models.dart';
import 'local_task_repository.dart';

/// Resolves current read access for local task targets without returning the
/// linked record's values. All reads and policy evaluation use the executor
/// supplied by the task repository.
class LocalTaskTargetAccessAdapter implements LocalTaskTargetAccessPort {
  const LocalTaskTargetAccessAdapter({
    required this.identity,
    required this.schema,
    required this.rowPermissions,
  });

  final LocalOperationAuthorizationPort identity;
  final LocalSchemaReadPort schema;
  final LocalRecordPermissionsRepository rowPermissions;

  @override
  Future<bool> mayReadTargetWithin(
    DatabaseExecutor executor, {
    required String userId,
    required LocalTaskTarget target,
  }) async {
    if (target is! LocalTaskRecordTarget &&
        target is! LocalTaskWorkflowTarget) {
      return false;
    }
    final entrySession = identity.authenticatedLocalSession;
    if (entrySession == null || entrySession.userId != userId) return false;
    bool isEntrySessionCurrent() =>
        identical(identity.authenticatedLocalSession, entrySession) &&
        entrySession.userId == userId;

    try {
      target.validate();
      await identity.requireLocalPermissionWithin(
        executor,
        'platform.records.read',
      );
      if (!isEntrySessionCurrent()) return false;
    } on FormatException {
      return false;
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_PERMISSION_DENIED' ||
          error.code == 'LOCAL_AUTH_REQUIRED') {
        return false;
      }
      rethrow;
    }

    if (target is LocalTaskWorkflowTarget) {
      final reference = target.reference;
      final instances = await executor.query(
        'local_workflow_instances',
        columns: const ['instance_id'],
        where: '''instance_id = ? AND workflow_id = ? AND workflow_version = ?
          AND module_id = ? AND doc_type_name = ? AND record_id = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?''',
        whereArgs: [
          reference.instanceId,
          reference.workflowId,
          reference.workflowVersion,
          reference.moduleId,
          reference.docTypeName,
          reference.recordId,
          reference.organizationId,
          reference.companyId,
          reference.branchId,
        ],
        limit: 1,
      );
      if (instances.isEmpty || !isEntrySessionCurrent()) return false;
    }

    final DocTypeDefinition definition;
    try {
      definition = DocTypeDefinition.fromJson(
        await schema.loadActiveDocType(
          executor,
          target.moduleId,
          target.docTypeName,
        ),
      );
      if (!isEntrySessionCurrent()) return false;
      schema.requireOperation(definition, 'read');
    } on StateError {
      return false;
    } on FormatException {
      return false;
    } on ExtensionStoreException catch (error) {
      if (error.code == 'OPERATION_NOT_DECLARED') return false;
      rethrow;
    }

    final rows = await executor.query(
      localRecordsTableName,
      columns: const ['data_json'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.scope.organizationId,
        target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    if (!isEntrySessionCurrent()) return false;
    if (rows.isEmpty) return false;

    final Map<String, dynamic> values;
    try {
      final decoded = jsonDecode(rows.single['data_json']! as String);
      if (decoded is! Map) return false;
      values = Map<String, dynamic>.from(decoded);
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }

    try {
      await rowPermissions.requireRowAccess(
        executor,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        operation: 'read',
        values: values,
      );
      return isEntrySessionCurrent();
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return false;
      rethrow;
    }
  }
}
