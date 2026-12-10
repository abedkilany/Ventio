import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_calendar_page.dart'
    show calendarCivilDate;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_gantt_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _moduleId = 'com.example.s065_gantt';
const _scope = RecordScope(
  organizationId: 's065-org',
  companyId: 's065-company',
  branchId: 's065-branch',
);
const _owner = 's065-gantt-owner';
const _password = 'S065-Gantt-Owner-Password-2026!';

Map<String, dynamic> _metadata() => {
  'name': 'Task',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Task',
  'labelKey': 'extension.com_example_s065_gantt.task.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s065_gantt.task.read',
    'create': 'extension.com_example_s065_gantt.task.create',
    'update': 'extension.com_example_s065_gantt.task.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s065_gantt.task.title',
    },
    {
      'name': 'startDate',
      'type': 'date',
      'required': true,
      'label': 'Start date',
      'labelKey': 'extension.com_example_s065_gantt.task.start_date',
    },
    {
      'name': 'endDate',
      'type': 'date',
      'required': true,
      'label': 'End date',
      'labelKey': 'extension.com_example_s065_gantt.task.end_date',
    },
    {
      'name': 'progress',
      'type': 'integer',
      'required': false,
      'minValue': 0,
      'maxValue': 100,
      'label': 'Progress',
      'labelKey': 'extension.com_example_s065_gantt.task.progress',
    },
    {
      'name': 'dependsOn',
      'type': 'reference',
      'referenceTo': 'Task',
      'required': false,
      'label': 'Depends on',
      'labelKey': 'extension.com_example_s065_gantt.task.depends_on',
    },
  ],
  'ui': {
    'listColumns': ['title', 'startDate', 'endDate'],
    'formFields': ['title', 'startDate', 'endDate', 'progress', 'dependsOn'],
    'detailFields': ['title', 'startDate', 'endDate', 'progress', 'dependsOn'],
  },
};

Future<LocalExtensionStore> _openStore(String path) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  enforceLocalIdentity: true,
  singleInstance: false,
);

