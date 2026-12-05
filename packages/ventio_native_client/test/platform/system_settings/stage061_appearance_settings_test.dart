import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/platform/appearance/appearance_preferences.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_page.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('s061-settings-');
    path = '${directory.path}${Platform.pathSeparator}settings.sqlite3';
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'S061-SETTINGS01 device appearance tokens persist across reopen and reset',
    () async {
      var store = await SystemSettingsStore.open(
        path: path,
        factory: databaseFactoryFfiNoIsolate,
      );
      expect(
        await AppearancePreferences.readFrom(store),
        AppearancePreferences.defaults,
      );
      await store.set(SettingScope.device, 'accent', 'violet');
      await store.set(SettingScope.device, 'typographyScale', 'large');
      await store.set(SettingScope.device, 'density', 'compact');
      await store.set(SettingScope.device, 'componentStyle', 'soft');
      await store.close();

      store = await SystemSettingsStore.open(
        path: path,
        factory: databaseFactoryFfiNoIsolate,
      );
      expect(
        await AppearancePreferences.readFrom(store),
        const AppearancePreferences(
          accent: 'violet',
          typographyScale: 'large',
          density: 'compact',
          componentStyle: 'soft',
        ),
      );
      await store.reset(SettingScope.device, confirmed: true);
      expect(
        await AppearancePreferences.readFrom(store),
        AppearancePreferences.defaults,
      );
      expect(await store.read(SettingScope.device, 'theme'), 'system');
      await store.close();
    },
  );

  test(
    'S061-SETTINGS02 unsupported tokens and arbitrary colors are rejected',
    () async {
      final store = await SystemSettingsStore.open(
        path: path,
        factory: databaseFactoryFfiNoIsolate,
      );
      await expectLater(
        store.set(SettingScope.device, 'accent', '#ffffff'),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.device, 'typographyScale', 'extreme'),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.device, 'density', 'zero-touch'),
        throwsArgumentError,
      );
      await expectLater(
        store.set(SettingScope.device, 'componentStyle', 'package-defined'),
        throwsArgumentError,
      );
      expect(
        await AppearancePreferences.readFrom(store),
        AppearancePreferences.defaults,
      );
      await store.close();
    },
  );

  testWidgets(
    'S061-SETTINGS03 settings apply a persisted token to the live app theme',
    (tester) async {
      final repository = _MemorySettings();
      final controller = VentioAppearanceController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: VentioAppearanceScope(
            controller: controller,
            child: SystemSettingsPage(
              factory: databaseFactoryFfiNoIsolate,
              storeFactory: () async => repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('settings-appearance-accent')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Teal').last);
      await tester.pumpAndSettle();

      expect(repository.values['accent'], 'teal');
      expect(controller.preferences.accent, 'teal');
    },
  );

  testWidgets(
    'S061-SETTINGS04 confirmed reset restores all default appearance tokens',
    (tester) async {
      final repository = _MemorySettings()
        ..values['accent'] = 'violet'
        ..values['typographyScale'] = 'large'
        ..values['density'] = 'compact'
        ..values['componentStyle'] = 'soft';
      final controller = VentioAppearanceController()
        ..apply(
          const AppearancePreferences(
            accent: 'violet',
            typographyScale: 'large',
            density: 'compact',
            componentStyle: 'soft',
          ),
        );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: VentioAppearanceScope(
            controller: controller,
            child: SystemSettingsPage(
              factory: databaseFactoryFfiNoIsolate,
              storeFactory: () async => repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset settings').last);
      await tester.pumpAndSettle();

      expect(controller.preferences, AppearancePreferences.defaults);
      expect(repository.values['accent'], 'blue');
      expect(repository.values['typographyScale'], 'standard');
      expect(repository.values['density'], 'comfortable');
      expect(repository.values['componentStyle'], 'standard');
    },
  );
}

class _MemorySettings implements SystemSettingsRepository {
  final values = <String, Object>{
    'theme': 'system',
    'accent': 'blue',
    'typographyScale': 'standard',
    'density': 'comfortable',
    'componentStyle': 'standard',
  };

  @override
  Future<Object> read(SettingScope scope, String key) async => values[key]!;

  @override
  Future<void> set(SettingScope scope, String key, Object value) async {
    values[key] = value;
  }

  @override
  Future<void> reset(SettingScope scope, {required bool confirmed}) async {
    if (!confirmed) throw ArgumentError.value(confirmed, 'confirmed');
    values
      ..['theme'] = 'system'
      ..['accent'] = 'blue'
      ..['typographyScale'] = 'standard'
      ..['density'] = 'comfortable'
      ..['componentStyle'] = 'standard';
  }

  @override
  Future<void> close() async {}
}
