import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

const _moduleId = 'com.example.stage025_ui_installation';

class _NoNetworkOverrides extends HttpOverrides {
  var clientCreations = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clientCreations++;
    throw StateError('Local package installation must not use the network.');
  }
}

Future<void> _openStudio(WidgetTester tester) async {
  final header = find.byKey(const ValueKey('workspace-sidebar-header'));
  if (header.hitTestable().evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
  }
  final group = find.byKey(const ValueKey('workspace-group-applications'));
  final control = tester.widget<IconButton>(group);
  if (control.tooltip?.startsWith('Expand ') == true) {
    await tester.tap(group);
    await tester.pumpAndSettle();
  }
  final item = find.byKey(const ValueKey('workspace-nav-studio'));
  if (item.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      item,
      100,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('ventio-sidebar')),
        matching: find.byType(Scrollable),
      ),
    );
  }
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  late LocalCommandQueue queue;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage025_ui_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}commands.sqlite3',
    );
  });

  tearDown(() async {
    await queue.close();
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets('valid local package installs as a visible draft app', (
    tester,
  ) async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Local Inventory',
      description: '',
    );
    await store.saveDocType({
      'name': 'Item',
      'moduleId': _moduleId,
      'schemaVersion': 1,
      'kind': 'operational',
      'label': 'Item',
      'labelKey': 'extension.com_example_stage025_ui_installation.item.label',
      'operations': ['read', 'create', 'update'],
      'permissions': {
        'read': 'extension.com_example_stage025_ui_installation.item.read',
        'create': 'extension.com_example_stage025_ui_installation.item.create',
        'update': 'extension.com_example_stage025_ui_installation.item.update',
      },
      'fields': [
        {
          'name': 'label',
          'type': 'text',
          'required': true,
          'maxLength': 100,
          'label': 'Label',
          'labelKey':
              'extension.com_example_stage025_ui_installation.item.field.label',
        },
      ],
      'ui': {
        'listColumns': ['label'],
        'formFields': ['label'],
        'detailFields': ['label'],
      },
    });
    final package = await store.exportLocalPackage(_moduleId);
    await store.remove(_moduleId);
    final previousOverrides = HttpOverrides.current;
    final offline = _NoNetworkOverrides();
    HttpOverrides.global = offline;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtensionStudioPage(
          store: store,
          queue: queue,
          standaloneMode: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openStudio(tester);
    await tester.tap(
      find.byKey(const ValueKey('application-studio-import-application')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, jsonEncode(package));
    await tester.tap(find.text('Validate package'));
    await tester.pumpAndSettle();

    expect(find.text('Review application package'), findsOneWidget);
    final install = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Install on this device'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(install.onPressed, isNotNull);
    await tester.tap(find.text('Install on this device'));
    await tester.pumpAndSettle();

    expect((await store.getExtension(_moduleId))?.state, ExtensionState.draft);
    expect((await store.listDocTypes(_moduleId)).single['name'], 'Item');
    expect(find.text('Item'), findsWidgets);
    expect(offline.clientCreations, 0);
    expect(tester.takeException(), isNull);
  });
}
