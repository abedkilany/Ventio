import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

import '../records/local_record_models.dart';

sealed class LocalTaskTarget {
  const LocalTaskTarget();

  String get moduleId;
  String get docTypeName;
  String get recordId;
  RecordScope get scope;
  Map<String, Object?> toJson();
  void validate();

  factory LocalTaskTarget.fromJson(Object? value) {
    if (value is! Map) {
      throw const FormatException('A local task target is invalid.');
    }
    final json = Map<String, Object?>.from(value);
    final kind = json['kind'];
    if (kind == 'record') {
      _rejectUnknown(json, const {
        'kind',
        'moduleId',
        'docTypeName',
        'recordId',
        'organizationId',
        'companyId',
        'branchId',
      });
      final target = LocalTaskRecordTarget(
        moduleId: _requiredString(json, 'moduleId'),
        docTypeName: _requiredString(json, 'docTypeName'),
        recordId: _requiredString(json, 'recordId'),
        organizationId: _requiredString(json, 'organizationId'),
        companyId: _requiredString(json, 'companyId'),
        branchId: _requiredString(json, 'branchId'),
      );
      target.validate();
      return target;
    }
    if (kind == 'workflow') {
      _rejectUnknown(json, const {'kind', 'reference'});
      final target = LocalTaskWorkflowTarget(
        WorkflowInstanceReference.fromJson(json['reference']),
      );
      target.validate();
      return target;
    }
    throw const FormatException('A local task target kind is unsupported.');
  }
}

final class LocalTaskRecordTarget extends LocalTaskTarget {
  const LocalTaskRecordTarget({
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.organizationId,
    required this.companyId,
    required this.branchId,
  });

  @override
  final String moduleId;
  @override
  final String docTypeName;
  @override
  final String recordId;
  final String organizationId;
  final String companyId;
  final String branchId;

  @override
  RecordScope get scope => RecordScope(
    organizationId: organizationId,
    companyId: companyId,
    branchId: branchId,
  );

  @override
  void validate() {
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(moduleId) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        recordId.trim().isEmpty ||
        recordId.length > 200 ||
        organizationId.trim().isEmpty ||
        organizationId.length > 200 ||
        companyId.trim().isEmpty ||
        companyId.length > 200 ||
        branchId.trim().isEmpty ||
        branchId.length > 200) {
      throw const FormatException('A local task record target is invalid.');
    }
    scope.validate();
    if (utf8.encode(canonicalJson(toJson())).length > 16 * 1024) {
      throw const FormatException(
        'A local task target exceeds its size limit.',
      );
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'record',
    'moduleId': moduleId,
    'docTypeName': docTypeName,
    'recordId': recordId,
    'organizationId': organizationId,
    'companyId': companyId,
    'branchId': branchId,
  };
}

final class LocalTaskWorkflowTarget extends LocalTaskTarget {
  const LocalTaskWorkflowTarget(this.reference);

  final WorkflowInstanceReference reference;

  @override
  String get moduleId => reference.moduleId;
  @override
  String get docTypeName => reference.docTypeName;
  @override
  String get recordId => reference.recordId;
  @override
  RecordScope get scope => RecordScope(
    organizationId: reference.organizationId,
    companyId: reference.companyId,
    branchId: reference.branchId,
  );

  @override
  void validate() {
    reference.validate();
    if (utf8.encode(canonicalJson(reference.toJson())).length > 16 * 1024) {
      throw const FormatException(
        'A local task target exceeds its size limit.',
      );
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'workflow',
    'reference': reference.toJson(),
  };
}

enum LocalTaskStatus { open, inProgress, completed, cancelled }

enum LocalTaskHistoryAction {
  created,
  assigned,
  reassigned,
  completed,
  cancelled,
}

class LocalTask {
  const LocalTask({
    required this.taskId,
    required this.workspaceId,
    required this.ownerUserId,
    required this.assigneeUserId,
    required this.title,
    required this.dueAtUtc,
    required this.status,
    required this.revision,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    required this.target,
    required this.targetUnavailable,
  });

  final String taskId;
  final String workspaceId;
  final String ownerUserId;
  final String assigneeUserId;
  final String title;
  final DateTime? dueAtUtc;
  final LocalTaskStatus status;
  final int revision;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  /// Null when the current user can see the assignment but no longer has
  /// permission to resolve the linked record or workflow.
  final LocalTaskTarget? target;
  final bool targetUnavailable;
}

class LocalTaskHistoryEvent {
  const LocalTaskHistoryEvent({
    required this.eventId,
    required this.taskId,
    required this.workspaceId,
    required this.actorUserId,
    required this.action,
    required this.previousAssigneeUserId,
    required this.assigneeUserId,
    required this.previousStatus,
    required this.status,
    required this.previousDueAtUtc,
    required this.dueAtUtc,
    required this.occurredAtUtc,
    required this.revision,
  });

  final String eventId;
  final String taskId;
  final String workspaceId;
  final String actorUserId;
  final LocalTaskHistoryAction action;
  final String? previousAssigneeUserId;
  final String assigneeUserId;
  final LocalTaskStatus? previousStatus;
  final LocalTaskStatus status;
  final DateTime? previousDueAtUtc;
  final DateTime? dueAtUtc;
  final DateTime occurredAtUtc;
  final int revision;
}

String localTaskTargetJson(LocalTaskTarget target) =>
    canonicalJson(target.toJson());

LocalTaskStatus localTaskStatusFromStorage(Object? value) => switch (value) {
  'OPEN' => LocalTaskStatus.open,
  'IN_PROGRESS' => LocalTaskStatus.inProgress,
  'COMPLETED' => LocalTaskStatus.completed,
  'CANCELLED' => LocalTaskStatus.cancelled,
  _ => throw const FormatException('A stored local task status is invalid.'),
};

String localTaskStatusToStorage(LocalTaskStatus value) => switch (value) {
  LocalTaskStatus.open => 'OPEN',
  LocalTaskStatus.inProgress => 'IN_PROGRESS',
  LocalTaskStatus.completed => 'COMPLETED',
  LocalTaskStatus.cancelled => 'CANCELLED',
};

String localTaskHistoryActionToStorage(LocalTaskHistoryAction value) =>
    switch (value) {
      LocalTaskHistoryAction.created => 'CREATED',
      LocalTaskHistoryAction.assigned => 'ASSIGNED',
      LocalTaskHistoryAction.reassigned => 'REASSIGNED',
      LocalTaskHistoryAction.completed => 'COMPLETED',
      LocalTaskHistoryAction.cancelled => 'CANCELLED',
    };

void _rejectUnknown(Map<String, Object?> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const FormatException('A local task target contains unknown fields.');
  }
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('A local task target field is invalid: $key.');
  }
  return value;
}

LocalTaskTarget decodeLocalTaskTarget(String encoded) =>
    LocalTaskTarget.fromJson(jsonDecode(encoded));
