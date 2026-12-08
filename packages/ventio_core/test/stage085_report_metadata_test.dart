// S085 report metadata contract tests. Source-only; NOT_RUN under D-W02-010.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

const _targetModule = 'com.example.target';

Map<String, dynamic> _report(Map<String, dynamic> bundle) =>
    (bundle['reports'] as List).single as Map<String, dynamic>;

Map<String, dynamic> _asset(Map<String, dynamic> bundle) =>
    (bundle['docTypes'] as List).single as Map<String, dynamic>;

Map<String, dynamic> _ui(Map<String, dynamic> bundle) =>
    _asset(bundle)['ui'] as Map<String, dynamic>;

void _addDecimalField(Map<String, dynamic> bundle) {
  (_asset(bundle)['fields'] as List).add({
    'name': 'amount',
    'type': 'decimal',
    'required': false,
    'precision': 2,
    'label': 'Amount',
    'labelKey': '$w2Label.asset.amount',
  });
  (_ui(bundle)['detailFields'] as List).add('amount');
  (_ui(bundle)['formFields'] as List).add('amount');
  (bundle['englishCatalog'] as Map<String, dynamic>)[
        '$w2Label.asset.amount'
      ] =
      'Amount';
}

void _addProtectedDecimalField(Map<String, dynamic> bundle) {
  (_asset(bundle)['fields'] as List).add({
    'name': 'private_amount',
    'type': 'decimal',
    'required': false,
    'precision': 2,
    'label': 'Private amount',
    'labelKey': '$w2Label.asset.private_amount',
    'readPermission': '$w2Permission.secret_read',
  });
  (_ui(bundle)['detailFields'] as List).add('private_amount');
  (_ui(bundle)['formFields'] as List).add('private_amount');
  (bundle['englishCatalog'] as Map<String, dynamic>)[
        '$w2Label.asset.private_amount'
      ] =
      'Private amount';
}

void _addCrossAppReference(Map<String, dynamic> bundle) {
  (_asset(bundle)['fields'] as List).add({
    'name': 'linked_record',
    'type': 'reference',
    'required': false,
    'referenceTo': 'TargetRecord',
    'referenceModuleId': _targetModule,
    'label': 'Linked record',
    'labelKey': '$w2Label.asset.linked_record',
  });
  (_ui(bundle)['detailFields'] as List).add('linked_record');
  (_ui(bundle)['formFields'] as List).add('linked_record');
  (bundle['englishCatalog'] as Map<String, dynamic>)[
        '$w2Label.asset.linked_record'
      ] =
      'Linked record';
}

