import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../application_runtime/runtime_presentation_support.dart'
    show RuntimeLocalOnlyNotice, runtimeDisplayValue;
import '../application_runtime/stage094_analytics_runtime.dart';
import '../platform/applications/local_sample_report_service.dart';
import '../platform/localization/app_localization.dart';
import 'builder_support.dart';

class BuilderExtensionFormValues {
  const BuilderExtensionFormValues({
    required this.moduleId,
    required this.displayName,
    required this.description,
    required this.version,
    required this.dependencies,
  });

  final String moduleId;
  final String displayName;
  final String description;
  final String version;
  final Map<String, String> dependencies;
}

/// One safe row projected from the S083 detail result shape.
class BuilderReportDetailRow {
  const BuilderReportDetailRow({required this.recordId, required this.values});

  final String recordId;
  final Map<String, Object?> values;
}

/// Projects the one authorized S083 result shape to its matching definition.
/// Detail fields are rechecked against source and current field permissions;
/// summary groups are restricted to the definition's aggregate IDs.
class BuilderReportResultProjection {
  const BuilderReportResultProjection._({
    required this.rows,
    required this.groups,
    required this.appliedFilters,
    required this.analyticsResult,
  });

  static const int maximumRows = 1000;
  static const int maximumFields = 32;

  final List<BuilderReportDetailRow> rows;
  final List<LocalSampleReportGroup> groups;
  final Map<String, Object?> appliedFilters;
  final Stage094AnalyticsResult? analyticsResult;

  static BuilderReportResultProjection project({
    required String moduleId,
    required ReportDefinition report,
    required LocalSampleReportResult result,
    required Set<String> sourceScalarFields,
    required Set<String> permittedFields,
  }) {
    if (result.moduleId != moduleId ||
        result.reportId != report.id ||
        result.rowCount < 0 ||
        result.rowCount > maximumRows ||
        report.filterFields.any(
          (field) =>
              !sourceScalarFields.contains(field) ||
              !permittedFields.contains(field),
        ) ||
        result.appliedFilters.keys.any(
          (field) => !report.filterFields.contains(field),
        ) ||
        result.appliedFilters.values.any(
          (value) => !_isSupportedFilterValue(value),
        )) {
      throw const FormatException(
        'The report result does not match its definition.',
      );
    }
    final analyticsResult = result.analyticsResult;
    if ((report.analytics == null) != (analyticsResult == null) ||
        (analyticsResult != null &&
            (!analyticsResult.matchesRun(
                  moduleId: moduleId,
                  packageVersion: result.packageVersion,
                  reportId: report.id,
                  appliedFilters: result.appliedFilters,
                ) ||
                canonicalJson(analyticsResult.definition.toJson()) !=
                    canonicalJson(report.analytics!.toJson()) ||
                {
                  if (report.analytics!.rowField != null)
                    report.analytics!.rowField!,
                  if (report.analytics!.columnField != null)
                    report.analytics!.columnField!,
                }.any(
                  (field) =>
                      !sourceScalarFields.contains(field) ||
                      !permittedFields.contains(field),
                )))) {
      throw const FormatException(
        'The analytics result does not match its report context.',
      );
    }

    if (report.reportType == 'detail') {
      final detailFields = report.detailFields;
      if (detailFields.isEmpty ||
          detailFields.length > maximumFields ||
          detailFields.toSet().length != detailFields.length ||
          detailFields.any((field) => field.trim().isEmpty) ||
          detailFields.any(
            (field) =>
                !sourceScalarFields.contains(field) ||
                !permittedFields.contains(field),
          ) ||
          report.aggregates.isNotEmpty ||
          report.groupBy != null ||
          (report.sortBy != null && !detailFields.contains(report.sortBy)) ||
          result.groups.isNotEmpty ||
          result.rows.length != result.rowCount ||
          result.rows.length > maximumRows) {
        throw const FormatException(
          'The detail report shape is not supported.',
        );
      }

      final allowedFields = detailFields
          .where(permittedFields.contains)
          .toSet();
      final calculatedColumnsById = {
        for (final column in report.calculatedColumns) column.id: column,
      };
      if (calculatedColumnsById.length != report.calculatedColumns.length) {
        throw const FormatException(
          'The detail report calculated columns are invalid.',
        );
      }
      final recordIds = <String>{};
      final projectedRows = <BuilderReportDetailRow>[];
      for (final row in result.rows) {
        if (row.recordId.isEmpty || !recordIds.add(row.recordId)) {
          throw const FormatException(
            'The detail report row identity is invalid.',
          );
        }
        if (row.values.keys.any(
          (field) =>
              !allowedFields.contains(field) &&
              !calculatedColumnsById.containsKey(field),
        )) {
          throw const FormatException(
            'The detail result contains an undeclared or restricted field.',
          );
        }
        if (detailFields.any((field) => !row.values.containsKey(field)) ||
            calculatedColumnsById.keys.any(
              (field) => !row.values.containsKey(field),
            )) {
          throw const FormatException(
            'The detail result is missing a declared field.',
          );
        }
        for (final value in row.values.values) {
          if (!_isSupportedResultValue(value)) {
            throw const FormatException('The detail report value is invalid.');
          }
        }
        for (final column in calculatedColumnsById.values) {
          final value = row.values[column.id];
          if (value is! num || !value.isFinite) {
            throw const FormatException(
              'A calculated detail value is invalid.',
            );
          }
          try {
            ExactDecimal.toScaledInteger(value, column.resultScale);
          } on FormatException {
            throw const FormatException(
              'A calculated detail value has invalid precision.',
            );
          }
        }
        projectedRows.add(
          BuilderReportDetailRow(
            recordId: row.recordId,
            values: Map.unmodifiable(row.values),
          ),
        );
      }
      return BuilderReportResultProjection._(
        rows: List.unmodifiable(projectedRows),
        groups: const [],
        appliedFilters: Map.unmodifiable(result.appliedFilters),
        analyticsResult: null,
      );
    }

    if (report.reportType != 'summary' ||
        report.detailFields.isNotEmpty ||
        report.aggregates.isEmpty ||
        report.aggregates.length > ReportDefinition.maxAggregates ||
        result.rows.isNotEmpty ||
        result.groups.length > maximumRows) {
      throw const FormatException('The summary report shape is not supported.');
    }
    final aggregateIds = report.aggregates
        .map((aggregate) => aggregate.id)
        .toSet();
    if (aggregateIds.length != report.aggregates.length) {
      throw const FormatException(
        'The summary aggregate identities are invalid.',
      );
    }
    final summaryFields = <String>{
      if (report.groupBy != null) report.groupBy!,
      for (final aggregate in report.aggregates)
        if (aggregate.field != null) aggregate.field!,
    };
    if (summaryFields.any(
      (field) =>
          !sourceScalarFields.contains(field) ||
          !permittedFields.contains(field),
    )) {
      throw const FormatException(
        'The summary binds an unavailable source field.',
      );
    }
    final projectedGroups = <LocalSampleReportGroup>[];
    for (final group in result.groups) {
      if (group.aggregates.keys.toSet().length != aggregateIds.length ||
          !group.aggregates.keys.toSet().containsAll(aggregateIds) ||
          !_isSupportedResultValue(group.key) ||
          group.aggregates.values.any(
            (value) => !_isSupportedResultValue(value),
          )) {
        throw const FormatException('The summary result group is invalid.');
      }
      projectedGroups.add(
        LocalSampleReportGroup(
          key: group.key,
          aggregates: Map.unmodifiable(group.aggregates),
        ),
      );
    }
    return BuilderReportResultProjection._(
      rows: const [],
      groups: List.unmodifiable(projectedGroups),
      appliedFilters: Map.unmodifiable(result.appliedFilters),
      analyticsResult: analyticsResult,
    );
  }

