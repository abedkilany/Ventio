import 'dart:convert';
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

List<String> _snapshotResources(Directory root) =>
    root
        .listSync(recursive: true, followLinks: false)
        .map((entity) => entity.path.substring(root.path.length + 1))
        .toList()
      ..sort();

Future<List<String>> _snapshotRecords(
  LocalExtensionStore store,
  String docTypeName,
) async {
  final records = await store.listRecords(
    moduleId: _moduleId,
    docTypeName: docTypeName,
    scope: _scope,
  );
  return records
      .map(
        (record) => jsonEncode({
          'recordId': record.recordId,
          'revision': record.revision,
          'schemaVersion': record.schemaVersion,
          'values': record.values,
          'updatedAtUtc': record.updatedAtUtc.toIso8601String(),
        }),
      )
      .toList()
    ..sort();
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage026_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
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
      expect(find.text('Ready to preview'), findsOneWidget);
      await tester.tap(find.text('Advanced technical details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Compatible with'), findsOneWidget);
      await tester.tap(find.text('Advanced technical details'));
      await tester.pumpAndSettle();
      final notePage = find.widgetWithText(ListTile, 'Note');
      expect(notePage, findsOneWidget);
      expect(
        find.descendant(
          of: notePage,
          matching: find.text('Preview records and form'),
        ),
        findsOneWidget,
      );
      await tester.tap(notePage);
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

  testWidgets(
    'interrupted application preview leaves no resources or live data changes',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final workspaceBeforePreview = _snapshotResources(directory);
      final notesBeforePreview = await _snapshotRecords(store, 'Note');
      final targetsBeforePreview = await _snapshotRecords(store, 'Target');
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview application'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sample Title'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Interrupted synthetic edit',
      );
      await tester.pump();

      // Replace the root while both preview routes are still open. This skips
      // normal route navigation and models an interrupted preview session.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();

      expect(
        await _snapshotRecords(store, 'Note'),
        notesBeforePreview,
        reason: 'Interrupted preview must not mutate saved business records.',
      );
      expect(
        await _snapshotRecords(store, 'Target'),
        targetsBeforePreview,
        reason: 'Interrupted preview must not mutate referenced live records.',
      );
      expect(_snapshotResources(directory), workspaceBeforePreview);
      expect(tester.takeException(), isNull);
    },
  );
}
