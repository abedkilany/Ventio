// S075 pure Core identity/retry contract cases. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';

Map<String, dynamic> _definition({
  int automationVersion = 2,
  int graphVersion = 3,
  bool enabled = true,
  String executionIdentity = 'eventActor',
  String eventKind = 'record.updated',
  String phase = 'afterCommit',
  int maxAttempts = 4,
}) =>
    {
      'id': 'invoice_automation',
      'version': automationVersion,
      'triggerId': 'update_invoice',
      'graph': {'id': 'approve_invoice', 'version': graphVersion},
      'event': {'kind': eventKind, 'phase': phase},
      'executionIdentity': executionIdentity,
      'enabled': enabled,
      'retry': {
        'maxAttempts': maxAttempts,
        'initialDelaySeconds': 2,
        'maxDelaySeconds': 5,
      },
    };

LocalLifecycleEventEnvelope _event({
  String logicalEventId = 'event_0001',
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
}) =>
    LocalLifecycleEventEnvelope(
      logicalEventId: logicalEventId,
      correlationId: 'operation_0001',
      kind: kind,
      actorUserId: 'local_user_0001',
      target: LocalLifecycleEventTarget(
        organizationId: 'org_1',
        companyId: 'company_1',
        branchId: 'branch_1',
        moduleId: 'com.example.actions',
        docTypeName: 'Invoice',
        recordId: 'invoice_1',
      ),
    );

AutomaticActionGraphIdentity _graph(int version) =>
    AutomaticActionGraphIdentity(id: 'approve_invoice', version: version);