  static bool _isSupportedFilterValue(Object? value) =>
      value is String ||
      value is bool ||
      value is int ||
      value is double && value.isFinite;

  static bool _isSupportedResultValue(Object? value) =>
      value == null ||
      value is String ||
      value is bool ||
      value is int ||
      value is BigInt ||
      value is AggregateDecimal ||
      value is MoneyAmount ||
      value is DateTime ||
      value is double && value.isFinite;
}

class BuilderReportBuilderDialog extends StatefulWidget {
  const BuilderReportBuilderDialog({
    super.key,
    required this.moduleId,
    required this.docTypes,
    this.usedIds = const {},
  });

  final String moduleId;
  final List<Map<String, dynamic>> docTypes;
  final Set<String> usedIds;

  @override
  State<BuilderReportBuilderDialog> createState() =>
      _ReportBuilderDialogState();
}

// Creation-only suggestions. Manual IDs and existing identifiers remain intact.
String _suggestBuilderId(
  String label, {
  String separator = '_',
  String fallback = 'item',
  Set<String> used = const {},
}) {
  final words = RegExp(r'[a-z0-9]+').allMatches(label.toLowerCase())
      .map((word) => word.group(0)!).toList();
  var result = words.isEmpty ? fallback : words.join(separator);
  if (!RegExp(r'^[a-z]').hasMatch(result)) result = 'item$separator$result';
  if (result.length > 64) result = result.substring(0, 64);
  result = result.replaceFirst(RegExp(r'[_.-]+$'), '');
  var candidate = result;
  var suffix = 2;
  while (used.any((id) => id.toLowerCase() == candidate.toLowerCase())) {
    final tail = '${separator}$suffix';
    final head = result
        .substring(0, (64 - tail.length).clamp(1, result.length).toInt())
        .replaceFirst(RegExp('${RegExp.escape(separator)}+\$'), '');
    candidate = '$head$tail';
    suffix++;
  }
  return candidate;
}

String suggestApplicationModuleId(
  String label, {
  Iterable<String> usedIds = const [],
}) {
  final slug = _suggestBuilderId(
    label,
    separator: '.',
    fallback: 'application',
  );
  const prefix = 'com.example.';
  final base = '$prefix$slug';
  final used = usedIds.map((id) => id.toLowerCase()).toSet();
  var candidate = base;
  var suffix = 2;
  while (used.contains(candidate.toLowerCase())) {
    final tail = '.$suffix';
    final availableSlugLength = 128 - prefix.length - tail.length;
    final shortenedSlug = slug
        .substring(0, slug.length.clamp(1, availableSlugLength).toInt())
        .replaceFirst(RegExp(r'\.+$'), '');
    candidate = '$prefix$shortenedSlug$tail';
    suffix++;
  }
  return candidate;
}

