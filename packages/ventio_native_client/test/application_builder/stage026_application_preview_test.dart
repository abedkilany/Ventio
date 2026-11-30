import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage026_preview';
const _scope = RecordScope(
  organizationId: 'preview-org',
  companyId: 'preview-company',
  branchId: 'preview-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Note',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Note',
  'labelKey': 'extension.com_example_stage026_preview.note.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage026_preview.note.read',
    'create': 'extension.com_example_stage026_preview.note.create',
    'update': 'extension.com_example_stage026_preview.note.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_stage026_preview.note.title',
    },
    {
      'name': 'target',
      'type': 'reference',
      'referenceTo': 'Target',
      'required': false,
      'label': 'Target',
      'labelKey': 'extension.com_example_stage026_preview.note.target',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'target'],
    'detailFields': ['title', 'target'],
  },
};

Map<String, dynamic> _targetDocType() => {
  'name': 'Target',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Target',
  'labelKey': 'extension.com_example_stage026_preview.target.label',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_stage026_preview.target.read',
    'create': 'extension.com_example_stage026_preview.target.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_stage026_preview.target.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage026_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Preview Notes',
      description: 'Preview-only fixture.',
    );
    await store.saveDocType(_targetDocType());
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Target',
      scope: _scope,
      values: const {'title': 'Live reference target'},
      recordId: 'live-target-1',
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Note',
      scope: _scope,
      values: const {'title': 'Live business record'},
      recordId: 'live-note-1',
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets(
    'application preview edits only synthetic form state and exits without writes',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview application'));
      await tester.pumpAndSettle();

      expect(find.text('Preview Notes'), findsOneWidget);
      expect(find.textContaining('Compatible with'), findsOneWidget);
      expect(find.text('Note · generated list and form'), findsOneWidget);
      await tester.tap(find.text('Note · generated list and form'));
      await tester.pumpAndSettle();

      expect(find.text('Sample Title'), findsOneWidget);
      expect(find.text('Live business record'), findsNothing);
      expect(find.text('Live reference target'), findsNothing);
      await tester.tap(find.text('Sample Title'));
      await tester.pumpAndSettle();
      final formField = tester.widget<TextField>(find.byType(TextField).first);
      expect(formField.readOnly, isFalse);
      expect(find.text('Save'), findsNothing);
      final previewAction = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Preview only'),
      );
      expect(previewAction.onPressed, isNull);
      await tester.enterText(
        find.byType(TextFormField).first,
        'Edited preview',
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      final liveRecords = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Note',
        scope: _scope,
      );
      expect(liveRecords, hasLength(1));
      expect(liveRecords.single.recordId, 'live-note-1');
      expect(liveRecords.single.values['title'], 'Live business record');
      expect(tester.takeException(), isNull);
    },
  );
}
