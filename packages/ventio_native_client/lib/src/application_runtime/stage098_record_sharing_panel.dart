import 'package:flutter/material.dart';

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
      other is Stage098ShareRecipientChoice && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

typedef Stage098CreateShare = Future<void> Function(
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
    required this.createGrant,
    required this.revokeGrant,
    required this.refreshGrants,
    super.key,
  });

  final List<Stage098ShareRecipientChoice> eligibleRecipients;
  final List<LocalRecordSharingGrant> grants;
  final Map<String, String> recipientLabels;
  final bool canManage;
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
    if (!widget.canManage || _saving || recipient == null) return;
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
        setState(() => _error = 'The share could not be saved under current access.');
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
        setState(() => _error = 'The share could not be revoked under current access.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipients = widget.eligibleRecipients
        .where((item) => item.id.trim().isNotEmpty && item.label.trim().isNotEmpty)
        .toList(growable: false);
    final grants = widget.grants
        .where((grant) => grant.isActiveAt(DateTime.now().toUtc()))
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Local sharing', style: TextStyle(fontWeight: FontWeight.bold)),
        if (widget.canManage) ...[
          DropdownButtonFormField<Stage098ShareRecipientChoice>(
            value: _recipient,
            decoration: const InputDecoration(labelText: 'Local user or role'),
            items: recipients
                .map((recipient) => DropdownMenuItem(
                      value: recipient,
                      child: Text(recipient.label),
                    ))
                .toList(growable: false),
            onChanged: _saving ? null : (value) => setState(() => _recipient = value),
          ),
          DropdownButtonFormField<LocalRecordShareAccess>(
            value: _access,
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
                : (value) => setState(() => _access = value ?? LocalRecordShareAccess.read),
          ),
          DropdownButtonFormField<int?>(
            value: _expiryDays,
            decoration: const InputDecoration(labelText: 'Expiry'),
            items: const [
              DropdownMenuItem<int?>(value: null, child: Text('No expiry')),
              DropdownMenuItem<int?>(value: 1, child: Text('1 day')),
              DropdownMenuItem<int?>(value: 7, child: Text('7 days')),
              DropdownMenuItem<int?>(value: 30, child: Text('30 days')),
            ],
            onChanged: _saving ? null : (value) => setState(() => _expiryDays = value),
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
                widget.recipientLabels[
                      '${grant.recipientKind.name}:${grant.recipientId}'
                    ] ??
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
