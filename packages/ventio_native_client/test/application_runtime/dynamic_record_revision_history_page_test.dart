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
import 'package:ventio_native_client/src/application_runtime/dynamic_record_revision_history_page.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';

// L-022 owner-only production route assertion; NOT_RUN under D-005.
const _ownerUsername = 's047-history-ui-owner';
const _ownerPassword = 'S047-History-UI-Owner-2026!';
const _moduleId = 'com.example.s047_history_ui';
const _recordId = 's047-history-ui-record-opaque';
const _scope = RecordScope(
  organizationId: 's047-history-ui-org',
  companyId: 's047-history-ui-company',
  branchId: 's047-history-ui-branch',
);
const _oldValue = 'S047-visible-history-before';
const _currentValue = 'S047-visible-history-after';

Map<String, dynamic> _docType() => {
  'name': 'HistoryAsset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'History asset',
  'labelKey': 'extension.com_example_s047_history_ui.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s047_history_ui.asset.read',
    'create': 'extension.com_example_s047_history_ui.asset.create',
    'update': 'extension.com_example_s047_history_ui.asset.update',
    'delete': 'extension.com_example_s047_history_ui.asset.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s047_history_ui.asset.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late DocTypeDefinition definition;
  late LocalExtensionRecord record;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s047_revision_history_page_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(temporary.path, 'workspace.sqlite3'),
      clock: () => DateTime.utc(2026, 12, 2, 15),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S047 revision history UI workspace',
      ownerDisplayName: 'History UI Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S047 revision history UI package',
      description: 'Synthetic owner-visible revision history page fixture.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const ['HistoryAsset'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
    definition = DocTypeDefinition.fromJson(_docType());
    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'HistoryAsset',
      scope: _scope,
      recordId: _recordId,
      values: const {'title': _oldValue},
    );
    record = await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'HistoryAsset',
      recordId: _recordId,
      scope: _scope,
      expectedRevision: created.revision,
      values: const {'title': _currentValue},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final deadline = Stopwatch()..start();
    while (finder.evaluate().isEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      finder,
      findsOneWidget,
      reason:
          'Visible text: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).whereType<String>().join(' | ')}',
    );
  }

  testWidgets(
    'owner opens authorized record history from the real details route',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: DynamicRecordDetailsPage(
              store: store,
              moduleId: _moduleId,
              definition: definition,
              scope: _scope,
              record: record,
              attachmentServiceFactory: (_) =>
                  Future<LocalRecordAttachmentService>.error(
                    StateError('Attachments are outside this UI fixture.'),
                  ),
            ),
          ),
        );
      });
      await waitFor(tester, find.text(_currentValue));
      expect(find.byType(DynamicRecordDetailsPage), findsOneWidget);

      final historyButton = find.byKey(
        const ValueKey('record-revision-history-button'),
      );
      await waitFor(tester, historyButton);
      expect(historyButton.hitTestable(), findsOneWidget);
      await tester.runAsync(() => tester.tap(historyButton.hitTestable()));
      final changeText = find.text(
        '${jsonEncode(_oldValue)}  →  ${jsonEncode(_currentValue)}',
      );
      await waitFor(tester, changeText);
      expect(find.byType(DynamicRecordRevisionHistoryPage), findsOneWidget);
      expect(changeText, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.byKey(const ValueKey('record-revision-history-back')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DynamicRecordRevisionHistoryPage), findsNothing);
      expect(find.byType(DynamicRecordDetailsPage), findsOneWidget);
      expect(find.text(_currentValue), findsOneWidget);
    },
  );
}
