import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../localization/app_localization.dart';

import '../../administration/diagnostics_center_page.dart';
import '../../application_manager/local_extension_store.dart';
import '../../diagnostics/local_diagnostics.dart';
import '../workspaces/local_workspace_service.dart';

/// First-run setup and subsequent local-owner sign-in for standalone mode.
class LocalWorkspaceGatePage extends StatefulWidget {
  const LocalWorkspaceGatePage({
    required this.service,
    this.diagnosticEventSource,
    required this.onAuthenticated,
    this.rememberSession,
    super.key,
  });

  final LocalWorkspaceService service;
  final DiagnosticEventSource? diagnosticEventSource;
  final ValueChanged<LocalWorkspaceSession> onAuthenticated;
  final Future<bool> Function(bool remember)? rememberSession;

  @override
  State<LocalWorkspaceGatePage> createState() => _LocalWorkspaceGatePageState();
}

class _LocalWorkspaceGatePageState extends State<LocalWorkspaceGatePage> {
  final _formKey = GlobalKey<FormState>();
  final _workspaceName = TextEditingController();
  final _ownerName = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  LocalWorkspaceInfo? _workspace;
  bool _loading = true;
  bool _submitting = false;
  bool _rememberMe = false;
  bool _reauthenticationRequired = false;
  LocalPasswordPolicy? _passwordPolicy;
  String? _error;

  bool get _isSetup => _workspace == null && !_reauthenticationRequired;
  bool get _isReauthentication =>
      _workspace == null && _reauthenticationRequired;

