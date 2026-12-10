import 'package:sqflite_common/sqlite_api.dart';

const localConditionActionGraphsTableName = 'local_condition_action_graphs';
const localConditionActionReceiptsTableName = 'local_condition_action_receipts';

/// S072's active-graph and manual execution receipt persistence.
///
/// Callers own the transaction. Receipts are intentionally not pruned here:
/// until a retention policy is frozen, deleting one could permit a committed
/// manual execution ID to apply again.
class LocalConditionActionRepository {
  const LocalConditionActionRepository();

  static Future<void> createTables(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localConditionActionGraphsTableName (
        workspace_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        graph_id TEXT NOT NULL,
        graph_version INTEGER NOT NULL CHECK (graph_version > 0),
        graph_json TEXT NOT NULL,
        bundle_fingerprint TEXT NOT NULL CHECK (length(bundle_fingerprint) = 64),
        schema_fingerprint TEXT NOT NULL CHECK (length(schema_fingerprint) = 64),
        activated_by_user_id TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, module_id, doctype_name, graph_id)
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localConditionActionReceiptsTableName (
        receipt_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        graph_id TEXT NOT NULL,
        graph_version INTEGER NOT NULL CHECK (graph_version > 0),
        execution_id TEXT NOT NULL,
        request_hash TEXT NOT NULL CHECK (length(request_hash) = 64),
        result_json TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        UNIQUE (
          workspace_id, user_id, module_id, doctype_name,
          graph_id, graph_version, execution_id
        )
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_condition_action_receipts_created
      ON $localConditionActionReceiptsTableName(created_at_utc)
    ''');
  }

  Future<Map<String, Object?>?> loadActiveGraph(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required String graphId,
  }) async {
    final rows = await executor.query(
      localConditionActionGraphsTableName,
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND graph_id = ?''',
      whereArgs: [workspaceId, moduleId, docTypeName, graphId],
      limit: 1,
    );
    return rows.isEmpty ? null : Map<String, Object?>.of(rows.single);
  }

  Future<Map<String, Object?>?> findReceipt(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String moduleId,
    required String docTypeName,
    required String graphId,
    required int graphVersion,
    required String executionId,
  }) async {
    final rows = await executor.query(
      localConditionActionReceiptsTableName,
      where: '''workspace_id = ? AND user_id = ? AND module_id = ?
        AND doctype_name = ? AND graph_id = ? AND graph_version = ?
        AND execution_id = ?''',
      whereArgs: [
        workspaceId,
        userId,
        moduleId,
        docTypeName,
        graphId,
        graphVersion,
        executionId,
      ],
      limit: 1,
    );
    return rows.isEmpty ? null : Map<String, Object?>.of(rows.single);
  }

  Future<void> activateGraph(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required String graphId,
    required int graphVersion,
    required String graphJson,
    required String bundleFingerprint,
    required String schemaFingerprint,
    required String activatedByUserId,
    required String updatedAtUtc,
  }) async {
    final prior = await loadActiveGraph(
      executor,
      workspaceId: workspaceId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      graphId: graphId,
    );
    if (prior != null && (prior['graph_version']! as int) >= graphVersion) {
      throw StateError('The graph version must increase on reactivation.');
    }
    await executor.insert(
      localConditionActionGraphsTableName,
      {
        'workspace_id': workspaceId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'graph_id': graphId,
        'graph_version': graphVersion,
        'graph_json': graphJson,
        'bundle_fingerprint': bundleFingerprint,
        'schema_fingerprint': schemaFingerprint,
        'activated_by_user_id': activatedByUserId,
        'updated_at_utc': updatedAtUtc,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertReceipt(
    DatabaseExecutor executor, {
    required String receiptId,
    required String workspaceId,
    required String userId,
    required String moduleId,
    required String docTypeName,
    required String graphId,
    required int graphVersion,
    required String executionId,
    required String requestHash,
    required String resultJson,
    required String createdAtUtc,
  }) async {
    await executor.insert(
      localConditionActionReceiptsTableName,
      {
        'receipt_id': receiptId,
        'workspace_id': workspaceId,
        'user_id': userId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'graph_id': graphId,
        'graph_version': graphVersion,
        'execution_id': executionId,
        'request_hash': requestHash,
        'result_json': resultJson,
        'created_at_utc': createdAtUtc,
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }
}
