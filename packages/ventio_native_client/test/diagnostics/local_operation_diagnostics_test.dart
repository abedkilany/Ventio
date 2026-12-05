import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/workspaces/local_workspace_service.dart';

const _scope = RecordScope(
  organizationId: 'diagnostic-org',
  companyId: 'diagnostic-company',
  branchId: 'diagnostic-branch',
);

void main() {
  late Directory directory;
  late String applicationPath;
  late String diagnosticsPath;
  late LocalExtensionStore applicationStore;
  late LocalDiagnosticsStore diagnosticsStore;

  setUpAll(sqfliteFfiInit);

  Future<void> openStores() async {
    applicationStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: applicationPath,
      enforceLocalIdentity: false,
    );
    diagnosticsStore = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 11, 28, 17),
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'ventio-operation-diagnostics-',
    );
    applicationPath =
        '${directory.path}${Platform.pathSeparator}application.sqlite3';
    diagnosticsPath =
        '${directory.path}${Platform.pathSeparator}diagnostics.sqlite3';
    await openStores();
  });

  tearDown(() async {
    await applicationStore.close();
    await diagnosticsStore.close();
    await directory.delete(recursive: true);
  });

  test(
    'local SQLite failures persist a correlated safe event without committing app data',
    () async {
      await _rejectLocalExtensionInsert(
        applicationPath,
        'password=trigger-private-value customer=alice@example.test',
      );
      final service = LocalApplicationService(
        applicationStore,
        diagnosticEventSource: diagnosticsStore,
      );

      final observedFailure = await _captureFailure(
        () => service.createExtension(
          moduleId: 'com.example.diagnostics_failure',
          displayName: 'Private customer name',
          description: 'token=operation-private-value',
        ),
      );
      expect(observedFailure.error, isA<DatabaseException>());
      expect(
        observedFailure.stackTrace.toString(),
        contains('LocalApplicationCatalogRepository.createExtension'),
      );

      final event = (await diagnosticsStore.recent()).single;
      expect(event.code, 'LOCAL_DATABASE_OPERATION_FAILED');
      expect(event.component, 'local.database.application');
      expect(event.category, ManagementDiagnosticCategory.sqlitePersistence);
      expect(event.severity, ManagementDiagnosticSeverity.error);
      expect(event.occurredAtUtc.isUtc, isTrue);
      expect(event.correlationId, matches(RegExp(r'^cor_[a-f0-9]{32}$')));
      expect(event.safeExplanation, isNot(contains('alice@example.test')));
      expect(
        event.recommendedAction,
        isNot(contains('operation-private-value')),
      );
      expect(event.protectedFailureType, isNotNull);
      expect(event.protectedFailureSource, isNot(contains(directory.path)));

      final exported = await diagnosticsStore.exportJson();
      for (final privateValue in [
        'alice@example.test',
        'Private customer name',
        'operation-private-value',
        'trigger-private-value',
      ]) {
        expect(exported, isNot(contains(privateValue)));
      }
      expect(exported, contains(event.correlationId));

      await diagnosticsStore.close();
      diagnosticsStore = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      expect(
        (await diagnosticsStore.recent()).single.correlationId,
        event.correlationId,
      );

      await applicationStore.close();
      applicationStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: applicationPath,
        enforceLocalIdentity: false,
      );
      expect(await applicationStore.listExtensions(), isEmpty);

      await diagnosticsStore.close();
      diagnosticsStore = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      final reopenedEvent = (await diagnosticsStore.recent()).single;
      expect(reopenedEvent.code, event.code);
      expect(reopenedEvent.component, event.component);
      expect(reopenedEvent.category, event.category);
      expect(reopenedEvent.severity, event.severity);
      expect(reopenedEvent.occurredAtUtc, event.occurredAtUtc);
      expect(reopenedEvent.correlationId, event.correlationId);
      expect(reopenedEvent.safeExplanation, event.safeExplanation);
      expect(reopenedEvent.recommendedAction, event.recommendedAction);
    },
  );

  test(
    'S043 field denial operation logs omit protected field and patch values',
    () async {
      const protectedFieldValue = 'S043-PROTECTED-FIELD-OPERATION-SENTINEL';
      const rawPatchValue = 'S043-RAW-PATCH-OPERATION-SENTINEL';
      final observedFailure = await _captureFailure(() async {
        final failure = const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'Denied $protectedFieldValue with raw patch $rawPatchValue',
        );
        await recordLocalDiagnosticFailure(
          source: diagnosticsStore,
          operation: LocalDiagnosticOperation.recordWrite,
          failure: failure,
          stackTrace: StackTrace.fromString(
            '#0 LocalRecordRepository.updateRecord ('
            '$protectedFieldValue, $rawPatchValue)',
          ),
        );
        Error.throwWithStackTrace(failure, StackTrace.current);
      });

      expect(
        (observedFailure.error as ExtensionStoreException).code,
        'LOCAL_FIELD_PERMISSION_DENIED',
      );
      final event = (await diagnosticsStore.recent()).single;
      expect(event.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(event.component, 'local.runtime.record');
      expect(event.safeExplanation, isNot(contains(protectedFieldValue)));
      expect(event.safeExplanation, isNot(contains(rawPatchValue)));
      expect(
        event.protectedFailureSource,
        'LocalRecordRepository.updateRecord',
      );

      final exported = await diagnosticsStore.exportJson();
      expect(exported, contains('LOCAL_FIELD_PERMISSION_DENIED'));
      expect(exported, isNot(contains(protectedFieldValue)));
      expect(exported, isNot(contains(rawPatchValue)));
    },
  );

  test(
    'local workspace SQLite failures are captured without exposing owner input',
    () async {
      await _rejectLocalWorkspaceInsert(
        applicationPath,
        'workspace-private-trigger-value',
      );
      final service = LocalWorkspaceService(
        applicationStore,
        diagnosticEventSource: diagnosticsStore,
      );

      await expectLater(
        service.createWorkspace(
          workspaceName: 'Private workspace name',
          ownerDisplayName: 'Private owner name',
          username: 'secret-owner-user',
          password: 'Secret-workspace-password-12345',
        ),
        throwsA(isA<DatabaseException>()),
      );

      final event = (await diagnosticsStore.recent()).single;
      expect(event.code, 'LOCAL_DATABASE_OPERATION_FAILED');
      expect(event.component, 'local.database.workspace');
      expect(event.category, ManagementDiagnosticCategory.sqlitePersistence);
      expect(event.severity, ManagementDiagnosticSeverity.error);
      expect(event.correlationId, matches(RegExp(r'^cor_[a-f0-9]{32}$')));
      final exported = await diagnosticsStore.exportJson();
      for (final privateValue in [
        'workspace-private-trigger-value',
        'Private workspace name',
        'Private owner name',
        'secret-owner-user',
        'Secret-workspace-password-12345',
      ]) {
        expect(exported, isNot(contains(privateValue)));
      }

      await applicationStore.close();
      applicationStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: applicationPath,
        enforceLocalIdentity: false,
      );
      expect(await applicationStore.getLocalWorkspaceInfo(), isNull);
    },
  );

  test(
    'runtime and declarative package failures have separate safe categories',
    () async {
      final service = LocalApplicationService(
        applicationStore,
        diagnosticEventSource: diagnosticsStore,
      );
      await expectLater(
        service.createRecord(
          moduleId: 'com.private.customer_records',
          docTypeName: 'SecretCustomer',
          scope: _scope,
          values: const {'payload': 'private-record-payload'},
          recordId: 'private-record-id',
        ),
        throwsA(isA<StateError>()),
      );

      final runtimeEvent = (await diagnosticsStore.recent()).single;
      expect(runtimeEvent.component, 'local.runtime.record');
      expect(runtimeEvent.category, ManagementDiagnosticCategory.apiExecution);
      expect(
        runtimeEvent.correlationId,
        matches(RegExp(r'^cor_[a-f0-9]{32}$')),
      );
      expect(runtimeEvent.protectedFailureType, 'StateError');

      final packageJson =
          jsonDecode(
                await File(
                  '../../examples/ventio_inventory_operations/extension.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final bundle = ExtensionBundle.fromJson(packageJson);
      await _rejectLocalExtensionInsert(
        applicationPath,
        'package payload secret',
      );
      await expectLater(
        service.installBundle(bundle),
        throwsA(isA<DatabaseException>()),
      );

      final events = await diagnosticsStore.recent(limit: 2);
      final packageEvent = events.first;
      expect(packageEvent.component, 'local.package.declarative');
      expect(packageEvent.category, ManagementDiagnosticCategory.schema);
      expect(packageEvent.code, 'LOCAL_PACKAGE_OPERATION_FAILED');
      expect(packageEvent.correlationId, isNot(runtimeEvent.correlationId));
      final exported = await diagnosticsStore.exportJson(limit: 2);
      expect(exported, isNot(contains(bundle.moduleId)));
      expect(exported, isNot(contains('private-record-payload')));
      expect(exported, isNot(contains('package payload secret')));
      expect(await applicationStore.listExtensions(), isEmpty);
    },
  );

  test(
    'diagnostic storage failure does not mask or alter a failed write',
    () async {
      await _rejectLocalExtensionInsert(
        applicationPath,
        'diagnostic db offline',
      );
      final service = LocalApplicationService(
        applicationStore,
        diagnosticEventSource: _UnavailableDiagnosticSource(),
      );

      final observedFailure = await _captureFailure(
        () => service.createExtension(
          moduleId: 'com.example.transaction_recovery',
          displayName: 'Transaction recovery',
          description: 'The original database failure must remain observable.',
        ),
      );
      expect(observedFailure.error, isA<DatabaseException>());
      expect(
        observedFailure.stackTrace.toString(),
        contains('LocalApplicationCatalogRepository.createExtension'),
      );
      expect(await applicationStore.listExtensions(), isEmpty);

      final triggerDb = await databaseFactoryFfi.openDatabase(
        applicationPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await triggerDb.execute('DROP TRIGGER reject_local_extension_insert');
      } finally {
        await triggerDb.close();
      }
      await service.createExtension(
        moduleId: 'com.example.transaction_recovery',
        displayName: 'Transaction recovery',
        description: 'A valid local write after the diagnostic failure.',
      );

      await applicationStore.close();
      applicationStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: applicationPath,
        enforceLocalIdentity: false,
      );
      expect(
        (await applicationStore.listExtensions()).single.moduleId,
        'com.example.transaction_recovery',
      );
    },
  );
}

