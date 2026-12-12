import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S051-FORM-SECTION source assertions. All definitions remain NOT_RUN under
// D-005; this suite uses disposable synthetic SQLite workspaces only.
const _moduleId = 'com.example.s051_form_sections';
const _ownerPassword = 'S051-Form-Sections-Owner-2026!';
const _memberPassword = 'S051-Form-Sections-Member-2026!';
const _scope = RecordScope(
  organizationId: 's051-org',
  companyId: 's051-company',
  branchId: 's051-branch',
);
const _namespace = 'extension.com_example_s051_form_sections.order';

Map<String, dynamic> _docType({bool sections = true}) => {
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': '$_namespace.label',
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
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Protected field',
      'labelKey': '$_namespace.secret',
    },
    {
      'name': 'quantity',
      'type': 'integer',
      'required': true,
      'minValue': 1,
      'label': 'Quantity',
      'labelKey': '$_namespace.quantity',
    },
    {
      'name': 'total',
      'type': 'integer',
      'required': true,
      'readOnly': true,
      'calculation': {
        'type': 'expression',
        'version': 1,
        'expression': {
          'op': 'add',
          'left': {'op': 'field', 'name': 'quantity'},
          'right': {'op': 'literal', 'value': '1'},
        },
        'rounding': 'reject',
      },
      'label': 'Total',
      'labelKey': '$_namespace.total',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': true,
      'label': 'Lines',
      'labelKey': '$_namespace.lines',
      'childDocType': {
        'name': 'OrderLine',
        'label': 'Order line',
        'labelKey': '$_namespace.order_line',
        'fields': [
          {
            'name': 'lineName',
            'type': 'text',
            'required': true,
            'maxLength': 80,
            'label': 'Line name',
            'labelKey': '$_namespace.line_name',
          },
        ],
      },
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'quantity', 'secret', 'total', 'lines'],
    'detailFields': ['title', 'quantity', 'total', 'lines'],
    if (sections)
      'formSections': [
        {
          'id': 'overview',
          'label': 'Overview',
          'labelKey': '$_namespace.section.overview',
          'fields': ['title', 'quantity'],
        },
        {
          'id': 'protected',
          'label': 'Protected details',
          'labelKey': '$_namespace.section.protected',
          'fields': ['secret'],
        },
        {
          'id': 'calculated',
          'label': 'Calculated and child values',
          'labelKey': '$_namespace.section.calculated',
          'fields': ['total', 'lines'],
        },
      ],
  },
};

