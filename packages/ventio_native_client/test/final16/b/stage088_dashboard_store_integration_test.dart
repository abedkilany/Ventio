import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';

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
    await store.createExtension(
      moduleId: 'stage088_analytics',
      displayName: 'Analytics',
      description: 'Stage 088 persistence fixture.',
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test('portable dashboard layout persists per current user and imports after restart', () async {
    final layout = Stage088DashboardLayout(
      id: 'analytics_dashboard',
      title: 'Asset analytics',
      cards: const [
        Stage088DashboardCardLayout(
          id: 'assets_report',
          kind: Stage088DashboardCardKind.report,
          componentId: 'asset_report',
          column: 0,
          row: 0,
          columnSpan: 6,
          rowSpan: 2,
        ),
      ],
    );
    await store.saveDashboardLayout(
      moduleId: 'stage088_analytics',
      layout: layout,
    );
    final portable = await store.exportDashboardLayout('stage088_analytics');
    await store.close();
    await open();
    await store.authenticateLocalOwner(
      username: 'stage088-owner',
      password: 'S088-owner-password-2026!',
    );
    expect(
      (await store.loadDashboardLayout('stage088_analytics'))?.encode(),
      layout.encode(),
    );
    await store.importDashboardLayout(
      moduleId: 'stage088_analytics',
      encoded: portable,
    );
    expect(
      (await store.loadDashboardLayout('stage088_analytics'))?.title,
      'Asset analytics',
    );
  });
}
