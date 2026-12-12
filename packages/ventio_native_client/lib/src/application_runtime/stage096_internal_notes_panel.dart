import 'dart:convert';

import 'package:flutter/material.dart';

import '../records/stage096_internal_note_models.dart';
import '../records/stage096_internal_note_repository.dart';
import 'stage097_mention_composer.dart';

typedef Stage096InternalNoteMentionCreator =
    Future<void> Function(String body, Set<String> recipientUserIds);
typedef Stage096InternalNoteMentionEditor =
    Future<void> Function(String id, String body, Set<String> recipientUserIds);
typedef Stage096InternalNoteMentionRecipientsLoader =
    Future<Set<String>> Function(String id);

class Stage096InternalNotesPanel extends StatefulWidget {
  const Stage096InternalNotesPanel({
    required this.loadNotes,
    required this.addNote,
    required this.editNote,
    required this.deleteNote,
    required this.canManageNote,
    required this.currentSession,
    this.eligibleMentionRecipients = const [],
    this.addNoteWithMentions,
    this.editNoteWithMentions,
    this.loadMentionRecipientUserIds,
    super.key,
  });

  final Future<List<LocalInternalNote>> Function() loadNotes;
  final Future<void> Function(String body) addNote;
  final Future<void> Function(String id, String body) editNote;
  final Future<void> Function(String id) deleteNote;
  final bool Function(LocalInternalNote note) canManageNote;
  final Object? Function() currentSession;
  final List<Stage097MentionRecipient> eligibleMentionRecipients;
  final Stage096InternalNoteMentionCreator? addNoteWithMentions;
  final Stage096InternalNoteMentionEditor? editNoteWithMentions;
  final Stage096InternalNoteMentionRecipientsLoader?
  loadMentionRecipientUserIds;

  @override
  Stage096InternalNotesPanelState createState() =>
      Stage096InternalNotesPanelState();
}

