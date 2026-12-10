import 'contracts.dart';
import 'local_lifecycle_events.dart';

const int maxAutomaticActionAttempts = 4;
const int maxAutomaticActionInitialDelaySeconds = 60;
const int maxAutomaticActionDelaySeconds = 300;

final _automationIdentifier = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _failureCode = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

/// A versioned reference to an approved S072 graph revision. This is the
/// authored graph revision, not the graph wire-contract version.
class AutomaticActionGraphIdentity {
  const AutomaticActionGraphIdentity({required this.id, required this.version});

  final String id;
  final int version;

  factory AutomaticActionGraphIdentity.fromJson(Object? value) {
    final json = requireMap(value, 'graph');
    _rejectActionKeys(json, const {'id', 'version'});
    final identity = AutomaticActionGraphIdentity(
      id: requireString(json, 'id'),
      version: requireInt(json, 'version', min: 1),
    );
    if (!_automationIdentifier.hasMatch(identity.id) ||
        identity.version > 999999) {
      _invalidAutomaticAction('Approved graph identity is invalid.');
    }
    return identity;
  }

  Map<String, dynamic> toJson() => {'id': id, 'version': version};

  @override
  bool operator ==(Object other) =>
      other is AutomaticActionGraphIdentity &&
      other.id == id &&
      other.version == version;

  @override
  int get hashCode => Object.hash(id, version);
}

/// Finite retry envelope. `maxAttempts` includes the initial attempt, so at
/// most three retries follow it. Delays double per retry and cap at the
/// declared maximum; no callback or caller-supplied schedule is executed here.
class AutomaticActionRetryPolicy {
  const AutomaticActionRetryPolicy({
    required this.maxAttempts,
    required this.initialDelaySeconds,
    required this.maxDelaySeconds,
  });

  final int maxAttempts;
  final int initialDelaySeconds;
  final int maxDelaySeconds;

  factory AutomaticActionRetryPolicy.fromJson(Object? value) {
    final json = requireMap(value, 'retry');
    _rejectActionKeys(json, const {
      'maxAttempts',
      'initialDelaySeconds',
      'maxDelaySeconds',
    });
    final result = AutomaticActionRetryPolicy(
      maxAttempts: requireInt(json, 'maxAttempts', min: 1),
      initialDelaySeconds: requireInt(json, 'initialDelaySeconds', min: 1),
      maxDelaySeconds: requireInt(json, 'maxDelaySeconds', min: 1),
    );
    _validateRetryPolicy(result);
    return result;
  }

  Duration delayBeforeAttempt(int attemptNumber) {
    _validateRetryPolicy(this);
    if (attemptNumber < 2 || attemptNumber > maxAttempts) {
      _invalidAutomaticAction('Retry attempt number is outside this policy.');
    }
    var seconds = initialDelaySeconds;
    for (var retry = 2;
        retry < attemptNumber && seconds < maxDelaySeconds;
        retry++) {
      seconds = (seconds * 2).clamp(0, maxDelaySeconds).toInt();
    }
    return Duration(seconds: seconds);
  }

  Map<String, dynamic> toJson() => {
        'maxAttempts': maxAttempts,
        'initialDelaySeconds': initialDelaySeconds,
        'maxDelaySeconds': maxDelaySeconds,
      };
}

/// Declarative binding from a local S073 event phase to one approved S072
/// graph revision. The actor comes only from the event envelope; this type has
/// no system/elevated execution identity.
class AutomaticActionDefinition {
  const AutomaticActionDefinition({
    required this.id,
    required this.version,
    required this.triggerId,
    required this.graph,
    required this.eventKind,
    required this.phase,
    required this.executionIdentity,
    required this.enabled,
    required this.retryPolicy,
  });

  final String id;
  final int version;
  final String triggerId;
  final AutomaticActionGraphIdentity graph;
  final LocalLifecycleEventKind eventKind;
  final LocalLifecycleEventPhase phase;
  final AutomaticActionExecutionIdentity executionIdentity;
  final bool enabled;
  final AutomaticActionRetryPolicy retryPolicy;

