import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common/sqlite_api.dart' show ConflictAlgorithm;
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_calendar_page.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/records/local_calendar_preferences_repository.dart';
import 'package:ventio_native_client/src/platform/applications/local_calendar_preferences_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

const _calendarModule = 'com.example.s064_calendar';
const _calendarScope = RecordScope(
  organizationId: 's064-org',
  companyId: 's064-company',
  branchId: 's064-branch',
);
const _ownerName = 's064-calendar-owner';
const _ownerPassword = 'S064-Calendar-Owner-Password-2026!';
const _readerName = 's064-calendar-reader';
const _readerPassword = 'S064-Calendar-Reader-Password-2026!';

Map<String, dynamic> _calendarMetadata() => {
  'name': 'Event',
  'moduleId': _calendarModule,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Event',
  'labelKey': 'extension.com_example_s064_calendar.event.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s064_calendar.event.read',
    'create': 'extension.com_example_s064_calendar.event.create',
    'update': 'extension.com_example_s064_calendar.event.update',
  },
  'fields': [
    {
      'name': 'date',
      'type': 'date',
      'required': true,
      'label': 'Date',
      'labelKey': 'extension.com_example_s064_calendar.event.date',
    },
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s064_calendar.event.title',
    },
  ],
  'ui': {
    'listColumns': ['date', 'title'],
    'formFields': ['date', 'title'],
    'detailFields': ['date', 'title'],
  },
};

DocTypeDefinition _calendarDefinition() =>
    DocTypeDefinition.fromJson(_calendarMetadata());

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  const attempts = 80;
  const interval = Duration(milliseconds: 25);
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(interval));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder) async {
  const attempts = 80;
  const interval = Duration(milliseconds: 25);
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(interval));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsNothing);
}

Future<LocalExtensionStore> _openCalendarStore(String path) =>
    LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      enforceLocalIdentity: true,
      singleInstance: false,
    );

Future<void> _prepareCalendarWorkspace(LocalExtensionStore store) async {
  await store.createLocalWorkspace(
    workspaceName: 'S064 calendar workspace',
    ownerDisplayName: 'S064 Calendar Owner',
    username: _ownerName,
    password: _ownerPassword,
  );
  await store.createExtension(
    moduleId: _calendarModule,
    displayName: 'S064 Calendar',
    description: 'Synthetic local calendar test fixture.',
  );
  await store.saveDocType(_calendarMetadata());
  await store.activate(_calendarModule);
}

