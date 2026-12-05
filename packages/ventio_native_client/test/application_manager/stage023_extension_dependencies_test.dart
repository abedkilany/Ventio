import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

class _NoNetworkOverrides extends HttpOverrides {
  var clientCreations = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clientCreations++;
    throw StateError('Dependency preview must remain offline.');
  }
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage023_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}extensions.sqlite3',
      enforceLocalIdentity: false,
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> addExtension(
    String moduleId, {
    String version = '1.0.0',
    Map<String, String> dependencies = const {},
  }) => store.createExtension(
    moduleId: moduleId,
    displayName: moduleId,
    description: '',
    version: version,
    dependencies: dependencies,
  );

  test(
    'chain and diamond resolve to one deterministic activation order',
    () async {
      await addExtension('com.example.stage023_base');
      await addExtension(
        'com.example.stage023_left',
        dependencies: const {'com.example.stage023_base': '1.0.0'},
      );
      await addExtension(
        'com.example.stage023_right',
        dependencies: const {'com.example.stage023_base': '1.0.0'},
      );
      await addExtension(
        'com.example.stage023_root',
        dependencies: const {
          'com.example.stage023_left': '1.0.0',
          'com.example.stage023_right': '1.0.0',
        },
      );

      final first = await store.previewDependencyActivation(
        'com.example.stage023_root',
      );
      final second = await store.previewDependencyActivation(
        'com.example.stage023_root',
      );
      expect(first.canActivate, isTrue);
      expect(first.activationOrder, [
        'com.example.stage023_base',
        'com.example.stage023_left',
        'com.example.stage023_right',
        'com.example.stage023_root',
      ]);
      expect(second.activationOrder, first.activationOrder);
    },
  );

  test(
    'candidate preview reports missing, incompatible and malformed requirements offline',
    () async {
      await addExtension('com.example.stage023_installed', version: '1.4.0');
      final previousOverrides = HttpOverrides.current;
      final offline = _NoNetworkOverrides();
      HttpOverrides.global = offline;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final missing = await store.previewDependencyActivation(
        'com.example.stage023_candidate',
        dependencies: const {'com.example.stage023_missing': '1.0.0'},
      );
      expect(missing.canActivate, isFalse);
      expect(missing.issues.single.code, 'MISSING_DEPENDENCY');
      expect(missing.issues.single.message, contains('Install'));
      expect(missing.activationOrder, isEmpty);

      final incompatible = await store.previewDependencyActivation(
        'com.example.stage023_candidate',
        dependencies: const {'com.example.stage023_installed': '2.0.0'},
      );
      expect(incompatible.issues.single.code, 'INCOMPATIBLE_DEPENDENCY');
      expect(incompatible.issues.single.message, contains('1.4.0'));

      final invalidVersion = await store.previewDependencyActivation(
        'com.example.stage023_candidate',
        dependencies: const {'com.example.stage023_installed': '^1.0.0'},
      );
      expect(invalidVersion.issues.single.code, 'INVALID_DEPENDENCY_VERSION');

      final reserved = await store.previewDependencyActivation(
        'com.example.stage023_candidate',
        dependencies: const {'platform.settings': '1.0.0'},
      );
      expect(reserved.issues.single.code, 'INVALID_DEPENDENCY_ID');
      await expectLater(
        addExtension(
          'com.example.stage023_reserved',
          dependencies: const {'platform.settings': '1.0.0'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(offline.clientCreations, 0);
      expect(
        await store.getExtension('com.example.stage023_candidate'),
        isNull,
      );
    },
  );

  test(
    'candidate graph cycles are reported with the dependency path',
    () async {
      const root = 'com.example.stage023_root';
      const dependent = 'com.example.stage023_dependent';
      await addExtension(root);
      await addExtension(dependent, dependencies: const {root: '1.0.0'});

      final preview = await store.previewDependencyActivation(
        root,
        dependencies: const {dependent: '1.0.0'},
      );
      expect(preview.canActivate, isFalse);
      expect(preview.issues.single.code, 'DEPENDENCY_CYCLE');
      expect(preview.issues.single.path, [root, dependent, root]);
      expect(preview.issues.single.message, contains('→'));
      expect(preview.activationOrder, isEmpty);
    },
  );
}
