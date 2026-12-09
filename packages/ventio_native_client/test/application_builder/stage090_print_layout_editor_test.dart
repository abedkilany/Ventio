import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/stage090_print_layout_editor.dart';

FieldDefinition _field(
  String name, {
  String type = 'text',
  ChildDocTypeDefinition? child,
}) => FieldDefinition(
  name: name,
  type: type,
  required: false,
  label: name,
  labelKey: 'ventio.$name',
  maxLength: null,
  enumValues: const [],
  referenceTo: null,
  childDocType: child,
);

DocTypeDefinition _source() {
  final line = ChildDocTypeDefinition(
    name: 'Line',
    label: 'Line',
    labelKey: 'ventio.line',
    fields: [_field('description'), _field('internal_cost')],
  );
  return DocTypeDefinition(
    name: 'Invoice',
    moduleId: 'com.example.billing',
    schemaVersion: 1,
    kind: 'transaction',
    label: 'Invoice',
    labelKey: 'ventio.invoice',
    operations: const [],
    permissions: const {},
    fields: [
      _field('customer'),
      _field('secret'),
      _field('lines', type: 'table', child: line),
    ],
    listColumns: const [],
    formFields: const [],
    detailFields: const [],
    pageTitle: 'Invoice',
    pageTitleKey: 'ventio.invoice',
  );
}

