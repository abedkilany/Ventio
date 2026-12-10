import 'contracts.dart';

const int maxLocalLifecycleEventChainDepth = 8;

final _localEventIdentifier = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _localEventOpaqueId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
final _localEventDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');

/// Finite local record event catalog for S073. Scheduled and wall-clock
/// events are intentionally not represented by this type.
enum LocalLifecycleEventKind {
  recordCreated,
  recordUpdated,
  recordDeleted,
  recordTransitioned;

  String get wireName => switch (this) {
        LocalLifecycleEventKind.recordCreated => 'record.created',
        LocalLifecycleEventKind.recordUpdated => 'record.updated',
        LocalLifecycleEventKind.recordDeleted => 'record.deleted',
        LocalLifecycleEventKind.recordTransitioned => 'record.transitioned',
      };

  static LocalLifecycleEventKind? parse(Object? value) => switch (value) {
        'record.created' => LocalLifecycleEventKind.recordCreated,
        'record.updated' => LocalLifecycleEventKind.recordUpdated,
        'record.deleted' => LocalLifecycleEventKind.recordDeleted,
        'record.transitioned' => LocalLifecycleEventKind.recordTransitioned,
        _ => null,
      };
}

/// A trigger phase has a fixed effect boundary; callers cannot choose an
/// arbitrary executor or delivery mode in event metadata.
enum LocalLifecycleEventPhase {
  beforeCommit,
  afterCommit;

  String get wireName => switch (this) {
        LocalLifecycleEventPhase.beforeCommit => 'beforeCommit',
        LocalLifecycleEventPhase.afterCommit => 'afterCommit',
      };

  LocalLifecycleEventEffectBoundary get effectBoundary => switch (this) {
        LocalLifecycleEventPhase.beforeCommit =>
          LocalLifecycleEventEffectBoundary.inMutationTransaction,
        LocalLifecycleEventPhase.afterCommit =>
          LocalLifecycleEventEffectBoundary.durablePostCommit,
      };

  static LocalLifecycleEventPhase? parse(Object? value) => switch (value) {
        'beforeCommit' => LocalLifecycleEventPhase.beforeCommit,
        'afterCommit' => LocalLifecycleEventPhase.afterCommit,
        _ => null,
      };
}

enum LocalLifecycleEventEffectBoundary {
  inMutationTransaction,
  durablePostCommit,
}

class LocalLifecycleEventCatalogEntry {
  const LocalLifecycleEventCatalogEntry(this.kind);

  final LocalLifecycleEventKind kind;

  /// Every catalogued local event may be observed at both declared phases.
  List<LocalLifecycleEventPhase> get phases => LocalLifecycleEventPhase.values;

  bool supports(LocalLifecycleEventPhase phase) => phases.contains(phase);
}

/// Closed catalog: one logical mutation maps to one event kind. In particular,
/// a lifecycle transition is represented as `record.transitioned`, not as an
/// additional `record.updated` event for the same write.
const List<LocalLifecycleEventCatalogEntry> localLifecycleEventCatalog = [
  LocalLifecycleEventCatalogEntry(LocalLifecycleEventKind.recordCreated),
  LocalLifecycleEventCatalogEntry(LocalLifecycleEventKind.recordUpdated),
  LocalLifecycleEventCatalogEntry(LocalLifecycleEventKind.recordDeleted),
  LocalLifecycleEventCatalogEntry(LocalLifecycleEventKind.recordTransitioned),
];

bool isLocalLifecycleEventCatalogued(LocalLifecycleEventKind kind) =>
    localLifecycleEventCatalog.any((entry) => entry.kind == kind);

