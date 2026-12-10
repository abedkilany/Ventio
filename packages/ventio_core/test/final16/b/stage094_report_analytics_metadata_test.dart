// S094 report analytics metadata contract definitions. NOT_RUN under D-FINAL16-010.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:ventio_core/ventio_core.dart';

import '../../support/wave2_fixtures.dart';

Map<String, dynamic> _copy(Map<String, dynamic> value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

Map<String, dynamic> _analyticsBundle({
  String kind = 'pivot',
  String? rowField = 'region',
  String? columnField = 'period',
  String? measureId = 'count',
  List<String> periods = const [],
}) {
  final bundle = w2BundleJson();
  final asset = (bundle['docTypes'] as List).single as Map<String, dynamic>;
  final fields = asset['fields'] as List;
  fields.addAll([
    {
      'name': 'region',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Region',
      'labelKey': '$w2Label.region',
    },
    {
      'name': 'period',
      'type': 'text',
      'required': false,
      'maxLength': 64,
      'label': 'Period',
      'labelKey': '$w2Label.period',
    },
    {
      'name': 'issuedOn',
      'type': 'date',
      'required': false,
      'label': 'Issued on',
      'labelKey': '$w2Label.issued_on',
    },
    {
      'name': 'issuedAt',
      'type': 'datetime',
      'required': false,
      'label': 'Issued at',
      'labelKey': '$w2Label.issued_at',
    },
    {
      'name': 'money',
      'type': 'currency',
      'required': false,
      'label': 'Money',
      'labelKey': '$w2Label.money',
    },
    {
      'name': 'amount',
      'type': 'decimal',
      'precision': 3,
      'required': false,
      'label': 'Amount',
      'labelKey': '$w2Label.amount',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': '$w2Label.lines',
    },
  ]);
  final catalog = bundle['englishCatalog'] as Map<String, dynamic>;
  catalog.addAll({
    '$w2Label.region': 'Region',
    '$w2Label.period': 'Period',
    '$w2Label.issued_on': 'Issued on',
    '$w2Label.issued_at': 'Issued at',
    '$w2Label.money': 'Money',
    '$w2Label.amount': 'Amount',
    '$w2Label.lines': 'Lines',
  });
  final report = (bundle['reports'] as List).single as Map<String, dynamic>;
  (report['aggregates'] as List).add({
    'id': 'amount_total',
    'operation': 'sum',
    'field': 'amount',
    'label': 'Amount total',
    'labelKey': '$w2Label.report.amount_total',
  });
  catalog['$w2Label.report.amount_total'] = 'Amount total';
  report
    ..['schemaVersion'] = ReportDefinition.currentSchemaVersion
    ..['parameters'] = <Object>[]
    ..['calculatedColumns'] = <Object>[]
    ..['analytics'] = {
      'schemaVersion': 1,
      'kind': kind,
      if (rowField != null) 'rowField': rowField,
      if (columnField != null) 'columnField': columnField,
      if (measureId != null) 'measureId': measureId,
      'periods': periods,
    };
  return bundle;
}

void main() {
  test('typed analytics metadata round-trips on summary reports', () {
    final source = _analyticsBundle();
    final parsed = ExtensionBundle.fromJson(source);
    final serialized = parsed.toJson();
    final restored = ExtensionBundle.fromJson(serialized);

    expect(
      (restored.toJson()['reports'] as List).single,
      (serialized['reports'] as List).single,
    );
    expect(
      ((serialized['reports'] as List).single
          as Map<String, dynamic>)['analytics'],
      ((source['reports'] as List).single as Map<String, dynamic>)['analytics'],
    );
    expect(restored.reports.single.toJson()['analytics'], {
      'schemaVersion': 1,
      'kind': 'pivot',
      'rowField': 'region',
      'columnField': 'period',
      'measureId': 'count',
      'outputScale': 2,
    });
  });

  test(
    'analytics metadata rejects detail reports and undeclared or protected fields',
    () {
      final detail = _analyticsBundle();
      final detailReport =
          (detail['reports'] as List).single as Map<String, dynamic>;
      detailReport
        ..['reportType'] = 'detail'
        ..['groupBy'] = null
        ..['sortBy'] = 'name'
        ..['aggregates'] = <Object>[]
        ..['detailFields'] = ['name'];
      expect(
        () => ExtensionBundle.fromJson(detail),
        throwsA(isA<ContractError>()),
      );

      final undeclared = _analyticsBundle(rowField: 'missing_field');
      expect(
        () => ExtensionBundle.fromJson(undeclared),
        throwsA(isA<ContractError>()),
      );

      // `secret` is a declared text field but carries field-level read permission.
      final protected = _analyticsBundle(rowField: 'secret');
      expect(
        () => ExtensionBundle.fromJson(protected),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'currency sums are rejected at installed report metadata validation',
    () {
      final bundle = _analyticsBundle();
      final aggregates =
          ((bundle['reports'] as List).single
                  as Map<String, dynamic>)['aggregates']
              as List;
      aggregates.add({
        'id': 'money_total',
        'operation': 'sum',
        'field': 'money',
        'label': 'Money total',
        'labelKey': '$w2Label.money_total',
      });
      (bundle['englishCatalog']
              as Map<String, dynamic>)['$w2Label.money_total'] =
          'Money total';
      expect(
        () => ExtensionBundle.fromJson(bundle),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'currency and table fields cannot be analytics dimensions or periods',
    () {
      for (final field in ['money', 'lines']) {
        final dimension = _analyticsBundle(rowField: field);
        expect(
          () => ExtensionBundle.fromJson(dimension),
          throwsA(isA<ContractError>()),
        );
        final period = _analyticsBundle(
          kind: 'trend',
          rowField: null,
          columnField: field,
          periods: const ['2026-01', '2026-02'],
        );
        expect(
          () => ExtensionBundle.fromJson(period),
          throwsA(isA<ContractError>()),
        );
      }
    },
  );

  test(
    'period operations require explicit unique keys on declared text fields',
    () {
      final valid = ExtensionBundle.fromJson(
        _analyticsBundle(
          kind: 'periodComparison',
          rowField: null,
          periods: const ['FY26-Q1', 'FY26-Q2'],
        ),
      );
      expect(
        valid.reports.single.toJson()['analytics'],
        containsPair('periods', ['FY26-Q1', 'FY26-Q2']),
      );

      for (final periods in [
        <String>[],
        <String>['FY26-Q1', 'FY26-Q1'],
      ]) {
        final invalid = _analyticsBundle(
          kind: 'periodComparison',
          rowField: null,
          periods: periods,
        );
        expect(
          () => ExtensionBundle.fromJson(invalid),
          throwsA(isA<ContractError>()),
        );
      }
    },
  );

  test('period operations support validated date typed fields', () {
    final valid = _analyticsBundle(
      kind: 'periodComparison',
      rowField: null,
      columnField: 'issuedOn',
      periods: const ['2026-01-01', '2026-01-02'],
    );
    expect(() => ExtensionBundle.fromJson(valid), returnsNormally);

    final validDateTime = _analyticsBundle(
      kind: 'trend',
      rowField: null,
      columnField: 'issuedAt',
      periods: const ['2026-01-01T00:00:00Z', '2026-01-02T00:00:00+00:00'],
    );
    expect(() => ExtensionBundle.fromJson(validDateTime), returnsNormally);

    final invalid = _analyticsBundle(
      kind: 'trend',
      rowField: null,
      columnField: 'issuedOn',
      periods: const ['not-a-date', '2026-01-02'],
    );
    expect(
      () => ExtensionBundle.fromJson(invalid),
      throwsA(isA<ContractError>()),
    );

    final invalidDateTime = _analyticsBundle(
      kind: 'trend',
      rowField: null,
      columnField: 'issuedAt',
      periods: const ['2026-01-01T00:00:00', '2026-01-02T00:00:00Z'],
    );
    expect(
      () => ExtensionBundle.fromJson(invalidDateTime),
      throwsA(isA<ContractError>()),
    );
  });

  test('datetime report filters canonicalize equal instants to UTC', () {
    final source = _analyticsBundle();
    final reportJson =
        (source['reports'] as List).single as Map<String, dynamic>;
    reportJson['filters'] = ['issuedAt'];
    final bundle = ExtensionBundle.fromJson(source);
    final report = bundle.reports.single;
    final docType = bundle.docTypes.single;

    expect(
      report.resolveParameterFilters(
        suppliedValues: const {'issuedAt': '2026-01-01T03:00:00+03:00'},
        sourceDocType: docType,
      )['issuedAt'],
      '2026-01-01T00:00:00.000Z',
    );
    expect(
      () => report.resolveParameterFilters(
        suppliedValues: const {'issuedAt': '2026-01-01T03:00:00'},
        sourceDocType: docType,
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('multi-key plans use stable IDs and preserve ordinary groupBy', () {
    final parsed = ExtensionBundle.fromJson(_analyticsBundle());
    final report = parsed.reports.single;
    final first = report.buildAggregatePlan(
      suppliedValues: const {},
      sourceDocType: parsed.docTypes.single,
    );
    final second = report.buildAggregatePlan(
      suppliedValues: const {},
      sourceDocType: parsed.docTypes.single,
    );

    expect(report.groupBy, 'name');
    expect(first.groupBy.map((key) => key.id).toList(), [
      'ventio_group',
      'ventio_group_1',
      'ventio_group_2',
    ]);
    expect(
      second.groupBy.map((key) => key.id),
      first.groupBy.map((key) => key.id),
    );
    expect(first.analyticsGroupKeyIdsByField, {
      'region': 'ventio_group_1',
      'period': 'ventio_group_2',
    });
    expect(
      first.analyticsMeasureShapesById['count']?.kind,
      AggregateMeasureResultKind.integer,
    );
    expect(
      first.analyticsMeasureShapesById['amount_total']?.kind,
      AggregateMeasureResultKind.decimal,
    );
    expect(first.analyticsMeasureShapesById['amount_total']?.scale, 3);
    expect(first.groupBy.map((key) => key.field.field).toList(), [
      'name',
      'region',
      'period',
    ]);

    final collidedJson = _analyticsBundle();
    final aggregates =
        ((collidedJson['reports'] as List).single as Map)['aggregates'] as List;
    final collisionAggregate = aggregates.cast<Map>().singleWhere(
      (aggregate) => aggregate['id'] == 'amount_total',
    );
    collisionAggregate['id'] = 'ventio_group_1';
    final collided = ExtensionBundle.fromJson(collidedJson);
    final collisionPlan = collided.reports.single.buildAggregatePlan(
      suppliedValues: const {},
      sourceDocType: collided.docTypes.single,
    );
    expect(
      collisionPlan.analyticsGroupKeyIdsByField['region'],
      'ventio_group_1_',
    );
  });
}
