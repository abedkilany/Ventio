part of '../extension_studio_page.dart';

class _HostConnectionValues {
  const _HostConnectionValues(this.endpoint, this.token);

  final String endpoint;
  final String token;
}

class _HostConnectionDialog extends StatefulWidget {
  const _HostConnectionDialog({this.profile});

  final HostConnectionProfile? profile;

  @override
  State<_HostConnectionDialog> createState() => _HostConnectionDialogState();
}

class _HostConnectionDialogState extends State<_HostConnectionDialog> {
  late final TextEditingController _endpoint = TextEditingController(
    text: widget.profile?.endpoint ?? '',
  );
  final TextEditingController _token = TextEditingController();

  @override
  void dispose() {
    _endpoint.dispose();
    _token.dispose();
    super.dispose();
  }

  void _save() {
    try {
      HostCredentialVault.normalizeEndpoint(Uri.parse(_endpoint.text.trim()));
      Navigator.pop(
        context,
        _HostConnectionValues(_endpoint.text.trim(), _token.text.trim()),
      );
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: VentioText(
            'native.ui.enter_an_https_host_origin_or_http_for_a_same_device_loopback_host',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.connect_to_host'),
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _endpoint,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: context.ventioText('native.ui.host_origin'),
              hintText: 'https://ventio-host.example.com:8443',
              helperText: context.ventioText(
                'native.ui.remote_hosts_require_https',
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: widget.profile == null
                  ? 'Host credential'
                  : 'Replace Host credential (optional)',
              helperText: widget.profile == null
                  ? 'Stored in this device’s secure credential vault.'
                  : 'Leave blank to reuse the credential stored for this endpoint.',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.verify_host'),
      ),
    ],
  );
}

class _HostScopeDialog extends StatefulWidget {
  const _HostScopeDialog({
    required this.tenantId,
    required this.scopes,
    this.initialCompanyId,
    this.initialBranchId,
  });

  final String tenantId;
  final List<HostScopeGrant> scopes;
  final String? initialCompanyId;
  final String? initialBranchId;

  @override
  State<_HostScopeDialog> createState() => _HostScopeDialogState();
}

class _HostScopeDialogState extends State<_HostScopeDialog> {
  HostScopeGrant? _selected;

  @override
  void initState() {
    super.initState();
    for (final scope in widget.scopes) {
      if (scope.companyId == widget.initialCompanyId &&
          scope.branchId == widget.initialBranchId) {
        _selected = scope;
        break;
      }
    }
    _selected ??= widget.scopes.first;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const VentioText('native.ui.choose_host_scope'),
      content: SizedBox(
        width: screen.width < 640 ? null : 560,
        height: screen.height * 0.45,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.ventioText(
                'native.ui.tenant_summary',
                params: {'tenantId': widget.tenantId},
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final scope in widget.scopes)
                    ListTile(
                      onTap: () => setState(() => _selected = scope),
                      leading: Icon(
                        _selected == scope
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text('${scope.companyId} / ${scope.branchId}'),
                      subtitle: Text(scope.permissions.join(' · ')),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const VentioText('native.ui.cancel'),
        ),
        FilledButton(
          onPressed: _selected == null
              ? null
              : () => Navigator.pop(context, _selected),
          child: const VentioText('native.ui.use_this_scope'),
        ),
      ],
    );
  }
}

String _approvedPackagesError(BuildContext context, Object error) {
  if (error is! HostPackageTransportException) {
    return context.ventioText('native.ui.host_package_request_failed');
  }
  final key = switch (error.code) {
    'CREDENTIAL_CEILING_DENIED' =>
      'native.ui.permission_denied_credential_ceiling',
    'USER_PERMISSION_DENIED' => 'native.ui.permission_denied_user_grant',
    'CREDENTIAL_SCOPE_DENIED' => 'native.ui.permission_denied_credential_scope',
    'AUTHORIZATION_STATE_UNAVAILABLE' ||
    'PERMISSION_DENIED' ||
    'SCOPE_DENIED' => 'native.ui.permission_denied_unclassified',
    _ => 'native.ui.host_package_request_failed',
  };
  return context.ventioText(key, params: {'code': error.code});
}

class _HostApprovedPackageDialog extends StatefulWidget {
  const _HostApprovedPackageDialog({
    required this.client,
    required this.companyId,
    required this.branchId,
  });

  final HostExtensionPackageClient client;
  final String companyId;
  final String branchId;

  @override
  State<_HostApprovedPackageDialog> createState() =>
      _HostApprovedPackageDialogState();
}

class _HostApprovedPackageDialogState
    extends State<_HostApprovedPackageDialog> {
  static const _pageSize = 30;
  final _packages = <HostApprovedPackageSummary>[];
  bool _loading = false;
  bool _hasMore = true;
  String? _afterModuleId;
  String? _afterVersion;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPage(reset: true);
  }

