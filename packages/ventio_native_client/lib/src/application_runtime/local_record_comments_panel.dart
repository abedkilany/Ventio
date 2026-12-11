import 'dart:convert';

import 'package:flutter/material.dart';

import '../records/local_record_comment_models.dart';
import '../records/local_record_comment_repository.dart';
import 'stage097_mention_composer.dart';

typedef LocalRecordCommentsLoader = Future<List<LocalRecordComment>> Function();
typedef LocalRecordCommentCreator = Future<void> Function(String body);
typedef LocalRecordCommentEditor =
    Future<void> Function(String commentId, String body);
typedef LocalRecordCommentDeleter = Future<void> Function(String commentId);
typedef LocalRecordCommentMentionCreator =
    Future<void> Function(String body, Set<String> recipientUserIds);
typedef LocalRecordCommentMentionEditor =
    Future<void> Function(
      String commentId,
      String body,
      Set<String> recipientUserIds,
    );
typedef LocalRecordCommentMentionRecipientsLoader =
    Future<Set<String>> Function(String commentId);

/// Standalone detail-section widget. The owning route binds each operation to
/// its store service and authorized record context.
class LocalRecordCommentsPanel extends StatefulWidget {
  const LocalRecordCommentsPanel({
    required this.loadComments,
    required this.addComment,
    required this.editComment,
    required this.deleteComment,
    this.eligibleMentionRecipients = const [],
    this.addCommentWithMentions,
    this.editCommentWithMentions,
    this.loadMentionRecipientUserIds,
    super.key,
  });

  final LocalRecordCommentsLoader loadComments;
  final LocalRecordCommentCreator addComment;
  final LocalRecordCommentEditor editComment;
  final LocalRecordCommentDeleter deleteComment;
  final List<Stage097MentionRecipient> eligibleMentionRecipients;
  final LocalRecordCommentMentionCreator? addCommentWithMentions;
  final LocalRecordCommentMentionEditor? editCommentWithMentions;
  final LocalRecordCommentMentionRecipientsLoader? loadMentionRecipientUserIds;

  @override
  LocalRecordCommentsPanelState createState() =>
      LocalRecordCommentsPanelState();
}

