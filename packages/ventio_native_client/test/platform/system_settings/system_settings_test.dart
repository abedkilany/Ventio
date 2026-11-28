import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';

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
