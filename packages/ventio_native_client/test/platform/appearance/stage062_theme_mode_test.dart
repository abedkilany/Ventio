import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/platform/appearance/appearance_preferences.dart';
import 'package:ventio_native_client/src/platform/appearance/appearance_tokens.dart';
import 'package:ventio_native_client/src/platform/appearance/theme_mode_controller.dart';
import 'package:ventio_native_client/src/platform/appearance/ventio_theme.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_page.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S062-THEME01 dark semantic colors keep accessible foreground contrast',
    () {
      for (final accent in AppearanceTokens.accents) {
        final theme = VentioTheme.fromPreferences(
          AppearancePreferences(accent: accent),
          brightness: Brightness.dark,
        );
        expect(theme.brightness, Brightness.dark);
        expect(
          VentioTheme.contrastRatio(
            theme.colorScheme.onSurface,
            theme.colorScheme.surface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          VentioTheme.contrastRatio(
            theme.colorScheme.onPrimary,
            theme.colorScheme.primary,
          ),
          greaterThanOrEqualTo(4.5),
        );
      }
    },
  );

  test(
    'S062-SETTINGS01 theme mode persists across reopen and reset',
    () async {
      final directory = await Directory.systemTemp.createTemp('s062-mode-');
      final path = '${directory.path}${Platform.pathSeparator}settings.sqlite3';
      SystemSettingsStore? store;
      try {
        final initialStore = await SystemSettingsStore.open(
          path: path,
          factory: databaseFactoryFfiNoIsolate,
        );
        store = initialStore;
        final controller = VentioThemeModeController();
        addTearDown(controller.dispose);
        await controller.load(initialStore);
        expect(controller.mode, ThemeMode.system);
        await initialStore.set(SettingScope.device, 'theme', 'dark');
        await initialStore.close();
        store = null;

        final reopenedStore = await SystemSettingsStore.open(
          path: path,
          factory: databaseFactoryFfiNoIsolate,
        );
        store = reopenedStore;
        await controller.load(reopenedStore);
        expect(controller.mode, ThemeMode.dark);
        await reopenedStore.set(SettingScope.device, 'theme', 'light');
        await controller.load(reopenedStore);
        expect(controller.mode, ThemeMode.light);
        await reopenedStore.reset(SettingScope.device, confirmed: true);
        await controller.load(reopenedStore);
        expect(controller.mode, ThemeMode.system);
        await reopenedStore.close();
        store = null;
      } finally {
        await store?.close();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'S062-UI01 live theme selector preserves an unsaved page while switching',
    (tester) async {
      final settings = _MemorySettings();
      final controller = VentioThemeModeController();
      final navigatorKey = GlobalKey<NavigatorState>();
      addTearDown(controller.dispose);
      await controller.load(settings);

      await tester.pumpWidget(
        AnimatedBuilder(
          animation: controller,
          builder: (context, child) => MaterialApp(
            navigatorKey: navigatorKey,
            theme: VentioTheme.fromPreferences(AppearancePreferences.defaults),
            darkTheme: VentioTheme.fromPreferences(
              AppearancePreferences.defaults,
              brightness: Brightness.dark,
            ),
            themeMode: controller.mode,
            builder: (context, child) => VentioThemeModeScope(
              controller: controller,
              child: child!,
            ),
            home: _ThemeModeHome(
              settings: settings,
              factory: databaseFactoryFfiNoIsolate,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final draft = find.byKey(const ValueKey('s062-unsaved-draft'));
      await tester.enterText(draft, 'Unsaved form value');
      await tester.tap(find.byKey(const ValueKey('s062-open-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light').last);
      await tester.pumpAndSettle();
      expect(settings.values['theme'], 'light');
      expect(controller.mode, ThemeMode.light);
      expect(
        Theme.of(tester.element(find.byType(SystemSettingsPage))).brightness,
        Brightness.light,
      );

      await tester.tap(find.byKey(const ValueKey('settings-theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();

      expect(settings.values['theme'], 'dark');
      expect(controller.mode, ThemeMode.dark);
      expect(
        Theme.of(tester.element(find.byType(SystemSettingsPage))).brightness,
        Brightness.dark,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: draft, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        'Unsaved form value',
      );
      expect(find.text('Brightness.dark'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('s062-open-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset settings').last);
      await tester.pumpAndSettle();
      expect(settings.values['theme'], 'system');
      expect(controller.mode, ThemeMode.system);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: draft, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        'Unsaved form value',
      );
      expect(tester.takeException(), isNull);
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

class _ThemeModeHome extends StatelessWidget {
  const _ThemeModeHome({required this.settings, required this.factory});

  final SystemSettingsRepository settings;
  final DatabaseFactory factory;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        Text('Brightness.${Theme.of(context).brightness.name}'),
        TextFormField(key: const ValueKey('s062-unsaved-draft')),
        FilledButton(
          key: const ValueKey('s062-open-settings'),
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (context) => SystemSettingsPage(
                factory: factory,
                storeFactory: () async => settings,
              ),
            ),
          ),
          child: const Text('Open settings'),
        ),
      ],
    ),
  );
}
