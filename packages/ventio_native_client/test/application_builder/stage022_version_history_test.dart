import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage022_ui';

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage022_ui_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Versioned Notes',
      description: 'Local notes.',
    );
    await store.saveDocType({
      'name': 'Note',
      'moduleId': _moduleId,
      'schemaVersion': 1,
      'kind': 'operational',
      'label': 'Note',
      'labelKey': 'extension.com_example_stage022_ui.note.label',
      'operations': ['read', 'create', 'update'],
      'permissions': {
        'read': 'extension.com_example_stage022_ui.note.read',
        'create': 'extension.com_example_stage022_ui.note.create',
        'update': 'extension.com_example_stage022_ui.note.update',
      },
      'fields': [
        {
          'name': 'title',
          'type': 'text',
          'required': true,
          'maxLength': 80,
          'label': 'Title',
          'labelKey': 'extension.com_example_stage022_ui.note.title',
        },
      ],
      'ui': {
        'listColumns': ['title'],
        'formFields': ['title'],
      },
    });
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets('Extension Studio releases and labels a local draft version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtensionDetailsPage(
          store: store,
          moduleId: _moduleId,
          scope: const RecordScope(
            organizationId: 'org',
            companyId: 'company',
            branchId: 'branch',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Editable draft · version 0.1.0'), findsOneWidget);
    expect(find.text('No released versions yet.'), findsOneWidget);

    await tester.tap(find.text('Release draft version'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('immutable declarative snapshot on this device'),
      findsOneWidget,
    );
    await tester.tap(find.text('Release draft version').last);
    await tester.pumpAndSettle();

    expect(find.text('com.example.stage022_ui@0.1.0'), findsOneWidget);
    expect(find.textContaining('SHA-256 · '), findsOneWidget);
    expect(await store.listExtensionVersions(_moduleId), hasLength(1));
    expect((await store.getExtension(_moduleId))?.state, ExtensionState.draft);
    expect(tester.takeException(), isNull);
  });
}
