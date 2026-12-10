import 'contracts.dart';
import 'data_aggregation.dart';
import 'exact_decimal.dart';
import 'metadata.dart';
import 'final16/b/stage094_analytics_definition.dart';

final RegExp _reportIdentifier = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

/// One bounded aggregate in an ordinary declarative extension report.
class ReportAggregateDefinition {
  const ReportAggregateDefinition({
    required this.id,
    required this.operation,
    required this.label,
    required this.labelKey,
    this.field,
  });

  final String id;
  final String operation;
  final String? field;
  final String label;
  final String labelKey;

  factory ReportAggregateDefinition.fromJson(
    Map<String, dynamic> json,
    Map<String, FieldDefinition> fields,
  ) {
    _checkKeys(json, const {'id', 'operation', 'field', 'label', 'labelKey'});
    final id = requireString(json, 'id');
    final operation = requireString(json, 'operation');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final fieldValue = json['field'];
    if (!_reportIdentifier.hasMatch(id) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_validMessageKey(labelKey)) {
      throw const ContractError('INVALID_REPORT', 'Invalid report aggregate.');
    }
    if (operation == 'count') {
      if (fieldValue != null) {
        throw const ContractError(
          'INVALID_REPORT',
          'Count aggregates do not declare a source field.',
        );
      }
    } else if (operation == 'sum') {
      if (fieldValue is! String ||
          !fields.containsKey(fieldValue) ||
          !{'integer', 'decimal'}.contains(fields[fieldValue]!.type)) {
        throw const ContractError(
          'INVALID_REPORT',
          'A sum aggregate must reference a numeric DocType field.',
        );
      }
    } else {
      throw const ContractError(
        'INVALID_REPORT',
        'Reports support only count and sum aggregates.',
      );
    }
    return ReportAggregateDefinition(
      id: id,
      operation: operation,
      field: fieldValue as String?,
      label: label,
      labelKey: labelKey,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'operation': operation,
        if (field != null) 'field': field,
        'label': label,
        'labelKey': labelKey,
      };
}

/// A portable visualization binding owned by one installed summary report.
/// It can select only a declared numeric output; it never defines a query.
class ReportChartDefinition {
  const ReportChartDefinition({
    required this.id,
    required this.aggregateId,
    required this.type,
    required this.title,
    required this.titleKey,
    this.xAxisLabel,
    this.yAxisLabel,
    this.maximumPoints = 100,
  });

  static const int schemaVersion = 1;
  static const int maximumPointCount = 100;
  static const int maximumChartsPerReport = 8;

  final String id;
  final String aggregateId;
  final String type;
  final String title;
  final String titleKey;
  final String? xAxisLabel;
  final String? yAxisLabel;
  final int maximumPoints;

  factory ReportChartDefinition.fromJson(
    Map<String, dynamic> json, {
    required Set<String> aggregateIds,
    required String labelNamespace,
  }) {
    _checkKeys(json, const {
      'schemaVersion',
      'id',
      'aggregateId',
      'type',
      'title',
      'titleKey',
      'xAxisLabel',
      'yAxisLabel',
      'maximumPoints',
    });
    final version = json['schemaVersion'];
    final id = requireString(json, 'id');
    final aggregateId = requireString(json, 'aggregateId');
    final type = requireString(json, 'type');
    final title = requireString(json, 'title');
    final titleKey = requireString(json, 'titleKey');
    final xAxisLabel = json['xAxisLabel'];
    final yAxisLabel = json['yAxisLabel'];
    final maximumPoints = json.containsKey('maximumPoints')
        ? json['maximumPoints']
        : ReportChartDefinition.maximumPointCount;
    if (version is! int ||
        version != schemaVersion ||
        !_reportIdentifier.hasMatch(id) ||
        !aggregateIds.contains(aggregateId) ||
        !{'bar', 'line', 'pie'}.contains(type) ||
        title.trim().isEmpty ||
        title.length > 120 ||
        !_validMessageKey(titleKey) ||
        !titleKey.startsWith(labelNamespace) ||
        (xAxisLabel != null &&
            (xAxisLabel is! String || xAxisLabel.length > 80)) ||
        (yAxisLabel != null &&
            (yAxisLabel is! String || yAxisLabel.length > 80)) ||
        maximumPoints is! int ||
        maximumPoints < 1 ||
        maximumPoints > ReportChartDefinition.maximumPointCount) {
      throw const ContractError(
        'INVALID_REPORT',
        'Invalid report chart metadata.',
      );
    }
    return ReportChartDefinition(
      id: id,
      aggregateId: aggregateId,
      type: type,
      title: title,
      titleKey: titleKey,
      xAxisLabel: xAxisLabel as String?,
      yAxisLabel: yAxisLabel as String?,
      maximumPoints: maximumPoints,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'id': id,
        'aggregateId': aggregateId,
        'type': type,
        'title': title,
        'titleKey': titleKey,
        if (xAxisLabel != null) 'xAxisLabel': xAxisLabel,
        if (yAxisLabel != null) 'yAxisLabel': yAxisLabel,
        'maximumPoints': maximumPoints,
      };
}

/// A typed caller-supplied value bound to one declared report filter.
/// Runtime values are data only; they are never parsed as expressions.
class ReportParameterDefinition {
  const ReportParameterDefinition({
    required this.id,
    required this.field,
    required this.type,
    required this.required,
  });

  final String id;
  final String field;
  final String type;
  final bool required;

  factory ReportParameterDefinition.fromJson(
    Map<String, dynamic> json,
    Map<String, FieldDefinition> fields,
    Set<String> filterFields,
  ) {
    _checkKeys(json, const {'id', 'field', 'type', 'required'});
    final id = requireString(json, 'id');
    final field = requireString(json, 'field');
    final type = requireString(json, 'type');
    final requiredFlag = json['required'] ?? true;
    if (!_reportIdentifier.hasMatch(id) ||
        !filterFields.contains(field) ||
        fields[field]?.type != type ||
        type == 'table' ||
        type == 'currency' ||
        requiredFlag is! bool) {
      throw const ContractError(
        'INVALID_REPORT',
        'A report parameter must bind to a typed scalar filter field.',
      );
    }
    return ReportParameterDefinition(
      id: id,
      field: field,
      type: type,
      required: requiredFlag,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'field': field,
        'type': type,
        'required': required,
      };
}

/// One bounded arithmetic projection over approved report output identifiers.
/// The model carries an operation and operands, never an executable formula.
class ReportCalculatedColumnDefinition {
  const ReportCalculatedColumnDefinition({
    required this.id,
    required this.label,
    required this.labelKey,
    required this.operation,
    required this.left,
    required this.right,
    required this.resultScale,
  });

