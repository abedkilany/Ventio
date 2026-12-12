import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../applications/local_application_navigation_catalog.dart';
import '../database/local_command_queue.dart';
import '../host/host_credentials.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_sample_report_service.dart'
    show LocalSampleReportGroup;
import '../platform/applications/stage089_report_csv_export_service.dart';
import '../platform/applications/stage092_report_pdf_export.dart';
import '../application_runtime/print_format_renderer.dart'
    show LocalReportPdfAggregateTotal;
import '../application_runtime/runtime_presentation_support.dart'
    show
        RuntimeReferenceKey,
        loadRuntimeReferenceLabels,
        runtimeReferenceDisplayValue;
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import 'builder_reports_and_widgets.dart'
    show
        BuilderDocTypeCard,
        BuilderExtensionFormDialog,
        BuilderExtensionFormValues,
        BuilderLocalOnlyNotice,
        BuilderMetadataText,
        BuilderReportBuilderDialog,
        BuilderReportResultProjection,
        BuilderStateCard,
        BuilderStatusPill,
        builderDependencyVersionRange,
        suggestApplicationModuleId;
import 'builder_support.dart';
import 'condition_action_graph_editor_page.dart';
import 'data_mapping_editor_page.dart';
import 'stage090_print_layout_editor.dart';
import 'local_business_rule_run_page.dart';
import 'doctype_builder_page.dart' show DocTypeBuilderPage, DynamicDocTypePage;
import '../workflows/local_workflow_builder_page.dart';
import '../application_runtime/dynamic_record_calendar_page.dart';
import '../application_runtime/stage088_dashboard_editor.dart';
import '../application_runtime/stage088_dashboard_layout.dart';
import '../application_runtime/stage088_dashboard_page.dart';
import '../application_runtime/dynamic_record_gantt_page.dart';
import '../application_runtime/dynamic_record_kanban_page.dart';
import '../application_runtime/dynamic_record_tree_page.dart';
import '../application_runtime/stage094_analytics_runtime.dart';
import '../application_runtime/stage086_report_chart.dart';
import '../application_runtime/stage093_report_schedule_authoring.dart';

class LocalApplicationPreviewPage extends StatelessWidget {
  const LocalApplicationPreviewPage({
    required this.store,
    required this.applicationService,
    required this.queue,
    required this.moduleId,
    required this.moduleName,
    required this.moduleVersion,
    required this.requiredApi,
    required this.compatible,
    required this.dependencyPreview,
    required this.migrationWarnings,
    required this.docTypes,
    required this.scope,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final LocalCommandQueue? queue;
  final String moduleId;
  final String moduleName;
  final String moduleVersion;
  final String requiredApi;
  final bool compatible;
  final LocalDependencyPreview dependencyPreview;
  final List<String> migrationWarnings;
  final List<Map<String, dynamic>> docTypes;
  final RecordScope scope;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const VentioText('native.ui.preview_application')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(moduleName, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        const BuilderLocalOnlyNotice(
          title: 'Preview mode',
          body: 'Explore your application. Changes made here are not saved.',
          icon: Icons.visibility_outlined,
        ),
        Card(
          child: ListTile(
            leading: Icon(
              compatible &&
                      dependencyPreview.canActivate &&
                      migrationWarnings.isEmpty
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_outlined,
            ),
            title: Text(
              compatible &&
                      dependencyPreview.canActivate &&
                      migrationWarnings.isEmpty
                  ? context.ventioText('native.ui.preview_ready_title')
                  : context.ventioText('native.ui.preview_review_title'),
            ),
            subtitle: Text(
              context.ventioText(
                'native.ui.preview_ready_summary',
                params: {
                  'pageCount': '${docTypes.length}',
                  'migrationCount': '${migrationWarnings.length}',
                  'dependencyCount': '${dependencyPreview.issues.length}',
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          context.ventioText('native.ui.application_pages'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final metadata in docTypes)
          Card(
            child: ListTile(
              leading: Icon(
                builderGeneratedPageIcon(
                  (metadata['ui'] as Map?)?['pageIcon'] as String?,
                ),
              ),
              title: Text(
                metadata['label'] as String? ?? metadata['name'] as String,
              ),
              subtitle: const VentioText('native.ui.preview_records_and_form'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicDocTypePage(
                    store: store,
                    applicationService: applicationService,
                    queue: queue,
                    moduleId: moduleId,
                    metadata: metadata,
                    scope: scope,
                    previewOnly: true,
                    previewValues: _syntheticPreviewValues(metadata),
                  ),
                ),
              ),
            ),
          ),
        ExpansionTile(
          title: Text(
            context.ventioText('native.ui.preview_technical_details'),
          ),
          children: [
            SelectableText('$moduleId · $moduleVersion'),
            ListTile(
              leading: Icon(
                compatible ? Icons.check_circle_outline : Icons.error_outline,
              ),
              title: VentioText(
                'native.ui.local_platform_api',
                params: {'value1': requiredApi},
              ),
              subtitle: Text(
                compatible
                    ? 'Compatible with $currentPlatformApiVersion'
                    : 'Requires $requiredApi; detected $currentPlatformApiVersion',
              ),
            ),
            ListTile(
              leading: Icon(
                dependencyPreview.canActivate ? Icons.link : Icons.link_off,
              ),
              title: const VentioText('native.ui.dependency_preview'),
              subtitle: Text(
                dependencyPreview.canActivate
                    ? dependencyPreview.activationOrder.join(' → ')
                    : dependencyPreview.issues
                          .map((issue) => '${issue.code}: ${issue.message}')
                          .join('\n'),
              ),
            ),
            if (migrationWarnings.isEmpty)
              const ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: VentioText('native.ui.local_migration_preview'),
                subtitle: VentioText(
                  'native.ui.local_no_schema_migration_warnings',
                ),
              )
            else
              for (final warning in migrationWarnings)
                ListTile(
                  leading: const Icon(Icons.warning_amber_outlined),
                  title: const VentioText('native.ui.local_migration_warning'),
                  subtitle: Text(warning),
                ),
          ],
        ),
      ],
    ),
  );
}

Map<String, dynamic> _syntheticPreviewValues(Map<String, dynamic> metadata) {
  final result = <String, dynamic>{};
  final fields = metadata['fields'];
  if (fields is! List) return result;
  for (final raw in fields.whereType<Map>()) {
    final name = raw['name'];
    if (name is! String) continue;
    final defaultValue = raw['defaultValue'];
    if (raw.containsKey('defaultValue')) {
      result[name] = defaultValue;
      continue;
    }
    result[name] = switch (raw['type']) {
      'text' ||
      'long_text' ||
      'email' ||
      'url' => 'Sample ${raw['label'] ?? name}',
      'integer' => 3,
      'decimal' => 12.5,
      'boolean' => true,
      'enum' => (raw['enumValues'] as List?)?.firstOrNull,
      'table' => const <Object>[],
      _ => null,
    };
  }
  return result;
}

enum _RemovalDisposition { keepData, purgeData }

String _formatReportValue(Object? value) {
  if (value == null) return '—';
  if (value is MoneyAmount) {
    return '${value.currencyCode} ${_formatScaledReportDecimal(value.minorUnits, value.decimalScale)}';
  }
  if (value is AggregateDecimal) {
    return _formatScaledReportDecimal(value.coefficient, value.scale);
  }
  if (value is DateTime) return value.toIso8601String();
  return value.toString();
}

String _reportValueForField(
  BuildContext context,
  DocTypeDefinition source,
  String fieldName,
  Object? value,
) {
  final fields = source.fields.where((field) => field.name == fieldName);
  if (fields.length != 1) return '—';
  if (fields.single.type == 'reference') {
    return context.ventioText('native.ui.report_value_unavailable');
  }
  return _formatReportValue(value);
}

String _reportFieldLabel(
  BuildContext context,
  DocTypeDefinition source,
  String fieldName,
) {
  final fields = source.fields.where((field) => field.name == fieldName);
  if (fields.length != 1) return '—';
  final field = fields.single;
  return context.extensionMetadataText(field.labelKey, field.label);
}

String _formatScaledReportDecimal(BigInt coefficient, int scale) {
  if (scale < 0 || scale > 9) {
    throw const FormatException('Report decimal scale is outside its bound.');
  }
  final negative = coefficient.isNegative;
  final digits = coefficient.abs().toString().padLeft(scale + 1, '0');
  if (scale == 0) return '${negative ? '-' : ''}$digits';
  final split = digits.length - scale;
  return '${negative ? '-' : ''}${digits.substring(0, split)}.${digits.substring(split)}';
}

Widget _buildReportSummaryTable({
  required BuildContext context,
  required ReportDefinition report,
  required DocTypeDefinition source,
  required List<LocalSampleReportGroup> groups,
  required Map<RuntimeReferenceKey, String> referenceLabels,
  required String moduleId,
}) {
  final aggregateLabels = <String, String>{
    for (final item in report.aggregates)
      item.id: context.extensionMetadataText(item.labelKey, item.label),
    for (final item in report.calculatedColumns)
      item.id: context.extensionMetadataText(item.labelKey, item.label),
  };
  final showGroup = report.groupBy != null;
  final groupLabel = showGroup
      ? _reportFieldLabel(context, source, report.groupBy!)
      : context.ventioText('native.ui.report_summary');
  final totals = <String, Object?>{
    for (final aggregate in report.aggregates)
      aggregate.id: _reportAggregateTotal(
        aggregate: aggregate,
        values: [for (final group in groups) group.aggregates[aggregate.id]],
        source: source,
      ),
  };
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      columns: [
        DataColumn(label: Text(groupLabel)),
        for (final entry in aggregateLabels.entries)
          DataColumn(label: Text(entry.value)),
      ],
      rows: [
        for (final group in groups)
          DataRow(
            cells: [
              DataCell(
                Text(
                  _reportGroupValue(
                    context: context,
                    report: report,
                    source: source,
                    value: group.key,
                    referenceLabels: referenceLabels,
                    moduleId: moduleId,
                  ),
                ),
              ),
              for (final id in aggregateLabels.keys)
                DataCell(Text(_formatReportValue(group.aggregates[id]))),
            ],
          ),
        if (showGroup && groups.isNotEmpty)
          DataRow(
            cells: [
              DataCell(
                Text(context.ventioText('native.ui.report_grand_total')),
              ),
              for (final id in aggregateLabels.keys)
                DataCell(Text(_formatReportValue(totals[id]))),
            ],
          ),
      ],
    ),
  );
}

String _reportGroupValue({
  required BuildContext context,
  required ReportDefinition report,
  required DocTypeDefinition source,
  required Object? value,
  required Map<RuntimeReferenceKey, String> referenceLabels,
  required String moduleId,
}) {
  final groupFieldName = report.groupBy;
  if (groupFieldName == null) return _formatReportValue(value);
  final field = source.fields
      .where((candidate) => candidate.name == groupFieldName)
      .firstOrNull;
  if (field?.type == 'reference') {
    return runtimeReferenceDisplayValue(
      context,
      field!,
      value,
      moduleId: moduleId,
      labels: referenceLabels,
    );
  }
  return _reportValueForField(context, source, groupFieldName, value);
}

Object? _reportAggregateTotal({
  required ReportAggregateDefinition aggregate,
  required List<Object?> values,
  required DocTypeDefinition source,
}) {
  if (values.isEmpty || values.any((value) => value == null)) return null;
  if (aggregate.operation == 'count') {
    if (values.every((value) => value is int || value is BigInt)) {
      return values.fold<BigInt>(
        BigInt.zero,
        (total, value) =>
            total + (value is BigInt ? value : BigInt.from(value as int)),
      );
    }
    return null;
  }
  if (aggregate.operation != 'sum' || aggregate.field == null) return null;
  final field = source.fields.where((item) => item.name == aggregate.field);
  if (field.length != 1) return null;
  if (field.single.type == 'integer') {
    final integers = values
        .map((value) {
          if (value is int) return BigInt.from(value);
          if (value is BigInt) return value;
          if (value is String &&
              RegExp(r'^-?(?:0|[1-9][0-9]*)$').hasMatch(value)) {
            return BigInt.tryParse(value);
          }
          return null;
        })
        .toList(growable: false);
    if (integers.any((value) => value == null)) return null;
    return integers.fold<BigInt>(BigInt.zero, (total, value) => total + value!);
  }
  final scale = field.single.precision;
  if (field.single.type != 'decimal' ||
      scale == null ||
      scale < 0 ||
      scale > 9) {
    return null;
  }
  final scaled = values
      .map((value) {
        try {
          if (value is AggregateDecimal) {
            return value.scale == scale ? value.coefficient : null;
          }
          if (value is num && value.isFinite) {
            return ExactDecimal.toScaledInteger(value, scale);
          }
          if (value is String) {
            return ExactDecimal.toScaledInteger(num.parse(value), scale);
          }
        } on FormatException {
          return null;
        }
        return null;
      })
      .toList(growable: false);
  if (scaled.any((value) => value == null)) return null;
  return AggregateDecimal(
    scaled.fold<BigInt>(BigInt.zero, (total, value) => total + value!),
    scale,
  );
}

void _validateReportProjectionForDisplay(
  BuilderReportResultProjection projection,
  ReportDefinition report,
) {
  for (final value in projection.appliedFilters.values) {
    _formatReportValue(value);
  }
  for (final row in projection.rows) {
    for (final field in report.detailFields) {
      if (row.values.containsKey(field)) {
        _formatReportValue(row.values[field]);
      }
    }
    for (final column in report.calculatedColumns) {
      _formatReportValue(row.values[column.id]);
    }
  }
  for (final group in projection.groups) {
    _formatReportValue(group.key);
    for (final value in group.aggregates.values) {
      _formatReportValue(value);
    }
  }
}

bool _matchesSubmittedReportFilters(
  Map<String, Object?> appliedFilters,
  Map<String, Object?> submittedFilters,
) {
  if (appliedFilters.length != submittedFilters.length ||
      !appliedFilters.keys.toSet().containsAll(submittedFilters.keys)) {
    return false;
  }
  for (final entry in submittedFilters.entries) {
    final applied = appliedFilters[entry.key];
    if (applied.runtimeType != entry.value.runtimeType ||
        applied != entry.value) {
      return false;
    }
  }
  return true;
}

class ExtensionDetailsPage extends StatefulWidget {
  const ExtensionDetailsPage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.scope,
    this.initialDocTypeName,
    this.trustedPageContext,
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
  final LocalApplicationService? applicationService;
  final String moduleId;
  final String? initialDocTypeName;
  final LocalTrustedPageRouteContext? trustedPageContext;
  final RecordScope scope;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;