Map<String, dynamic> _sealLocalPackage(Map<String, dynamic> source) {
  final payload = Map<String, dynamic>.from(source)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

Future<void> _revealBuilderControl(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      260,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
}

Future<Completer<bool?>> _openBuilder(
  WidgetTester tester,
  LocalExtensionStore store,
  Map<String, dynamic> metadata,
) async {
  final result = Completer<bool?>();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result.complete(
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => DocTypeBuilderPage(
                      store: store,
                      moduleId: _moduleId,
                      existing: metadata,
                    ),
                  ),
                ),
              );
            },
            child: const Text('Open S051 Builder'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open S051 Builder'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _saveBuilder(WidgetTester tester, Completer<bool?> result) async {
  final save = find.byKey(const ValueKey('s055-action-save'));
  await _revealBuilderControl(tester, save);
  await tester.runAsync(() => tester.tap(save.hitTestable()));
  final deadline = Stopwatch()..start();
  while (!result.isCompleted && deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    final snackbars = find.byType(SnackBar).evaluate().toList();
    if (snackbars.isNotEmpty) {
      final message = (snackbars.first.widget as SnackBar).content;
      fail('Builder rejected save: $message');
    }
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      fail('Unexpected schema review dialog during presentation-only save.');
    }
  }
  expect(result.isCompleted, isTrue, reason: 'Builder did not finish saving.');
  expect(await result.future, isTrue, reason: 'Builder did not confirm save.');
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S051-FORM01 legacy flat and typed sections validate one flattened order',
    () {
      final legacy = DocTypeDefinition.fromJson(_docType(sections: false));
      expect(legacy.formFields, [
        'title',
        'quantity',
        'secret',
        'total',
        'lines',
      ]);

      final sectionedJson = _docType();
      final sectioned = DocTypeDefinition.fromJson(sectionedJson);
      expect(sectioned.formFields, [
        'title',
        'quantity',
        'secret',
        'total',
        'lines',
      ]);
      expect(
        sectioned.fields.singleWhere((field) => field.name == 'total').readOnly,
        isTrue,
      );
      expect(
        sectioned.fields
            .singleWhere((field) => field.name == 'total')
            .calculation,
        isNotNull,
      );
      expect(
        sectioned.fields
            .singleWhere((field) => field.name == 'lines')
            .childDocType!
            .name,
        'OrderLine',
      );

      void expectInvalid(Map<String, dynamic> json) {
        expect(
          () => DocTypeDefinition.fromJson(json),
          throwsA(isA<ContractError>()),
        );
      }

      final explicitEmptySections =
          jsonDecode(jsonEncode(_docType(sections: false)))
              as Map<String, dynamic>;
      (explicitEmptySections['ui'] as Map<String, dynamic>)['formSections'] =
          <Map<String, dynamic>>[];
      expectInvalid(explicitEmptySections);

      final duplicateId =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (duplicateId['ui']['formSections'] as List)[1]['id'] = 'overview';
      expectInvalid(duplicateId);

      final duplicateField =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (duplicateField['ui']['formSections'] as List)[1]['fields'] = [
        'secret',
        'title',
      ];
      expectInvalid(duplicateField);

      final unknownField =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (unknownField['ui']['formSections'] as List)[0]['fields'] = ['unknown'];
      expectInvalid(unknownField);

      final wrongFlattening =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (wrongFlattening['ui']['formSections'] as List)[0]['fields'] = [
        'quantity',
        'title',
      ];
      expectInvalid(wrongFlattening);

      final unsafeId =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (unsafeId['ui']['formSections'] as List)[0]['id'] = '../hidden';
      expectInvalid(unsafeId);

      final unnamespacedLabel =
          jsonDecode(jsonEncode(sectionedJson)) as Map<String, dynamic>;
      (unnamespacedLabel['ui']['formSections'] as List)[0]['labelKey'] =
          'outside.section';
      expectInvalid(unnamespacedLabel);
    },
  );

  testWidgets('S051-FORM02 legacy flat metadata renders without migration', (
    tester,
  ) async {
    final store = (await tester.runAsync(() async {
      final temporary = await Directory.systemTemp.createTemp('s051_legacy_');
      addTearDown(() async {
        await temporary.delete(recursive: true);
      });
      final opened = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
        enforceLocalIdentity: false,
      );
      addTearDown(opened.close);
      return opened;
    }))!;
    final metadata = _docType(sections: false);
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: _moduleId,
          definition: DocTypeDefinition.fromJson(metadata),
          scope: _scope,
          previewOnly: true,
          initialValues: const {
            'title': 'Legacy title',
            'quantity': 2,
            'total': 3,
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('Quantity'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Overview'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'S051-BUILDER01 Builder reorder, save, reopen and preview keep records unchanged',
    (tester) async {
      final (store, original, before) = (await tester.runAsync(() async {
        final temporary = await Directory.systemTemp.createTemp(
          's051_builder_',
        );
        addTearDown(() async {
          await temporary.delete(recursive: true);
        });
        final store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
          enforceLocalIdentity: false,
        );
        addTearDown(store.close);
        await store.createExtension(
          moduleId: _moduleId,
          displayName: 'S051 Form Sections',
          description: 'Synthetic section layout fixture.',
        );
        final original = _docType();
        await store.saveDocType(original);
        await store.activate(_moduleId);
        final before = await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          recordId: 's051-layout-record',
          scope: _scope,
          values: {
            'title': 'Pump',
            'secret': 'never rendered to the member',
            'quantity': 2,
            'total': 3,
            'lines': [
              {'lineName': 'Bearing'},
            ],
          },
        );
        return (store, original, before);
      }))!;
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final saveResult = await _openBuilder(tester, store, original);
      await tester.scrollUntilVisible(
        find.text('Overview'),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Protected details'), findsOneWidget);
      expect(find.text('Calculated and child values'), findsOneWidget);

      final moveUp = find.byKey(
        const ValueKey('s051-section-move-up:calculated'),
      );
      // Move towards the first position, verifying the actual enabled control.
      for (var move = 0; move < 2; move++) {
        await _revealBuilderControl(tester, moveUp);
        if (tester.widget<IconButton>(moveUp).onPressed == null) break;
        await tester.tap(moveUp.hitTestable());
        await tester.pumpAndSettle();
      }
      await _revealBuilderControl(tester, moveUp);
      expect(tester.widget<IconButton>(moveUp).onPressed, isNull);
      await _saveBuilder(tester, saveResult);

      final saved = (await tester.runAsync(
        () => store.getDocType(_moduleId, 'Order'),
      ))!;
      final sections = (saved['ui']['formSections'] as List).cast<Map>().toList(
        growable: false,
      );
      expect(sections.first['id'], 'calculated');
      expect(saved['ui']['formFields'], [
        'total',
        'lines',
        'title',
        'quantity',
        'secret',
      ]);
      expect(saved['schemaVersion'], 1);
      expect(saved, isNot(contains('migrations')));

      final after = (await tester.runAsync(
        () => store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          recordId: before.recordId,
          scope: _scope,
        ),
      ))!;
      expect(after.values, before.values);
      expect(after.revision, before.revision);
      expect(after.updatedAtUtc, before.updatedAtUtc);

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('s051-reopened-builder'),
          home: DocTypeBuilderPage(
            store: store,
            moduleId: _moduleId,
            existing: saved,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Calculated and child values'),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Calculated and child values'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);

      final definition = DocTypeDefinition.fromJson(saved);
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _moduleId,
            definition: definition,
            scope: _scope,
            previewOnly: true,
            initialValues: before.values,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Calculated and child values'), findsOneWidget);
      expect(find.text('Protected details'), findsOneWidget);
      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Quantity'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Lines'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S051-BUILDER02 Builder creates a section from a legacy flat layout',
    (tester) async {
      final (store, legacy) = (await tester.runAsync(() async {
        final temporary = await Directory.systemTemp.createTemp(
          's051_add_section_',
        );
        addTearDown(() async {
          await temporary.delete(recursive: true);
        });
        final store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
          enforceLocalIdentity: false,
        );
        addTearDown(store.close);
        await store.createExtension(
          moduleId: _moduleId,
          displayName: 'S051 Legacy Layout',
          description: 'Synthetic legacy flat layout fixture.',
        );
        final legacy = _docType(sections: false);
        await store.saveDocType(legacy);
        return (store, legacy);
      }))!;
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final saveResult = await _openBuilder(tester, store, legacy);

      final addSection = find.byKey(const ValueKey('s051-section-add'));
      await _revealBuilderControl(tester, addSection);
      await tester.tap(addSection.hitTestable());
      await tester.pumpAndSettle();
      final sectionId = find.byKey(const ValueKey('s051-section-new-id'));
      final sectionLabel = find.byKey(const ValueKey('s051-section-new-label'));
      final createSection = find.byKey(const ValueKey('s051-section-create'));
      await _revealBuilderControl(tester, sectionId);
      await tester.enterText(sectionId, 'summary');
      await _revealBuilderControl(tester, sectionLabel);
      await tester.enterText(sectionLabel, 'Summary');
      await _revealBuilderControl(tester, createSection);
      await tester.tap(createSection.hitTestable());
      await tester.pumpAndSettle();
      final titleMembership = find.byKey(
        const ValueKey('s051-section-field:summary:title'),
      );
      await _revealBuilderControl(tester, titleMembership);
      expect(tester.widget<CheckboxListTile>(titleMembership).value, isFalse);
      await tester.tap(titleMembership.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(titleMembership).value, isTrue);

      await _saveBuilder(tester, saveResult);
      final saved = (await tester.runAsync(
        () => store.getDocType(_moduleId, 'Order'),
      ))!;
      final sections = (saved['ui']['formSections'] as List).cast<Map>().toList(
        growable: false,
      );
      final summary = sections.singleWhere(
        (section) => section['id'] == 'summary',
      );
      expect(summary['label'], 'Summary');
      expect(summary['fields'], contains('title'));
      final flattened = sections
          .expand((section) => (section['fields'] as List).cast<String>())
          .toList(growable: false);
      expect(saved['ui']['formFields'], flattened);
      expect(flattened.toSet().length, flattened.length);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'S051-BUNDLE01 bundle round-trip and malformed update are atomic',
    () async {
      final sourceDirectory = await Directory.systemTemp.createTemp(
        's051_source_',
      );
      final targetDirectory = await Directory.systemTemp.createTemp(
        's051_target_',
      );
      final source = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path:
            '${sourceDirectory.path}${Platform.pathSeparator}workspace.sqlite3',
        enforceLocalIdentity: false,
      );
      final target = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path:
            '${targetDirectory.path}${Platform.pathSeparator}workspace.sqlite3',
        enforceLocalIdentity: false,
      );
      addTearDown(() async {
        await source.close();
        await target.close();
        await sourceDirectory.delete(recursive: true);
        await targetDirectory.delete(recursive: true);
      });

      await source.createExtension(
        moduleId: _moduleId,
        displayName: 'S051 Round Trip',
        description: 'Declarative section bundle.',
      );
      await source.saveDocType(_docType());
      final exported = await source.exportLocalPackage(_moduleId);
      await target.installLocalPackage(exported);
      final installed = (await target.getDocType(_moduleId, 'Order'))!;
      expect(
        canonicalJson(installed['ui']['formSections']),
        canonicalJson(_docType()['ui']['formSections']),
      );
      final exportedAgain = await target.exportBundle(_moduleId);
      expect(
        exportedAgain.englishCatalog['$_namespace.section.overview'],
        'Overview',
      );
      expect(
        exportedAgain.englishCatalog['$_namespace.section.protected'],
        'Protected details',
      );

      await target.activate(_moduleId);
      await target.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        recordId: 's051-roundtrip-record',
        scope: _scope,
        values: {
          'title': 'Valve',
          'secret': 'sentinel',
          'quantity': 1,
          'total': 2,
          'lines': [
            {'lineName': 'Seal'},
          ],
        },
      );
      final beforeExtension = await target.getExtension(_moduleId);
      final beforeRecord = await target.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        recordId: 's051-roundtrip-record',
        scope: _scope,
      );
      final malformed =
          jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      final malformedDocType = (malformed['docTypes'] as List).first as Map;
      final malformedSections = malformedDocType['ui']['formSections'] as List;
      malformedSections.first['fields'] = ['unknownField'];
      malformed['manifest']['version'] = '0.2.0';
      await expectLater(
        target.installLocalPackage(_sealLocalPackage(malformed)),
        throwsA(isA<ContractError>()),
      );
      final afterExtension = await target.getExtension(_moduleId);
      expect(afterExtension?.version, beforeExtension?.version);
      expect(afterExtension?.state, beforeExtension?.state);
      expect(await target.getDocType(_moduleId, 'Order'), installed);
      final afterRecord = await target.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        recordId: 's051-roundtrip-record',
        scope: _scope,
      );
      expect(afterRecord?.values, beforeRecord?.values);
      expect(afterRecord?.revision, beforeRecord?.revision);
      expect(afterRecord?.updatedAtUtc, beforeRecord?.updatedAtUtc);
    },
  );

  testWidgets(
    'S051-PROJECTION01 S043 projection omits denied fields and empty sections',
    (tester) async {
      final (memberStore, memberRecord) = (await tester.runAsync(() async {
        final temporary = await Directory.systemTemp.createTemp('s051_policy_');
        addTearDown(() async {
          await temporary.delete(recursive: true);
        });
        final path =
            '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
        final seed = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: path,
          enforceLocalIdentity: false,
          singleInstance: false,
        );
        var seedClosed = false;
        addTearDown(() async {
          if (!seedClosed) await seed.close();
        });
        await seed.createLocalWorkspace(
          workspaceName: 'S051 Field Policy Workspace',
          ownerDisplayName: 'Workspace Owner',
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        await seed.createExtension(
          moduleId: _moduleId,
          displayName: 'S051 Form Sections',
          description: 'Synthetic field projection fixture.',
        );
        await seed.saveDocType(_docType());
        await seed.activate(_moduleId);
        await seed.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          recordId: 's051-policy-record',
          scope: _scope,
          values: {
            'title': 'Visible title',
            'secret': 'S051-FORM-SECTION-SENTINEL',
            'quantity': 2,
            'total': 3,
            'lines': [
              {'lineName': 'Bearing'},
            ],
          },
        );
        final member = await seed.createLocalUser(
          username: 's051-member',
          displayName: 'S051 Member',
          password: _memberPassword,
        );
        final role = await seed.createLocalRole(name: 'S051 Member Role');
        await seed.assignLocalRole(userId: member.userId, roleId: role.roleId);
        await seed.close();
        seedClosed = true;

        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        final transactions = LocalStoreTransactionCoordinator(database, path);
        addTearDown(transactions.close);
        final ownerIdentity = LocalIdentityRepository(
          transactions: transactions,
          enforceIdentity: true,
          clock: DateTime.now,
        );
        addTearDown(ownerIdentity.signOutLocalOwner);
        await ownerIdentity.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        final ownerSchema = LocalSchemaRepository(
          transactions: transactions,
          identity: ownerIdentity,
        );
        final rowPolicies = LocalRecordPermissionsRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
        );
        for (final operation in ['read', 'create', 'update']) {
          await rowPolicies.setPolicy(
            roleId: role.roleId,
            moduleId: _moduleId,
            docTypeName: 'Order',
            operation: operation,
            effect: 'ALLOW',
            predicate: {'op': 'true'},
          );
          await ownerIdentity.setLocalRolePermission(
            roleId: role.roleId,
            permission: 'platform.records.$operation',
            effect: LocalPermissionEffect.allow,
          );
        }
        await LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
        ).setPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Order',
          fieldPath: 'title',
          operation: 'read',
          effect: 'ALLOW',
        );

        final memberStore = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: path,
          enforceLocalIdentity: true,
          singleInstance: false,
        );
        addTearDown(() async {
          memberStore.signOutLocalOwner();
          await memberStore.close();
        });
        await memberStore.internalAuthenticateLocalUser(
          username: 's051-member',
          password: _memberPassword,
        );
        final memberRecord = (await memberStore.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          recordId: 's051-policy-record',
          scope: _scope,
        ))!;
        expect(memberRecord.values, {'title': 'Visible title'});
        expect(memberRecord.readableFields, isNull);
        expect(memberRecord.writableFields, isNull);
        expect(memberRecord.creatableFields, isNull);
        expect(memberRecord.localFormPermissions?.readableFields, {'title'});
        expect(memberRecord.localFormPermissions?.writableFields, isEmpty);
        expect(memberRecord.localFormPermissions?.creatableFields, isEmpty);
        return (memberStore, memberRecord);
      }))!;
      final definition = DocTypeDefinition.fromJson(_docType());
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: memberStore,
            moduleId: _moduleId,
            definition: definition,
            scope: _scope,
            record: memberRecord,
            readableFields: memberRecord.readableFields,
            writableFields: memberRecord.writableFields,
            creatableFields: memberRecord.creatableFields,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Protected details'), findsNothing);
      expect(find.text('Protected field'), findsNothing);
      expect(find.text('S051-FORM-SECTION-SENTINEL'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
