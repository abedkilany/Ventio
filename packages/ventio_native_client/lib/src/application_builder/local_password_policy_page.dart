import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../application_manager/local_extension_store.dart';
import '../identity/local_password_policy.dart';
import '../local_data/local_store_contracts.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart'
    show WorkspaceRouteLeaveGuard;

/// Owner-authenticated controls for local password sign-in policy.
///
/// Policy persistence and owner authorization are enforced by
/// [LocalExtensionStore]; this page never reads or rewrites existing password
/// verifiers.
class LocalPasswordPolicyPage extends StatefulWidget {
  const LocalPasswordPolicyPage({required this.store, super.key});

  final LocalExtensionStore store;

  @override
  State<LocalPasswordPolicyPage> createState() =>
      _LocalPasswordPolicyPageState();
}

class _LocalPasswordPolicyPageState extends State<LocalPasswordPolicyPage> {
  final _minimumLengthController = TextEditingController();
  LocalPasswordPolicy? _policy;
  String? _errorKey;
  bool _loading = true;
  bool _saving = false;
  bool _saved = false;
  int _minimumLength = 15;
  bool _requireUppercase = false;
  bool _requireLowercase = false;
  bool _requireNumber = false;
  bool _requireSpecialCharacter = false;
  bool _leaveDialogOpen = false;
  ModalRoute<dynamic>? _leaveGuardRoute;

  bool get _enabled => !_loading && !_saving && _policy != null;

  bool get _weakPolicy => _minimumLength > 0 && _minimumLength < 15;

  bool get _hasChanges {
    final baseline = _policy;
    if (baseline == null) return false;
    return int.tryParse(_minimumLengthController.text.trim()) !=
            baseline.minimumLength ||
        _requireUppercase != baseline.requireUppercase ||
        _requireLowercase != baseline.requireLowercase ||
        _requireNumber != baseline.requireNumber ||
        _requireSpecialCharacter != baseline.requireSpecialCharacter;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _minimumLengthController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveGuardRoute)) return;
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _leaveGuardRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, _requestLeave);
    }
  }

  Future<bool> _requestLeave() async {
    if (!mounted || _saving || _leaveDialogOpen) return false;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return false;
    if (!_hasChanges) return true;
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.password_policy_unsaved_title'),
          content: const VentioText('native.ui.password_policy_unsaved_body'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'stay'),
              child: const VentioText('native.ui.navigation_stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const VentioText('native.ui.discard_changes'),
            ),
          ],
        ),
      );
    } finally {
      _leaveDialogOpen = false;
    }
    if (!mounted || route?.isCurrent != true) return false;
    return choice == 'discard';
  }

  Future<void> _handleSystemBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!await _requestLeave() || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorKey = null;
      _saved = false;
    });
    try {
      final policy = await widget.store.readLocalPasswordPolicy();
      if (!mounted) return;
      setState(() {
        _policy = policy;
        _minimumLength = policy.minimumLength;
        _minimumLengthController.text = '${policy.minimumLength}';
        _requireUppercase = policy.requireUppercase;
        _requireLowercase = policy.requireLowercase;
        _requireNumber = policy.requireNumber;
        _requireSpecialCharacter = policy.requireSpecialCharacter;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _policy = null;
        _loading = false;
        _errorKey = 'native.ui.password_policy_load_failed';
      });
    }
  }

  Future<void> _save() async {
    final baseline = _policy;
    final minimumLength = int.tryParse(_minimumLengthController.text.trim());
    if (baseline == null || minimumLength == null ||
        minimumLength < 1 || minimumLength > 1024) {
      setState(() {
        _errorKey = 'native.ui.password_policy_invalid_length';
        _saved = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _errorKey = null;
      _saved = false;
      _minimumLength = minimumLength;
    });
    try {
      final current = await widget.store.updateLocalPasswordPolicy(
        expectedRevision: baseline.revision,
        minimumLength: minimumLength,
        requireUppercase: _requireUppercase,
        requireLowercase: _requireLowercase,
        requireNumber: _requireNumber,
        requireSpecialCharacter: _requireSpecialCharacter,
      );
      if (!mounted) return;
      setState(() {
        _policy = current;
        _minimumLength = current.minimumLength;
        _minimumLengthController.text = '${current.minimumLength}';
        _requireUppercase = current.requireUppercase;
        _requireLowercase = current.requireLowercase;
        _requireNumber = current.requireNumber;
        _requireSpecialCharacter = current.requireSpecialCharacter;
        _saving = false;
        _saved = true;
      });
    } on ExtensionStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // Keep the edited values available for correction/retry. Reloading
        // exposes the authoritative newer revision after an optimistic clash.
        _errorKey = error.code == 'PASSWORD_POLICY_REVISION_CONFLICT'
            ? 'native.ui.password_policy_stale'
            : 'native.ui.password_policy_save_failed';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorKey = 'native.ui.password_policy_save_failed';
      });
    }
  }

  void _setRule(void Function() update) {
    if (!_enabled) return;
    setState(() {
      update();
      _saved = false;
      _errorKey = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSystemBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.ventioText('native.ui.password_policy_title')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _policy == null
            ? _loadError(context)
            : _content(context),
      ),
    );
  }

  Widget _loadError(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.ventioText(_errorKey!)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _load,
              child: Text(context.ventioText('native.ui.password_policy_reload')),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _content(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            context.ventioText('native.ui.password_policy_location'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _minimumLengthController,
            enabled: _enabled,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: context.ventioText(
                'native.ui.password_policy_minimum_length',
              ),
              suffixText: '1–1024',
            ),
            onChanged: (value) {
              final parsed = int.tryParse(value);
              setState(() {
                _minimumLength = parsed ?? 0;
                _saved = false;
                _errorKey = null;
              });
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: _requireUppercase,
            onChanged: _enabled
                ? (value) => _setRule(() => _requireUppercase = value)
                : null,
            title: Text(
              context.ventioText('native.ui.password_policy_require_uppercase'),
            ),
          ),
          SwitchListTile(
            value: _requireLowercase,
            onChanged: _enabled
                ? (value) => _setRule(() => _requireLowercase = value)
                : null,
            title: Text(
              context.ventioText('native.ui.password_policy_require_lowercase'),
            ),
          ),
          SwitchListTile(
            value: _requireNumber,
            onChanged: _enabled
                ? (value) => _setRule(() => _requireNumber = value)
                : null,
            title: Text(
              context.ventioText('native.ui.password_policy_require_number'),
            ),
          ),
          SwitchListTile(
            value: _requireSpecialCharacter,
            onChanged: _enabled
                ? (value) => _setRule(() => _requireSpecialCharacter = value)
                : null,
            title: Text(
              context.ventioText(
                'native.ui.password_policy_require_special',
              ),
            ),
          ),
          if (_weakPolicy)
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.ventioText(
                    'native.ui.password_policy_weak_warning',
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(context.ventioText('native.ui.password_policy_future_passwords_only')),
          const SizedBox(height: 4),
          Text(context.ventioText(
            'native.ui.password_policy_expiry_history_deferred',
          )),
          if (_errorKey != null) ...[
            const SizedBox(height: 12),
            Text(
              context.ventioText(_errorKey!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (_errorKey == 'native.ui.password_policy_stale')
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _load,
                  child: Text(context.ventioText('native.ui.password_policy_reload')),
                ),
              ),
          ],
          if (_saved) ...[
            const SizedBox(height: 12),
            Text(context.ventioText('native.ui.password_policy_saved')),
          ],
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _enabled ? _save : null,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(context.ventioText('native.ui.save')),
            ),
          ),
        ],
      ),
    ),
  );
}
