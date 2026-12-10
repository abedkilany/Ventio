// S085 native report handoff coverage. Source-only; NOT_RUN under D-W02-010.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

import '../../../ventio_core/test/support/wave2_fixtures.dart';

const _targetModule = 'com.example.target';

Map<String, dynamic> _reportBundleJson() {
  final source = w2BundleJson();
  final asset = (source['docTypes'] as List).single as Map<String, dynamic>;
  final fields = asset['fields'] as List;
  fields.add({
    'name': 'amount',
    'type': 'decimal',
    'required': false,
    'precision': 2,
    'label': 'Amount',
    'labelKey': '$w2Label.asset.amount',
  });
  final ui = asset['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('amount');
  (ui['detailFields'] as List).add('amount');
  (source['englishCatalog'] as Map<String, dynamic>)
    ..['$w2Label.asset.amount'] = 'Amount'
    ..['$w2Label.report.summary'] = 'Asset totals'
    ..['$w2Label.report.summary.count'] = 'Assets'
    ..['$w2Label.report.summary.amount'] = 'Amount total'
    ..['$w2Label.report.summary.per_asset'] = 'Amount per asset'
    ..['$w2Label.report.detail'] = 'Asset details'
    ..['$w2Label.report.detail.amount_twice'] = 'Amount twice';
  source['reports'] = [
    {
      'schemaVersion': ReportDefinition.currentSchemaVersion,
      'id': 'asset_summary',
      'docType': 'Asset',
      'label': 'Asset totals',
      'labelKey': '$w2Label.report.summary',
      'filters': ['name'],
      'parameters': [
        {
          'id': 'asset_name',
          'field': 'name',
          'type': 'text',
          'required': false,
        },
      ],
      'groupBy': 'name',
      'sortBy': 'name',
      'descending': false,
      'aggregates': [
        {
          'id': 'count',
          'operation': 'count',
          'label': 'Assets',
          'labelKey': '$w2Label.report.summary.count',
        },
        {
          'id': 'amount_total',
          'operation': 'sum',
          'field': 'amount',
          'label': 'Amount total',
          'labelKey': '$w2Label.report.summary.amount',
        },
      ],
      'calculatedColumns': [
        {
          'id': 'amount_per_asset',
          'label': 'Amount per asset',
          'labelKey': '$w2Label.report.summary.per_asset',
          'operation': 'divide',
          'left': 'amount_total',
          'right': 'count',
        },
      ],
    },
    {
      'schemaVersion': ReportDefinition.currentSchemaVersion,
      'id': 'asset_detail',
      'docType': 'Asset',
      'label': 'Asset details',
      'labelKey': '$w2Label.report.detail',
      'filters': ['name'],
      'parameters': [
        {'id': 'asset_name', 'field': 'name', 'type': 'text', 'required': true},
      ],
      'reportType': 'detail',
      'detailFields': ['name', 'amount'],
      'sortBy': 'name',
      'descending': false,
      'aggregates': <Object>[],
      'calculatedColumns': [
        {
          'id': 'amount_twice',
          'label': 'Amount twice',
          'labelKey': '$w2Label.report.detail.amount_twice',
          'operation': 'multiply',
          'left': 'amount',
          'right': 'amount',
        },
      ],
    },
  ];
  return source;
}

Object? _rewriteTargetPackage(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        _rewriteTargetPackage(entry.key) as String: _rewriteTargetPackage(
          entry.value,
        ),
    };
  }
  if (value is List) return value.map(_rewriteTargetPackage).toList();
  if (value is String) {
    if (value == 'Asset') return 'TargetRecord';
    return value
        .replaceAll(w2Module, _targetModule)
        .replaceAll('com_example_wave2', 'com_example_target');
  }
  return value;
}

Map<String, dynamic> _targetBundleJson() {
  final source = _rewriteTargetPackage(w2BundleJson()) as Map<String, dynamic>;
  (source['manifest'] as Map<String, dynamic>)['docTypes'] = ['TargetRecord'];
  source['reports'] = <Object>[];
  return source;
}