  final String id;
  final String label;
  final String labelKey;
  final String operation;
  final String left;
  final String right;
  final int resultScale;

  factory ReportCalculatedColumnDefinition.fromJson(
    Map<String, dynamic> json, {
    required Map<String, int> numericOperandScales,
    required String labelNamespace,
  }) {
    _checkKeys(json, const {
      'id',
      'label',
      'labelKey',
      'operation',
      'left',
      'right',
    });
    final id = requireString(json, 'id');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final operation = requireString(json, 'operation');
    final left = requireString(json, 'left');
    final right = requireString(json, 'right');
    if (!_reportIdentifier.hasMatch(id) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_validMessageKey(labelKey) ||
        !labelKey.startsWith(labelNamespace) ||
        !const {'add', 'subtract', 'multiply', 'divide'}.contains(operation) ||
        !numericOperandScales.containsKey(left) ||
        !numericOperandScales.containsKey(right)) {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column must have a namespaced label and supported numeric operands.',
      );
    }
    final leftScale = numericOperandScales[left]!;
    final rightScale = numericOperandScales[right]!;
    final resultScale = switch (operation) {
      'add' || 'subtract' => leftScale > rightScale ? leftScale : rightScale,
      'multiply' => leftScale + rightScale,
      // Division has an explicit fixed output precision and never rounds.
      'divide' => 9,
      _ => throw const ContractError(
          'INVALID_REPORT',
          'A calculated column operation is unsupported.',
        ),
    };
    if (resultScale > 9) {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column exceeds the supported decimal precision.',
      );
    }
    return ReportCalculatedColumnDefinition(
      id: id,
      label: label,
      labelKey: labelKey,
      operation: operation,
      left: left,
      right: right,
      resultScale: resultScale,
    );
  }

  num _evaluate(Map<String, Object?> declaredOutputs, Map<String, int> scales) {
    if (!declaredOutputs.containsKey(left) ||
        !declaredOutputs.containsKey(right) ||
        !scales.containsKey(left) ||
        !scales.containsKey(right)) {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column requires declared numeric report outputs.',
      );
    }
    final leftValue = declaredOutputs[left];
    final rightValue = declaredOutputs[right];
    if (leftValue == null || rightValue == null) {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column cannot consume a null output.',
      );
    }
    try {
      final leftRational = _reportRational(leftValue, scales[left]!);
      final rightRational = _reportRational(rightValue, scales[right]!);
      final result = switch (operation) {
        'add' => leftRational.add(rightRational),
        'subtract' => leftRational.subtract(rightRational),
        'multiply' => leftRational.multiply(rightRational),
        'divide' => leftRational.divide(rightRational),
        _ => throw const ContractError(
            'INVALID_REPORT',
            'A calculated column operation is unsupported.',
          ),
      };
      return ExactDecimal.fromScaledInteger(
        result.quantize(resultScale, halfAwayFromZero: false),
        resultScale,
      );
    } on FormatException {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column result is outside exact numeric bounds.',
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'labelKey': labelKey,
        'operation': operation,
        'left': left,
        'right': right,
      };
}

/// One named edge in an authorized report join path. Package metadata binds
/// the join ID to both endpoint identities and fields; installed schema
/// resolution verifies those values before the plan is executed.
class ReportRelationshipJoinDefinition {
  const ReportRelationshipJoinDefinition({
    required this.id,
    required this.fromModuleId,
    required this.fromDocType,
    required this.fromField,
    required this.toModuleId,
    required this.toDocType,
    required this.toField,
  });

  final String id;
  final String fromModuleId;
  final String fromDocType;
  final String fromField;
  final String toModuleId;
  final String toDocType;
  final String toField;