  String? _passwordInputError(String? value, {required bool newPassword}) {
    if (value == null || value.isEmpty) {
      return context.ventioText('native.ui.password_policy_enter_password');
    }
    if (utf8.encode(value).length > 1024) {
      return context.ventioText('native.ui.password_policy_input_too_long');
    }
    if (newPassword &&
        !(_passwordPolicy ?? LocalPasswordPolicy.defaults).accepts(value)) {
      return context.ventioText('native.ui.password_policy_password_invalid');
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final workspace = await widget.service.loadWorkspace();
      final reauthentication = workspace == null
          ? await widget.service.requiresOwnerReauthentication()
          : false;
      final passwordPolicy = workspace == null && !reauthentication
          ? LocalPasswordPolicy.defaults
          : reauthentication
          ? await widget.service.readPasswordPolicyForCredentialSetup()
          : null;
      if (!mounted) return;
      setState(() {
        _workspace = workspace;
        _reauthenticationRequired = reauthentication;
        _passwordPolicy = passwordPolicy;
        if (workspace != null) {
          _username.text = workspace.ownerUsername;
          _ownerName.text = workspace.ownerDisplayName;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'The local workspace could not be opened. Review Local diagnostics for the correlation reference.';
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    if ((_isSetup || _isReauthentication) &&
        _password.text != _confirmPassword.text) {
      setState(() => _error = 'The passwords do not match.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_isReauthentication) {
        late LocalPasswordPolicy currentPolicy;
        try {
          currentPolicy = await widget.service
              .readPasswordPolicyForCredentialSetup();
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _error = context.ventioText(
              'native.ui.password_policy_check_failed',
            );
          });
          return;
        }
        if (!mounted) return;
        if (!currentPolicy.accepts(_password.text)) {
          setState(() {
            _passwordPolicy = currentPolicy;
            _error = context.ventioText(
              'native.ui.password_policy_password_invalid',
            );
          });
          _formKey.currentState!.validate();
          return;
        }
        _passwordPolicy = currentPolicy;
      }
      final session = _isSetup
          ? (await widget.service.createWorkspaceWithRecovery(
              workspaceName: _workspaceName.text,
              ownerDisplayName: _ownerName.text,
              username: _username.text,
              password: _password.text,
            )).session
          : _isReauthentication
          ? await widget.service.reconfigureRestoredOwner(
              ownerDisplayName: _ownerName.text,
              username: _username.text,
              password: _password.text,
            )
          : await widget.service.signIn(
              username: _username.text,
              password: _password.text,
            );
      if (session == null) {
        throw StateError('The username or password is incorrect.');
      }
      var recoveryCode = session.takeOwnerRecoveryCode();
      if (recoveryCode == null && !_isSetup && !_isReauthentication) {
        recoveryCode = await widget.service
            .provisionOwnerRecoveryCodeIfMissing();
      }
      if (recoveryCode != null && mounted) {
        await _showRecoveryCode(recoveryCode);
      }
      if (!mounted) return;
      final remember = widget.rememberSession;
      if (remember != null) {
        var saved = false;
        try {
          saved = await remember(_rememberMe && !_isSetup && !_isReauthentication);
        } on Object {
          // Optional device convenience must never prevent password sign-in.
        }
        if (!mounted) return;
        if (!saved) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: VentioText('native.ui.local_remember_session_failed')),
          );
        }
      }
      if (mounted) widget.onAuthenticated(session);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error =
            error is StateError &&
                error.message == 'The username or password is incorrect.'
            ? 'The username or password is incorrect.'
            : 'Local workspace setup or sign-in failed. Review Local diagnostics for the correlation reference.';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showRecoveryCode(String recoveryCode) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Save your owner recovery code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This code is shown once. Keep it somewhere private. Anyone with it can reset the local owner password.',
          ),
          const SizedBox(height: 16),
          SelectableText(recoveryCode),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('I saved it'),
        ),
      ],
    ),
  );

  Future<void> _recoverOwner() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _recoverOwnerDialog();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _recoverOwnerDialog() async {
    late LocalPasswordPolicy recoveryPolicy;
    try {
      recoveryPolicy = await widget.service
          .readPasswordPolicyForCredentialSetup();
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = context.ventioText('native.ui.password_policy_check_failed');
        });
      }
      return;
    }
    if (!mounted) return;
    final recoveryController = TextEditingController();
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    LocalOwnerRecoveryResult? result;
    var submitting = false;
    var failed = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Recover owner access'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Enter the saved recovery code and choose a new password.',
                  ),
                  TextFormField(
                    controller: recoveryController,
                    enabled: !submitting,
                    decoration: const InputDecoration(
                      labelText: 'Recovery code',
                    ),
                    validator: (value) => value == null || value.isEmpty
                        ? 'Enter the recovery code.'
                        : null,
                  ),
                  TextFormField(
                    controller: passwordController,
                    enabled: !submitting,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New password',
                    ),
                    validator: (value) => value == null || value.isEmpty
                        ? context.ventioText(
                            'native.ui.password_policy_enter_password',
                          )
                        : !recoveryPolicy.accepts(value)
                        ? context.ventioText(
                            'native.ui.password_policy_password_invalid',
                          )
                        : null,
                  ),
                  TextFormField(
                    controller: confirmController,
                    enabled: !submitting,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                    ),
                    validator: (value) => value != passwordController.text
                        ? 'The passwords do not match.'
                        : null,
                  ),
                  if (failed)
                    const Text(
                      'Recovery failed. Check the code and try again.',
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: submitting
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() {
                          submitting = true;
                          failed = false;
                        });
                        try {
                          final currentPolicy = await widget.service
                              .readPasswordPolicyForCredentialSetup();
                          if (!dialogContext.mounted) return;
                          recoveryPolicy = currentPolicy;
                          if (!currentPolicy.accepts(passwordController.text)) {
                            setDialogState(() {
                              submitting = false;
                              failed = true;
                            });
                            formKey.currentState!.validate();
                            return;
                          }
                          result = await widget.service.recoverOwner(
                            username: _username.text,
                            recoveryCode: recoveryController.text,
                            newPassword: passwordController.text,
                          );
                          if (result == null) {
                            setDialogState(() {
                              submitting = false;
                              failed = true;
                            });
                            return;
                          }
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                        } catch (_) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            submitting = false;
                            failed = true;
                          });
                        }
                      },
                child: const Text('Reset password'),
              ),
            ],
          ),
        ),
      );
      final rotatedCode = result?.ownerRecoveryCode;
      if (rotatedCode != null && mounted) await _showRecoveryCode(rotatedCode);
    } finally {
      recoveryController.dispose();
      passwordController.dispose();
      confirmController.dispose();
    }
  }

  @override
  void dispose() {
    _workspaceName.dispose();
    _ownerName.dispose();
    _username.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workspace = _workspace;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.storage_rounded, size: 48),
                              const SizedBox(height: 16),
                              Text(
                                _isSetup
                                    ? 'Create your local workspace'
                                    : _isReauthentication
                                    ? 'Restore workspace access'
                                    : 'Sign in to Ventio',
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineSmall,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _isSetup
                                    ? 'Your applications and records will be stored on this computer.'
                                    : _isReauthentication
                                    ? 'This restored workspace needs a new local owner name, username and password.'
                                    : 'Workspace: ${workspace?.workspaceName ?? ''}',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 24),
                              if (_isSetup) ...[
                                TextFormField(
                                  controller: _workspaceName,
                                  enabled: !_submitting,
                                  decoration: InputDecoration(
                                    labelText: context.ventioText(
                                      'native.ui.local_workspace_name',
                                    ),
                                  ),
                                  textInputAction: TextInputAction.next,
                                  validator: _requiredName,
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _ownerName,
                                  enabled: !_submitting,
                                  decoration: InputDecoration(
                                    labelText: context.ventioText(
                                      'native.ui.local_owner_name',
                                    ),
                                  ),
                                  textInputAction: TextInputAction.next,
                                  validator: _requiredName,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (_isReauthentication) ...[
                                TextFormField(
                                  controller: _ownerName,
                                  enabled: !_submitting,
                                  decoration: InputDecoration(
                                    labelText: context.ventioText(
                                      'native.ui.local_owner_name',
                                    ),
                                  ),
                                  textInputAction: TextInputAction.next,
                                  validator: _requiredName,
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextFormField(
                                controller: _username,
                                enabled: !_submitting,
                                decoration: InputDecoration(
                                  labelText: context.ventioText(
                                    'native.ui.account_username',
                                  ),
                                ),
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.username],
                                validator: (value) =>
                                    value == null || value.trim().length < 3
                                    ? 'Enter a username with at least 3 characters.'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _password,
                                enabled: !_submitting,
                                decoration: InputDecoration(
                                  labelText: context.ventioText(
                                    'native.ui.account_password',
                                  ),
                                ),
                                obscureText: true,
                                textInputAction:
                                    (_isSetup || _isReauthentication)
                                    ? TextInputAction.next
                                    : TextInputAction.done,
                                autofillHints: (_isSetup || _isReauthentication)
                                    ? const [AutofillHints.newPassword]
                                    : const [AutofillHints.password],
                                validator: (value) => _passwordInputError(
                                  value,
                                  newPassword: _isSetup || _isReauthentication,
                                ),
                                onFieldSubmitted: (_) =>
                                    _isSetup ? null : _submit(),
                              ),
                              if (_isSetup || _isReauthentication) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _confirmPassword,
                                  enabled: !_submitting,
                                  decoration: InputDecoration(
                                    labelText: context.ventioText(
                                      'native.ui.account_confirm_password',
                                    ),
                                  ),
                                  obscureText: true,
                                  textInputAction: TextInputAction.done,
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                      ? 'Confirm the password.'
                                      : null,
                                  onFieldSubmitted: (_) => _submit(),
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 16),
                                Text(
                                  _error!,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ],
                              if (!_isSetup && !_isReauthentication) ...[
                                if (widget.rememberSession != null)
                                  CheckboxListTile(
                                    key: const ValueKey('local-remember-me'),
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    value: _rememberMe,
                                    onChanged: _submitting ? null : (value) => setState(() => _rememberMe = value ?? false),
                                    title: const VentioText('native.ui.local_remember_me'),
                                    subtitle: const VentioText('native.ui.local_remember_me_hint'),
                                  ),
                                TextButton(
                                  onPressed: _submitting ? null : _recoverOwner,
                                  child: const Text('Forgot owner password?'),
                                ),
                              ],
                              const SizedBox(height: 20),
                              FilledButton(
                                onPressed: _submitting ? null : _submit,
                                child: Text(
                                  _submitting
                                      ? 'Please wait…'
                                      : _isSetup
                                      ? 'Create workspace'
                                      : _isReauthentication
                                      ? 'Set new owner credentials'
                                      : 'Sign in',
                                ),
                              ),
                              if (widget.diagnosticEventSource != null) ...[
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: _openLocalDiagnostics,
                                  child: const VentioText(
                                    'native.ui.local_local_diagnostics',
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              const VentioText(
                                'native.ui.local_the_workspace_database_is',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  String? _requiredName(String? value) =>
      value == null || value.trim().isEmpty || value.trim().length > 120
      ? 'Enter a name with 1 to 120 characters.'
      : null;

  Future<void> _openLocalDiagnostics() async {
    final source = widget.diagnosticEventSource;
    if (source == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticsCenterPage(store: source),
      ),
    );
  }
}
