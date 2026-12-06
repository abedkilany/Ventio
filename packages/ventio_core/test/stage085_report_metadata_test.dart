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
            legacySummary.detailFields.isEmpty,
        'A legacy report must keep the S084-compatible summary defaults.',
      );

      final source = w2BundleJson();
      _addDecimalField(source);
      final detail = _report(source);
      detail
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
    },
  );

  await cases.run(
    'S085-CORE-META-02',
    'S085',
    'Parameters are bounded typed bindings to declared report filters',
    () {
      final source = w2BundleJson();
      final report = _report(source);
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
      final valid = ExtensionBundle.fromJson(source).reports.single;
      w2Expect(
        valid.calculatedColumns.single.operation == 'divide',
        'A calculated column must bind declared numeric aggregate outputs.',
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
      _report(source)['relationshipFields'] = ['linked_record'];

      final bundle = ExtensionBundle.fromJson(source);
      w2Expect(
        bundle.reports.single.relationshipFields.single == 'linked_record' &&
            bundle.dependencyVersions.containsKey(_targetModule),
        'The bundle must pass its declared dependency IDs into report validation.',
      );
      final withoutDependency = w2Copy(source);
      (withoutDependency['manifest'] as Map<String, dynamic>)['dependencies'] =
          <String>[];
      withoutDependency['dependencyVersions'] = <String, String>{};
      w2Contract(
        () => ExtensionBundle.fromJson(withoutDependency),
        code: 'INVALID_REPORT',
      );
    },
  );
}