Future<String> _prepareCalendarReader(
  LocalExtensionStore store,
  String path,
) async {
  final reader = await store.createLocalUser(
    username: _readerName,
    displayName: 'S064 Calendar Reader',
    password: _readerPassword,
  );
  final role = await store.createLocalRole(name: 'S064 Calendar Reader');
  await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
  await store.setLocalRolePermission(
    roleId: role.roleId,
    permission: 'platform.records.read',
    effect: LocalPermissionEffect.allow,
  );
  final workspace = await store.getLocalWorkspaceInfo();
  final database = await databaseFactoryFfiNoIsolate.openDatabase(path);
  await database.insert(
    localRecordFieldPoliciesTableName,
    {
      'workspace_id': workspace!.workspaceId,
      'role_id': role.roleId,
      'module_id': _calendarModule,
      'doctype_name': 'Event',
      'field_path': 'date',
      'operation': 'read',
      'effect': 'ALLOW',
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
  await database.close();
  return role.roleId;
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('S064 calendar view', () {
    test('date-only timezone boundaries preserve civil dates', () {
      final before = calendarCivilDate('2026-03-08', 'date');
      final after = calendarCivilDate('2026-11-01', 'date');

      expect((before!.year, before.month, before.day), (2026, 3, 8));
      expect((after!.year, after.month, after.day), (2026, 11, 1));
      expect(calendarCivilDate('2026-02-30', 'date'), isNull);
    });

    test('date-time instants are shown on the device-local date', () {
      final instant = DateTime.utc(2026, 1, 1, 23, 30);
      final local = calendarCivilDate(instant.toIso8601String(), 'datetime');
      final expected = instant.toLocal();

      expect(
        (local!.year, local.month, local.day),
        (expected.year, expected.month, expected.day),
      );
      expect(calendarCivilDate('not-an-instant', 'datetime'), isNull);
    });

    test('local civil-day boundaries remain adjacent across DST', () {
      final before = calendarCivilDate('2026-03-07', 'date')!;
      final transitionDay = calendarCivilDate('2026-03-08', 'date')!;
      final after = calendarCivilDate('2026-03-09', 'date')!;

      expect(
        (
          calendarCivilDay(before).year,
          calendarCivilDay(before).month,
          calendarCivilDay(before).day,
        ),
        (2026, 3, 7),
      );
      expect(
        (
          calendarCivilDay(transitionDay).year,
          calendarCivilDay(transitionDay).month,
          calendarCivilDay(transitionDay).day,
        ),
        (2026, 3, 8),
      );
      expect(
        (
          calendarCivilDay(after).year,
          calendarCivilDay(after).month,
          calendarCivilDay(after).day,
        ),
        (2026, 3, 9),
      );
      expect((after.year, after.month, after.day), (2026, 3, 9));
    });

    test('multi-day events appear on each inclusive calendar day', () {
      final start = DateTime(2026, 5, 30);
      final end = DateTime(2026, 6, 2);

      expect(calendarEventCoversDay(start, end, DateTime(2026, 5, 30)), isTrue);
      expect(calendarEventCoversDay(start, end, DateTime(2026, 5, 31)), isTrue);
      expect(calendarEventCoversDay(start, end, DateTime(2026, 6, 1)), isTrue);
      expect(calendarEventCoversDay(start, end, DateTime(2026, 6, 2)), isTrue);
      expect(calendarEventCoversDay(start, end, DateTime(2026, 6, 3)), isFalse);
    });

    test('empty calendar dates do not match an event interval', () {
      expect(
        calendarEventCoversDay(
          DateTime(2026, 7, 12),
          DateTime(2026, 7, 13),
          DateTime(2026, 7, 14),
        ),
        isFalse,
      );
    });

    test('calendar overflow notice follows the bounded query probe', () {
      expect(
        calendarHasOverflow(
          firstPageCount: calendarRecordPageLimit,
          overflowProbeHasRecord: true,
        ),
        isTrue,
      );
      expect(
        calendarHasOverflow(
          firstPageCount: calendarRecordPageLimit,
          overflowProbeHasRecord: false,
        ),
        isFalse,
      );
      expect(
        calendarHasOverflow(
          firstPageCount: calendarRecordPageLimit - 1,
          overflowProbeHasRecord: true,
        ),
        isFalse,
      );
      expect(calendarOverflowNotice, contains('1,000 events'));
    });

    test('calendar date parsing rejects unsupported field types', () {
      expect(calendarCivilDate('2026-05-01', 'text'), isNull);
      expect(calendarCivilDate(null, 'date'), isNull);
    });

    testWidgets('role denial hides calendar records and event details', (
      tester,
    ) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s064-calendar-'),
      ))!;
      final store = (await tester.runAsync(
        () => LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${temporary.path}/calendar.sqlite',
          enforceLocalIdentity: true,
          singleInstance: false,
        ),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await store.close();
          await temporary.delete(recursive: true);
        });
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordCalendarPage(
            store: store,
            moduleId: _calendarModule,
            definition: _calendarDefinition(),
            scope: _calendarScope,
          ),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.text('Calendar events are unavailable for the current session.'),
      );

      expect(
        find.text('Calendar events are unavailable for the current session.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Create event'), findsNothing);
    });

    testWidgets('create and update event use the validated record form', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s064-calendar-'),
      ))!;
      final store = (await tester.runAsync(
        () => LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${temporary.path}/calendar.sqlite',
          enforceLocalIdentity: true,
          singleInstance: false,
        ),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          store.signOutLocalOwner();
          await store.close();
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await store.createLocalWorkspace(
          workspaceName: 'S064 calendar workspace',
          ownerDisplayName: 'S064 Calendar Owner',
          username: 's064-calendar-owner',
          password: 'S064-Calendar-Owner-Password-2026!',
        );
        await store.authenticateLocalOwner(
          username: 's064-calendar-owner',
          password: 'S064-Calendar-Owner-Password-2026!',
        );
        await store.createExtension(
          moduleId: _calendarModule,
          displayName: 'S064 Calendar',
          description: 'Synthetic local calendar test fixture.',
        );
        await store.saveDocType(_calendarMetadata());
        await store.activate(_calendarModule);
      });
      final definition = _calendarDefinition();

      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordCalendarPage(
            store: store,
            moduleId: _calendarModule,
            definition: definition,
            scope: _calendarScope,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.byTooltip('Create event'));
      await tester.tap(find.byTooltip('Create event'));
      await _pumpUntilFound(tester, find.byType(DynamicRecordFormPage));
      await _pumpUntilFound(tester, find.byType(TextFormField));
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).last, 'Created event');
      await tester.runAsync(() => tester.tap(find.text('Save on device')));
      await _pumpUntilGone(tester, find.byType(DynamicRecordFormPage));
      expect(find.text('Created event'), findsOneWidget);

      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Day').last);
      final eventTile = find.ancestor(
        of: find.text('Created event'),
        matching: find.byType(ListTile),
      );
      await _pumpUntilFound(tester, eventTile);
      await tester.tap(eventTile.first);
      await _pumpUntilFound(tester, find.byType(DynamicRecordFormPage));
      await _pumpUntilFound(tester, find.byType(TextFormField));
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'Updated event');
      await tester.runAsync(() => tester.tap(find.text('Save changes')));
      await _pumpUntilGone(tester, find.byType(DynamicRecordFormPage));
      expect(find.text('Updated event'), findsOneWidget);

      final records = (await tester.runAsync(
        () => LocalApplicationService(store).listRecords(
          moduleId: _calendarModule,
          docTypeName: 'Event',
          scope: _calendarScope,
        ),
      ))!;
      expect(records, hasLength(1));
      expect(records.single.values['title'], 'Updated event');
    });

    test('calendar view settings survive authenticated store reopen', () async {
      final temporary = await Directory.systemTemp.createTemp('s064-calendar-');
      final path = '${temporary.path}/calendar.sqlite';
      var store = await _openCalendarStore(path);
      await _prepareCalendarWorkspace(store);
      final preferences = LocalCalendarPreferencesService(store);
      await preferences.save(
        moduleId: _calendarModule,
        docTypeName: 'Event',
        mode: LocalCalendarViewMode.week,
        startDateField: 'date',
        anchorDate: '2026-12-05',
      );
      await store.close();

      store = await _openCalendarStore(path);
      await store.authenticateLocalOwner(
        username: _ownerName,
        password: _ownerPassword,
      );
      addTearDown(() async {
        store.signOutLocalOwner();
        await store.close();
        await temporary.delete(recursive: true);
      });
      final reopened = await LocalCalendarPreferencesService(
        store,
      ).read(moduleId: _calendarModule, docTypeName: 'Event');

      expect(reopened.mode, LocalCalendarViewMode.week);
      expect(reopened.startDateField, 'date');
      expect(reopened.anchorDate, '2026-12-05');
    });

    test('calendar view settings are isolated by local user', () async {
      final temporary = await Directory.systemTemp.createTemp('s064-calendar-');
      final path = '${temporary.path}/calendar.sqlite';
      final store = await _openCalendarStore(path);
      await _prepareCalendarWorkspace(store);
      await _prepareCalendarReader(store, path);
      addTearDown(() async {
        store.signOutLocalOwner();
        await store.close();
        await temporary.delete(recursive: true);
      });

      final preferences = LocalCalendarPreferencesService(store);
      await preferences.save(
        moduleId: _calendarModule,
        docTypeName: 'Event',
        mode: LocalCalendarViewMode.day,
        startDateField: 'date',
        anchorDate: '2026-12-01',
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: _readerName,
        password: _readerPassword,
      );
      final readerPreferences = LocalCalendarPreferencesService(store);
      final readerDefault = await readerPreferences.read(
        moduleId: _calendarModule,
        docTypeName: 'Event',
      );
      expect(readerDefault.mode, LocalCalendarViewMode.month);
      await readerPreferences.save(
        moduleId: _calendarModule,
        docTypeName: 'Event',
        mode: LocalCalendarViewMode.week,
        startDateField: 'date',
        anchorDate: '2026-12-02',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: _ownerName,
        password: _ownerPassword,
      );
      final ownerPreferences = await LocalCalendarPreferencesService(
        store,
      ).read(moduleId: _calendarModule, docTypeName: 'Event');
      expect(ownerPreferences.mode, LocalCalendarViewMode.day);
      expect(ownerPreferences.anchorDate, '2026-12-01');
    });

    test(
      'malformed or revoked calendar preference fields fail closed',
      () async {
        final temporary = await Directory.systemTemp.createTemp(
          's064-calendar-',
        );
        final path = '${temporary.path}/calendar.sqlite';
        var store = await _openCalendarStore(path);
        await _prepareCalendarWorkspace(store);
        final roleId = await _prepareCalendarReader(store, path);
        store.signOutLocalOwner();
        final session = await store.internalAuthenticateLocalUser(
          username: _readerName,
          password: _readerPassword,
        );
        final preferences = LocalCalendarPreferencesService(store);
        await preferences.save(
          moduleId: _calendarModule,
          docTypeName: 'Event',
          mode: LocalCalendarViewMode.day,
          startDateField: 'date',
          anchorDate: '2026-12-03',
        );
        await expectLater(
          preferences.save(
            moduleId: _calendarModule,
            docTypeName: 'Event',
            mode: LocalCalendarViewMode.day,
            startDateField: 'date',
            anchorDate: '2026-02-30',
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_CALENDAR_PREFERENCES_UNAVAILABLE',
            ),
          ),
        );
        await store.close();

        var database = await databaseFactoryFfiNoIsolate.openDatabase(path);
        await database.update(
          localCalendarPreferencesTableName,
          {'anchor_date': '2026-02-30'},
          where: 'user_id = ? AND module_id = ? AND doctype_name = ?',
          whereArgs: [session!.userId, _calendarModule, 'Event'],
        );
        await database.close();

        store = await _openCalendarStore(path);
        await store.internalAuthenticateLocalUser(
          username: _readerName,
          password: _readerPassword,
        );
        await expectLater(
          LocalCalendarPreferencesService(
            store,
          ).read(moduleId: _calendarModule, docTypeName: 'Event'),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_CALENDAR_PREFERENCES_UNAVAILABLE',
            ),
          ),
        );
        await LocalCalendarPreferencesService(store).save(
          moduleId: _calendarModule,
          docTypeName: 'Event',
          mode: LocalCalendarViewMode.day,
          startDateField: 'date',
          anchorDate: '2026-12-03',
        );
        await store.close();

        database = await databaseFactoryFfiNoIsolate.openDatabase(path);
        await database.update(
          localRecordFieldPoliciesTableName,
          {'effect': 'DENY'},
          where: '''workspace_id = ? AND role_id = ? AND module_id = ?
          AND doctype_name = ? AND field_path = ? AND operation = ?''',
          whereArgs: [
            session.workspaceId,
            roleId,
            _calendarModule,
            'Event',
            'date',
            'read',
          ],
        );
        await database.close();

        store = await _openCalendarStore(path);
        await store.internalAuthenticateLocalUser(
          username: _readerName,
          password: _readerPassword,
        );
        addTearDown(() async {
          await store.close();
          await temporary.delete(recursive: true);
        });
        await expectLater(
          LocalCalendarPreferencesService(
            store,
          ).read(moduleId: _calendarModule, docTypeName: 'Event'),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_CALENDAR_PREFERENCES_UNAVAILABLE',
            ),
          ),
        );
      },
    );
  });
}
