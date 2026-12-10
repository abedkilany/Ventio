import 'package:flutter/material.dart';

import '../application_manager/local_extension_store.dart';
import '../records/stage098_local_record_sharing.dart';

/// A recipient returned by the authenticated local identity/role lookup.
/// The panel never accepts free-form identifiers or remote links.
class Stage098ShareRecipientChoice {
  const Stage098ShareRecipientChoice({
    required this.kind,
    required this.id,
    required this.label,
  });

  final LocalRecordShareRecipientKind kind;
  final String id;
  final String label;

  String get key => '${kind.name}:$id';

  @override
  bool operator ==(Object other) =>
      other is Stage098ShareRecipientChoice &&
      other.kind == kind &&
      other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

typedef Stage098CreateShare =
    Future<void> Function(
      Stage098ShareRecipientChoice recipient,
      LocalRecordShareAccess access,
      DateTime? expiresAtUtc,
    );
typedef Stage098RevokeShare = Future<void> Function(String grantId);
typedef Stage098RefreshShares = Future<void> Function();

/// Mounted-app controls for managing local record grants. Authentication,
/// grantor/delegation policy, role membership, record context and all access
/// decisions remain enforced by the repository on every operation.
class Stage098RecordSharingPanel extends StatefulWidget {
  const Stage098RecordSharingPanel({
    required this.eligibleRecipients,
    required this.grants,
    required this.recipientLabels,
    required this.canManage,
    this.allowCreate = true,
    required this.createGrant,
    required this.revokeGrant,
    required this.refreshGrants,
    super.key,
  });

  final List<Stage098ShareRecipientChoice> eligibleRecipients;
  final List<LocalRecordSharingGrant> grants;
  final Map<String, String> recipientLabels;
  final bool canManage;

  /// New grants are disabled for records that are no longer eligible to share.
  final bool allowCreate;
  final Stage098CreateShare createGrant;
  final Stage098RevokeShare revokeGrant;
  final Stage098RefreshShares refreshGrants;

