import 'package:flutter/material.dart';

import '../system_settings/system_settings_store.dart';

/// Live state for the persisted native light/dark/system preference.
class VentioThemeModeController extends ChangeNotifier {
  ThemeMode _mode = ThemeMode.system;

  ThemeMode get mode => _mode;

  Future<void> load(SystemSettingsRepository store) async {
    Object? setting;
    try {
      setting = await store.read(SettingScope.device, 'theme');
    } on Object {
      setting = null;
    }
    apply(modeForSetting(setting));
  }

  void apply(ThemeMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }

  static ThemeMode modeForSetting(Object? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => ThemeMode.system,
  };

  static String settingForMode(ThemeMode mode) => switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };

  static String supportedSetting(Object? value) =>
      value is String && const {'system', 'light', 'dark'}.contains(value)
      ? value
      : 'system';
}

class VentioThemeModeScope extends InheritedNotifier<VentioThemeModeController> {
  const VentioThemeModeScope({
    required VentioThemeModeController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static VentioThemeModeController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<VentioThemeModeScope>()
          ?.notifier;
}
