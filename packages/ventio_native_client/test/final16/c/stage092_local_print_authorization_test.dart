import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';

// D-FINAL16-010 / S092 NOT_RUN. These cases cover the local-only details route;
// tests are intentionally source-only and are not run in this task.
const _moduleId = 'com.example.s092_local_print';
const _scope = RecordScope(
  organizationId: 's092-org',
  companyId: 's092-company',
  branchId: 's092-branch',
);
const _recordId = 's092-local-record';
const _owner = 's092-local-owner';
const _password = 'S092-local-owner-password-2026!';

Map<String, dynamic> _docType() => {
  'name': 'Receipt',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Receipt',
  'labelKey': 'extension.com_example_s092_local_print.receipt',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s092_local_print.receipt.read',
    'create': 'extension.com_example_s092_local_print.receipt.create',
    'update': 'extension.com_example_s092_local_print.receipt.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s092_local_print.receipt.title',
    },
  ],
  'ui': {'listColumns': ['title'], 'formFields': ['title'], 'detailFields': ['title']},
};

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256.convert(utf8.encode(canonicalJson(payload))).toString(),
  };
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late DocTypeDefinition definition;
  late LocalExtensionRecord record;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('s092-local-print-');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(temporary.path, 'workspace.sqlite3'),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S092 local print workspace',
      ownerDisplayName: 'S092 owner',
      username: _owner,
      password: _password,
    );
    await store.authenticateLocalOwner(username: _owner, password: _password);
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S092 local print fixture',
      description: 'Local-only print authorization regression fixture.',
    );
    await store.saveDocType(_docType());
    await store.savePrintFormatDefinition(
      moduleId: _moduleId,
      metadata: const {
        'id': 'receipt_print',
        'docType': 'Receipt',
        'label': 'Receipt print',
        'labelKey': 'extension.com_example_s092_local_print.print.receipt_print',
        'pageSize': 'a4',
        'orientation': 'portrait',
        'blocks': [
          {'type': 'field', 'field': 'title'},
        ],
      },
    );
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const ['Receipt'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
    definition = DocTypeDefinition.fromJson(_docType());
    record = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Receipt',
      scope: _scope,
      recordId: _recordId,
      values: const {'title': 'S092 local receipt'},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Future<void> openPage(
    WidgetTester tester,
    Future<void> Function(String, List<int>) onPrint, {
    RecordScope scope = _scope,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() => tester.pumpWidget(MaterialApp(
      home: DynamicRecordDetailsPage(
        store: store,
        moduleId: _moduleId,
        definition: definition,
        scope: scope,
        record: record,
        printPdf: onPrint,
      ),
    )));
    final deadline = Stopwatch()..start();
    while (find.byIcon(Icons.print_outlined).evaluate().isEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byIcon(Icons.print_outlined), findsOneWidget);
  }

  testWidgets('LOCAL_ONLY route enables print without Host credentials', (tester) async {
    var printedName = '';
    List<int>? pdfBytes;
    await openPage(tester, (name, bytes) async {
      printedName = name;
      pdfBytes = bytes;
    });

    final printButton = find.byIcon(Icons.print_outlined);
    expect(printButton.hitTestable(), findsOneWidget);
    await tester.runAsync(() => tester.tap(printButton));
    await tester.pump();

    expect(printedName, 'receipt_print-$_recordId.pdf');
    expect(String.fromCharCodes(pdfBytes!.take(5)), '%PDF-');
    expect(tester.takeException(), isNull);
  });

  testWidgets('session drift before print prevents handing off PDF bytes', (tester) async {
    var printerCalled = false;
    await openPage(tester, (_, _) async => printerCalled = true);
    store.signOutLocalOwner();

    await tester.runAsync(() => tester.tap(find.byIcon(Icons.print_outlined)));
    await tester.pump();

    expect(printerCalled, isFalse);
  });

  testWidgets('record revision drift before print prevents handing off PDF bytes', (tester) async {
    var printerCalled = false;
    await openPage(tester, (_, _) async => printerCalled = true);
    await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Receipt',
      scope: _scope,
      recordId: _recordId,
      expectedRevision: record.revision,
      values: const {'title': 'Changed after page load'},
    );

    await tester.runAsync(() => tester.tap(find.byIcon(Icons.print_outlined)));
    await tester.pump();

    expect(printerCalled, isFalse);
  });

  testWidgets('scope mismatch prevents printing a record from another scope', (tester) async {
    var printerCalled = false;
    const otherScope = RecordScope(
      organizationId: 'other-org',
      companyId: 'other-company',
      branchId: 'other-branch',
    );
    await openPage(tester, (_, _) async => printerCalled = true, scope: otherScope);

    await tester.runAsync(() => tester.tap(find.byIcon(Icons.print_outlined)));
    await tester.pump();

    expect(printerCalled, isFalse);
  });
}