Map<String, dynamic> _externalRelationshipBundleJson() {
  final source = w2BundleJson();
  final manifest = source['manifest'] as Map<String, dynamic>;
  manifest['dependencies'] = [_targetModule];
  source['dependencyVersions'] = {_targetModule: '1.0.0'};
  final asset = (source['docTypes'] as List).single as Map<String, dynamic>;
  (asset['fields'] as List).add({
    'name': 'linked_record',
    'type': 'reference',
    'required': false,
    'referenceTo': 'TargetRecord',
    'referenceModuleId': _targetModule,
    'label': 'Linked record',
    'labelKey': '$w2Label.asset.linked_record',
  });
  (asset['ui'] as Map<String, dynamic>)['detailFields'] = ['name'];
  (source['englishCatalog']
          as Map<String, dynamic>)['$w2Label.asset.linked_record'] =
      'Linked record';
  final digest = sha256
      .convert(utf8.encode('Asset.linked_record->TargetRecord'))
      .toString();
  final joinId = 'ref_${digest.substring(0, 32)}';
  final externalSummary = {
    'schemaVersion': ReportDefinition.currentSchemaVersion,
    'id': 'asset_external_summary',
    'docType': 'Asset',
    'label': 'Asset summary',
    'labelKey': '$w2Label.report.count',
    'filters': <String>[],
    'relationshipFields': ['linked_record'],
    'relationshipJoinPath': [joinId],
    'relationshipJoins': [
      {
        'id': joinId,
        'fromModuleId': w2Module,
        'fromDocType': 'Asset',
        'fromField': 'linked_record',
        'toModuleId': _targetModule,
        'toDocType': 'TargetRecord',
        'toField': aggregateRecordIdJoinKey,
      },
    ],
    'groupBy': null,
    'sortBy': null,
    'descending': false,
    'aggregates': [
      {
        'id': 'count',
        'operation': 'count',
        'label': 'Count',
        'labelKey': '$w2Label.report.count.value',
      },
    ],
  };
  source['reports'] = [
    externalSummary,
    jsonDecode(jsonEncode(externalSummary)) as Map<String, dynamic>..addAll({
      'id': 'asset_external_detail',
      'label': 'Asset detail',
      'reportType': 'detail',
      'detailFields': ['name'],
      'aggregates': <Object>[],
    }),
  ];
  return source;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S085-RUNTIME-01 applies typed parameters and calculated columns through S083',
    () async {
      final directory = await Directory.systemTemp.createTemp('s085-report-');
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
        workspaceName: 'S085 workspace',
        ownerDisplayName: 'S085 owner',
        username: 'owner',
        password: 'S085-local-owner-password-44!',
      );
      await store.installBundle(ExtensionBundle.fromJson(_reportBundleJson()));
      await store.activate(w2Module);
      const scope = RecordScope(
        organizationId: 'org-s085',
        companyId: 'co-s085',
        branchId: 'branch-s085',
      );
      final alpha = await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        recordId: w2Id(811),
        values: {'name': 'Alpha', 'amount': 1.50},
      );
      final beta = await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: scope,
        recordId: w2Id(812),
        values: {'name': 'Beta', 'amount': 2.50},
      );
      final reports = LocalSampleReportService(store);

      final summary = await reports.run(
        moduleId: w2Module,
        reportId: 'asset_summary',
        scope: scope,
        filters: {'asset_name': 'Beta'},
      );
      expect(summary.appliedFilters, {'name': 'Beta'});
      expect(summary.rowCount, 1);
      expect(summary.groups.single.key, 'Beta');
      expect(summary.groups.single.aggregates, {
        'count': 1,
        'amount_total': '2.5',
        'amount_per_asset': 2.5,
      });

      final details = await reports.run(
        moduleId: w2Module,
        reportId: 'asset_detail',
        scope: scope,
        filters: {'asset_name': 'Beta'},
      );
      expect(details.appliedFilters, {'name': 'Beta'});
      expect(details.rowCount, 1);
      expect(details.rows.single.recordId, beta.recordId);
      expect(details.rows.single.values, {
        'name': 'Beta',
        'amount': 2.5,
        'amount_twice': 6.25,
      });
      expect(alpha.recordId, isNot(beta.recordId));

      await expectLater(
        reports.run(moduleId: w2Module, reportId: 'asset_detail', scope: scope),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_REPORT_UNAVAILABLE',
          ),
        ),
      );
      await expectLater(
        reports.run(
          moduleId: w2Module,
          reportId: 'asset_summary',
          scope: scope,
          filters: {'name': 'Beta'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_REPORT_UNAVAILABLE',
          ),
        ),
      );
    },
  );

  test('S085-RUNTIME-02 resolves declared cross-application joins', () async {
    final directory = await Directory.systemTemp.createTemp('s085-join-');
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
      workspaceName: 'S085 join workspace',
      ownerDisplayName: 'S085 owner',
      username: 'owner',
      password: 'S085-local-owner-password-44!',
    );
    await store.installBundle(ExtensionBundle.fromJson(_targetBundleJson()));
    await store.activate(_targetModule);
    await store.installBundle(
      ExtensionBundle.fromJson(_externalRelationshipBundleJson()),
    );
    await store.activate(w2Module);
    final target = await store.getExtension(_targetModule);
    expect(target, isNotNull);
    expect(target!.isInstalled, isTrue);

    const scope = RecordScope(
      organizationId: 'org-s085-join',
      companyId: 'co-s085-join',
      branchId: 'branch-s085-join',
    );
    final targetRecord = await store.createRecord(
      moduleId: _targetModule,
      docTypeName: 'TargetRecord',
      scope: scope,
      values: {'name': 'Authorized target'},
      recordId: 's085_target_record',
    );
    await store.createRecord(
      moduleId: w2Module,
      docTypeName: 'Asset',
      scope: scope,
      values: {'name': 'Linked asset', 'linked_record': targetRecord.recordId},
      recordId: 's085_linked_asset',
    );

    final reports = LocalSampleReportService(store);
    final joined = await reports.run(
      moduleId: w2Module,
      reportId: 'asset_external_summary',
      scope: scope,
    );
    expect(joined.rowCount, 1);
    expect(joined.groups.single.aggregates, {'count': 1});
    await expectLater(
      reports.run(
        moduleId: w2Module,
        reportId: 'asset_external_detail',
        scope: const RecordScope(
          organizationId: 'org-s085-join',
          companyId: 'co-s085-join',
          branchId: 'branch-s085-join',
        ),
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_REPORT_UNAVAILABLE',
        ),
      ),
    );
  });
}
