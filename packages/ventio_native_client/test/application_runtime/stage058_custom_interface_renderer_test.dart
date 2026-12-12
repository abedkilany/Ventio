// S058 native custom interface rendering assertions. Source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/page_layout_renderer.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

const _moduleId = 'com.example.s058_interfaces';
const _namespace = 'extension.com_example_s058_interfaces';
const _scope = RecordScope(
  organizationId: 's058-org',
  companyId: 's058-company',
  branchId: 's058-branch',
);
const _owner = 's058-interface-owner';
const _ownerPassword = 'S058-Interface-Owner-Password-2026!';
const _reader = 's058-interface-reader';
const _readerPassword = 'S058-Interface-Reader-Password-2026!';
const _action = {
  'id': 'open-assets',
  'labelKey': '$_namespace.asset.actions.label_4f70656e20617373657473',
  'placement': 'listToolbar',
  'kind': 'openList',
  'targetDocType': 'Asset',
};

Map<String, dynamic> _assetMetadata() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': '$_namespace.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': '$_namespace.asset.read',
    'create': '$_namespace.asset.create',
    'update': '$_namespace.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': '$_namespace.asset.name',
    },
    {
      'name': 'amount',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Amount',
      'labelKey': '$_namespace.asset.amount',
    },
    {
      'name': 'confidentialBalance',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Private balance',
      'labelKey': '$_namespace.asset.private_balance',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount', 'confidentialBalance'],
    'formFields': ['name', 'amount', 'confidentialBalance'],
    'detailFields': ['name', 'amount', 'confidentialBalance'],
    'actions': {
      'version': 1,
      'items': [_action],
    },
    'pageLayout': {
      'version': 1,
      'root': {
        'id': 'root',
        'type': 'container',
        'direction': 'column',
        'children': [
          {'id': 'asset-heading', 'type': 'text', 'value': 'Asset overview'},
          {
            'id': 'asset-list',
            'type': 'list',
            'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
          },
          {
            'id': 'asset-form',
            'type': 'form',
            'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
          },
          {'id': 'asset-action', 'type': 'action', 'actionId': 'open-assets'},
        ],
      },
    },
  },
};

Map<String, dynamic> _dashboardMetadata() => {
  'name': 'Dashboard',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Dashboard',
  'labelKey': '$_namespace.dashboard.label',
  'operations': ['read'],
  'permissions': {'read': '$_namespace.dashboard.read'},
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': '$_namespace.dashboard.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageLayout': {
      'version': 1,
      'root': {
        'id': 'root',
        'type': 'container',
        'direction': 'row',
        'children': [
          {
            'id': 'summary',
            'type': 'section',
            'title': 'Asset summary',
            'direction': 'column',
            'children': [
              {
                'id': 'summary-text',
                'type': 'text',
                'value': 'Authorized assets',
              },
              {
                'id': 'asset-count',
                'type': 'metric',
                'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
                'aggregation': 'count',
              },
              {
                'id': 'amount-total',
                'type': 'metric',
                'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
                'aggregation': 'sum',
                'field': 'amount',
              },
              {
                'id': 'private-total',
                'type': 'metric',
                'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
                'aggregation': 'sum',
                'field': 'confidentialBalance',
              },
              {
                'id': 'asset-table',
                'type': 'table',
                'binding': {'moduleId': _moduleId, 'docType': 'Asset'},
                'columns': ['name', 'amount', 'confidentialBalance'],
              },
            ],
          },
        ],
      },
    },
  },
};

Future<LocalExtensionStore> _openStore(String path) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  enforceLocalIdentity: true,
  singleInstance: false,
);

Future<({Directory directory, LocalExtensionStore store})> _openFixture({
  int recordCount = 1,
}) async {
  final directory = await Directory.systemTemp.createTemp('s058-layout-');
  final path = '${directory.path}/workspace.sqlite3';
  final store = await _openStore(path);
  await store.createLocalWorkspace(
    workspaceName: 'S058 interface workspace',
    ownerDisplayName: 'S058 Interface Owner',
    username: _owner,
    password: _ownerPassword,
  );
  await store.authenticateLocalOwner(
    username: _owner,
    password: _ownerPassword,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S058 interfaces',
    description: 'Synthetic declarative interface fixtures.',
  );
  await store.saveDocType(_assetMetadata());
  await store.saveDocType(_dashboardMetadata());
  final package = await store.exportLocalPackage(_moduleId);
  await store.remove(_moduleId);
  await store.installLocalPackage(package);
  await store.activate(_moduleId);
  for (var index = 0; index < recordCount; index++) {
    await LocalApplicationService(store).createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'asset-${index + 1}',
      values: {
        'name': index == 0 ? 'Visible asset' : 'Asset ${index + 1}',
        'amount': 4.25,
        'confidentialBalance': 92.50,
      },
    );
  }
  return (directory: directory, store: store);
}

