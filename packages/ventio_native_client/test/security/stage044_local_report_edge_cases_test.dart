import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S044-REPORT01 and S044-FILTER01. These edge assertions use the actual local
// store, installed declarative report, and trusted service boundary. No SQL or
// caller-supplied identity/permission is used.
const _moduleId = 'com.example.s044_report_edge_cases';
const _ownerPassword = 'S044-Edge-Owner-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_report_edge_cases.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_report_edge_cases.asset.read',
    'create': 'extension.com_example_s044_report_edge_cases.asset.create',
    'update': 'extension.com_example_s044_report_edge_cases.asset.update',
  },
  'fields': [
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s044_report_edge_cases.asset.field.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s044_report_edge_cases.asset.field.amount',
    },
  ],
  'ui': {
    'listColumns': ['category', 'amount'],
    'formFields': ['category', 'amount'],
  },
};

Map<String, dynamic> _report() => {
  'id': 'asset_totals',
  'docType': 'Asset',
  'label': 'Asset totals',
  'labelKey':
      'extension.com_example_s044_report_edge_cases.report.asset_totals',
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
          'extension.com_example_s044_report_edge_cases.report.asset_totals.count',
    },
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example_s044_report_edge_cases.report.asset_totals.total',
    },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalApplicationService service;

  Future<void> createRecord(int index) => store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    recordId: 'edge-row-$index',
    scope: _scope,
    values: {'category': 'all', 'amount': 1},
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_report_edge_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 report edge workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Report edge fixture',
      description: 'Synthetic report boundary cases.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    await store.internalAuthenticateLocalUser(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await createRecord(0);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S044-REPORT01 exactly 1000 matching rows fail closed instead of returning truncated totals',
    () async {
      for (var index = 1; index < 1000; index++) {
        await createRecord(index);
      }

      await expectLater(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'asset_totals',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>()
              .having(
                (failure) => failure.code,
                'code',
                'LOCAL_REPORT_UNAVAILABLE',
              )
              .having(
                (failure) => failure.message,
                'message',
                'The local report is unavailable for the current workspace policy.',
              ),
        ),
      );
    },
  );

  test(
    'S044-REPORT01 an authorized owner receives generic unavailability for an unknown report ID',
    () async {
      ExtensionStoreException? failure;
      try {
        await service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'not_saved_in_this_package',
          scope: _scope,
        );
        fail('An unknown saved report ID must not produce a result.');
      } on ExtensionStoreException catch (caught) {
        failure = caught;
      }

      expect(failure.code, 'LOCAL_REPORT_UNAVAILABLE');
      expect(
        failure.message,
        'The local report is unavailable for the current workspace policy.',
      );
      expect(failure.message, isNot(contains('not_saved_in_this_package')));
    },
  );

  test(
    'S044-FILTER01 undeclared filters and unsupported filter values fail generically',
    () async {
      final failures = <ExtensionStoreException>[];
      for (final filters in <Map<String, Object?>>[
        const {'amount': 1},
        const {
          'category': ['all'],
        },
      ]) {
        try {
          await service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_totals',
            scope: _scope,
            filters: filters,
          );
          fail('An invalid report filter must be rejected.');
        } on ExtensionStoreException catch (failure) {
          failures.add(failure);
        }
      }

      expect(failures, hasLength(2));
      expect(failures.map((failure) => failure.code).toSet(), {
        'LOCAL_REPORT_UNAVAILABLE',
      });
      expect(failures.map((failure) => failure.message).toSet(), hasLength(1));
      expect(
        failures.every((failure) => !failure.message.contains('amount')),
        isTrue,
      );
      expect(
        failures.every((failure) => !failure.message.contains('category')),
        isTrue,
      );
    },
  );
}
