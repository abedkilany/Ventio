import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/administration/diagnostics_center_page.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';

void main() {
  late Directory directory;
  late String diagnosticsPath;
  late LocalDiagnosticsStore store;

  setUpAll(() => sqfliteFfiInit());

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'ventio-local-diagnostics-',
    );
    diagnosticsPath =
        '${directory.path}${Platform.pathSeparator}diagnostics.sqlite3';
    store = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 10, 29, 18),
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'persists safe structured events across a local database reopen',
    () async {
      final recorded = await store.record(_input());
      expect(recorded.correlationId, matches(RegExp(r'^cor_[a-f0-9]{32}$')));

      final beforeClose = await store.recent();
      expect(beforeClose, hasLength(1));
      expect(beforeClose.single.code, 'HOST_UNREACHABLE');
      expect(
        beforeClose.single.category,
        ManagementDiagnosticCategory.networkTls,
      );
      expect(beforeClose.single.retryable, isTrue);

      await store.close();
      store = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
        clock: () => DateTime.utc(2026, 10, 29, 19),
      );
      expect(
        (await store.recent()).single.safeExplanation,
        contains('not reachable'),
      );
    },
  );

  test(
    'persists pairing reconciliation identity without a pairing secret',
    () async {
      final identityKey = List.filled(64, 'a').join();
      const requestId = 'cor_0123456789abcdef0123456789abcdef';
      const actorId = 'usr_0123456789abcdef0123456789abcdef';
      await store.savePendingPairingOperation(identityKey, requestId, actorId);

      final pending = await store.pendingPairingOperation(identityKey);
      expect(pending?.requestId, requestId);
      expect(pending?.actorId, actorId);

      final export = await store.exportJson();
      expect(export, isNot(contains(requestId)));
      expect(export, isNot(contains(actorId)));
      expect(export, isNot(contains('pairing_operations')));

      await store.close();
      store = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      expect(
        (await store.pendingPairingOperation(identityKey))?.actorId,
        actorId,
      );
      await store.clearPendingPairingOperation(identityKey);
      expect(await store.pendingPairingOperation(identityKey), isNull);
    },
  );

  test(
    'sanitizes credential formats and private paths in stored export',
    () async {
      await store.record(
        _input(
          safeExplanation:
              r'Host failed at C:\Users\Alice\Ventio\host.log; '
              'password=hunter2; bearer abcdefghijklmnopqrstuvwxyz0123456789; '
              'database postgresql://ventio:SuperSecret@localhost/ventio.',
          recommendedAction:
              r'Review C:\ProgramData\Ventio\logs and rotate '
              'api_key=api-secret-123456.',
        ),
      );

      final exported = await store.exportJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      final event = (decoded['events'] as List).single as Map<String, dynamic>;
      final serializedEvent = jsonEncode(event);
      for (final secret in [
        'hunter2',
        'SuperSecret',
        'abcdefghijklmnopqrstuvwxyz0123456789',
        'api-secret-123456',
        r'C:\Users\Alice',
        r'C:\ProgramData\Ventio',
      ]) {
        expect(serializedEvent, isNot(contains(secret)));
      }
      expect(event.keys, containsAll(['code', 'category', 'correlationId']));
      expect(event.keys, isNot(contains('technicalDetails')));
      expect(serializedEvent, contains('[redacted]'));
      expect(serializedEvent, contains('[local path]'));
    },
  );

  test(
    'persists protected failure context locally and excludes it from export',
    () async {
      await store.record(
        _input(
          protectedFailureType: 'PostgresException',
          protectedFailureSource: 'HostSetupCoordinator.run',
          protectedTechnicalCode: '08006',
        ),
      );

      final stored = (await store.recent()).single;
      expect(stored.protectedFailureType, 'PostgresException');
      expect(stored.protectedFailureSource, 'HostSetupCoordinator.run');
      expect(stored.protectedTechnicalCode, '08006');

      final exported = await store.exportJson();
      for (final protectedValue in [
        'PostgresException',
        'HostSetupCoordinator.run',
        '08006',
        'protectedFailureType',
        'protectedFailureSource',
        'protectedTechnicalCode',
      ]) {
        expect(exported, isNot(contains(protectedValue)));
      }
      expect(exported, contains('HOST_UNREACHABLE'));
      expect(exported, contains('cor_0123456789abcdef0123456789abcdef'));
    },
  );

  test(
    'S043 field denial diagnostics persist only generic safe context',
    () async {
      const protectedFieldValue = 'S043-PROTECTED-FIELD-DIAGNOSTIC-SENTINEL';
      const rawPatchValue = 'S043-RAW-PATCH-DIAGNOSTIC-SENTINEL';
      final event = await recordLocalDiagnosticFailure(
        source: store,
        operation: LocalDiagnosticOperation.recordWrite,
        failure: const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'Field value $protectedFieldValue rejected from '
              'patch $rawPatchValue',
        ),
        stackTrace: StackTrace.fromString(
          '#0 LocalRecordRepository.updateRecord ('
          '$protectedFieldValue:1:1)',
        ),
      );

      expect(event?.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(event?.safeExplanation, isNot(contains(protectedFieldValue)));
      expect(event?.safeExplanation, isNot(contains(rawPatchValue)));
      expect(event?.protectedFailureType, 'ExtensionStoreException');
      expect(
        event?.protectedFailureSource,
        'LocalRecordRepository.updateRecord',
      );

      final persisted = (await store.recent()).single;
      expect(persisted.correlationId, event?.correlationId);
      final exported = await store.exportJson();
      expect(exported, contains('LOCAL_FIELD_PERMISSION_DENIED'));
      expect(exported, isNot(contains(protectedFieldValue)));
      expect(exported, isNot(contains(rawPatchValue)));

      await store.close();
      store = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      final reopened = (await store.recent()).single;
      expect(reopened.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      final reopenedExport = await store.exportJson();
      expect(reopenedExport, isNot(contains(protectedFieldValue)));
      expect(reopenedExport, isNot(contains(rawPatchValue)));
    },
  );

  test('limits retained exception context to type and symbol', () {
    expect(
      safeDiagnosticFailureType(StateError('password=private-value')),
      'StateError',
    );
    final source = safeDiagnosticFailureSource(
      StackTrace.fromString(
        r'#0 HostSetupCoordinator.run (package:ventio_native_client/host_setup.dart:42:7; C:\Users\Alice\private.dart)',
      ),
    );
    expect(source, 'HostSetupCoordinator.run');
    expect(source, isNot(contains(r'C:\Users')));
  });

  test('upgrades the existing version 1 diagnostics database safely', () async {
    final path = '${directory.path}${Platform.pathSeparator}legacy.sqlite3';
    final legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE local_diagnostic_events (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              code TEXT NOT NULL,
              component TEXT NOT NULL,
              category TEXT NOT NULL,
              severity TEXT NOT NULL,
              occurred_at_utc TEXT NOT NULL,
              correlation_id TEXT NOT NULL,
              retryable INTEGER NOT NULL CHECK (retryable IN (0, 1)),
              message_key TEXT NOT NULL,
              safe_explanation TEXT NOT NULL,
              recommended_action TEXT NOT NULL
            )
          ''');
          await database.execute('''
            CREATE INDEX local_diagnostic_events_recent
            ON local_diagnostic_events(id DESC)
          ''');
          await database.insert('local_diagnostic_events', {
            'code': 'HOST_UNREACHABLE',
            'component': 'host.connection',
            'category': 'network_tls',
            'severity': 'ERROR',
            'occurred_at_utc': '2026-10-29T18:00:00.000Z',
            'correlation_id': 'cor_0123456789abcdef0123456789abcdef',
            'retryable': 1,
            'message_key': 'native.diagnostics.host_unreachable',
            'safe_explanation': 'Host is not reachable from this device.',
            'recommended_action': 'Check the network address and retry.',
          });
        },
      ),
    );
    await legacy.close();

    final upgraded = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final events = await upgraded.recent();
      expect(events, hasLength(1));
      expect(events.single.code, 'HOST_UNREACHABLE');
      expect(events.single.protectedFailureType, isNull);

      await upgraded.record(
        _input(
          protectedFailureType: 'HostSetupException',
          protectedFailureSource: 'HostSetupCoordinator.run',
        ),
      );
      expect(
        (await upgraded.recent()).first.protectedFailureType,
        'HostSetupException',
      );
    } finally {
      await upgraded.close();
    }
  });

  test('persists and exports every stable diagnostic category', () async {
    final categories = ManagementDiagnosticCategory.values;
    for (final category in categories) {
      await store.record(
        LocalDiagnosticInput(
          code: 'DIAGNOSTIC_${category.name.toUpperCase()}',
          component: 'test.${category.wireValue}',
          category: category,
          severity: ManagementDiagnosticSeverity.error,
          retryable: false,
          messageKey: 'native.diagnostics.test_failure',
          safeExplanation: 'A representative ${category.wireValue} failure.',
          recommendedAction: 'Review the relevant diagnostics and retry.',
        ),
      );
    }

    final events = await store.recent(limit: categories.length);
    final restoredCategories = events.map((event) => event.category).toSet();
    expect(restoredCategories, hasLength(categories.length));
    expect(restoredCategories, containsAll(categories));

    final exported =
        jsonDecode(await store.exportJson(limit: categories.length))
            as Map<String, dynamic>;
    final exportedEvents = (exported['events'] as List).cast<Map>();
    final exportedCategories = exportedEvents
        .map((event) => event['category'])
        .toSet();
    expect(exportedCategories, hasLength(categories.length));
    expect(
      exportedCategories,
      containsAll(categories.map((value) => value.wireValue)),
    );
    expect(
      exportedEvents.every((event) => !event.containsKey('technicalDetails')),
      isTrue,
    );
  });

  test('retention and UTF-8 event and export limits are enforced', () async {
    for (var index = 0; index < localDiagnosticsRetentionLimit + 1; index++) {
      await store.record(
        _input(
          code: 'DIAGNOSTIC_${index.toString().padLeft(3, '0')}',
          correlationId: 'cor_${index.toRadixString(16).padLeft(32, '0')}',
          safeExplanation: '😀' * 600,
          recommendedAction: 'Retry the local operation.',
        ),
      );
    }

    final retained = await store.recent(limit: localDiagnosticsRetentionLimit);
    expect(retained, hasLength(localDiagnosticsRetentionLimit));
    expect(retained.first.code, 'DIAGNOSTIC_500');
    expect(retained.last.code, 'DIAGNOSTIC_001');
    expect(
      utf8.encode(retained.first.safeExplanation).length,
      lessThanOrEqualTo(localDiagnosticTextUtf8ByteLimit),
    );
    await expectLater(
      store.recent(limit: localDiagnosticsRetentionLimit + 1),
      throwsArgumentError,
    );
    await expectLater(store.exportJson(limit: 0), throwsArgumentError);
    await expectLater(
      store.exportJson(limit: localDiagnosticsExportLimit + 1),
      throwsArgumentError,
    );
    final export = await store.exportJson(limit: localDiagnosticsExportLimit);
    expect(
      utf8.encode(export).length,
      lessThanOrEqualTo(localDiagnosticsMaxExportBytes),
    );
    expect(
      ((jsonDecode(export) as Map<String, dynamic>)['events'] as List),
      hasLength(localDiagnosticsExportLimit),
    );
  });

  test(
    'failed retention pruning rolls its inserted event back atomically',
    () async {
      for (var index = 0; index < localDiagnosticsRetentionLimit; index++) {
        await store.record(
          _input(
            code: 'DIAGNOSTIC_${index.toString().padLeft(3, '0')}',
            correlationId: 'cor_${index.toRadixString(16).padLeft(32, '0')}',
          ),
        );
      }
      final triggerDb = await databaseFactoryFfi.openDatabase(
        diagnosticsPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await triggerDb.execute('''
        CREATE TRIGGER fail_diagnostic_prune
        BEFORE DELETE ON local_diagnostic_events
        BEGIN SELECT RAISE(ABORT, 'diagnostic prune fixture failure'); END
      ''');
      } finally {
        await triggerDb.close();
      }

      await expectLater(
        store.record(_input(code: 'DIAGNOSTIC_500')),
        throwsException,
      );
      final afterFailure = await store.recent(
        limit: localDiagnosticsRetentionLimit,
      );
      expect(afterFailure, hasLength(localDiagnosticsRetentionLimit));
      expect(afterFailure.first.code, 'DIAGNOSTIC_499');
      expect(afterFailure.last.code, 'DIAGNOSTIC_000');

      final dropTriggerDb = await databaseFactoryFfi.openDatabase(
        diagnosticsPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await dropTriggerDb.execute('DROP TRIGGER fail_diagnostic_prune');
      } finally {
        await dropTriggerDb.close();
      }
      await store.record(_input(code: 'DIAGNOSTIC_LAST'));
      final afterRecovery = await store.recent(
        limit: localDiagnosticsRetentionLimit,
      );
      expect(afterRecovery, hasLength(localDiagnosticsRetentionLimit));
      expect(afterRecovery.first.code, 'DIAGNOSTIC_LAST');
      expect(afterRecovery.last.code, 'DIAGNOSTIC_001');
    },
  );

  testWidgets('diagnostics center loads and exports without Host credentials', (
    tester,
  ) async {
    final event = _event();
    final source = _MemoryDiagnosticSource(event);
    String? exported;
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticsCenterPage(
          store: source,
          exportHandler: (json) async => exported = json,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HOST_UNREACHABLE'), findsOneWidget);
    expect(
      find.text('Host is not reachable from this device.'),
      findsOneWidget,
    );
    expect(
      find.text('Reference: cor_0123456789abcdef0123456789abcdef'),
      findsOneWidget,
    );

    await tester.tap(find.text('Copy sanitized export'));
    await tester.pumpAndSettle();
    expect(exported, isNotNull);
    expect(exported, contains('HOST_UNREACHABLE'));
    expect(find.text('Sanitized diagnostics copied.'), findsOneWidget);
  });

  testWidgets(
    'offline diagnostics center displays and exports a SQLite event',
    (tester) async {
      final persisted = await tester.runAsync(() async {
        final event = await store.record(_input());
        final records = await store.recent();
        expect(records.single.correlationId, event.correlationId);
        return records.single;
      });
      expect(persisted, isNotNull);
      String? exported;
      final source = _MemoryDiagnosticSource(persisted!);
      await tester.pumpWidget(
        MaterialApp(
          home: DiagnosticsCenterPage(
            // Load from SQLite before entering the widget-test frame. Flutter's
            // fake-async frame scheduler cannot drive sqflite FFI I/O started
            // during build; the page receives the persisted local event through
            // the same DiagnosticEventSource contract used by the real store.
            store: source,
            exportHandler: (json) async => exported = json,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('HOST_UNREACHABLE'), findsOneWidget);
      expect(find.text(persisted.severity.wireValue), findsOneWidget);
      expect(
        find.textContaining(persisted.occurredAtUtc.toIso8601String()),
        findsOneWidget,
      );
      expect(
        find.text('Host is not reachable from this device.'),
        findsOneWidget,
      );
      expect(find.text('Check the network address and retry.'), findsOneWidget);
      expect(
        find.text('Reference: ${persisted.correlationId}'),
        findsOneWidget,
      );
      expect(source.recentCalls, 1);
      await tester.tap(find.byTooltip('Refresh diagnostics'));
      await tester.pumpAndSettle();
      expect(source.recentCalls, 2);
      expect(find.text('HOST_UNREACHABLE'), findsOneWidget);
      await tester.tap(find.text('Copy sanitized export'));
      await tester.pumpAndSettle();
      expect(exported, isNotNull);
      expect(exported, contains(persisted.correlationId));
      final envelope = jsonDecode(exported!) as Map<String, dynamic>;
      expect(envelope['hostDiagnosticsStatus'], 'not_configured');
      expect(envelope['events'], hasLength(1));
      expect(utf8.encode(exported!).length, lessThanOrEqualTo(1024 * 1024));
      expect(find.text('Sanitized diagnostics copied.'), findsOneWidget);
    },
  );
}

class _MemoryDiagnosticSource implements DiagnosticEventSource {
  _MemoryDiagnosticSource(this.event);

  final ManagementDiagnosticEvent event;
  int recentCalls = 0;

  @override
  Future<ManagementDiagnosticEvent> record(LocalDiagnosticInput input) async =>
      ManagementDiagnosticEvent(
        code: input.code,
        component: input.component,
        category: input.category,
        severity: input.severity,
        occurredAtUtc: input.occurredAtUtc ?? DateTime.now().toUtc(),
        correlationId: input.correlationId ?? newLocalCorrelationId(),
        retryable: input.retryable,
        messageKey: input.messageKey,
        safeExplanation: input.safeExplanation,
        recommendedAction: input.recommendedAction,
      );

  @override
  Future<List<ManagementDiagnosticEvent>> recent({int limit = 100}) async {
    recentCalls++;
    return [event];
  }

  @override
  Future<String> exportJson({int limit = 100}) async => jsonEncode({
    'events': [event.toJson()],
  });
}

ManagementDiagnosticEvent _event() => ManagementDiagnosticEvent(
  code: 'HOST_UNREACHABLE',
  component: 'host.connection',
  category: ManagementDiagnosticCategory.networkTls,
  severity: ManagementDiagnosticSeverity.error,
  occurredAtUtc: DateTime.utc(2026, 10, 29, 18),
  correlationId: 'cor_0123456789abcdef0123456789abcdef',
  retryable: true,
  messageKey: 'native.diagnostics.host_unreachable',
  safeExplanation: 'Host is not reachable from this device.',
  recommendedAction: 'Check the network address and retry.',
);

LocalDiagnosticInput _input({
  String code = 'HOST_UNREACHABLE',
  String correlationId = 'cor_0123456789abcdef0123456789abcdef',
  String safeExplanation = 'Host is not reachable from this device.',
  String recommendedAction = 'Check the network address and retry.',
  String? protectedTechnicalCode,
  String? protectedFailureType,
  String? protectedFailureSource,
}) => LocalDiagnosticInput(
  code: code,
  component: 'host.connection',
  category: ManagementDiagnosticCategory.networkTls,
  severity: ManagementDiagnosticSeverity.error,
  occurredAtUtc: DateTime.utc(2026, 10, 29, 18),
  correlationId: correlationId,
  retryable: true,
  messageKey: 'native.diagnostics.host_unreachable',
  safeExplanation: safeExplanation,
  recommendedAction: recommendedAction,
  protectedTechnicalCode: protectedTechnicalCode,
  protectedFailureType: protectedFailureType,
  protectedFailureSource: protectedFailureSource,
);
