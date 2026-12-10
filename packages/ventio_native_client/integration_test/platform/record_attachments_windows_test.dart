import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';

const _moduleId = 'com.example.windows_attachments';
const _recordId = 'windows-attachment-record';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);
const _password = 'harbor-meadow-cedar-window-2026';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'windows.attachments.asset.name',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_windows_attachments.asset.read',
    'create': 'extension.com_example_windows_attachments.asset.create',
    'update': 'extension.com_example_windows_attachments.asset.update',
    'delete': 'extension.com_example_windows_attachments.asset.delete',
  },
  'operations': ['read', 'create', 'update', 'delete'],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
  'label': 'Asset',
  'labelKey': 'windows.attachments.asset.label',
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows standalone record attachment lifecycle works offline', (
    tester,
  ) async {
    final temporary = await Directory.systemTemp.createTemp(
      'ventio-record-attachments-windows-',
    );
    final attachmentRoot = Directory(p.join(temporary.path, 'managed'));
    final sourceOne = File(p.join(temporary.path, 'guide.txt'));
    final exportRoot = Directory(p.join(temporary.path, 'exports'));
    LocalExtensionStore? records;
    LocalRecordAttachmentService? attachments;
    var attachmentServiceHandedToPage = false;

    try {
      await sourceOne.writeAsString('Windows attachment preview.');
      await exportRoot.create();

      records = await LocalExtensionStore.open(
        factory: databaseFactoryForCurrentPlatform(),
        path: p.join(temporary.path, 'extensions.sqlite3'),
        enforceLocalIdentity: true,
      );
      await records.createLocalWorkspace(
        workspaceName: 'Windows disposable workspace',
        ownerDisplayName: 'Local owner',
        username: 'owner',
        password: _password,
      );
      await records.createExtension(
        moduleId: _moduleId,
        displayName: 'Windows attachments',
        description: 'Disposable standalone integration fixture.',
      );
      await records.saveDocType(_docType());
      await records.activate(_moduleId);
      final record = await records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: const {'name': 'Generator'},
        recordId: _recordId,
      );
      attachments = await LocalRecordAttachmentService.open(
        records: records,
        factory: databaseFactoryForCurrentPlatform(),
        root: attachmentRoot,
      );
      await attachments.upload(
        record: record,
        scope: _scope,
        filename: 'contract.txt',
        contentType: 'text/plain',
        bytes: utf8.encode('Keep until the record is deleted.'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  key: const ValueKey('open-local-record'),
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => DynamicRecordDetailsPage(
                        store: records!,
                        moduleId: _moduleId,
                        definition: DocTypeDefinition.fromJson(_docType()),
                        scope: _scope,
                        record: record,
                        attachmentServiceFactory: (_) {
                          attachmentServiceHandedToPage = true;
                          return Future.value(attachments!);
                        },
                      ),
                    ),
                  ),
                  child: const Text('Open local record'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-local-record')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('local-record-attachments')),
        findsOneWidget,
      );

      final sourcePath = find.byKey(const ValueKey('attachment-source-path'));
      await tester.ensureVisible(sourcePath);
      await tester.enterText(sourcePath, sourceOne.path);
      final upload = find.byKey(const ValueKey('attachment-upload'));
      await tester.ensureVisible(upload);
      await tester.pumpAndSettle();
      expect(upload.hitTestable(), findsOneWidget);
      await tester.tap(upload.hitTestable());
      // Native filesystem work may outlast the last scheduled frame.
      final uploadedGuide = find.text('guide.txt');
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pumpAndSettle();
        if (uploadedGuide.evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(uploadedGuide, findsOneWidget);

      final destination = find.byKey(
        const ValueKey('attachment-export-directory'),
      );
      await tester.ensureVisible(destination);
      await tester.enterText(destination, exportRoot.path);

      Future<void> tapVisible(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        await tester.tap(target.hitTestable());
        await tester.pumpAndSettle();
      }

      final guideTile = find.ancestor(
        of: find.text('guide.txt'),
        matching: find.byType(ListTile),
      );
      await tester.ensureVisible(guideTile);
      await tapVisible(
        find.descendant(of: guideTile, matching: find.byTooltip('Read')),
      );
      expect(find.text('Windows attachment preview.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      final contractTile = find.ancestor(
        of: find.text('contract.txt'),
        matching: find.byType(ListTile),
      );
      await tapVisible(
        find.descendant(of: contractTile, matching: find.byTooltip('Export')),
      );
      expect(
        await File(p.join(exportRoot.path, 'contract.txt')).readAsString(),
        'Keep until the record is deleted.',
      );

      await tester.ensureVisible(guideTile);
      await tapVisible(
        find.descendant(of: guideTile, matching: find.byTooltip('Remove')),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('guide.txt'), findsNothing);
      expect(find.text('contract.txt'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete record'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete record'));
      await tester.pumpAndSettle();
      expect(find.text('Open local record'), findsOneWidget);
      expect(
        await records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
        ),
        isNull,
      );
      expect(
        await Directory(
          p.join(attachmentRoot.path, 'files'),
        ).list(followLinks: false).toList(),
        isEmpty,
      );
      expect(
        await File(p.join(exportRoot.path, 'contract.txt')).readAsString(),
        'Keep until the record is deleted.',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!attachmentServiceHandedToPage) await attachments?.close();
      await records?.close();
      await temporary.delete(recursive: true);
    }
  });
}
