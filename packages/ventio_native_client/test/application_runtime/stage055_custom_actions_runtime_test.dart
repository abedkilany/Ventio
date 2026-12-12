// S055 trusted local action runtime assertions. NOT_RUN under D-005.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_grid_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_ui_action_dispatcher.dart';

const _moduleId = 'com.example.s055_actions_runtime';
const _scope = RecordScope(
  organizationId: 's055-runtime-org',
  companyId: 's055-runtime-company',
  branchId: 's055-runtime-branch',
);

Map<String, dynamic> _docType(
  String name, {
  List<Map<String, dynamic>> actions = const [],
}) {
  final slug = name.toLowerCase();
  final namespace = 'extension.com_example_s055_actions_runtime.$slug';
  return {
    'name': name,
    'moduleId': _moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': name,
    'labelKey': '$namespace.label',
    'operations': ['read', 'create', 'update', 'delete'],
    'permissions': {
      'read': '$namespace.read',
      'create': '$namespace.create',
      'update': '$namespace.update',
      'delete': '$namespace.delete',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 80,
        'label': 'Title',
        'labelKey': '$namespace.title',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title'],
      'detailFields': ['title'],
      if (actions.isNotEmpty) 'actions': {'version': 1, 'items': actions},
    },
  };
}

Map<String, dynamic> _action({
  required String id,
  required String kind,
  required String placement,
  required String targetDocType,
  required String labelText,
}) => {
  'id': id,
  'labelKey':
      'extension.com_example_s055_actions_runtime.order.actions.label_${ascii.encode(labelText).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}',
  'placement': placement,
  'kind': kind,
  'targetDocType': targetDocType,
};

