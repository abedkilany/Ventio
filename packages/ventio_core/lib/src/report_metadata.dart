import 'contracts.dart';
import 'metadata.dart';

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
  });

  final String id;
  final String label;
  final String labelKey;
  final String operation;
  final String left;
  final String right;

  factory ReportCalculatedColumnDefinition.fromJson(
    Map<String, dynamic> json, {
    required Set<String> numericOperands,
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
        !numericOperands.contains(left) ||
        !numericOperands.contains(right)) {
      throw const ContractError(
        'INVALID_REPORT',
        'A calculated column must have a namespaced label and supported numeric operands.',
      );
    }
    return ReportCalculatedColumnDefinition(
      id: id,
      label: label,
      labelKey: labelKey,
      operation: operation,
      left: left,
      right: right,
    );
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

/// A saved report whose query shape is fixed by an approved extension package.
class ReportDefinition {
  const ReportDefinition({
    required this.id,
    required this.docType,
    required this.label,
    required this.labelKey,
    required this.filterFields,
    required this.aggregates,
    this.parameters = const <ReportParameterDefinition>[],
    this.calculatedColumns = const <ReportCalculatedColumnDefinition>[],
    this.relationshipFields = const <String>[],
    required this.descending,
    this.reportType = 'summary',
    this.detailFields = const [],
    this.groupBy,
    this.sortBy,
  });

  static const maxReportsPerBundle = 32;
  static const maxFilters = 10;
  static const maxAggregates = 8;
  static const maxDetailFields = 32;
  static const maxParameters = 16;
  static const maxCalculatedColumns = 16;

  final String id;
  final String docType;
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

  factory ReportDefinition.fromJson(
    Map<String, dynamic> json, {
    required String moduleId,
    required List<DocTypeDefinition> docTypes,
    Set<String> dependencyModuleIds = const <String>{},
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
    });
    final id = requireString(json, 'id');
    final docTypeName = requireString(json, 'docType');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final descending = json['descending'];
    final reportType = json['reportType'] ?? 'summary';
    if (!_reportIdentifier.hasMatch(id) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_validMessageKey(labelKey) ||
        descending is! bool ||
        !labelKey.startsWith(_reportNamespace(moduleId))) {
      throw const ContractError('INVALID_REPORT', 'Invalid report metadata.');
    }
    if (reportType is! String ||
        !{'detail', 'summary'}.contains(reportType)) {
      throw const ContractError('INVALID_REPORT', 'Invalid report type.');
    }
    final matchingDocTypes = docTypes.where(
      (type) => type.name == docTypeName,
    );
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
        filters
            .any((field) => field is! String || !fields.containsKey(field)) ||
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
            (detailFields.isEmpty || rawAggregates.isNotEmpty || groupBy != null)) ||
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
      throw const ContractError('INVALID_REPORT', 'Too many report parameters.');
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
      throw const ContractError('INVALID_REPORT', 'Invalid report relationships.');
    }
    final relationshipFields = rawRelationshipFields.cast<String>();
    for (final fieldName in relationshipFields) {
      final field = fields[fieldName];
      if (field == null ||
          field.type != 'reference' ||
          field.referenceModuleId == null ||
          !dependencyModuleIds.contains(field.referenceModuleId)) {
        throw const ContractError(
          'INVALID_REPORT',
          'A report relationship must use a declared cross-application reference.',
        );
      }
    }

    final numericOperands = <String>{
      if (reportType == 'detail')
        for (final field in fields.values)
          if (const {'integer', 'decimal'}.contains(field.type)) field.name,
      if (reportType == 'summary' &&
          groupBy != null &&
          const {'integer', 'decimal'}.contains(fields[groupBy]?.type))
        groupBy,
      if (reportType == 'summary') ...aggregateIds,
    };
    final rawCalculatedColumns =
        json['calculatedColumns'] ?? const <Object>[];
    if (rawCalculatedColumns is! List ||
        rawCalculatedColumns.length > maxCalculatedColumns) {
      throw const ContractError(
        'INVALID_REPORT',
        'Too many calculated columns.',
      );
    }
    final calculatedColumns = rawCalculatedColumns
        .map(
          (value) => ReportCalculatedColumnDefinition.fromJson(
            requireMap(value, 'calculatedColumns[]'),
            numericOperands: numericOperands,
            labelNamespace: _reportNamespace(moduleId),
          ),
        )
        .toList(growable: false);
    final outputIds = <String>{
      ...aggregateIds,
      ...detailFields,
      if (groupBy != null) groupBy,
    };
    if (calculatedColumns
            .map((column) => column.id)
            .toSet()
            .length !=
        calculatedColumns.length ||
        calculatedColumns.any((column) => outputIds.contains(column.id))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Calculated column IDs must be unique report output identifiers.',
      );
    }
    return ReportDefinition(
      id: id,
      docType: docTypeName,
      label: label,
      labelKey: labelKey,
      filterFields: List.unmodifiable(filters.cast<String>()),
      groupBy: groupBy,
      sortBy: sortBy,
      descending: descending,
      reportType: reportType,
      detailFields: List.unmodifiable(detailFields),
      aggregates: List.unmodifiable(aggregates),
      parameters: List.unmodifiable(parameters),
      calculatedColumns: List.unmodifiable(calculatedColumns),
      relationshipFields: List.unmodifiable(relationshipFields),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'docType': docType,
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
          'parameters': parameters.map((parameter) => parameter.toJson()).toList(),
        if (calculatedColumns.isNotEmpty)
          'calculatedColumns': calculatedColumns
              .map((column) => column.toJson())
              .toList(),
        if (relationshipFields.isNotEmpty)
          'relationshipFields': relationshipFields,
      };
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

String _reportNamespace(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.report.';