Future<void> _prepareReader(
  LocalExtensionStore store,
  String databasePath,
) async {
  final reader = await store.createLocalUser(
    username: _reader,
    displayName: 'S058 Interface Reader',
    password: _readerPassword,
  );
  final role = await store.createLocalRole(name: 'S058 Interface Reader');
  await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
  for (final permission in const [
    'platform.records.read',
    'platform.extensions.read',
  ]) {
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: permission,
      effect: LocalPermissionEffect.allow,
    );
  }
  // Reading the explicitly authorized fields is not a row-level grant.
  await store.setLocalRecordPolicy(
    roleId: role.roleId,
    moduleId: _moduleId,
    docTypeName: 'Asset',
    operation: 'read',
    effect: 'ALLOW',
    predicate: const {'op': 'true'},
  );
  final workspace = await store.getLocalWorkspaceInfo();
  final database = await databaseFactoryFfiNoIsolate.openDatabase(databasePath);
  for (final field in const ['name', 'amount']) {
    await database.insert(
      localRecordFieldPoliciesTableName,
      {
        'workspace_id': workspace!.workspaceId,
        'role_id': role.roleId,
        'module_id': _moduleId,
        'doctype_name': 'Asset',
        'field_path': field,
        'operation': 'read',
        'effect': 'ALLOW',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
  await database.close();
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 80; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _closeFixture(
  WidgetTester tester,
  ({Directory directory, LocalExtensionStore store}) fixture,
) async {
  await tester.runAsync(() async {
    fixture.store.signOutLocalOwner();
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S058-RUNTIME01 contrasting native pages render configured component allowlist',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      final bundle = await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      );
      final asset = bundle!.docTypes.singleWhere(
        (item) => item.name == 'Asset',
      );
      final dashboard = bundle.docTypes.singleWhere(
        (item) => item.name == 'Dashboard',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: asset,
            scope: _scope,
            previewOnly: true,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('Asset overview'));
      expect(find.text('Asset overview'), findsOneWidget);
      final listPreview = find.byKey(
        const ValueKey('s058-list-preview:asset-list'),
      );
      expect(listPreview, findsOneWidget);
      expect(
        find.descendant(of: listPreview, matching: find.text('Asset')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: listPreview,
          matching: find.text('Sample data only · Preview'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: listPreview, matching: find.text('Example 1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: listPreview, matching: find.text('Example 2')),
        findsOneWidget,
      );
      expect(find.text('Visible asset'), findsNothing);
      final formPreview = find.byKey(
        const ValueKey('s056-form-preview:asset-form'),
      );
      expect(formPreview, findsOneWidget);
      expect(
        find.descendant(of: formPreview, matching: find.text('Asset')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: dashboard,
            scope: _scope,
            previewOnly: true,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('Asset summary'));
      expect(find.text('Authorized assets'), findsOneWidget);
      final tablePreview = find.byKey(
        const ValueKey('s058-table-preview:asset-table'),
      );
      expect(tablePreview, findsOneWidget);
      expect(
        find.descendant(of: tablePreview, matching: find.text('Asset')),
        findsOneWidget,
      );
      final countPreview = find.byKey(
        const ValueKey('s058-metric-preview:asset-count'),
      );
      expect(countPreview, findsOneWidget);
      expect(
        find.descendant(of: countPreview, matching: find.text('Records')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: countPreview, matching: find.text('2')),
        findsOneWidget,
      );
      final amountPreview = find.byKey(
        const ValueKey('s058-metric-preview:amount-total'),
      );
      expect(amountPreview, findsOneWidget);
      expect(
        find.descendant(
          of: amountPreview,
          matching: find.text('Amount · Sum'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: amountPreview, matching: find.text('30')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S058-RUNTIME02 projected tables and metrics hide unauthorized values',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      final databasePath = '${fixture.directory.path}/workspace.sqlite3';
      await tester.runAsync(() async {
        await _prepareReader(fixture.store, databasePath);
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: _reader,
          password: _readerPassword,
        );
      });
      final bundle = await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      );
      final dashboard = bundle!.docTypes.singleWhere(
        (item) => item.name == 'Dashboard',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: dashboard,
            scope: _scope,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('Visible asset'));

      expect(find.text('Visible asset'), findsOneWidget);
      expect(find.text('4.25'), findsWidgets);
      expect(find.text('Private balance'), findsNothing);
      expect(find.text('92.5'), findsNothing);
      expect(find.text('92.50'), findsNothing);
      expect(find.text('Unavailable'), findsOneWidget);
    },
  );

  testWidgets(
    'S058-RUNTIME03 row layouts stack below the responsive breakpoint',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      final bundle = await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      );
      final dashboard = bundle!.docTypes.singleWhere(
        (item) => item.name == 'Dashboard',
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in [const Size(390, 844), const Size(1280, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: PageLayoutRenderer(
              store: fixture.store,
              applicationService: LocalApplicationService(fixture.store),
              moduleId: _moduleId,
              definition: dashboard,
              scope: _scope,
              previewOnly: true,
            ),
          ),
        );
        if (size.width < 640) {
          await _pumpUntilFound(
            tester,
            find.byKey(const ValueKey('s058-layout-column:root')),
          );
        } else {
          await _pumpUntilFound(
            tester,
            find.byKey(const ValueKey('s058-layout-row:root')),
          );
        }
      }
    },
  );

  testWidgets(
    'S058-RUNTIME04 bounded results show an explicit overflow notice',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(recordCount: pageLayoutRecordLimit + 1),
      ))!;
      addTearDown(() => _closeFixture(tester, fixture));
      final bundle = await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      );
      final dashboard = bundle!.docTypes.singleWhere(
        (item) => item.name == 'Dashboard',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: dashboard,
            scope: _scope,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text(pageLayoutOverflowNotice));

      expect(find.text(pageLayoutOverflowNotice), findsWidgets);
      expect(find.text('50+'), findsOneWidget);
    },
  );
}