  @override
  State<ExtensionDetailsPage> createState() => _ExtensionDetailsPageState();
}

class _ExtensionDetailsPageState extends State<ExtensionDetailsPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  LocalExtension? _extension;
  List<Map<String, dynamic>> _docTypes = const [];
  List<LocalExtensionRelease> _versions = const [];
  List<LocalCustomizationEntry> _customizations = const [];
  LocalDependencyPreview? _dependencyPreview;
  LocalExtensionRollbackPreview? _rollbackPreview;
  bool _loading = true;
  bool _busy = false;
  bool _reportDialogOpen = false;
  bool _initialDocTypeOpened = false;
  String? _error;
  Route<dynamic>? _leaveGuardRoute;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveGuardRoute)) return;
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _leaveGuardRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, () async => !_busy);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reauthorizeVisibleState());
    }
  }

  Future<void> _reauthorizeVisibleState() async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      if (_reportDialogOpen) {
        await widget.store.requireLocalPermission('platform.records.read');
        // A report result may include rows that were authorized before the
        // app went to the background. Close that snapshot on resume so the
        // user must obtain a fresh, current-policy result.
        if (mounted) {
          Navigator.of(context, rootNavigator: false).pop();
          _reportDialogOpen = false;
        }
      }
      if (widget.initialDocTypeName != null) {
        await _validatedInitialDocType();
      }
    } on Object {
      _clearProtectedState();
    }
  }

  Future<Map<String, dynamic>> _validatedInitialDocType() async {
    final name = widget.initialDocTypeName;
    if (name == null) {
      throw const FormatException('No initial DocType target was supplied.');
    }
    await widget.store.requireLocalPermission('platform.extensions.read');
    await widget.store.requireLocalPermission('platform.records.read');
    final extension = await _applications.getExtension(widget.moduleId);
    if (extension == null ||
        !extension.isInstalled ||
        extension.state != ExtensionState.active) {
      throw const FormatException('The local page target is unavailable.');
    }
    final bundle = await widget.store.readInstalledBundle(widget.moduleId);
    if (!bundle.manifest.entryPoints.contains(name)) {
      throw const FormatException('The local page target is unavailable.');
    }
    final docTypes = await _applications.listDocTypes(widget.moduleId);
    for (final docType in docTypes) {
      if (docType['name'] == name) return docType;
    }
    throw const FormatException('The local page target is unavailable.');
  }

  void _clearProtectedState() {
    if (!mounted) return;
    setState(() {
      _extension = null;
      _docTypes = const [];
      _versions = const [];
      _customizations = const [];
      _dependencyPreview = null;
      _rollbackPreview = null;
      _loading = false;
      _error = 'The extension is unavailable under the current policy.';
      _reportDialogOpen = false;
    });
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _load() async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      final values = await Future.wait<Object?>([
        _applications.getExtension(widget.moduleId),
        _applications.listDocTypes(widget.moduleId),
        _applications.listExtensionVersions(widget.moduleId),
        _applications.listCustomizations(widget.moduleId),
      ]);
      final extension = values[0] as LocalExtension?;
      Map<String, dynamic>? initialDocType;
      if (widget.initialDocTypeName != null) {
        try {
          initialDocType = await _validatedInitialDocType();
        } on Object {
          _clearProtectedState();
          return;
        }
      }
      final dependencyPreview = extension == null
          ? null
          : await _applications.previewDependencyActivation(widget.moduleId);
      final recoveryPoint = extension == null
          ? null
          : await _applications.getLatestUpdateRecoveryPoint(widget.moduleId);
      final rollbackPreview = recoveryPoint == null
          ? null
          : await _applications.previewLocalExtensionRollback(
              widget.moduleId,
              recoveryId: recoveryPoint.recoveryId,
            );
      if (!mounted) return;
      setState(() {
        _extension = extension;
        _versions = values[2] as List<LocalExtensionRelease>;
        _customizations = values[3] as List<LocalCustomizationEntry>;
        _dependencyPreview = dependencyPreview;
        _rollbackPreview = rollbackPreview;
        _docTypes =
            List<Map<String, dynamic>>.of(
              values[1] as List<Map<String, dynamic>>,
            )..sort((left, right) {
              final leftUi = left['ui'];
              final rightUi = right['ui'];
              final leftOrder = leftUi is Map && leftUi['pageOrder'] is int
                  ? leftUi['pageOrder'] as int
                  : 0;
              final rightOrder = rightUi is Map && rightUi['pageOrder'] is int
                  ? rightUi['pageOrder'] as int
                  : 0;
              final byOrder = leftOrder.compareTo(rightOrder);
              if (byOrder != 0) return byOrder;
              return (left['name'] as String).compareTo(
                right['name'] as String,
              );
            });
        _loading = false;
        _error = null;
      });
      if (initialDocType != null && !_initialDocTypeOpened) {
        _initialDocTypeOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(_openPreview(initialDocType!, previewOnly: false));
        });
      }
    } catch (error) {
      if (error is ExtensionStoreException &&
          const {
            'LOCAL_AUTH_REQUIRED',
            'LOCAL_PERMISSION_DENIED',
          }.contains(error.code)) {
        _clearProtectedState();
        return;
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _editExtension() async {
    final extension = _extension;
    if (extension == null) return;
    final availableExtensions = await _applications.listExtensions();
    if (!mounted) return;
    final values = await showDialog<BuilderExtensionFormValues>(
      context: context,
      builder: (context) => BuilderExtensionFormDialog(
        extension: extension,
        availableExtensions: availableExtensions,
      ),
    );
    if (values == null) return;
    await _run(() async {
      await _applications.updateExtensionDetails(
        moduleId: extension.moduleId,
        displayName: values.displayName,
        description: values.description,
        version: values.version,
        dependencies: values.dependencies,
      );
    });
  }

  Future<void> _addDocType([Map<String, dynamic>? existing]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DocTypeBuilderPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          existing: existing,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  List<ConditionActionEditorResource> _conditionActionResources() {
    final resources = <ConditionActionEditorResource>[];
    for (final metadata in _docTypes) {
      final definition = DocTypeDefinition.fromJson(metadata);
      final fields = definition.fields
          .where(
            (field) => BusinessRuleValueType.fromFieldType(field.type) != null,
          )
          .map(BusinessRuleFieldDefinition.fromField)
          .toList(growable: false);
      if (fields.isEmpty) continue;
      final id = sha256
          .convert(utf8.encode(definition.name))
          .toString()
          .substring(0, 16);
      resources.add(
        ConditionActionEditorResource(
          definition: BusinessRuleResourceDefinition(
            recordAlias: 'record_$id',
            moduleId: definition.moduleId,
            docTypeName: definition.name,
            fields: fields,
          ),
          label: definition.label,
          createPermission: definition.permissions['create'],
          updatePermission: definition.permissions['update'],
        ),
      );
    }
    return List.unmodifiable(resources);
  }

  Future<void> _openConditionActionEditor(Map<String, dynamic> metadata) async {
    try {
      final resources = _conditionActionResources();
      if (resources.isEmpty ||
          !resources.any((item) => item.docTypeName == metadata['name'])) {
        _message(context.ventioText('native.ui.s072_requires_scalar_fields'));
        return;
      }
      final session = widget.store.authenticatedLocalSession;
      if (session == null ||
          session.workspaceId.isEmpty ||
          session.userId.isEmpty) {
        throw const ContractError(
          'LOCAL_GRAPH_DRAFT_AUTH_REQUIRED',
          'Sign in to a local workspace before authoring a condition/action draft.',
        );
      }
      await ConditionActionGraphEditorPage.open(
        context: context,
        moduleId: widget.moduleId,
        docTypeName: metadata['name']! as String,
        resources: resources,
        workspaceId: session.workspaceId,
        userId: session.userId,
        applicationService: _applications,
        scope: widget.scope,
      );
    } on Object catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  String _mappingRecordAlias(String prefix, String moduleId, String docType) =>
      '${prefix}_${sha256.convert(utf8.encode('$moduleId/$docType')).toString().substring(0, 12)}';

  DataMappingEditorResource _mappingEditorResource({
    required DocTypeDefinition definition,
    required String recordAlias,
    required Set<String> readableFields,
    required Set<String> writableFields,
  }) {
    final fields = <DataMappingFieldDefinition>[];
    final labels = <String, String>{};
    for (final field in definition.fields) {
      if (BusinessRuleValueType.fromFieldType(field.type) == null) continue;
      final referenceModuleId = field.type == 'reference'
          ? field.referenceModuleId ?? definition.moduleId
          : null;
      final referenceDocType = field.type == 'reference'
          ? field.referenceTo
          : null;
      if (field.type == 'reference' &&
          (referenceModuleId == null || referenceDocType == null)) {
        continue;
      }
      fields.add(
        DataMappingFieldDefinition(
          name: field.name,
          type: field.type,
          readable:
              field.readPermission == null &&
              readableFields.contains(field.name),
          writable:
              field.writePermission == null &&
              !field.readOnly &&
              field.calculation == null &&
              writableFields.contains(field.name),
          relatedModuleId: referenceModuleId,
          relatedDocTypeName: referenceDocType,
          enumValues: field.enumValues,
        ),
      );
      labels[field.name] = field.label;
    }
    if (fields.isEmpty) {
      throw const ContractError(
        'DATA_MAPPING_UNAVAILABLE',
        'The current DocType has no supported scalar or reference fields.',
      );
    }
    return DataMappingEditorResource(
      definition: DataMappingResourceDefinition(
        recordAlias: recordAlias,
        moduleId: definition.moduleId,
        docTypeName: definition.name,
        fields: fields,
      ),
      label: definition.label,
      fieldLabels: labels,
    );
  }

  Future<DataMappingEditorCatalog> _loadDataMappingCatalog(
    String targetDocTypeName, {
    required String workspaceId,
    required String userId,
  }) async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != userId) {
      throw const ContractError(
        'DATA_MAPPING_DRAFT_AUTH_REQUIRED',
        'The authenticated local user changed while authoring the mapping.',
      );
    }
    await widget.store.requireLocalPermission('platform.extensions.read');
    await widget.store.requireLocalPermission('platform.extensions.manage');
    await widget.store.requireLocalPermission('platform.records.read');
    await widget.store.requireLocalPermission('platform.records.update');

    Future<ExtensionBundle> requireActiveBundle(String moduleId) async {
      final extension = await _applications.getExtension(moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw const ContractError(
          'DATA_MAPPING_UNAVAILABLE',
          'A source or target application is not currently active.',
        );
      }
      final bundle = await widget.store.readInstalledBundle(moduleId);
      if (bundle.moduleId != moduleId || bundle.version != extension.version) {
        throw const ContractError(
          'DATA_MAPPING_UNAVAILABLE',
          'A source or target installed package is unavailable.',
        );
      }
      return bundle;
    }

    final targetBundle = await requireActiveBundle(widget.moduleId);
    final targetMetadata = await _applications.getDocType(
      widget.moduleId,
      targetDocTypeName,
    );
    if (targetMetadata == null ||
        !targetBundle.docTypeJson.any(
          (item) => item['name'] == targetDocTypeName,
        )) {
      throw const ContractError(
        'DATA_MAPPING_UNAVAILABLE',
        'The target DocType is not in the active installed package.',
      );
    }
    final targetDefinition = DocTypeDefinition.fromJson(targetMetadata);
    if (!targetDefinition.operations.contains('read') ||
        !targetDefinition.operations.contains('update')) {
      throw const ContractError(
        'DATA_MAPPING_UNAVAILABLE',
        'The target DocType does not allow current read and update operations.',
      );
    }
    final targetReadable = await widget.store.readableLocalFieldNames(
      moduleId: widget.moduleId,
      docTypeName: targetDocTypeName,
    );
    final targetWritable = await widget.store.writableLocalGridFieldNames(
      moduleId: widget.moduleId,
      docTypeName: targetDocTypeName,
    );
    final targetAlias = _mappingRecordAlias(
      'target',
      widget.moduleId,
      targetDocTypeName,
    );
    final targetResource = _mappingEditorResource(
      definition: targetDefinition,
      recordAlias: targetAlias,
      readableFields: targetReadable,
      writableFields: targetWritable,
    );

    final references = <DataMappingEditorReferenceChoice>[];
    for (final field in targetDefinition.fields.where(
      (item) => item.type == 'reference',
    )) {
      final relatedDocType = field.referenceTo;
      final relatedModule = field.referenceModuleId ?? widget.moduleId;
      if (relatedDocType == null ||
          !targetReadable.contains(field.name) ||
          field.readOnly ||
          field.calculation != null ||
          field.writePermission != null ||
          !targetWritable.contains(field.name)) {
        continue;
      }
      try {
        final sourceBundle = await requireActiveBundle(relatedModule);
        final sourceMetadata = await _applications.getDocType(
          relatedModule,
          relatedDocType,
        );
        if (sourceMetadata == null ||
            !sourceBundle.docTypeJson.any(
              (item) => item['name'] == relatedDocType,
            )) {
          continue;
        }
        final sourceDefinition = DocTypeDefinition.fromJson(sourceMetadata);
        if (!sourceDefinition.operations.contains('read')) continue;
        final sourceReadable = await widget.store.readableLocalFieldNames(
          moduleId: relatedModule,
          docTypeName: relatedDocType,
        );
        final sourceAlias = _mappingRecordAlias(
          'source',
          relatedModule,
          relatedDocType,
        );
        final sourceResource = _mappingEditorResource(
          definition: sourceDefinition,
          recordAlias: sourceAlias,
          readableFields: sourceReadable,
          writableFields: const {},
        );
        if (!sourceResource.definition.fields.any(
          (candidate) => candidate.type != 'reference' && candidate.readable,
        )) {
          continue;
        }
        references.add(
          DataMappingEditorReferenceChoice(
            reference: BusinessRuleFieldReference(
              recordAlias: targetAlias,
              moduleId: widget.moduleId,
              docTypeName: targetDocTypeName,
              fieldName: field.name,
            ),
            label:
                '${targetDefinition.label} · ${field.label} → ${sourceDefinition.label}',
            source: sourceResource,
          ),
        );
      } on ExtensionStoreException {
        // A source permission or package failure hides the choice entirely.
        continue;
      } on ContractError {
        continue;
      }
    }
    if (references.length > maxDataMappingResources) {
      throw const ContractError(
        'DATA_MAPPING_UNAVAILABLE',
        'The current reference catalog exceeds the local bound.',
      );
    }
    return DataMappingEditorCatalog(
      target: targetResource,
      references: references,
    );
  }

  Future<void> _openDataMappingEditor(Map<String, dynamic> metadata) async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.manage');
      if (!mounted) return;
      final targetDocTypeName = metadata['name'];
      if (targetDocTypeName is! String) {
        throw const ContractError(
          'DATA_MAPPING_UNAVAILABLE',
          'The target DocType is unavailable.',
        );
      }
      final session = widget.store.authenticatedLocalSession;
      if (session == null ||
          session.workspaceId.isEmpty ||
          session.userId.isEmpty) {
        throw const ContractError(
          'DATA_MAPPING_DRAFT_AUTH_REQUIRED',
          'Sign in to a local workspace before authoring a mapping draft.',
        );
      }
      await DataMappingEditorPage.open(
        context: context,
        moduleId: widget.moduleId,
        docTypeName: targetDocTypeName,
        loadCatalog: () => _loadDataMappingCatalog(
          targetDocTypeName,
          workspaceId: session.workspaceId,
          userId: session.userId,
        ),
        scope: widget.scope,
        loadActiveMappings: (scope) =>
            _applications.listActiveLocalDataMappings(
              moduleId: widget.moduleId,
              docTypeName: targetDocTypeName,
              scope: scope,
            ),
        activateMapping: (mapping, scope) => _applications
            .activateLocalDataMapping(mapping: mapping, scope: scope),
        deactivateMapping: (mappingId, scope) =>
            _applications.deactivateLocalDataMapping(
              moduleId: widget.moduleId,
              docTypeName: targetDocTypeName,
              mappingId: mappingId,
              scope: scope,
            ),
        workspaceId: session.workspaceId,
        userId: session.userId,
      );
      if (mounted) await _reauthorizeVisibleState();
    } on Object catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _openBusinessRuleRunner() async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      final extension = await _applications.getExtension(widget.moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw const FormatException('The active application is unavailable.');
      }
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (bundle.moduleId != widget.moduleId ||
          bundle.version != extension.version) {
        throw const FormatException('The active application is unavailable.');
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => LocalBusinessRuleRunPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            scope: widget.scope,
          ),
        ),
      );
      if (mounted) await _reauthorizeVisibleState();
    } on Object {
      if (mounted) {
        _message(context.ventioText('native.ui.s071_rules_unavailable'));
      }
    }
  }

  Future<void> _addReport() async {
    if (_docTypes.isEmpty) return;
    final metadata = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => BuilderReportBuilderDialog(
        moduleId: widget.moduleId,
        docTypes: _docTypes,
        usedIds: (_extension?.reportDefinitions ?? const [])
            .map((report) => report['id'])
            .whereType<String>()
            .toSet(),
      ),
    );
    if (metadata == null) return;
    await _run(() async {
      await _applications.saveReportDefinition(
        moduleId: widget.moduleId,
        metadata: metadata,
      );
    });
  }

  Future<void> _openWorkflowBuilder() async {
    if (_busy) return;
    final workflowNameController = TextEditingController();
    var workflowIdCustomized = false;
    final moduleSlug = widget.moduleId
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+$'), '');
    final boundedModuleSlug = moduleSlug
        .substring(0, moduleSlug.length > 50 ? 50 : moduleSlug.length)
        .replaceAll(RegExp(r'_+$'), '');
    final fallbackWorkflowId =
        'workflow_${boundedModuleSlug.isEmpty ? 'extension' : boundedModuleSlug}';
    final idController = TextEditingController(text: fallbackWorkflowId);
    final versionController = TextEditingController(text: '1');
    final identityFormKey = GlobalKey<FormState>();
    try {
      await widget.store.requireLocalPermission('platform.extensions.manage');
      if (!mounted) return;
      final identity = await showDialog<(String, int)>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText('native.ui.create_workflow_version'),
          content: Form(
            key: identityFormKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: workflowNameController,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      'native.ui.workflow_name_for_id_suggestion',
                    ),
                    helperText: context.ventioText(
                      'native.ui.workflow_name_for_id_suggestion_help',
                    ),
                  ),
                  onChanged: (value) {
                    if (workflowIdCustomized) return;
                    idController.text = _suggestWorkflowId(
                      value,
                      fallback: fallbackWorkflowId,
                    );
                  },
                ),
                TextFormField(
                  controller: idController,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.workflow_id'),
                  ),
                  onChanged: (_) => workflowIdCustomized = true,
                  validator: (value) =>
                      RegExp(
                        r'^[a-z][a-z0-9_-]{0,63}$',
                      ).hasMatch(value?.trim() ?? '')
                      ? null
                      : context.ventioText('native.ui.invalid_workflow_id'),
                ),
                TextFormField(
                  controller: versionController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.workflow_version'),
                  ),
                  validator: (value) {
                    final version = int.tryParse(value?.trim() ?? '');
                    return version != null &&
                            version > 0 &&
                            version <= 2147483647
                        ? null
                        : context.ventioText(
                            'native.ui.enter_valid_workflow_version',
                          );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!identityFormKey.currentState!.validate()) return;
                final id = idController.text.trim();
                final version = int.tryParse(versionController.text.trim());
                if (version == null || version > 2147483647) {
                  return;
                }
                Navigator.pop(context, (id, version));
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (identity == null || !mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => LocalWorkflowBuilderPage(
            workflowId: identity.$1,
            version: identity.$2,
            onPublish: (definition) =>
                widget.store.publishLocalWorkflow(definition: definition),
          ),
        ),
      );
    } on Object catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      workflowNameController.dispose();
      idController.dispose();
      versionController.dispose();
    }
  }

  String _suggestWorkflowId(String displayName, {required String fallback}) {
    final words = RegExp(r'[a-z0-9]+')
        .allMatches(displayName.toLowerCase())
        .map((match) => match.group(0)!)
        .toList(growable: false);
    if (words.isEmpty) return fallback;
    final candidate = 'workflow_${words.join('_')}';
    if (candidate.length <= 64) return candidate;
    final truncated = candidate
        .substring(0, 64)
        .replaceFirst(RegExp(r'[_-]+$'), '');
    return RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(truncated)
        ? truncated
        : fallback;
  }

  Future<void> _runLocalReport(Map<String, dynamic> metadata) async {
    if (_busy) return;
    final entrySession = widget.store.authenticatedLocalSession;
    if (entrySession == null) {
      _message('Sign in to run this report.');
      return;
    }
    final entryModuleId = widget.moduleId;
    final entryScopeIdentity = _reportScopeIdentity(widget.scope);
    setState(() => _busy = true);
    var failureStage = 'definition';
    var reportIsDetail = false;
    try {
      final docTypes = _docTypes
          .map((item) => DocTypeDefinition.fromJson(item))
          .toList(growable: false);
      final report = ReportDefinition.fromJson(
        Map<String, dynamic>.from(metadata),
        moduleId: widget.moduleId,
        docTypes: docTypes,
      );
      reportIsDetail = report.reportType == 'detail';
      final source = docTypes.singleWhere(
        (item) => item.name == report.docType,
      );
      failureStage = 'filter access';
      // A report cannot use field-policy lookups as a substitute for the
      // records.read grant. Check the operation permission before resolving
      // any filter or projection field metadata.
      await widget.store.requireLocalPermission('platform.records.read');
      await _applications.requireReadableReportFields(
        moduleId: widget.moduleId,
        docTypeName: report.docType,
        requiredFields: report.filterFields,
      );
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      failureStage = 'filter selection';
      final filters = await _collectDeclaredReportFilters(report, source);
      if (filters == null) return;
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      // The filter dialog yields control to the user. Resolve current field
      // permissions again immediately before running the report.
      failureStage = 'field access';
      final readableFields = await _applications.requireReadableReportFields(
        moduleId: widget.moduleId,
        docTypeName: report.docType,
        requiredFields: requiredReportCsvSourceFields(report),
      );
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      failureStage = report.reportType == 'detail'
          ? 'detail query execution'
          : 'summary query execution';
      final result = await _applications.runLocalReport(
        moduleId: widget.moduleId,
        reportId: report.id,
        scope: widget.scope,
        filters: filters,
      );
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      failureStage = 'result context';
      if (!_matchesSubmittedReportFilters(result.appliedFilters, filters)) {
        throw const FormatException('The report filters do not match.');
      }
      final installedBundle = await widget.store.readInstalledBundle(
        widget.moduleId,
      );
      if (!_reportContextIsCurrent(
            entrySession,
            entryModuleId,
            entryScopeIdentity,
          ) ||
          installedBundle.version != result.packageVersion) {
        throw const FormatException('The installed report package changed.');
      }
      final installedReports = installedBundle.reports
          .where((item) => item.id == report.id)
          .toList(growable: false);
      if (installedReports.length != 1 ||
          canonicalJson(installedReports.single.toJson()) !=
              canonicalJson(report.toJson())) {
        throw const LocalReportCsvExportContextChanged();
      }
      final initialExportContext = LocalReportCsvExportContext(
        sessionIdentity: entrySession,
        moduleId: entryModuleId,
        scopeIdentity: entryScopeIdentity,
        packageVersion: installedBundle.version,
        reportId: report.id,
        reportMetadataIdentity: canonicalJson(report.toJson()),
        resolvedFilters: result.appliedFilters,
      );
      failureStage = 'result projection';
      final projection = BuilderReportResultProjection.project(
        moduleId: widget.moduleId,
        report: report,
        result: result,
        sourceScalarFields: {
          for (final field in source.fields)
            if (field.type != 'table') field.name,
        },
        permittedFields: readableFields,
      );
      _validateReportProjectionForDisplay(projection, report);
      final referenceFields = source.fields
          .where(
            (field) =>
                field.type == 'reference' &&
                report.detailFields.contains(field.name) &&
                readableFields.contains(field.name) &&
                field.referenceTo != null,
          )
          .toList(growable: false);
      final referenceFieldByName = {
        for (final field in referenceFields) field.name: field,
      };
      final additionalReferences = <RuntimeReferenceKey>{};
      for (final row in projection.rows) {
        for (final field in referenceFields) {
          final recordId = row.values[field.name];
          if (recordId is String && recordId.isNotEmpty) {
            additionalReferences.add((
              field.referenceModuleId ?? widget.moduleId,
              field.referenceTo!,
              recordId,
            ));
            if (additionalReferences.length >= 200) break;
          }
        }
        if (additionalReferences.length >= 200) break;
      }
      final groupFieldName = report.groupBy;
      if (groupFieldName != null && readableFields.contains(groupFieldName)) {
        final groupField = source.fields
            .where((field) => field.name == groupFieldName)
            .firstOrNull;
        if (groupField != null &&
            groupField.type == 'reference' &&
            groupField.referenceTo != null) {
          for (final group in projection.groups) {
            if (additionalReferences.length >= 200) break;
            final recordId = group.key;
            if (recordId is String && recordId.isNotEmpty) {
              additionalReferences.add((
                groupField.referenceModuleId ?? widget.moduleId,
                groupField.referenceTo!,
                recordId,
              ));
            }
          }
        }
      }
      failureStage = 'reference display resolution';
      final reportReferenceLabels = await loadRuntimeReferenceLabels(
        applications: _applications,
        moduleId: widget.moduleId,
        scope: widget.scope,
        fields: source.fields,
        records: const [],
        additionalReferences: additionalReferences,
        isCurrent: () => _reportContextIsCurrent(
          entrySession,
          entryModuleId,
          entryScopeIdentity,
        ),
      );
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      await _applications.requireReadableReportFields(
        moduleId: entryModuleId,
        docTypeName: report.docType,
        requiredFields: requiredReportCsvSourceFields(report),
      );
      if (!_reportContextIsCurrent(
        entrySession,
        entryModuleId,
        entryScopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      final chartReferenceLabels = report.charts.isEmpty
          ? null
          : await Stage086ReferenceLabels.load(
              applications: _applications,
              bundle: installedBundle,
              result: result,
              scope: widget.scope,
              isCurrent: () => _reportContextIsCurrent(
                entrySession,
                entryModuleId,
                entryScopeIdentity,
              ),
            );
      failureStage = 'final report context check';
      final currentBundle = await widget.store.readInstalledBundle(
        entryModuleId,
      );
      final currentReports = currentBundle.reports
          .where((item) => item.id == report.id)
          .toList(growable: false);
      if (!_reportContextIsCurrent(
            entrySession,
            entryModuleId,
            entryScopeIdentity,
          ) ||
          currentBundle.version != result.packageVersion ||
          currentReports.length != 1 ||
          canonicalJson(currentReports.single.toJson()) !=
              canonicalJson(report.toJson())) {
        throw const LocalReportCsvExportContextChanged();
      }
      if (!mounted) return;
      failureStage = 'presentation';
      _reportDialogOpen = true;
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (context) {
          final screen = MediaQuery.sizeOf(context);
          String detailCellText(String fieldName, Object? value) {
            final referenceField = referenceFieldByName[fieldName];
            if (referenceField != null) {
              return runtimeReferenceDisplayValue(
                context,
                referenceField,
                value,
                moduleId: widget.moduleId,
                labels: reportReferenceLabels,
              );
            }
            return _reportValueForField(context, source, fieldName, value);
          }

          final narrow = screen.width < 720;
          final inset = narrow ? 8.0 : 24.0;
          final availableWidth = (screen.width - inset * 2)
              .clamp(0.0, double.infinity)
              .toDouble();
          final availableHeight = (screen.height - inset * 2)
              .clamp(0.0, double.infinity)
              .toDouble();
          final dialogWidth = (screen.width * (narrow ? 0.96 : 0.86))
              .clamp(0.0, 1200.0)
              .clamp(0.0, availableWidth)
              .toDouble();
          final dialogHeight = (screen.height * (narrow ? 0.94 : 0.82))
              .clamp(0.0, 900.0)
              .clamp(0.0, availableHeight)
              .toDouble();
          return Dialog(
            insetPadding: EdgeInsets.all(inset),
            child: SizedBox(
              width: dialogWidth,
              height: dialogHeight,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      24,
                      16,
                      12,
                      8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.extensionMetadataText(
                              metadata['labelKey'] as String,
                              metadata['label'] as String,
                            ),
                            style: Theme.of(context).textTheme.titleLarge,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: context.ventioText('native.ui.close'),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.ventioText(
                              'native.ui.local_record_group_count',
                              params: {'count': result.rowCount},
                            ),
                          ),
                          if (projection.analyticsResult
                              case final analyticsResult?)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child:
                                  analyticsResult.definition.kind ==
                                          Stage094AnalyticsKind.ratio &&
                                      analyticsResult.definition.rowField ==
                                          null
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (final ratio
                                            in analyticsResult.ratios)
                                          Text(
                                            '${context.extensionMetadataText(report.labelKey, report.label)}: ${_formatReportValue(ratio.value)}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleMedium,
                                          ),
                                      ],
                                    )
                                  : Stage094AnalyticsResultView(
                                      result: analyticsResult,
                                      referenceDimensionFields: {
                                        for (final field in source.fields)
                                          if (field.type == 'reference')
                                            field.name,
                                      },
                                    ),
                            ),
                          const SizedBox(height: 12),
                          if (projection.appliedFilters.isNotEmpty)
                            Wrap(
                              spacing: 16,
                              runSpacing: 8,
                              children: [
                                for (final filter
                                    in projection.appliedFilters.entries)
                                  Text(
                                    '${_reportFieldLabel(context, source, filter.key)}: ${_reportValueForField(context, source, filter.key, filter.value)}',
                                  ),
                              ],
                            ),
                          if (projection.rows.isNotEmpty)
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                columns: [
                                  for (final field in report.detailFields)
                                    DataColumn(
                                      label: Text(
                                        _reportFieldLabel(
                                          context,
                                          source,
                                          field,
                                        ),
                                      ),
                                    ),
                                  for (final calculated
                                      in report.calculatedColumns)
                                    DataColumn(
                                      label: Text(
                                        context.extensionMetadataText(
                                          calculated.labelKey,
                                          calculated.label,
                                        ),
                                      ),
                                    ),
                                ],
                                rows: [
                                  for (final row in projection.rows)
                                    DataRow(
                                      cells: [
                                        for (final field in report.detailFields)
                                          DataCell(
                                            Text(
                                              detailCellText(
                                                field,
                                                row.values[field],
                                              ),
                                            ),
                                          ),
                                        for (final calculated
                                            in report.calculatedColumns)
                                          DataCell(
                                            Text(
                                              _formatReportValue(
                                                row.values[calculated.id],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          for (final chartMetadata in report.charts)
                            if (Stage086ReportChartDefinition.fromInstalledMetadata(
                                  bundle: installedBundle,
                                  reportId: report.id,
                                  chartId: chartMetadata.id,
                                )
                                case final chart?)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Stage086ReportChart(
                                  bundle: installedBundle,
                                  definition: chart,
                                  result: result,
                                  referenceLabels: chartReferenceLabels,
                                ),
                              ),
                          if (projection.analyticsResult == null &&
                              projection.groups.isNotEmpty)
                            _buildReportSummaryTable(
                              context: context,
                              report: report,
                              source: source,
                              groups: projection.groups,
                              referenceLabels: reportReferenceLabels,
                              moduleId: widget.moduleId,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          key: const ValueKey('report.export.csv'),
                          onPressed: () async {
                            Navigator.pop(context);
                            await _exportLocalReportCsv(
                              report: report,
                              source: source,
                              filters: filters,
                              initialContext: initialExportContext,
                              resolvedFilters: result.appliedFilters,
                            );
                          },
                          icon: const Icon(Icons.download_outlined),
                          label: const VentioText(
                            'native.ui.report_export_csv',
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('report.export.pdf'),
                          onPressed: () async {
                            Navigator.pop(context);
                            await _exportLocalReportPdf(
                              report: report,
                              source: source,
                              filters: filters,
                              initialContext: initialExportContext,
                              resolvedFilters: result.appliedFilters,
                            );
                          },
                          icon: const Icon(Icons.picture_as_pdf),
                          label: const VentioText(
                            'native.ui.report_export_pdf',
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('report.schedule'),
                          onPressed: () async {
                            Navigator.pop(context);
                            await _scheduleLocalReport(
                              report: report,
                              packageVersion: installedBundle.version,
                              filters: filters,
                            );
                          },
                          icon: const Icon(Icons.schedule),
                          label: const VentioText(
                            'native.ui.report_schedule_action',
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const VentioText('native.ui.close'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
      _reportDialogOpen = false;
    } catch (_) {
      _reportDialogOpen = false;
      try {
        await widget.store.requireLocalPermission('platform.extensions.read');
      } on Object {
        _clearProtectedState();
        return;
      }
      if (mounted) {
        // Only a fixed execution-stage label is surfaced; never expose raw
        // exception text, row identifiers, or inaccessible field names.
        final message =
            reportIsDetail &&
                const {
                  'field access',
                  'detail query execution',
                  'result projection',
                }.contains(failureStage)
            ? context.ventioText('native.ui.report_detail_fields_unavailable')
            : 'The local report could not be completed. Stage: $failureStage.';
        _message(message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scheduleLocalReport({
    required ReportDefinition report,
    required String packageVersion,
    required Map<String, Object?> filters,
  }) async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      _message('Sign in to the local workspace to schedule this report.');
      return;
    }
    final moduleId = widget.moduleId;
    final scopeIdentity = _reportScopeIdentity(widget.scope);
    if (!_reportContextIsCurrent(session, moduleId, scopeIdentity)) {
      _message('The report context changed. Run the report again.');
      return;
    }
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 620,
          height: 720,
          child: Stage093ReportScheduleAuthoring(
            store: widget.store,
            moduleId: moduleId,
            report: report,
            packageVersion: packageVersion,
            scope: widget.scope,
            currentFilters: filters,
            onCreated: (_) => _message('Report schedule saved.'),
          ),
        ),
      ),
    );
  }

  Future<File?> _chooseWindowsReportDestination(
    String suggested,
    String extension,
  ) async {
    final path =
        await const MethodChannel(
          'ventio/stage089_no_replace_publisher',
        ).invokeMethod<String>('chooseReportDestination', {
          'suggestedName': '$suggested.$extension',
          'extension': extension,
        });
    if (path == null) return null;
    if (!path.toLowerCase().endsWith('.$extension')) {
      throw const FormatException('Invalid report file extension.');
    }
    return File(path);
  }

  Future<void> _exportLocalReportCsv({
    required ReportDefinition report,
    required DocTypeDefinition source,
    required Map<String, Object?> filters,
    required LocalReportCsvExportContext initialContext,
    required Map<String, Object?> resolvedFilters,
  }) async {
    try {
      final suggestedName =
          '${report.id}-${DateTime.now().microsecondsSinceEpoch}';
      File? windowsDestination;
      String? selectedName;
      if (Platform.isWindows) {
        windowsDestination = await _chooseWindowsReportDestination(
          suggestedName,
          'csv',
        );
        if (windowsDestination == null) return;
        selectedName = suggestedName;
      } else {
        final destinationName = TextEditingController(text: suggestedName);
        selectedName = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Export report as CSV'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Choose a file name in Ventio Reports. This point-in-time report will be reauthorized before publication.',
                ),
                TextField(
                  controller: destinationName,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'File name (without extension)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                key: const ValueKey('report.export.csv.cancel'),
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, destinationName.text.trim()),
                child: const Text('Export'),
              ),
            ],
          ),
        );
        destinationName.dispose();
      }
      if (!mounted || selectedName == null) return;
      if (!RegExp(
        r'^[A-Za-z0-9][A-Za-z0-9_-]{0,119}$',
      ).hasMatch(selectedName)) {
        throw const LocalReportCsvExportContextChanged();
      }
      if (!_reportContextIsCurrent(
        initialContext.sessionIdentity,
        initialContext.moduleId,
        initialContext.scopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      final columns = report.reportType == 'detail'
          ? [
              ...report.detailFields.map(
                (name) => LocalReportCsvColumn.detailField(
                  fieldName: name,
                  label: source.fields
                      .singleWhere((field) => field.name == name)
                      .label,
                ),
              ),
              for (final calculated in report.calculatedColumns)
                LocalReportCsvColumn.detailField(
                  fieldName: calculated.id,
                  label: calculated.label,
                ),
            ]
          : [
              if (report.groupBy case final groupBy?)
                LocalReportCsvColumn.groupKey(
                  label: source.fields
                      .singleWhere((field) => field.name == groupBy)
                      .label,
                ),
              for (final aggregate in report.aggregates)
                LocalReportCsvColumn.aggregate(
                  aggregateId: aggregate.id,
                  label: aggregate.label,
                ),
              for (final calculated in report.calculatedColumns)
                LocalReportCsvColumn.aggregate(
                  aggregateId: calculated.id,
                  label: calculated.label,
                ),
            ];
      final documents = await getApplicationDocumentsDirectory();
      if (!_reportContextIsCurrent(
        initialContext.sessionIdentity,
        initialContext.moduleId,
        initialContext.scopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      final File destination;
      if (windowsDestination != null) {
        destination = windowsDestination;
      } else {
        final outputDirectory = Directory(
          '${documents.path}${Platform.pathSeparator}Ventio Reports',
        );
        await outputDirectory.create(recursive: true);
        destination = File(
          '${outputDirectory.path}${Platform.pathSeparator}'
          '$selectedName.csv',
        );
      }
      final outcome = await const LocalReportCsvExportWorkflow().export(
        initialContext: initialContext,
        readCurrentContext: () async {
          final currentSession = widget.store.authenticatedLocalSession;
          if (currentSession == null) {
            throw const LocalReportCsvExportContextChanged();
          }
          final bundle = await widget.store.readInstalledBundle(
            widget.moduleId,
          );
          final currentReports = bundle.reports
              .where((item) => item.id == report.id)
              .toList(growable: false);
          if (currentReports.length != 1 ||
              canonicalJson(currentReports.single.toJson()) !=
                  initialContext.reportMetadataIdentity) {
            throw const LocalReportCsvExportContextChanged();
          }
          final currentReadable = await _applications.listReadableLocalFields(
            moduleId: widget.moduleId,
            docTypeName: report.docType,
          );
          final currentRequired = requiredReportCsvSourceFields(
            currentReports.single,
          );
          if (currentRequired.any(
            (field) => !currentReadable.contains(field),
          )) {
            throw const LocalReportCsvExportContextChanged();
          }
          if (!_reportContextIsCurrent(
                initialContext.sessionIdentity,
                initialContext.moduleId,
                initialContext.scopeIdentity,
              ) ||
              !identical(currentSession, initialContext.sessionIdentity)) {
            throw const LocalReportCsvExportContextChanged();
          }
          return LocalReportCsvExportContext(
            sessionIdentity: currentSession,
            moduleId: widget.moduleId,
            scopeIdentity: _reportScopeIdentity(widget.scope),
            packageVersion: bundle.version,
            reportId: report.id,
            reportMetadataIdentity: canonicalJson(
              currentReports.single.toJson(),
            ),
            resolvedFilters: resolvedFilters,
          );
        },
        pickDestination: () async => destination,
        loadAuthorizedResult: () async {
          final readableFields = await _applications.listReadableLocalFields(
            moduleId: widget.moduleId,
            docTypeName: report.docType,
          );
          final requiredFields = requiredReportCsvSourceFields(report);
          if (requiredFields.any((field) => !readableFields.contains(field))) {
            throw const FormatException('A report field is unavailable.');
          }
          final installedBundle = await widget.store.readInstalledBundle(
            widget.moduleId,
          );
          final currentReport = installedBundle.reports.where(
            (item) => item.id == report.id,
          );
          if (installedBundle.version.isEmpty ||
              currentReport.length != 1 ||
              canonicalJson(currentReport.single.toJson()) !=
                  canonicalJson(report.toJson())) {
            throw const FormatException(
              'The installed report package changed.',
            );
          }
          final currentSource = installedBundle.docTypes.singleWhere(
            (item) => item.name == report.docType,
          );
          final currentRequiredFields = requiredReportCsvSourceFields(
            currentReport.single,
          );
          if (currentSource.name != source.name ||
              currentRequiredFields.any(
                (field) => !readableFields.contains(field),
              )) {
            throw const FormatException('A report field is unavailable.');
          }
          final result = await _applications.runLocalReport(
            moduleId: widget.moduleId,
            reportId: report.id,
            scope: widget.scope,
            filters: filters,
          );
          if (installedBundle.version != result.packageVersion ||
              !initialContext.matchesResult(result)) {
            throw const FormatException('The report context has changed.');
          }
          return result;
        },
        columns: columns,
      );
      if (mounted && outcome.isSuccess) {
        _message('CSV exported to ${outcome.file!.path}');
      }
    } on Object {
      if (mounted) {
        _message('The report could not be exported under the current policy.');
      }
    }
  }

  Future<void> _exportLocalReportPdf({
    required ReportDefinition report,
    required DocTypeDefinition source,
    required Map<String, Object?> filters,
    required LocalReportCsvExportContext initialContext,
    required Map<String, Object?> resolvedFilters,
  }) async {
    final grandTotalLabel = context.ventioText('native.ui.report_grand_total');
    final unavailableValue = context.ventioText(
      'native.ui.report_value_unavailable',
    );
    try {
      String? selectedChartId;
      ExtensionBundle? chartBundle;
      if (report.charts.isNotEmpty) {
        chartBundle = await widget.store.readInstalledBundle(widget.moduleId);
        if (!mounted ||
            chartBundle.version != initialContext.packageVersion ||
            !_reportContextIsCurrent(
              initialContext.sessionIdentity,
              initialContext.moduleId,
              initialContext.scopeIdentity,
            )) {
          return;
        }
        final chartOptions = [
          for (final item in report.charts)
            ?Stage086ReportChartDefinition.fromInstalledMetadata(
              bundle: chartBundle,
              reportId: report.id,
              chartId: item.id,
            ),
        ];
        final selection = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const VentioText('native.ui.report_pdf_content_choice'),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, 'data'),
                child: const VentioText('native.ui.report_pdf_data_only'),
              ),
              for (final chart in chartOptions)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, 'chart:${chart.id}'),
                  child: Text(
                    '${context.ventioText(switch (chart.type) {
                      Stage086ChartType.bar => 'native.ui.report_chart_bar',
                      Stage086ChartType.line => 'native.ui.report_chart_line',
                      Stage086ChartType.pie => 'native.ui.report_chart_pie',
                    })} · ${chart.title}',
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const VentioText('native.ui.cancel'),
              ),
            ],
          ),
        );
        if (!mounted || selection == null) return;
        if (selection.startsWith('chart:')) {
          selectedChartId = selection.substring(6);
        }
      }
      final suggested = '${report.id}-${DateTime.now().microsecondsSinceEpoch}';
      File? windowsDestination;
      String? selectedName;
      if (Platform.isWindows) {
        windowsDestination = await _chooseWindowsReportDestination(
          suggested,
          'pdf',
        );
        if (windowsDestination == null) return;
        selectedName = suggested;
      } else {
        final nameController = TextEditingController(text: suggested);
        selectedName = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Export report as PDF'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'The authorized report is rechecked before local publication.',
                ),
                TextField(
                  controller: nameController,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'File name (without extension)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                key: const ValueKey('report.export.pdf.cancel'),
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, nameController.text.trim()),
                child: const Text('Export'),
              ),
            ],
          ),
        );
        nameController.dispose();
      }
      if (!mounted || selectedName == null) return;
      if (!RegExp(
            r'^[A-Za-z0-9][A-Za-z0-9_-]{0,119}$',
          ).hasMatch(selectedName) ||
          !_reportContextIsCurrent(
            initialContext.sessionIdentity,
            initialContext.moduleId,
            initialContext.scopeIdentity,
          )) {
        throw const LocalReportCsvExportContextChanged();
      }
      final columns = report.reportType == 'detail'
          ? [
              ...report.detailFields.map(
                (name) => LocalReportCsvColumn.detailField(
                  fieldName: name,
                  label: source.fields
                      .singleWhere((field) => field.name == name)
                      .label,
                ),
              ),
              for (final calculated in report.calculatedColumns)
                LocalReportCsvColumn.detailField(
                  fieldName: calculated.id,
                  label: calculated.label,
                ),
            ]
          : [
              if (report.groupBy case final groupBy?)
                LocalReportCsvColumn.groupKey(
                  label: source.fields
                      .singleWhere((field) => field.name == groupBy)
                      .label,
                ),
              for (final aggregate in report.aggregates)
                LocalReportCsvColumn.aggregate(
                  aggregateId: aggregate.id,
                  label: aggregate.label,
                ),
              for (final calculated in report.calculatedColumns)
                LocalReportCsvColumn.aggregate(
                  aggregateId: calculated.id,
                  label: calculated.label,
                ),
            ];
      final documents = await getApplicationDocumentsDirectory();
      if (!_reportContextIsCurrent(
        initialContext.sessionIdentity,
        initialContext.moduleId,
        initialContext.scopeIdentity,
      )) {
        throw const LocalReportCsvExportContextChanged();
      }
      final File destination;
      if (windowsDestination != null) {
        destination = windowsDestination;
      } else {
        final outputDirectory = Directory(
          '${documents.path}${Platform.pathSeparator}Ventio Reports',
        );
        await outputDirectory.create(recursive: true);
        destination = File(
          '${outputDirectory.path}${Platform.pathSeparator}$selectedName.pdf',
        );
      }
      final pdfAggregateTotals = <String, LocalReportPdfAggregateTotal>{};
      // Advanced analytics has its own authorized projection and totals.
      if (report.analytics == null &&
          report.reportType == 'summary' &&
          report.groupBy != null) {
        for (final aggregate in report.aggregates) {
          if (aggregate.operation == 'count') {
            pdfAggregateTotals[aggregate.id] =
                const LocalReportPdfAggregateTotal(
                  operation: 'count',
                  valueType: 'integer',
                  scale: 0,
                );
            continue;
          }
          if (aggregate.operation != 'sum' || aggregate.field == null) {
            throw const LocalReportCsvExportContextChanged();
          }
          final field = source.fields.singleWhere(
            (item) => item.name == aggregate.field,
          );
          final scale = switch (field.type) {
            'integer' => 0,
            'decimal' => field.precision,
            _ => null,
          };
          if (scale == null || scale < 0 || scale > 9) {
            throw const LocalReportCsvExportContextChanged();
          }
          pdfAggregateTotals[aggregate.id] = LocalReportPdfAggregateTotal(
            operation: 'sum',
            valueType: field.type,
            scale: scale,
          );
        }
      }
      final filterLabels = {
        for (final fieldName in report.filterFields)
          fieldName: source.fields
              .singleWhere((field) => field.name == fieldName)
              .label,
      };
      final referenceFieldNames = source.fields
          .where((field) => field.type == 'reference')
          .map((field) => field.name)
          .toSet();
      final outcome = await const LocalReportPdfExportWorkflow().export(
        title: report.label,
        initialContext: initialContext,
        readCurrentContext: () async {
          final currentSession = widget.store.authenticatedLocalSession;
          if (currentSession == null) {
            throw const LocalReportCsvExportContextChanged();
          }
          final bundle = await widget.store.readInstalledBundle(
            widget.moduleId,
          );
          final reports = bundle.reports
              .where((item) => item.id == report.id)
              .toList();
          if (reports.length != 1 ||
              canonicalJson(reports.single.toJson()) !=
                  initialContext.reportMetadataIdentity) {
            throw const LocalReportCsvExportContextChanged();
          }
          final readable = await _applications.listReadableLocalFields(
            moduleId: widget.moduleId,
            docTypeName: report.docType,
          );
          if (requiredReportCsvSourceFields(
            reports.single,
          ).any((field) => !readable.contains(field))) {
            throw const LocalReportCsvExportContextChanged();
          }
          if (!_reportContextIsCurrent(
                initialContext.sessionIdentity,
                initialContext.moduleId,
                initialContext.scopeIdentity,
              ) ||
              !identical(currentSession, initialContext.sessionIdentity)) {
            throw const LocalReportCsvExportContextChanged();
          }
          return LocalReportCsvExportContext(
            sessionIdentity: currentSession,
            moduleId: widget.moduleId,
            scopeIdentity: _reportScopeIdentity(widget.scope),
            packageVersion: bundle.version,
            reportId: report.id,
            reportMetadataIdentity: canonicalJson(reports.single.toJson()),
            resolvedFilters: resolvedFilters,
          );
        },
        pickDestination: () async => destination,
        loadAuthorizedResult: () async {
          final readable = await _applications.listReadableLocalFields(
            moduleId: widget.moduleId,
            docTypeName: report.docType,
          );
          if (requiredReportCsvSourceFields(
            report,
          ).any((field) => !readable.contains(field))) {
            throw const FormatException('A report field is unavailable.');
          }
          final bundle = await widget.store.readInstalledBundle(
            widget.moduleId,
          );
          final current = bundle.reports
              .where((item) => item.id == report.id)
              .toList();
          if (bundle.version.isEmpty ||
              current.length != 1 ||
              canonicalJson(current.single.toJson()) !=
                  canonicalJson(report.toJson())) {
            throw const FormatException(
              'The installed report package changed.',
            );
          }
          final currentSource = bundle.docTypes.singleWhere(
            (item) => item.name == report.docType,
          );
          if (currentSource.name != source.name) {
            throw const FormatException('The report source changed.');
          }
          final result = await _applications.runLocalReport(
            moduleId: widget.moduleId,
            reportId: report.id,
            scope: widget.scope,
            filters: filters,
          );
          if (bundle.version != result.packageVersion ||
              !initialContext.matchesResult(result)) {
            throw const FormatException('The report context has changed.');
          }
          return result;
        },
        columns: columns,
        aggregateTotals: pdfAggregateTotals,
        grandTotalLabel: grandTotalLabel,
        filterLabels: filterLabels,
        referenceFieldNames: referenceFieldNames,
        groupKeyIsReference:
            report.groupBy != null &&
            referenceFieldNames.contains(report.groupBy),
        unavailableValue: unavailableValue,
        chartBundle: chartBundle,
        loadReferenceLabels: (result) async {
          final bundle = await widget.store.readInstalledBundle(
            widget.moduleId,
          );
          final reports = bundle.reports.where((item) => item.id == report.id);
          if (bundle.version != initialContext.packageVersion ||
              reports.length != 1 ||
              canonicalJson(reports.single.toJson()) !=
                  initialContext.reportMetadataIdentity) {
            throw const LocalReportCsvExportContextChanged();
          }
          return Stage086ReferenceLabels.load(
            applications: _applications,
            bundle: bundle,
            result: result,
            scope: widget.scope,
            isCurrent: () => _reportContextIsCurrent(
              initialContext.sessionIdentity,
              initialContext.moduleId,
              initialContext.scopeIdentity,
            ),
          );
        },
        chartId: selectedChartId,
      );
      if (mounted && outcome.isSuccess) {
        _message('PDF exported to ${outcome.file!.path}');
      }
    } on Object {
      if (mounted) {
        _message('The report could not be exported under the current policy.');
      }
    }
  }

  bool _reportContextIsCurrent(
    Object sessionIdentity,
    String moduleId,
    String scopeIdentity,
  ) =>
      mounted &&
      identical(sessionIdentity, widget.store.authenticatedLocalSession) &&
      moduleId == widget.moduleId &&
      scopeIdentity == _reportScopeIdentity(widget.scope);

  static String _reportScopeIdentity(RecordScope scope) => canonicalJson({
    'organizationId': scope.organizationId,
    'companyId': scope.companyId,
    'branchId': scope.branchId,
  });

  Future<Map<String, Object?>?> _collectDeclaredReportFilters(
    ReportDefinition report,
    DocTypeDefinition source,
  ) async {
    if (report.filterFields.isEmpty) return const {};
    return showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _ReportFilterDialog(
        report: report,
        source: source,
        parseDecimalFilter: _parseExactDecimalFilter,
      ),
    );
  }

  Object? _parseExactDecimalFilter(String value, int? scale) {
    if (scale == null) return null;
    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(value);
    if (match == null) return null;
    final fraction = match.group(3) ?? '';
    if (fraction.length > scale &&
        fraction.substring(scale).contains(RegExp(r'[1-9]'))) {
      return null;
    }
    final scaledFraction = fraction.padRight(scale, '0').substring(0, scale);
    var expected = BigInt.parse('${match.group(2)}$scaledFraction');
    if (match.group(1) == '-') expected = -expected;
    final parsed = double.tryParse(value);
    if (parsed == null || !parsed.isFinite) return null;
    try {
      return ExactDecimal.toScaledInteger(parsed, scale) == expected
          ? parsed
          : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _addPrintFormat() async {
    if (_docTypes.isEmpty) return;
    final selectedDocType = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Choose a record type')),
            for (final item in _docTypes)
              ListTile(
                title: Text(item['label'] as String? ?? item['name'] as String),
                subtitle: Text(item['name'] as String),
                onTap: () => Navigator.pop(context, item['name'] as String),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selectedDocType == null) return;
    await _openPrintFormatEditor(selectedDocType);
  }

  Future<void> _editPrintFormat(Map<String, dynamic> metadata) async {
    final docTypeName = metadata['docType'];
    if (docTypeName is! String) return;
    await _openPrintFormatEditor(docTypeName, initialMetadata: metadata);
  }

  Future<void> _publishPrintFormatAsTemplate(
    Map<String, dynamic> metadata,
  ) async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      _message('Sign in to publish a print template.');
      return;
    }
    try {
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (!identical(session, widget.store.authenticatedLocalSession)) return;
      final format = PrintFormatDefinition.fromJson(
        metadata,
        moduleId: widget.moduleId,
        docTypes: bundle.docTypes,
      );
      final current =
          bundle.printTemplateCatalog ??
          PrintTemplateCatalog(templates: const []);
      final safeSuffix = format.id
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final templateId =
          'template_${safeSuffix.substring(0, safeSuffix.length > 55 ? 55 : safeSuffix.length)}';
      final previous = current.templates
          .where((template) => template.id == templateId)
          .toList(growable: false);
      final template = PrintTemplateDefinition(
        id: templateId,
        version: previous.isEmpty ? 1 : previous.single.version + 1,
        moduleId: widget.moduleId,
        layout: format,
      );
      var next = current.withTemplate(
        template,
        currentDocTypes: bundle.docTypes,
      );
      if (!next.defaultsByDocType.containsKey(format.docType)) {
        next = next.withDefault(
          docType: format.docType,
          templateId: templateId,
        );
      }
      await widget.store.savePrintTemplateCatalog(
        moduleId: widget.moduleId,
        catalog: next,
      );
      if (!identical(session, widget.store.authenticatedLocalSession)) return;
      _message('Reusable print template published in the draft package.');
      await _load();
    } on Object {
      if (mounted) {
        _message(
          'The package must be a current editable draft to publish a reusable template.',
        );
      }
    }
  }

  Future<void> _managePrintTemplateState() async {
    if (_docTypes.isEmpty) return;
    final docTypeName = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Choose a template record type')),
            for (final item in _docTypes)
              ListTile(
                title: Text(item['label'] as String? ?? item['name'] as String),
                subtitle: Text(item['name'] as String),
                onTap: () => Navigator.pop(context, item['name'] as String),
              ),
          ],
        ),
      ),
    );
    if (!mounted || docTypeName == null) return;
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      _message('Sign in to manage print templates.');
      return;
    }
    try {
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      final templates =
          bundle.printTemplateCatalog?.templates
              .where(
                (item) =>
                    item.moduleId == widget.moduleId &&
                    item.layout.docType == docTypeName,
              )
              .toList(growable: false) ??
          const [];
      if (!identical(session, widget.store.authenticatedLocalSession)) return;
      var state = await widget.store.printTemplateStates.read(
        moduleId: widget.moduleId,
        docTypeName: docTypeName,
      );
      if (!mounted) return;
      if (templates.isEmpty) {
        _message('No compatible packaged templates are available.');
        return;
      }
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text('Print templates · $docTypeName'),
            content: SizedBox(
              width: 600,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final template in templates)
                    ListTile(
                      title: Text(template.layout.label),
                      subtitle: Text('${template.id} · v${template.version}'),
                      trailing: TextButton(
                        onPressed: () async {
                          try {
                            final copy = template.instantiate(
                              instanceId:
                                  'copy_${DateTime.now().microsecondsSinceEpoch}',
                              label: '${template.layout.label} copy',
                            );
                            state = await widget.store.printTemplateStates
                                .saveInstance(
                                  moduleId: widget.moduleId,
                                  docTypeName: docTypeName,
                                  instanceJson: copy.toJson(),
                                );
                            setDialogState(() {});
                          } on Object {
                            _message('The template could not be copied.');
                          }
                        },
                        child: const Text('Create copy'),
                      ),
                    ),
                  const Divider(),
                  for (final instance in state.instances)
                    ListTile(
                      title: Text(instance.format.label),
                      subtitle: Text(
                        '${instance.format.id} · ${instance.templateId} v${instance.templateVersion}',
                      ),
                      leading: Icon(
                        state.defaultInstanceId == instance.format.id
                            ? Icons.star
                            : Icons.description_outlined,
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Edit template copy',
                            onPressed: () async {
                              try {
                                final edited = await _editPrintTemplateCopy(
                                  instance,
                                );
                                if (edited == null) return;
                                state = await widget.store.printTemplateStates
                                    .saveInstance(
                                      moduleId: widget.moduleId,
                                      docTypeName: docTypeName,
                                      instanceJson: edited.toJson(),
                                    );
                                setDialogState(() {});
                              } on Object {
                                _message(
                                  'The template copy could not be edited.',
                                );
                              }
                            },
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Set as default',
                            onPressed: () async {
                              try {
                                state = await widget.store.printTemplateStates
                                    .setDefault(
                                      moduleId: widget.moduleId,
                                      docTypeName: docTypeName,
                                      instanceId: instance.format.id,
                                    );
                                setDialogState(() {});
                              } on Object {
                                _message(
                                  'The template default could not be saved.',
                                );
                              }
                            },
                            icon: const Icon(Icons.star_outline),
                          ),
                          IconButton(
                            tooltip: 'Delete template copy',
                            onPressed: () async {
                              try {
                                state = await widget.store.printTemplateStates
                                    .deleteInstance(
                                      moduleId: widget.moduleId,
                                      docTypeName: docTypeName,
                                      instanceId: instance.format.id,
                                    );
                                setDialogState(() {});
                              } on Object {
                                _message(
                                  'The template copy could not be deleted.',
                                );
                              }
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final controller = TextEditingController();
                  final pasted = await showDialog<String>(
                    context: dialogContext,
                    builder: (context) => AlertDialog(
                      title: const Text('Import portable template state'),
                      content: TextField(
                        controller: controller,
                        minLines: 4,
                        maxLines: 10,
                        decoration: const InputDecoration(
                          labelText: 'Template state JSON',
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, controller.text),
                          child: const Text('Import'),
                        ),
                      ],
                    ),
                  );
                  controller.dispose();
                  if (pasted == null) return;
                  try {
                    final decoded = jsonDecode(pasted);
                    if (decoded is! Map ||
                        decoded.keys.any((key) => key is! String)) {
                      throw const FormatException();
                    }
                    state = await widget.store.printTemplateStates.importState(
                      Map<String, dynamic>.from(decoded),
                      moduleId: widget.moduleId,
                      docTypeName: docTypeName,
                    );
                    setDialogState(() {});
                  } on Object {
                    _message('The template state is invalid or incompatible.');
                  }
                },
                child: const Text('Import portable state'),
              ),
              TextButton(
                onPressed: () async {
                  try {
                    final exported = await widget.store.printTemplateStates
                        .exportState(
                          moduleId: widget.moduleId,
                          docTypeName: docTypeName,
                        );
                    await Clipboard.setData(
                      ClipboardData(text: jsonEncode(exported)),
                    );
                    _message('Template copies copied as portable JSON.');
                  } on Object {
                    _message('Template copies could not be exported.');
                  }
                },
                child: const Text('Copy portable state'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } on Object {
      if (mounted) _message('Print templates are unavailable.');
    }
  }

  Future<PrintTemplateInstance?> _editPrintTemplateCopy(
    PrintTemplateInstance instance,
  ) async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) return null;
    final matches = _docTypes.where(
      (item) => item['name'] == instance.format.docType,
    );
    if (matches.length != 1) return null;
    final definition = DocTypeDefinition.fromJson(
      Map<String, dynamic>.from(matches.single),
    );
    final scope = widget.scope;
    String? previewRecordId;
    bool contextCurrent() =>
        mounted &&
        identical(session, widget.store.authenticatedLocalSession) &&
        widget.moduleId == definition.moduleId &&
        widget.scope.organizationId == scope.organizationId &&
        widget.scope.companyId == scope.companyId &&
        widget.scope.branchId == scope.branchId;
    final metadata = await showDialog<Map<String, dynamic>>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Stage090PrintLayoutEditorDialog(
        moduleId: widget.moduleId,
        docType: definition,
        previewContextKey: jsonEncode([
          session.workspaceId,
          session.userId,
          widget.moduleId,
          instance.format.docType,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          instance.format.id,
        ]),
        isPreviewContextCurrent: contextCurrent,
        loadAuthorizedPreviewSnapshot: () async {
          if (!contextCurrent()) throw StateError('Template context changed.');
          final snapshot = await widget.store.readLocalPrintPreviewSnapshot(
            moduleId: widget.moduleId,
            docTypeName: instance.format.docType,
            scope: scope,
            recordId: previewRecordId,
          );
          if (!contextCurrent()) throw StateError('Template context changed.');
          previewRecordId ??= snapshot.recordId;
          return (
            values: snapshot.values,
            permittedFields: snapshot.permittedFields,
          );
        },
        loadCurrentPermittedFields: () async {
          if (!contextCurrent()) return const <String>{};
          final permitted = await widget.store.readableLocalPrintFieldPaths(
            moduleId: widget.moduleId,
            docTypeName: instance.format.docType,
          );
          return contextCurrent() ? permitted : const <String>{};
        },
        loadAuthorizedPreviewData: () async =>
            throw StateError('An authorized snapshot is required.'),
        initialMetadata: instance.format.toJson(),
      ),
    );
    if (!mounted || metadata == null || !contextCurrent()) {
      return null;
    }
    try {
      final docTypes = _docTypes
          .map((item) => DocTypeDefinition.fromJson(item))
          .toList(growable: false);
      final format = PrintFormatDefinition.fromJson(
        metadata,
        moduleId: widget.moduleId,
        docTypes: docTypes,
        permittedFields: await widget.store.readableLocalPrintFieldPaths(
          moduleId: widget.moduleId,
          docTypeName: instance.format.docType,
        ),
      );
      if (!contextCurrent()) return null;
      return instance.withFormat(format);
    } on Object {
      _message('The template copy is incompatible with current access.');
      return null;
    }
  }

  Future<void> _manageDashboardLayout() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      _message('Sign in to manage analytics dashboards.');
      return;
    }
    try {
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (!identical(session, widget.store.authenticatedLocalSession)) return;
      final catalog = _dashboardEditorCatalog(bundle);
      final components = catalog.components;
      if (components.isEmpty) {
        _message('Add an authorized report before building a dashboard.');
        return;
      }
      final existing = await widget.store.loadDashboardLayout(widget.moduleId);
      final initial =
          existing ??
          Stage088DashboardLayout(
            id: 'analytics_dashboard',
            title: 'Analytics dashboard',
            cards: [
              Stage088DashboardCardLayout(
                id: 'dashboard_card_1',
                kind: Stage088DashboardCardKind.report,
                componentId: bundle.reports.first.id,
                column: 0,
                row: 0,
                columnSpan: 6,
                rowSpan: 2,
              ),
            ],
          );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => Dialog(
          child: SizedBox(
            width: 760,
            height: 680,
            child: Stage088DashboardEditor(
              initial: initial,
              components: components,
              onSave: (layout) async {
                final currentBundle = await widget.store.readInstalledBundle(
                  widget.moduleId,
                );
                final currentCatalog = _dashboardEditorCatalog(currentBundle);
                if (!identical(
                      session,
                      widget.store.authenticatedLocalSession,
                    ) ||
                    !Stage088DashboardEditor.validateLayout(
                      layout,
                      currentCatalog.components,
                    )) {
                  throw StateError('Dashboard context changed.');
                }
                await widget.store.saveDashboardLayout(
                  moduleId: widget.moduleId,
                  layout: layout,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
            ),
          ),
        ),
      );
    } on Object {
      if (mounted) _message('The dashboard could not be saved.');
    }
  }

  Stage088DashboardEditorCatalog _dashboardEditorCatalog(
    ExtensionBundle bundle,
  ) => Stage088DashboardEditor.catalogForPackage(bundle);

  Future<void> _openDashboardLayout() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) return;
    try {
      final layout = await widget.store.loadDashboardLayout(widget.moduleId);
      if (!mounted ||
          layout == null ||
          !identical(session, widget.store.authenticatedLocalSession)) {
        _message('A saved dashboard is unavailable.');
        return;
      }
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (!mounted ||
          !identical(session, widget.store.authenticatedLocalSession)) {
        _message('A saved dashboard is unavailable.');
        return;
      }
      final catalog = _dashboardEditorCatalog(bundle);
      if (!Stage088DashboardEditor.validateLayout(layout, catalog.components)) {
        _message(
          'The saved dashboard is incompatible with the current package.',
        );
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => Stage088DashboardPage(
            store: widget.store,
            moduleId: widget.moduleId,
            scope: widget.scope,
            layout: layout,
            kpiDefinitions: catalog.kpis,
          ),
        ),
      );
    } on Object {
      if (mounted) {
        _message('The dashboard is unavailable under current access.');
      }
    }
  }

  Future<void> _openPrintFormatEditor(
    String docTypeName, {
    Map<String, dynamic>? initialMetadata,
  }) async {
    final matches = _docTypes.where((item) => item['name'] == docTypeName);
    if (matches.length != 1) {
      _message('The saved layout record type is unavailable.');
      return;
    }
    final previewScope = widget.scope;
    String? previewRecordId;
    final docType = DocTypeDefinition.fromJson(
      Map<String, dynamic>.from(matches.single),
    );
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      _message('Sign in to edit print layouts.');
      return;
    }
    bool contextCurrent() =>
        mounted &&
        identical(session, widget.store.authenticatedLocalSession) &&
        widget.moduleId == docType.moduleId &&
        widget.scope.organizationId == previewScope.organizationId &&
        widget.scope.companyId == previewScope.companyId &&
        widget.scope.branchId == previewScope.branchId;
    final permissionContext = jsonEncode([
      session.workspaceId,
      session.userId,
      widget.moduleId,
      docTypeName,
      widget.scope.organizationId,
      widget.scope.companyId,
      widget.scope.branchId,
    ]);
    final metadata = await showDialog<Map<String, dynamic>>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Stage090PrintLayoutEditorDialog(
        moduleId: widget.moduleId,
        docType: docType,
        usedIds: {
          for (final format in _extension?.printFormatDefinitions ?? [])
            if (format.id != initialMetadata?['id']) format.id,
        },
        previewContextKey: permissionContext,
        isPreviewContextCurrent: contextCurrent,
        loadAuthorizedPreviewSnapshot: () async {
          if (!contextCurrent()) {
            throw const ExtensionStoreException(
              'PRINT_PREVIEW_UNAVAILABLE',
              'The current local context changed.',
            );
          }
          final snapshot = await widget.store.readLocalPrintPreviewSnapshot(
            moduleId: widget.moduleId,
            docTypeName: docTypeName,
            scope: previewScope,
            recordId: previewRecordId,
          );
          if (!contextCurrent()) {
            throw const ExtensionStoreException(
              'PRINT_PREVIEW_UNAVAILABLE',
              'The current local context changed.',
            );
          }
          previewRecordId ??= snapshot.recordId;
          return (
            values: snapshot.values,
            permittedFields: snapshot.permittedFields,
          );
        },
        loadCurrentPermittedFields: () async {
          if (!identical(session, widget.store.authenticatedLocalSession) ||
              widget.moduleId != docType.moduleId ||
              widget.scope.organizationId != previewScope.organizationId ||
              widget.scope.companyId != previewScope.companyId ||
              widget.scope.branchId != previewScope.branchId) {
            return const <String>{};
          }
          final permitted = await widget.store.readablePrintAuthoringFieldPaths(
            moduleId: widget.moduleId,
            docTypeName: docTypeName,
          );
          if (!identical(session, widget.store.authenticatedLocalSession) ||
              widget.moduleId != docType.moduleId ||
              widget.scope.organizationId != previewScope.organizationId ||
              widget.scope.companyId != previewScope.companyId ||
              widget.scope.branchId != previewScope.branchId) {
            return const <String>{};
          }
          return permitted;
        },
        loadAuthorizedPreviewData: () async => throw StateError(
          'Production preview requires its authorized snapshot.',
        ),
        initialMetadata: initialMetadata,
      ),
    );
    if (!mounted || metadata == null) return;
    if (!identical(session, widget.store.authenticatedLocalSession) ||
        widget.moduleId != docType.moduleId ||
        widget.scope.organizationId != previewScope.organizationId ||
        widget.scope.companyId != previewScope.companyId ||
        widget.scope.branchId != previewScope.branchId) {
      _message(
        'The active identity or record scope changed. Reopen the layout editor.',
      );
      return;
    }
    await _run(() async {
      await _applications.savePrintFormatDefinition(
        moduleId: widget.moduleId,
        metadata: metadata,
      );
    });
  }

  Future<void> _openPreview(
    Map<String, dynamic> metadata, {
    bool previewOnly = true,
  }) async {
    final pageContext = widget.trustedPageContext;
    final activeRouteService =
        !previewOnly &&
            widget.initialDocTypeName == metadata['name'] &&
            pageContext != null
        ? LocalApplicationService.forTrustedLocalPageRoute(
            widget.store,
            pageContext: pageContext,
          )
        : _applications;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => DynamicDocTypePage(
          store: widget.store,
          applicationService: activeRouteService,
          queue: widget.queue,
          moduleId: widget.moduleId,
          metadata: metadata,
          scope: widget.scope,
          moduleVersion: _extension?.version,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          previewOnly: previewOnly,
        ),
      ),
    );
  }

  Future<void> _openCalendar(Map<String, dynamic> metadata) async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      await widget.store.requireLocalPermission('platform.records.read');
      final extension = await _applications.getExtension(widget.moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw const FormatException(
          'The local calendar target is unavailable.',
        );
      }
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      final name = metadata['name'];
      if (name is! String || !bundle.manifest.entryPoints.contains(name)) {
        throw const FormatException(
          'The local calendar target is unavailable.',
        );
      }
      final definition = DocTypeDefinition.fromJson(metadata);
      if (!definition.operations.contains('read')) {
        throw const FormatException(
          'The local calendar target is unavailable.',
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => DynamicRecordCalendarPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: definition,
            scope: widget.scope,
          ),
        ),
      );
      if (mounted) await _reauthorizeVisibleState();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Calendar is unavailable.')),
          );
      }
    }
  }

  Future<void> _openRecordView(
    Map<String, dynamic> metadata, {
    required String unavailableMessage,
    required Widget Function(DocTypeDefinition definition) pageBuilder,
  }) async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      await widget.store.requireLocalPermission('platform.records.read');
      final extension = await _applications.getExtension(widget.moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw const FormatException('The record view is unavailable.');
      }
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      final name = metadata['name'];
      if (name is! String || !bundle.manifest.entryPoints.contains(name)) {
        throw const FormatException('The record view is unavailable.');
      }
      final definition = DocTypeDefinition.fromJson(metadata);
      if (!definition.operations.contains('read')) {
        throw const FormatException('The record view is unavailable.');
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (context) => pageBuilder(definition)),
      );
      if (mounted) await _reauthorizeVisibleState();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(unavailableMessage)));
      }
    }
  }

  Future<void> _openKanban(Map<String, dynamic> metadata) => _openRecordView(
    metadata,
    unavailableMessage: 'Kanban is unavailable.',
    pageBuilder: (definition) => DynamicRecordKanbanPage(
      store: widget.store,
      applicationService: _applications,
      moduleId: widget.moduleId,
      definition: definition,
      scope: widget.scope,
    ),
  );

  Future<void> _openGantt(Map<String, dynamic> metadata) => _openRecordView(
    metadata,
    unavailableMessage: 'Gantt view is unavailable.',
    pageBuilder: (definition) => DynamicRecordGanttPage(
      store: widget.store,
      applicationService: _applications,
      moduleId: widget.moduleId,
      definition: definition,
      scope: widget.scope,
    ),
  );

  Future<void> _openTree(Map<String, dynamic> metadata) => _openRecordView(
    metadata,
    unavailableMessage: 'This tree is not available.',
    pageBuilder: (definition) => DynamicRecordTreePage(
      store: widget.store,
      applicationService: _applications,
      moduleId: widget.moduleId,
      definition: definition,
      scope: widget.scope,
    ),
  );

  Future<void> _previewApplication() async {
    final extension = _extension;
    if (extension == null || _docTypes.isEmpty) return;
    try {
      final package = await _applications.exportLocalPackage(widget.moduleId);
      final bundle = _applications.parseLocalPackage(package);
      final compatible =
          compareSemver(
            currentPlatformApiVersion,
            bundle.manifest.minPlatformApi,
          ) >=
          0;
      final dependency = await _applications.previewDependencyActivation(
        widget.moduleId,
        dependencies: bundle.dependencyVersions,
      );
      final migrationWarnings = <String>[];
      for (final metadata in _docTypes) {
        final preview = await _applications.previewDocTypeUpgrade(metadata);
        if (preview.blockingReasons.isNotEmpty ||
            preview.addedFields.isNotEmpty ||
            preview.removedFields.isNotEmpty ||
            preview.typeChanges.isNotEmpty ||
            preview.constraintChanges.isNotEmpty) {
          migrationWarnings.add(
            '${metadata['name']}: ${[...preview.blockingReasons, if (preview.addedFields.isNotEmpty) 'Added fields: ${preview.addedFields.join(', ')}', if (preview.removedFields.isNotEmpty) 'Removed fields: ${preview.removedFields.join(', ')}', ...preview.typeChanges, ...preview.constraintChanges].join('; ')}',
          );
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => LocalApplicationPreviewPage(
            store: widget.store,
            applicationService: _applications,
            queue: widget.queue,
            moduleId: widget.moduleId,
            moduleName: bundle.manifest.displayName,
            moduleVersion: bundle.version,
            requiredApi: bundle.manifest.minPlatformApi,
            compatible: compatible,
            dependencyPreview: dependency,
            migrationWarnings: migrationWarnings,
            docTypes: bundle.docTypeJson,
            scope: widget.scope,
          ),
        ),
      );
    } catch (error) {
      if (mounted) _message('Preview could not be prepared: $error');
    }
  }

  Future<void> _cloneApplication() async {
    late final List<LocalExtension> availableExtensions;
    try {
      availableExtensions = await _applications.listExtensions();
    } on Object catch (error) {
      if (mounted) _message('Application list could not be loaded: $error');
      return;
    }
    if (!mounted) return;
    final displayName = TextEditingController(
      text: '${_extension?.displayName ?? 'Application'} copy',
    );
    final targetId = TextEditingController(
      text: suggestApplicationModuleId(
        displayName.text,
        usedIds: availableExtensions.map((extension) => extension.moduleId),
      ),
    );
    final formKey = GlobalKey<FormState>();
    var moduleIdCustomized = false;
    try {
      final values = await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText(
            'native.ui.local_clone_application_definition',
          ),
          content: SizedBox(
            width: 560,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: displayName,
                    onChanged: (value) {
                      if (!moduleIdCustomized) {
                        targetId.text = suggestApplicationModuleId(
                          value,
                          usedIds: availableExtensions.map(
                            (extension) => extension.moduleId,
                          ),
                        );
                      }
                    },
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.local_new_name'),
                    ),
                    validator: (value) {
                      final name = value?.trim() ?? '';
                      if (name.isEmpty) {
                        return context.ventioText(
                          'native.ui.application_name_required',
                        );
                      }
                      return name.length <= 120
                          ? null
                          : context.ventioText(
                              'native.ui.application_name_limit',
                            );
                    },
                  ),
                  TextFormField(
                    controller: targetId,
                    onChanged: (_) => moduleIdCustomized = true,
                    decoration: InputDecoration(
                      labelText: context.ventioText(
                        'native.ui.local_new_application_id',
                      ),
                      helperText: context.ventioText(
                        'native.ui.local_must_be_unique_and',
                      ),
                    ),
                    validator: (value) {
                      final id = value?.trim() ?? '';
                      if (!isValidModuleId(id) || isReservedModuleId(id)) {
                        return context.ventioText(
                          'native.ui.enter_valid_application_id',
                        );
                      }
                      return availableExtensions.any(
                            (extension) =>
                                extension.moduleId.toLowerCase() ==
                                id.toLowerCase(),
                          )
                          ? context.ventioText('native.ui.module_id_in_use')
                          : null;
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(context, {
                  'displayName': displayName.text.trim(),
                  'moduleId': targetId.text.trim(),
                });
              },
              child: const VentioText('native.ui.local_review_clone'),
            ),
          ],
        ),
      );
      if (values == null || !mounted) return;
      final preview = await _applications.previewApplicationClone(
        sourceModuleId: widget.moduleId,
        moduleId: values['moduleId']!,
        displayName: values['displayName']!,
      );
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText('native.ui.local_review_application_clone'),
          content: VentioText(
            'native.ui.local_the_new_draft_contains',
            params: {
              'value1': preview.bundle.docTypeJson.length,
              'value2': preview.bundle.dependencyVersions.length,
              'value3': preview.unsupportedMappings.isEmpty
                  ? 'All declarative package metadata is supported.'
                  : preview.unsupportedMappings.join('\n'),
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.ui.local_create_clone'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _busy = true);
      await _applications.cloneApplication(
        sourceModuleId: widget.moduleId,
        moduleId: values['moduleId']!,
        displayName: values['displayName']!,
      );
      if (mounted) {
        _message('Independent application draft created.');
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) _message('Application clone was rejected: $error');
    } finally {
      targetId.dispose();
      displayName.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBundle() async {
    try {
      final package = await _applications.exportLocalPackage(widget.moduleId);
      final source = const JsonEncoder.withIndent('  ').convert(package);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const VentioText('native.ui.declarative_extension_package'),
          content: SizedBox(
            width: 720,
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: SelectableText(source),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: source));
                if (context.mounted) {
                  Navigator.pop(context);
                  _message('Package JSON copied to the clipboard.');
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: const VentioText('native.ui.copy_package_json'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.ui.close'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        _message(context.ventioText('native.ui.local_package_export_failed'));
      }
    }
  }

  Future<void> _importCustomization() async {
    final controller = TextEditingController();
    try {
      final sourceText = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText(
            'native.ui.local_import_customization_overlay',
          ),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 8,
              maxLines: 14,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.ui.local_canonical_customization_packag',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const VentioText('native.ui.local_review_overlay'),
            ),
          ],
        ),
      );
      if (sourceText == null || !mounted) return;
      final decoded = jsonDecode(sourceText);
      if (decoded is! Map) throw const FormatException('Expected JSON object.');
      final source = Map<String, dynamic>.from(decoded);
      if (source['moduleId'] != widget.moduleId) {
        throw const FormatException(
          'Import a customization package for this application.',
        );
      }
      final merged = await _applications.previewCustomizationImport(source);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText(
            'native.ui.local_review_customization_conflicts',
          ),
          content: VentioText(
            'native.ui.local_the_overlay_is_compatible',
            params: {
              'value1': merged.moduleId,
              'value2': merged.version,
              'value3': merged.docTypeJson.length,
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.ui.local_import_overlay'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _busy = true);
      await _applications.importCustomization(source);
      await _load();
      if (mounted) _message('Customization overlay imported.');
    } catch (error) {
      if (mounted) _message('Customization import was rejected: $error');
    } finally {
      controller.dispose();
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<void> _copyCustomization(LocalCustomizationEntry entry) async {
    await Clipboard.setData(
      ClipboardData(
        text: const JsonEncoder.withIndent(
          '  ',
        ).convert(entry.package.toJson()),
      ),
    );
    if (mounted) _message('Customization package copied to the clipboard.');
  }

  Future<void> _setCustomizationEnabled(
    LocalCustomizationEntry entry,
    bool enabled,
  ) async {
    try {
      await _applications.setCustomizationEnabled(
        moduleId: entry.moduleId,
        customizationId: entry.customizationId,
        enabled: enabled,
      );
      await _load();
    } catch (error) {
      if (mounted) _message('Customization was not changed: $error');
    }
  }

  Future<void> _rebaseCustomizations() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText(
          'native.ui.local_rebase_customization_overlays',
        ),
        content: const VentioText('native.ui.local_each_overlay_will_be'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.local_rebase_overlays'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      setState(() => _busy = true);
      await _applications.rebaseCustomizations(widget.moduleId);
      await _load();
      if (mounted) _message('Customization overlays rebased.');
    } catch (error) {
      if (mounted) _message('Customization rebase was rejected: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitPackageForReview() async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    if (profile == null || vault == null) {
      _message('Configure an authenticated Host connection first.');
      return;
    }
    late final ExtensionBundle bundle;
    try {
      bundle = await _applications.exportBundle(widget.moduleId);
    } catch (_) {
      if (!mounted) return;
      _message(context.ventioText('native.ui.local_package_export_failed'));
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.submit_extension_for_host_review'),
        content: SelectableText(
          context.ventioText(
            'native.ui.extension_review_submission',
            params: {
              'displayName': context.extensionMetadataText(
                builderExtensionMessageKey(bundle.moduleId, 'name'),
                bundle.manifest.displayName,
              ),
              'moduleId': bundle.moduleId,
              'version': bundle.version,
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const VentioText('native.ui.submit_candidate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final status =
          await _hostPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            vault: vault,
          ).submit(
            bundle: bundle,
            companyId: profile.companyId,
            branchId: profile.branchId,
          );
      if (mounted) {
        _message(
          status == HostPackageSubmissionStatus.submitted
              ? 'Host stored the candidate. It is not shared until an operator approves it.'
              : 'Host confirms this exact release is already approved.',
        );
      }
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeState() async {
    final extension = _extension;
    if (extension == null) return;
    if (_busy) return;
    final wasActive = extension.state == ExtensionState.active;
    await _run(() async {
      if (wasActive) {
        await _applications.disable(widget.moduleId);
      } else {
        await _applications.activate(widget.moduleId);
      }
    });
    if (!mounted) return;
    final current = _extension;
    if (current == null || _error != null) return;
    if (!wasActive && current.state == ExtensionState.active) {
      _message(
        'Application activated. Open a generated records page to start using it.',
      );
    } else if (wasActive && current.state != ExtensionState.active) {
      _message('Application disabled on this device.');
    }
  }

  Future<void> _releaseVersion() async {
    final extension = _extension;
    if (extension == null ||
        extension.state != ExtensionState.draft ||
        _docTypes.isEmpty) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.ventioText(
            'native.ui.release_local_version_title',
            params: {'version': extension.version},
          ),
        ),
        content: const VentioText(
          'native.ui.release_local_version_confirmation',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.release_version'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() async {
      final release = await _applications.releaseExtensionVersion(
        extension.moduleId,
      );
      if (!mounted) return;
      _message(
        context.ventioText(
          'native.ui.local_version_released',
          params: {'version': release.version},
        ),
      );
    });
  }

  Future<void> _rollbackUpdate() async {
    final preview = _rollbackPreview;
    if (preview == null || !preview.canRollback || _busy) return;
    final point = preview.recoveryPoint;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.local_roll_back_application_update'),
        content: VentioText(
          'native.ui.local_restore_from_to_including',
          params: {
            'value1': point.moduleId,
            'value2': point.toVersion,
            'value3': point.fromVersion,
            'value4': point.createdAtUtc.toLocal(),
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText(
              'native.ui.local_restore_prior_version_and',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() async {
      await _applications.rollbackLocalExtensionUpdate(
        widget.moduleId,
        recoveryId: point.recoveryId,
      );
      if (mounted) _message('The previous application version was restored.');
    });
  }

  Future<void> _remove() async {
    final hasUnresolvedCommands =
        await widget.queue?.hasUnresolvedCommandsForModule(widget.moduleId) ??
        false;
    if (!mounted) return;
    if (hasUnresolvedCommands) {
      _message(context.ventioText('native.ui.remove_blocked_pending_commands'));
      return;
    }
    late final LocalApplicationRemovalPreview impact;
    try {
      impact = await _applications.previewExtensionRemoval(widget.moduleId);
    } on Object catch (error) {
      if (mounted) _message(error.toString());
      return;
    }
    if (!mounted) return;
    final disposition = await showDialog<_RemovalDisposition>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.local_uninstall_local_application'),
        content: VentioText(
          'native.ui.local_v_nrecords_attachments_schema',
          params: {
            'value1': impact.impact.moduleId,
            'value2': impact.impact.version,
            'value3': impact.impact.recordCount,
            'value4': impact.attachmentCount,
            'value5': impact.impact.schemaHistoryCount,
            'value6': impact.impact.recoveryPointCount,
            'value7': impact.impact.hasDependents
                ? 'Dependent applications must be removed first: ${impact.impact.dependentModuleIds.join(', ')}.'
                : '',
            'value8': impact.attachmentCount > 0
                ? ' Attachments remain protected and must be handled separately.'
                : '',
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const VentioText('native.ui.cancel'),
          ),
          if (impact.impact.recordCount > 0 && impact.canPurgeRecords)
            OutlinedButton(
              onPressed: impact.impact.hasDependents
                  ? null
                  : () => Navigator.pop(context, _RemovalDisposition.purgeData),
              child: const VentioText(
                'native.ui.local_archive_and_purge_records',
              ),
            ),
          FilledButton(
            onPressed: impact.impact.hasDependents
                ? null
                : () => Navigator.pop(context, _RemovalDisposition.keepData),
            child: const VentioText('native.ui.local_uninstall_and_keep_data'),
          ),
        ],
      ),
    );
    if (disposition == null) return;
    String? purgePath;
    if (disposition == _RemovalDisposition.purgeData) {
      purgePath = await _confirmRemovalPurge();
      if (purgePath == null) return;
    }
    try {
      setState(() => _busy = true);
      if (purgePath != null) {
        final result = await _applications.purgeExtensionRecords(
          moduleId: widget.moduleId,
          archiveParent: Directory(purgePath),
          confirmed: true,
        );
        if (mounted) {
          _message(
            'Verified archive created: ${result.verifiedArchive.directory.path}',
          );
        }
      }
      await _applications.uninstall(widget.moduleId);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      _message(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _confirmRemovalPurge() async {
    final controller = TextEditingController();
    final destination = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText(
          'native.ui.local_archive_and_purge_application',
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const VentioText(
                'native.ui.local_this_irreversible_action_first',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: context.ventioText(
                    'native.ui.local_existing_archive_destination_f',
                  ),
                  hintText: r'C:\Users\you\Documents',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const VentioText('native.ui.local_keep_data'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const VentioText(
              'native.ui.local_create_verified_backup_and',
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    final path = destination?.trim();
    return path == null || path.isEmpty ? null : path;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (error) {
      _message(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoverPendingLifecycleEvents() async {
    setState(() => _busy = true);
    try {
      final summary = await _applications.recoverPendingLifecycleEvents(
        maxDeliveries: 25,
      );
      if (!mounted) return;
      if (summary.dispatchCalls == 1 &&
          summary.stopReason == LocalLifecycleRecoveryStopReason.noWork) {
        _message(context.ventioText('native.ui.s075_no_pending'));
        return;
      }
      _message(
        context.ventioText(
          'native.ui.s075_recovery_summary',
          params: {
            'value1': summary.completedCount,
            'value2': summary.disabledCount,
            'value3': summary.retryScheduledCount,
            'value4': summary.deadLetteredCount,
          },
        ),
      );
    } on Object {
      if (mounted) {
        _message(context.ventioText('native.ui.s075_recovery_unavailable'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  HostExtensionPackageClient _hostPackageClient({
    required Uri endpoint,
    required HostCredentialVault vault,
  }) =>
      widget.hostPackageClientFactory?.call(
        endpoint: endpoint,
        credentials: vault,
      ) ??
      HostExtensionPackageClient(endpoint: endpoint, credentials: vault);

  @override
  Widget build(BuildContext context) {
    final extension = _extension;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          extension == null
              ? context.ventioText('native.ui.extension')
              : context.extensionMetadataText(
                  builderExtensionMessageKey(extension.moduleId, 'name'),
                  extension.displayName,
                ),
        ),
        actions: [
          IconButton(
            tooltip: context.ventioText(
              'native.ui.submit_package_for_host_review',
            ),
            onPressed:
                extension == null ||
                    _docTypes.isEmpty ||
                    _busy ||
                    widget.hostProfile == null ||
                    widget.credentialVault == null
                ? null
                : _submitPackageForReview,
            icon: const Icon(Icons.cloud_upload_outlined),
          ),
          IconButton(
            tooltip: context.ventioText('native.ui.export_declarative_package'),
            onPressed: extension == null || _docTypes.isEmpty || _busy
                ? null
                : _exportBundle,
            icon: const Icon(Icons.data_object_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : extension == null
          ? const Center(
              child: VentioText('native.ui.this_extension_was_removed'),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: ListView(
                  key: const ValueKey('extension-details-scroll'),
                  padding: const EdgeInsets.all(24),
                  children: [
                    BuilderLocalOnlyNotice(
                      title: context.ventioText(
                        'native.ui.device_local_extension_copy',
                      ),
                      body: context.ventioText(
                        'native.ui.local_activation_controls_this_device_only_submit_this_declarative_packa',
                      ),
                      icon: Icons.lock_clock_outlined,
                    ),
                    const SizedBox(height: 20),
                    _extensionHeader(extension),
                    const SizedBox(height: 16),
                    _applicationReadyCard(extension),
                    const SizedBox(height: 24),
                    _versionHistoryCard(extension),
                    const SizedBox(height: 24),
                    if (_rollbackPreview case final rollbackPreview?) ...[
                      _rollbackCard(rollbackPreview),
                      const SizedBox(height: 24),
                    ],
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(
                        spacing: 10,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('s071-preview-application'),
                            onPressed: _busy ? null : _previewApplication,
                            icon: const Icon(Icons.preview_outlined),
                            label: const VentioText(
                              'native.ui.preview_application',
                            ),
                          ),
                          if (extension.isInstalled &&
                              extension.state == ExtensionState.active)
                            OutlinedButton.icon(
                              key: const ValueKey('s071-open-runner'),
                              onPressed: _busy ? null : _openBusinessRuleRunner,
                              icon: const Icon(Icons.rule_folder_outlined),
                              label: const VentioText(
                                'native.ui.s071_run_rules',
                              ),
                            ),
                          if (extension.isInstalled &&
                              extension.state == ExtensionState.active)
                            OutlinedButton.icon(
                              key: const ValueKey('s075-process-pending'),
                              onPressed: _busy
                                  ? null
                                  : _recoverPendingLifecycleEvents,
                              icon: const Icon(Icons.play_circle_outline),
                              label: const VentioText(
                                'native.ui.s075_process_pending',
                              ),
                            ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _cloneApplication,
                            icon: const Icon(Icons.library_add_outlined),
                            label: const VentioText(
                              'native.ui.local_clone_application',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_dependencyPreview case final dependencyPreview?) ...[
                      _dependencyPreviewCard(dependencyPreview),
                      const SizedBox(height: 24),
                    ],
                    _customizationsCard(),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        VentioText(
                          'native.ui.doctypes',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        FilledButton.icon(
                          key: const ValueKey('extension-add-doctype'),
                          onPressed: _busy ? null : () => _addDocType(),
                          icon: const Icon(Icons.add),
                          label: const VentioText('native.ui.add_doctype'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_docTypes.isEmpty)
                      BuilderStateCard(
                        icon: Icons.schema_outlined,
                        title: context.ventioText('native.ui.no_doctypes_yet'),
                        body: context.ventioText(
                          'native.ui.a_doctype_defines_the_fields_relationships_validation_and_permissions_fo',
                        ),
                      )
                    else
                      for (final metadata in _docTypes)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            BuilderDocTypeCard(
                              metadata: metadata,
                              active: extension.state == ExtensionState.active,
                              onEdit: () => _addDocType(metadata),
                              onPreview: () => _openPreview(metadata),
                              onOpen: () =>
                                  _openPreview(metadata, previewOnly: false),
                            ),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  key: ValueKey(
                                    's072-open-graph-${metadata['name']}',
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _openConditionActionEditor(
                                          metadata,
                                        ),
                                  icon: const Icon(Icons.account_tree_outlined),
                                  label: Text(
                                    context.ventioText(
                                      'native.ui.s072_condition_action_graph',
                                    ),
                                  ),
                                ),
                                if (extension.isInstalled &&
                                    extension.state ==
                                        ExtensionState.active) ...[
                                  TextButton.icon(
                                    key: ValueKey(
                                      's074-open-mapping-${metadata['name']}',
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () =>
                                              _openDataMappingEditor(metadata),
                                    icon: const Icon(Icons.compare_arrows),
                                    label: const VentioText(
                                      'native.ui.s074_open_mapping',
                                    ),
                                  ),
                                  if (metadata['fields'] is List &&
                                      (metadata['fields'] as List)
                                          .whereType<Map>()
                                          .any(
                                            (field) =>
                                                field['type'] == 'date' ||
                                                field['type'] == 'datetime',
                                          ))
                                    TextButton.icon(
                                      key: const ValueKey('open-gantt-view'),
                                      onPressed: () => _openGantt(metadata),
                                      icon: const Icon(Icons.timeline_outlined),
                                      label: const Text('Open Gantt'),
                                    ),
                                  TextButton.icon(
                                    onPressed: () => _openCalendar(metadata),
                                    icon: const Icon(
                                      Icons.calendar_month_outlined,
                                    ),
                                    label: const Text('Open calendar'),
                                  ),
                                  if (metadata['fields'] is List &&
                                      (metadata['fields'] as List)
                                          .whereType<Map>()
                                          .any(
                                            (field) => field['type'] == 'enum',
                                          ))
                                    TextButton.icon(
                                      key: const ValueKey('open-kanban-view'),
                                      onPressed: () => _openKanban(metadata),
                                      icon: const Icon(
                                        Icons.view_kanban_outlined,
                                      ),
                                      label: const Text('Open Kanban'),
                                    ),
                                  if (metadata['hierarchy'] != null)
                                    TextButton.icon(
                                      key: const ValueKey('open-tree-view'),
                                      onPressed: () => _openTree(metadata),
                                      icon: const Icon(
                                        Icons.account_tree_outlined,
                                      ),
                                      label: const Text('Open tree'),
                                    ),
                                ],
                              ],
                            ),
                          ],
                        ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        VentioText(
                          'native.ui.reports',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        FilledButton.icon(
                          key: const ValueKey('extension-add-report'),
                          onPressed: _busy || _docTypes.isEmpty
                              ? null
                              : _addReport,
                          icon: const Icon(Icons.add),
                          label: const VentioText('native.ui.add_report'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (extension.reportDefinitions.isEmpty)
                      BuilderStateCard(
                        icon: Icons.summarize_outlined,
                        title: context.ventioText('native.ui.no_reports_yet'),
                        body: context.ventioText(
                          'native.ui.reports_are_saved_as_bounded_package_metadata_and_host_permissions_are_rechecked',
                        ),
                      )
                    else
                      for (final report in extension.reportDefinitions)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.summarize_outlined),
                            title: Text(
                              context.extensionMetadataText(
                                report['labelKey'] as String,
                                report['label'] as String,
                              ),
                            ),
                            subtitle: Text(
                              '${report['id']} · ${report['docType']}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Run local report',
                              onPressed: _busy
                                  ? null
                                  : () => _runLocalReport(report),
                              icon: const Icon(Icons.play_arrow),
                            ),
                          ),
                        ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('stage088-build-dashboard'),
                          onPressed: _busy ? null : _manageDashboardLayout,
                          icon: const Icon(Icons.dashboard_customize_outlined),
                          label: const Text('Build analytics dashboard'),
                        ),
                        TextButton.icon(
                          key: const ValueKey('stage088-open-dashboard'),
                          onPressed: _busy ? null : _openDashboardLayout,
                          icon: const Icon(Icons.dashboard_outlined),
                          label: const Text('Open dashboard'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Text(
                          'Workflows',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        FilledButton.icon(
                          key: const ValueKey('open-workflow-builder'),
                          onPressed: _busy ? null : _openWorkflowBuilder,
                          icon: const Icon(Icons.account_tree_outlined),
                          label: const Text('Build workflow'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        VentioText(
                          'native.ui.print_formats',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        FilledButton.icon(
                          onPressed: _busy || _docTypes.isEmpty
                              ? null
                              : _addPrintFormat,
                          icon: const Icon(Icons.print_outlined),
                          label: const VentioText('native.ui.add_print_format'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('stage091-manage-templates'),
                          onPressed: _busy || _docTypes.isEmpty
                              ? null
                              : _managePrintTemplateState,
                          icon: const Icon(Icons.copy_all_outlined),
                          label: const Text('Manage templates'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (extension.printFormatDefinitions.isEmpty)
                      BuilderStateCard(
                        icon: Icons.print_disabled_outlined,
                        title: context.ventioText(
                          'native.ui.no_print_formats_yet',
                        ),
                        body: context.ventioText(
                          'native.ui.print_formats_use_authorized_record_fields',
                        ),
                      )
                    else
                      for (final format in extension.printFormatDefinitions)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.print_outlined),
                            title: Text(
                              context.extensionMetadataText(
                                format['labelKey'] as String,
                                format['label'] as String,
                              ),
                            ),
                            subtitle: Text(
                              '${format['id']} · ${format['docType']} · ${format['pageSize']} · ${format['orientation']}',
                            ),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: 'Edit print layout',
                                  onPressed: _busy
                                      ? null
                                      : () => _editPrintFormat(
                                          Map<String, dynamic>.from(format),
                                        ),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  key: ValueKey(
                                    'stage091-publish:${format['id']}',
                                  ),
                                  tooltip:
                                      extension.state == ExtensionState.draft
                                      ? 'Publish reusable template to draft package'
                                      : 'Create an editable package draft to publish this template',
                                  onPressed:
                                      _busy ||
                                          extension.state !=
                                              ExtensionState.draft
                                      ? null
                                      : () => _publishPrintFormatAsTemplate(
                                          Map<String, dynamic>.from(format),
                                        ),
                                  icon: const Icon(Icons.library_add_outlined),
                                ),
                              ],
                            ),
                          ),
                        ),
                    const SizedBox(height: 20),
                    _permissionsCard(_docTypes),
                    const SizedBox(height: 20),
                    _lifecycleCard(extension),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _extensionHeader(LocalExtension extension) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  context.extensionMetadataText(
                    builderExtensionMessageKey(extension.moduleId, 'name'),
                    extension.displayName,
                  ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                BuilderStatusPill(
                  label: switch (extension.state) {
                    ExtensionState.draft => context.ventioText(
                      'native.ui.application_status_draft',
                    ),
                    ExtensionState.active => context.ventioText(
                      'native.ui.application_status_active',
                    ),
                    ExtensionState.disabled => context.ventioText(
                      'native.ui.application_status_disabled',
                    ),
                  },
                ),
                BuilderStatusPill(
                  label: context.ventioText('native.ui.local_only'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              extension.description.isEmpty
                  ? context.ventioText('native.ui.no_description')
                  : context.extensionMetadataText(
                      builderExtensionMessageKey(
                        extension.moduleId,
                        'description',
                      ),
                      extension.description,
                    ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                BuilderMetadataText(
                  label: context.ventioText('native.ui.module_id'),
                  value: extension.moduleId,
                ),
                BuilderMetadataText(
                  label: context.ventioText('native.ui.version'),
                  value: extension.version,
                ),
                BuilderMetadataText(
                  label: context.ventioText('native.ui.dependencies'),
                  value: extension.dependencies.isEmpty
                      ? 'None'
                      : extension.dependencies.entries
                            .map(
                              (entry) => builderDependencyVersionRange(entry),
                            )
                            .join(', '),
                ),
                BuilderMetadataText(
                  label: context.ventioText('native.ui.updated'),
                  value: extension.updatedAtUtc
                      .toLocal()
                      .toString()
                      .split('.')
                      .first,
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _busy ? null : _editExtension,
                icon: const Icon(Icons.edit_outlined),
                label: const VentioText('native.ui.edit_extension_details'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rollbackCard(LocalExtensionRollbackPreview preview) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VentioText(
            'native.ui.local_update_rollback',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          VentioText(
            'native.ui.local_recovery_point_created',
            params: {
              'value1': preview.recoveryPoint.fromVersion,
              'value2': preview.recoveryPoint.toVersion,
              'value3': preview.recoveryPoint.createdAtUtc.toLocal(),
            },
          ),
          const SizedBox(height: 8),
          if (preview.canRollback)
            const VentioText('native.ui.local_no_records_schema_history')
          else
            const VentioText('native.ui.local_rollback_is_blocked_because'),
          if (preview.blockingReasons.isNotEmpty)
            for (final reason in preview.blockingReasons)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(reason),
              ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              onPressed: preview.canRollback && !_busy ? _rollbackUpdate : null,
              icon: const Icon(Icons.history),
              label: const VentioText('native.ui.local_restore_prior_version'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _versionHistoryCard(LocalExtension extension) {
    final draft = extension.state == ExtensionState.draft;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                VentioText(
                  'native.ui.version_history',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                FilledButton.icon(
                  onPressed: _busy || !draft || _docTypes.isEmpty
                      ? null
                      : _releaseVersion,
                  icon: const Icon(Icons.lock_outline),
                  label: const VentioText('native.ui.release_version'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              draft
                  ? context.ventioText(
                      'native.ui.editable_draft_version',
                      params: {'version': extension.version},
                    )
                  : context.ventioText(
                      'native.ui.installed_local_version',
                      params: {'version': extension.version},
                    ),
            ),
            const SizedBox(height: 12),
            if (_versions.isEmpty)
              const VentioText('native.ui.no_released_versions')
            else
              for (final release in _versions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.verified_outlined),
                  title: Text(release.releaseId),
                  subtitle: SelectableText(
                    context.ventioText(
                      'native.ui.local_sha_256',
                      params: {'value1': release.contentSha256},
                    ),
                  ),
                  trailing: const BuilderStatusPill(label: 'RELEASED · LOCAL'),
                ),
          ],
        ),
      ),
    );
  }

  Widget _dependencyPreviewCard(LocalDependencyPreview preview) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VentioText(
              'native.ui.dependency_preview',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (preview.canActivate) ...[
              const VentioText('native.ui.dependency_preview_ready'),
              const SizedBox(height: 8),
              SelectableText(preview.activationOrder.join(' → ')),
            ] else ...[
              const VentioText('native.ui.dependency_preview_blocked'),
              const SizedBox(height: 8),
              for (final issue in preview.issues)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.error_outline),
                  title: Text(issue.code),
                  subtitle: Text(issue.message),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _permissionsCard(List<Map<String, dynamic>> definitions) {
    final permissions = <String>{};
    for (final metadata in definitions) {
      final raw = metadata['permissions'];
      if (raw is Map) permissions.addAll(raw.values.whereType<String>());
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VentioText(
              'native.ui.permissions_and_operations',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const VentioText(
              'native.ui.the_extension_declares_read_create_and_update_permission_keys_it_cannot',
            ),
            const SizedBox(height: 12),
            if (permissions.isEmpty)
              const VentioText(
                'native.ui.add_a_doctype_to_define_permission_keys',
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final permission in permissions)
                    Chip(
                      avatar: const Icon(Icons.key_outlined, size: 16),
                      label: Text(permission),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _customizationsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              const VentioText(
                'native.ui.local_customization_overlays',
                style: TextStyle(fontSize: 20),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _importCustomization,
                    icon: const Icon(Icons.file_download_outlined),
                    label: const VentioText('native.ui.local_import_overlay'),
                  ),
                  if (_customizations.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _rebaseCustomizations,
                      icon: const Icon(Icons.sync_alt),
                      label: const VentioText(
                        'native.ui.local_rebase_overlays',
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          const VentioText('native.ui.local_overlays_add_permitted_fields'),
          if (_customizations.isEmpty)
            const ListTile(
              leading: Icon(Icons.layers_outlined),
              title: VentioText('native.ui.local_no_customization_overlays'),
            )
          else
            for (final entry in _customizations)
              SwitchListTile(
                value: entry.enabled,
                onChanged: _busy
                    ? null
                    : (enabled) => _setCustomizationEnabled(entry, enabled),
                title: Text(
                  '${entry.package.overlay.docType} · ${entry.customizationId.substring(0, 12)}',
                ),
                subtitle: VentioText(
                  'native.ui.local_custom_fields',
                  params: {
                    'value1':
                        (entry.package.overlay.json['fields'] as List).length,
                    'value2': entry.enabled ? 'Enabled' : 'Disabled',
                  },
                ),
                secondary: IconButton(
                  tooltip: context.ventioText(
                    'native.ui.local_export_customization_package',
                  ),
                  onPressed: () => _copyCustomization(entry),
                  icon: const Icon(Icons.copy_outlined),
                ),
              ),
        ],
      ),
    ),
  );

  Widget _applicationReadyCard(LocalExtension extension) {
    final active = extension.state == ExtensionState.active;
    final readable = _docTypes
        .where((metadata) {
          final operations = metadata['operations'];
          return operations is List && operations.contains('read');
        })
        .toList(growable: false);
    final ready =
        _docTypes.isNotEmpty && (_dependencyPreview?.canActivate ?? true);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.ventioText(
                active
                    ? 'native.ui.application_ready_active_title'
                    : 'native.ui.application_ready_draft_title',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.ventioText(
                active
                    ? 'native.ui.application_ready_active_body'
                    : _docTypes.isEmpty
                    ? 'native.ui.application_ready_empty_body'
                    : ready
                    ? 'native.ui.application_ready_activate_body'
                    : 'native.ui.application_ready_dependencies_body',
              ),
            ),
            const SizedBox(height: 12),
            if (active)
              for (final metadata in readable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _openPreview(metadata, previewOnly: false),
                    icon: const Icon(Icons.open_in_new),
                    label: Text(
                      context.ventioText(
                        'native.ui.application_open_doctype',
                        params: {
                          'label': '${metadata['label'] ?? metadata['name']}',
                        },
                      ),
                    ),
                  ),
                )
            else if (_docTypes.isEmpty)
              FilledButton.icon(
                onPressed: _busy ? null : () => _addDocType(),
                icon: const Icon(Icons.add),
                label: const VentioText(
                  'native.ui.application_add_first_doctype',
                ),
              )
            else
              FilledButton.icon(
                onPressed: _busy || !ready ? null : _changeState,
                icon: const Icon(Icons.play_arrow),
                label: const VentioText('native.ui.application_activate'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _lifecycleCard(LocalExtension extension) {
    final active = extension.state == ExtensionState.active;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 540,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VentioText(
                    'native.ui.device_lifecycle',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    context.ventioText(
                      active
                          ? 'native.ui.application_lifecycle_active_body'
                          : 'native.ui.application_lifecycle_draft_body',
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _remove,
                  icon: const Icon(Icons.delete_outline),
                  label: const VentioText('native.ui.local_uninstall'),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _changeState,
                  icon: Icon(
                    active ? Icons.pause_circle_outline : Icons.play_arrow,
                  ),
                  label: Text(
                    context.ventioText(
                      active
                          ? 'native.ui.application_disable_on_device'
                          : 'native.ui.application_activate_on_device',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportFilterDialog extends StatefulWidget {
  const _ReportFilterDialog({
    required this.report,
    required this.source,
    required this.parseDecimalFilter,
  });

  final ReportDefinition report;
  final DocTypeDefinition source;
  final Object? Function(String value, int? scale) parseDecimalFilter;

  @override
  State<_ReportFilterDialog> createState() => _ReportFilterDialogState();
}

class _ReportFilterDialogState extends State<_ReportFilterDialog> {
  late final Map<String, TextEditingController> _controllers = {
    for (final name in widget.report.filterFields)
      name: TextEditingController(),
  };

  String? _error;

  Map<String, dynamic> get _fields => {
    for (final field in widget.source.fields) field.name: field,
  };

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final fields = _fields;
    final values = <String, Object?>{};
    for (final name in widget.report.filterFields) {
      final raw = _controllers[name]!.text.trim();
      if (raw.isEmpty) continue;
      final field = fields[name];
      Object? value = raw;
      switch (field?.type) {
        case 'integer':
          value = int.tryParse(raw);
          break;
        case 'decimal':
          value = widget.parseDecimalFilter(raw, field?.precision);
          break;
        case 'boolean':
          value = raw == 'true'
              ? true
              : raw == 'false'
              ? false
              : null;
          break;
      }
      if (value == null) {
        setState(() => _error = 'Enter a valid value for $name.');
        return;
      }
      values[name] = value;
    }
    Navigator.pop<Map<String, Object?>>(
      context,
      Map<String, Object?>.unmodifiable(values),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = _fields;
    return AlertDialog(
      title: const Text('Report filters'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final name in widget.report.filterFields)
            TextField(
              key: ValueKey('report.filter.$name'),
              controller: _controllers[name],
              decoration: InputDecoration(
                labelText: fields[name]?.label ?? name,
              ),
              keyboardType: switch (fields[name]?.type) {
                'integer' => TextInputType.number,
                'decimal' => const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                _ => TextInputType.text,
              },
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('report.filters.apply'),
          onPressed: _submit,
          child: const Text('Run report'),
        ),
      ],
    );
  }
}