  factory ReportRelationshipJoinDefinition.fromJson(
    Map<String, dynamic> json, {
    required String ownerModuleId,
    required Map<String, String> dependencyVersions,
  }) {
    _checkKeys(json, const {
      'id',
      'fromModuleId',
      'fromDocType',
      'fromField',
      'toModuleId',
      'toDocType',
      'toField',
    });
    final id = requireString(json, 'id');
    final fromModuleId = requireString(json, 'fromModuleId');
    final fromDocType = requireString(json, 'fromDocType');
    final fromField = requireString(json, 'fromField');
    final toModuleId = requireString(json, 'toModuleId');
    final toDocType = requireString(json, 'toDocType');
    final toField = requireString(json, 'toField');
    final docTypePattern = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
    final fieldPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');
    final endpointModules = {fromModuleId, toModuleId};
    if (!_reportIdentifier.hasMatch(id) ||
        !isValidModuleId(fromModuleId) ||
        isReservedModuleId(fromModuleId) ||
        !isValidModuleId(toModuleId) ||
        isReservedModuleId(toModuleId) ||
        !docTypePattern.hasMatch(fromDocType) ||
        !docTypePattern.hasMatch(toDocType) ||
        !fieldPattern.hasMatch(fromField) ||
        (toField != aggregateRecordIdJoinKey &&
            !fieldPattern.hasMatch(toField)) ||
        endpointModules.any(
          (module) =>
              module != ownerModuleId &&
              !dependencyVersions.containsKey(module),
        )) {
      throw const ContractError(
        'INVALID_REPORT',
        'A report join must bind a valid ID and declared module, DocType, and field endpoints.',
      );
    }
    for (final endpointModule in endpointModules) {
      if (endpointModule == ownerModuleId) continue;
      try {
        semverParts(dependencyVersions[endpointModule]!);
      } on ContractError {
        throw const ContractError(
          'INVALID_REPORT',
          'A report join dependency must declare a compatible minimum version.',
        );
      }
    }
    return ReportRelationshipJoinDefinition(
      id: id,
      fromModuleId: fromModuleId,
      fromDocType: fromDocType,
      fromField: fromField,
      toModuleId: toModuleId,
      toDocType: toDocType,
      toField: toField,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromModuleId': fromModuleId,
        'fromDocType': fromDocType,
        'fromField': fromField,
        'toModuleId': toModuleId,
        'toDocType': toDocType,
        'toField': toField,
      };
}

ExactRational _reportRational(Object value, int scale) {
  if (value is BigInt) {
    if (scale != 0) {
      throw const FormatException('Integer output has a decimal scale.');
    }
    return ExactRational.fromInteger(value);
  }
  if (value is int) return ExactRational.fromInteger(BigInt.from(value));
  if (value is AggregateDecimal) {
    if (value.scale < 0 || value.scale > 9 || value.scale != scale) {
      throw const FormatException('Aggregate decimal scale is invalid.');
    }
    return ExactRational.fromInteger(
      value.coefficient,
    ).divide(ExactRational.fromInteger(BigInt.from(10).pow(value.scale)));
  }
  if (value is String) {
    final parsed = ExactRational.fromLiteral(value);
    final scaled = parsed.quantize(scale, halfAwayFromZero: false);
    return ExactRational.fromInteger(
      scaled,
    ).divide(ExactRational.fromInteger(BigInt.from(10).pow(scale)));
  }
  if (value is num) return ExactRational.fromScaledJson(value, scale);
  throw const FormatException('Report output is not a supported number.');
}

/// A saved report whose query shape is fixed by an approved extension package.
class ReportDefinition {
  const ReportDefinition({
    required this.id,
    required this.docType,
    this.moduleId,
    this.schemaVersion = currentSchemaVersion,
    required this.label,
    required this.labelKey,
    required this.filterFields,
    required this.aggregates,
    this.parameters = const <ReportParameterDefinition>[],
    this.calculatedColumns = const <ReportCalculatedColumnDefinition>[],
    this.relationshipFields = const <String>[],
    this.relationshipJoinPath = const <String>[],
    this.relationshipJoins = const <ReportRelationshipJoinDefinition>[],
    this.dependencyVersions = const <String, String>{},
    this.charts = const <ReportChartDefinition>[],
    required this.descending,
    this.reportType = 'summary',
    this.detailFields = const [],
    this.groupBy,
    this.sortBy,
    this.analytics,
  });

  static const maxReportsPerBundle = 32;
  static const currentSchemaVersion = 3;
  static const legacySchemaVersion = 1;
  static const relationshipSchemaVersion = 2;
  static const maxFilters = 10;
  static const maxAggregates = 8;
  static const maxDetailFields = 32;
  static const maxParameters = 16;
  static const maxCalculatedColumns = 16;

  final String id;
  final String docType;
  final String? moduleId;
  final int schemaVersion;
  final String label;
  final String labelKey;
  final List<String> filterFields;
  final String? groupBy;
  final String? sortBy;
  final bool descending;
  final String reportType;
  final List<String> detailFields;
  final List<ReportAggregateDefinition> aggregates;
  final List<ReportParameterDefinition> parameters;
  final List<ReportCalculatedColumnDefinition> calculatedColumns;
  final List<String> relationshipFields;
  final List<String> relationshipJoinPath;
  final List<ReportRelationshipJoinDefinition> relationshipJoins;
  final Map<String, String> dependencyVersions;
  final List<ReportChartDefinition> charts;
  final Stage094AnalyticsDefinition? analytics;

