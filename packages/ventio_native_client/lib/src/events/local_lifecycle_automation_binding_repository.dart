import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import 'local_lifecycle_before_commit_handler.dart';
import 'local_lifecycle_event_dispatcher.dart';
import 'local_lifecycle_event_outbox_repository.dart';

const localLifecycleAutomationBindingsTableName =
    'local_lifecycle_automation_bindings';
const maxLocalLifecycleAutomationDefinitionBytes = 16 * 1024;
const maxLocalLifecycleAutomationGraphBytes = 256 * 1024;
const maxLocalLifecycleAutomationTriggersPerEvent = 64;

final _automationDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _automationIdentity = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
final _automationTriggerId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');

/// Stores the one active S072 binding for a workspace, target type, scope and
/// trigger. Every method that reads or writes state receives its caller's
/// transaction. The activation owner must call [activateApprovedWithin] only
/// after validating the installed S072 graph and approval in that transaction.
/// This repository does not create a dispatcher, timer, or event hook.
class LocalLifecycleAutomationBindingRepository
    implements
        LocalLifecycleAutomationResolverPort,
        LocalLifecycleBeforeCommitAutomationPort {
  LocalLifecycleAutomationBindingRepository({required this._transactions});

  final LocalStoreTransactionBoundary _transactions;

  /// Additive schema for future LocalExtensionStore post-open composition.
  /// The store owner decides when to register this table; this implementation
  /// does not edit or open a database by itself.
  static Future<void> createTables(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localLifecycleAutomationBindingsTableName (
        workspace_id TEXT NOT NULL CHECK(length(workspace_id) BETWEEN 1 AND 128),
        module_id TEXT NOT NULL CHECK(length(module_id) BETWEEN 3 AND 128),
        doc_type_name TEXT NOT NULL CHECK(length(doc_type_name) BETWEEN 1 AND 80),
        organization_id TEXT NOT NULL CHECK(length(organization_id) BETWEEN 1 AND 128),
        company_id TEXT NOT NULL CHECK(length(company_id) BETWEEN 1 AND 128),
        branch_id TEXT NOT NULL CHECK(length(branch_id) BETWEEN 1 AND 128),
        trigger_id TEXT NOT NULL CHECK(length(trigger_id) BETWEEN 1 AND 64),
        automation_id TEXT NOT NULL CHECK(length(automation_id) BETWEEN 1 AND 64),
        automation_version INTEGER NOT NULL CHECK(automation_version BETWEEN 1 AND 999999),
        graph_id TEXT NOT NULL CHECK(length(graph_id) BETWEEN 1 AND 64),
        graph_version INTEGER NOT NULL CHECK(graph_version BETWEEN 1 AND 999999),
        event_kind TEXT NOT NULL CHECK(event_kind IN (
          'record.created', 'record.updated', 'record.deleted',
          'record.transitioned'
        )),
        phase TEXT NOT NULL CHECK(phase IN ('beforeCommit', 'afterCommit')),
        enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
        approval_state TEXT NOT NULL CHECK(approval_state = 'APPROVED'),
        definition_json TEXT NOT NULL,
        graph_json TEXT NOT NULL,
        PRIMARY KEY (
          workspace_id, module_id, doc_type_name, organization_id,
          company_id, branch_id, trigger_id
        ),
        UNIQUE(
          workspace_id, module_id, doc_type_name, organization_id,
          company_id, branch_id, automation_id, automation_version
        )
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_lifecycle_automation_dispatch_lookup
      ON $localLifecycleAutomationBindingsTableName(
        workspace_id, trigger_id, event_kind, phase, enabled, approval_state
      )
    ''');
  }

  /// Replaces the currently approved trigger binding for this exact key. The
  /// caller owns the S072 installed-package/schema approval check and invokes
  /// this only in the same activation/update transaction; the explicit
  /// [approvedGraph] argument cannot differ from the bound graph identity.
  Future<void> activateApprovedWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AutomaticActionDefinition definition,
    required AutomaticActionGraphIdentity approvedGraph,
    required ConditionActionGraph graph,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_automationIdentity.hasMatch(workspaceId) ||
        !isValidModuleId(moduleId) ||
        !_automationDocType.hasMatch(docTypeName) ||
        !definition.enabled ||
        (definition.eventKind == LocalLifecycleEventKind.recordDeleted &&
            definition.phase == LocalLifecycleEventPhase.afterCommit) ||
        definition.graph != approvedGraph ||
        definition.graph.id.isEmpty ||
        definition.graph.version < 1) {
      throw _invalidBinding();
    }
    try {
      AutomaticActionValidator().validate(
        definition,
        approvedGraph: approvedGraph,
      );
      ConditionActionGraph.fromJson(graph.toJson());
    } on ContractError {
      throw _invalidBinding();
    }
    final definitionJson = canonicalJson(definition.toJson());
    final graphJson = canonicalJson(graph.toJson());
    if (utf8.encode(definitionJson).length >
            maxLocalLifecycleAutomationDefinitionBytes ||
        utf8.encode(graphJson).length > maxLocalLifecycleAutomationGraphBytes) {
      throw _invalidBinding();
    }
    final values = <String, Object?>{
      'workspace_id': workspaceId,
      'module_id': moduleId,
      'doc_type_name': docTypeName,
      'organization_id': scope.organizationId,
      'company_id': scope.companyId,
      'branch_id': scope.branchId,
      'trigger_id': definition.triggerId,
      'automation_id': definition.id,
      'automation_version': definition.version,
      'graph_id': approvedGraph.id,
      'graph_version': approvedGraph.version,
      'event_kind': definition.eventKind.wireName,
      'phase': definition.phase.wireName,
      'enabled': 1,
      'approval_state': 'APPROVED',
      'definition_json': definitionJson,
      'graph_json': graphJson,
    };
    await transaction.delete(
      localLifecycleAutomationBindingsTableName,
      where:
          'workspace_id = ? AND module_id = ? AND doc_type_name = ? '
          'AND organization_id = ? AND company_id = ? AND branch_id = ? '
          'AND trigger_id = ?',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        definition.triggerId,
      ],
    );
    await transaction.insert(localLifecycleAutomationBindingsTableName, values);
  }

  /// Removes a trigger on disable/revocation in the owning transaction. A
  /// queued event will then resolve to null and be failed closed by dispatcher.
  Future<bool> removeWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String triggerId,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_automationIdentity.hasMatch(workspaceId) ||
        !isValidModuleId(moduleId) ||
        !_automationDocType.hasMatch(docTypeName) ||
        !_automationTriggerId.hasMatch(triggerId)) {
      throw _invalidBinding();
    }
    final changed = await transaction.delete(
      localLifecycleAutomationBindingsTableName,
      where:
          'workspace_id = ? AND module_id = ? AND doc_type_name = ? '
          'AND organization_id = ? AND company_id = ? AND branch_id = ? '
          'AND trigger_id = ?',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        triggerId,
      ],
    );
    return changed == 1;
  }

  /// Clears every previously active scoped binding for one graph before an
  /// activation replaces its automatic-action set. This also makes an empty
  /// activation revoke bindings left by an earlier revision or tenant scope.
  Future<int> removeGraphBindingsWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required String graphId,
  }) async {
    _transactions.ensureOpen();
    if (!_automationIdentity.hasMatch(workspaceId) ||
        !isValidModuleId(moduleId) ||
        !_automationDocType.hasMatch(docTypeName) ||
        !_automationIdentity.hasMatch(graphId)) {
      throw _invalidBinding();
    }
    return transaction.delete(
      localLifecycleAutomationBindingsTableName,
      where:
          'workspace_id = ? AND module_id = ? AND doc_type_name = ? '
          'AND graph_id = ?',
      whereArgs: [workspaceId, moduleId, docTypeName, graphId],
    );
  }

  /// Returns the active after-commit trigger IDs for one mutation target and
  /// event kind. Callers enqueue only this result inside the same mutation
  /// transaction. The list is sorted and immutable; empty means there are no
  /// applicable active bindings. A corrupted row or more than 64 bindings
  /// fails closed instead of silently omitting a trigger.
  Future<List<String>> listAfterCommitTriggerIdsWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required LocalLifecycleEventKind eventKind,
  }) => _listTriggerIdsWithin(
    transaction,
    workspaceId: workspaceId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    eventKind: eventKind,
    phase: LocalLifecycleEventPhase.afterCommit,
  );

  @override
  Future<List<String>> listBeforeCommitTriggerIdsWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request,
  ) => _listTriggerIdsWithin(
    transaction,
    workspaceId: request.workspaceId,
    moduleId: request.event.target.moduleId,
    docTypeName: request.event.target.docTypeName,
    scope: RecordScope(
      organizationId: request.event.target.organizationId,
      companyId: request.event.target.companyId,
      branchId: request.event.target.branchId,
    ),
    eventKind: request.event.kind,
    phase: LocalLifecycleEventPhase.beforeCommit,
  );

  Future<List<String>> _listTriggerIdsWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required LocalLifecycleEventKind eventKind,
    required LocalLifecycleEventPhase phase,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_automationIdentity.hasMatch(workspaceId) ||
        !isValidModuleId(moduleId) ||
        !_automationDocType.hasMatch(docTypeName) ||
        !isLocalLifecycleEventCatalogued(eventKind)) {
      throw _invalidBinding();
    }
    final rows = await transaction.query(
      localLifecycleAutomationBindingsTableName,
      columns: [
        'trigger_id',
        'automation_id',
        'automation_version',
        'graph_id',
        'graph_version',
        'event_kind',
        'phase',
        'enabled',
        'approval_state',
        'definition_json',
        'graph_json',
      ],
      where:
          'workspace_id = ? AND module_id = ? AND doc_type_name = ? '
          'AND organization_id = ? AND company_id = ? AND branch_id = ? '
          'AND event_kind = ? AND phase = ? AND enabled = 1 '
          'AND approval_state = ?',
      whereArgs: [
        workspaceId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        eventKind.wireName,
        phase.wireName,
        'APPROVED',
      ],
      orderBy: 'trigger_id ASC',
      limit: maxLocalLifecycleAutomationTriggersPerEvent + 1,
    );
    if (rows.length > maxLocalLifecycleAutomationTriggersPerEvent) {
      throw _invalidBinding();
    }
    final triggerIds = <String>[];
    for (final row in rows) {
      try {
        final triggerId = row['trigger_id'];
        final definitionText = row['definition_json'];
        final graphText = row['graph_json'];
        if (triggerId is! String ||
            !_automationTriggerId.hasMatch(triggerId) ||
            definitionText is! String ||
            graphText is! String ||
            utf8.encode(definitionText).length >
                maxLocalLifecycleAutomationDefinitionBytes ||
            utf8.encode(graphText).length >
                maxLocalLifecycleAutomationGraphBytes) {
          throw _invalidBinding();
        }
        final definition = AutomaticActionDefinition.fromJson(
          requireMap(jsonDecode(definitionText), 'definition'),
        );
        final graph = ConditionActionGraph.fromJson(
          requireMap(jsonDecode(graphText), 'graph'),
        );
        if (graph.nodes.isEmpty) throw _invalidBinding();
        final approvedGraph = AutomaticActionGraphIdentity(
          id: row['graph_id']! as String,
          version: row['graph_version']! as int,
        );
        if (row['automation_id'] != definition.id ||
            row['automation_version'] != definition.version ||
            row['event_kind'] != definition.eventKind.wireName ||
            row['phase'] != definition.phase.wireName ||
            row['enabled'] != 1 ||
            row['approval_state'] != 'APPROVED' ||
            !definition.enabled ||
            definition.triggerId != triggerId ||
            definition.eventKind != eventKind ||
            (eventKind == LocalLifecycleEventKind.recordDeleted &&
                phase == LocalLifecycleEventPhase.afterCommit) ||
            definition.phase != phase ||
            definition.graph != approvedGraph) {
          throw _invalidBinding();
        }
        AutomaticActionValidator().validate(
          definition,
          approvedGraph: approvedGraph,
        );
        // Parsing the approved graph here rejects malformed or stale wire
        // content before a source mutation creates an outbox row for it.
        graph.toJson();
        triggerIds.add(triggerId);
      } on Object {
        throw _invalidBinding();
      }
    }
    return List.unmodifiable(triggerIds);
  }

  /// Resolves only a current, enabled, approved after-commit binding with an
  /// exact workspace/type/scope/event match. Malformed, stale or ambiguous rows
  /// return null so the dispatcher fails closed without action effects.
  @override
  Future<LocalLifecycleActiveAutomation?> resolveCurrentWithin(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery,
  ) => _resolveCurrentWithin(
    transaction,
    workspaceId: delivery.workspaceId,
    event: delivery.event,
    triggerId: delivery.key.triggerId,
    phase: LocalLifecycleEventPhase.afterCommit,
  );

  @override
  Future<LocalLifecycleActiveAutomation?> resolveBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required String triggerId,
  }) => _resolveCurrentWithin(
    transaction,
    workspaceId: request.workspaceId,
    event: request.event,
    triggerId: triggerId,
    phase: LocalLifecycleEventPhase.beforeCommit,
  );

  Future<LocalLifecycleActiveAutomation?> _resolveCurrentWithin(
    Transaction transaction, {
    required String workspaceId,
    required LocalLifecycleEventEnvelope event,
    required String triggerId,
    required LocalLifecycleEventPhase phase,
  }) async {
    _transactions.ensureOpen();
    if (event.kind == LocalLifecycleEventKind.recordDeleted &&
        phase == LocalLifecycleEventPhase.afterCommit) {
      return null;
    }
    final target = event.target;
    final rows = await transaction.query(
      localLifecycleAutomationBindingsTableName,
      where:
          'workspace_id = ? AND trigger_id = ? AND event_kind = ? '
          'AND phase = ? AND enabled = 1 AND approval_state = ? '
          'AND module_id = ? AND doc_type_name = ? '
          'AND organization_id = ? AND company_id = ? AND branch_id = ?',
      whereArgs: [
        workspaceId,
        triggerId,
        event.kind.wireName,
        phase.wireName,
        'APPROVED',
        target.moduleId,
        target.docTypeName,
        target.organizationId,
        target.companyId,
        target.branchId,
      ],
      limit: 2,
    );
    if (rows.length != 1) return null;
    try {
      final row = rows.single;
      final definitionText = row['definition_json'];
      final graphText = row['graph_json'];
      if (definitionText is! String ||
          graphText is! String ||
          utf8.encode(definitionText).length >
              maxLocalLifecycleAutomationDefinitionBytes ||
          utf8.encode(graphText).length >
              maxLocalLifecycleAutomationGraphBytes) {
        return null;
      }
      final definitionMap = requireMap(
        jsonDecode(definitionText),
        'definition',
      );
      final graphMap = requireMap(jsonDecode(graphText), 'graph');
      final definition = AutomaticActionDefinition.fromJson(definitionMap);
      final graph = ConditionActionGraph.fromJson(graphMap);
      final approvedGraph = AutomaticActionGraphIdentity(
        id: row['graph_id']! as String,
        version: row['graph_version']! as int,
      );
      final scope = RecordScope(
        organizationId: row['organization_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
      )..validate();
      if (row['workspace_id'] != workspaceId ||
          row['module_id'] != target.moduleId ||
          row['doc_type_name'] != target.docTypeName ||
          row['trigger_id'] != triggerId ||
          row['automation_id'] != definition.id ||
          row['automation_version'] != definition.version ||
          row['event_kind'] != definition.eventKind.wireName ||
          row['phase'] != definition.phase.wireName ||
          row['enabled'] != 1 ||
          row['approval_state'] != 'APPROVED' ||
          !definition.enabled ||
          definition.triggerId != triggerId ||
          definition.eventKind != event.kind ||
          definition.phase != phase ||
          definition.graph != approvedGraph) {
        return null;
      }
      AutomaticActionValidator().validate(
        definition,
        approvedGraph: approvedGraph,
      );
      return LocalLifecycleActiveAutomation(
        definition: definition,
        approvedGraph: approvedGraph,
        graph: graph,
        scope: scope,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
      );
    } on Object {
      return null;
    }
  }
}

ContractError _invalidBinding() => const ContractError(
  'INVALID_LOCAL_LIFECYCLE_AUTOMATION',
  'The approved local automation binding is unavailable.',
);
