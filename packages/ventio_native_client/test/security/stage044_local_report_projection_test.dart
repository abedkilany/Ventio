import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044-FILTER01 and S044-COLS01. Report calculations use the service's real
// S041 operation gate and S042/S043 record projection. A 205-row allowed set
// exceeds listRecords' default page limit so report totals cannot silently use
// one visible page or include a denied row/scope/field.
const _moduleId = 'com.example.s044_report_projection';
const _ownerPassword = 'S044-Projection-Owner-Password-2026!';
const _memberPassword = 'S044-Projection-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);
const _outsideScope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-two',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_report_projection.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_report_projection.asset.read',
    'create': 'extension.com_example_s044_report_projection.asset.create',
    'update': 'extension.com_example_s044_report_projection.asset.update',
  },
  'fields': [
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Owner key',
      'labelKey':
          'extension.com_example_s044_report_projection.asset.field.owner_key',
    },
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s044_report_projection.asset.field.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s044_report_projection.asset.field.amount',
    },
    {
      'name': 'privateAmount',
      'type': 'integer',
      'required': true,
      'label': 'Private amount',
      'labelKey':
          'extension.com_example_s044_report_projection.asset.field.private_amount',
    },
    {
      'name': 'secretTag',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Secret tag',
      'labelKey':
          'extension.com_example_s044_report_projection.asset.field.secret_tag',
    },
  ],
  'ui': {
    'listColumns': ['category', 'amount'],
    'formFields': [
      'ownerKey',
      'category',
      'amount',
      'privateAmount',
      'secretTag',
    ],
  },
};

Map<String, dynamic> _aggregateReport() => {
  'id': 'category_totals',
  'docType': 'Asset',
  'label': 'Category totals',
  'labelKey': 'extension.com_example_s044_report_projection.report.category_totals',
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
          'extension.com_example_s044_report_projection.report.category_totals.count',
    },
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example_s044_report_projection.report.category_totals.total',
    },
  ],
};