ValidatedAutomaticAction _validated({Map<String, dynamic>? definition}) {
  final binding = AutomaticActionDefinition.fromJson(
    definition ?? _definition(),
  );
  return AutomaticActionValidator().validate(
    binding,
    approvedGraph: binding.graph,
  );
}

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S075-CORE01',
    'S075',
    'typed automation binds only to an approved graph revision and catalogued event phase',
    () {
      final definition = AutomaticActionDefinition.fromJson(_definition());
      w2Equal(
        definition.toJson(),
        _definition(),
        'Automation binding did not round-trip.',
      );
      AutomaticActionValidator().validate(definition, approvedGraph: _graph(3));
      w2Contract(
        () => AutomaticActionValidator().validate(
          definition,
          approvedGraph: _graph(4),
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
      w2Contract(
        () => AutomaticActionDefinition.fromJson(
          _definition(eventKind: 'timer.fired'),
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE02',
    'S075',
    'idempotency identity includes event, trigger, automation version, and graph version',
    () {
      final action = _validated();
      final first = action.keyFor(
        event: _event(),
        phase: LocalLifecycleEventPhase.afterCommit,
      )!;
      final duplicate = action.keyFor(
        event: _event(),
        phase: LocalLifecycleEventPhase.afterCommit,
      )!;
      final otherEvent = action.keyFor(
        event: _event(logicalEventId: 'event_0002'),
        phase: LocalLifecycleEventPhase.afterCommit,
      )!;
      final newAutomationVersion = _validated(
        definition: _definition(automationVersion: 3),
      ).keyFor(event: _event(), phase: LocalLifecycleEventPhase.afterCommit)!;
      final newGraphVersion = _validated(
        definition: _definition(graphVersion: 4),
      ).keyFor(event: _event(), phase: LocalLifecycleEventPhase.afterCommit)!;
      w2Expect(
        first == duplicate,
        'Duplicate delivery changed its stable identity.',
      );
      w2Expect(
        first != otherEvent &&
            first != newAutomationVersion &&
            first != newGraphVersion,
        'Different logical event or definition revision collided.',
      );
      w2Equal(
          first.toJson(),
          {
            'logicalEventId': 'event_0001',
            'triggerId': 'update_invoice',
            'automationId': 'invoice_automation',
            'automationVersion': 2,
            'graphId': 'approve_invoice',
            'graphVersion': 3,
          },
          'Idempotency identity omitted a required component.');
      w2Contract(
        () => action.keyFor(
          event: _event(kind: LocalLifecycleEventKind.recordCreated),
          phase: LocalLifecycleEventPhase.afterCommit,
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE03',
    'S075',
    'retry attempts and deterministic backoff stay within fixed bounds',
    () {
      final policy = AutomaticActionRetryPolicy.fromJson(
        _definition()['retry'],
      );
      w2Expect(
        policy.maxAttempts == 4,
        'Maximum attempts must include initial run plus at most three retries.',
      );
      w2Equal(
        [
          policy.delayBeforeAttempt(2).inSeconds,
          policy.delayBeforeAttempt(3).inSeconds,
          policy.delayBeforeAttempt(4).inSeconds,
        ],
        [2, 4, 5],
        'Exponential retry delay must cap deterministically.',
      );
      w2Contract(
        () => AutomaticActionRetryPolicy.fromJson({
          'maxAttempts': 5,
          'initialDelaySeconds': 2,
          'maxDelaySeconds': 5,
        }),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
      w2Contract(
        () => policy.delayBeforeAttempt(5),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
      w2Contract(
        () => _validated(definition: _definition(phase: 'beforeCommit')),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE04',
    'S075',
    'disabled automation yields no dispatch identity and remains inert',
    () {
      final disabled = _validated(definition: _definition(enabled: false));
      w2Expect(
        !disabled.dispatchEnabled,
        'Disabled automation must not dispatch.',
      );
      w2Expect(
        disabled.keyFor(
              event: _event(),
              phase: LocalLifecycleEventPhase.afterCommit,
            ) ==
            null,
        'Disabled automation must not receive a delivery key.',
      );
      w2Contract(
        () => AutomaticActionFailure.forAttempt(
          action: disabled,
          event: _event(),
          phase: LocalLifecycleEventPhase.afterCommit,
          attempt: 1,
          code: 'permission_denied',
          retryable: false,
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE05',
    'S075',
    'failures expose only bounded safe codes and distinguish retry from terminal failure',
    () {
      final action = _validated();
      final retry = AutomaticActionFailure.forAttempt(
        action: action,
        event: _event(),
        phase: LocalLifecycleEventPhase.afterCommit,
        attempt: 1,
        code: 'permission_denied',
        retryable: true,
      );
      final exhausted = AutomaticActionFailure.forAttempt(
        action: action,
        event: _event(),
        phase: LocalLifecycleEventPhase.afterCommit,
        attempt: 4,
        code: 'write_failed',
        retryable: true,
      );
      w2Expect(
        retry.status == AutomaticActionFailureStatus.retryScheduled,
        'Retryable non-final failure should be visible as scheduled.',
      );
      w2Expect(
        exhausted.status == AutomaticActionFailureStatus.failed,
        'Exhausted failure should be terminal and visible.',
      );
      w2Expect(
        !retry.toJson().containsKey('message') &&
            !retry.toJson().containsKey('details'),
        'Failure contract must not expose raw exception text.',
      );
      w2Contract(
        () => AutomaticActionFailure.forAttempt(
          action: action,
          event: _event(),
          phase: LocalLifecycleEventPhase.afterCommit,
          attempt: 1,
          code: 'raw secret payload',
          retryable: true,
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE06',
    'S075',
    'execution identity is pinned to the authenticated event actor with no elevated mode',
    () {
      final definition = AutomaticActionDefinition.fromJson(_definition());
      w2Expect(
        definition.executionIdentity ==
            AutomaticActionExecutionIdentity.eventActor,
        'Execution identity must follow the authenticated event actor.',
      );
      w2Contract(
        () => AutomaticActionDefinition.fromJson(
          _definition(executionIdentity: 'system'),
        ),
        code: 'INVALID_AUTOMATIC_ACTION',
      );
    },
  );

  await cases.run(
    'S075-CORE07',
    'S075',
    'before-commit failures are terminal even when the adapter marks them retryable',
    () {
      final action = _validated(
        definition: _definition(phase: 'beforeCommit', maxAttempts: 1),
      );
      final failure = AutomaticActionFailure.forAttempt(
        action: action,
        event: _event(),
        phase: LocalLifecycleEventPhase.beforeCommit,
        attempt: 1,
        code: 'write_failed',
        retryable: true,
      );
      w2Expect(
        failure.status == AutomaticActionFailureStatus.failed,
        'Before-commit work must fail terminally inside its caller transaction.',
      );
    },
  );
}