Future<void> _mountEditor(
  WidgetTester tester, {
  required Set<String> permittedFields,
  Future<Set<String>> Function()? loadCurrentPermittedFields,
  Future<Map<String, dynamic>> Function()? loadAuthorizedPreviewData,
  AuthorizedPrintPreviewSnapshotLoader? loadAuthorizedPreviewSnapshot,
  Object previewContextKey = 'test-preview-context',
  Map<String, dynamic>? initialMetadata,
  required ValueChanged<Map<String, dynamic>?> onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await showDialog<Map<String, dynamic>>(
                context: context,
                builder: (_) => Stage090PrintLayoutEditorDialog(
                  moduleId: 'com.example.billing',
                  docType: _source(),
                  loadCurrentPermittedFields:
                      loadCurrentPermittedFields ?? () async => permittedFields,
                  loadAuthorizedPreviewData:
                      loadAuthorizedPreviewData ??
                      () async => const <String, dynamic>{},
                  previewContextKey: previewContextKey,
                  loadAuthorizedPreviewSnapshot: loadAuthorizedPreviewSnapshot,
                  initialMetadata: initialMetadata,
                ),
              );
              onResult(result);
            },
            child: const Text('Open editor'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _existingLayout({List<Map<String, dynamic>>? blocks}) => {
  'id': 'invoice_print',
  'version': PrintFormatDefinition.currentVersion,
  'docType': 'Invoice',
  'label': 'Invoice',
  'labelKey': 'extension.com_example_billing.print.invoice_print',
  'pageSize': 'letter',
  'orientation': 'landscape',
  'header': 'Invoice header',
  'footer': 'Local footer',
  'blocks':
      blocks ??
      [
        {'type': 'field', 'field': 'customer'},
      ],
};

void main() {
  testWidgets('S090-EDITOR01 hides fields outside current read policy', (
    tester,
  ) async {
    Map<String, dynamic>? result;
    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadAuthorizedPreviewData: () async => const {'customer': 'Ada'},
      onResult: (value) => result = value,
    );

    // Page size and orientation precede the permitted-field selector.
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(2));
    await tester.pumpAndSettle();
    expect(find.text('customer'), findsOneWidget);
    expect(find.text('secret'), findsNothing);
    expect(find.text('Permitted child table'), findsNothing);
    expect(result, isNull);
  });

  testWidgets('S090-EDITOR02 saves bounded versioned text and page settings', (
    tester,
  ) async {
    Map<String, dynamic>? result;
    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadAuthorizedPreviewData: () async => const {'customer': 'Ada'},
      onResult: (value) => result = value,
    );

    await tester.enterText(find.byType(TextFormField).at(0), 'invoice_print');
    await tester.enterText(find.byType(TextFormField).at(1), 'Invoice');
    await tester.enterText(find.byType(TextFormField).at(2), 'Invoice header');
    await tester.enterText(find.byType(TextFormField).at(3), 'Local footer');
    final staticText = find.byKey(const ValueKey('s090-static-text'));
    await tester.ensureVisible(staticText);
    await tester.enterText(staticText, 'Résumé');
    await tester.pump();
    final addText = find.ancestor(
      of: find.byTooltip('Add text'),
      matching: find.byType(IconButton),
    );
    await tester.ensureVisible(addText);
    expect(tester.widget<IconButton>(addText).onPressed, isNotNull);
    await tester.tap(addText);
    await tester.pump();
    await tester.ensureVisible(find.text('Save layout'));
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();

    expect(result?['version'], PrintFormatDefinition.currentVersion);
    expect(result?['header'], 'Invoice header');
    expect(result?['footer'], 'Local footer');
    expect(result?['blocks'], [
      {'type': 'text', 'text': 'Résumé'},
    ]);
  });

  testWidgets(
    'S090-EDITOR03 rejects preview when authorized data omits binding',
    (tester) async {
      await _mountEditor(
        tester,
        permittedFields: const {'customer'},
        loadAuthorizedPreviewData: () async => const {},
        initialMetadata: _existingLayout(),
        onResult: (_) {},
      );

      expect(find.text('Edit print layout'), findsOneWidget);
      await tester.ensureVisible(find.text('Preview authorized data'));
      await tester.tap(find.text('Preview authorized data'));
      await tester.pumpAndSettle();
      expect(
        find.text('Preview unavailable: PRINT_PREVIEW_FIELD_MISSING'),
        findsOneWidget,
      );
    },
  );

  testWidgets('S090-EDITOR04 rejects unauthorized child columns on reopen', (
    tester,
  ) async {
    final metadata = _existingLayout(
      blocks: [
        {
          'type': 'table',
          'field': 'lines',
          'columns': ['description', 'internal_cost'],
        },
      ],
    );
    await _mountEditor(
      tester,
      permittedFields: const {'lines', 'lines.description'},
      loadAuthorizedPreviewData: () async => const {
        'lines': [
          {'description': 'Paper', 'internal_cost': 99},
        ],
      },
      initialMetadata: metadata,
      onResult: (_) {},
    );

    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(
      find.text('Preview unavailable: INVALID_PRINT_FORMAT'),
      findsOneWidget,
    );
    expect(find.text('Unavailable block (permission changed)'), findsOneWidget);
  });

  testWidgets('S090-EDITOR05 reopens saved metadata for editing', (
    tester,
  ) async {
    Map<String, dynamic>? result;
    final metadata = _existingLayout();
    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadAuthorizedPreviewData: () async => const {'customer': 'Ada'},
      initialMetadata: metadata,
      onResult: (value) => result = value,
    );

    expect(find.text('Edit print layout'), findsOneWidget);
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();
    expect(result?['id'], 'invoice_print');
    expect(result?['blocks'], metadata['blocks']);
    expect(result?['version'], PrintFormatDefinition.currentVersion);
  });

  testWidgets('S090-EDITOR06 limits child table preview to readable columns', (
    tester,
  ) async {
    Map<String, dynamic>? result;
    await _mountEditor(
      tester,
      permittedFields: const {'lines', 'lines.description'},
      loadAuthorizedPreviewData: () async => const {
        'lines': [
          {'description': 'Paper', 'internal_cost': 99},
        ],
      },
      onResult: (value) => result = value,
    );

    await tester.enterText(find.byType(TextFormField).at(0), 'invoice_print');
    await tester.enterText(find.byType(TextFormField).at(1), 'Invoice');
    // With no permitted scalar fields, the table selector is last.
    final tableDropdown = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(tableDropdown);
    await tester.tap(tableDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('lines').last);
    await tester.pumpAndSettle();
    expect(find.text('description'), findsOneWidget);
    expect(find.text('internal_cost'), findsNothing);
    final addTable = find.ancestor(
      of: find.byTooltip('Add table'),
      matching: find.byType(IconButton),
    );
    await tester.ensureVisible(addTable);
    await tester.tap(addTable);
    await tester.pump();
    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();

    expect(find.text('Paper'), findsOneWidget);
    expect(find.text('99'), findsNothing);
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();
    expect((result?['blocks'] as List).single['columns'], ['description']);
  });

  testWidgets(
    'S090-EDITOR07 does not silently upgrade unknown layout version',
    (tester) async {
      final metadata = _existingLayout()..['version'] = 2;
      await _mountEditor(
        tester,
        permittedFields: const {'customer'},
        loadAuthorizedPreviewData: () async => const {'customer': 'Ada'},
        initialMetadata: metadata,
        onResult: (_) {},
      );

      await tester.ensureVisible(find.text('Preview authorized data'));
      await tester.tap(find.text('Preview authorized data'));
      await tester.pumpAndSettle();
      expect(
        find.text('Preview unavailable: INVALID_PRINT_FORMAT'),
        findsOneWidget,
      );
    },
  );

  testWidgets('S090-EDITOR08 rechecks field permissions before preview', (
    tester,
  ) async {
    var currentPermissions = const {'customer'};
    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadCurrentPermittedFields: () async => currentPermissions,
      loadAuthorizedPreviewData: () async => const {'customer': 'Ada'},
      initialMetadata: _existingLayout(),
      onResult: (_) {},
    );

    currentPermissions = const {'secret'};
    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(
      find.text('Preview unavailable: INVALID_PRINT_FORMAT'),
      findsOneWidget,
    );
    expect(find.text('Unavailable block (permission changed)'), findsOneWidget);
  });

  testWidgets('S090-EDITOR09 reloads row projection after access is revoked', (
    tester,
  ) async {
    var rowReadable = true;
    var loadCount = 0;
    Future<Map<String, dynamic>> loadSample() async {
      loadCount++;
      await Future<void>.delayed(Duration.zero);
      return rowReadable ? const {'customer': 'Ada'} : const {};
    }

    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadAuthorizedPreviewData: loadSample,
      initialMetadata: _existingLayout(),
      onResult: (_) {},
    );

    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);

    rowReadable = false;
    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(loadCount, 4);
    expect(
      find.text('Preview unavailable: PRINT_PREVIEW_FIELD_MISSING'),
      findsOneWidget,
    );
    expect(find.text('Ada'), findsNothing);
  });

  testWidgets('S090-EDITOR10 ignores preview completion from old context', (
    tester,
  ) async {
    final contextKey = ValueNotifier<Object>('actor-a/scope-a/record-a');
    final sample = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (rootContext) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<Map<String, dynamic>>(
                context: rootContext,
                builder: (_) => ValueListenableBuilder<Object>(
                  valueListenable: contextKey,
                  builder: (context, key, _) => Stage090PrintLayoutEditorDialog(
                    moduleId: 'com.example.billing',
                    docType: _source(),
                    loadCurrentPermittedFields: () async => const {'customer'},
                    loadAuthorizedPreviewData: () => sample.future,
                    previewContextKey: key,
                    initialMetadata: _existingLayout(),
                  ),
                ),
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pump();

    contextKey.value = 'actor-b/scope-b/record-b';
    await tester.pumpAndSettle();
    sample.complete(const {'customer': 'Ada'});
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsNothing);
  });

  testWidgets('S090-R04-EDITOR01 drops a row revoked before preview display', (
    tester,
  ) async {
    var rowReadable = true;
    var permissionReads = 0;
    await _mountEditor(
      tester,
      permittedFields: const {'customer'},
      loadAuthorizedPreviewData: () async =>
          rowReadable ? const {'customer': 'Ada'} : const <String, dynamic>{},
      loadCurrentPermittedFields: () async {
        permissionReads++;
        // Simulate row/child-row access being revoked after the first
        // authorized projection but before the editor displays it.
        if (permissionReads > 1) rowReadable = false;
        return const {'customer'};
      },
      initialMetadata: _existingLayout(),
      onResult: (_) {},
    );

    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(permissionReads, 2);
    expect(find.text('Preview unavailable: PERMISSION_DENIED'), findsOneWidget);
    expect(find.text('Ada'), findsNothing);
  });

  testWidgets('S090-R04-SNAPSHOT01 renders only the transaction projection', (
    tester,
  ) async {
    var snapshots = 0;
    await _mountEditor(
      tester,
      permittedFields: const {'customer', 'secret'},
      loadAuthorizedPreviewData: () async =>
          throw StateError('Legacy loader used'),
      loadAuthorizedPreviewSnapshot: () async {
        snapshots++;
        return (
          values: <String, dynamic>{'customer': 'Allowed snapshot'},
          permittedFields: <String>{'customer'},
        );
      },
      initialMetadata: _existingLayout(),
      onResult: (_) {},
    );
    await tester.ensureVisible(find.text('Preview authorized data'));
    await tester.tap(find.text('Preview authorized data'));
    await tester.pumpAndSettle();
    expect(snapshots, 1);
    expect(find.text('Allowed snapshot'), findsOneWidget);
  });
}