Future<void> _rejectLocalExtensionInsert(
  String path,
  String privateFixture,
) async {
  final database = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.execute('''
      CREATE TRIGGER reject_local_extension_insert
      BEFORE INSERT ON local_extensions
      BEGIN SELECT RAISE(ABORT, '$privateFixture'); END
    ''');
  } finally {
    await database.close();
  }
}

Future<void> _rejectLocalWorkspaceInsert(
  String path,
  String privateFixture,
) async {
  final database = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.execute('''
      CREATE TRIGGER reject_local_workspace_insert
      BEFORE INSERT ON local_workspace
      BEGIN SELECT RAISE(ABORT, '$privateFixture'); END
    ''');
  } finally {
    await database.close();
  }
}

class _UnavailableDiagnosticSource implements DiagnosticEventSource {
  @override
  Future<ManagementDiagnosticEvent> record(LocalDiagnosticInput input) async {
    throw StateError('password=diagnostic-private-value');
  }

  @override
  Future<List<ManagementDiagnosticEvent>> recent({int limit = 100}) async =>
      const [];

  @override
  Future<String> exportJson({int limit = 100}) async => '{"events":[]}';
}

Future<({Object error, StackTrace stackTrace})> _captureFailure(
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error, stackTrace) {
    return (error: error, stackTrace: stackTrace);
  }
  throw StateError('The injected operation was expected to fail.');
}
