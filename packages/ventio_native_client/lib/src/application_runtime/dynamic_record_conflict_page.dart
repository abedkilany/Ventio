import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../host/host_credentials.dart';
import '../platform/localization/app_localization.dart';
import 'dynamic_record_form_page.dart';
import 'runtime_presentation_support.dart';

class DynamicRecordConflictPage extends StatefulWidget {
  const DynamicRecordConflictPage({
    required this.store,
    required this.queue,
    required this.moduleId,
    required this.definition,
    required this.scope,
    required this.record,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final LocalExtensionRecord record;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;

  @override
  State<DynamicRecordConflictPage> createState() =>
      _DynamicRecordConflictPageState();
}

class _DynamicRecordConflictPageState extends State<DynamicRecordConflictPage> {
  late final Map<String, String> _sources = {
    for (final field in widget.definition.fields) field.name: 'local',
  };
  bool _saving = false;

  Future<void> _useHostVersion() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.use_host_version'),
        content: const VentioText(
          'native.ui.this_replaces_the_local_provisional_values_with_the_latest_host_values_o',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.replace_local_values'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.store.resolveConflictWithHostSnapshot(
        recordId: widget.record.recordId,
        scope: widget.scope,
        readableFields: widget.readableFields,
        writableFields: widget.writableFields,
        creatableFields: widget.creatableFields,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _mergeAndEdit() async {
    final hostValues = widget.record.conflictValues;
    if (hostValues == null) return;
    final merged = <String, dynamic>{};
    for (final field in widget.definition.fields.where(
      (field) =>
          widget.readableFields?.contains(field.name) ??
          field.readPermission == null,
    )) {
      final chooseHost = _sources[field.name] == 'host';
      if (chooseHost && hostValues.containsKey(field.name)) {
        merged[field.name] = hostValues[field.name];
      } else if (widget.record.values.containsKey(field.name)) {
        merged[field.name] = widget.record.values[field.name];
      } else if (hostValues.containsKey(field.name)) {
        merged[field.name] = hostValues[field.name];
      }
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: widget.readableFields,
          writableFields: widget.writableFields,
          creatableFields: widget.creatableFields,
          record: widget.record,
          initialValues: merged,
        ),
      ),
    );
    if (mounted && changed == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final hostValues = widget.record.conflictValues;
    if (hostValues == null || widget.record.conflictRevision == null) {
      return Scaffold(
        appBar: AppBar(
          title: const VentioText('native.ui.resolve_record_conflict'),
        ),
        body: const Center(
          child: VentioText(
            'native.ui.fetch_the_latest_host_version_before_reviewing_this_conflict',
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const VentioText('native.ui.review_record_conflict'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                context.ventioText(
                  'native.ui.choose_conflict_values',
                  params: {'revision': widget.record.conflictRevision},
                ),
              ),
              const SizedBox(height: 16),
              for (final field in widget.definition.fields.where(
                (field) =>
                    widget.readableFields?.contains(field.name) ??
                    field.readPermission == null,
              ))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.extensionMetadataText(
                            field.labelKey,
                            field.label,
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.ventioText(
                            'native.ui.local_value',
                            params: {
                              'value': runtimeDisplayValue(
                                context,
                                field,
                                widget.record.values[field.name],
                              ),
                            },
                          ),
                        ),
                        Text(
                          context.ventioText(
                            'native.ui.host_value',
                            params: {
                              'value': runtimeDisplayValue(
                                context,
                                field,
                                hostValues[field.name],
                              ),
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const VentioText('native.ui.keep_local'),
                              selected: _sources[field.name] == 'local',
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _sources[field.name] = 'local',
                                    ),
                            ),
                            ChoiceChip(
                              label: const VentioText('native.ui.use_host'),
                              selected: _sources[field.name] == 'host',
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _sources[field.name] = 'host',
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _useHostVersion,
                icon: const Icon(Icons.download_done),
                label: const VentioText(
                  'native.ui.discard_local_edits_and_use_host_version',
                ),
              ),
              if (widget.definition.operations.contains('update'))
                FilledButton.icon(
                  onPressed: _saving ? null : _mergeAndEdit,
                  icon: const Icon(Icons.merge_type),
                  label: const VentioText(
                    'native.ui.continue_with_selected_values',
                  ),
                )
              else
                const VentioText(
                  'native.ui.this_doctype_does_not_grant_the_update_operation_so_merged_values_cannot',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
