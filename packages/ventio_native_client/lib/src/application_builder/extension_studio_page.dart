import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import 'package:ventio_core/ventio_core.dart';

import '../platform/localization/app_localization.dart';
import '../synchronization/client_pairing_page.dart';
import '../synchronization/command_id.dart';
import '../administration/diagnostics_center_page.dart';
import '../administration/device_management_page.dart';
import '../application_manager/local_extension_store.dart';
import '../application_manager/local_application_templates.dart';
import '../platform/applications/local_application_service.dart';
import '../host/host_credentials.dart';
import '../host/host_diagnostics.dart';
import '../host/host_device_management.dart';
import '../application_manager/host_extension_packages.dart';
import '../application_manager/host_extension_review_page.dart';
import '../host/host_overview_page.dart';
import '../host/host_readiness.dart';
import '../host/host_setup.dart';
import '../host/host_setup_page.dart';
import '../host/host_settings_page.dart';
import '../host/host_user_management.dart';
import '../synchronization/host_sync_service.dart';
import '../host/host_transport.dart';
import '../database/local_command_queue.dart';
import '../diagnostics/local_diagnostics.dart';
import '../administration/maintenance_request_page.dart';
import '../application_runtime/print_format_renderer.dart';
import '../application_runtime/dynamic_record_form_page.dart';
import '../application_runtime/dynamic_record_details_page.dart';
import '../application_runtime/dynamic_record_conflict_page.dart';
import '../application_runtime/dynamic_record_command_support.dart'
    show queueDynamicRecordCommand;
import '../application_runtime/runtime_presentation_support.dart'
    show
        RuntimeLocalOnlyNotice,
        runtimeEnumLabel,
        runtimeDisplayValue,
        runtimeRecordTitle;

import '../database/queued_record_reconciliation.dart';
import '../administration/role_administration_page.dart';
import '../synchronization/synchronization_page.dart';
import '../platform/workspaces/workspace_page.dart';
import '../testing/transport_fixture.dart';
import '../administration/users_permissions_page.dart';
import '../host/host_setup_windows.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import '../database/app_database.dart';
import '../platform/system_settings/system_settings_page.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/attachments/local_record_attachments_panel.dart';
import '../platform/workspaces/local_sandbox_service.dart';

export '../application_runtime/dynamic_record_form_page.dart'
    show DynamicRecordFormPage;
export '../application_runtime/dynamic_record_details_page.dart'
    show DynamicRecordDetailsPage;
export '../application_runtime/dynamic_record_conflict_page.dart'
    show DynamicRecordConflictPage;

part 'parts/studio_shell.part.dart';
part 'parts/host_dialogs.part.dart';
part 'parts/extension_details.part.dart';
part 'parts/doctype_builder.part.dart';
part 'parts/reports_and_widgets.part.dart';
part 'parts/local_sandbox.part.dart';

Future<void> _queueDynamicRecordCommand({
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

const Map<String, IconData> _generatedPageIcons = {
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

IconData _generatedPageIcon(String? id) =>
    _generatedPageIcons[id] ?? _generatedPageIcons['list']!;

String _extensionMessageKey(String moduleId, String message) {
  final namespace = moduleId.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '_',
  );
  return 'extension.$namespace.module.$message';
}

String _localDiagnosticsLabel(BuildContext context) => context
    .extensionMetadataText('native.ui.local_diagnostics', 'Local diagnostics');

Future<HostSyncFailureException> _recordHostSyncFailure(
  Object error, {
  DiagnosticEventSource? source,
}) async {
  final code = switch (error) {
    HostTransportException() => error.code,
    HostPackageTransportException() => error.code,
    HostSyncIdentityMismatchException() => 'HOST_QUEUE_IDENTITY_MISMATCH',
    _ => 'HOST_SYNC_FAILED',
  };
  final safeCode = RegExp(r'^[A-Z][A-Z0-9_]{0,79}$').hasMatch(code)
      ? code
      : 'HOST_SYNC_FAILED';
  final correlationId =
      error is HostTransportException && error.correlationId != null
      ? error.correlationId!
      : newLocalCorrelationId();
  final retryable = error is HostTransportException
      ? error.retryable
      : error is HostPackageTransportException && error.retryable;
  final category = switch (safeCode) {
    'HOST_UNREACHABLE' ||
    'HOST_REQUEST_TIMEOUT' ||
    'HOST_TLS_VALIDATION_FAILED' => ManagementDiagnosticCategory.networkTls,
    'UNAUTHENTICATED' ||
    'HOST_CREDENTIAL_MISSING' => ManagementDiagnosticCategory.authentication,
    'PERMISSION_DENIED' ||
    'SCOPE_DENIED' ||
    'HOST_QUEUE_IDENTITY_MISMATCH' ||
    'HOST_PROFILE_IDENTITY_CHANGED' =>
      ManagementDiagnosticCategory.authorization,
    _ => ManagementDiagnosticCategory.synchronization,
  };
  final input = LocalDiagnosticInput(
    code: safeCode,
    component: 'client.synchronization',
    category: category,
    severity: ManagementDiagnosticSeverity.error,
    retryable: retryable,
    messageKey: 'native.diagnostics.host_sync_failed',
    safeExplanation:
        'Host synchronization failed. Pending operations remain saved on this device.',
    recommendedAction:
        'Check Host connectivity and permissions, then retry. Share the correlation reference with an administrator if the issue continues.',
    correlationId: correlationId,
  );
  LocalDiagnosticsStore? ownedStore;
  try {
    if (source != null) {
      await source.record(input);
    } else {
      ownedStore = await openDefaultLocalDiagnosticsStore();
      await ownedStore.record(input);
    }
  } catch (_) {
    // A diagnostic write failure must never replace the original safe error.
  } finally {
    try {
      await ownedStore?.close();
    } catch (_) {
      // Queue state remains available if diagnostic persistence fails.
    }
  }
  return HostSyncFailureException(
    code: safeCode,
    correlationId: correlationId,
    retryable: retryable,
  );
}
