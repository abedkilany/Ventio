// S073 pure local lifecycle event contract tests. Source-only; NOT_RUN.
import 'package:ventio_core/src/local_lifecycle_events.dart';

import 'support/wave2_cases.dart';

LocalLifecycleEventEnvelope _event({
  String logicalEventId = 'event_0001',
  String correlationId = 'operation_0001',
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
}) =>
    LocalLifecycleEventEnvelope(
      logicalEventId: logicalEventId,
      correlationId: correlationId,
      kind: kind,
      actorUserId: 'local_user_0001',
      target: LocalLifecycleEventTarget(
        organizationId: 'org_1',
        companyId: 'company_1',
        branchId: 'branch_1',
        moduleId: 'com.example.events',
        docTypeName: 'Invoice',
        recordId: 'invoice_1',
      ),
    );

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S073-CORE01',
    'S073',
    'Event catalog is finite and phases have fixed transaction semantics',
    () {
      w2Equal(
        localLifecycleEventCatalog.map((entry) => entry.kind.wireName).toList(),
        const [
          'record.created',
          'record.updated',
          'record.deleted',
          'record.transitioned',
        ],
        'The lifecycle event catalog is not the frozen finite set',
      );
      w2Expect(
        LocalLifecycleEventKind.parse('timer.fired') == null,
        'A scheduler event escaped the local record catalog',
      );
      w2Expect(
        LocalLifecycleEventPhase.beforeCommit.effectBoundary ==
            LocalLifecycleEventEffectBoundary.inMutationTransaction,
        'beforeCommit is not bound to the mutation transaction',
      );
      w2Expect(
        LocalLifecycleEventPhase.afterCommit.effectBoundary ==
            LocalLifecycleEventEffectBoundary.durablePostCommit,
        'afterCommit is not bound to durable post-commit delivery',
      );
    },
  );

  await cases.run(
    'S073-CORE02',
    'S073',
    'Event envelope round-trips metadata and rejects arbitrary payloads',
    () {
      final original = _event(kind: LocalLifecycleEventKind.recordTransitioned);
      final restored = LocalLifecycleEventEnvelope.fromJson(original.toJson());
      w2Equal(
        restored.toJson(),
        original.toJson(),
        'Event envelope metadata changed during serialization',
      );
      w2Expect(
        !restored.toJson().containsKey('payload'),
        'The metadata envelope exposed a payload map',
      );
      final unsafe = original.toJson()..['payload'] = {'secret': 'value'};
      w2Contract(
        () => LocalLifecycleEventEnvelope.fromJson(unsafe),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      final unknownKind = original.toJson()..['kind'] = 'timer.fired';
      w2Contract(
        () => LocalLifecycleEventEnvelope.fromJson(unknownKind),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
    },
  );

  await cases.run(
    'S073-CORE03',
    'S073',
    'Delivery identity is the logical event and trigger pair',
    () {
      final event = _event();
      final first = LocalLifecycleEventDeliveryKey.forTrigger(
        event: event,
        triggerId: 'update_invoice',
      );
      final duplicate = LocalLifecycleEventDeliveryKey.forTrigger(
        event: _event(),
        triggerId: 'update_invoice',
      );
      final differentEvent = LocalLifecycleEventDeliveryKey.forTrigger(
        event: _event(logicalEventId: 'event_0002'),
        triggerId: 'update_invoice',
      );
      final differentTrigger = LocalLifecycleEventDeliveryKey.forTrigger(
        event: event,
        triggerId: 'audit_invoice',
      );
      w2Expect(first == duplicate, 'Repeated delivery changed its identity');
      w2Expect(first != differentEvent, 'Different logical events collided');
      w2Expect(first != differentTrigger, 'Different triggers collided');
      w2Equal(
          first.toJson(),
          {
            'logicalEventId': 'event_0001',
            'triggerId': 'update_invoice',
          },
          'Idempotency pair is not represented explicitly');
    },
  );

  await cases.run(
    'S073-CORE04',
    'S073',
    'Trigger ancestry rejects cycles and chains beyond depth eight',
    () {
      final root = LocalLifecycleEventChain(const []);
      final eight = List.generate(
        8,
        (index) => 'trigger_$index',
      ).fold(root, (chain, triggerId) => chain.append(triggerId));
      w2Expect(
        eight.depth == maxLocalLifecycleEventChainDepth,
        'The allowed trigger-chain depth changed',
      );
      w2Contract(
        () => eight.append('trigger_8'),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN',
      );
      final one = root.append('trigger_a');
      w2Contract(
        () => one.append('trigger_a'),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN',
      );
      w2Contract(
        () => LocalLifecycleEventChain.fromJson(
          List.generate(9, (index) => 'trigger_$index'),
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN',
      );
    },
  );

  await cases.run(
    'S073-CORE05',
    'S073',
    'Actor, event IDs, target scope, and trigger ancestry are bounded',
    () {
      w2Contract(
        () => LocalLifecycleEventEnvelope(
          logicalEventId: 'bad event id',
          correlationId: 'operation_1',
          kind: LocalLifecycleEventKind.recordCreated,
          actorUserId: 'local_user_1',
          target: _event().target,
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventEnvelope(
          logicalEventId: 'event_1',
          correlationId: 'bad correlation id',
          kind: LocalLifecycleEventKind.recordCreated,
          actorUserId: 'local_user_1',
          target: _event().target,
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventEnvelope(
          logicalEventId: 'event_1',
          correlationId: 'operation_1',
          kind: LocalLifecycleEventKind.recordCreated,
          actorUserId: '',
          target: _event().target,
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventTarget(
          organizationId: '',
          companyId: 'company_1',
          branchId: 'branch_1',
          moduleId: 'com.example.events',
          docTypeName: 'Invoice',
          recordId: 'invoice_1',
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventTarget(
          organizationId: 'org_1',
          companyId: '',
          branchId: 'branch_1',
          moduleId: 'com.example.events',
          docTypeName: 'Invoice',
          recordId: 'invoice_1',
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventTarget(
          organizationId: 'org_1',
          companyId: 'company_1',
          branchId: '',
          moduleId: 'com.example.events',
          docTypeName: 'Invoice',
          recordId: 'invoice_1',
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventTarget(
          organizationId: 'org_1',
          companyId: 'company_1',
          branchId: 'branch_1',
          moduleId: 'com.example.events',
          docTypeName: 'Invoice',
          recordId: 'bad id with spaces',
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
      w2Contract(
        () => LocalLifecycleEventDeliveryKey.forTrigger(
          event: _event(),
          triggerId: 'Invalid Trigger',
        ),
        code: 'INVALID_LOCAL_LIFECYCLE_EVENT',
      );
    },
  );
}
