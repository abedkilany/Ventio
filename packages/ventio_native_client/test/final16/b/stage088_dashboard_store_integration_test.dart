import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';

import '../../../../ventio_core/test/support/wave2_fixtures.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late String path;
  late LocalExtensionStore store;

  Future<void> open() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: path,
      singleInstance: false,
      enforceLocalIdentity: true,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('stage088-store-');
    path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    await open();
    await store.createLocalWorkspace(
      workspaceName: 'Analytics workspace',
      ownerDisplayName: 'Analytics Owner',
      username: 'stage088-owner',
      password: 'S088-owner-password-2026!',
    );
    await store.installBundle(ExtensionBundle.fromJson(w2BundleJson()));
    await store.activate(w2Module);
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'portable dashboard layout persists per current user and imports after restart',
    () async {
      final layout = Stage088DashboardLayout(
        id: 'analytics_dashboard',
        title: 'Asset analytics',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'assets_report',
            kind: Stage088DashboardCardKind.report,
            componentId: 'asset_count',
            column: 0,
            row: 0,
            columnSpan: 6,
            rowSpan: 2,
          ),
        ],
      );
      await store.saveDashboardLayout(moduleId: w2Module, layout: layout);
      final portable = await store.exportDashboardLayout(w2Module);
      await store.close();
      await open();
      await store.authenticateLocalOwner(
        username: 'stage088-owner',
        password: 'S088-owner-password-2026!',
      );
      expect(
        (await store.loadDashboardLayout(w2Module))?.encode(),
        layout.encode(),
      );
      await store.importDashboardLayout(moduleId: w2Module, encoded: portable);
      expect(
        (await store.loadDashboardLayout(w2Module))?.title,
        'Asset analytics',
      );
    },
  );
}
