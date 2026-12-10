// S073 Native event-actor reauthorization cases. Source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_reauthorization.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';

const _username = 's073_auth_adapter_owner';
const _password = 'S073-auth-adapter-owner-password-2026!';
const _scope = RecordScope(
  organizationId: 's073-auth-org',
  companyId: 's073-auth-company',
  branchId: 's073-auth-branch',
);

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.transactions,
    required this.identity,
  });

  final Directory directory;
  final LocalStoreTransactionCoordinator transactions;
  final LocalIdentityRepository identity;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s073_auth_adapter_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S073 auth adapter workspace',
    ownerDisplayName: 'S073 Auth Adapter Owner',
    username: _username,
    password: _password,
  );
  await store.close();
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: DateTime.now,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  return _Fixture(
    directory: directory,
    transactions: transactions,
    identity: identity,
  );
}

class _AuthorizationPort implements LocalOperationAuthorizationPort {
  _AuthorizationPort(this.session, {this.deny = false}) : afterCheck = null;

  LocalWorkspaceSession? session;
  final bool deny;
  void Function()? afterCheck;
  DatabaseExecutor? checkedExecutor;
  final List<String> checkedPermissions = [];

  @override
  LocalWorkspaceSession? get authenticatedLocalSession => session;

  @override
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  ) async {
    checkedExecutor = executor;
    checkedPermissions.add(permission);
    afterCheck?.call();
    if (deny) {
      throw const LocalLifecycleDispatchFailure(
        'PERMISSION_DENIED',
        retryable: false,
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LocalLifecycleActiveAutomation _automation({
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
  bool enabled = true,
  RecordScope scope = _scope,
  String moduleId = 'com.example.s073_auth',
  String docTypeName = 'Invoice',
  String triggerId = 'invoice_changed',
}) {
  final eventKind = kind.wireName;
  final graphIdentity = AutomaticActionGraphIdentity(
    id: 'invoice_graph',
    version: 1,
  );
  final definition = AutomaticActionDefinition.fromJson({
    'id': 'invoice_automation',
    'version': 1,
    'triggerId': triggerId,
    'graph': graphIdentity.toJson(),
    'event': {'kind': eventKind, 'phase': 'afterCommit'},
    'executionIdentity': 'eventActor',
    'enabled': enabled,
    'retry': {'maxAttempts': 1, 'initialDelaySeconds': 1, 'maxDelaySeconds': 1},
  });
  return LocalLifecycleActiveAutomation(
    definition: definition,
    approvedGraph: graphIdentity,
    graph: ConditionActionGraph.fromJson({
      'version': 1,
      'entry': 'end',
      'nodes': [
        {'id': 'end', 'kind': 'end'},
      ],
    }),
    scope: scope,
    moduleId: moduleId,
    docTypeName: docTypeName,
  );
}

LocalLifecycleOutboxDelivery _delivery({
  required String actorUserId,
  required String workspaceId,
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
  RecordScope scope = _scope,
  String moduleId = 'com.example.s073_auth',
  String docTypeName = 'Invoice',
  String triggerId = 'invoice_changed',
}) {
  final event = LocalLifecycleEventEnvelope(
    logicalEventId: 's073-event-01',
    correlationId: 's073-operation-01',
    kind: kind,
    actorUserId: actorUserId,
    target: LocalLifecycleEventTarget(
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: 'invoice-01',
    ),
  );
  return LocalLifecycleOutboxDelivery(
    key: LocalLifecycleEventDeliveryKey.forTrigger(
      event: event,
      triggerId: triggerId,
    ),
    workspaceId: workspaceId,
    event: event,
    chain: LocalLifecycleEventChain(const []),
    state: LocalLifecycleOutboxState.leased,
    attempt: 1,
    availableAtUtc: DateTime.utc(2026, 12, 5),
    leaseToken: 'lease-01',
    leaseExpiresAtUtc: DateTime.utc(2026, 12, 5, 1),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE11 matches the current actor and rechecks the event-kind permission in the caller transaction',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final session = fixture.identity.authenticatedLocalSession!;
      final port = _AuthorizationPort(session);
      final adapter = LocalLifecycleEventReauthorizationAdapter(port);
      final permissions = <LocalLifecycleEventKind, String>{
        LocalLifecycleEventKind.recordCreated: 'platform.records.create',
        LocalLifecycleEventKind.recordUpdated: 'platform.records.update',
        LocalLifecycleEventKind.recordTransitioned: 'platform.records.update',
        LocalLifecycleEventKind.recordDeleted: 'platform.records.delete',
      };

      for (final entry in permissions.entries) {
        final delivery = _delivery(
          actorUserId: session.userId,
          workspaceId: session.workspaceId,
          kind: entry.key,
        );
        final automation = _automation(kind: entry.key);
        DatabaseExecutor? suppliedTransaction;
        final authorized = await fixture.transactions.runReadTransaction((
          transaction,
        ) {
          suppliedTransaction = transaction;
          return adapter.reauthorizeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
          );
        });
        expect(authorized.actorUserId, session.userId);
        expect(authorized.workspaceId, session.workspaceId);
        expect(authorized.scope.organizationId, _scope.organizationId);
        expect(port.checkedPermissions.last, entry.value);
        expect(identical(port.checkedExecutor, suppliedTransaction), isTrue);
      }
    },
  );

  test(
    'S073-NATIVE12 absent or different authenticated actor fails closed before permission lookup',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final session = fixture.identity.authenticatedLocalSession!;
      final automation = _automation();
      final adapter = LocalLifecycleEventReauthorizationAdapter(
        _AuthorizationPort(session),
      );
      final delivery = _delivery(
        actorUserId: 'another_user',
        workspaceId: session.workspaceId,
      );
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => adapter.reauthorizeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
          ),
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );

      final absent = _AuthorizationPort(null);
      final absentAdapter = LocalLifecycleEventReauthorizationAdapter(absent);
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => absentAdapter.reauthorizeWithin(
            transaction,
            delivery: _delivery(
              actorUserId: session.userId,
              workspaceId: session.workspaceId,
            ),
            automation: automation,
          ),
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      expect(absent.checkedPermissions, isEmpty);
    },
  );

  test(
    'S073-NATIVE13 workspace, target scope, and trigger mismatch are rejected',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final session = fixture.identity.authenticatedLocalSession!;
      final port = _AuthorizationPort(session);
      final adapter = LocalLifecycleEventReauthorizationAdapter(port);
      final mismatches = [
        (
          _delivery(
            actorUserId: session.userId,
            workspaceId: 'other_workspace',
          ),
          _automation(),
        ),
        (
          _delivery(
            actorUserId: session.userId,
            workspaceId: session.workspaceId,
            scope: const RecordScope(
              organizationId: 'other_org',
              companyId: 's073-auth-company',
              branchId: 's073-auth-branch',
            ),
          ),
          _automation(),
        ),
        (
          _delivery(
            actorUserId: session.userId,
            workspaceId: session.workspaceId,
          ),
          _automation(triggerId: 'other_trigger'),
        ),
      ];
      for (final (delivery, automation) in mismatches) {
        await expectLater(
          fixture.transactions.runReadTransaction(
            (transaction) => adapter.reauthorizeWithin(
              transaction,
              delivery: delivery,
              automation: automation,
            ),
          ),
          throwsA(isA<LocalLifecycleDispatchFailure>()),
        );
      }
      expect(port.checkedPermissions, isEmpty);
    },
  );

  test(
    'S073-NATIVE14 permission denial and session change after lookup return no grant',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final session = fixture.identity.authenticatedLocalSession!;
      final delivery = _delivery(
        actorUserId: session.userId,
        workspaceId: session.workspaceId,
      );
      final automation = _automation();
      final denied = LocalLifecycleEventReauthorizationAdapter(
        _AuthorizationPort(session, deny: true),
      );
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => denied.reauthorizeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
          ),
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );

      final changedSession = _AuthorizationPort(session);
      changedSession.afterCheck = () => changedSession.session = null;
      final changed = LocalLifecycleEventReauthorizationAdapter(changedSession);
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => changed.reauthorizeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
          ),
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
    },
  );
}