Map<String, dynamic> _fieldReport({
  required String id,
  List<String> filters = const [],
  String? groupBy,
  String? sortBy,
  bool sumPrivateAmount = false,
}) => {
  'id': id,
  'docType': 'Asset',
  'label': 'Restricted field report',
  'labelKey': 'extension.com_example_s044_report_projection.report.$id',
  'filters': filters,
  if (groupBy != null) 'groupBy': groupBy,
  if (sortBy != null) 'sortBy': sortBy,
  'descending': false,
  'aggregates': [
    if (sumPrivateAmount)
      {
        'id': 'private_total',
        'operation': 'sum',
        'field': 'privateAmount',
        'label': 'Private total',
        'labelKey':
            'extension.com_example_s044_report_projection.report.$id.private_total',
      }
    else
      {
        'id': 'count',
        'operation': 'count',
        'label': 'Count',
        'labelKey':
            'extension.com_example_s044_report_projection.report.$id.count',
      },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late Database fieldDatabase;
  late LocalStoreTransactionCoordinator fieldTransactions;
  late LocalIdentityRepository fieldOwnerIdentity;
  late LocalRecordFieldPermissionsRepository fieldPermissions;
  late String memberId;
  late String memberRoleId;

  Future<void> authenticateOwner() async {
    await store.internalAuthenticateLocalUser(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
  }

  Future<void> authenticateMember() async {
    await store.internalAuthenticateLocalUser(
      username: 'Local.Projection.Member',
      password: _memberPassword,
    );
  }

  Future<void> _createRecord({
    required String recordId,
    required String ownerKey,
    required String category,
    required int amount,
    required String secretTag,
    RecordScope scope = _scope,
  }) => store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    recordId: recordId,
    scope: scope,
    values: {
      'ownerKey': ownerKey,
      'category': category,
      'amount': amount,
      'privateAmount': amount + 10000,
      'secretTag': secretTag,
    },
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_projection_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 report projection workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.Projection.Member',
      displayName: 'Projection Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(name: 'Projection report reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: memberId, roleId: memberRoleId);
    for (final permission in [
      'platform.extensions.read',
      'platform.records.read',
    ]) {
      await store.setLocalRolePermission(
        roleId: memberRoleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Report projection fixture',
      description: 'Synthetic row and field permission data.',
    );
    await store.saveDocType(_docType());
    for (final report in [
      _aggregateReport(),
      _fieldReport(
        id: 'secret_filter',
        filters: const ['secretTag'],
      ),
      _fieldReport(
        id: 'secret_group_sort',
        groupBy: 'secretTag',
        sortBy: 'secretTag',
      ),
      _fieldReport(
        id: 'private_sum',
        sumPrivateAmount: true,
      ),
    ]) {
      await store.saveReportDefinition(moduleId: _moduleId, metadata: report);
    }
    await store.activate(_moduleId);
    await store.setLocalRecordPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'read',
      effect: 'ALLOW',
      predicate: const {
        'op': 'eq',
        'field': 'ownerKey',
        'value': 'member-a',
      },
    );

    fieldDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    fieldTransactions = LocalStoreTransactionCoordinator(
      fieldDatabase,
      databasePath,
    );
    fieldOwnerIdentity = LocalIdentityRepository(
      transactions: fieldTransactions,
      enforceIdentity: true,
    );
    final fieldSchema = LocalSchemaRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
    );
    fieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
      schema: fieldSchema,
    );
    await fieldOwnerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    for (final fieldPath in ['category', 'amount']) {
      await fieldPermissions.setPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
        effect: 'ALLOW',
      );
    }

    var alphaRows = 0;
    var betaRows = 0;
    for (var index = 0; index < 205; index++) {
      final category = index.isEven ? 'A' : 'B';
      if (category == 'A') {
        alphaRows++;
      } else {
        betaRows++;
      }
      await _createRecord(
        recordId: 'member-row-$index',
        ownerKey: 'member-a',
        category: category,
        amount: 1,
        secretTag: 'S044-PRIVATE-SECRET-$index',
      );
    }
    // Sentinels that must not affect report counts or sums: one fails S042 row
    // policy and one lies outside the exact RecordScope.
    await _createRecord(
      recordId: 'other-member-row',
      ownerKey: 'member-b',
      category: 'A',
      amount: 900000,
      secretTag: 'S044-OTHER-MEMBER-SECRET',
    );
    await _createRecord(
      recordId: 'other-scope-row',
      ownerKey: 'member-a',
      category: 'A',
      amount: 800000,
      secretTag: 'S044-OTHER-SCOPE-SECRET',
      scope: _outsideScope,
    );

    // Keep fixture expectations tied to the literal synthetic row set.
    expect(alphaRows, 103);
    expect(betaRows, 102);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    fieldOwnerIdentity.signOutLocalOwner();
    await fieldTransactions.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S044-FILTER01 projected page constrains report filters and aggregates',
    () async {
      await authenticateMember();
      final page = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        sortField: 'category',
        limit: 5,
        readableFields: const {'category', 'amount'},
      );

      expect(page, hasLength(5));
      expect(
        page.every(
          (record) =>
              record.values.keys.toSet().difference({'category', 'amount'}).isEmpty,
        ),
        isTrue,
      );
      expect(
        page.every((record) => record.recordId.startsWith('member-row-')),
        isTrue,
      );
      expect(
        page.any((record) => record.values.containsKey('privateAmount')),
        isFalse,
      );
      expect(
        page.any((record) => record.values.containsKey('secretTag')),
        isFalse,
      );

      final allRows = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
      );
      final filtered = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
        filters: const {'category': 'A'},
      );

      expect(allRows.rowCount, 205);
      expect(allRows.groups.map((group) => group.key), ['A', 'B']);
      expect(
        allRows.groups.map((group) => group.aggregates['count']),
        [103, 102],
      );
      expect(
        allRows.groups.map((group) => group.aggregates['total']),
        [103, 102],
      );
      expect(filtered.rowCount, 103);
      expect(filtered.groups, hasLength(1));
      expect(filtered.groups.single.key, 'A');
      expect(filtered.groups.single.aggregates, {'count': 103, 'total': 103});
      expect(
        [...allRows.groups, ...filtered.groups]
            .map((group) => group.key)
            .whereType<String>()
            .any((key) => key.contains('S044-PRIVATE-SECRET')),
        isFalse,
      );
      expect(allRows.rowCount, greaterThan(page.length));
    },
  );

  test(
    'S044-REPORT01 saved report denies a member without records.read',
    () async {
      await authenticateOwner();
      await store.removeLocalRolePermission(
        roleId: memberRoleId,
        permission: 'platform.records.read',
      );
      await authenticateMember();

      await expectLater(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'category_totals',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (failure) => failure.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
    },
  );

  test(
    'S044-COLS01 denied field sources fail generically across report operators',
    () async {
      await authenticateMember();
      final failures = <ExtensionStoreException>[];
      for (final reportId in [
        'secret_filter',
        'secret_group_sort',
        'private_sum',
      ]) {
        try {
          await service.runLocalReport(
            moduleId: _moduleId,
            reportId: reportId,
            scope: _scope,
            filters: reportId == 'secret_filter'
                ? const {'secretTag': 'S044-PRIVATE-SECRET-0'}
                : const {},
          );
          fail('An ungranted report source field was available: $reportId.');
        } on ExtensionStoreException catch (failure) {
          failures.add(failure);
        }
      }

      expect(failures, hasLength(3));
      expect(failures.map((failure) => failure.code).toSet(), {
        'LOCAL_FIELD_PERMISSION_DENIED',
      });
      expect(
        failures.map((failure) => failure.message).toSet(),
        hasLength(1),
      );
      for (final failure in failures) {
        expect(failure.message, isNot(contains('secretTag')));
        expect(failure.message, isNot(contains('privateAmount')));
        expect(failure.message, isNot(contains('S044-PRIVATE-SECRET')));
      }
    },
  );
}
