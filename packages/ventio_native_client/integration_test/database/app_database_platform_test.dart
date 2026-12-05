import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('current platform SQLite opens durable Ventio stores', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'ventio-platform-sqlite-',
    );
    LocalExtensionStore? extensionStore;
    LocalCommandQueue? commandQueue;
    try {
      final factory = databaseFactoryForCurrentPlatform();
      extensionStore = await LocalExtensionStore.open(
        factory: factory,
        path: p.join(directory.path, 'extensions.sqlite3'),
      );
      commandQueue = await LocalCommandQueue.open(
        factory: factory,
        path: p.join(directory.path, 'commands.sqlite3'),
      );

      final openedStore = extensionStore;
      await expectLater(
        openedStore.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      final owner = await openedStore.createLocalWorkspace(
        workspaceName: 'SQLite integration fixture',
        ownerDisplayName: 'Integration Owner',
        username: 'sqlite-owner',
        password: 'SQLite-Integration-Fixture-2026!',
      );
      expect(await openedStore.listExtensions(), isEmpty);
      expect(await commandQueue.list(), isEmpty);

      await openedStore.close();
      extensionStore = null;
      extensionStore = await LocalExtensionStore.open(
        factory: factory,
        path: p.join(directory.path, 'extensions.sqlite3'),
      );
      final reopened = extensionStore;
      await expectLater(
        reopened.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      final signedIn = await reopened.authenticateLocalOwner(
        username: 'sqlite-owner',
        password: 'SQLite-Integration-Fixture-2026!',
      );
      expect(signedIn?.userId, owner.userId);
      expect(signedIn?.workspaceId, owner.workspaceId);
      expect(await reopened.listExtensions(), isEmpty);
    } finally {
      await commandQueue?.close();
      await extensionStore?.close();
      await directory.delete(recursive: true);
    }
  });
}
