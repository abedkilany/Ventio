import 'package:flutter/material.dart';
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
      final value = await store.read(SettingScope.device, 'theme') as String;
      if (!mounted) {
        await store.close();
        return;
      }
      setState(() {
        _store = store;
        _theme = value;
        _busy = false;
      });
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
    setState(() => _busy = true);
    try {
      await _store!.set(SettingScope.device, 'theme', value);
      if (mounted) {
        setState(() {
          _theme = value;
          _error = null;
          _busy = false;
        });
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

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset device settings?'),
        content: const Text(
          'Device preferences will return to their defaults. Stored credentials will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset settings'),
          ),
        ],
      ),
    );
    if (confirmed != true || _store == null) {
      return;
    }
    try {
      await _store!.reset(SettingScope.device, confirmed: true);
      if (mounted) {
        setState(() {
          _theme = 'system';
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Settings could not be reset.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('System settings')),
    body: _busy
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Text(_error!, key: const ValueKey('system-settings-error')),
          )
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Device preferences'),
              DropdownButtonFormField<String>(
                key: const ValueKey('settings-theme'),
                initialValue: _theme,
                decoration: const InputDecoration(labelText: 'Theme'),
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('System')),
                  DropdownMenuItem(value: 'light', child: Text('Light')),
                  DropdownMenuItem(value: 'dark', child: Text('Dark')),
                ],
                onChanged: _setTheme,
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                key: const ValueKey('settings-reset'),
                onPressed: _reset,
                child: const Text('Reset device settings'),
              ),
            ],
          ),
  );
}