/// Record identity and tenant scope only. Record values and arbitrary payloads
/// are deliberately absent; handlers must reauthorize before reading data.
class LocalLifecycleEventTarget {
  factory LocalLifecycleEventTarget({
    required String organizationId,
    required String companyId,
    required String branchId,
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) {
    if (!_scopeId(organizationId) ||
        !_scopeId(companyId) ||
        !_scopeId(branchId) ||
        !isValidModuleId(moduleId) ||
        !_localEventDocType.hasMatch(docTypeName) ||
        !_localEventOpaqueId.hasMatch(recordId)) {
      _invalidEvent('A lifecycle event target is invalid.');
    }
    return LocalLifecycleEventTarget._(
      organizationId: organizationId,
      companyId: companyId,
      branchId: branchId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
    );
  }

  const LocalLifecycleEventTarget._({
    required this.organizationId,
    required this.companyId,
    required this.branchId,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
  });

  final String organizationId;
  final String companyId;
  final String branchId;
  final String moduleId;
  final String docTypeName;
  final String recordId;

  factory LocalLifecycleEventTarget.fromJson(Object? value) {
    final json = requireMap(value, 'target');
    _rejectEventKeys(json, const {
      'organizationId',
      'companyId',
      'branchId',
      'moduleId',
      'docType',
      'recordId',
    });
    final result = LocalLifecycleEventTarget(
      organizationId: requireString(json, 'organizationId'),
      companyId: requireString(json, 'companyId'),
      branchId: requireString(json, 'branchId'),
      moduleId: requireString(json, 'moduleId'),
      docTypeName: requireString(json, 'docType'),
      recordId: requireString(json, 'recordId'),
    );
    if (!_scopeId(result.organizationId) ||
        !_scopeId(result.companyId) ||
        !_scopeId(result.branchId) ||
        !isValidModuleId(result.moduleId) ||
        !_localEventDocType.hasMatch(result.docTypeName) ||
        !_localEventOpaqueId.hasMatch(result.recordId)) {
      _invalidEvent('A lifecycle event target is invalid.');
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
        'organizationId': organizationId,
        'companyId': companyId,
        'branchId': branchId,
        'moduleId': moduleId,
        'docType': docTypeName,
        'recordId': recordId,
      };
}

/// Metadata-only envelope for one logical local record mutation.
///
/// Native must allocate or reuse [logicalEventId] and [correlationId] before
/// entering a retryable SQLite write callback, and take [actorUserId] from the
/// authenticated operation rather than from rule or UI supplied data.
class LocalLifecycleEventEnvelope {
  factory LocalLifecycleEventEnvelope({
    required String logicalEventId,
    required String correlationId,
    required LocalLifecycleEventKind kind,
    required String actorUserId,
    required LocalLifecycleEventTarget target,
  }) {
    if (!_localEventOpaqueId.hasMatch(logicalEventId) ||
        !_localEventOpaqueId.hasMatch(correlationId) ||
        !_localEventOpaqueId.hasMatch(actorUserId) ||
        !isLocalLifecycleEventCatalogued(kind)) {
      _invalidEvent('A lifecycle event envelope is invalid.');
    }
    return LocalLifecycleEventEnvelope._(
      logicalEventId: logicalEventId,
      correlationId: correlationId,
      kind: kind,
      actorUserId: actorUserId,
      target: target,
    );
  }

  const LocalLifecycleEventEnvelope._({
    required this.logicalEventId,
    required this.correlationId,
    required this.kind,
    required this.actorUserId,
    required this.target,
  });

  final String logicalEventId;
  final String correlationId;
  final LocalLifecycleEventKind kind;
  final String actorUserId;
  final LocalLifecycleEventTarget target;

  factory LocalLifecycleEventEnvelope.fromJson(Map<String, dynamic> json) {
    _rejectEventKeys(json, const {
      'logicalEventId',
      'correlationId',
      'kind',
      'actorUserId',
      'target',
    });
    final logicalEventId = requireString(json, 'logicalEventId');
    final correlationId = requireString(json, 'correlationId');
    final actorUserId = requireString(json, 'actorUserId');
    final kind = LocalLifecycleEventKind.parse(json['kind']);
    if (!_localEventOpaqueId.hasMatch(logicalEventId) ||
        !_localEventOpaqueId.hasMatch(correlationId) ||
        !_localEventOpaqueId.hasMatch(actorUserId) ||
        kind == null ||
        !isLocalLifecycleEventCatalogued(kind)) {
      _invalidEvent('A lifecycle event envelope is invalid.');
    }
    return LocalLifecycleEventEnvelope(
      logicalEventId: logicalEventId,
      correlationId: correlationId,
      kind: kind,
      actorUserId: actorUserId,
      target: LocalLifecycleEventTarget.fromJson(json['target']),
    );
  }

  Map<String, dynamic> toJson() => {
        'logicalEventId': logicalEventId,
        'correlationId': correlationId,
        'kind': kind.wireName,
        'actorUserId': actorUserId,
        'target': target.toJson(),
      };
}

/// Stable after-commit deduplication key. Delivery is at least once; handlers
/// must use this pair as their idempotency identity.
class LocalLifecycleEventDeliveryKey {
  const LocalLifecycleEventDeliveryKey._({
    required this.logicalEventId,
    required this.triggerId,
  });

  final String logicalEventId;
  final String triggerId;

  factory LocalLifecycleEventDeliveryKey.forTrigger({
    required LocalLifecycleEventEnvelope event,
    required String triggerId,
  }) {
    if (!_localEventIdentifier.hasMatch(triggerId)) {
      _invalidEvent('A lifecycle trigger identifier is invalid.');
    }
    return LocalLifecycleEventDeliveryKey._(
      logicalEventId: event.logicalEventId,
      triggerId: triggerId,
    );
  }

  Map<String, String> toJson() => {
        'logicalEventId': logicalEventId,
        'triggerId': triggerId,
      };

  @override
  bool operator ==(Object other) =>
      other is LocalLifecycleEventDeliveryKey &&
      other.logicalEventId == logicalEventId &&
      other.triggerId == triggerId;

  @override
  int get hashCode => Object.hash(logicalEventId, triggerId);
}

/// Trigger ancestry used to fail closed on recursion and cycles.
class LocalLifecycleEventChain {
  factory LocalLifecycleEventChain(Iterable<String> triggerIds) {
    final boundedIds =
        triggerIds.take(maxLocalLifecycleEventChainDepth + 1).toList();
    if (boundedIds.length > maxLocalLifecycleEventChainDepth ||
        boundedIds.toSet().length != boundedIds.length ||
        boundedIds.any((id) => !_localEventIdentifier.hasMatch(id))) {
      _invalidEventChain(
        'A lifecycle trigger chain is cyclic or over its bound.',
      );
    }
    return LocalLifecycleEventChain._(boundedIds);
  }

  LocalLifecycleEventChain._(List<String> triggerIds)
      : triggerIds = List.unmodifiable(triggerIds);

  final List<String> triggerIds;

  int get depth => triggerIds.length;

  LocalLifecycleEventChain append(String triggerId) {
    if (!_localEventIdentifier.hasMatch(triggerId)) {
      _invalidEvent('A lifecycle trigger identifier is invalid.');
    }
    if (triggerIds.contains(triggerId)) {
      _invalidEventChain('A lifecycle trigger cycle is not allowed.');
    }
    if (depth >= maxLocalLifecycleEventChainDepth) {
      _invalidEventChain('Lifecycle trigger chain depth limit exceeded.');
    }
    return LocalLifecycleEventChain([...triggerIds, triggerId]);
  }

  factory LocalLifecycleEventChain.fromJson(Object? value) {
    if (value is! List || value.length > maxLocalLifecycleEventChainDepth) {
      _invalidEventChain('A lifecycle trigger chain is over its bound.');
    }
    final triggerIds = <String>[];
    for (final item in value) {
      if (item is! String) {
        _invalidEventChain('A lifecycle trigger chain is invalid.');
      }
      triggerIds.add(item);
    }
    return LocalLifecycleEventChain(triggerIds);
  }

  List<String> toJson() => List.unmodifiable(triggerIds);
}

bool _scopeId(String value) => value.isNotEmpty && value.length <= 128;

void _rejectEventKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidEvent('Unknown lifecycle event metadata is not allowed.');
  }
}

Never _invalidEvent(String message) =>
    throw ContractError('INVALID_LOCAL_LIFECYCLE_EVENT', message);

Never _invalidEventChain(String message) =>
    throw ContractError('INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN', message);
