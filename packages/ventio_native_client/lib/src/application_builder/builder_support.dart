import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../platform/localization/app_localization.dart';
import '../application_runtime/dynamic_record_command_support.dart'
    show queueDynamicRecordCommand;

const Map<String, IconData> builderGeneratedPageIcons = {
  'list': Icons.view_list_outlined,
  'folder': Icons.folder_outlined,
  'article': Icons.article_outlined,
  'location': Icons.place_outlined,
  'business': Icons.business_outlined,
  'tag': Icons.sell_outlined,
  'event': Icons.event_outlined,
  'checklist': Icons.checklist,
  'grid': Icons.grid_view_outlined,
};

IconData builderGeneratedPageIcon(String? id) =>
    builderGeneratedPageIcons[id] ?? builderGeneratedPageIcons['list']!;

String builderExtensionMessageKey(String moduleId, String message) {
  final namespace = moduleId.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '_',
  );
  return 'extension.$namespace.module.$message';
}

String builderLocalDiagnosticsLabel(BuildContext context) => context
    .extensionMetadataText('native.ui.local_diagnostics', 'Local diagnostics');



Future<void> queueBuilderDynamicRecordCommand({
  required LocalCommandQueue? queue,
  required LocalExtensionStore store,
  required HostConnectionProfile? profile,
  required LocalExtensionRecord record,
  required String? moduleVersion,
  required DocTypeDefinition definition,
  required Map<String, dynamic> values,
}) => queueDynamicRecordCommand(
  queue: queue,
  store: store,
  profile: profile,
  record: record,
  moduleVersion: moduleVersion,
  definition: definition,
  values: values,
);