class _ReportBuilderDialogState extends State<BuilderReportBuilderDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _idCustomized = false;
  final _id = TextEditingController();
  final _label = TextEditingController();
  String? _docType;
  String? _filter;
  String? _group;
  String? _chartType;
  String _chartAggregateId = 'row_count';
  final Set<String> _sumFields = {};
  String? _analyticsKind;
  String? _analyticsRowField;
  String? _analyticsColumnField;
  String? _analyticsMeasureId = 'row_count';
  String? _analyticsNumeratorId = 'row_count';
  String? _analyticsDenominatorId;
  final _analyticsPeriods = TextEditingController();
  String _reportType = 'summary';
  final Set<String> _selectedDetailFields = {};
  String? _detailFieldsError;
  String? _summaryFieldsError;

  static const int _maximumDetailFields = ReportDefinition.maxDetailFields;
  static const int _maximumSummaryAggregates = 8;
  static const int _maximumSummarySumFields = _maximumSummaryAggregates - 1;

  @override
  void initState() {
    super.initState();
    _docType = widget.docTypes.first['name'] as String;
  }

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    _analyticsPeriods.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _fields =>
      ((widget.docTypes.firstWhere((type) => type['name'] == _docType)['fields']
                  as List)
              .cast<Map<String, dynamic>>())
          .where((field) => field['type'] != 'table')
          .toList();

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_chartType != null && _group == null) {
      setState(
        () => _summaryFieldsError = 'Choose a group field for the chart.',
      );
      return;
    }
    if (_reportType == 'detail' && _selectedDetailFields.isEmpty) {
      setState(() => _detailFieldsError = 'Choose at least one detail field.');
      return;
    }
    final analytics = _analyticsMetadata();
    if (_analyticsKind != null && analytics == null) return;
    final id = _id.text.trim();
    final slug = widget.moduleId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    final key = 'extension.$slug.report.$id';
    final selectedSumFields = _fields
        .where((field) => _sumFields.contains(field['name']))
        .toList(growable: false);
    final aggregates = _reportType == 'summary'
        ? <Map<String, dynamic>>[
            {
              'id': 'row_count',
              'operation': 'count',
              'label': 'Count',
              'labelKey': '$key.row_count',
            },
            for (var index = 0; index < selectedSumFields.length; index++)
              {
                'id': 'sum_${index + 1}',
                'operation': 'sum',
                'field': selectedSumFields[index]['name'],
                'label': 'Total ${selectedSumFields[index]['label']}',
                'labelKey': '$key.sum_${index + 1}',
              },
          ]
        : <Map<String, dynamic>>[];
    final charts = _chartType == null
        ? <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[
            {
              'schemaVersion': 1,
              'id': 'chart',
              'aggregateId': _chartAggregateId,
              'type': _chartType,
              'title': _label.text.trim(),
              'titleKey': '$key.chart',
              'maximumPoints': 100,
            },
          ];
    final detailFields = _reportType == 'detail'
        ? _fields
              .map((field) => field['name'] as String)
              .where(_selectedDetailFields.contains)
              .toList(growable: false)
        : <String>[];
    Navigator.pop(context, <String, dynamic>{
      'id': id,
      'docType': _docType,
      'label': _label.text.trim(),
      'labelKey': key,
      'schemaVersion': ReportDefinition.currentSchemaVersion,
      'reportType': _reportType,
      'detailFields': detailFields,
      if (_filter != null) 'filters': [_filter!],
      if (_reportType == 'summary' && _group != null) 'groupBy': _group,
      if (_reportType == 'summary' && selectedSumFields.isNotEmpty)
        'sortBy': 'sum_1',
      'descending': true,
      'aggregates': aggregates,
      'analytics': ?analytics,
      if (charts.isNotEmpty) 'charts': charts,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.create_report'),
    content: SizedBox(
      width: 520,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _id,
                onChanged: (_) => _idCustomized = true,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.report_id'),
                ),
                validator: (value) =>
                    widget.usedIds.any(
                          (id) => id.toLowerCase() == value?.trim().toLowerCase(),
                        )
                    ? context.ventioText('native.ui.report_id_in_use')
                    : RegExp(
                      r'^[a-z][a-z0-9_]{0,63}$',
                    ).hasMatch(value?.trim() ?? '')
                    ? null
                    : context.ventioText('native.ui.enter_valid_report_id'),
              ),
              TextFormField(
                controller: _label,
                onChanged: (value) {
                  if (!_idCustomized) {
                    _id.text = _suggestBuilderId(
                      value,
                      fallback: 'report',
                      used: widget.usedIds,
                    );
                  }
                },
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.report_label'),
                ),
                validator: (value) => (value?.trim().isNotEmpty ?? false)
                    ? null
                    : context.ventioText('native.ui.enter_report_label'),
              ),
              DropdownButtonFormField<String>(
                initialValue: _docType,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.source_doctype'),
                ),
                items: widget.docTypes
                    .map(
                      (type) => DropdownMenuItem(
                        value: type['name'] as String,
                        child: Text(type['label'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _docType = value;
                  _filter = null;
                  _group = null;
                  _sumFields.clear();
                  _summaryFieldsError = null;
                  _selectedDetailFields.clear();
                  _detailFieldsError = null;
                }),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('reportType'),
                initialValue: _reportType,
                decoration: const InputDecoration(labelText: 'Report type'),
                items: const [
                  DropdownMenuItem(value: 'detail', child: Text('Detail rows')),
                  DropdownMenuItem(value: 'summary', child: Text('Summary')),
                ],
                onChanged: (value) => setState(() {
                  _reportType = value ?? 'summary';
                  _detailFieldsError = null;
                }),
              ),
              _fieldDropdown(
                'native.ui.report_filter_field',
                _filter,
                (value) => _filter = value,
                nullable: true,
              ),
              if (_reportType == 'summary') ...[
                _fieldDropdown(
                  'native.ui.group_by_field',
                  _group,
                  (value) => setState(() {
                    _group = value;
                    if (value == null) _chartType = null;
                    _summaryFieldsError = null;
                  }),
                  nullable: true,
                ),
                _summarySumFieldPicker(),
                _chartPicker(),
                _analyticsPicker(),
              ],
              if (_reportType == 'detail') _detailFieldPicker(),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.save_report'),
      ),
    ],
  );

  Widget _fieldDropdown(
    String key,
    String? value,
    ValueChanged<String?> update, {
    bool numericOnly = false,
    bool nullable = false,
  }) {
    final fields = _fields
        .where(
          (field) =>
              field['type'] != 'currency' &&
              (!numericOnly ||
                  const {'integer', 'decimal'}.contains(field['type'])),
        )
        .toList();
    return DropdownButtonFormField<String>(
      key: ValueKey('field.$key'),
      initialValue: value,
      decoration: InputDecoration(labelText: context.ventioText(key)),
      items: [
        if (nullable)
          DropdownMenuItem<String>(
            value: null,
            child: Text(context.ventioText('native.ui.none')),
          ),
        ...fields.map(
          (field) => DropdownMenuItem(
            value: field['name'] as String,
            child: Text(field['label'] as String),
          ),
        ),
      ],
      onChanged: update,
    );
  }

  List<String> get _availableAnalyticsAggregateIds => [
    'row_count',
    for (var index = 0; index < _sumFields.length; index++) 'sum_${index + 1}',
  ];

  Map<String, Object?>? _analyticsMetadata() {
    final kind = _analyticsKind;
    if (kind == null) return null;
    final aggregateIds = _availableAnalyticsAggregateIds;
    String? measure(String? value) =>
        value != null && aggregateIds.contains(value) ? value : null;
    final Map<String, Object?> metadata;
    switch (kind) {
      case 'pivot':
        if (_analyticsRowField == null ||
            _analyticsColumnField == null ||
            _analyticsRowField == _analyticsColumnField ||
            measure(_analyticsMeasureId) == null) {
          setState(
            () => _summaryFieldsError =
                'Choose two distinct dimensions and a report aggregate for the pivot.',
          );
          return null;
        }
        metadata = {
          'schemaVersion': 1,
          'kind': kind,
          'rowField': _analyticsRowField,
          'columnField': _analyticsColumnField,
          'measureId': _analyticsMeasureId,
          'outputScale': 2,
        };
        break;
      case 'periodComparison':
      case 'trend':
        final periods = _analyticsPeriods.text
            .split(',')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList(growable: false);
        final periodsInvalid = kind == 'periodComparison'
            ? periods.length != 2
            : periods.length < 2 || periods.length > 120;
        if (_analyticsColumnField == null ||
            measure(_analyticsMeasureId) == null ||
            periodsInvalid ||
            periods.toSet().length != periods.length ||
            periods.any((value) => value.length > 64)) {
          setState(
            () => _summaryFieldsError =
                'Choose a readable period field, an aggregate, and 2–120 unique period keys.',
          );
          return null;
        }
        metadata = {
          'schemaVersion': 1,
          'kind': kind,
          'columnField': _analyticsColumnField,
          'measureId': _analyticsMeasureId,
          'periods': periods,
          'outputScale': 2,
        };
        break;
      case 'ratio':
        if (measure(_analyticsNumeratorId) == null ||
            measure(_analyticsDenominatorId) == null ||
            _analyticsNumeratorId == _analyticsDenominatorId) {
          setState(
            () => _summaryFieldsError =
                'Choose two different report aggregates for the ratio.',
          );
          return null;
        }
        metadata = {
          'schemaVersion': 1,
          'kind': kind,
          if (_analyticsRowField != null) 'rowField': _analyticsRowField,
          'numeratorAggregateId': _analyticsNumeratorId,
          'denominatorAggregateId': _analyticsDenominatorId,
          'outputScale': 2,
        };
        break;
      default:
        return null;
    }
    if (kind == 'periodComparison' || kind == 'trend') {
      final periodFieldTypes = {
        for (final field in _fields)
          if (const {'text', 'date', 'datetime'}.contains(field['type']) &&
              field['readPermission'] == null)
            field['name'] as String: field['type'] as String,
      };
      try {
        Stage094AnalyticsDefinition.fromJson(metadata).validateForReport(
          supportedDimensionFields: periodFieldTypes.keys.toSet(),
          periodLabelFields: periodFieldTypes.keys.toSet(),
          periodFieldTypes: periodFieldTypes,
          aggregateIds: aggregateIds.toSet(),
        );
      } on ContractError {
        setState(
          () => _summaryFieldsError =
              'Enter period keys that match the selected field type.',
        );
        return null;
      }
    }
    return metadata;
  }

  Widget _analyticsPicker() {
    final dimensions = _fields
        .where(
          (field) =>
              const {
                'text',
                'integer',
                'decimal',
                'boolean',
              }.contains(field['type']) &&
              field['readPermission'] == null,
        )
        .toList(growable: false);
    final periods = _fields
        .where(
          (field) =>
              const {'text', 'date', 'datetime'}.contains(field['type']) &&
              field['readPermission'] == null,
        )
        .toList(growable: false);
    final selectedPeriodFields = periods
        .where((field) => field['name'] == _analyticsColumnField)
        .toList(growable: false);
    final periodType = selectedPeriodFields.isEmpty
        ? 'text'
        : selectedPeriodFields.single['type'] as String;
    final periodHint = switch (periodType) {
      'date' => 'Use exact YYYY-MM-DD values from the selected field.',
      'datetime' => 'Use ISO 8601 values with Z or an explicit UTC offset.',
      _ => 'Use exact text values from the selected field.',
    };
    List<DropdownMenuItem<String>> groupItems(
      List<Map<String, dynamic>> fields,
    ) => fields
        .map(
          (field) => DropdownMenuItem<String>(
            value: field['name'] as String,
            child: Text(field['label'] as String),
          ),
        )
        .toList(growable: false);
    final aggregateItems = _availableAnalyticsAggregateIds
        .map((id) => DropdownMenuItem(value: id, child: Text(id)))
        .toList(growable: false);
    Widget fieldPicker(
      String key,
      String? value,
      List<Map<String, dynamic>> fields,
      ValueChanged<String?> onChanged, {
      bool nullable = false,
    }) => DropdownButtonFormField<String>(
      key: ValueKey('report.analytics.$key'),
      initialValue: value,
      decoration: InputDecoration(labelText: key),
      items: [
        if (nullable)
          const DropdownMenuItem<String>(
            value: null,
            child: Text('No row split'),
          ),
        ...groupItems(fields),
      ],
      onChanged: onChanged,
    );
    Widget aggregatePicker(
      String key,
      String? value,
      ValueChanged<String?> onChanged,
    ) => DropdownButtonFormField<String>(
      key: ValueKey('report.analytics.$key'),
      initialValue: value,
      decoration: InputDecoration(labelText: key),
      items: aggregateItems,
      onChanged: onChanged,
    );
    return Column(
      children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('report.analytics.kind'),
          initialValue: _analyticsKind,
          decoration: const InputDecoration(labelText: 'Advanced analysis'),
          items: const [
            DropdownMenuItem<String>(
              value: null,
              child: Text('No advanced analysis'),
            ),
            DropdownMenuItem(value: 'pivot', child: Text('Pivot / cross-tab')),
            DropdownMenuItem(
              value: 'periodComparison',
              child: Text('Period comparison'),
            ),
            DropdownMenuItem(value: 'ratio', child: Text('Ratio')),
            DropdownMenuItem(value: 'trend', child: Text('Trend')),
          ],
          onChanged: (value) => setState(() {
            _analyticsKind = value;
            _analyticsRowField = null;
            _analyticsColumnField = null;
            _summaryFieldsError = null;
          }),
        ),
        if (_analyticsKind == 'pivot') ...[
          fieldPicker(
            'row dimension',
            _analyticsRowField,
            dimensions,
            (value) => setState(() => _analyticsRowField = value),
          ),
          fieldPicker(
            'column dimension',
            _analyticsColumnField,
            dimensions,
            (value) => setState(() => _analyticsColumnField = value),
          ),
          aggregatePicker(
            'pivot measure',
            _analyticsMeasureId,
            (value) => setState(() => _analyticsMeasureId = value),
          ),
        ],
        if (_analyticsKind == 'periodComparison' ||
            _analyticsKind == 'trend') ...[
          fieldPicker(
            'period field',
            _analyticsColumnField,
            periods,
            (value) => setState(() => _analyticsColumnField = value),
          ),
          aggregatePicker(
            'period measure',
            _analyticsMeasureId,
            (value) => setState(() => _analyticsMeasureId = value),
          ),
          TextField(
            key: const ValueKey('report.analytics.periods'),
            controller: _analyticsPeriods,
            decoration: InputDecoration(
              labelText: 'Ordered period keys, comma separated',
              helperText: periodHint,
            ),
          ),
        ],
        if (_analyticsKind == 'ratio') ...[
          fieldPicker(
            'optional ratio row dimension',
            _analyticsRowField,
            dimensions,
            (value) => setState(() => _analyticsRowField = value),
            nullable: true,
          ),
          aggregatePicker(
            'ratio numerator',
            _analyticsNumeratorId,
            (value) => setState(() => _analyticsNumeratorId = value),
          ),
          aggregatePicker(
            'ratio denominator',
            _analyticsDenominatorId,
            (value) => setState(() => _analyticsDenominatorId = value),
          ),
        ],
        if (_summaryFieldsError != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _summaryFieldsError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }

  Widget _summarySumFieldPicker() {
    final fields = _fields
        .where((field) => const {'integer', 'decimal'}.contains(field['type']))
        .toList(growable: false);
    return InputDecorator(
      decoration: InputDecoration(
        labelText:
            'Additional sums (count plus up to $_maximumSummarySumFields)',
        errorText: _summaryFieldsError,
      ),
      child: Wrap(
        spacing: 8,
        children: [
          for (final field in fields)
            FilterChip(
              key: ValueKey('summarySum.${field['name']}'),
              label: Text(field['label'] as String),
              selected: _sumFields.contains(field['name']),
              onSelected: (selected) {
                final name = field['name'] as String;
                if (selected && _sumFields.length >= _maximumSummarySumFields) {
                  setState(
                    () => _summaryFieldsError =
                        'A summary can contain at most $_maximumSummaryAggregates aggregates.',
                  );
                  return;
                }
                setState(() {
                  if (selected) {
                    _sumFields.add(name);
                  } else {
                    _sumFields.remove(name);
                  }
                  _chartAggregateId = 'row_count';
                  _summaryFieldsError = null;
                });
              },
            ),
        ],
      ),
    );
  }

  Widget _chartPicker() => Column(
    children: [
      DropdownButtonFormField<String>(
        key: const ValueKey('report.chart.type'),
        initialValue: _chartType,
        decoration: const InputDecoration(labelText: 'Chart'),
        items: const [
          DropdownMenuItem<String>(value: null, child: Text('No chart')),
          DropdownMenuItem(value: 'bar', child: Text('Bar')),
          DropdownMenuItem(value: 'line', child: Text('Line')),
          DropdownMenuItem(value: 'pie', child: Text('Pie')),
        ],
        onChanged: (value) => setState(() => _chartType = value),
      ),
      if (_chartType != null)
        DropdownButtonFormField<String>(
          key: const ValueKey('report.chart.aggregate'),
          initialValue: _chartAggregateId,
          decoration: const InputDecoration(labelText: 'Chart value'),
          items: [
            const DropdownMenuItem(value: 'row_count', child: Text('Count')),
            for (var index = 0; index < _sumFields.length; index++)
              DropdownMenuItem(
                value: 'sum_${index + 1}',
                child: Text('Sum ${index + 1}'),
              ),
          ],
          onChanged: (value) => setState(() {
            if (value != null) _chartAggregateId = value;
          }),
        ),
    ],
  );

  Widget _detailFieldPicker() {
    final fields = _fields;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Detail fields (up to $_maximumDetailFields)',
        errorText: _detailFieldsError,
      ),
      child: Wrap(
        spacing: 8,
        children: [
          for (final field in fields)
            FilterChip(
              key: ValueKey('detailField.${field['name']}'),
              label: Text(field['label'] as String),
              selected: _selectedDetailFields.contains(field['name']),
              onSelected: (selected) {
                final name = field['name'] as String;
                if (selected &&
                    _selectedDetailFields.length >= _maximumDetailFields) {
                  setState(
                    () => _detailFieldsError =
                        'Choose no more than $_maximumDetailFields fields.',
                  );
                  return;
                }
                setState(() {
                  if (selected) {
                    _selectedDetailFields.add(name);
                  } else {
                    _selectedDetailFields.remove(name);
                  }
                  _detailFieldsError = null;
                });
              },
            ),
        ],
      ),
    );
  }
}

