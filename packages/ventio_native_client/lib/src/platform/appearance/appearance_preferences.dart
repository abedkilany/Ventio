import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'appearance_tokens.dart';
import '../system_settings/system_settings_store.dart';

/// Finite native appearance tokens. These values are device preferences and
/// never form part of an extension package or its authorization metadata.
@immutable
class AppearancePreferences {
  const AppearancePreferences({
    this.accent = 'blue',
    this.typographyScale = 'standard',
    this.density = 'comfortable',
    this.componentStyle = 'standard',
  });

  static const defaults = AppearancePreferences();

  static const accentTokens = AppearanceTokens.accents;
  static const typographyScales = AppearanceTokens.typographyScales;
  static const densities = AppearanceTokens.densities;
  static const componentStyles = AppearanceTokens.componentStyles;

  final String accent;
  final String typographyScale;
  final String density;
  final String componentStyle;

  double get textScale => switch (typographyScale) {
    'large' => 1.1,
    'extraLarge' => 1.2,
    _ => 1,
  };

  VisualDensity get visualDensity => density == 'compact'
      ? VisualDensity.compact
      : VisualDensity.standard;

  factory AppearancePreferences.fromSettings(Map<String, Object?> values) {
    String supported(String key, Set<String> options, String fallback) {
      final value = values[key];
      return value is String && options.contains(value) ? value : fallback;
    }

    return AppearancePreferences(
      accent: supported('accent', accentTokens, defaults.accent),
      typographyScale: supported(
        'typographyScale',
        typographyScales,
        defaults.typographyScale,
      ),
      density: supported('density', densities, defaults.density),
      componentStyle: supported(
        'componentStyle',
        componentStyles,
        defaults.componentStyle,
      ),
    );
  }

  Map<String, Object> toSettings() => {
    'accent': accent,
    'typographyScale': typographyScale,
    'density': density,
    'componentStyle': componentStyle,
  };

  void validate() {
    if (!accentTokens.contains(accent)) {
      throw ArgumentError.value(accent, 'accent');
    }
    if (!typographyScales.contains(typographyScale)) {
      throw ArgumentError.value(typographyScale, 'typographyScale');
    }
    if (!densities.contains(density)) {
      throw ArgumentError.value(density, 'density');
    }
    if (!componentStyles.contains(componentStyle)) {
      throw ArgumentError.value(componentStyle, 'componentStyle');
    }
  }

  static Future<AppearancePreferences> readFrom(
    SystemSettingsRepository store,
  ) async {
    final values = <String, Object?>{};
    for (final key in const [
      'accent',
      'typographyScale',
      'density',
      'componentStyle',
    ]) {
      try {
        values[key] = await store.read(SettingScope.device, key);
      } on Object {
        // Older injected settings repositories may not know the S061 keys.
      }
    }
    return AppearancePreferences.fromSettings(values);
  }

  @override
  bool operator ==(Object other) =>
      other is AppearancePreferences &&
      other.accent == accent &&
      other.typographyScale == typographyScale &&
      other.density == density &&
      other.componentStyle == componentStyle;

  @override
  int get hashCode => Object.hash(accent, typographyScale, density, componentStyle);
}

/// Root-level live appearance state. Persistence is owned by
/// [SystemSettingsRepository]; widgets publish only validated token values.
class VentioAppearanceController extends ChangeNotifier {
  AppearancePreferences _preferences = AppearancePreferences.defaults;

  AppearancePreferences get preferences => _preferences;

  Future<void> load(SystemSettingsRepository store) async {
    _preferences = await AppearancePreferences.readFrom(store);
    notifyListeners();
  }

  void apply(AppearancePreferences preferences) {
    preferences.validate();
    if (preferences == _preferences) return;
    _preferences = preferences;
    notifyListeners();
  }
}

class VentioAppearanceScope extends InheritedNotifier<VentioAppearanceController> {
  const VentioAppearanceScope({
    required VentioAppearanceController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static VentioAppearanceController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<VentioAppearanceScope>()
          ?.notifier;
}