Future<({Directory directory, String path, LocalExtensionStore store})>
_openInstalledFixture({bool enforceLocalIdentity = false}) async {
  final directory = await Directory.systemTemp.createTemp('s055-runtime-');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: enforceLocalIdentity,
  );
  if (enforceLocalIdentity) {
    await store.createLocalWorkspace(
      workspaceName: 'S055 action workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: 'S055-Local-Owner-Password-2026!',
    );
    await store.authenticateLocalOwner(
      username: 'workspace-owner',
      password: 'S055-Local-Owner-Password-2026!',
    );
  }
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S055 action fixture',
    description: 'Disposable declarative action fixture.',
  );
  await store.saveDocType(
    _docType(
      'Order',
      actions: [
        _action(
          id: 'open-invoices',
          kind: 'openList',
          placement: 'listToolbar',
          targetDocType: 'Invoice',
          labelText: 'Open invoices',
        ),
        _action(
          id: 'open-order',
          kind: 'openRecord',
          placement: 'listRow',
          targetDocType: 'Order',
          labelText: 'Open order',
        ),
      ],
    ),
  );
  await store.saveDocType(_docType('Invoice'));
  final package = await store.exportLocalPackage(_moduleId);
  await store.remove(_moduleId);
  await store.installLocalPackage(package);
  await store.activate(_moduleId);
  return (directory: directory, path: path, store: store);
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S055-RUN01 trusted list action resolves and opens an installed same-app target',
    (tester) async {
      final fixture = (await tester.runAsync(() => _openInstalledFixture()))!;
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final bundle = (await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      ))!;
      final order = bundle.docTypes.singleWhere((type) => type.name == 'Order');

      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordGridPage(
            store: fixture.store,
            moduleId: _moduleId,
            definition: order,
            scope: _scope,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        bundle
            .englishCatalog['extension.com_example_s055_actions_runtime.order.actions.label_4f70656e20696e766f69636573'],
        'Open invoices',
      );
      await tester.tap(find.byKey(const ValueKey('s055-actions-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s055-action:open-invoices')));
      await tester.pumpAndSettle();
      expect(find.text('Invoice'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.runAsync(() => fixture.store.disable(_moduleId));
      await tester.tap(find.byKey(const ValueKey('s055-actions-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s055-action:open-invoices')));
      await tester.pumpAndSettle();
      expect(find.text('Action unavailable.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'S055-AUTH01 direct invocation without current authenticated identity fails generically',
    () async {
      final fixture = await _openInstalledFixture();
      await fixture.store.close();
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: fixture.path,
        enforceLocalIdentity: true,
      );
      addTearDown(() async {
        await store.close();
        await fixture.directory.delete(recursive: true);
      });
      final action = LocalUiActionDefinition.fromJson(
        _action(
          id: 'open-invoices',
          kind: 'openList',
          placement: 'listToolbar',
          targetDocType: 'Invoice',
          labelText: 'Open invoices',
        ),
      );
      await expectLater(
        LocalUiActionDispatcher(store, _scope).prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listToolbar',
          action: action,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_ACTION_UNAVAILABLE',
          ),
        ),
      );
    },
  );

  test(
    'S055-AUTH02 action rechecks current store identity after session revocation',
    () async {
      final fixture = await _openInstalledFixture(enforceLocalIdentity: true);
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final action = (await fixture.store.readInstalledBundle(_moduleId))
          .docTypes
          .singleWhere((type) => type.name == 'Order')
          .actions
          .singleWhere((item) => item.id == 'open-invoices');
      final dispatcher = LocalUiActionDispatcher(fixture.store, _scope);
      expect(
        (await dispatcher.prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listToolbar',
          action: action,
        )).target.name,
        'Invoice',
      );

      fixture.store.signOutLocalOwner();
      await expectLater(
        dispatcher.prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listToolbar',
          action: action,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_ACTION_UNAVAILABLE',
          ),
        ),
      );
    },
  );

  test(
    'S055-TARGET01 stale or caller-substituted action metadata fails closed',
    () async {
      final fixture = await _openInstalledFixture();
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final substituted = LocalUiActionDefinition.fromJson(
        _action(
          id: 'open-invoices',
          kind: 'openList',
          placement: 'listToolbar',
          targetDocType: 'Order',
          labelText: 'Open invoices',
        ),
      );
      final unknown = LocalUiActionDefinition.fromJson({
        ...substituted.toJson(),
        'id': 'unknown-action',
        'targetDocType': 'Invoice',
      });
      for (final invalid in [substituted, unknown]) {
        await expectLater(
          LocalUiActionDispatcher(fixture.store, _scope).prepare(
            moduleId: _moduleId,
            sourceDocType: 'Order',
            placement: 'listToolbar',
            action: invalid,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_ACTION_UNAVAILABLE',
            ),
          ),
        );
      }
    },
  );

  test(
    'S055-TARGET02 disabled package and stale record revision fail closed',
    () async {
      final fixture = await _openInstalledFixture();
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final bundle = await fixture.store.readInstalledBundle(_moduleId);
      final order = bundle.docTypes.singleWhere((type) => type.name == 'Order');
      final rowAction = order.actions.singleWhere(
        (item) => item.id == 'open-order',
      );
      final record = await fixture.store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 's055-order-1',
        values: {'title': 'Original'},
      );
      final dispatcher = LocalUiActionDispatcher(fixture.store, _scope);
      expect(
        (await dispatcher.prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listRow',
          action: rowAction,
          record: record,
        )).record?.recordId,
        record.recordId,
      );
      final changed = await fixture.store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Order',
        scope: _scope,
        recordId: record.recordId,
        expectedRevision: record.revision,
        values: {'title': 'Changed'},
      );
      await expectLater(
        dispatcher.prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listRow',
          action: rowAction,
          record: record,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_ACTION_UNAVAILABLE',
          ),
        ),
      );
      await expectLater(
        fixture.store.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
          recordId: record.recordId,
          expectedRevision: record.revision,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'RECORD_REVISION_CONFLICT',
          ),
        ),
      );
      expect(
        (await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
          recordId: record.recordId,
        ))?.revision,
        changed.revision,
      );
      await fixture.store.disable(_moduleId);
      await expectLater(
        dispatcher.prepare(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listRow',
          action: rowAction,
          record: changed,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_ACTION_UNAVAILABLE',
          ),
        ),
      );
    },
  );

  test(
    'S055-IDEM01 repeated in-flight action is suppressed until native handling completes',
    () async {
      final fixture = await _openInstalledFixture();
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final action = (await fixture.store.readInstalledBundle(_moduleId))
          .docTypes
          .singleWhere((type) => type.name == 'Order')
          .actions
          .singleWhere((item) => item.id == 'open-invoices');
      final dispatcher = LocalUiActionDispatcher(fixture.store, _scope);
      final pending = Completer<void>();
      final started = Completer<void>();
      var calls = 0;
      final first = dispatcher.run<int>(
        moduleId: _moduleId,
        sourceDocType: 'Order',
        placement: 'listToolbar',
        action: action,
        perform: (_) async {
          calls++;
          started.complete();
          await pending.future;
          return calls;
        },
      );
      await started.future.timeout(const Duration(seconds: 5));
      final duplicate = await dispatcher.run<int>(
        moduleId: _moduleId,
        sourceDocType: 'Order',
        placement: 'listToolbar',
        action: action,
        perform: (_) async => ++calls,
      );
      expect(duplicate, isNull);
      expect(calls, 1);
      pending.complete();
      await first;
      expect(calls, 1);
    },
  );

  test(
    'S055-FAIL01 native handling failure is sanitized to the generic action error',
    () async {
      final fixture = await _openInstalledFixture();
      addTearDown(() async {
        await fixture.store.close();
        await fixture.directory.delete(recursive: true);
      });
      final action = (await fixture.store.readInstalledBundle(_moduleId))
          .docTypes
          .singleWhere((type) => type.name == 'Order')
          .actions
          .singleWhere((item) => item.id == 'open-invoices');
      await expectLater(
        LocalUiActionDispatcher(fixture.store, _scope).run<void>(
          moduleId: _moduleId,
          sourceDocType: 'Order',
          placement: 'listToolbar',
          action: action,
          perform: (_) async => throw StateError('protected-value-sentinel'),
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.message,
            'message',
            'The local action is unavailable under the current policy.',
          ),
        ),
      );
    },
  );
}