  Future<void> _loadPage({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _packages.clear();
        _afterModuleId = null;
        _afterVersion = null;
        _hasMore = true;
      }
    });
    try {
      final page = await widget.client.listApproved(
        companyId: widget.companyId,
        branchId: widget.branchId,
        limit: _pageSize,
        afterModuleId: _afterModuleId,
        afterVersion: _afterVersion,
      );
      if (!mounted) return;
      setState(() {
        _packages.addAll(page.packages);
        _hasMore = page.hasMore;
        final cursor = page.nextCursor;
        _afterModuleId = cursor?.moduleId;
        _afterVersion = cursor?.version;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = _approvedPackagesError(context, error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SizedBox(
        width: (size.width - 32).clamp(0.0, 640.0),
        height: (size.height - 32).clamp(0.0, 620.0),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VentioText(
                          'native.ui.approved_extensions',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.companyId} / ${widget.branchId}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: context.ventioText(
                      'native.ui.refresh_approved_extensions',
                    ),
                    onPressed: _loading ? null : () => _loadPage(reset: true),
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: context.ventioText('native.ui.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(),
              if (_error != null)
                MaterialBanner(
                  content: Text(_error!),
                  actions: [
                    TextButton(
                      onPressed: _loading ? null : () => _loadPage(),
                      child: const VentioText('native.ui.retry'),
                    ),
                  ],
                ),
              Expanded(
                child: _packages.isEmpty && !_loading && _error == null
                    ? const Center(
                        child: VentioText(
                          'native.ui.no_approved_extensions_are_available_for_this_host_scope',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.separated(
                        itemCount: _packages.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final package = _packages[index];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            leading: const CircleAvatar(
                              child: Icon(Icons.extension_outlined),
                            ),
                            title: Text(
                              context.extensionMetadataText(
                                _extensionMessageKey(package.moduleId, 'name'),
                                package.displayName,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${package.moduleId} · ${package.version}',
                                ),
                                if (package.description?.isNotEmpty == true)
                                  Text(
                                    context.extensionMetadataText(
                                      _extensionMessageKey(
                                        package.moduleId,
                                        'description',
                                      ),
                                      package.description!,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                            isThreeLine:
                                package.description?.isNotEmpty == true,
                            trailing: const Icon(Icons.download_outlined),
                            onTap: () => Navigator.pop(context, package),
                          );
                        },
                      ),
              ),
              if (_loading) const LinearProgressIndicator(),
              if (!_loading && _hasMore)
                Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    onPressed: () => _loadPage(),
                    icon: const Icon(Icons.expand_more),
                    label: const VentioText('native.ui.load_more'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtensionBundleImportDialog extends StatefulWidget {
  const _ExtensionBundleImportDialog();

  @override
  State<_ExtensionBundleImportDialog> createState() =>
      _ExtensionBundleImportDialogState();
}

class _ExtensionBundleImportDialogState
    extends State<_ExtensionBundleImportDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const VentioText('native.ui.install_extension_package'),
    content: SizedBox(
      width: 680,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const VentioText(
            'native.ui.paste_a_ventio_declarative_package_it_can_contain_schemas_and_ui_metadat',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            minLines: 8,
            maxLines: 14,
            maxLength: ExtensionBundle.maxEncodedBytes,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              labelText: context.ventioText('native.ui.package_json'),
              hintText: '{"manifest": ...}',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
                if (mounted) _controller.text = clipboard?.text ?? '';
              },
              icon: const Icon(Icons.content_paste),
              label: const VentioText('native.ui.paste_from_clipboard'),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const VentioText('native.ui.validate_package'),
      ),
    ],
  );
}

Future<HostSyncIdentity> _requireHostSyncIdentity(
  HostExtensionPackageClient client,
  HostConnectionProfile profile,
) async {
  final identity = await client.session();
  final selectedScopeIsGranted = identity.scopes.any(
    (scope) =>
        scope.companyId == profile.companyId &&
        scope.branchId == profile.branchId,
  );
  if (!identity.persistent ||
      identity.tenantId != profile.tenantId ||
      identity.actorId != profile.actorId ||
      identity.deviceId != profile.deviceId ||
      !selectedScopeIsGranted) {
    throw const HostPackageTransportException('HOST_PROFILE_IDENTITY_CHANGED');
  }
  return HostSyncIdentity(
    tenantId: profile.tenantId,
    companyId: profile.companyId,
    branchId: profile.branchId,
    actorId: profile.actorId!,
    deviceId: profile.deviceId!,
  );
}
