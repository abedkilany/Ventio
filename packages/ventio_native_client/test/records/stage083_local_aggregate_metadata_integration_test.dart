// S083 real installed-metadata joins and report runner integration. NOT_RUN.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

import '../../../ventio_core/test/support/wave2_fixtures.dart';

Map<String, dynamic> _bundleJson() {
  final source = w2BundleJson();
  final manifest = source['manifest'] as Map<String, dynamic>;
  (manifest['docTypes'] as List).add('Customer');
  final catalog = source['englishCatalog'] as Map<String, dynamic>;
  catalog['$w2Label.customer'] = 'Customer';
  catalog['$w2Label.customer_name'] = 'Customer name';
  catalog['$w2Label.customer_ref'] = 'Customer';
  catalog['$w2Label.report.detail'] = 'Asset details';
  catalog['$w2Label.report.summary'] = 'Asset totals';
  catalog['$w2Label.report.summary.count'] = 'Assets';
  catalog['$w2Label.asset.happened_at'] = 'Happened at';

  final asset = (source['docTypes'] as List).first as Map<String, dynamic>;
  (asset['fields'] as List).add({
    'name': 'customerRef',
    'type': 'reference',
    'referenceTo': 'Customer',
    'required': true,
    'label': 'Customer',
    'labelKey': '$w2Label.customer_ref',
  });
  (asset['fields'] as List).add({
    'name': 'happenedAt',
    'type': 'datetime',
    'required': false,
    'label': 'Happened at',
    'labelKey': '$w2Label.asset.happened_at',
  });
  ((asset['ui'] as Map<String, dynamic>)['listColumns'] as List).add(
    'customerRef',
  );
  ((asset['ui'] as Map<String, dynamic>)['formFields'] as List).add(
    'customerRef',
  );
  ((asset['ui'] as Map<String, dynamic>)['detailFields'] as List).add(
    'customerRef',
  );

  (source['docTypes'] as List).add({
    'name': 'Customer',
    'moduleId': w2Module,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Customer',
    'labelKey': '$w2Label.customer',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': '$w2Permission.customer.read',
      'create': '$w2Permission.customer.create',
      'update': '$w2Permission.customer.update',
    },
    'fields': [
      {
        'name': 'name',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Customer name',
        'labelKey': '$w2Label.customer_name',
      },
    ],
    'ui': {
      'listColumns': ['name'],
      'formFields': ['name'],
      'detailFields': ['name'],
    },
  });
  source['reports'] = [
    {
      'id': 'asset_details',
      'docType': 'Asset',
      'label': 'Asset details',
      'labelKey': '$w2Label.report.detail',
      'filters': ['customerRef'],
      'sortBy': 'name',
      'descending': false,
      'reportType': 'detail',
      'detailFields': ['name', 'customerRef'],
      'aggregates': <Object>[],
    },
    {
      'id': 'asset_summary',
      'docType': 'Asset',
      'label': 'Asset totals',
      'labelKey': '$w2Label.report.summary',
      'filters': ['customerRef'],
      'groupBy': 'customerRef',
      'sortBy': 'count',
      'descending': true,
      'aggregates': [
        {
          'id': 'count',
          'operation': 'count',
          'label': 'Assets',
          'labelKey': '$w2Label.report.summary.count',
        },
      ],
    },
    {
      'id': 'asset_periods',
      'docType': 'Asset',
      'label': 'Asset totals by period',
      'labelKey': '$w2Label.report.summary',
      'filters': <String>[],
      // Keep an ordinary report grouping field alongside the analytics period
      // field. The runtime plan must preserve both without regenerating or
      // colliding analytics group IDs.
      'groupBy': 'name',
      'descending': false,
      'reportType': 'summary',
      'detailFields': <String>[],
      'aggregates': [
        {
          // Deliberately collides with the first preferred analytics group
          // ID so the installed-plan/runtime path exercises the collision
          // resolution asserted by the Core metadata source cases.
          'id': 'ventio_group_1',
          'operation': 'count',
          'label': 'Assets',
          'labelKey': '$w2Label.report.summary.count',
        },
      ],
      'analytics': {
        'schemaVersion': 1,
        'kind': 'periodComparison',
        'columnField': 'happenedAt',
        'measureId': 'ventio_group_1',
        'periods': ['2026-03-01T00:00:00-05:00', '2026-03-02T00:00:00-05:00'],
        'outputScale': 2,
      },
    },
  ];
  return source;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S083-INTEGRATION01 resolves installed references and runs saved detail/summary reports',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's083-aggregate-',
      );
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}/workspace.sqlite',
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S083 workspace',
        ownerDisplayName: 'S083 owner',
        username: 'owner',
        password: 'S083-local-owner-password-44!',
      );
      await store.installBundle(ExtensionBundle.fromJson(_bundleJson()));
      await store.activate(w2Module);

      const scope = RecordScope(
        organizationId: 'org-s083',
        companyId: 'co-s083',
        branchId: 'branch-s083',
      );
      final customer = await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Customer',
        scope: scope,
        recordId: w2Id(831),
        values: {'name': 'North'},
      );
      final asset = await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        recordId: w2Id(832),
        values: {'name': 'Forklift', 'customerRef': customer.recordId},
      );

      final joinDigest = sha256
          .convert(utf8.encode('$w2Module/Asset.customerRef->Customer'))
          .toString();
      final joined = await store.aggregates.execute(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        plan: AggregateQueryPlan(
          sourceTable: 'asset',
          joinPath: ['ref_${joinDigest.substring(0, 32)}'],
          groupBy: const [
            AggregateGroupKey(
              id: 'customer_name',
              field: AggregateFieldRef(table: 'customer', field: 'name'),
            ),
          ],
          measures: const [
            AggregateMeasure(id: 'count', operation: AggregateOperation.count),
          ],
        ),
      );
      expect(joined.groups.single['customer_name'], 'North');
      expect(joined.groups.single['count'], 1);

      final reports = LocalSampleReportService(store);
      final detailFilters = {'customerRef': customer.recordId};
      final detailsFuture = reports.run(
        moduleId: w2Module,
        reportId: 'asset_details',
        scope: scope,
        filters: detailFilters,
      );
      detailFilters['customerRef'] = 'changed-before-query-completes';
      final details = await detailsFuture;
      expect(details.rowCount, 1);
      expect(details.appliedFilters, {'customerRef': customer.recordId});
      expect(details.rows.single.recordId, asset.recordId);
      expect(details.rows.single.values, {
        'name': 'Forklift',
        'customerRef': customer.recordId,
      });
      await expectLater(
        reports.run(
          moduleId: w2Module,
          reportId: 'asset_details',
          scope: scope,
          filters: const {'customerRef': null},
        ),
        throwsA(isA<Exception>()),
      );

      final summary = await reports.run(
        moduleId: w2Module,
        reportId: 'asset_summary',
        scope: scope,
        filters: {'customerRef': customer.recordId},
      );
      expect(summary.rowCount, 1);
      expect(summary.appliedFilters, {'customerRef': customer.recordId});
      expect(summary.groups.single.key, customer.recordId);
      expect(summary.groups.single.aggregates, {'count': 1});
    },
  );

  test(
    'S094 runs installed datetime analytics through its authorized plan',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's094-installed-plan-',
      );
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}/workspace.sqlite',
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S094 workspace',
        ownerDisplayName: 'S094 owner',
        username: 'owner',
        password: 'S094-local-owner-password-44!',
      );
      await store.installBundle(ExtensionBundle.fromJson(_bundleJson()));
      await store.activate(w2Module);
      const scope = RecordScope(
        organizationId: 'org-s094',
        companyId: 'co-s094',
        branchId: 'branch-s094',
      );
      final customer = await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Customer',
        scope: scope,
        recordId: w2Id(940),
        values: {'name': 'Analytics customer'},
      );
      await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        recordId: w2Id(941),
        values: {
          'name': 'Same ordinary group',
          'customerRef': customer.recordId,
          'happenedAt': '2026-03-01T00:00:00-05:00',
        },
      );
      await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        recordId: w2Id(942),
        values: {
          'name': 'Same ordinary group',
          'customerRef': customer.recordId,
          'happenedAt': '2026-03-02T00:00:00-05:00',
        },
      );

      final result = await LocalSampleReportService(
        store,
      ).run(moduleId: w2Module, reportId: 'asset_periods', scope: scope);

      expect(result.rowCount, 2);
      expect(result.groups, hasLength(2));
      expect(result.groups.map((group) => group.key).toSet(), {
        'Same ordinary group',
      });
      expect(result.analyticsResult, isNotNull);
      expect(result.analyticsResult!.definition.periods, [
        '2026-03-01T05:00:00.000Z',
        '2026-03-02T05:00:00.000Z',
      ]);
      expect(result.analyticsResult!.comparison!['previous'], 1);
      expect(result.analyticsResult!.comparison!['current'], 1);
    },
  );
}
