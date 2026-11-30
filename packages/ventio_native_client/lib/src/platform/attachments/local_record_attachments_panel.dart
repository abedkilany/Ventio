import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../localization/app_localization.dart';
import 'package:path/path.dart' as p;

import '../../application_manager/local_extension_store.dart';
import 'local_attachment_store.dart';
import 'local_record_attachment_service.dart';

class LocalRecordAttachmentsPanel extends StatefulWidget {
  const LocalRecordAttachmentsPanel({
    required this.service,
    required this.record,
    required this.scope,
    super.key,
  });

  final LocalRecordAttachmentService service;
  final LocalExtensionRecord record;
  final RecordScope scope;

  @override
  State<LocalRecordAttachmentsPanel> createState() =>
      _LocalRecordAttachmentsPanelState();
}

class _LocalRecordAttachmentsPanelState
    extends State<LocalRecordAttachmentsPanel> {
  final _sourcePath = TextEditingController();
  final _destinationPath = TextEditingController();
  List<AttachmentMetadata> _attachments = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant LocalRecordAttachmentsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record.recordId != widget.record.recordId ||
        oldWidget.service != widget.service) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _sourcePath.dispose();
    _destinationPath.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final attachments = await widget.service.list(
        record: widget.record,
        scope: widget.scope,
      );
      if (!mounted) return;
      setState(() {
        _attachments = attachments;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = 'Attachments could not be loaded.';
        _loading = false;
      });
    }
  }

  Future<void> _upload() async {
    if (_busy) return;
    final path = _sourcePath.text.trim();
    if (path.isEmpty || !p.isAbsolute(path)) {
      setState(() => _error = 'Enter an absolute path to a local file.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = File(path);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw const AttachmentException(AttachmentError.invalidName);
      }
      final length = await file.length();
      if (length <= 0 || length > LocalAttachmentStore.defaultMaxFileBytes) {
        throw const AttachmentException(AttachmentError.quotaExceeded);
      }
      final extension = p.extension(path).toLowerCase();
      final contentType = switch (extension) {
        '.pdf' => 'application/pdf',
        '.png' => 'image/png',
        '.jpg' || '.jpeg' => 'image/jpeg',
        '.txt' => 'text/plain',
        _ => throw const AttachmentException(AttachmentError.unsupportedType),
      };
      final bytes = await file.readAsBytes();
      if (bytes.length != length) {
        throw const AttachmentException(AttachmentError.invalidContent);
      }
      await widget.service.upload(
        record: widget.record,
        scope: widget.scope,
        filename: p.basename(path),
        contentType: contentType,
        bytes: Uint8List.fromList(bytes),
      );
      _sourcePath.clear();
      await _refresh();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _read(AttachmentMetadata attachment) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final content = await widget.service.read(
        record: widget.record,
        scope: widget.scope,
        id: attachment.id,
      );
      if (!mounted) return;
      final Widget body = switch (content.metadata.contentType) {
        'text/plain' => SelectableText(utf8.decode(content.bytes)),
        'image/png' || 'image/jpeg' => Image.memory(
          content.bytes,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              const VentioText('native.ui.local_image_preview_is_unavailable'),
        ),
        _ => VentioText(
          'native.ui.local_content_integrity_verified_byt',
          params: {'value1': content.metadata.byteCount},
        ),
      };
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(content.metadata.filename),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
            child: SingleChildScrollView(child: body),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.ui.close'),
            ),
          ],
        ),
      );
    } on Object catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(AttachmentMetadata attachment) async {
    if (_busy) return;
    final path = _destinationPath.text.trim();
    if (path.isEmpty || !p.isAbsolute(path)) {
      setState(() => _error = 'Enter an absolute path to an existing folder.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await widget.service.export(
        record: widget.record,
        scope: widget.scope,
        id: attachment.id,
        destination: Directory(path),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: VentioText(
              'native.ui.local_exported_to',
              params: {'value1': file.path},
            ),
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(AttachmentMetadata attachment) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.local_remove_attachment'),
        content: VentioText(
          'native.ui.local_remove_from_this_record',
          params: {'value1': attachment.filename},
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.remove(
        record: widget.record,
        scope: widget.scope,
        id: attachment.id,
      );
      await _refresh();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _safeError(Object error) => switch (error) {
    AttachmentException(:final code) =>
      'Attachment operation failed (${code.name}).',
    _ => 'Attachment operation failed.',
  };

  @override
  Widget build(BuildContext context) => Card(
    key: const ValueKey('local-record-attachments'),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VentioText(
            'native.ui.local_attachments',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('attachment-source-path'),
            controller: _sourcePath,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: context.ventioText('native.ui.local_path_to_a_local'),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('attachment-upload'),
              onPressed: _busy ? null : _upload,
              icon: const Icon(Icons.attach_file),
              label: const VentioText('native.ui.local_attach_file'),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (!_loading && _attachments.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: VentioText('native.ui.local_no_attachments'),
            ),
          for (final attachment in _attachments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: Text(attachment.filename),
              subtitle: VentioText(
                'native.ui.local_bytes',
                params: {
                  'value1': attachment.contentType,
                  'value2': attachment.byteCount,
                },
              ),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    key: ValueKey('attachment-read-${attachment.id}'),
                    tooltip: context.ventioText('native.ui.local_read'),
                    onPressed: _busy ? null : () => _read(attachment),
                    icon: const Icon(Icons.visibility_outlined),
                  ),
                  IconButton(
                    key: ValueKey('attachment-export-${attachment.id}'),
                    tooltip: context.ventioText('native.ui.local_export'),
                    onPressed: _busy ? null : () => _export(attachment),
                    icon: const Icon(Icons.save_alt_outlined),
                  ),
                  IconButton(
                    key: ValueKey('attachment-remove-${attachment.id}'),
                    tooltip: context.ventioText('native.ui.remove'),
                    onPressed: _busy ? null : () => _remove(attachment),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          if (_attachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('attachment-export-directory'),
              controller: _destinationPath,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.ui.local_existing_folder_path_for',
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