class BuilderPrintFormatBuilderDialog extends StatefulWidget {
  const BuilderPrintFormatBuilderDialog({
    super.key,
    required this.moduleId,
    required this.docTypes,
    this.usedIds = const {},
  });

  final String moduleId;
  final List<Map<String, dynamic>> docTypes;
  final Set<String> usedIds;

  @override
  State<BuilderPrintFormatBuilderDialog> createState() =>
      _PrintFormatBuilderDialogState();
}

class _PrintFormatBuilderDialogState
    extends State<BuilderPrintFormatBuilderDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _idCustomized = false;
  final _id = TextEditingController();
  final _label = TextEditingController();
  late String _docType;
  String _pageSize = 'a4';
  String _orientation = 'portrait';
  String? _field;
  String? _table;
  final List<Map<String, dynamic>> _blocks = [];

  Map<String, dynamic> get _selectedType =>
      widget.docTypes.firstWhere((type) => type['name'] == _docType);
  List<Map<String, dynamic>> get _fields =>
      (_selectedType['fields'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> get _scalarFields =>
      _fields.where((field) => field['type'] != 'table').toList();
  List<Map<String, dynamic>> get _tableFields =>
      _fields.where((field) => field['type'] == 'table').toList();

  @override
  void initState() {
    super.initState();
    _docType = widget.docTypes.first['name'] as String;
  }

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    super.dispose();
  }

  void _appendField() {
    final field = _field;
    if (field == null || _blocks.length >= PrintFormatDefinition.maxBlocks) {
      return;
    }
    setState(() => _blocks.add({'type': 'field', 'field': field}));
  }

  void _appendTable() {
    final tableName = _table;
    if (tableName == null ||
        _blocks.length >= PrintFormatDefinition.maxBlocks) {
      return;
    }
    final table = _tableFields.firstWhere(
      (field) => field['name'] == tableName,
    );
    final child = table['childDocType'] as Map<String, dynamic>;
    final columns = (child['fields'] as List)
        .cast<Map<String, dynamic>>()
        .where((field) => field['type'] != 'table')
        .take(PrintFormatDefinition.maxColumnsPerTable)
        .map((field) => field['name'] as String)
        .toList();
    if (columns.isEmpty) return;
    setState(
      () => _blocks.add({
        'type': 'table',
        'field': tableName,
        'columns': columns,
      }),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate() || _blocks.isEmpty) return;
    final id = _id.text.trim();
    final slug = widget.moduleId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    Navigator.pop(context, <String, dynamic>{
      'id': id,
      'docType': _docType,
      'label': _label.text.trim(),
      'labelKey': 'extension.$slug.print.$id',
      'pageSize': _pageSize,
      'orientation': _orientation,
      'blocks': _blocks,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.create_print_format'),
    content: SizedBox(
      width: 600,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _id,
                onChanged: (_) => _idCustomized = true,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.print_format_id'),
                ),
                validator: (value) =>
                    widget.usedIds.any(
                          (id) => id.toLowerCase() == value?.trim().toLowerCase(),
                        )
                    ? context.ventioText('native.ui.print_format_id_in_use')
                    : RegExp(
                      r'^[a-z][a-z0-9_]{0,63}$',
                    ).hasMatch(value?.trim() ?? '')
                    ? null
                    : context.ventioText(
                        'native.ui.enter_valid_print_format_id',
                      ),
              ),
              TextFormField(
                controller: _label,
                onChanged: (value) {
                  if (!_idCustomized) {
                    _id.text = _suggestBuilderId(
                      value,
                      fallback: 'print_format',
                      used: widget.usedIds,
                    );
                  }
                },
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.print_format_label'),
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : context.ventioText('native.ui.enter_print_format_label'),
              ),
              DropdownButtonFormField<String>(
                initialValue: _docType,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.source_doctype'),
                ),
                items: widget.docTypes
                    .map(
                      (type) => DropdownMenuItem(
                        value: type['name'] as String,
                        child: Text(type['label'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _docType = value!;
                  _field = null;
                  _table = null;
                }),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _pageSize,
                      decoration: InputDecoration(
                        labelText: context.ventioText('native.ui.page_size'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'a4',
                          child: Text(context.ventioText('native.ui.a4')),
                        ),
                        DropdownMenuItem(
                          value: 'letter',
                          child: Text(context.ventioText('native.ui.letter')),
                        ),
                      ],
                      onChanged: (value) => setState(() => _pageSize = value!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _orientation,
                      decoration: InputDecoration(
                        labelText: context.ventioText('native.ui.orientation'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'portrait',
                          child: Text(context.ventioText('native.ui.portrait')),
                        ),
                        DropdownMenuItem(
                          value: 'landscape',
                          child: Text(
                            context.ventioText('native.ui.landscape'),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _orientation = value!),
                    ),
                  ),
                ],
              ),
              if (_scalarFields.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            _scalarFields.any(
                              (field) => field['name'] == _field,
                            )
                            ? _field
                            : null,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.field_block',
                          ),
                        ),
                        items: _scalarFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field['name'] as String,
                                child: Text(field['label'] as String),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _field = value),
                      ),
                    ),
                    IconButton(
                      onPressed: _appendField,
                      icon: const Icon(Icons.add),
                      tooltip: context.ventioText('native.ui.add_field_block'),
                    ),
                  ],
                ),
              if (_tableFields.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            _tableFields.any((field) => field['name'] == _table)
                            ? _table
                            : null,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.child_table_block',
                          ),
                        ),
                        items: _tableFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field['name'] as String,
                                child: Text(field['label'] as String),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _table = value),
                      ),
                    ),
                    IconButton(
                      onPressed: _appendTable,
                      icon: const Icon(Icons.add),
                      tooltip: context.ventioText('native.ui.add_table_block'),
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _blocks.length >= PrintFormatDefinition.maxBlocks
                      ? null
                      : () =>
                            setState(() => _blocks.add({'type': 'page_break'})),
                  icon: const Icon(Icons.insert_page_break_outlined),
                  label: const VentioText('native.ui.add_page_break'),
                ),
              ),
              for (var index = 0; index < _blocks.length; index++)
                ListTile(
                  dense: true,
                  leading: Icon(
                    _blocks[index]['type'] == 'page_break'
                        ? Icons.insert_page_break_outlined
                        : _blocks[index]['type'] == 'table'
                        ? Icons.table_rows_outlined
                        : Icons.text_fields_outlined,
                  ),
                  title: Text(
                    _blocks[index]['type'] == 'page_break'
                        ? context.ventioText('native.ui.page_break')
                        : '${_blocks[index]['type'] == 'table' ? context.ventioText('native.ui.table') : context.ventioText('native.ui.field')}: ${_blocks[index]['field']}',
                  ),
                  trailing: IconButton(
                    onPressed: () => setState(() => _blocks.removeAt(index)),
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: context.ventioText('native.ui.remove_block'),
                  ),
                ),
              if (_blocks.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.ventioText('native.ui.add_print_content_block'),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.save_print_format'),
      ),
    ],
  );
}

