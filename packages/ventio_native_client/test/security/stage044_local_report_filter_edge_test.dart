import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S044-FILTER01. Report filters default to an empty map; the service accepts
// explicit null values and compares them against the authorized projection.
// This uses a real saved declarative report and the local service boundary.
const _moduleId = 'com.example.s044_filter_edge';
const _ownerPassword = 'S044-Filter-Edge-Owner-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);
const _visibleCategorySentinel = 'S044-VISIBLE-CATEGORY-SENTINEL';
const _hiddenSourceSentinel = 'S044-UNPROJECTED-SECRET-SENTINEL';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example.s044_filter_edge.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example.s044_filter_edge.asset.read',
    'create': 'extension.com_example.s044_filter_edge.asset.create',
    'update': 'extension.com_example.s044_filter_edge.asset.update',
  },
  'fields': [
    {
      'name': 'category',
      'type': 'text',
      'required': false,
      'maxLength': 100,
      'label': 'Category',
      'labelKey': 'extension.com_example.s044_filter_edge.asset.field.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example.s044_filter_edge.asset.field.amount',
    },
    {
      'name': 'secretTag',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Secret tag',
      'labelKey':
          'extension.com_example.s044_filter_edge.asset.field.secret_tag',
    },
  ],
  'ui': {'listColumns': ['category', 'amount'], 'formFields': ['category', 'amount']},
};

Map<String, dynamic> _report() => {
  'id': 'category_totals',
  'docType': 'Asset',
  'label': 'Category totals',
  'labelKey': 'extension.com_example.s044_filter_edge.report.category_totals',
  'filters': ['category'],
  'groupBy': 'category',
  'sortBy': 'category',
  'descending': false,
  'aggregates': [
    {
      'id': 'count',
      'operation': 'count',
      'label': 'Count',
      'labelKey':
          'extension.com_example.s044_filter_edge.report.category_totals.count',
    },
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example.s044_filter_edge.report.category_totals.total',
    },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalApplicationService service;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_filter_edge_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 filter edge workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Filter edge fixture',
      description: 'Synthetic nullable filter values.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    await store.internalAuthenticateLocalUser(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-null-category',
      scope: _scope,
      values: const {
        'category': null,
        'amount': 11,
        'secretTag': _hiddenSourceSentinel,
      },
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-visible-category',
      scope: _scope,
      values: const {
        'category': _visibleCategorySentinel,
        'amount': 19,
        'secretTag': _hiddenSourceSentinel,
      },
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S044-FILTER01 omitted and empty maps include all rows while null selects only null-valued projected rows',
    () async {
      // An omitted filters argument uses the API default const {}. An explicit
      // empty map has the same semantics and returns the complete row set.
      final omittedFilters = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
      );
      final emptyFilters = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
        filters: const {},
      );

      expect(omittedFilters.rowCount, 2);
      expect(emptyFilters.rowCount, 2);
      expect(
        emptyFilters.groups.map((group) => group.key),
        [null, _visibleCategorySentinel],
      );
      expect(
        emptyFilters.groups.map((group) => group.aggregates),
        [
          {'count': 1, 'total': 11},
          {'count': 1, 'total': 19},
        ],
      );
      expect(
        omittedFilters.groups.map((group) => group.aggregates).toList(),
        emptyFilters.groups.map((group) => group.aggregates).toList(),
      );

      // Null is an accepted filter value in the implementation. The report
      // result contains only the matching null group and declared aggregates;
      // the nonmatching category and unprojected source sentinel stay absent.
      final nullFilter = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
        filters: const {'category': null},
      );

      expect(nullFilter.rowCount, 1);
      expect(nullFilter.groups, hasLength(1));
      expect(nullFilter.groups.single.key, isNull);
      expect(nullFilter.groups.single.aggregates, {'count': 1, 'total': 11});
      expect(
        nullFilter.groups.map((group) => group.key),
        isNot(contains(_visibleCategorySentinel)),
      );
      expect(
        nullFilter.groups.single.aggregates.values,
        isNot(contains(_hiddenSourceSentinel)),
      );
    },
  );
}
