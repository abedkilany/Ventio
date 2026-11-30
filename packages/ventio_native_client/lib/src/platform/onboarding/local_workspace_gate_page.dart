import 'dart:async';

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
    super.key,
  });

  final LocalWorkspaceService service;
  final DiagnosticEventSource? diagnosticEventSource;
  final ValueChanged<LocalWorkspaceSession> onAuthenticated;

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
  bool _reauthenticationRequired = false;
  String? _error;

  bool get _isSetup => _workspace == null && !_reauthenticationRequired;
  bool get _isReauthentication =>
      _workspace == null && _reauthenticationRequired;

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
      if (!mounted) return;
      setState(() {
        _workspace = workspace;
        _reauthenticationRequired = reauthentication;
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
      final session = _isSetup
          ? await widget.service.createWorkspace(
              workspaceName: _workspaceName.text,
              ownerDisplayName: _ownerName.text,
              username: _username.text,
              password: _password.text,
            )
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
                                validator: (value) =>
                                    value == null || value.runes.length < 15
                                    ? 'Use at least 15 characters.'
                                    : null,
                                onFieldSubmitted: (_) =>
                                    _isSetup ? null : _submit(),
                              ),
                              if (_isSetup || _isReauthentication) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _confirmPassword,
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