class BuilderExtensionFormDialog extends StatefulWidget {
  const BuilderExtensionFormDialog({
    super.key,
    this.extension,
    this.availableExtensions = const [],
  });

  final LocalExtension? extension;
  final List<LocalExtension> availableExtensions;

  @override
  State<BuilderExtensionFormDialog> createState() =>
      _ExtensionFormDialogState();
}

class _ExtensionFormDialogState extends State<BuilderExtensionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _moduleId;
  bool _moduleIdCustomized = false;
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _version;
  late final Map<String, String> _dependencies;

  bool _moduleIdAlreadyUsed(String id) => widget.availableExtensions.any(
    (extension) =>
        extension.moduleId.toLowerCase() == id.toLowerCase() &&
        extension.moduleId != widget.extension?.moduleId,
  );

  String _suggestModuleId(String label) {
    final usedIds = widget.availableExtensions
        .where(
          (extension) => extension.moduleId != widget.extension?.moduleId,
        )
        .map((extension) => extension.moduleId);
    return suggestApplicationModuleId(label, usedIds: usedIds);
  }

  @override
  void initState() {
    super.initState();
    final extension = widget.extension;
    _moduleId = TextEditingController(
      text: extension?.moduleId ?? '',
    );
    _name = TextEditingController(text: extension?.displayName ?? '');
    _description = TextEditingController(text: extension?.description ?? '');
    _version = TextEditingController(text: extension?.version ?? '0.1.0');
    _dependencies = Map.of(extension?.dependencies ?? const {});
  }

  @override
  void dispose() {
    _moduleId.dispose();
    _name.dispose();
    _description.dispose();
    _version.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      BuilderExtensionFormValues(
        moduleId: _moduleId.text.trim(),
        displayName: _name.text.trim(),
        description: _description.text.trim(),
        version: _version.text.trim(),
        dependencies: Map.unmodifiable(_dependencies),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.extension != null;
    return AlertDialog(
      title: Text(
        context.ventioText(
          editing ? 'native.ui.edit_extension_details' : 'native.ui.new_extension',
        ),
      ),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _moduleId,
                  readOnly: editing,
                  onChanged: (_) => _moduleIdCustomized = true,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      editing
                          ? 'native.ui.module_id'
                          : 'native.ui.local_new_application_id',
                    ),
                    hintText: context.ventioText(
                      'native.ui.com_example_asset_register',
                    ),
                    helperText: context.ventioText(
                      'native.ui.stable_namespaced_id_it_cannot_be_changed_later',
                    ),
                  ),
                  validator: (value) {
                    if (editing) return null;
                    final id = value?.trim() ?? '';
                    if (!isValidModuleId(id) || isReservedModuleId(id)) {
                      return context.ventioText(
                        'native.ui.enter_valid_application_id',
                      );
                    }
                    return _moduleIdAlreadyUsed(id)
                        ? context.ventioText('native.ui.module_id_in_use')
                        : null;
                  },
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _name,
                  onChanged: (value) {
                    if (!editing && !_moduleIdCustomized) {
                      _moduleId.text = _suggestModuleId(value);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.display_name'),
                  ),
                  validator: (value) =>
                      builderRequiredText(value, 'Enter a name.'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.description'),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _version,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.version'),
                    helperText: context.ventioText(
                      'native.ui.semantic_version_for_example_0_1_0',
                    ),
                  ),
                  validator: (value) {
                    final raw = value?.trim() ?? '';
                    if (!RegExp(
                      r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$',
                    ).hasMatch(raw)) {
                      return context.ventioText(
                        'native.ui.enter_semantic_version',
                      );
                    }
                    final previous = widget.extension?.version;
                    if (previous != null && compareSemver(raw, previous) < 0) {
                      return context.ventioText(
                        'native.ui.version_cannot_move_backwards',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: VentioText(
                    'native.ui.dependencies',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      widget.extension?.state == ExtensionState.active
                          ? 'Disable this extension before changing dependencies.'
                          : 'Dependencies must be installed locally. Version 0.x dependencies accept patch updates only; later versions accept updates within the same major version.',
                    ),
                  ),
                ),
                if (widget.availableExtensions
                    .where(
                      (item) => item.moduleId != widget.extension?.moduleId,
                    )
                    .isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: VentioText(
                      'native.ui.create_another_extension_to_add_a_dependency',
                    ),
                  )
                else
                  for (final dependency in widget.availableExtensions.where(
                    (item) => item.moduleId != widget.extension?.moduleId,
                  ))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _dependencies.containsKey(dependency.moduleId),
                      title: Text(dependency.displayName),
                      subtitle: Text(
                        '${dependency.moduleId} · ${builderDependencyVersionRange(MapEntry(dependency.moduleId, _dependencies[dependency.moduleId] ?? dependency.version))}',
                      ),
                      onChanged:
                          widget.extension?.state == ExtensionState.active
                          ? null
                          : (selected) {
                              setState(() {
                                if (selected == true) {
                                  _dependencies[dependency.moduleId] =
                                      _dependencies[dependency.moduleId] ??
                                      dependency.version;
                                } else {
                                  _dependencies.remove(dependency.moduleId);
                                }
                              });
                            },
                    ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const VentioText('native.ui.cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(editing ? 'Save changes' : 'Create draft'),
        ),
      ],
    );
  }
}