  @override
  State<Stage098RecordSharingPanel> createState() =>
      _Stage098RecordSharingPanelState();
}

class _Stage098RecordSharingPanelState
    extends State<Stage098RecordSharingPanel> {
  Stage098ShareRecipientChoice? _recipient;
  LocalRecordShareAccess _access = LocalRecordShareAccess.read;
  int? _expiryDays;
  bool _saving = false;
  String? _error;

  DateTime? get _expiresAtUtc => _expiryDays == null
      ? null
      : DateTime.now().toUtc().add(Duration(days: _expiryDays!));

  Future<void> _create() async {
    final recipient = _recipient;
    if (!widget.canManage ||
        !widget.allowCreate ||
        _saving ||
        recipient == null) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.createGrant(recipient, _access, _expiresAtUtc);
      await widget.refreshGrants();
      if (mounted) setState(() => _recipient = null);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The share could not be saved under current access.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _revoke(String grantId) async {
    if (!widget.canManage || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.revokeGrant(grantId);
      await widget.refreshGrants();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The share could not be revoked under current access.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipients = widget.eligibleRecipients
        .where(
          (item) => item.id.trim().isNotEmpty && item.label.trim().isNotEmpty,
        )
        .toList(growable: false);
    final grants = widget.grants
        .where((grant) => grant.isActiveAt(DateTime.now().toUtc()))
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Local sharing',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        if (widget.canManage && widget.allowCreate) ...[
          DropdownButtonFormField<Stage098ShareRecipientChoice>(
            initialValue: _recipient,
            decoration: const InputDecoration(labelText: 'Local user or role'),
            items: recipients
                .map(
                  (recipient) => DropdownMenuItem(
                    value: recipient,
                    child: Text(recipient.label),
                  ),
                )
                .toList(growable: false),
            onChanged: _saving
                ? null
                : (value) => setState(() => _recipient = value),
          ),
          DropdownButtonFormField<LocalRecordShareAccess>(
            initialValue: _access,
            decoration: const InputDecoration(labelText: 'Access'),
            items: const [
              DropdownMenuItem(
                value: LocalRecordShareAccess.read,
                child: Text('Read only'),
              ),
              DropdownMenuItem(
                value: LocalRecordShareAccess.write,
                child: Text('Read and update'),
              ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(
                    () => _access = value ?? LocalRecordShareAccess.read,
                  ),
          ),
          DropdownButtonFormField<int?>(
            initialValue: _expiryDays,
            decoration: const InputDecoration(labelText: 'Expiry'),
            items: const [
              DropdownMenuItem<int?>(value: null, child: Text('No expiry')),
              DropdownMenuItem<int?>(value: 1, child: Text('1 day')),
              DropdownMenuItem<int?>(value: 7, child: Text('7 days')),
              DropdownMenuItem<int?>(value: 30, child: Text('30 days')),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _expiryDays = value),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const ValueKey('stage098-create-share'),
              onPressed: _saving || _recipient == null ? null : _create,
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share record'),
            ),
          ),
        ],
        if (_error != null)
          Text(_error!, key: const ValueKey('stage098-share-error')),
        if (grants.isEmpty)
          const Text('No active local shares.')
        else
          for (final grant in grants)
            ListTile(
              key: ValueKey('stage098-grant-${grant.grantId}'),
              title: Text(
                widget.recipientLabels['${grant.recipientKind.name}:${grant.recipientId}'] ??
                    'Local ${grant.recipientKind.name}',
              ),
              subtitle: Text(
                grant.access == LocalRecordShareAccess.read
                    ? 'Read only'
                    : 'Read and update',
              ),
              trailing: widget.canManage
                  ? IconButton(
                      tooltip: 'Revoke local share',
                      onPressed: _saving ? null : () => _revoke(grant.grantId),
                      icon: const Icon(Icons.link_off),
                    )
                  : null,
            ),
      ],
    );
  }
}

/// Store-backed panel mounted on the authenticated local record details page.
/// Identity enumeration is attempted only after the target-grant lookup has
/// passed the repository's current grant-management authorization.
class Stage098LocalRecordSharingSurface extends StatefulWidget {
  const Stage098LocalRecordSharingSurface({
    required this.store,
    required this.target,
    this.allowCreate = true,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalRecordSharingTarget target;
  final bool allowCreate;

  @override
  State<Stage098LocalRecordSharingSurface> createState() =>
      _Stage098LocalRecordSharingSurfaceState();
}

class _Stage098LocalRecordSharingSurfaceState
    extends State<Stage098LocalRecordSharingSurface> {
  late Future<
    ({
      List<Stage098ShareRecipientChoice> recipients,
      List<LocalRecordSharingGrant> grants,
      Map<String, String> labels,
    })
  >
  _load;

  @override
  void initState() {
    super.initState();
    _load = _read();
  }

  @override
  void didUpdateWidget(covariant Stage098LocalRecordSharingSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.target.workspaceId != widget.target.workspaceId ||
        oldWidget.target.moduleId != widget.target.moduleId ||
        oldWidget.target.docTypeName != widget.target.docTypeName ||
        oldWidget.target.recordId != widget.target.recordId ||
        oldWidget.target.scope.organizationId !=
            widget.target.scope.organizationId ||
        oldWidget.target.scope.companyId != widget.target.scope.companyId ||
        oldWidget.target.scope.branchId != widget.target.scope.branchId) {
      _load = _read();
    }
  }

  Future<
    ({
      List<Stage098ShareRecipientChoice> recipients,
      List<LocalRecordSharingGrant> grants,
      Map<String, String> labels,
    })
  >
  _read() async {
    final grants = await widget.store.recordSharing.listActiveGrants(
      widget.target,
    );
    final session = widget.store.authenticatedLocalSession;
    if (session == null || session.workspaceId != widget.target.workspaceId) {
      throw StateError('The local sharing session changed.');
    }
    final users = await widget.store.listLocalUsers();
    final roles = await widget.store.listLocalRoles();
    final recipients = <Stage098ShareRecipientChoice>[
      for (final user in users)
        if (user.isEnabled && user.userId != session.userId)
          Stage098ShareRecipientChoice(
            kind: LocalRecordShareRecipientKind.user,
            id: user.userId,
            label: user.displayName,
          ),
      for (final role in roles)
        if (!role.isReserved && role.name.trim().isNotEmpty)
          Stage098ShareRecipientChoice(
            kind: LocalRecordShareRecipientKind.role,
            id: role.roleId,
            label: 'Role · ${role.name}',
          ),
    ];
    return (
      recipients: List<Stage098ShareRecipientChoice>.unmodifiable(recipients),
      grants: grants,
      labels: Map<String, String>.unmodifiable({
        for (final user in users)
          '${LocalRecordShareRecipientKind.user.name}:${user.userId}':
              user.displayName,
        for (final role in roles)
          '${LocalRecordShareRecipientKind.role.name}:${role.roleId}':
              'Role · ${role.name}',
      }),
    );
  }

  void _refresh() {
    if (mounted) setState(() => _load = _read());
  }

  Future<void> _create(
    Stage098ShareRecipientChoice recipient,
    LocalRecordShareAccess access,
    DateTime? expiry,
  ) async {
    if (recipient.kind == LocalRecordShareRecipientKind.user) {
      await widget.store.recordSharing.createGrant(
        target: widget.target,
        recipientUserId: recipient.id,
        access: access,
        expiresAtUtc: expiry,
      );
    } else {
      await widget.store.recordSharing.createRoleGrant(
        target: widget.target,
        recipientRoleId: recipient.id,
        access: access,
        expiresAtUtc: expiry,
      );
    }
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<
        ({
          List<Stage098ShareRecipientChoice> recipients,
          List<LocalRecordSharingGrant> grants,
          Map<String, String> labels,
        })
      >(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return const Text(
              'Local sharing is unavailable under the current policy.',
            );
          }
          final data = snapshot.requireData;
          return Stage098RecordSharingPanel(
            eligibleRecipients: data.recipients,
            grants: data.grants,
            recipientLabels: data.labels,
            canManage: true,
            allowCreate: widget.allowCreate,
            createGrant: _create,
            revokeGrant: (grantId) => widget.store.recordSharing.revokeGrant(
              target: widget.target,
              grantId: grantId,
            ),
            refreshGrants: () async => _refresh(),
          );
        },
      );
}
