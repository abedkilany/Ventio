import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_page.dart';

class _Authorizer implements SettingsAuthorizer {
  _Authorizer(this.allowed);
  bool allowed;
  @override
  Future<bool> allows(
    SettingsAction action,
    SettingScope scope,
    String key,
  ) async => allowed;
}

class _Secrets implements SettingsSecretStore {
  final values = <String, String>{};
  @override
  Future<void> write(String name, String value) async => values[name] = value;
  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> delete(String name) async => values.remove(name);
}

class _PageSettings implements SystemSettingsRepository {
  String theme = 'system';
  @override
  Future<Object> read(SettingScope scope, String key) async => theme;
  @override
  Future<void> set(SettingScope scope, String key, Object value) async {
    theme = value as String;
  }

  @override
  Future<void> reset(SettingScope scope, {required bool confirmed}) async {
    if (!confirmed) throw ArgumentError();
    theme = 'system';
  }

  @override
  Future<void> close() async {}
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('s018-');
    path = '${dir.path}/settings.sqlite3';
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  test('defaults and committed setting survive an on-disk reopen', () async {
    final events = <SettingsHistoryEvent>[];
    var store = await SystemSettingsStore.open(
      path: path,
      factory: databaseFactoryFfi,
      onCommitted: events.add,
    );
    expect(await store.read(SettingScope.device, 'theme'), 'system');
    await store.set(SettingScope.device, 'theme', 'dark');
    await store.close();
    store = await SystemSettingsStore.open(
      path: path,
      factory: databaseFactoryFfi,
    );
    expect(await store.read(SettingScope.device, 'theme'), 'dark');
    expect(events.single.changedKeys, ['theme']);
    await store.close();
  });

  test(
    'invalid values leave committed settings unchanged; reset is explicit',
    () async {
      final store = await SystemSettingsStore.open(
        path: path,
        factory: databaseFactoryFfi,
        authorizer: _Authorizer(true),
      );
      await store.set(SettingScope.workspace, 'idleLockMinutes', 30);
      await expectLater(
        store.set(SettingScope.device, 'theme', 'ultraviolet'),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.device, 'theme', 3),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.workspace, 'idleLockMinutes', 0),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.device, 'unknown', true),
        throwsArgumentError,
      );
      await expectLater(
        store.reset(SettingScope.workspace, confirmed: false),
        throwsArgumentError,
      );
      expect(await store.read(SettingScope.workspace, 'idleLockMinutes'), 30);
      await store.reset(SettingScope.workspace, confirmed: true);
      expect(await store.read(SettingScope.workspace, 'idleLockMinutes'), 15);
      await store.close();
    },
  );

  test('missing version and unsupported version fail closed', () async {
    var db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
      'CREATE TABLE settings (scope TEXT, key TEXT, value TEXT)',
    );
    await db.close();
    await expectLater(
      SystemSettingsStore.open(path: path, factory: databaseFactoryFfi),
      throwsFormatException,
    );
    await dir.delete(recursive: true);
    await dir.create();
    path = '${dir.path}/settings.sqlite3';
    db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
      'CREATE TABLE settings_meta (id INTEGER PRIMARY KEY, version INTEGER)',
    );
    await db.insert('settings_meta', {'id': 1, 'version': 99});
    await db.execute('CREATE TABLE settings (scope TEXT,key TEXT,value TEXT)');
    await db.close();
    await expectLater(
      SystemSettingsStore.open(path: path, factory: databaseFactoryFfi),
      throwsFormatException,
    );
  });

  test('corrupt SQLite storage is rejected', () async {
    await File(path).writeAsString('not a SQLite database');
    await expectLater(
      SystemSettingsStore.open(path: path, factory: databaseFactoryFfi),
      throwsA(anything),
    );
  });

  test(
    'reset preserves credentials outside settings storage and history has no values',
    () async {
      final secrets = _Secrets();
      const credential = 'S018_SENTINEL_CREDENTIAL';
      await secrets.write('api', credential);
      final events = <SettingsHistoryEvent>[];
      final store = await SystemSettingsStore.open(
        path: path,
        factory: databaseFactoryFfi,
        authorizer: _Authorizer(true),
        onCommitted: events.add,
      );
      await store.set(SettingScope.device, 'theme', 'dark');
      await store.reset(SettingScope.device, confirmed: true);
      expect(await secrets.read('api'), credential);
      expect(
        events.map((e) => e.changedKeys).expand((e) => e),
        everyElement(isNot(credential)),
      );
      await store.close();
      final db = await databaseFactoryFfi.openDatabase(path);
      final rows = await db.query('settings');
      expect(rows.toString(), isNot(contains(credential)));
      await db.close();
    },
  );

  testWidgets('settings page works offline and confirms reset explicitly', (
    tester,
  ) async {
    final uiStore = _PageSettings();
    await tester.pumpWidget(
      MaterialApp(
        home: SystemSettingsPage(
          factory: databaseFactoryFfi,
          storeFactory: () async => uiStore,
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('System settings'), findsOneWidget);
    expect(find.text('Device preferences'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-reset')));
    await tester.pumpAndSettle();
    expect(find.text('Reset device settings?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Reset device settings?'), findsNothing);
  });

  test('protected settings deny unauthorized reads and writes', () async {
    final auth = _Authorizer(false);
    final store = await SystemSettingsStore.open(
      path: path,
      factory: databaseFactoryFfi,
      authorizer: auth,
    );
    await expectLater(
      store.read(SettingScope.workspace, 'idleLockMinutes'),
      throwsA(isA<SettingsDenied>()),
    );
    await expectLater(
      store.set(SettingScope.workspace, 'idleLockMinutes', 30),
      throwsA(isA<SettingsDenied>()),
    );
    auth.allowed = true;
    expect(await store.read(SettingScope.workspace, 'idleLockMinutes'), 15);
    await store.close();
  });
}
