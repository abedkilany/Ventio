import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

class _NoNetworkOverrides extends HttpOverrides {
  var clientCreations = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clientCreations++;
    throw StateError('Local dependency review must not use the network.');
  }
}

const _candidateModule = 'com.example.stage023_candidate_package';

Future<String> _candidatePackageJson(LocalExtensionStore store) async {
  await store.createExtension(
    moduleId: _candidateModule,
    displayName: 'Candidate Package',
    description: '',
  );
  await store.saveDocType({
    'name': 'Item',
    'moduleId': _candidateModule,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Item',
    'labelKey': 'extension.com_example_stage023_candidate_package.item.label',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': 'extension.com_example_stage023_candidate_package.item.read',
      'create': 'extension.com_example_stage023_candidate_package.item.create',
      'update': 'extension.com_example_stage023_candidate_package.item.update',
    },
    'fields': [
      {
        'name': 'label',
        'type': 'text',
        'required': true,
        'maxLength': 100,
        'label': 'Label',
        'labelKey':
            'extension.com_example_stage023_candidate_package.item.field.label',
      },
    ],
    'ui': {
      'listColumns': ['label'],
      'formFields': ['label'],
    },
  });
  return jsonEncode(await store.exportLocalPackage(_candidateModule));
}

Map<String, dynamic> _seal(Map<String, dynamic> packageJson) {
  final payload = Map<String, dynamic>.from(packageJson)
    ..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

Future<void> _openStudio(WidgetTester tester) async {
  final header = find.byKey(const ValueKey('workspace-sidebar-header'));
  if (header.hitTestable().evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
  }
  final group = find.byKey(const ValueKey('workspace-group-applications'));
  final groupControl = tester.widget<IconButton>(group);
  if (groupControl.tooltip?.startsWith('Expand ') == true) {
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
    directory = await Directory.systemTemp.createTemp('ventio_stage023_ui_');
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

  testWidgets(
    'package review shows actionable missing dependency without network',
    (tester) async {
      final packageJson =
          jsonDecode(await _candidatePackageJson(store))
              as Map<String, dynamic>;
      final manifest = packageJson['manifest'] as Map<String, dynamic>;
      manifest['dependencies'] = ['com.example.stage023_missing'];
      packageJson['dependencyVersions'] = {
        'com.example.stage023_missing': '1.0.0',
      };
      final source = jsonEncode(_seal(packageJson));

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
      await tester.enterText(find.byType(TextField).first, source);
      await tester.tap(find.text('Validate package'));
      await tester.pumpAndSettle();

      expect(find.text('Review application package'), findsOneWidget);
      expect(find.textContaining('MISSING_DEPENDENCY:'), findsWidgets);
      final install = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Install on this device'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(install.onPressed, isNull);
      expect(
        (await store.getExtension(_candidateModule))?.state,
        ExtensionState.draft,
      );
      expect(offline.clientCreations, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'package review shows platform requirement and blocks incompatible install',
    (tester) async {
      final packageJson =
          jsonDecode(await _candidatePackageJson(store))
              as Map<String, dynamic>;
      await store.remove(_candidateModule);
      (packageJson['manifest'] as Map<String, dynamic>)['minPlatformApi'] =
          '99.0.0';
      final source = jsonEncode(_seal(packageJson));
      expect(
        store.parseLocalPackage(_seal(packageJson)).manifest.minPlatformApi,
        '99.0.0',
      );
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
      await tester.enterText(find.byType(TextField).first, source);
      await tester.tap(find.text('Validate package'));
      await tester.pumpAndSettle();

      expect(find.text('Review application package'), findsOneWidget);
      expect(
        find.text(
          'Required platform API: 99.0.0. Detected platform API: $currentPlatformApiVersion.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'This package requires a newer platform version and cannot be installed here.',
        ),
        findsOneWidget,
      );
      final install = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Install on this device'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(install.onPressed, isNull);
      expect(await store.getExtension(_candidateModule), isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
