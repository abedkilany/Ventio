import 'dart:convert';

import 'package:flutter/material.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/localization/app_localization.dart';
import '../platform/records/local_record_revision_history_service.dart';
import '../records/local_record_revision_history_repository.dart';

/// Internal local-only history route. The backing service reauthorizes each
/// read and returns only paths allowed by the live S043 field policy.
final class DynamicRecordRevisionHistoryPage extends StatefulWidget {
  const DynamicRecordRevisionHistoryPage({
    required this.store,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    super.key,
  });

  final LocalExtensionStore store;
  final String moduleId;
  final String docTypeName;
  final String recordId;

  @override
  State<DynamicRecordRevisionHistoryPage> createState() =>
      _DynamicRecordRevisionHistoryPageState();
}

final class _DynamicRecordRevisionHistoryPageState
    extends State<DynamicRecordRevisionHistoryPage>
    with WidgetsBindingObserver {
  late Future<List<LocalRecordRevisionHistoryEntry>> _history;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _history = _requestHistory();
  }

  @override
  void didUpdateWidget(covariant DynamicRecordRevisionHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.docTypeName != widget.docTypeName ||
        oldWidget.recordId != widget.recordId) {
      _history = _requestHistory();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<List<LocalRecordRevisionHistoryEntry>> _requestHistory() =>
      _readHistory();

  Future<List<LocalRecordRevisionHistoryEntry>> _readHistory() async {
    try {
      // Until S037–S045 is accepted, the new history route remains
      // owner-only. This uses the current store session, never a caller ID.
      await widget.store.requireLocalOwnerAuthority();
    } on Object {
      throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'The record is not available.',
      );
    }
    return LocalRecordRevisionHistoryService(widget.store).readHistory(
      moduleId: widget.moduleId,
      docTypeName: widget.docTypeName,
      recordId: widget.recordId,
    );
  }

  void _reload() => setState(() => _history = _requestHistory());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(
        key: const ValueKey('record-revision-history-back'),
      ),
      title: const VentioText('native.ui.version_history'),
    ),
    body: FutureBuilder<List<LocalRecordRevisionHistoryEntry>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final entries = snapshot.data;
        if (snapshot.hasError || entries == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.ventioText('native.ui.form_save_failed')),
            ),
          );
        }
        if (entries.isEmpty) return const SizedBox.shrink();
        return ListView.builder(
          key: const ValueKey('record-revision-history-list'),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.ventioText(
                        'native.ui.record_revision',
                        params: {
                          'revision': entry.currentRevision ?? 'deleted',
                        },
                      ),
                    ),
                    Text(entry.reason),
                    Text(entry.occurredAtUtc.toIso8601String()),
                    if (entry.actorUserId != null) Text(entry.actorUserId!),
                    for (final change in entry.changes)
                      ListTile(
                        key: ValueKey(
                          'record-revision-change-${entry.sequence}-${change.fieldPath}',
                        ),
                        contentPadding: EdgeInsets.zero,
                        title: Text(change.fieldPath),
                        subtitle: Text(
                          '${_encode(change.beforeValue)}  →  ${_encode(change.afterValue)}',
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );

  String _encode(Object? value) => value == null ? '∅' : jsonEncode(value);
}