String _civil(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

Future<({Directory directory, LocalExtensionStore store})> _openFixture({
  bool seedTasks = false,
}) async {
  final directory = await Directory.systemTemp.createTemp('s065-gantt-');
  final store = await _openStore('${directory.path}/gantt.sqlite');
  await store.createLocalWorkspace(
    workspaceName: 'S065 Gantt workspace',
    ownerDisplayName: 'S065 Gantt Owner',
    username: _owner,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _owner, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S065 Gantt',
    description: 'Synthetic local task timeline fixture.',
  );
  await store.saveDocType(_metadata());
  await store.activate(_moduleId);
  if (seedTasks) {
    final now = DateTime.now();
    final today = _civil(DateTime(now.year, now.month, 1));
    final tomorrow = _civil(DateTime(now.year, now.month, 2));
    final nextWeek = _civil(DateTime(now.year, now.month, 6));
    for (final task in [
      {
        'id': 'task-a',
        'title': 'Prepare release',
        'start': today,
        'end': nextWeek,
        'progress': 35,
      },
      {
        'id': 'task-b',
        'title': 'Review release',
        'start': tomorrow,
        'end': nextWeek,
        'progress': 65,
        'dependsOn': 'task-a',
      },
    ]) {
      await LocalApplicationService(store).createRecord(
        moduleId: _moduleId,
        docTypeName: 'Task',
        scope: _scope,
        recordId: task['id']! as String,
        values: {
          'title': task['title'],
          'startDate': task['start'],
          'endDate': task['end'],
          'progress': task['progress'],
          'dependsOn': task['dependsOn'],
        },
      );
    }
  }
  return (directory: directory, store: store);
}

Future<void> _closeFixture(
  WidgetTester tester,
  ({Directory directory, LocalExtensionStore store}) fixture,
) async {
  await tester.runAsync(() async {
    fixture.store.signOutLocalOwner();
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 80; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _pumpGantt(WidgetTester tester, LocalExtensionStore store) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DynamicRecordGanttPage(
        store: store,
        moduleId: _moduleId,
        definition: DocTypeDefinition.fromJson(_metadata()),
        scope: _scope,
      ),
    ),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('S065 Gantt view', () {
    test('date-only and instant values use the S064 civil-date contract', () {
      final date = calendarCivilDate('2026-03-08', 'date');
      final instant = DateTime.utc(2026, 3, 8, 23).toIso8601String();
      final localInstant = calendarCivilDate(instant, 'datetime');

      expect((date!.year, date.month, date.day), (2026, 3, 8));
      expect(
        (localInstant!.year, localInstant.month, localInstant.day),
        (
          DateTime.parse(instant).toLocal().year,
          DateTime.parse(instant).toLocal().month,
          DateTime.parse(instant).toLocal().day,
        ),
      );
      expect(calendarCivilDate('2026-02-30', 'date'), isNull);
    });

    test('overlapping task ranges clip to the visible civil month', () {
      expect(
        ganttRangeOverlapsMonth(
          DateTime.utc(2026, 5, 30),
          DateTime.utc(2026, 6, 2),
          DateTime.utc(2026, 6, 1),
          DateTime.utc(2026, 6, 30),
        ),
        isTrue,
      );
      expect(
        ganttRangeOverlapsMonth(
          DateTime.utc(2026, 5, 1),
          DateTime.utc(2026, 5, 31),
          DateTime.utc(2026, 6, 1),
          DateTime.utc(2026, 6, 30),
        ),
        isFalse,
      );
    });

    test('invalid date ranges are identified and rejected for bars', () {
      expect(
        ganttValidDateRange(DateTime.utc(2026, 6, 5), DateTime.utc(2026, 6, 4)),
        isFalse,
      );
      expect(
        ganttValidDateRange(DateTime.utc(2026, 6, 4), DateTime.utc(2026, 6, 4)),
        isTrue,
      );
      expect(
        ganttTaskBarAllowed(validDateRange: false, dependencyCycle: false),
        isFalse,
      );
    });

    test(
      'dependency cycle detection includes only visible authorized tasks',
      () {
        expect(
          ganttCycleRecordIds(
            visibleRecordIds: {'a', 'b', 'c'},
            dependencies: {'a': 'b', 'b': 'c', 'c': 'a'},
          ),
          {'a', 'b', 'c'},
        );
        expect(
          ganttCycleRecordIds(
            visibleRecordIds: {'a', 'b'},
            dependencies: {'a': 'hidden', 'b': 'a'},
          ),
          isEmpty,
        );
        expect(
          ganttTaskBarAllowed(validDateRange: true, dependencyCycle: true),
          isFalse,
        );
      },
    );

    test(
      'progress is limited to finite percentages from zero through one hundred',
      () {
        expect(ganttProgressFraction(0), 0);
        expect(ganttProgressFraction(45), 0.45);
        expect(ganttProgressFraction(100), 1);
        expect(ganttProgressFraction(-1), isNull);
        expect(ganttProgressFraction(101), isNull);
        expect(ganttProgressFraction(double.infinity), isNull);
        expect(ganttProgressFraction('50'), isNull);
      },
    );

    test(
      'bounded rendering reports only authorized records beyond its page',
      () {
        expect(
          ganttHasOverflow(
            firstPageCount: ganttRecordLimit,
            overflowProbeHasRecord: true,
          ),
          isTrue,
        );
        expect(
          ganttHasOverflow(
            firstPageCount: ganttRecordLimit,
            overflowProbeHasRecord: false,
          ),
          isFalse,
        );
        expect(
          ganttHasOverflow(
            firstPageCount: ganttRecordLimit - 1,
            overflowProbeHasRecord: true,
          ),
          isFalse,
        );
        expect(ganttOverflowNotice, contains('Additional tasks are not shown'));
      },
    );

    testWidgets(
      'timeline fixtures render overlapping authorized task bars and dependencies',
      (tester) async {
        final fixture = (await tester.runAsync(
          () => _openFixture(seedTasks: true),
        ))!;
        addTearDown(() => _closeFixture(tester, fixture));

        await _pumpGantt(tester, fixture.store);
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('s065-gantt-task-list')),
        );

        expect(find.text('Prepare release'), findsOneWidget);
        expect(find.text('Review release'), findsOneWidget);
        expect(find.text('Depends on Prepare release'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('s065-gantt-bar-task-a')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('s065-gantt-bar-task-b')),
          findsOneWidget,
        );
      },
    );

    testWidgets('role denial hides task names and dependency details', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(seedTasks: true),
      ))!;
      addTearDown(() => _closeFixture(tester, fixture));
      fixture.store.signOutLocalOwner();

      await _pumpGantt(tester, fixture.store);
      await _pumpUntilFound(
        tester,
        find.text('Task timelines are unavailable for the current session.'),
      );

      expect(find.text('Prepare release'), findsNothing);
      expect(find.text('Review release'), findsNothing);
      expect(find.text('Depends on Prepare release'), findsNothing);
    });

    testWidgets('layout remains bounded at narrow and wide window sizes', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(seedTasks: true),
      ))!;
      addTearDown(() => _closeFixture(tester, fixture));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in [const Size(390, 844), const Size(1440, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await _pumpGantt(tester, fixture.store);
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('s065-gantt-task-list')),
        );
        expect(
          find.byKey(const ValueKey('s065-gantt-bar-task-a')),
          findsOneWidget,
        );
      }
    });

    testWidgets('authorized edit persists through the validated record form', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = (await tester.runAsync(
        () => _openFixture(seedTasks: true),
      ))!;
      addTearDown(() => _closeFixture(tester, fixture));

      await _pumpGantt(tester, fixture.store);
      final edit = find.byKey(const ValueKey('s065-gantt-edit-task-a'));
      await _pumpUntilFound(tester, edit);
      await tester.tap(edit);
      await _pumpUntilFound(tester, find.byType(DynamicRecordFormPage));
      await _pumpUntilFound(tester, find.byType(TextFormField));
      await tester.enterText(
        find.byType(TextFormField).first,
        'Release prepared',
      );
      await tester.runAsync(() => tester.tap(find.text('Save changes')));
      for (
        var attempt = 0;
        attempt < 80 &&
            find.byType(DynamicRecordFormPage).evaluate().isNotEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(find.text('Release prepared'), findsOneWidget);
      final record = await tester.runAsync(
        () => LocalApplicationService(fixture.store).getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: 'task-a',
          scope: _scope,
        ),
      );
      expect(record!.values['title'], 'Release prepared');
      expect(record.values['startDate'], isNotNull);
      expect(record.values['endDate'], isNotNull);
    });
  });
}
