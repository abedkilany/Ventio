import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044-REPORT01 and S044-FILTER01. The report must return the complete
// 999-row set immediately below its 1,000-row fail-closed limit, using the
// existing S041-S043 row and field projections.
const _moduleId = 'com.example.s044_report_999_boundary';
const _ownerPassword = 'S044-999-Owner-Password-2026!';
const _memberPassword = 'S044-999-Member-Password-2026!';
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
  'labelKey': 'extension.com_example_s044_report_999_boundary.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_report_999_boundary.asset.read',
    'create': 'extension.com_example_s044_report_999_boundary.asset.create',
    'update': 'extension.com_example_s044_report_999_boundary.asset.update',
  },
  'fields': [
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Owner key',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.asset.field.owner_key',
    },
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.asset.field.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.asset.field.amount',
    },
    {
      'name': 'secretTag',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Secret tag',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.asset.field.secret_tag',
    },
  ],
  'ui': {
    'listColumns': ['category', 'amount'],
    'formFields': ['category', 'amount', 'ownerKey', 'secretTag'],
  },
};

Map<String, dynamic> _report() => {
  'id': 'category_totals',
  'docType': 'Asset',
  'label': 'Category totals',
  'labelKey':
      'extension.com_example_s044_report_999_boundary.report.category_totals',
  'filters': const <String>[],
  'groupBy': 'category',
  'sortBy': 'category',
  'descending': false,
  'aggregates': [
    {
      'id': 'count',
      'operation': 'count',
      'label': 'Count',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.report.category_totals.count',
    },
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example_s044_report_999_boundary.report.category_totals.total',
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

  Future<void> createRecord({
    required String recordId,
    required String ownerKey,
    required int amount,
    required String secretTag,
  }) => store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    recordId: recordId,
    scope: _scope,
    values: {
      'ownerKey': ownerKey,
      'category': 'all',
      'amount': amount,
      'secretTag': secretTag,
    },
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_report_999_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 report 999-row workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'S044.Report.999.Member',
      displayName: 'Report Boundary Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(
      name: 'S044 report boundary reader',
    );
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
      displayName: 'Report 999-row fixture',
      description: 'Synthetic projected rows immediately below the report cap.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    await store.setLocalRecordPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'read',
      effect: 'ALLOW',
      predicate: const {'op': 'eq', 'field': 'ownerKey', 'value': 'member-a'},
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
      clock: () => DateTime.utc(2026, 12, 2, 10),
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

    await createRecord(
      recordId: 'member-row-0',
      ownerKey: 'member-a',
      amount: 1,
      secretTag: 'S044-999-PRIVATE-0',
    );
    // The fixture exercises report reads, not bulk record creation. Keep a
    // real owner-created row and batch the remaining synthetic records.
    await fieldTransactions.runRetryingWrite((transaction) async {
      final batch = transaction.batch();
      for (var index = 1; index < 999; index++) {
        batch.insert(localRecordsTableName, {
          'record_id': 'member-row-$index',
          'module_id': _moduleId,
          'doctype_name': 'Asset',
          'organization_id': _scope.organizationId,
          'company_id': _scope.companyId,
          'branch_id': _scope.branchId,
          'data_json': jsonEncode({
            'ownerKey': 'member-a',
            'category': 'all',
            'amount': 1,
            'secretTag': 'S044-999-PRIVATE-$index',
          }),
          'schema_version': 1,
          'revision': 1,
          'sync_state': 'LOCAL_ONLY',
          'authority_state': 'LOCAL_ONLY',
          'document_status': 0,
          'is_deleted': 0,
          'created_at_utc': '2026-12-02T10:00:00.000Z',
          'updated_at_utc': '2026-12-02T10:00:00.000Z',
        });
      }
      await batch.commit(noResult: true);
    });
    await createRecord(
      recordId: 'other-owner-sentinel',
      ownerKey: 'member-b',
      amount: 900000,
      secretTag: 'S044-999-OTHER-OWNER-SECRET',
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    fieldOwnerIdentity.signOutLocalOwner();
    await fieldTransactions.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S044-REPORT01 999 authorized projected rows return complete count and sum below the fail-closed limit',
    () async {
      await store.internalAuthenticateLocalUser(
        username: 'S044.Report.999.Member',
        password: _memberPassword,
      );

      final result = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
      );

      expect(result.moduleId, _moduleId);
      expect(result.packageVersion, isNotEmpty);
      expect(result.reportId, 'category_totals');
      expect(result.rowCount, 999);
      expect(result.groups, hasLength(1));
      expect(result.groups.single.key, 'all');
      expect(result.groups.single.aggregates, {'count': 999, 'total': 999});
    },
  );
}