class Stage096InternalNotesPanelState extends State<Stage096InternalNotesPanel>
    with WidgetsBindingObserver {
  final _body = TextEditingController();
  final _editor = TextEditingController();
  LocalInternalNote? _editingNote;
  int _editGeneration = 0;
  List<LocalInternalNote> _notes = const [];
  bool _loading = true;
  bool _saving = false;
  int _generation = 0;
  bool? _routeWasCurrent;
  Object? _sessionSnapshot;
  Set<String> _mentionRecipientUserIds = const {};
  Set<String> _editingMentionRecipientUserIds = const {};
  Set<String> _editingInitialMentionRecipientUserIds = const {};
  int _composerGeneration = 0;
  bool _foreground = true;

  bool get hasUnsavedDraft {
    if (_body.text.trim().isNotEmpty || _mentionRecipientUserIds.isNotEmpty) {
      return true;
    }
    final note = _editingNote;
    if (note == null) return false;
    return _editor.text != note.body ||
        _editingMentionRecipientUserIds.length !=
            _editingInitialMentionRecipientUserIds.length ||
        !_editingMentionRecipientUserIds.containsAll(
          _editingInitialMentionRecipientUserIds,
        );
  }

  bool get isSaving => _saving;

  void discardDraft() {
    if (_saving) return;
    _body.clear();
    _mentionRecipientUserIds = const {};
    _composerGeneration++;
    if (_editingNote != null) {
      _cancelEdit();
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionSnapshot = widget.currentSession();
    _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _checkSessionAndReload();
    } else {
      _clearSensitive();
    }
  }

  @override
  void didUpdateWidget(covariant Stage096InternalNotesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkSessionAndReload();
  }

  void _checkSessionAndReload() {
    final current = widget.currentSession();
    if (current == null || !identical(current, _sessionSnapshot)) {
      _sessionSnapshot = current;
      _clearSensitive();
    }
    if (_foreground && current != null && _routeWasCurrent != false) _reload();
  }

  void _clearSensitive() {
    _generation++;
    if (!mounted) return;
    _body.clear();
    _editor.clear();
    _mentionRecipientUserIds = const {};
    _editingMentionRecipientUserIds = const {};
    _editingInitialMentionRecipientUserIds = const {};
    _composerGeneration++;
    _editGeneration++;
    setState(() {
      _editingNote = null;
      _notes = const [];
      _loading = false;
      _saving = false;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final wasCurrent = _routeWasCurrent;
    _routeWasCurrent = isCurrent;
    if (wasCurrent == true && !isCurrent) {
      _clearSensitive();
    } else if (wasCurrent == false && isCurrent) {
      _checkSessionAndReload();
    }
  }

  Future<void> _reload() async {
    if (!_contextCurrent) return;
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _loading = true;
        _notes = const [];
      });
    }
    try {
      final notes = await widget.loadNotes();
      if (!mounted || generation != _generation) return;
      if (!_contextCurrent) {
        _clearSensitive();
        return;
      }
      final editing = _editingNote;
      final keepEdit =
          editing != null &&
          notes.any(
            (note) =>
                note.noteId == editing.noteId &&
                note.body == editing.body &&
                widget.canManageNote(note),
          );
      if (editing != null && !keepEdit) {
        _editor.clear();
        _editGeneration++;
      }
      setState(() {
        if (!keepEdit) _editingNote = null;
        _notes = notes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _clearSensitive();
    }
  }

  bool get _contextCurrent =>
      mounted &&
      _foreground &&
      _routeWasCurrent != false &&
      _sessionSnapshot != null &&
      identical(_sessionSnapshot, widget.currentSession());

  Future<void> _add() async {
    if (!_contextCurrent || _saving) return;
    final body = _body.text;
    if (body.trim().isEmpty ||
        utf8.encode(body).length >
            Stage096InternalNoteRepository.maxBodyUtf8Bytes) {
      return;
    }
    final session = widget.currentSession();
    final generation = _generation;
    setState(() => _saving = true);
    try {
      if (widget.addNoteWithMentions case final callback?) {
        await callback(body, _mentionRecipientUserIds);
      } else {
        await widget.addNote(body);
      }
      if (!mounted ||
          generation != _generation ||
          !identical(session, widget.currentSession())) {
        return;
      }
      _body.clear();
      _mentionRecipientUserIds = const {};
      _composerGeneration++;
      await _reload();
    } catch (_) {
      if (mounted && generation == _generation && _contextCurrent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Internal note could not be saved.')),
        );
      }
    } finally {
      if (mounted && identical(session, widget.currentSession())) {
        setState(() => _saving = false);
      }
    }
  }

  // An inline editor does not cover its own record route. Sensitive buffers
  // are still cleared on actual route, session and lifecycle invalidation.
  Future<void> _edit(LocalInternalNote note) async {
    if (!_contextCurrent || _saving || !widget.canManageNote(note)) return;
    final session = widget.currentSession();
    var recipientIds = const <String>{};
    if (widget.loadMentionRecipientUserIds case final loader?) {
      try {
        recipientIds = await loader(note.noteId);
      } catch (_) {
        if (mounted &&
            _contextCurrent &&
            identical(session, widget.currentSession())) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Internal note could not be edited.')),
          );
        }
        return;
      }
    }
    if (!_contextCurrent ||
        !identical(session, widget.currentSession()) ||
        !widget.canManageNote(note)) {
      return;
    }
    final eligibleIds = widget.eligibleMentionRecipients
        .map((recipient) => recipient.userId)
        .toSet();
    recipientIds = recipientIds.intersection(eligibleIds);
    _editGeneration++;
    _editor.text = note.body;
    _editingInitialMentionRecipientUserIds = Set.unmodifiable(recipientIds);
    setState(() {
      _editingNote = note;
      _editingMentionRecipientUserIds = recipientIds;
    });
  }

  void _cancelEdit() {
    _editGeneration++;
    _editor.clear();
    _editingMentionRecipientUserIds = const {};
    _editingInitialMentionRecipientUserIds = const {};
    if (mounted) {
      setState(() {
        _editingNote = null;
        _composerGeneration++;
      });
    }
  }

  Future<void> _saveEdit() async {
    final note = _editingNote;
    if (!_contextCurrent ||
        _saving ||
        _loading ||
        note == null ||
        !widget.canManageNote(note)) {
      return;
    }
    final body = _editor.text;
    if (body.trim().isEmpty ||
        utf8.encode(body).length >
            Stage096InternalNoteRepository.maxBodyUtf8Bytes) {
      return;
    }
    final session = widget.currentSession();
    final editGeneration = _editGeneration;
    setState(() => _saving = true);
    try {
      if (widget.editNoteWithMentions case final callback?) {
        await callback(note.noteId, body, _editingMentionRecipientUserIds);
      } else {
        await widget.editNote(note.noteId, body);
      }
      if (!_contextCurrent ||
          editGeneration != _editGeneration ||
          !identical(session, widget.currentSession())) {
        return;
      }
      _cancelEdit();
      await _reload();
    } catch (_) {
      if (mounted &&
          _contextCurrent &&
          editGeneration == _editGeneration &&
          identical(session, widget.currentSession())) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Internal note could not be edited.')),
        );
      }
    } finally {
      if (mounted && identical(session, widget.currentSession())) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _delete(LocalInternalNote note) async {
    if (!_contextCurrent ||
        _saving ||
        _loading ||
        !widget.canManageNote(note)) {
      return;
    }
    final session = widget.currentSession();
    final generation = _generation;
    setState(() => _saving = true);
    try {
      await widget.deleteNote(note.noteId);
      if (!mounted ||
          generation != _generation ||
          !identical(session, widget.currentSession())) {
        return;
      }
      await _reload();
    } catch (_) {
      if (mounted &&
          _contextCurrent &&
          generation == _generation &&
          identical(session, widget.currentSession())) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Internal note could not be deleted.')),
        );
      }
    } finally {
      if (mounted && identical(session, widget.currentSession())) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _body.dispose();
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Internal notes',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 8),
      if (widget.eligibleMentionRecipients.isEmpty)
        TextField(
          controller: _body,
          enabled: _contextCurrent && !_saving,
          maxLines: 3,
          maxLength: Stage096InternalNoteRepository.maxBodyUtf8Bytes,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Add an internal note',
            border: OutlineInputBorder(),
          ),
        )
      else
        Stage097MentionComposer(
          key: ValueKey('notes-composer-$_composerGeneration'),
          eligibleRecipients: widget.eligibleMentionRecipients,
          maxBodyUtf8Bytes: Stage096InternalNoteRepository.maxBodyUtf8Bytes,
          onChanged: (body, recipientIds) {
            _body.text = body;
            _mentionRecipientUserIds = recipientIds;
            setState(() {});
          },
        ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: !_contextCurrent || _saving ? null : _add,
          child: const Text('Save note'),
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_contextCurrent && _editingNote != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Edit internal note'),
            if (widget.eligibleMentionRecipients.isEmpty)
              TextField(
                key: const ValueKey('stage096-inline-editor'),
                controller: _editor,
                enabled: !_saving,
                maxLines: 5,
                maxLength: Stage096InternalNoteRepository.maxBodyUtf8Bytes,
                onChanged: (_) => setState(() {}),
              )
            else
              Stage097MentionComposer(
                key: ValueKey('stage096-edit-composer-$_editGeneration'),
                eligibleRecipients: widget.eligibleMentionRecipients,
                initialText: _editor.text,
                initialRecipientUserIds: _editingMentionRecipientUserIds,
                maxBodyUtf8Bytes:
                    Stage096InternalNoteRepository.maxBodyUtf8Bytes,
                onChanged: (body, recipientIds) {
                  _editor.text = body;
                  _editingMentionRecipientUserIds = recipientIds;
                  setState(() {});
                },
              ),
            Wrap(
              children: [
                TextButton(
                  onPressed: _saving ? null : _cancelEdit,
                  child: const Text('Cancel edit'),
                ),
                FilledButton(
                  onPressed: _saving || _loading ? null : _saveEdit,
                  child: const Text('Save edit'),
                ),
              ],
            ),
          ],
        ),
      if (_contextCurrent)
        for (final note in _notes)
          Card(
            child: ListTile(
              title: SelectableText(note.body),
              subtitle: Text(
                'Internal • ${note.authorUserId} • ${note.createdAtUtc.toLocal()}',
              ),
              trailing: widget.canManageNote(note)
                  ? Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Edit internal note',
                          onPressed: _saving ? null : () => _edit(note),
                          icon: const Icon(Icons.edit),
                        ),
                        IconButton(
                          tooltip: 'Delete internal note',
                          onPressed: _saving ? null : () => _delete(note),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    )
                  : null,
            ),
          ),
    ],
  );
}
