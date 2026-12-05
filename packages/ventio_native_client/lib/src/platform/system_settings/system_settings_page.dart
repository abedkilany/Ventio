import 'package:flutter/material.dart';

import '../localization/app_localization.dart';
import '../appearance/appearance_preferences.dart';
import '../appearance/theme_mode_controller.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'system_settings_store.dart';

class SystemSettingsPage extends StatefulWidget {
  const SystemSettingsPage({
    required this.factory,
    this.storeFactory,
    super.key,
  });
  final DatabaseFactory factory;
  final Future<SystemSettingsRepository> Function()? storeFactory;
  @override
  State<SystemSettingsPage> createState() => _SystemSettingsPageState();
}

class _SystemSettingsPageState extends State<SystemSettingsPage> {
  SystemSettingsRepository? _store;
  String? _error;
  String _theme = 'system';
  AppearancePreferences _appearance = AppearancePreferences.defaults;
  bool _busy = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final store =
          await (widget.storeFactory?.call() ??
              SystemSettingsStore.openDefault(factory: widget.factory));
      final value = VentioThemeModeController.supportedSetting(
        await store.read(SettingScope.device, 'theme'),
      );
      final appearance = await AppearancePreferences.readFrom(store);
      if (!mounted) {
        await store.close();
        return;
      }
      setState(() {
        _store = store;
        _theme = value;
        _appearance = appearance;
        _busy = false;
      });
      VentioThemeModeScope.maybeOf(context)?.apply(
        VentioThemeModeController.modeForSetting(value),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Settings could not be loaded.';
          _busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _store?.close();
    super.dispose();
  }

  Future<void> _setTheme(String? value) async {
    if (value == null || _store == null) return;
    final themeValue = VentioThemeModeController.supportedSetting(value);
    setState(() => _busy = true);
    try {
      await _store!.set(SettingScope.device, 'theme', themeValue);
      if (mounted) {
        setState(() {
          _theme = themeValue;
          _error = null;
          _busy = false;
        });
        VentioThemeModeScope.maybeOf(context)?.apply(
          VentioThemeModeController.modeForSetting(themeValue),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'The setting was not saved.';
          _busy = false;
        });
      }
    }
  }

  Future<void> _setAppearanceToken(String key, String? value) async {
    if (value == null || _store == null) return;
    setState(() => _busy = true);
    try {
      await _store!.set(SettingScope.device, key, value);
      final appearance = await AppearancePreferences.readFrom(_store!);
      if (!mounted) return;
      setState(() {
        _appearance = appearance;
        _error = null;
        _busy = false;
      });
      VentioAppearanceScope.maybeOf(context)?.apply(appearance);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'The appearance setting was not saved.';
          _busy = false;
        });
      }
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.local_reset_device_settings'),
        content: const VentioText(
          'native.ui.local_device_preferences_will_return',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.local_reset_settings'),
          ),
        ],
      ),
    );
    if (confirmed != true || _store == null) {
      return;
    }
    try {
      await _store!.reset(SettingScope.device, confirmed: true);
      final appearance = await AppearancePreferences.readFrom(_store!);
      if (mounted) {
        setState(() {
          _theme = 'system';
          _appearance = appearance;
          _error = null;
        });
        VentioThemeModeScope.maybeOf(context)?.apply(ThemeMode.system);
        VentioAppearanceScope.maybeOf(context)?.apply(appearance);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Settings could not be reset.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const VentioText('native.ui.local_system_settings')),
    body: _busy
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Text(_error!, key: const ValueKey('system-settings-error')),
          )
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const VentioText('native.ui.local_device_preferences'),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-theme'),
                initialValue: _theme,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.local_theme'),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'system',
                    child: VentioText('native.ui.local_system'),
                  ),
                  DropdownMenuItem(
                    value: 'light',
                    child: VentioText('native.ui.local_light'),
                  ),
                  DropdownMenuItem(
                    value: 'dark',
                    child: VentioText('native.ui.local_dark'),
                  ),
                ],
                onChanged: _setTheme,
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-appearance-accent'),
                initialValue: _appearance.accent,
                decoration: const InputDecoration(labelText: 'Accent'),
                items: const [
                  DropdownMenuItem(value: 'blue', child: Text('Blue')),
                  DropdownMenuItem(value: 'teal', child: Text('Teal')),
                  DropdownMenuItem(value: 'violet', child: Text('Violet')),
                  DropdownMenuItem(value: 'orange', child: Text('Orange')),
                ],
                onChanged: (value) => _setAppearanceToken('accent', value),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-appearance-scale'),
                initialValue: _appearance.typographyScale,
                decoration: const InputDecoration(
                  labelText: 'Typography scale',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'standard',
                    child: Text('Standard'),
                  ),
                  DropdownMenuItem(value: 'large', child: Text('Large')),
                  DropdownMenuItem(
                    value: 'extraLarge',
                    child: Text('Extra large'),
                  ),
                ],
                onChanged: (value) =>
                    _setAppearanceToken('typographyScale', value),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-appearance-density'),
                initialValue: _appearance.density,
                decoration: const InputDecoration(labelText: 'Density'),
                items: const [
                  DropdownMenuItem(
                    value: 'comfortable',
                    child: Text('Comfortable'),
                  ),
                  DropdownMenuItem(value: 'compact', child: Text('Compact')),
                ],
                onChanged: (value) => _setAppearanceToken('density', value),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-appearance-components'),
                initialValue: _appearance.componentStyle,
                decoration: const InputDecoration(
                  labelText: 'Component style',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'standard',
                    child: Text('Standard'),
                  ),
                  DropdownMenuItem(value: 'soft', child: Text('Soft')),
                ],
                onChanged: (value) =>
                    _setAppearanceToken('componentStyle', value),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                key: const ValueKey('settings-reset'),
                onPressed: _reset,
                child: const VentioText(
                  'native.ui.local_reset_device_settings_2',
                ),
              ),
            ],
          ),
  );
}
