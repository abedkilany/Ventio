import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';

/// One currently eligible local recipient, supplied by the authenticated
/// identity/access layer. The stable ID is returned to the caller; only the
/// plain display label is shown to the user.
class Stage097MentionRecipient {
  const Stage097MentionRecipient({
    required this.userId,
    required this.displayName,
  });

  final String userId;
  final String displayName;

  @override
  bool operator ==(Object other) =>
      other is Stage097MentionRecipient && other.userId == userId;

  @override
  int get hashCode => userId.hashCode;
}

typedef Stage097MentionDraftChanged =
    void Function(String plainText, Set<String> selectedRecipientUserIds);

/// Plain-text editor with explicit recipient selection. Text typed into the
/// body is never parsed as a username, account ID or mention. Only selecting
/// an entry supplied by the current authorized recipient query adds its
/// stable user ID to the callback set.
class Stage097MentionComposer extends StatefulWidget {
  const Stage097MentionComposer({
    required this.eligibleRecipients,
    required this.onChanged,
    this.initialText = '',
    this.initialRecipientUserIds = const {},
    this.maxBodyUtf8Bytes = 12000,
    super.key,
  });

  final List<Stage097MentionRecipient> eligibleRecipients;
  final Stage097MentionDraftChanged onChanged;
  final String initialText;
  final Set<String> initialRecipientUserIds;
  final int maxBodyUtf8Bytes;

  @override
  State<Stage097MentionComposer> createState() =>
      _Stage097MentionComposerState();
}

class _Stage097MentionComposerState extends State<Stage097MentionComposer> {
  late final TextEditingController _controller;
  final Set<String> _selectedUserIds = {};
  String? _selectedCandidateId;

  Map<String, Stage097MentionRecipient> get _eligibleById {
    final result = <String, Stage097MentionRecipient>{};
    for (final recipient in widget.eligibleRecipients) {
      if (recipient.userId.trim().isEmpty ||
          recipient.userId.length > 256 ||
          recipient.displayName.trim().isEmpty ||
          recipient.displayName.length > 120) {
        continue;
      }
      result.putIfAbsent(recipient.userId, () => recipient);
    }
    return UnmodifiableMapView(result);
  }

  bool get _bodyTooLong =>
      utf8.encode(_controller.text).length > widget.maxBodyUtf8Bytes;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _selectedUserIds.addAll(
      widget.initialRecipientUserIds.where(_eligibleById.containsKey),
    );
  }

  @override
  void didUpdateWidget(covariant Stage097MentionComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeIds = _eligibleById.keys.toSet();
    final retained = _selectedUserIds.intersection(activeIds);
    if (retained.length != _selectedUserIds.length) {
      _selectedUserIds
        ..clear()
        ..addAll(retained);
      widget.onChanged(_controller.text, Set.unmodifiable(_selectedUserIds));
    }
    if (!activeIds.contains(_selectedCandidateId)) {
      _selectedCandidateId = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged(
    _controller.text,
    Set<String>.unmodifiable(_selectedUserIds),
  );

  void _addSelectedRecipient() {
    final id = _selectedCandidateId;
    if (id == null || !_eligibleById.containsKey(id)) return;
    if (_selectedUserIds.add(id)) _emit();
    setState(() => _selectedCandidateId = null);
  }

  void _removeRecipient(String userId) {
    if (_selectedUserIds.remove(userId)) _emit();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligibleById;
    final options = eligible.values
        .where((recipient) => !_selectedUserIds.contains(recipient.userId))
        .toList(growable: false);
    final selectedCandidate = eligible[_selectedCandidateId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('stage097-mention-plain-text'),
          controller: _controller,
          maxLines: 4,
          maxLength: widget.maxBodyUtf8Bytes,
          onChanged: (_) {
            setState(() {});
            _emit();
          },
          decoration: InputDecoration(
            labelText: 'Comment or note',
            errorText: _bodyTooLong
                ? 'Text exceeds ${widget.maxBodyUtf8Bytes} UTF-8 bytes.'
                : null,
          ),
        ),
        if (options.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: eligible.containsKey(_selectedCandidateId)
                ? _selectedCandidateId
                : null,
            decoration: const InputDecoration(
              labelText: 'Select a local recipient',
            ),
            items: options
                .map(
                  (recipient) => DropdownMenuItem(
                    value: recipient.userId,
                    child: Text(recipient.displayName),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) => setState(() => _selectedCandidateId = value),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('stage097-add-recipient'),
              onPressed: selectedCandidate == null
                  ? null
                  : _addSelectedRecipient,
              icon: const Icon(Icons.alternate_email),
              label: const Text('Add recipient'),
            ),
          ),
        ],
        if (_selectedUserIds.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final userId in _selectedUserIds)
                if (eligible[userId] case final recipient?)
                  InputChip(
                    key: ValueKey('stage097-recipient-$userId'),
                    label: Text(recipient.displayName),
                    onDeleted: () => _removeRecipient(userId),
                  ),
            ],
          ),
      ],
    );
  }
}