class LocalRecordCommentsPanelState extends State<LocalRecordCommentsPanel>
    with WidgetsBindingObserver {
  final _body = TextEditingController();
  List<LocalRecordComment> _comments = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Set<String> _mentionRecipientUserIds = const {};
  int _composerGeneration = 0;
  int _reloadGeneration = 0;
  bool? _routeWasCurrent;

  bool get hasUnsavedDraft =>
      _body.text.trim().isNotEmpty || _mentionRecipientUserIds.isNotEmpty;

  bool get isSaving => _saving;

  void discardDraft() {
    if (_saving) return;
    _body.clear();
    _mentionRecipientUserIds = const {};
    _composerGeneration++;
    if (mounted) setState(() {});
  }

  bool _exceedsBodyByteLimit(String body) =>
      utf8.encode(body).length > LocalRecordCommentRepository.maxBodyUtf8Bytes;

  bool get _commentExceedsByteLimit => _exceedsBodyByteLimit(_body.text);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final wasCurrent = _routeWasCurrent;
    _routeWasCurrent = isCurrent;
    if (wasCurrent == true && !isCurrent) {
      // A covered page must not retain comment text while permissions may
      // change in another route. Invalidate any in-flight result as well.
      _reloadGeneration++;
      if (mounted) {
        setState(() {
          _comments = const [];
          _loading = false;
          _error = null;
        });
      }
    } else if (wasCurrent == false && isCurrent) {
      _reload();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reloadGeneration++;
    _body.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final generation = ++_reloadGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _comments = const [];
    });
    try {
      final comments = await widget.loadComments();
      if (!mounted || generation != _reloadGeneration) return;
      setState(() {
        _comments = comments;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _reloadGeneration) return;
      setState(() {
        _comments = const [];
        _loading = false;
        _error = 'Comments are unavailable for this record.';
      });
    }
  }

  Future<void> _add() async {
    if (_saving) return;
    if (_commentExceedsByteLimit) {
      setState(() {});
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.addCommentWithMentions case final callback?) {
        await callback(_body.text, _mentionRecipientUserIds);
      } else {
        await widget.addComment(_body.text);
      }
      _body.clear();
      _mentionRecipientUserIds = const {};
      _composerGeneration++;
      await _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Comment could not be saved.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(LocalRecordComment comment) async {
    Set<String> selectedRecipientIds = const {};
    if (widget.loadMentionRecipientUserIds case final loader?) {
      try {
        selectedRecipientIds = await loader(comment.commentId);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Comment could not be edited.')),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final eligibleIds = widget.eligibleMentionRecipients
        .map((recipient) => recipient.userId)
        .toSet();
    selectedRecipientIds = selectedRecipientIds.intersection(eligibleIds);
    final controller = TextEditingController(text: comment.body);
    ModalRoute<dynamic>? editRoute;
    final nextBody = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          editRoute ??= ModalRoute.of(context);
          final exceedsByteLimit = _exceedsBodyByteLimit(controller.text);
          return AlertDialog(
            title: const Text('Edit comment'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.eligibleMentionRecipients.isEmpty)
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: 5,
                    maxLength: LocalRecordCommentRepository.maxBodyUtf8Bytes,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(labelText: 'Comment'),
                  )
                else
                  Stage097MentionComposer(
                    key: const ValueKey('comments-edit-mention-composer'),
                    eligibleRecipients: widget.eligibleMentionRecipients,
                    initialText: comment.body,
                    initialRecipientUserIds: selectedRecipientIds,
                    maxBodyUtf8Bytes:
                        LocalRecordCommentRepository.maxBodyUtf8Bytes,
                    onChanged: (body, recipientIds) {
                      controller.text = body;
                      selectedRecipientIds = recipientIds;
                      setDialogState(() {});
                    },
                  ),
                if (exceedsByteLimit)
                  Text(
                    'Comment exceeds ${LocalRecordCommentRepository.maxBodyUtf8Bytes} UTF-8 bytes.',
                    key: const ValueKey('comments-edit-body-limit-error'),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('edit-comment-save-button'),
                onPressed: exceedsByteLimit
                    ? null
                    : () => Navigator.pop(context, controller.text),
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    await editRoute?.completed;
    controller.dispose();
    if (nextBody == null || _exceedsBodyByteLimit(nextBody)) return;
    try {
      if (widget.editCommentWithMentions case final callback?) {
        await callback(comment.commentId, nextBody, selectedRecipientIds);
      } else {
        await widget.editComment(comment.commentId, nextBody);
      }
      await _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Comment could not be edited.')),
        );
      }
    }
  }

  Future<void> _delete(LocalRecordComment comment) async {
    try {
      await widget.deleteComment(comment.commentId);
      await _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Comment could not be deleted.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Comments', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (widget.eligibleMentionRecipients.isEmpty)
        TextField(
          controller: _body,
          maxLines: 3,
          maxLength: LocalRecordCommentRepository.maxBodyUtf8Bytes,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Add a comment',
            border: OutlineInputBorder(),
          ),
        )
      else
        Stage097MentionComposer(
          key: ValueKey('comments-composer-$_composerGeneration'),
          eligibleRecipients: widget.eligibleMentionRecipients,
          maxBodyUtf8Bytes: LocalRecordCommentRepository.maxBodyUtf8Bytes,
          onChanged: (body, recipientIds) {
            _body.text = body;
            _mentionRecipientUserIds = recipientIds;
            setState(() {});
          },
        ),
      if (_commentExceedsByteLimit)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Comment exceeds ${LocalRecordCommentRepository.maxBodyUtf8Bytes} UTF-8 bytes.',
            key: const ValueKey('comments-body-limit-error'),
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.tonalIcon(
          key: const ValueKey('add-record-comment-button'),
          onPressed: _saving || _commentExceedsByteLimit ? null : _add,
          icon: const Icon(Icons.add_comment_outlined),
          label: const Text('Add comment'),
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(error, key: const ValueKey('comments-error')),
        ),
      for (final comment in _comments)
        Card(
          key: ValueKey('comment-${comment.commentId}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(comment.body, key: ValueKey('body-${comment.commentId}')),
                const SizedBox(height: 6),
                Text(
                  '${comment.authorUserId} · ${comment.createdAtUtc.toUtc().toIso8601String()}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Edit comment',
                      onPressed: () => _edit(comment),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Delete comment',
                      onPressed: () => _delete(comment),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
