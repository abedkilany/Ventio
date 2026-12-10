// S093 integrated queue, publication, retry, and retention source cases.
// NOT_RUN under D-FINAL16-012. Narrow test-only fault injection covers
// retryable publication errors, attempt exhaustion and best-effort retention.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/stage093_report_schedule_policy.dart';
import 'package:ventio_native_client/src/jobs/local_job_queue.dart';
import 'package:ventio_native_client/src/jobs/stage079_local_schedule.dart';

const _moduleId = 'com.example.stage093_schedule';
const _username = 'stage093.schedule.owner';
const _password = 'Stage093-schedule-owner-2026!';
const _scope = RecordScope(
  organizationId: 'stage093-org',
  companyId: 'stage093-company',
  branchId: 'stage093-branch',
);
const _publisherChannel = MethodChannel('ventio/stage089_no_replace_publisher');

class _FixturePathProvider extends PathProviderPlatform {
  _FixturePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

// flutter test does not load the Windows runner's custom method channel.
// Bridge only the test channel to the actual no-replace Win32 operation;
// the product's staging, authorization, retry and recovery remain unchanged.
Future<Object?> _publishFixtureFile(
  MethodCall call,
  Directory documents,
) async {
  if (call.method != 'moveFileNoReplace') {
    throw MissingPluginException(call.method);
  }
  final arguments = Map<Object?, Object?>.from(call.arguments as Map);
  final source = arguments['sourcePath']! as String;
  final destination = arguments['destinationPath']! as String;
  // Match the production target's canonical documents directory. Windows
  // temporary paths may contain a short-name alias (8.3) before resolution.
  final root = p.normalize(p.absolute(await documents.resolveSymbolicLinks()));
  if (!p.isWithin(root, p.normalize(p.absolute(source))) ||
      !p.isWithin(root, p.normalize(p.absolute(destination)))) {
    throw PlatformException(code: 'invalid_path');
  }
  final kernel = DynamicLibrary.open('kernel32.dll');
  final move = kernel
      .lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
        int Function(Pointer<Utf16>, Pointer<Utf16>)
      >('MoveFileW');
  final lastError = kernel.lookupFunction<Uint32 Function(), int Function()>(
    'GetLastError',
  );
  final from = source.toNativeUtf16();
  final to = destination.toNativeUtf16();
  try {
    if (move(from, to) != 0) return true;
    final code = lastError();
    throw PlatformException(
      code: code == 80 || code == 183 ? 'destination_exists' : 'move_failed',
      message: 'Fixture MoveFileW failed: $code',
    );
  } finally {
    malloc.free(from);
    malloc.free(to);
  }
}

Map<String, dynamic> _docType() => {
  'name': 'Invoice',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Invoice',
  'labelKey': 'extension.com_example_stage093_schedule.invoice.name',
  'permissions': {
    'read': 'extension.com_example_stage093_schedule.invoice.read',
    'create': 'extension.com_example_stage093_schedule.invoice.create',
    'update': 'extension.com_example_stage093_schedule.invoice.update',
  },
  'operations': ['read', 'create', 'update'],
  'fields': [
    {
      'name': 'customer',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Customer',
      'labelKey': 'extension.com_example_stage093_schedule.invoice.customer',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_stage093_schedule.invoice.amount',
    },
  ],
  'ui': {
    'listColumns': ['customer', 'amount'],
    'formFields': ['customer', 'amount'],
    'detailFields': ['customer', 'amount'],
  },
};

Map<String, dynamic> _summaryReport() => {
  'id': 'invoice_summary',
  'docType': 'Invoice',
  'label': 'Invoice summary',
  'labelKey': 'extension.com_example_stage093_schedule.report.invoice_summary',
  'filters': <String>[],
  'groupBy': 'customer',
  'sortBy': 'customer',
  'descending': false,
  'aggregates': [
    {
      'id': 'invoice_count',
      'operation': 'count',
      'label': 'Invoice count',
      'labelKey':
          'extension.com_example_stage093_schedule.report.invoice_count',
    },
    {
      'id': 'amount_sum',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Amount sum',
      'labelKey': 'extension.com_example_stage093_schedule.report.amount_sum',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PathProviderPlatform previousPathProvider;
  late Directory temporary;
  late Directory documents;
  late String databasePath;
  late LocalExtensionStore store;
  late DateTime now;
  Stage093EffectTestHook? effectHook;
  int publisherCalls = 0;
  Object? publisherFailure;

  setUpAll(sqfliteFfiInit);

  Future<LocalExtensionStore> openStore() => LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: databasePath,
    clock: () => now,
    singleInstance: false,
    stage093EffectTestHook: effectHook,
  );

  Future<void> reopenAsOwner() async {
    store = await openStore();
    expect(
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      ),
      isNotNull,
    );
  }

  Future<void> installReportFixture() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S093 schedule fixture',
      description: 'Synthetic scheduled report test source.',
    );
    await store.saveDocType(_docType());
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _summaryReport(),
    );
    final package = await store.exportLocalPackage(_moduleId);
    await store.remove(_moduleId);
    await store.installLocalPackage(package);
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Invoice',
      scope: _scope,
      recordId: 'invoice-1',
      values: const {'customer': 'Acme', 'amount': 4},
    );
  }

  Stage093ReportScheduleRequest request({
    String format = 'csv',
    String reportVersion = '0.1.0',
    int retentionDays = 90,
    String profile = stage093DocumentsReportsProfile,
  }) => Stage093ReportScheduleRequest(
    moduleId: _moduleId,
    reportId: 'invoice_summary',
    reportVersion: reportVersion,
    outputFormat: format,
    destinationProfileId: profile,
    scope: _scope,
    filters: const {},
    retentionDays: retentionDays,
  );

  Future<String> createSchedule({
    required String prefix,
    String format = 'csv',
    String? reportVersion,
    int retentionDays = 90,
    int? intervalDays,
    int maximumOccurrences = 1,
  }) async => store.reportSchedules.create(
    request: request(
      format: format,
      reportVersion:
          reportVersion ?? (await store.getExtension(_moduleId))!.version,
      retentionDays: retentionDays,
    ),
    idempotencyPrefix: prefix,
    timeZoneId: 'UTC',
    firstOccurrenceLocal: DateTime(2026, 12, 1, 10),
    missedRunPolicy: LocalReportMissedRunPolicy.runOnce,
    intervalDays: intervalDays,
    maximumOccurrences: maximumOccurrences,
  );

  Future<List<File>> outputFiles() async {
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}Ventio${Platform.pathSeparator}Reports',
    );
    if (!await directory.exists()) return const [];
    return directory
        .list()
        .where((entity) => entity is File)
        .cast<File>()
        .toList();
  }

  Future<Map<String, Object?>?> readEffect(String eventId) async {
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await database.query(
        'stage093_scheduled_report_effects',
        where: 'event_id = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      return rows.isEmpty ? null : rows.single;
    } finally {
      await database.close();
    }
  }

  setUp(() async {
    final allocated = await Directory.systemTemp.createTemp('stage093_effect_');
    temporary = Directory(await allocated.resolveSymbolicLinks());
    documents = Directory(
      '${temporary.path}${Platform.pathSeparator}documents',
    );
    await documents.create();
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    now = DateTime.utc(2026, 12, 1, 11);
    effectHook = null;
    publisherCalls = 0;
    publisherFailure = null;
    previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FixturePathProvider(documents.path);
    if (Platform.isWindows) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_publisherChannel, (call) async {
            publisherCalls++;
            try {
              return await _publishFixtureFile(call, documents);
            } on Object catch (error) {
              publisherFailure = error;
              rethrow;
            }
          });
    }
    store = await openStore();
    await store.createLocalWorkspace(
      workspaceName: 'S093 schedule workspace',
      ownerDisplayName: 'Schedule Owner',
      username: _username,
      password: _password,
    );
    await installReportFixture();
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    PathProviderPlatform.instance = previousPathProvider;
    if (Platform.isWindows) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_publisherChannel, null);
    }
    if (await temporary.exists()) await temporary.delete(recursive: true);
  });

  test(
    'typed occurrence payload rejects raw paths and unsupported formats',
    () {
      final valid = request().toPayload();
      expect(valid, isNot(contains('userId')));
      expect(valid, isNot(contains('destinationPath')));
      expect(
        () => request(profile: '/tmp/private.csv'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => Stage093ReportScheduleRequest.fromPayload({
          ...valid,
          'destinationPath': '/tmp/private.csv',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => Stage093ReportScheduleRequest(
          moduleId: _moduleId,
          reportId: 'invoice_summary',
          reportVersion: '0.1.0',
          outputFormat: 'html',
          destinationProfileId: stage093DocumentsReportsProfile,
          scope: _scope,
          filters: const {},
          retentionDays: 90,
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  for (final format in const ['csv', 'pdf']) {
    test(
      '$format occurrence output recovers from the queue commit across restart',
      () async {
        await createSchedule(prefix: 'restart-$format', format: format);
        expect(await store.schedules.enqueueDue(), 1);
        expect(await store.schedules.enqueueDue(), 0);
        final jobs = await store.listLocalJobs(limit: 10);
        expect(jobs, hasLength(1));
        expect(jobs.single.jobType, stage093ReportScheduleJobType);
        expect(jobs.single.payload['destinationPath'], isNull);
        expect(
          jobs.single.payload['destinationProfileId'],
          stage093DocumentsReportsProfile,
        );
        expect(jobs.single.idempotencyKey, jobs.single.payload['eventId']);

        // The queue transaction records the occurrence effect; closing here
        // models interruption before the filesystem publication phase.
        expect(await store.runLocalJobsForeground(maxJobs: 1), [
          LocalJobRunResult.completed,
        ]);
        expect(await outputFiles(), isEmpty);
        await store.close();
        await reopenAsOwner();

        await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
        final published = await outputFiles();
        final effect = await readEffect(
          jobs.single.payload['eventId']! as String,
        );
        expect(
          published,
          hasLength(1),
          reason:
              'Effect state: ${effect?['state']}; '
              'error: ${effect?['last_error_code']}; '
              'Windows publisher calls: $publisherCalls; '
              'fixture publisher failure: $publisherFailure',
        );
        expect(effect?['state'], 'COMPLETED');
        expect(published.single.path, endsWith('.$format'));
        final bytes = await published.single.readAsBytes();
        if (format == 'csv') {
          expect(String.fromCharCodes(bytes), contains('Acme'));
          expect(String.fromCharCodes(bytes), contains('4'));
        } else {
          expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        }
        expect(
          (await store.listLocalJobs(limit: 10)).single.status,
          LocalJobStatus.completed,
        );
        await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
        expect(await outputFiles(), hasLength(1));
      },
    );
  }

  test(
    'session revocation blocks queued execution until the same owner reauthenticates',
    () async {
      await createSchedule(prefix: 'session-revocation');
      await store.schedules.enqueueDue();
      store.signOutLocalOwner();
      await expectLater(
        store.runLocalJobsForeground(maxJobs: 1),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_IDENTITY_REQUIRED',
          ),
        ),
      );

      expect(
        await store.authenticateLocalOwner(
          username: _username,
          password: _password,
        ),
        isNotNull,
      );
      expect(await store.runLocalJobsForeground(maxJobs: 1), [
        LocalJobRunResult.completed,
      ]);
      expect(await outputFiles(), isEmpty);
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect(await outputFiles(), hasLength(1));
    },
  );

  test(
    'revoked report-read permission blocks an already durable effect',
    () async {
      final member = await store.createLocalUser(
        username: 'stage093-schedule-reader',
        displayName: 'Scheduled Report Reader',
        password: 'Stage093-schedule-reader-2026!',
      );
      final role = await store.createLocalRole(name: 'S093 Report Schedulers');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in const [
        'platform.extensions.read',
        'platform.records.read',
        'platform.records.update',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage093-schedule-reader',
          password: 'Stage093-schedule-reader-2026!',
        ),
        isNotNull,
      );
      await createSchedule(prefix: 'revoked-report-read');
      expect(await store.schedules.enqueueDue(), 1);
      expect(await store.runLocalJobsForeground(maxJobs: 1), [
        LocalJobRunResult.completed,
      ]);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      expect((await readEffect(eventId))?['state'], 'PENDING');

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await store.removeLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage093-schedule-reader',
        password: 'Stage093-schedule-reader-2026!',
      );

      await expectLater(
        store.dispatchDueLocalSchedulesForeground(maxJobs: 1),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await outputFiles(), isEmpty);
      expect((await readEffect(eventId))?['state'], 'FAILED');
      expect(
        (await readEffect(eventId))?['last_error_code'],
        'SCHEDULE_REPORT_AUTHORIZATION_FAILED',
      );
    },
  );

  test('cancelled queued occurrence has no publication effect', () async {
    await createSchedule(prefix: 'cancel-before-effect');
    expect(await store.schedules.enqueueDue(), 1);
    final job = (await store.listLocalJobs(limit: 10)).single;

    expect(await store.cancelLocalJob(job.id), isTrue);
    expect(await store.listLocalJobs(limit: 10), hasLength(1));
    expect(
      (await store.listLocalJobs(limit: 10)).single.status,
      LocalJobStatus.cancelled,
    );
    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    expect(await outputFiles(), isEmpty);
    expect(await readEffect(job.payload['eventId']! as String), isNull);
  });

  test('due scheduling emits one occurrence per due boundary', () async {
    await createSchedule(
      prefix: 'due-boundaries',
      intervalDays: 1,
      maximumOccurrences: 2,
    );

    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    expect(await outputFiles(), hasLength(1));
    expect(await store.schedules.enqueueDue(), 0);
    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    expect(await outputFiles(), hasLength(1));

    now = DateTime.utc(2026, 12, 2, 11);
    await store.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
    expect(await store.schedules.enqueueDue(), 1);
    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    expect(await outputFiles(), hasLength(2));
    expect((await store.schedules.listOwned()).single.enqueuedOccurrences, 2);
  });

  test(
    'concurrent store dispatches claim and publish one occurrence once',
    () async {
      await createSchedule(prefix: 'parallel-claim');
      final otherStore = await openStore();
      expect(
        await otherStore.authenticateLocalOwner(
          username: _username,
          password: _password,
        ),
        isNotNull,
      );

      try {
        final results = await Future.wait([
          store.dispatchDueLocalSchedulesForeground(maxJobs: 1),
          otherStore.dispatchDueLocalSchedulesForeground(maxJobs: 1),
        ]);

        expect(
          results
              .expand((batch) => batch)
              .where((result) => result == LocalJobRunResult.completed),
          hasLength(1),
        );
        expect(await outputFiles(), hasLength(1));
        await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
        expect(await outputFiles(), hasLength(1));
      } finally {
        otherStore.signOutLocalOwner();
        await otherStore.close();
      }
    },
  );

  test(
    'pending effect retry waits for its persisted next-attempt time',
    () async {
      await createSchedule(prefix: 'effect-retry-due-time');
      expect(await store.schedules.enqueueDue(), 1);
      expect(await store.runLocalJobsForeground(maxJobs: 1), [
        LocalJobRunResult.completed,
      ]);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final retryAt = now.add(const Duration(seconds: 30));
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await database.update(
          'stage093_scheduled_report_effects',
          {
            'attempt_count': 1,
            'next_attempt_at_utc': retryAt.toIso8601String(),
          },
          where: 'event_id = ?',
          whereArgs: [eventId],
        );
      } finally {
        await database.close();
      }

      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect(await outputFiles(), isEmpty);
      expect((await readEffect(eventId))?['state'], 'PENDING');
      now = retryAt.subtract(const Duration(seconds: 1));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect(await outputFiles(), isEmpty);

      now = retryAt;
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect((await readEffect(eventId))?['state'], 'COMPLETED');
      expect(await outputFiles(), hasLength(1));
    },
  );

  test(
    'transient publication failure retries at the persisted backoff',
    () async {
      var failedOnce = false;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.beforePublish && !failedOnce) {
          failedOnce = true;
          throw const FileSystemException(
            'injected transient publication failure',
          );
        }
      };
      await store.close();
      await reopenAsOwner();
      await createSchedule(prefix: 'effect-transient-publish-failure');
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final retryAt = now.add(const Duration(seconds: 30));
      expect((await readEffect(eventId))?['state'], 'PUBLISHING');
      expect((await readEffect(eventId))?['attempt_count'], 1);
      expect(await outputFiles(), isEmpty);

      now = retryAt.subtract(const Duration(seconds: 1));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect((await readEffect(eventId))?['state'], 'PUBLISHING');
      expect(await outputFiles(), isEmpty);
      now = retryAt;
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect((await readEffect(eventId))?['state'], 'COMPLETED');
      expect((await readEffect(eventId))?['attempt_count'], 1);
      expect(await outputFiles(), hasLength(1));
    },
  );

  test(
    'retry rejects a report whose authorized source changed after staging',
    () async {
      var failedOnce = false;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.beforePublish && !failedOnce) {
          failedOnce = true;
          throw const FileSystemException(
            'injected transient publication failure',
          );
        }
      };
      await store.close();
      await reopenAsOwner();
      await createSchedule(prefix: 'source-changed-after-staging');
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      expect((await readEffect(eventId))?['state'], 'PUBLISHING');
      expect(await outputFiles(), isEmpty);

      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: 'invoice-1',
        scope: _scope,
        expectedRevision: 1,
        values: const {'customer': 'Changed after staging', 'amount': 4},
      );
      now = now.add(const Duration(seconds: 30));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);

      expect((await readEffect(eventId))?['state'], 'FAILED');
      expect(
        (await readEffect(eventId))?['last_error_code'],
        'SCHEDULE_REPORT_SOURCE_CHANGED',
      );
      expect(await outputFiles(), isEmpty);
    },
  );

  test(
    'retry after publication but before acknowledgement recognizes existing output',
    () async {
      var interruptedOnce = false;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.afterPublishBeforeAck &&
            !interruptedOnce) {
          interruptedOnce = true;
          throw const FileSystemException(
            'injected acknowledgement interruption',
          );
        }
      };
      await store.close();
      await reopenAsOwner();
      await createSchedule(prefix: 'effect-published-before-ack');
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final published = (await outputFiles()).single;
      final originalBytes = await published.readAsBytes();
      final pending = await readEffect(eventId);
      expect(pending?['state'], 'PUBLISHING');
      expect(pending?['attempt_count'], 1);

      await store.close();
      await reopenAsOwner();
      now = now.add(const Duration(seconds: 29));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect((await readEffect(eventId))?['state'], 'PUBLISHING');
      now = now.add(const Duration(seconds: 1));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect((await readEffect(eventId))?['state'], 'COMPLETED');
      expect(await outputFiles(), hasLength(1));
      expect(await published.readAsBytes(), originalBytes);
    },
  );

  test(
    'PDF publication before acknowledgement recovers the identical output after restart',
    () async {
      var interruptedOnce = false;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.afterPublishBeforeAck &&
            !interruptedOnce) {
          interruptedOnce = true;
          throw const FileSystemException(
            'injected PDF acknowledgement interruption',
          );
        }
      };
      await store.close();
      await reopenAsOwner();
      await createSchedule(prefix: 'pdf-published-before-ack', format: 'pdf');
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final published = (await outputFiles()).single;
      final originalBytes = await published.readAsBytes();
      expect((await readEffect(eventId))?['state'], 'PUBLISHING');

      await store.close();
      await reopenAsOwner();
      now = now.add(const Duration(seconds: 30));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);

      expect((await readEffect(eventId))?['state'], 'COMPLETED');
      expect(await outputFiles(), hasLength(1));
      expect(await published.readAsBytes(), originalBytes);
    },
  );

  test(
    'an expired claimant cannot publish or acknowledge over a recovered claim',
    () async {
      final oldClaimEnteredPublish = Completer<void>();
      final releaseOldClaim = Completer<void>();
      var pauseFirstClaim = true;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.beforePublish && pauseFirstClaim) {
          pauseFirstClaim = false;
          oldClaimEnteredPublish.complete();
          await releaseOldClaim.future;
        }
      };
      await store.close();
      await reopenAsOwner();
      await createSchedule(prefix: 'stale-claim-fencing');
      final oldRun = store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      LocalExtensionStore? newerStore;
      try {
        await oldClaimEnteredPublish.future;
        final contender = await openStore();
        newerStore = contender;
        expect(
          await contender.authenticateLocalOwner(
            username: _username,
            password: _password,
          ),
          isNotNull,
        );
        now = now.add(const Duration(minutes: 11));
        await contender.dispatchDueLocalSchedulesForeground(maxJobs: 1);
        expect(await outputFiles(), hasLength(1));
        final recoveredJob = (await store.listLocalJobs(limit: 10)).single;
        final recovered = await readEffect(
          recoveredJob.payload['eventId']! as String,
        );
        expect(recovered?['state'], 'COMPLETED');

        now = now.add(const Duration(seconds: 1));
        releaseOldClaim.complete();
        await oldRun;
        expect(await outputFiles(), hasLength(1));
        final job = (await store.listLocalJobs(limit: 10)).single;
        final afterStaleClaim = await readEffect(
          job.payload['eventId']! as String,
        );
        expect(afterStaleClaim?['state'], 'COMPLETED');
        expect(
          afterStaleClaim?['updated_at_utc'],
          recovered?['updated_at_utc'],
        );
        expect(afterStaleClaim?['attempt_count'], recovered?['attempt_count']);
      } finally {
        if (!releaseOldClaim.isCompleted) releaseOldClaim.complete();
        await oldRun;
        newerStore?.signOutLocalOwner();
        await newerStore?.close();
      }
    },
  );

  test('retryable publication failure exhausts on the fifth attempt', () async {
    effectHook = (point, _) async {
      if (point == Stage093EffectTestPoint.beforePublish) {
        throw const FileSystemException(
          'injected transient publication failure',
        );
      }
    };
    await store.close();
    await reopenAsOwner();
    await createSchedule(prefix: 'effect-retry-exhaustion');
    await store.schedules.enqueueDue();
    await store.runLocalJobsForeground(maxJobs: 1);
    final job = (await store.listLocalJobs(limit: 10)).single;
    final eventId = job.payload['eventId']! as String;
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await database.update(
        'stage093_scheduled_report_effects',
        {'attempt_count': 4},
        where: 'event_id = ?',
        whereArgs: [eventId],
      );
    } finally {
      await database.close();
    }

    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    final effect = await readEffect(eventId);
    expect(effect?['state'], 'FAILED');
    expect(effect?['attempt_count'], 5);
    expect(effect?['last_error_code'], 'SCHEDULE_REPORT_FAILED');
    expect(await outputFiles(), isEmpty);
  });

  test('retention cleanup failure preserves the completed output', () async {
    effectHook = (point, _) async {
      if (point == Stage093EffectTestPoint.beforeRetentionCleanup) {
        throw const FileSystemException('injected retention cleanup failure');
      }
    };
    await store.close();
    await reopenAsOwner();
    await createSchedule(prefix: 'effect-retention-failure');
    await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
    final job = (await store.listLocalJobs(limit: 10)).single;
    final eventId = job.payload['eventId']! as String;
    expect((await readEffect(eventId))?['state'], 'COMPLETED');
    expect(await outputFiles(), hasLength(1));
  });

  test(
    'cancelling a recurring schedule before publication stops its queued effect',
    () async {
      late String scheduleId;
      effectHook = (point, _) async {
        if (point == Stage093EffectTestPoint.beforePublish) {
          await store.schedules.cancel(scheduleId);
        }
      };
      await store.close();
      await reopenAsOwner();
      scheduleId = await createSchedule(
        prefix: 'cancel-pending-effect',
        intervalDays: 1,
        maximumOccurrences: 2,
      );
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final effect = await readEffect(eventId);
      expect(effect?['state'], 'FAILED');
      expect(effect?['last_error_code'], 'SCHEDULE_REPORT_CANCELLED');
      expect(await outputFiles(), isEmpty);
    },
  );

  test(
    'pausing stops future enqueue but permits an already-issued occurrence',
    () async {
      final scheduleId = await createSchedule(
        prefix: 'pause-issued-occurrence',
        intervalDays: 1,
        maximumOccurrences: 2,
      );
      expect(await store.schedules.enqueueDue(), 1);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;

      await store.schedules.pause(scheduleId);
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);

      expect((await readEffect(eventId))?['state'], 'COMPLETED');
      expect(await outputFiles(), hasLength(1));
      now = DateTime.utc(2026, 12, 2, 11);
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      expect(await store.schedules.enqueueDue(), 0);
      expect(
        (await store.schedules.listOwned()).single.state,
        LocalScheduleState.paused,
      );
    },
  );

  test(
    'destination collision is terminal and preserves the colliding file',
    () async {
      final scheduleId = await createSchedule(prefix: 'terminal-collision');
      final eventId =
          '$scheduleId:${DateTime.utc(2026, 12, 1, 10).toIso8601String()}';
      final eventDigest = sha256.convert(utf8.encode(eventId)).toString();
      final reports = Directory(
        '${documents.path}${Platform.pathSeparator}Ventio${Platform.pathSeparator}Reports',
      );
      await reports.create(recursive: true);
      final collision = File('${reports.path}/scheduled-$eventDigest.csv');
      await collision.writeAsString('preserve this collision');

      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect(await collision.readAsString(), 'preserve this collision');
      expect(await outputFiles(), hasLength(1));
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      expect(await collision.readAsString(), 'preserve this collision');
      expect(await outputFiles(), hasLength(1));
      expect(
        (await store.listLocalJobs(limit: 10)).single.status,
        LocalJobStatus.completed,
      );
    },
  );

  test(
    'exhausted effect attempts become terminal on a destination collision',
    () async {
      await createSchedule(prefix: 'effect-exhaustion');
      expect(await store.schedules.enqueueDue(), 1);
      expect(await store.runLocalJobsForeground(maxJobs: 1), [
        LocalJobRunResult.completed,
      ]);
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;
      final eventDigest = sha256.convert(utf8.encode(eventId)).toString();
      final reports = Directory(
        '${documents.path}${Platform.pathSeparator}Ventio${Platform.pathSeparator}Reports',
      );
      await reports.create(recursive: true);
      final collision = File('${reports.path}/scheduled-$eventDigest.csv');
      await collision.writeAsString('preserve after exhaustion');
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await database.update(
          'stage093_scheduled_report_effects',
          {'attempt_count': 4},
          where: 'event_id = ?',
          whereArgs: [eventId],
        );
      } finally {
        await database.close();
      }

      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final effect = await readEffect(eventId);
      expect(effect?['state'], 'FAILED');
      expect(effect?['attempt_count'], 5);
      expect(effect?['last_error_code'], 'SCHEDULE_REPORT_OUTPUT_CONFLICT');
      expect(await collision.readAsString(), 'preserve after exhaustion');
      expect(await outputFiles(), hasLength(1));
      expect((await store.schedules.listOwned()), hasLength(1));
    },
  );

  test(
    'published output completes after recovery from a stale publishing claim',
    () async {
      await createSchedule(prefix: 'recover-published-output');
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final published = (await outputFiles()).single;
      final originalBytes = await published.readAsBytes();
      final job = (await store.listLocalJobs(limit: 10)).single;
      final eventId = job.payload['eventId']! as String;

      await store.close();
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await database.update(
          'stage093_scheduled_report_effects',
          {
            'state': 'PUBLISHING',
            'claim_at_utc': now
                .subtract(const Duration(minutes: 11))
                .toIso8601String(),
          },
          where: 'event_id = ?',
          whereArgs: [eventId],
        );
      } finally {
        await database.close();
      }
      await reopenAsOwner();

      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final effect = await readEffect(eventId);
      expect(effect?['state'], 'COMPLETED');
      expect(await outputFiles(), hasLength(1));
      expect(await published.readAsBytes(), originalBytes);
    },
  );

  test(
    'changed report version fails the occurrence before any output is owned',
    () async {
      await createSchedule(prefix: 'version-change');
      await store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'S093 schedule fixture',
        description: 'Changed report version fixture.',
        version: '0.2.0',
      );
      await store.schedules.enqueueDue();

      final results = await store.runLocalJobsForeground(maxJobs: 1);
      expect(results, [LocalJobRunResult.retryScheduled]);
      final job = (await store.listLocalJobs(limit: 10)).single;
      expect(job.lastErrorCode, 'SCHEDULE_REPORT_UNAVAILABLE');
      expect(job.attempts, 1);
      expect(job.availableAtUtc, now.add(const Duration(seconds: 5)));
      expect(await outputFiles(), isEmpty);
      expect(await store.schedules.listOwned(), hasLength(1));
      expect(await store.runLocalJobsForeground(maxJobs: 1), isEmpty);

      now = now.add(const Duration(seconds: 5));
      expect(await store.runLocalJobsForeground(maxJobs: 1), [
        LocalJobRunResult.retryScheduled,
      ]);
      expect((await store.listLocalJobs(limit: 10)).single.attempts, 2);
      expect(
        (await store.listLocalJobs(limit: 10)).single.availableAtUtc,
        now.add(const Duration(seconds: 10)),
      );
      expect(await outputFiles(), isEmpty);
    },
  );

  test(
    'retention removes only older outputs owned by that recurring schedule',
    () async {
      await createSchedule(
        prefix: 'retention-owner',
        retentionDays: 1,
        intervalDays: 1,
        maximumOccurrences: 2,
      );
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final firstRunFiles = await outputFiles();
      expect(firstRunFiles, hasLength(1));
      final firstOutput = firstRunFiles.single;
      final unrelated = File('${firstOutput.parent.path}/manual-export.csv');
      await unrelated.writeAsString('keep this unrelated file');

      now = DateTime.utc(2026, 12, 2, 11, 6);
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await store.dispatchDueLocalSchedulesForeground(maxJobs: 1);
      final retained = await outputFiles();
      expect(await firstOutput.exists(), isFalse);
      expect(await unrelated.exists(), isTrue);
      expect(
        retained.where((file) => file.path.endsWith('.csv')),
        hasLength(2),
      );
      expect((await store.schedules.listOwned()).single.enqueuedOccurrences, 2);
    },
  );
}