class BuilderExtensionCard extends StatelessWidget {
  const BuilderExtensionCard({
    super.key,
    required this.extension,
    required this.onTap,
  });

  final LocalExtension extension;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: const CircleAvatar(child: Icon(Icons.extension_outlined)),
        title: Text(extension.displayName),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            context.ventioText(
              'native.ui.application_version',
              params: {
                'version': extension.version,
              },
            ),
          ),
        ),
        trailing: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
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
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class BuilderDocTypeCard extends StatelessWidget {
  const BuilderDocTypeCard({
    super.key,
    required this.metadata,
    required this.active,
    required this.onEdit,
    required this.onPreview,
    required this.onOpen,
  });

  final Map<String, dynamic> metadata;
  final bool active;
  final VoidCallback onEdit;
  final VoidCallback onPreview;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final fields = metadata['fields'] as List;
    final label = metadata['label'] as String;
    final ui = metadata['ui'];
    final pageTitle = ui is Map && ui['pageTitle'] is String
        ? ui['pageTitle'] as String
        : label;
    final pageIcon = ui is Map && ui['pageIcon'] is String
        ? ui['pageIcon'] as String
        : 'list';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(builderGeneratedPageIcon(pageIcon)),
                Text(pageTitle, style: Theme.of(context).textTheme.titleMedium),
                BuilderStatusPill(label: 'SCHEMA ${metadata['schemaVersion']}'),
                Text(
                  context.ventioText(
                    'native.ui.fields_count',
                    params: {'count': fields.length},
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.ventioText(
                'native.ui.operational_doctype',
                params: {'label': label},
              ),
            ),
            if (pageTitle != label) ...[
              const SizedBox(height: 2),
              Text(
                context.ventioText(
                  'native.ui.record_label',
                  params: {'label': label},
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in fields.take(6))
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${item['label']} · ${item['type']}'),
                  ),
                if (fields.length > 6)
                  Chip(
                    label: Text(
                      context.ventioText(
                        'native.ui.more_fields',
                        params: {'count': fields.length - 6},
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onPreview,
                  icon: const Icon(Icons.preview_outlined),
                  label: const VentioText('native.ui.preview'),
                ),
                if (active)
                  FilledButton.tonalIcon(
                    onPressed: onOpen,
                    icon: const Icon(Icons.open_in_new),
                    label: const VentioText('native.ui.open_records'),
                  ),
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const VentioText('native.ui.edit_schema'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class BuilderFieldCard extends StatelessWidget {
  const BuilderFieldCard({
    super.key,
    required this.field,
    this.isCustom = false,
    required this.onEdit,
    required this.onDelete,
    this.onMoveUp,
    this.onMoveDown,
  });

  final Map<String, dynamic> field;
  final bool isCustom;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final detail = field['type'] == 'reference'
        ? context.ventioText(
            'native.ui.related_to',
            params: {'referenceTo': field['referenceTo']},
          )
        : field['type'] == 'enum'
        ? (field['enumValues'] as List).join(', ')
        : field['type'] == 'text'
        ? context.ventioText(
            'native.ui.maximum_characters',
            params: {'maxLength': field['maxLength']},
          )
        : field['type'] as String;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.drag_indicator),
        title: Text(
          '${field['label']} · ${field['name']}'
          '${isCustom ? ' · Custom' : ''}',
        ),
        subtitle: Text(
          context.ventioText(
            'native.ui.field_card_summary',
            params: {
              'detail': detail,
              'requiredness': context.ventioText(
                field['required'] == true
                    ? 'native.ui.required'
                    : 'native.ui.optional',
              ),
            },
          ),
        ),
        trailing: Wrap(
          children: [
            if (isCustom) ...[
              IconButton(
                onPressed: onMoveUp,
                tooltip: context.ventioText('native.ui.move_custom_field_up'),
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              IconButton(
                onPressed: onMoveDown,
                tooltip: context.ventioText('native.ui.move_custom_field_down'),
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
            ],
            IconButton(
              onPressed: onEdit,
              tooltip: context.ventioText('native.ui.edit_field'),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: context.ventioText('native.ui.remove_field'),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class BuilderRecordCard extends StatelessWidget {
  const BuilderRecordCard({
    super.key,
    required this.record,
    required this.columns,
    required this.onTap,
  });

  final LocalExtensionRecord record;
  final List<FieldDefinition> columns;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = columns.isEmpty ? null : columns.first;
    final revisionLabel = switch (record.authorityState) {
      'HOST_ACCEPTED' => 'native.ui.record_revision_host_confirmed',
      'LOCAL_ONLY' => 'native.ui.record_revision_local_only',
      _ => 'native.ui.record_revision',
    };
    final revision = record.authorityState == 'HOST_ACCEPTED'
        ? record.hostRevision ?? record.revision
        : record.revision;
    final summary = (primary == null ? columns : columns.skip(1)).take(3).map((
      field,
    ) {
      return '${context.extensionMetadataText(field.labelKey, field.label)}: ${_displayValue(context, field, record.values[field.name])}';
    }).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: const CircleAvatar(child: Icon(Icons.description_outlined)),
        title: Text(
          primary == null
              ? context.ventioText(
                  'native.ui.record_id_fallback',
                  params: {'recordId': record.recordId},
                )
              : _displayValue(context, primary, record.values[primary.name]),
        ),
        subtitle: Text(
          [
            if (summary.isNotEmpty) summary.join(' · '),
            context.ventioText(revisionLabel, params: {'revision': revision}),
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class BuilderMetadataText extends StatelessWidget {
  const BuilderMetadataText({
    super.key,
    required this.label,
    required this.value,
  });
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => RichText(
    text: TextSpan(
      style: DefaultTextStyle.of(context).style,
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: value),
      ],
    ),
  );
}

class BuilderStatusPill extends StatelessWidget {
  const BuilderStatusPill({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(label, style: Theme.of(context).textTheme.labelSmall),
  );
}

class BuilderLocalOnlyNotice extends StatelessWidget {
  const BuilderLocalOnlyNotice({
    super.key,
    required this.title,
    required this.body,
    required this.icon,
  });

  final String title;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      RuntimeLocalOnlyNotice(title: title, body: body, icon: icon);
}

class BuilderStateCard extends StatelessWidget {
  const BuilderStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 30),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(body),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

String builderMessageNamespace(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

String? builderRequiredText(String? value, String error) =>
    (value == null || value.trim().isEmpty) ? error : null;

String? builderIdentifierError(String? value, RegExp pattern, String message) {
  final raw = value?.trim() ?? '';
  return pattern.hasMatch(raw) ? null : message;
}

String? builderDocTypeIdentifierError(String? value) => builderIdentifierError(
  value,
  RegExp(r'^[A-Z][A-Za-z0-9_]*$'),
  'Use an identifier such as Asset or AssetAssignment.',
);

String _displayValue(
  BuildContext context,
  FieldDefinition field,
  Object? value,
) => runtimeDisplayValue(context, field, value);

bool builderIsHostRecordReadDenial(Object error) {
  if (error is! HostPackageTransportException) return false;
  if (error.statusCode == 401 ||
      error.statusCode == 403 ||
      error.statusCode == 404) {
    return true;
  }
  return const {
    'EXTENSION_NOT_APPROVED',
    'EXTENSION_REVOKED',
    'UPGRADE_REQUIRED',
    'LOCAL_PACKAGE_DIFFERS_FROM_HOST_APPROVED_RELEASE',
    'HOST_PACKAGE_INTEGRITY_FAILED',
  }.contains(error.code);
}

String builderDependencyVersionRange(MapEntry<String, String> dependency) {
  final version = semverParts(dependency.value);
  final upperBound = version[0] == 0
      ? '0.${version[1] + 1}.0'
      : '${version[0] + 1}.0.0';
  return '>=${dependency.value}, <$upperBound';
}

final RegExp builderEnumValue = RegExp(r'^[a-z][a-z0-9_]*$');