  factory AutomaticActionDefinition.fromJson(Map<String, dynamic> json) {
    _rejectActionKeys(json, const {
      'id',
      'version',
      'triggerId',
      'graph',
      'event',
      'executionIdentity',
      'enabled',
      'retry',
    });
    final event = requireMap(json['event'], 'event');
    _rejectActionKeys(event, const {'kind', 'phase'});
    final eventKind = LocalLifecycleEventKind.parse(event['kind']);
    final phase = LocalLifecycleEventPhase.parse(event['phase']);
    final definition = AutomaticActionDefinition(
      id: requireString(json, 'id'),
      version: requireInt(json, 'version', min: 1),
      triggerId: requireString(json, 'triggerId'),
      graph: AutomaticActionGraphIdentity.fromJson(json['graph']),
      eventKind:
          eventKind ?? _invalidAutomaticAction('Event kind is not catalogued.'),
      phase: phase ?? _invalidAutomaticAction('Event phase is not catalogued.'),
      executionIdentity: AutomaticActionExecutionIdentity.parse(
        json['executionIdentity'],
      ),
      enabled: requireBool(json, 'enabled'),
      retryPolicy: AutomaticActionRetryPolicy.fromJson(json['retry']),
    );
    if (!_automationIdentifier.hasMatch(definition.id) ||
        !_automationIdentifier.hasMatch(definition.triggerId) ||
        definition.version > 999999 ||
        !isLocalLifecycleEventCatalogued(definition.eventKind) ||
        !localLifecycleEventCatalog.any(
          (entry) =>
              entry.kind == definition.eventKind &&
              entry.supports(definition.phase),
        )) {
      _invalidAutomaticAction(
        'Automation binding identity or event is invalid.',
      );
    }
    return definition;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'triggerId': triggerId,
        'graph': graph.toJson(),
        'event': {'kind': eventKind.wireName, 'phase': phase.wireName},
        'executionIdentity': executionIdentity.wireName,
        'enabled': enabled,
        'retry': retryPolicy.toJson(),
      };
}

enum AutomaticActionExecutionIdentity {
  eventActor('eventActor');

  const AutomaticActionExecutionIdentity(this.wireName);
  final String wireName;

  static AutomaticActionExecutionIdentity parse(Object? value) =>
      switch (value) {
        'eventActor' => AutomaticActionExecutionIdentity.eventActor,
        _ => throw const ContractError(
            'INVALID_AUTOMATIC_ACTION',
            'Execution identity is not supported.',
          ),
      };
}

class ValidatedAutomaticAction {
  const ValidatedAutomaticAction._(this.definition);
  final AutomaticActionDefinition definition;

  bool get dispatchEnabled => definition.enabled;

  AutomaticActionIdempotencyKey? keyFor({
    required LocalLifecycleEventEnvelope event,
    required LocalLifecycleEventPhase phase,
  }) {
    if (!definition.enabled) return null;
    _requireMatchingEvent(definition, event, phase);
    return AutomaticActionIdempotencyKey._(
      logicalEventId: event.logicalEventId,
      triggerId: definition.triggerId,
      automationId: definition.id,
      automationVersion: definition.version,
      graph: definition.graph,
    );
  }
}

/// Binding validation is deliberately against an externally supplied approved
/// graph identity. Native must resolve and revalidate the actual graph revision
/// against current schemas and permissions before execution.
class AutomaticActionValidator {
  const AutomaticActionValidator();

  ValidatedAutomaticAction validate(
    AutomaticActionDefinition definition, {
    required AutomaticActionGraphIdentity approvedGraph,
  }) {
    if (!_automationIdentifier.hasMatch(definition.id) ||
        !_automationIdentifier.hasMatch(definition.triggerId) ||
        definition.version < 1 ||
        definition.version > 999999 ||
        !_automationIdentifier.hasMatch(definition.graph.id) ||
        definition.graph.version < 1 ||
        definition.graph.version > 999999 ||
        !isLocalLifecycleEventCatalogued(definition.eventKind) ||
        !localLifecycleEventCatalog.any(
          (entry) =>
              entry.kind == definition.eventKind &&
              entry.supports(definition.phase),
        )) {
      _invalidAutomaticAction(
        'Automation binding identity or event is invalid.',
      );
    }
    _validateRetryPolicy(definition.retryPolicy);
    if (definition.phase == LocalLifecycleEventPhase.beforeCommit &&
        definition.retryPolicy.maxAttempts != 1) {
      _invalidAutomaticAction(
        'beforeCommit actions cannot retry independently of their mutation transaction.',
      );
    }
    if (definition.graph != approvedGraph) {
      _invalidAutomaticAction(
        'Binding does not reference the approved graph revision.',
      );
    }
    return ValidatedAutomaticAction._(definition);
  }
}

