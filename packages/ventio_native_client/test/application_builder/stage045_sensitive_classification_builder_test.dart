import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_customization_package.dart';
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

  late LocalExtensionStore target;
  late String targetPath;
  late Map<String, dynamic> imported;

  setUp(() async {
    final temporary = await Directory.systemTemp.createTemp(
      's045_sensitive_classification_',
    );
    addTearDown(() async {
      await temporary.delete(recursive: true);
    });
    final sourcePath =
        '${temporary.path}${Platform.pathSeparator}source.sqlite3';
    targetPath = '${temporary.path}${Platform.pathSeparator}target.sqlite3';
    final source = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: sourcePath,
      enforceLocalIdentity: false,
    );
    addTearDown(source.close);
    target = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: targetPath,
      enforceLocalIdentity: false,
    );
    addTearDown(() async {
      await target.close();
    });

    await source.createExtension(
      moduleId: _moduleId,
      displayName: 'Sensitive classification fixture',
      description: 'Synthetic package source.',
    );
    await source.saveDocType(_sensitiveDocType());
    final package = await source.exportLocalPackage(_moduleId);
    final payload = Map<String, dynamic>.of(package)..remove('packageSha256');
    expect(
      () => ExtensionBundle.fromJson(payload),
      throwsA(
        isA<ContractError>().having(
          (error) => error.code,
          'code',
          'INVALID_EXTENSION_BUNDLE',
        ),
      ),
    );
    await target.installLocalPackage(package);
    imported = (await target.getDocType(_moduleId, 'Asset'))!;
  });

  testWidgets(
    'S045-CLASSIFICATION-01 imported sensitive DocType stays sensitive after Builder edit and reopen',
    (tester) async {
      expect(imported['kind'], 'sensitive');
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saveResult = Completer<bool?>();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saveResult.complete(
                    await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => DocTypeBuilderPage(
                          store: target,
                          moduleId: _moduleId,
                          existing: imported,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open S045 Builder'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open S045 Builder'));
      await tester.pumpAndSettle();

      final description = find.widgetWithText(TextFormField, 'Description');
      await tester.ensureVisible(description);
      await tester.enterText(
        description,
        'Edited while retaining classification.',
      );

      final save = find.byKey(const ValueKey('s055-action-save'));
      final builderScroll = find.descendant(
        of: find.byKey(const ValueKey('doctype-builder-scroll')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        save,
        260,
        scrollable: builderScroll,
      );
      await Scrollable.ensureVisible(tester.element(save), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);
      await tester.runAsync(() => tester.tap(save.hitTestable()));
      final deadline = Stopwatch()..start();
      while (!saveResult.isCompleted &&
          deadline.elapsed < const Duration(seconds: 8)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        final snackbars = find.byType(SnackBar).evaluate().toList();
        if (snackbars.isNotEmpty) {
          fail(
            'Builder rejected save: ${(snackbars.first.widget as SnackBar).content}',
          );
        }
        if (find.byType(AlertDialog).evaluate().isNotEmpty) {
          fail('Unexpected schema review during metadata-only edit.');
        }
      }
      expect(saveResult.isCompleted, isTrue);
      expect(await saveResult.future, isTrue);
      await tester.pumpAndSettle();

      final saved = (await tester.runAsync(
        () => target.getDocType(_moduleId, 'Asset'),
      ))!;
      expect(saved['description'], 'Edited while retaining classification.');
      expect(saved['kind'], 'sensitive');

      final reopened = (await tester.runAsync(() async {
        await target.close();
        target = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: targetPath,
          enforceLocalIdentity: false,
        );
        return target.getDocType(_moduleId, 'Asset');
      }))!;
      expect(reopened['kind'], 'sensitive');
      expect(reopened['description'], 'Edited while retaining classification.');
    },
  );

  test(
    'S045 sensitive local package reads, customizes, releases and reopens',
    () async {
      final base = await target.readInstalledBundle(_moduleId);
      expect(base.docTypes.single.kind, 'sensitive');

      final digest = sha256
          .convert(utf8.encode(canonicalJson(base.toJson())))
          .toString();
      final customization = LocalCustomizationPackage.create(
        overlay: MetadataCustomization.fromJson({
          'contractVersion': 1,
          'moduleId': _moduleId,
          'moduleVersion': base.version,
          'docType': 'Asset',
          'baseSha256': digest,
          'fields': [
            {
              'name': 'custom_reference',
              'type': 'text',
              'required': false,
              'maxLength': 40,
              'label': 'Reference',
              'labelKey':
                  'extension.com_example_s045_sensitive_classification.custom.asset.reference',
              'readPermission': '$_namespace.read',
              'writePermission': '$_namespace.update',
            },
          ],
          'properties': <String, dynamic>{},
          'ui': <String, dynamic>{},
        }),
        createdAtUtc: DateTime.utc(2026, 12, 3),
      );
      await target.importCustomization(customization.toJson());
      final effective = (await target.getDocType(_moduleId, 'Asset'))!;
      expect(effective['kind'], 'sensitive');
      expect(
        (effective['fields'] as List).map((field) => (field as Map)['name']),
        contains('custom_reference'),
      );

      final release = await target.releaseExtensionVersion(_moduleId);
      expect(
        ((release.snapshotJson['docTypes'] as List).single as Map)['kind'],
        'sensitive',
      );
      expect(
        (await target.listExtensionVersions(_moduleId)).single.version,
        release.version,
      );
      expect(
        (await target.readInstalledBundle(_moduleId)).docTypes.single.kind,
        'sensitive',
      );

      await target.close();
      target = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: targetPath,
        enforceLocalIdentity: false,
      );
      expect(
        (await target.readInstalledBundle(_moduleId)).docTypes.single.kind,
        'sensitive',
      );
      expect(
        (await target.listExtensionVersions(_moduleId)).single.version,
        release.version,
      );
      expect(
        (await target.getDocType(_moduleId, 'Asset'))!['kind'],
        'sensitive',
      );
    },
  );
}
