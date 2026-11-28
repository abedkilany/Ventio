import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows secure storage round-trips and standalone settings are reachable',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'ventio-system-settings-windows-',
      );
      LocalExtensionStore? extensions;
      LocalCommandQueue? queue;
      final secrets = FlutterSettingsSecretStore();
      final key = 'integration-probe-${DateTime.now().microsecondsSinceEpoch}';
      const value = 'non-secret-windows-plugin-probe';
      var secretWritten = false;

      try {
        await secrets.write(key, value);
        secretWritten = true;
        expect(await secrets.read(key), value);

        final factory = databaseFactoryForCurrentPlatform();
        extensions = await LocalExtensionStore.open(
          factory: factory,
          path: p.join(directory.path, 'extensions.sqlite3'),
        );
        queue = await LocalCommandQueue.open(
          factory: factory,
          path: p.join(directory.path, 'commands.sqlite3'),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ExtensionStudioPage(
              store: extensions,
              queue: queue,
              standaloneMode: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final settingsAction = find.text('System settings');
        expect(settingsAction, findsOneWidget);
        await tester.tap(settingsAction);
        await tester.pumpAndSettle();
        expect(find.text('System settings'), findsOneWidget);
        expect(find.text('Device preferences'), findsOneWidget);
        expect(find.text('Theme'), findsOneWidget);
        expect(find.text('Host settings'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        if (secretWritten) await secrets.delete(key);
        expect(await secrets.read(key), isNull);
        await queue?.close();
        await extensions?.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