  factory ReportDefinition.fromJson(
    Map<String, dynamic> json, {
    required String moduleId,
    required List<DocTypeDefinition> docTypes,
    Set<String> dependencyModuleIds = const <String>{},
    Map<String, String> dependencyVersions = const <String, String>{},
  }) {
    _checkKeys(json, const {
      'id',
      'docType',
      'label',
      'labelKey',
      'filters',
      'groupBy',
      'sortBy',
      'descending',
      'aggregates',
      'reportType',
      'detailFields',
      'parameters',
      'calculatedColumns',
      'relationshipFields',
      'relationshipJoinPath',
      'relationshipJoins',
      'charts',
      'analytics',
      'schemaVersion',
    });
    final id = requireString(json, 'id');
    final docTypeName = requireString(json, 'docType');
    final schemaVersion = json.containsKey('schemaVersion')
        ? json['schemaVersion']
        : legacySchemaVersion;
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final descending = json['descending'];
    final reportType = json['reportType'] ?? 'summary';
    if (!_reportIdentifier.hasMatch(id) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_validMessageKey(labelKey) ||
        schemaVersion is! int ||
        schemaVersion < legacySchemaVersion ||
        schemaVersion > currentSchemaVersion ||
        descending is! bool ||
        !labelKey.startsWith(_reportNamespace(moduleId))) {
      throw const ContractError('INVALID_REPORT', 'Invalid report metadata.');
    }
    if (reportType is! String || !{'detail', 'summary'}.contains(reportType)) {
      throw const ContractError('INVALID_REPORT', 'Invalid report type.');
    }
    if (schemaVersion == legacySchemaVersion &&
        const {
          'parameters',
          'calculatedColumns',
          'relationshipFields',
          'relationshipJoinPath',
          'relationshipJoins',
        }.any(json.containsKey)) {
      throw const ContractError(
        'INVALID_REPORT',
        'S085 report metadata requires schema version 2.',
      );
    }
    if (schemaVersion < currentSchemaVersion && json.containsKey('charts')) {
      throw const ContractError(
        'INVALID_REPORT',
        'S086 chart metadata requires report schema version 3.',
      );
    }
    final matchingDocTypes = docTypes.where((type) => type.name == docTypeName);
    if (matchingDocTypes.length != 1) {
      throw const ContractError(
        'INVALID_REPORT',
        'A report must reference one DocType in its extension.',
      );
    }
    final definition = matchingDocTypes.single;
    final fields = {for (final field in definition.fields) field.name: field};
    final filters = json['filters'] ?? const <Object>[];
    if (filters is! List ||
        filters.length > maxFilters ||
        filters.any(
          (field) => field is! String || !fields.containsKey(field),
        ) ||
        filters.toSet().length != filters.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report filters must be unique fields from the source DocType.',
      );
    }
    for (final fieldName in filters.cast<String>()) {
      if (fields[fieldName]!.type == 'table' ||
          fields[fieldName]!.type == 'currency') {
        throw const ContractError(
          'INVALID_REPORT',
          'A report filter must reference a supported scalar field.',
        );
      }
    }
    final groupValue = json['groupBy'];
    final groupBy = groupValue == null ? null : requireString(json, 'groupBy');
    if (groupBy != null &&
        (!fields.containsKey(groupBy) ||
            fields[groupBy]!.type == 'table' ||
            fields[groupBy]!.type == 'currency')) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report grouping must reference a supported non-money scalar source field.',
      );
    }
    final sortValue = json['sortBy'];
    final sortBy = sortValue == null ? null : requireString(json, 'sortBy');
    final rawAggregates = requireList(json, 'aggregates');
    final rawDetailFields = json['detailFields'] ?? const <Object>[];
    if (rawDetailFields is! List ||
        rawDetailFields.length > maxDetailFields ||
        rawDetailFields.any(
          (field) => field is! String || !fields.containsKey(field),
        ) ||
        rawDetailFields.toSet().length != rawDetailFields.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report detail fields must be unique source DocType fields.',
      );
    }
    for (final fieldName in rawDetailFields.cast<String>()) {
      if (fields[fieldName]!.type == 'table') {
        throw const ContractError(
          'INVALID_REPORT',
          'A report detail field must be scalar.',
        );
      }
    }
    final detailFields = rawDetailFields.cast<String>();
    if (rawAggregates.length > maxAggregates ||
        (reportType == 'summary' && rawAggregates.isEmpty) ||
        (reportType == 'detail' &&
            (detailFields.isEmpty ||
                rawAggregates.isNotEmpty ||
                groupBy != null)) ||
        (reportType == 'summary' && detailFields.isNotEmpty)) {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail reports require scalar columns and no aggregates; summary reports require one to eight aggregates.',
      );
    }
    final aggregates = rawAggregates
        .map(
          (value) => ReportAggregateDefinition.fromJson(
            requireMap(value, 'aggregates[]'),
            fields,
          ),
        )
        .toList(growable: false);
    if (aggregates.map((aggregate) => aggregate.id).toSet().length !=
        aggregates.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report aggregate IDs must be unique.',
      );
    }
    final aggregateIds = aggregates.map((aggregate) => aggregate.id).toSet();
    final rawAnalytics = json['analytics'];
    final Stage094AnalyticsDefinition? analytics;
    if (rawAnalytics == null) {
      analytics = null;
    } else {
      final definition = Stage094AnalyticsDefinition.fromJson(
        requireMap(rawAnalytics, 'analytics'),
      );
      if (reportType != 'summary') {
        throw const ContractError(
          'INVALID_ANALYTICS',
          'Advanced analytics requires an aggregate report.',
        );
      }
      definition.validateForReport(
        supportedDimensionFields: {
          for (final field in fields.values)
            if (const {
                  'text',
                  'integer',
                  'decimal',
                  'boolean',
                  'date',
                  'datetime',
                }.contains(field.type) &&
                field.readPermission == null)
              field.name,
        },
        periodLabelFields: {
          for (final field in fields.values)
            if (const {'text', 'date', 'datetime'}.contains(field.type) &&
                field.readPermission == null)
              field.name,
        },
        periodFieldTypes: {
          for (final field in fields.values)
            if (const {'text', 'date', 'datetime'}.contains(field.type) &&
                field.readPermission == null)
              field.name: field.type,
        },
        aggregateIds: aggregateIds,
      );
      analytics = definition;
    }
    if (sortBy != null &&
        (reportType == 'detail'
            ? !detailFields.contains(sortBy)
            : sortBy != groupBy && !aggregateIds.contains(sortBy))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report sorting must use the grouping field or an aggregate output.',
      );
    }
    final rawParameters = json['parameters'] ?? const <Object>[];
    if (rawParameters is! List || rawParameters.length > maxParameters) {
      throw const ContractError(
        'INVALID_REPORT',
        'Too many report parameters.',
      );
    }
    final parameters = rawParameters
        .map(
          (value) => ReportParameterDefinition.fromJson(
            requireMap(value, 'parameters[]'),
            fields,
            filters.cast<String>().toSet(),
          ),
        )
        .toList(growable: false);
    if (parameters.map((parameter) => parameter.id).toSet().length !=
            parameters.length ||
        parameters.map((parameter) => parameter.field).toSet().length !=
            parameters.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report parameter IDs and bound filter fields must be unique.',
      );
    }

    final rawRelationshipFields =
        json['relationshipFields'] ?? const <Object>[];
    if (rawRelationshipFields is! List ||
        rawRelationshipFields.length > maxFilters ||
        rawRelationshipFields.any((value) => value is! String) ||
        rawRelationshipFields.toSet().length != rawRelationshipFields.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Invalid report relationships.',
      );
    }
    final relationshipFields = rawRelationshipFields.cast<String>();
    for (final fieldName in relationshipFields) {
      final field = fields[fieldName];
      if (field == null ||
          field.type != 'reference' ||
          field.referenceModuleId == null ||
          (!dependencyModuleIds.contains(field.referenceModuleId) &&
              !dependencyVersions.containsKey(field.referenceModuleId))) {
        throw const ContractError(
          'INVALID_REPORT',
          'A report relationship must use a declared cross-application reference.',
        );
      }
    }

    final rawRelationshipJoins = json['relationshipJoins'] ?? const <Object>[];
    if (rawRelationshipJoins is! List ||
        rawRelationshipJoins.length > maxAggregateJoinDepth) {
      throw const ContractError(
        'INVALID_REPORT',
        'Invalid report join bindings.',
      );
    }
    final resolvedDependencyVersions = <String, String>{...dependencyVersions};
    final relationshipJoins = rawRelationshipJoins
        .map(
          (value) => ReportRelationshipJoinDefinition.fromJson(
            requireMap(value, 'relationshipJoins[]'),
            ownerModuleId: moduleId,
            dependencyVersions: resolvedDependencyVersions,
          ),
        )
        .toList(growable: false);
    if (relationshipJoins.map((join) => join.id).toSet().length !=
        relationshipJoins.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report join binding IDs must be unique.',
      );
    }

    final rawRelationshipJoinPath =
        json['relationshipJoinPath'] ?? const <Object>[];
    if (rawRelationshipJoinPath is! List ||
        rawRelationshipJoinPath.length > maxAggregateJoinDepth ||
        rawRelationshipJoinPath.any(
          (value) => value is! String || !_reportIdentifier.hasMatch(value),
        ) ||
        rawRelationshipJoinPath.toSet().length !=
            rawRelationshipJoinPath.length ||
        relationshipFields.isEmpty != rawRelationshipJoinPath.isEmpty ||
        relationshipFields.length > rawRelationshipJoinPath.length ||
        relationshipJoins.length != rawRelationshipJoinPath.length ||
        relationshipJoins.map((join) => join.id).join('\u0000') !=
            rawRelationshipJoinPath.join('\u0000')) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report relationships must name a bounded authorized join path.',
      );
    }
    final relationshipJoinPath = rawRelationshipJoinPath.cast<String>();
    if (relationshipJoins.isNotEmpty) {
      final first = relationshipJoins.first;
      if (first.fromModuleId != moduleId ||
          first.fromDocType != docTypeName ||
          !relationshipFields.contains(first.fromField)) {
        throw const ContractError(
          'INVALID_REPORT',
          'The report join path must start at a declared source reference field.',
        );
      }
      final sourceField = fields[first.fromField];
      if (sourceField == null ||
          sourceField.type != 'reference' ||
          sourceField.referenceModuleId != first.toModuleId ||
          sourceField.referenceTo != first.toDocType ||
          first.toField != aggregateRecordIdJoinKey) {
        throw const ContractError(
          'INVALID_REPORT',
          'The first report join must follow the source reference to its target record ID.',
        );
      }
      for (var index = 1; index < relationshipJoins.length; index++) {
        final previous = relationshipJoins[index - 1];
        final next = relationshipJoins[index];
        if (previous.toModuleId != next.fromModuleId ||
            previous.toDocType != next.fromDocType) {
          throw const ContractError(
            'INVALID_REPORT',
            'Report join bindings must form one connected endpoint path.',
          );
        }
      }
      final boundSourceFields = relationshipJoins
          .where(
            (join) =>
                join.fromModuleId == moduleId &&
                join.fromDocType == docTypeName,
          )
          .map((join) => join.fromField)
          .toSet();
      if (boundSourceFields.length != relationshipFields.length ||
          !boundSourceFields.containsAll(relationshipFields)) {
        throw const ContractError(
          'INVALID_REPORT',
          'Report relationship fields must match the declared source join bindings.',
        );
      }
    }

    final numericOperandScales = <String, int>{};
    if (reportType == 'detail') {
      for (final fieldName in detailFields) {
        final field = fields[fieldName]!;
        if (field.type == 'integer') numericOperandScales[fieldName] = 0;
        if (field.type == 'decimal') {
          numericOperandScales[fieldName] = field.precision!;
        }
      }
    } else {
      if (groupBy != null) {
        final field = fields[groupBy]!;
        if (field.type == 'integer') numericOperandScales[groupBy] = 0;
        if (field.type == 'decimal') {
          numericOperandScales[groupBy] = field.precision!;
        }
      }
      for (final aggregate in aggregates) {
        if (aggregate.operation == 'count') {
          numericOperandScales[aggregate.id] = 0;
        } else if (aggregate.operation == 'sum') {
          final field = fields[aggregate.field!]!;
          numericOperandScales[aggregate.id] =
              field.type == 'integer' ? 0 : field.precision!;
        }
      }
    }
    final rawCalculatedColumns = json['calculatedColumns'] ?? const <Object>[];
    if (rawCalculatedColumns is! List ||
        rawCalculatedColumns.length > maxCalculatedColumns) {
      throw const ContractError(
        'INVALID_REPORT',
        'Too many calculated columns.',
      );
    }
    final calculatedColumns = <ReportCalculatedColumnDefinition>[];
    final outputIds = <String>{
      ...aggregateIds,
      ...detailFields,
      if (groupBy != null) groupBy,
    };
    for (final rawColumn in rawCalculatedColumns) {
      final column = ReportCalculatedColumnDefinition.fromJson(
        requireMap(rawColumn, 'calculatedColumns[]'),
        numericOperandScales: numericOperandScales,
        labelNamespace: _reportNamespace(moduleId),
      );
      if (!outputIds.add(column.id)) {
        throw const ContractError(
          'INVALID_REPORT',
          'Calculated column IDs must be unique report output identifiers.',
        );
      }
      calculatedColumns.add(column);
      numericOperandScales[column.id] = column.resultScale;
    }
    final rawCharts =
        json.containsKey('charts') ? json['charts'] : const <Object>[];
    if (rawCharts is! List ||
        rawCharts.length > ReportChartDefinition.maximumChartsPerReport ||
        (rawCharts.isNotEmpty &&
            (reportType != 'summary' || groupBy == null))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Charts require a grouped summary report and are bounded to eight.',
      );
    }
    final chartValueIds = {
      ...aggregateIds,
      for (final column in calculatedColumns) column.id,
    };
    final chartDefinitions = rawCharts
        .map(
          (raw) => ReportChartDefinition.fromJson(
            requireMap(raw, 'charts[]'),
            aggregateIds: chartValueIds,
            labelNamespace: _reportNamespace(moduleId),
          ),
        )
        .toList(growable: false);
    if (chartDefinitions.map((chart) => chart.id).toSet().length !=
        chartDefinitions.length) {
      throw const ContractError(
        'INVALID_REPORT',
        'Report chart IDs must be unique.',
      );
    }
    return ReportDefinition(
      id: id,
      docType: docTypeName,
      moduleId: moduleId,
      schemaVersion: schemaVersion,
      label: label,
      labelKey: labelKey,
      filterFields: List.unmodifiable(filters.cast<String>()),
      groupBy: groupBy,
      sortBy: sortBy,
      analytics: analytics,
      descending: descending,
      reportType: reportType,
      detailFields: List.unmodifiable(detailFields),
      aggregates: List.unmodifiable(aggregates),
      parameters: List.unmodifiable(parameters),
      calculatedColumns: List.unmodifiable(calculatedColumns),
      relationshipFields: List.unmodifiable(relationshipFields),
      relationshipJoinPath: List.unmodifiable(relationshipJoinPath),
      relationshipJoins: List.unmodifiable(relationshipJoins),
      dependencyVersions: Map.unmodifiable(resolvedDependencyVersions),
      charts: List.unmodifiable(chartDefinitions),
    );
  }

  /// Validates typed values and binds parameter IDs to declared filter fields.
  /// Legacy definitions without parameters continue to accept field-keyed
  /// filters. Values are checked with the active DocType field constraints.
  Map<String, Object?> resolveParameterFilters({
    required Map<String, Object?> suppliedValues,
    required DocTypeDefinition sourceDocType,
  }) {
    _requireSourceDocType(sourceDocType);
    final fields = <String, FieldDefinition>{};
    for (final field in sourceDocType.fields) {
      if (fields.containsKey(field.name)) {
        throw const ContractError(
          'INVALID_REPORT',
          'The report source schema contains duplicate fields.',
        );
      }
      fields[field.name] = field;
    }
    final allowedFields = filterFields.toSet();
    final resolved = <String, Object?>{};

    if (parameters.isEmpty) {
      if (suppliedValues.length > maxFilters ||
          suppliedValues.keys.any((name) => !allowedFields.contains(name))) {
        throw const ContractError(
          'INVALID_REPORT',
          'Runtime filters must use the declared report fields.',
        );
      }
      for (final entry in suppliedValues.entries) {
        final field = fields[entry.key];
        _validateParameterValue(field, entry.value, allowNullable: true);
        resolved[entry.key] = _canonicalReportFilterValue(field, entry.value);
      }
      return Map.unmodifiable(resolved);
    }

    final parametersById = {
      for (final parameter in parameters) parameter.id: parameter,
    };
    if (suppliedValues.length > maxParameters ||
        suppliedValues.keys.any((id) => !parametersById.containsKey(id))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Runtime values must use declared report parameter IDs.',
      );
    }
    for (final parameter in parameters) {
      if (!suppliedValues.containsKey(parameter.id)) {
        if (parameter.required) {
          throw const ContractError(
            'INVALID_REPORT',
            'A required report parameter is missing.',
          );
        }
        continue;
      }
      final field = fields[parameter.field];
      if (!allowedFields.contains(parameter.field) ||
          field == null ||
          field.type != parameter.type) {
        throw const ContractError(
          'INVALID_REPORT',
          'A report parameter no longer matches its active source field.',
        );
      }
      final value = suppliedValues[parameter.id];
      _validateParameterValue(field, value);
      resolved[parameter.field] = _canonicalReportFilterValue(field, value);
    }
    return Map.unmodifiable(resolved);
  }

  static void _validateParameterValue(
    FieldDefinition? field,
    Object? value, {
    bool allowNullable = false,
  }) {
    if (field == null ||
        (value == null && !allowNullable) ||
        field.type == 'table' ||
        field.type == 'currency' ||
        field.validate(value) != null) {
      throw const ContractError(
        'INVALID_REPORT',
        'A report parameter value does not match its declared field type.',
      );
    }
  }

  void _requireSourceDocType(DocTypeDefinition sourceDocType) {
    if (schemaVersion < legacySchemaVersion ||
        schemaVersion > currentSchemaVersion ||
        sourceDocType.name != docType ||
        (schemaVersion >= currentSchemaVersion && moduleId == null) ||
        (moduleId != null && sourceDocType.moduleId != moduleId)) {
      throw const ContractError(
        'INVALID_REPORT',
        'Runtime report schema does not match its declared package and DocType.',
      );
    }
  }

  /// Turns validated runtime values into filters for the existing typed
  /// aggregate engine. It does not resolve joins or bypass their authorization.
  List<AggregateFilter> buildAggregateFilters({
    required Map<String, Object?> suppliedValues,
    required DocTypeDefinition sourceDocType,
    required String sourceTable,
  }) {
    if (!_reportIdentifier.hasMatch(sourceTable)) {
      throw const ContractError(
        'INVALID_REPORT',
        'Invalid report source table.',
      );
    }
    final values = resolveParameterFilters(
      suppliedValues: suppliedValues,
      sourceDocType: sourceDocType,
    );
    return List.unmodifiable([
      for (final entry in values.entries)
        AggregateFilter(
          field: AggregateFieldRef(
            table: sourceTable,
            field: _aggregateFieldName(entry.key),
          ),
          equals: entry.value,
        ),
    ]);
  }

  /// Builds the report's bounded summary plan. The trusted runtime must call
  /// [validateRelationshipSchema] with the active resolved schema and then use
  /// the existing authorized aggregate executor before reading rows.
  AggregateQueryPlan buildAggregatePlan({
    required Map<String, Object?> suppliedValues,
    required DocTypeDefinition sourceDocType,
  }) {
    _requireSourceDocType(sourceDocType);
    if (reportType != 'summary') {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail reports do not produce aggregate query plans.',
      );
    }
    final sourceTable = docType.toLowerCase();
    final usedIds = aggregates.map((aggregate) => aggregate.id).toSet();
    var groupKeyId = 'ventio_group';
    while (usedIds.contains(groupKeyId)) {
      groupKeyId = '${groupKeyId}_';
    }
    final analyticsFields = analytics == null
        ? const <String>[]
        : <String>{
            if (analytics!.rowField != null) analytics!.rowField!,
            if (analytics!.columnField != null) analytics!.columnField!,
          }.toList(growable: false);
    final analyticsKeyIds = Stage094AnalyticsDefinition.groupKeyIds(
      fields: analyticsFields,
      occupiedIds: usedIds,
    );
    final analyticsMeasureShapes = <String, AggregateMeasureResultShape>{};
    if (analytics != null) {
      for (final aggregate in aggregates) {
        if (aggregate.operation == 'count') {
          analyticsMeasureShapes[aggregate.id] =
              const AggregateMeasureResultShape.integer();
          continue;
        }
        final fieldMatches = sourceDocType.fields
            .where((field) => field.name == aggregate.field)
            .toList(growable: false);
        if (fieldMatches.length != 1) {
          throw const ContractError(
            'INVALID_REPORT',
            'Analytics aggregate source is unavailable.',
          );
        }
        final field = fieldMatches.single;
        analyticsMeasureShapes[aggregate.id] = field.type == 'decimal'
            ? AggregateMeasureResultShape.decimal(scale: field.precision!)
            : const AggregateMeasureResultShape.integer();
      }
    }
    final referencedSourceFields = <String>{
      ...filterFields,
      if (groupBy != null) groupBy!,
      ...analyticsFields,
    };
    final canonicalDateTimeFields = {
      for (final field in sourceDocType.fields)
        if (field.type == 'datetime' &&
            referencedSourceFields.contains(field.name))
          _aggregateFieldName(field.name),
    };
    return AggregateQueryPlan(
      sourceTable: sourceTable,
      joinPath: relationshipJoinPath,
      filters: buildAggregateFilters(
        suppliedValues: suppliedValues,
        sourceDocType: sourceDocType,
        sourceTable: sourceTable,
      ),
      groupBy: [
        if (groupBy != null)
          AggregateGroupKey(
            id: groupKeyId,
            field: AggregateFieldRef(
              table: sourceTable,
              field: _aggregateFieldName(groupBy!),
            ),
          ),
        for (final fieldName in analyticsFields)
          AggregateGroupKey(
            id: analyticsKeyIds[fieldName]!,
            field: AggregateFieldRef(
              table: sourceTable,
              field: _aggregateFieldName(fieldName),
            ),
          ),
      ],
      analyticsGroupKeyIdsByField: analyticsKeyIds,
      analyticsMeasureShapesById: analyticsMeasureShapes,
      canonicalDateTimeFields: canonicalDateTimeFields,
      measures: [
        for (final aggregate in aggregates)
          AggregateMeasure(
            id: aggregate.id,
            operation: switch (aggregate.operation) {
              'count' => AggregateOperation.count,
              'sum' => AggregateOperation.sum,
              _ => throw const ContractError(
                  'INVALID_REPORT',
                  'A report aggregate operation is unsupported.',
                ),
            },
            field: aggregate.field == null
                ? null
                : AggregateFieldRef(
                    table: sourceTable,
                    field: _aggregateFieldName(aggregate.field!),
                  ),
          ),
      ],
    );
  }

  /// Verifies a report's serialized join IDs against the active trusted
  /// aggregate schema and resolved dependency versions before plan execution.
  /// Table names are supplied by the trusted metadata resolver, not package
  /// input. The method deliberately cannot invent or rewrite join definitions.
  void validateRelationshipSchema({
    required AggregateSchema schema,
    required AggregateQueryPlan plan,
    required Map<String, String> tablesByModuleAndDocType,
    required Map<String, String> installedDependencyVersions,
  }) {
    if (relationshipJoinPath.isEmpty) {
      if (relationshipJoins.isNotEmpty || relationshipFields.isNotEmpty) {
        throw const ContractError(
          'INVALID_REPORT',
          'A report relationship binding has no executable join path.',
        );
      }
      return;
    }
    if (moduleId == null) {
      throw const ContractError(
        'INVALID_REPORT',
        'A report join requires a package-bound report definition.',
      );
    }
    if (schemaVersion < relationshipSchemaVersion) {
      throw const ContractError(
        'INVALID_REPORT',
        'A legacy report schema cannot declare executable join bindings.',
      );
    }
    final sourceTable = tablesByModuleAndDocType['$moduleId/$docType'];
    if (sourceTable == null ||
        schema.table(sourceTable) == null ||
        relationshipJoins.length != relationshipJoinPath.length ||
        plan.sourceTable != sourceTable ||
        plan.joinPath.length != relationshipJoinPath.length ||
        plan.joinPath.asMap().entries.any(
              (entry) => entry.value != relationshipJoinPath[entry.key],
            )) {
      throw const ContractError(
        'INVALID_REPORT',
        'The report source or relationship schema is not resolved.',
      );
    }
    for (var index = 0; index < relationshipJoins.length; index++) {
      final binding = relationshipJoins[index];
      final joinId = relationshipJoinPath[index];
      final fromTable = tablesByModuleAndDocType[
          '${binding.fromModuleId}/${binding.fromDocType}'];
      final toTable = tablesByModuleAndDocType[
          '${binding.toModuleId}/${binding.toDocType}'];
      final join = schema.join(joinId);
      if (binding.id != joinId ||
          fromTable == null ||
          toTable == null ||
          join == null ||
          join.fromTable != fromTable ||
          join.fromField != _aggregateFieldName(binding.fromField) ||
          join.toTable != toTable ||
          join.toField !=
              (binding.toField == aggregateRecordIdJoinKey
                  ? aggregateRecordIdJoinKey
                  : _aggregateFieldName(binding.toField)) ||
          schema.table(fromTable)?.field(join.fromField) == null ||
          (join.toField != aggregateRecordIdJoinKey &&
              schema.table(toTable)?.field(join.toField) == null)) {
        throw const ContractError(
          'INVALID_REPORT',
          'A report join ID does not match its declared target and schema fields.',
        );
      }
      for (final endpointModule in {binding.fromModuleId, binding.toModuleId}) {
        if (endpointModule == moduleId) continue;
        final requiredVersion = dependencyVersions[endpointModule];
        final installedVersion = installedDependencyVersions[endpointModule];
        if (requiredVersion == null ||
            installedVersion == null ||
            compareSemver(installedVersion, requiredVersion) < 0) {
          throw const ContractError(
            'INVALID_REPORT',
            'A report relationship dependency is missing or below its declared compatible version.',
          );
        }
      }
    }
  }

  /// Evaluates formulas only against the exact outputs declared by this
  /// report. [readableFields] must be the effective field mask from the
  /// current authenticated query result, not a mask supplied by report JSON.
  /// In detail mode, undeclared source fields are rejected even when the
  /// caller happens to have them in memory.
  Map<String, Object?> evaluateCalculatedColumns({
    required Map<String, Object?> declaredOutputs,
    required DocTypeDefinition sourceDocType,
    required Set<String> readableFields,
  }) {
    _requireSourceDocType(sourceDocType);
    final fields = {
      for (final field in sourceDocType.fields) field.name: field,
    };
    final outputScales = <String, int>{};
    final declaredBaseOutputs = <String>{};
    if (reportType == 'detail') {
      declaredBaseOutputs.addAll(detailFields);
      if (!readableFields.containsAll(detailFields)) {
        throw const ContractError(
          'PERMISSION_DENIED',
          'A detail report cannot calculate from fields outside the authorized projection.',
        );
      }
      for (final fieldName in detailFields) {
        final field = fields[fieldName];
        if (field == null) {
          throw const ContractError(
            'INVALID_REPORT',
            'A declared detail output is missing from the active source schema.',
          );
        }
        if (field.type == 'integer') outputScales[fieldName] = 0;
        if (field.type == 'decimal') outputScales[fieldName] = field.precision!;
        final value = declaredOutputs[fieldName];
        if (value != null && field.validate(value) != null) {
          throw const ContractError(
            'INVALID_REPORT',
            'A detail report output does not match its declared field type.',
          );
        }
      }
    } else {
      declaredBaseOutputs.addAll(aggregates.map((aggregate) => aggregate.id));
      if (groupBy != null) declaredBaseOutputs.add(groupBy!);
      if (groupBy != null && !fields.containsKey(groupBy)) {
        throw const ContractError(
          'INVALID_REPORT',
          'The report grouping field no longer exists in the active source schema.',
        );
      }
      final requiredReadableFields = <String>{
        if (groupBy != null) groupBy!,
        for (final aggregate in aggregates)
          if (aggregate.field != null) aggregate.field!,
      };
      if (!readableFields.containsAll(requiredReadableFields)) {
        throw const ContractError(
          'PERMISSION_DENIED',
          'A summary report cannot calculate from fields outside the authorized aggregate inputs.',
        );
      }
      if (groupBy != null && fields[groupBy]?.type == 'integer') {
        outputScales[groupBy!] = 0;
      } else if (groupBy != null && fields[groupBy]?.type == 'decimal') {
        outputScales[groupBy!] = fields[groupBy]!.precision!;
      }
      if (groupBy != null) {
        final field = fields[groupBy]!;
        final value = declaredOutputs[groupBy];
        if (value != null && field.validate(value) != null) {
          throw const ContractError(
            'INVALID_REPORT',
            'A report group output does not match its declared field type.',
          );
        }
      }
      for (final aggregate in aggregates) {
        if (aggregate.operation == 'count') {
          outputScales[aggregate.id] = 0;
        } else if (aggregate.field != null) {
          final field = fields[aggregate.field];
          if (field == null || !{'integer', 'decimal'}.contains(field.type)) {
            throw const ContractError(
              'INVALID_REPORT',
              'A calculated aggregate output no longer matches its source field.',
            );
          }
          outputScales[aggregate.id] =
              field.type == 'integer' ? 0 : field.precision!;
        }
      }
    }
    if (!declaredOutputs.keys.toSet().containsAll(declaredBaseOutputs) ||
        declaredOutputs.keys.any((key) => !declaredBaseOutputs.contains(key))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Calculated columns accept only the report’s declared output fields.',
      );
    }
    final result = <String, Object?>{...declaredOutputs};
    for (final column in calculatedColumns) {
      if (result.containsKey(column.id) ||
          !outputScales.containsKey(column.left) ||
          !outputScales.containsKey(column.right)) {
        throw const ContractError(
          'INVALID_REPORT',
          'A calculated column references a non-output or duplicate identifier.',
        );
      }
      result[column.id] = column._evaluate(result, outputScales);
      outputScales[column.id] = column.resultScale;
    }
    return Map.unmodifiable(result);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'docType': docType,
        'schemaVersion': schemaVersion,
        'label': label,
        'labelKey': labelKey,
        'filters': filterFields,
        if (groupBy != null) 'groupBy': groupBy,
        if (sortBy != null) 'sortBy': sortBy,
        'descending': descending,
        if (reportType != 'summary') 'reportType': reportType,
        if (detailFields.isNotEmpty) 'detailFields': detailFields,
        'aggregates':
            aggregates.map((aggregate) => aggregate.toJson()).toList(),
        if (parameters.isNotEmpty)
          'parameters':
              parameters.map((parameter) => parameter.toJson()).toList(),
        if (calculatedColumns.isNotEmpty)
          'calculatedColumns':
              calculatedColumns.map((column) => column.toJson()).toList(),
        if (relationshipFields.isNotEmpty)
          'relationshipFields': relationshipFields,
        if (relationshipJoinPath.isNotEmpty)
          'relationshipJoinPath': relationshipJoinPath,
        if (relationshipJoins.isNotEmpty)
          'relationshipJoins':
              relationshipJoins.map((join) => join.toJson()).toList(),
        if (charts.isNotEmpty)
          'charts': charts.map((chart) => chart.toJson()).toList(),
        if (analytics != null) 'analytics': analytics!.toJson(),
      };
}

Object? _canonicalReportFilterValue(FieldDefinition? field, Object? value) {
  if (field?.type != 'datetime' || value is! String) return value;
  if (!RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
    throw const ContractError(
      'INVALID_REPORT',
      'A datetime filter must include an explicit UTC offset.',
    );
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw const ContractError(
      'INVALID_REPORT',
      'A datetime filter is invalid.',
    );
  }
  return parsed.toUtc().toIso8601String();
}

void _checkKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const ContractError(
      'INVALID_REPORT',
      'Report metadata contains unsupported properties.',
    );
  }
}

bool _validMessageKey(String value) =>
    RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$').hasMatch(value) &&
    value.length <= 200;

String _aggregateFieldName(String name) => name
    .replaceAllMapped(
      RegExp(r'[A-Z]'),
      (match) => '_${match[0]!.toLowerCase()}',
    )
    .toLowerCase();

String _reportNamespace(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.report.';