Future<void> main() async {
  final cases = W2Cases();

  await cases.run(
    'S085-CORE-META-01',
    'S085',
    'Legacy summaries default cleanly and S084 detail definitions retain their projection through S085 metadata round-trip',
    () {
      final summaryBundle = ExtensionBundle.fromJson(w2BundleJson());
      final legacySummary = summaryBundle.reports.single;
      w2Expect(
        legacySummary.reportType == 'summary' &&
            legacySummary.detailFields.isEmpty &&
            legacySummary.schemaVersion == 1 &&
            legacySummary.toJson()['schemaVersion'] == 1,
        'A legacy report must keep the S084-compatible summary defaults.',
      );
      w2Equal(
        legacySummary.resolveParameterFilters(
          suppliedValues: {'name': 'Widget'},
          sourceDocType: summaryBundle.docTypes.single,
        ),
        {'name': 'Widget'},
        'Legacy S084 filters must retain field-keyed runtime behavior.',
      );
      final legacyDetailBundle = w2BundleJson();
      _addDecimalField(legacyDetailBundle);
      _report(legacyDetailBundle)
        ..['reportType'] = 'detail'
        ..['detailFields'] = ['name', 'amount']
        ..['groupBy'] = null
        ..['sortBy'] = 'amount'
        ..['aggregates'] = <Object>[];
      final legacyDetail = ExtensionBundle.fromJson(legacyDetailBundle).reports.single;
      w2Expect(
        legacyDetail.schemaVersion == ReportDefinition.legacySchemaVersion &&
            legacyDetail.reportType == 'detail' &&
            legacyDetail.detailFields.join(',') == 'name,amount' &&
            ReportDefinition.fromJson(
                  legacyDetail.toJson(),
                  moduleId: w2Module,
                  docTypes: ExtensionBundle.fromJson(legacyDetailBundle).docTypes,
                ).detailFields.join(',') ==
                'name,amount',
        'Legacy schema v1 must preserve S084 detail projections and round-trip.',
      );
      final versionOneWithS085 = w2Copy(w2BundleJson());
      _report(versionOneWithS085)['parameters'] = <Object>[];
      w2Contract(
        () => ExtensionBundle.fromJson(versionOneWithS085),
        code: 'INVALID_REPORT',
      );
      final unsupportedVersion = w2Copy(w2BundleJson());
      _report(unsupportedVersion)['schemaVersion'] =
          ReportDefinition.currentSchemaVersion + 1;
      w2Contract(
        () => ExtensionBundle.fromJson(unsupportedVersion),
        code: 'INVALID_REPORT',
      );
      final invalidVersion = w2Copy(w2BundleJson());
      _report(invalidVersion)['schemaVersion'] = 0;
      w2Contract(
        () => ExtensionBundle.fromJson(invalidVersion),
        code: 'INVALID_REPORT',
      );
      final nullVersion = w2Copy(w2BundleJson());
      _report(nullVersion)['schemaVersion'] = null;
      w2Contract(
        () => ExtensionBundle.fromJson(nullVersion),
        code: 'INVALID_REPORT',
      );

      final source = w2BundleJson();
      _addDecimalField(source);
      final detail = _report(source);
      detail
        ..['schemaVersion'] = ReportDefinition.currentSchemaVersion
        ..['reportType'] = 'detail'
        ..['filters'] = ['name']
        ..['groupBy'] = null
        ..['sortBy'] = 'amount'
        ..['detailFields'] = ['name', 'amount']
        ..['aggregates'] = <Object>[]
        ..['parameters'] = [
          {
            'id': 'asset_name',
            'field': 'name',
            'type': 'text',
            'required': true,
          },
        ]
        ..['calculatedColumns'] = [
          {
            'id': 'amount_twice',
            'label': 'Amount twice',
            'labelKey': '$w2Label.report.amount_twice',
            'operation': 'multiply',
            'left': 'amount',
            'right': 'amount',
          },
        ];
      final bundle = ExtensionBundle.fromJson(source);
      final report = bundle.reports.single;
      w2Expect(
        report.reportType == 'detail' &&
            report.detailFields.join(',') == 'name,amount' &&
            report.aggregates.isEmpty &&
            report.parameters.single.type == 'text' &&
            report.calculatedColumns.single.id == 'amount_twice',
        'S085 metadata must not erase the S084 detail projection or typed extensions.',
      );
      final serialized = report.toJson();
      final restored = ReportDefinition.fromJson(
        serialized,
        moduleId: w2Module,
        docTypes: bundle.docTypes,
      );
      w2Equal(
        restored.toJson(),
        serialized,
        'A detail report with S085 metadata must round-trip through its shared definition.',
      );
      final importedBundle = ExtensionBundle.fromJson(bundle.toJson());
      w2Expect(
        importedBundle.reports.single.schemaVersion ==
                ReportDefinition.currentSchemaVersion &&
            importedBundle.reports.single.detailFields.join(',') ==
                'name,amount',
        'Package export/import must preserve the report schema version and S084 detail fields.',
      );
      final detailResult = report.evaluateCalculatedColumns(
        declaredOutputs: {'name': 'Widget', 'amount': 12.34},
        sourceDocType: bundle.docTypes.single,
        readableFields: {'name', 'amount'},
      );
      w2Expect(
        detailResult['amount_twice'] == 152.2756,
        'Detail formulas must evaluate from declared detail output fields.',
      );
      w2Contract(
        () => report.evaluateCalculatedColumns(
          declaredOutputs: {
            'name': 'Widget',
            'amount': 12.34,
            'secret': 900,
          },
          sourceDocType: bundle.docTypes.single,
          readableFields: {'name', 'amount'},
        ),
        code: 'INVALID_REPORT',
      );
      final hiddenOperand = w2Copy(source);
      final hiddenReport = _report(hiddenOperand);
      hiddenReport['detailFields'] = ['name'];
      ((hiddenReport['calculatedColumns'] as List).single
          as Map<String, dynamic>)['left'] = 'amount';
      w2Contract(
        () => ExtensionBundle.fromJson(hiddenOperand),
        code: 'INVALID_REPORT',
      );

      final protectedSource = w2BundleJson();
      _addDecimalField(protectedSource);
      _addProtectedDecimalField(protectedSource);
      final protectedReport = _report(protectedSource);
      protectedReport
        ..['schemaVersion'] = ReportDefinition.currentSchemaVersion
        ..['reportType'] = 'detail'
        ..['filters'] = <String>[]
        ..['groupBy'] = null
        ..['sortBy'] = null
        ..['detailFields'] = ['amount', 'private_amount']
        ..['aggregates'] = <Object>[]
        ..['calculatedColumns'] = [
          {
            'id': 'combined_amount',
            'label': 'Combined amount',
            'labelKey': '$w2Label.report.combined_amount',
            'operation': 'add',
            'left': 'private_amount',
            'right': 'amount',
          },
        ];
      final protectedBundle = ExtensionBundle.fromJson(protectedSource);
      w2Contract(
        () => protectedBundle.reports.single.evaluateCalculatedColumns(
          declaredOutputs: {'amount': 12.34, 'private_amount': 9.00},
          sourceDocType: protectedBundle.docTypes.single,
          readableFields: {'amount'},
        ),
        code: 'PERMISSION_DENIED',
      );
      w2Expect(
        protectedBundle.reports.single
                .evaluateCalculatedColumns(
                  declaredOutputs: {
                    'amount': 12.34,
                    'private_amount': 9.00,
                  },
                  sourceDocType: protectedBundle.docTypes.single,
                  readableFields: {'amount', 'private_amount'},
                )['combined_amount'] ==
            21.34,
        'A declared protected numeric output may feed a formula only when present in the authenticated readable-field mask.',
      );
    },
  );

  await cases.run(
    'S085-CORE-META-02',
    'S085',
    'Parameters are bounded typed bindings to declared report filters',
    () {
      final source = w2BundleJson();
      final report = _report(source);
      report['schemaVersion'] = ReportDefinition.currentSchemaVersion;
      report['parameters'] = [
        {
          'id': 'asset_name',
          'field': 'name',
          'type': 'text',
          'required': true,
        },
      ];
      final valid = ExtensionBundle.fromJson(source).reports.single;
      w2Expect(
        valid.parameters.single.field == 'name' &&
            valid.parameters.single.required,
        'A declared text filter must accept its matching required parameter.',
      );
      final sourceDocType = ExtensionBundle.fromJson(source).docTypes.single;
      w2Equal(
        valid.resolveParameterFilters(
          suppliedValues: {'asset_name': 'Widget'},
          sourceDocType: sourceDocType,
        ),
        {'name': 'Widget'},
        'A valid typed parameter must be applied to its declared filter field.',
      );
      final queryPlan = valid.buildAggregatePlan(
        suppliedValues: {'asset_name': 'Widget'},
        sourceDocType: sourceDocType,
      );
      w2Expect(
        queryPlan.filters.single.field.key == 'asset.name' &&
            queryPlan.filters.single.equals == 'Widget',
        'Validated parameter values must become typed aggregate filters.',
      );
      w2Contract(
        () => valid.resolveParameterFilters(
          suppliedValues: const {},
          sourceDocType: sourceDocType,
        ),
        code: 'INVALID_REPORT',
      );
      w2Contract(
        () => valid.resolveParameterFilters(
          suppliedValues: {'asset_name': 42},
          sourceDocType: sourceDocType,
        ),
        code: 'INVALID_REPORT',
      );
      w2Contract(
        () => valid.resolveParameterFilters(
          suppliedValues: {'asset_name': List.filled(121, 'x').join()},
          sourceDocType: sourceDocType,
        ),
        code: 'INVALID_REPORT',
      );
      w2Contract(
        () => valid.resolveParameterFilters(
          suppliedValues: {'untrusted_parameter': 'Widget'},
          sourceDocType: sourceDocType,
        ),
        code: 'INVALID_REPORT',
      );

      final wrongType = w2Copy(source);
      ((_report(wrongType)['parameters'] as List).single
          as Map<String, dynamic>)['type'] = 'integer';
      w2Contract(() => ExtensionBundle.fromJson(wrongType), code: 'INVALID_REPORT');

      final notAFilter = w2Copy(source);
      ((_report(notAFilter)['parameters'] as List).single
          as Map<String, dynamic>)['field'] = 'secret';
      w2Contract(() => ExtensionBundle.fromJson(notAFilter), code: 'INVALID_REPORT');

      final tooManyFilters = w2Copy(source);
      _report(tooManyFilters)['filters'] = List<String>.generate(
        ReportDefinition.maxFilters + 1,
        (index) => 'field_$index',
      );
      w2Contract(
        () => ExtensionBundle.fromJson(tooManyFilters),
        code: 'INVALID_REPORT',
      );

      final tooManyParameters = w2Copy(source);
      _report(tooManyParameters)['parameters'] = List<Map<String, dynamic>>.generate(
        ReportDefinition.maxParameters + 1,
        (index) => {
          'id': 'name_filter_$index',
          'field': 'name',
          'type': 'text',
          'required': false,
        },
      );
      w2Contract(
        () => ExtensionBundle.fromJson(tooManyParameters),
        code: 'INVALID_REPORT',
      );
    },
  );

  await cases.run(
    'S085-CORE-META-03',
    'S085',
    'Calculated columns accept bounded numeric outputs and reject foreign labels or undeclared operands',
    () {
      final source = w2BundleJson();
      _addDecimalField(source);
      final report = _report(source);
      report['schemaVersion'] = ReportDefinition.currentSchemaVersion;
      report['aggregates'] = [
        {
          'id': 'count',
          'operation': 'count',
          'label': 'Count',
          'labelKey': '$w2Label.report.count.value',
        },
        {
          'id': 'amount_total',
          'operation': 'sum',
          'field': 'amount',
          'label': 'Amount total',
          'labelKey': '$w2Label.report.amount_total',
        },
      ];
      report['calculatedColumns'] = [
        {
          'id': 'amount_per_asset',
          'label': 'Amount per asset',
          'labelKey': '$w2Label.report.amount_per_asset',
          'operation': 'divide',
          'left': 'amount_total',
          'right': 'count',
        },
      ];
      (source['englishCatalog'] as Map<String, dynamic>)
        ..['$w2Label.report.amount_total'] = 'Amount total'
        ..['$w2Label.report.amount_per_asset'] = 'Amount per asset';
      final valid = ExtensionBundle.fromJson(source).reports.single;
      w2Expect(
        valid.calculatedColumns.single.operation == 'divide',
        'A calculated column must bind declared numeric aggregate outputs.',
      );
      w2Expect(
        valid.evaluateCalculatedColumns(
              declaredOutputs: {
                'name': 'Widget',
                'count': 2,
                'amount_total': '12.50',
              },
              sourceDocType: ExtensionBundle.fromJson(source).docTypes.single,
              readableFields: {'name', 'amount'},
            )['amount_per_asset'] ==
            6.25,
        'Summary formulas must evaluate exact declared aggregate outputs.',
      );
      w2Contract(
        () => valid.evaluateCalculatedColumns(
          declaredOutputs: {
            'name': 'Widget',
            'count': 0,
            'amount_total': '12.50',
          },
          sourceDocType: ExtensionBundle.fromJson(source).docTypes.single,
          readableFields: {'name', 'amount'},
        ),
        code: 'INVALID_REPORT',
      );
      w2Contract(
        () => valid.evaluateCalculatedColumns(
          declaredOutputs: {
            'name': 'Widget',
            'count': 3,
            'amount_total': '12.50',
          },
          sourceDocType: ExtensionBundle.fromJson(source).docTypes.single,
          readableFields: {'name', 'amount'},
        ),
        code: 'INVALID_REPORT',
      );

      final foreignLabel = w2Copy(source);
      ((_report(foreignLabel)['calculatedColumns'] as List).single
          as Map<String, dynamic>)['labelKey'] =
          'extension.other_module.report.amount_per_asset';
      w2Contract(
        () => ExtensionBundle.fromJson(foreignLabel),
        code: 'INVALID_REPORT',
      );

      final unknownOperand = w2Copy(source);
      ((_report(unknownOperand)['calculatedColumns'] as List).single
          as Map<String, dynamic>)['left'] = 'unapproved_total';
      w2Contract(
        () => ExtensionBundle.fromJson(unknownOperand),
        code: 'INVALID_REPORT',
      );
    },
  );

  await cases.run(
    'S085-CORE-META-04',
    'S085',
    'Extension bundle dependency IDs authorize only declared cross-application report relationships',
    () {
      final source = w2BundleJson();
      _addCrossAppReference(source);
      final manifest = source['manifest'] as Map<String, dynamic>;
      manifest['dependencies'] = [_targetModule];
      source['dependencyVersions'] = {_targetModule: '1.2.0'};
      _report(source)
        ..['schemaVersion'] = ReportDefinition.currentSchemaVersion
        ..['relationshipFields'] = ['linked_record']
        ..['relationshipJoinPath'] = ['asset_customer']
        ..['relationshipJoins'] = [
          {
            'id': 'asset_customer',
            'fromModuleId': w2Module,
            'fromDocType': 'Asset',
            'fromField': 'linked_record',
            'toModuleId': _targetModule,
            'toDocType': 'TargetRecord',
            'toField': aggregateRecordIdJoinKey,
          },
        ];

      final bundle = ExtensionBundle.fromJson(source);
      w2Expect(
        bundle.reports.single.relationshipFields.single == 'linked_record' &&
            bundle.reports.single.relationshipJoinPath.single ==
                'asset_customer' &&
            bundle.reports.single.relationshipJoins.single.toDocType ==
                'TargetRecord' &&
            bundle.dependencyVersions.containsKey(_targetModule),
        'The bundle must pass its declared dependency IDs into report validation.',
      );
      final restoredRelationship = ReportDefinition.fromJson(
        bundle.reports.single.toJson(),
        moduleId: w2Module,
        docTypes: bundle.docTypes,
        dependencyModuleIds: bundle.dependencyVersions.keys.toSet(),
        dependencyVersions: bundle.dependencyVersions,
      );
      w2Expect(
        restoredRelationship.relationshipJoins.single.toField ==
                aggregateRecordIdJoinKey &&
            restoredRelationship.dependencyVersions[_targetModule] == '1.2.0',
        'Report import/export must preserve the concrete join target and dependency minimum.',
      );
      final plan = bundle.reports.single.buildAggregatePlan(
        suppliedValues: const {},
        sourceDocType: bundle.docTypes.single,
      );
      w2Expect(
        plan.joinPath.single == 'asset_customer',
        'Declared relationships must be handed to the existing authorized join plan.',
      );
      const executor = AggregateQueryExecutor();
      final schema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'asset',
            fields: [
              AggregateFieldDefinition(
                name: 'name',
                type: AggregateFieldType.text,
              ),
              AggregateFieldDefinition(
                name: 'linked_record',
                type: AggregateFieldType.text,
              ),
            ],
          ),
          AggregateTableDefinition(
            name: 'targetrecord',
            fields: [
              AggregateFieldDefinition(
                name: 'display_name',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
        joins: [
          AggregateJoinDefinition(
            id: 'asset_customer',
            fromTable: 'asset',
            fromField: 'linked_record',
            toTable: 'targetrecord',
            toField: aggregateRecordIdJoinKey,
          ),
        ],
      );
      bundle.reports.single.validateRelationshipSchema(
        schema: schema,
        plan: plan,
        tablesByModuleAndDocType: {
          '$w2Module/Asset': 'asset',
          '$_targetModule/TargetRecord': 'targetrecord',
        },
        installedDependencyVersions: {_targetModule: '1.2.0'},
      );
      final wrongTargetSchema = AggregateSchema(
        tables: schema.tables,
        joins: [
          AggregateJoinDefinition(
            id: 'asset_customer',
            fromTable: 'asset',
            fromField: 'linked_record',
            toTable: 'targetrecord',
            toField: 'display_name',
          ),
        ],
      );
      w2Contract(
        () => bundle.reports.single.validateRelationshipSchema(
          schema: wrongTargetSchema,
          plan: plan,
          tablesByModuleAndDocType: {
            '$w2Module/Asset': 'asset',
            '$_targetModule/TargetRecord': 'targetrecord',
          },
          installedDependencyVersions: {_targetModule: '1.2.0'},
        ),
        code: 'INVALID_REPORT',
      );
      final result = executor.execute(
        schema: schema,
        plan: plan,
        data: [
          AggregateTableData(
            tableName: 'asset',
            rows: [
              AggregateInputRow(
                id: 'asset-1',
                values: {'name': 'Widget', 'linked_record': 'target-1'},
              ),
            ],
          ),
          AggregateTableData(
            tableName: 'targetrecord',
            rows: [
              AggregateInputRow(
                id: 'target-1',
                values: {'display_name': 'Target'},
              ),
            ],
          ),
        ],
        access: AggregateAccessScope(
          allowedRowIds: {
            'asset': {'asset-1'},
            'targetrecord': {'target-1'},
          },
          readableFields: {
            'asset': {'name', 'linked_record'},
            'targetrecord': {'display_name'},
          },
        ),
      );
      w2Expect(
        result.groups.single['count'] == 1,
        'The metadata handoff must run through the existing aggregate executor.',
      );
      w2Contract(
        () => executor.execute(
          schema: schema,
          plan: plan,
          data: [
            AggregateTableData(
              tableName: 'asset',
              rows: [
                AggregateInputRow(
                  id: 'asset-1',
                  values: {'name': 'Widget', 'linked_record': 'target-1'},
                ),
              ],
            ),
            AggregateTableData(
              tableName: 'targetrecord',
              rows: [
                AggregateInputRow(
                  id: 'target-1',
                  values: {'display_name': 'Target'},
                ),
              ],
            ),
          ],
          access: AggregateAccessScope(
            allowedRowIds: {
              'asset': {'asset-1'},
              'targetrecord': {'target-1'},
            },
            readableFields: {
              'asset': {'name'},
              'targetrecord': {'display_name'},
            },
          ),
        ),
        code: 'INVALID_AGGREGATE',
      );
      w2Contract(
        () => bundle.reports.single.validateRelationshipSchema(
          schema: schema,
          plan: plan,
          tablesByModuleAndDocType: {
            '$w2Module/Asset': 'asset',
            '$_targetModule/TargetRecord': 'different_target_table',
          },
          installedDependencyVersions: {_targetModule: '1.2.0'},
        ),
        code: 'INVALID_REPORT',
      );
      w2Contract(
        () => bundle.reports.single.validateRelationshipSchema(
          schema: schema,
          plan: plan,
          tablesByModuleAndDocType: {
            '$w2Module/Asset': 'asset',
            '$_targetModule/TargetRecord': 'targetrecord',
          },
          installedDependencyVersions: {_targetModule: '1.1.9'},
        ),
        code: 'INVALID_REPORT',
      );
      final withoutDependency = w2Copy(source);
      (withoutDependency['manifest'] as Map<String, dynamic>)['dependencies'] =
          <String>[];
      withoutDependency['dependencyVersions'] = <String, String>{};
      w2Contract(
        () => ExtensionBundle.fromJson(withoutDependency),
        code: 'INVALID_REPORT',
      );
      final wrongDeclaredTarget = w2Copy(source);
      final wrongJoin =
          (_report(wrongDeclaredTarget)['relationshipJoins'] as List).single
              as Map<String, dynamic>;
      wrongJoin['toDocType'] = 'UnrelatedRecord';
      w2Contract(
        () => ExtensionBundle.fromJson(wrongDeclaredTarget),
        code: 'INVALID_REPORT',
      );
    },
  );
}
