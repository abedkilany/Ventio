import 'dart:convert';

import 'package:flutter/material.dart';

import '../records/stage096_internal_note_models.dart';
import '../records/stage096_internal_note_repository.dart';

class Stage096InternalNotesPanel extends StatefulWidget {
  const Stage096InternalNotesPanel({
    required this.loadNotes,
    required this.addNote,
    required this.editNote,
    required this.deleteNote,
    required this.canManageNote,
    required this.currentSession,
    super.key,
  });

  final Future<List<LocalInternalNote>> Function() loadNotes;
  final Future<void> Function(String body) addNote;
  final Future<void> Function(String id, String body) editNote;
  final Future<void> Function(String id) deleteNote;
  final bool Function(LocalInternalNote note) canManageNote;
  final Object? Function() currentSession;

  @override
  State<Stage096InternalNotesPanel> createState() => _Stage096InternalNotesPanelState();
}

class _Stage096InternalNotesPanelState extends State<Stage096InternalNotesPanel>
    with WidgetsBindingObserver {
  final _body = TextEditingController();
  TextEditingController? _activeEditor;
  List<LocalInternalNote> _notes = const [];
  bool _loading = true;
  bool _saving = false;
  int _generation = 0;
  bool? _routeWasCurrent;
  Object? _sessionSnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionSnapshot = widget.currentSession();
    _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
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
    if (current != null) _reload();
  }

  void _clearSensitive() {
    _generation++;
    if (!mounted) return;
    _body.clear();
    _activeEditor?.clear();
    setState(() { _notes = const []; _loading = false; _saving = false; });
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
      _reload();
    }
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    if (mounted) setState(() { _loading = true; _notes = const []; });
    try {
      final notes = await widget.loadNotes();
      if (!mounted || generation != _generation ||
          !identical(_sessionSnapshot, widget.currentSession())) return;
      setState(() { _notes = notes; _loading = false; });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _body.clear();
      _activeEditor?.clear();
      setState(() { _notes = const []; _loading = false; });
    }
  }

  Future<void> _add() async {
    final body = _body.text;
    if (body.trim().isEmpty || utf8.encode(body).length > Stage096InternalNoteRepository.maxBodyUtf8Bytes) return;
    final session = widget.currentSession();
    final generation = _generation;
    setState(() => _saving = true);
    try {
      await widget.addNote(body);
      if (!mounted || generation != _generation ||
          !identical(session, widget.currentSession())) return;
      _body.clear();
      await _reload();
    } catch (_) {
      _body.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Internal note could not be saved.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(LocalInternalNote note) async {
    if (!widget.canManageNote(note)) return;
    final session = widget.currentSession();
    final generation = _generation;
    final controller = TextEditingController(text: note.body);
    _activeEditor = controller;
    final body = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Edit internal note'),
      content: TextField(controller: controller, autofocus: true, maxLines: 5),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save'))],
    ));
    controller.dispose();
    if (identical(_activeEditor, controller)) _activeEditor = null;
    if (generation != _generation || !identical(session, widget.currentSession())) return;
    if (body == null || body.trim().isEmpty || utf8.encode(body).length > Stage096InternalNoteRepository.maxBodyUtf8Bytes) return;
    try {
      await widget.editNote(note.noteId, body);
      if (!mounted || generation != _generation ||
          !identical(session, widget.currentSession())) return;
      await _reload();
    } catch (_) {
      controller.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Internal note could not be edited.')));
    }
  }

  Future<void> _delete(LocalInternalNote note) async {
    if (!widget.canManageNote(note)) return;
    final session = widget.currentSession();
    final generation = _generation;
    try {
      await widget.deleteNote(note.noteId);
      if (!mounted || generation != _generation ||
          !identical(session, widget.currentSession())) return;
      await _reload();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Internal note could not be deleted.')));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Internal notes', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      TextField(controller: _body, maxLines: 3, maxLength: Stage096InternalNoteRepository.maxBodyUtf8Bytes,
        decoration: const InputDecoration(labelText: 'Add an internal note', border: OutlineInputBorder())),
      Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _saving ? null : _add, child: const Text('Save note'))),
      if (_loading) const LinearProgressIndicator(),
      for (final note in _notes) Card(child: ListTile(
        title: SelectableText(note.body),
        subtitle: Text('Internal • ${note.authorUserId} • ${note.createdAtUtc.toLocal()}'),
        trailing: widget.canManageNote(note) ? Wrap(children: [IconButton(tooltip: 'Edit internal note', onPressed: () => _edit(note), icon: const Icon(Icons.edit)),
          IconButton(tooltip: 'Delete internal note', onPressed: () => _delete(note), icon: const Icon(Icons.delete_outline))]) : null,
      )),
    ],
  );
}