class AutomaticActionIdempotencyKey {
  const AutomaticActionIdempotencyKey._({
    required this.logicalEventId,
    required this.triggerId,
    required this.automationId,
    required this.automationVersion,
    required this.graph,
  });

  final String logicalEventId;
  final String triggerId;
  final String automationId;
  final int automationVersion;
  final AutomaticActionGraphIdentity graph;

  Map<String, Object> toJson() => {
        'logicalEventId': logicalEventId,
        'triggerId': triggerId,
        'automationId': automationId,
        'automationVersion': automationVersion,
        'graphId': graph.id,
        'graphVersion': graph.version,
      };

  @override
  bool operator ==(Object other) =>
      other is AutomaticActionIdempotencyKey &&
      other.logicalEventId == logicalEventId &&
      other.triggerId == triggerId &&
      other.automationId == automationId &&
      other.automationVersion == automationVersion &&
      other.graph == graph;

  @override
  int get hashCode => Object.hash(
        logicalEventId,
        triggerId,
        automationId,
        automationVersion,
        graph,
      );
}

enum AutomaticActionFailureStatus {
  retryScheduled('retryScheduled'),
  failed('failed');

  const AutomaticActionFailureStatus(this.wireName);
  final String wireName;
}

/// Bounded safe failure projection for durable visibility. Raw exception
/// messages, record values, and secrets are intentionally not representable.
class AutomaticActionFailure {
  const AutomaticActionFailure._({
    required this.key,
    required this.attempt,
    required this.code,
    required this.status,
  });

  final AutomaticActionIdempotencyKey key;
  final int attempt;
  final String code;
  final AutomaticActionFailureStatus status;

  factory AutomaticActionFailure.forAttempt({
    required ValidatedAutomaticAction action,
    required LocalLifecycleEventEnvelope event,
    required LocalLifecycleEventPhase phase,
    required int attempt,
    required String code,
    required bool retryable,
  }) {
    final definition = action.definition;
    if (!definition.enabled ||
        attempt < 1 ||
        attempt > definition.retryPolicy.maxAttempts ||
        !_failureCode.hasMatch(code)) {
      _invalidAutomaticAction(
        'Failure record is invalid or exceeds the retry policy.',
      );
    }
    final key = action.keyFor(event: event, phase: phase);
    if (key == null)
      _invalidAutomaticAction(
        'Disabled automation cannot record an execution failure.',
      );
    final shouldRetry =
        definition.phase == LocalLifecycleEventPhase.afterCommit &&
            retryable &&
            attempt < definition.retryPolicy.maxAttempts;
    return AutomaticActionFailure._(
      key: key,
      attempt: attempt,
      code: code,
      status: shouldRetry
          ? AutomaticActionFailureStatus.retryScheduled
          : AutomaticActionFailureStatus.failed,
    );
  }

  Map<String, Object> toJson() => {
        ...key.toJson(),
        'attempt': attempt,
        'code': code,
        'status': status.wireName,
      };
}

void _requireMatchingEvent(
  AutomaticActionDefinition definition,
  LocalLifecycleEventEnvelope event,
  LocalLifecycleEventPhase phase,
) {
  if (event.kind != definition.eventKind || phase != definition.phase) {
    _invalidAutomaticAction(
      'Event kind or phase does not match the automation binding.',
    );
  }
}

void _rejectActionKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidAutomaticAction(
      'Unknown automatic action properties are not supported.',
    );
  }
}

Never _invalidAutomaticAction(String details) =>
    throw ContractError('INVALID_AUTOMATIC_ACTION', details);

void _validateRetryPolicy(AutomaticActionRetryPolicy policy) {
  if (policy.maxAttempts < 1 ||
      policy.maxAttempts > maxAutomaticActionAttempts ||
      policy.initialDelaySeconds < 1 ||
      policy.initialDelaySeconds > maxAutomaticActionInitialDelaySeconds ||
      policy.maxDelaySeconds < 1 ||
      policy.maxDelaySeconds > maxAutomaticActionDelaySeconds ||
      policy.initialDelaySeconds > policy.maxDelaySeconds) {
    _invalidAutomaticAction(
      'Retry limits are invalid or exceed their fixed bounds.',
    );
  }
}
