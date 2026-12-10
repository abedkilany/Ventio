import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../appearance/appearance_tokens.dart';

enum SettingScope { device, workspace }

enum SettingsAction { read, write, reset }

class SettingsHistoryEvent {
  const SettingsHistoryEvent(this.scope, this.changedKeys);
  final SettingScope scope;
  final List<String> changedKeys;
}

abstract interface class SettingsAuthorizer {
  Future<bool> allows(SettingsAction action, SettingScope scope, String key);
}

abstract interface class SettingsSecretStore {
  Future<void> write(String name, String value);
  Future<String?> read(String name);
  Future<void> delete(String name);
}

/// Credentials use the OS-backed secure-storage plugin, never the settings DB.
class FlutterSettingsSecretStore implements SettingsSecretStore {
  FlutterSettingsSecretStore({this._storage = const FlutterSecureStorage()});
  final FlutterSecureStorage _storage;
  @override
  Future<void> write(String name, String value) =>
      _storage.write(key: 'ventio.system.$name', value: value);
  @override
  Future<String?> read(String name) =>
      _storage.read(key: 'ventio.system.$name');
  @override
  Future<void> delete(String name) =>
      _storage.delete(key: 'ventio.system.$name');
}

class SettingsDenied implements Exception {
  const SettingsDenied();
}

abstract interface class SystemSettingsRepository {
  Future<Object> read(SettingScope scope, String key);
  Future<void> set(SettingScope scope, String key, Object value);
  Future<void> reset(SettingScope scope, {required bool confirmed});
  Future<void> close();
}

class SystemSettingsStore implements SystemSettingsRepository {
  SystemSettingsStore._(this._db, {this.authorizer, this.onCommitted});
  static const schemaVersion = 1;
  final Database _db;
  final SettingsAuthorizer? authorizer;
  final void Function(SettingsHistoryEvent event)? onCommitted;

  static const defaults = <SettingScope, Map<String, Object>>{
    SettingScope.device: {
      'theme': 'system',
      'language': 'en',
      'accent': 'blue',
      'typographyScale': 'standard',
      'density': 'comfortable',
      'componentStyle': 'standard',
    },
    SettingScope.workspace: {
      'displayName': 'My workspace',
      'idleLockMinutes': 15,
    },
  };
  static const _protected = {'idleLockMinutes'};

  static Future<SystemSettingsStore> open({
    required String path,
    required DatabaseFactory factory,
    SettingsAuthorizer? authorizer,
    void Function(SettingsHistoryEvent event)? onCommitted,
  }) async {
    final exists = path != ':memory:' && await File(path).exists();
    final db = await factory.openDatabase(path);
    try {
      if (!exists && path != ':memory:') {
        await db.execute(
          'CREATE TABLE settings_meta (id INTEGER PRIMARY KEY CHECK(id=1), version INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE settings (scope TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(scope,key))',
        );
        await db.insert('settings_meta', {'id': 1, 'version': schemaVersion});
      } else {
        final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='settings_meta'",
        );
        if (tables.isEmpty) {
          throw const FormatException('Settings schema version is missing.');
        }
        final rows = await db.query('settings_meta', where: 'id = 1');
        if (rows.length != 1 || rows.single['version'] != schemaVersion) {
          throw const FormatException(
            'Settings schema version is unsupported or corrupt.',
          );
        }
        await db.rawQuery('SELECT scope,key,value FROM settings LIMIT 0');
      }
      return SystemSettingsStore._(
        db,
        authorizer: authorizer,
        onCommitted: onCommitted,
      );
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  static Future<SystemSettingsStore> openDefault({
    required DatabaseFactory factory,
    SettingsAuthorizer? authorizer,
    void Function(SettingsHistoryEvent event)? onCommitted,
  }) async {
    final dir = await getApplicationSupportDirectory();
    return open(
      path: p.join(dir.path, 'ventio_system_settings.sqlite3'),
      factory: factory,
      authorizer: authorizer,
      onCommitted: onCommitted,
    );
  }

  Future<void> _authorize(
    SettingsAction action,
    SettingScope scope,
    String key,
  ) async {
    if (_protected.contains(key) &&
        (authorizer == null || !await authorizer!.allows(action, scope, key))) {
      throw const SettingsDenied();
    }
  }

  @override
  Future<Object> read(SettingScope scope, String key) async {
    final fallback = defaults[scope]?[key];
    if (fallback == null) {
      throw ArgumentError.value(key, 'key', 'Unknown setting');
    }
    await _authorize(SettingsAction.read, scope, key);
    final rows = await _db.query(
      'settings',
      columns: ['value'],
      where: 'scope=? AND key=?',
      whereArgs: [scope.name, key],
    );
    return rows.isEmpty
        ? fallback
        : jsonDecode(rows.single['value']! as String) as Object;
  }

  Future<Map<String, Object>> readScope(SettingScope scope) async {
    final result = <String, Object>{};
    for (final key in defaults[scope]!.keys) {
      result[key] = await read(scope, key);
    }
    return result;
  }

  @override
  Future<void> set(SettingScope scope, String key, Object value) async {
    _validate(scope, key, value);
    await _authorize(SettingsAction.write, scope, key);
    await _db.transaction((txn) async {
      await txn.insert('settings', {
        'scope': scope.name,
        'key': key,
        'value': jsonEncode(value),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    onCommitted?.call(SettingsHistoryEvent(scope, [key]));
  }

  @override
  Future<void> reset(SettingScope scope, {required bool confirmed}) async {
    if (!confirmed) {
      throw ArgumentError.value(
        confirmed,
        'confirmed',
        'Explicit confirmation is required.',
      );
    }
    for (final key in defaults[scope]!.keys) {
      await _authorize(SettingsAction.reset, scope, key);
    }
    await _db.transaction(
      (txn) async =>
          txn.delete('settings', where: 'scope=?', whereArgs: [scope.name]),
    );
    onCommitted?.call(
      SettingsHistoryEvent(
        scope,
        defaults[scope]!.keys.toList(growable: false),
      ),
    );
  }

  @override
  Future<void> close() => _db.close();

  static void _validate(SettingScope scope, String key, Object value) {
    final expected = defaults[scope]?[key];
    if (expected == null) {
      throw ArgumentError.value(key, 'key', 'Unknown setting');
    }
    final valid = switch (key) {
      'theme' => value is String && {'system', 'light', 'dark'}.contains(value),
      'accent' => value is String && AppearanceTokens.accents.contains(value),
      'typographyScale' =>
        value is String && AppearanceTokens.typographyScales.contains(value),
      'density' =>
        value is String && AppearanceTokens.densities.contains(value),
      'componentStyle' =>
        value is String && AppearanceTokens.componentStyles.contains(value),
      'language' => value == 'en',
      'displayName' =>
        value is String && value.trim().isNotEmpty && value.length <= 80,
      'idleLockMinutes' => value is int && value >= 1 && value <= 240,
      _ => value.runtimeType == expected.runtimeType,
    };
    if (!valid || value.runtimeType != expected.runtimeType) {
      throw ArgumentError.value(value, key, 'Invalid setting value');
    }
  }
}
