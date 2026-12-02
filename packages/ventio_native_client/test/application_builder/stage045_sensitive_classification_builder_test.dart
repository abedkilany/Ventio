import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

// S045 sensitivity-classification source assertion. D-005 applies: this test
// is authored but NOT_RUN and uses only disposable synthetic workspaces.
const _moduleId = 'com.example.s045_sensitive_classification';
const _namespace = 'extension.com_example_s045_sensitive_classification.asset';

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Asset',
  'labelKey': '$_namespace.label',
  'description': 'Synthetic sensitive asset metadata.',
  'descriptionKey': '$_namespace.description',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': '$_namespace.read',
    'create': '$_namespace.create',
    'update': '$_namespace.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': '$_namespace.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S045-CLASSIFICATION-01 imported sensitive DocType stays sensitive after Builder edit and reopen',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp(
        's045_sensitive_classification_',
      );
      final sourcePath =
          '${temporary.path}${Platform.pathSeparator}source.sqlite3';
      final targetPath =
          '${temporary.path}${Platform.pathSeparator}target.sqlite3';
      var source = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: sourcePath,
        enforceLocalIdentity: false,
      );
      var target = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: targetPath,
        enforceLocalIdentity: false,
      );
      addTearDown(() async {
        await source.close();
        await target.close();
        await temporary.delete(recursive: true);
      });

      await source.createExtension(
        moduleId: _moduleId,
        displayName: 'Sensitive classification fixture',
        description: 'Synthetic package source.',
      );
      await source.saveDocType(_sensitiveDocType());
      final package = await source.exportLocalPackage(_moduleId);
      await target.installLocalPackage(package);

      final imported = (await target.getDocType(_moduleId, 'Asset'))!;
      expect(imported['kind'], 'sensitive');
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: target,
            moduleId: _moduleId,
            existing: imported,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final description = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == 'Description',
      );
      await tester.ensureVisible(description);
      await tester.enterText(description, 'Edited while retaining classification.');

      final save = find.text('Save DocType');
      await tester.scrollUntilVisible(
        save,
        260,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();

      final saved = (await target.getDocType(_moduleId, 'Asset'))!;
      expect(saved['description'], 'Edited while retaining classification.');
      expect(saved['kind'], 'sensitive');

      await target.close();
      target = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: targetPath,
        enforceLocalIdentity: false,
      );
      final reopened = (await target.getDocType(_moduleId, 'Asset'))!;
      expect(reopened['kind'], 'sensitive');
      expect(reopened['description'], 'Edited while retaining classification.');
    },
  );
}
