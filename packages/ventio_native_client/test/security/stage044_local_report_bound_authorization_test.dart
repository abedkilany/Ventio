import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044 report-boundary source assertions. The installed declarative report is
// queried only through the current same-store identity and real S041-S043
// boundaries. All cases remain NOT_RUN under D-005.
const _moduleId = 'com.example.s044_report_bound_authorization';
const _ownerPassword = 'S044-Bound-Owner-Password-2026!';
const _memberPassword = 'S044-Bound-Member-Password-2026!';
const _memberUsername = 'S044.Report.Bound.Member';
const _scope = RecordScope(
  organizationId: 's044-bound-org',
  companyId: 's044-bound-company',
  branchId: 's044-bound-branch',
);
const _memberSecret = 'S044-BOUND-MEMBER-SECRET-SENTINEL-49BF';
const _otherOwnerSecret = 'S044-BOUND-OTHER-OWNER-SENTINEL-58C1';
const _overflowSecret = 'S044-BOUND-OVERFLOW-SENTINEL-70D2';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Asset',
  'labelKey':
      'extension.com_example_s044_report_bound_authorization.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_report_bound_authorization.asset.read',
    'create':
        'extension.com_example_s044_report_bound_authorization.asset.create',
    'update':
        'extension.com_example_s044_report_bound_authorization.asset.update',
  },
  'fields': [
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Owner key',
      'labelKey':
          'extension.com_example_s044_report_bound_authorization.asset.owner_key',
    },
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s044_report_bound_authorization.asset.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s044_report_bound_authorization.asset.amount',
    },
    {
      'name': 'secretTag',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Secret tag',
      'labelKey':
          'extension.com_example_s044_report_bound_authorization.asset.secret_tag',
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
      'extension.com_example_s044_report_bound_authorization.report.category_totals',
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
          'extension.com_example_s044_report_bound_authorization.report.category_totals.count',
    },
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example_s044_report_bound_authorization.report.category_totals.total',
    },
  ],
};

Future<void> _createRecord(
  LocalExtensionStore store, {
  required String recordId,
  required String ownerKey,
  required String category,
  required int amount,
  required String secretTag,
}) => store.createRecord(
  moduleId: _moduleId,
  docTypeName: 'Asset',
  recordId: recordId,
  scope: _scope,
  values: {
    'ownerKey': ownerKey,
    'category': category,
    'amount': amount,
    'secretTag': secretTag,
  },
);

Future<void> _seedRawOverflowRows(String databasePath) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.transaction((transaction) async {
      final batch = transaction.batch();
      for (var index = 0; index < 9002; index++) {
        final recordId =
            's044-bound-overflow-${index.toString().padLeft(5, '0')}';
        batch.insert(localRecordsTableName, {
          'record_id': recordId,
          'module_id': _moduleId,
          'doctype_name': 'Asset',
          'organization_id': _scope.organizationId,
          'company_id': _scope.companyId,
          'branch_id': _scope.branchId,
          'data_json': jsonEncode({
            'ownerKey': 'member-b',
            'category': _overflowSecret,
            'amount': 999999,
            'secretTag': _overflowSecret,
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
  } finally {
    await database.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late String diagnosticsPath;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late LocalDiagnosticsStore diagnostics;
  late Database fieldDatabase;
  late LocalStoreTransactionCoordinator fieldTransactions;
  late LocalIdentityRepository fieldOwnerIdentity;
  late String memberRoleId;
  late String installedPackageVersion;

  Future<void> authenticateOwner() async {
    await store.internalAuthenticateLocalUser(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
  }

  Future<void> authenticateMember() async {
    await store.internalAuthenticateLocalUser(
      username: _memberUsername,
      password: _memberPassword,
    );
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_report_bound_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    diagnosticsPath =
        '${temporary.path}${Platform.pathSeparator}diagnostics.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S044 report bound workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: _memberUsername,
      displayName: 'S044 Report Bound Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S044 Report Bound Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: memberRoleId);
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
      displayName: 'S044 report bound fixture',
      description: 'Synthetic same-store row and field policy data.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    installedPackageVersion = (await store.getExtension(_moduleId))!.version;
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
    await fieldOwnerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final fieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
      schema: LocalSchemaRepository(
        transactions: fieldTransactions,
        identity: fieldOwnerIdentity,
      ),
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

    await _createRecord(
      store,
      recordId: 'member-row-0',
      ownerKey: 'member-a',
      category: 'all',
      amount: 1,
      secretTag: '$_memberSecret-0',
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
            'secretTag': '$_memberSecret-$index',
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
    await _createRecord(
      store,
      recordId: 'other-owner-row',
      ownerKey: 'member-b',
      category: 'other-owner-category',
      amount: 900000,
      secretTag: _otherOwnerSecret,
    );

    diagnostics = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    service = LocalApplicationService(
      store,
      diagnosticEventSource: diagnostics,
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    fieldOwnerIdentity.signOutLocalOwner();
    await fieldTransactions.close();
    await diagnostics.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S044-BOUND01 999 complete authorized rows succeed but the 1000-row boundary returns no partial report',
    () async {
      await authenticateMember();
      final complete = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'category_totals',
        scope: _scope,
      );
      expect(complete.moduleId, _moduleId);
      expect(complete.packageVersion, installedPackageVersion);
      expect(complete.reportId, 'category_totals');
      expect(complete.rowCount, 999);
      expect(complete.groups, hasLength(1));
      expect(complete.groups.single.key, 'all');
      expect(complete.groups.single.aggregates, {'count': 999, 'total': 999});

      await authenticateOwner();
      await _createRecord(
        store,
        recordId: 'member-row-999',
        ownerKey: 'member-a',
        category: 'all',
        amount: 1,
        secretTag: '$_memberSecret-999',
      );
      await authenticateMember();

      LocalSampleReportResult? partial;
      ExtensionStoreException? failure;
      try {
        partial = await service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'category_totals',
          scope: _scope,
        );
      } on ExtensionStoreException catch (caught) {
        failure = caught;
      }
      expect(partial, isNull);
      final denied = failure!;
      expect(denied.code, 'LOCAL_REPORT_UNAVAILABLE');
      expect(
        denied.message,
        'The local report is unavailable for the current workspace policy.',
      );
      expect(denied.toString(), isNot(contains(_memberSecret)));
      expect(denied.toString(), isNot(contains(_otherOwnerSecret)));

      final recent = await diagnostics.recent();
      expect(recent, hasLength(1));
      expect(recent.single.code, 'LOCAL_REPORT_UNAVAILABLE');
      expect(recent.single.safeExplanation, isNot(contains(_memberSecret)));
      expect(recent.single.recommendedAction, isNot(contains(_memberSecret)));
      expect(await diagnostics.exportJson(), isNot(contains(_memberSecret)));
      expect(
        await diagnostics.exportJson(),
        isNot(contains(_otherOwnerSecret)),
      );
    },
    // Two complete policy-projected scans of ~1,000 rows and real password
    // verification on each of three identity transitions are intentionally
    // retained; the unit-test default 30s budget is too short on Windows.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'S044-BOUND02 raw scoped overflow is normalized to the same generic unavailable result',
    () async {
      await authenticateMember();
      // SQL batches seed synthetic records only; report execution still uses
      // the real store, row/field policy, installed report and service. These
      // 9,002 extra rows are outside the member's S042 row grant and carry
      // sentinels, bringing the scoped raw set above 10,000.
      await _seedRawOverflowRows(databasePath);

      LocalSampleReportResult? partial;
      ExtensionStoreException? failure;
      try {
        partial = await service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'category_totals',
          scope: _scope,
        );
      } on ExtensionStoreException catch (caught) {
        failure = caught;
      }
      expect(partial, isNull);
      final denied = failure!;
      expect(denied.code, 'LOCAL_REPORT_UNAVAILABLE');
      expect(
        denied.message,
        'The local report is unavailable for the current workspace policy.',
      );
      expect(denied.toString(), isNot(contains(_overflowSecret)));
      expect(denied.toString(), isNot(contains(_memberSecret)));

      final recent = await diagnostics.recent();
      expect(recent, hasLength(1));
      expect(recent.single.code, 'LOCAL_REPORT_UNAVAILABLE');
      expect(recent.single.safeExplanation, isNot(contains(_overflowSecret)));
      expect(recent.single.recommendedAction, isNot(contains(_overflowSecret)));
      final exported = await diagnostics.exportJson();
      expect(exported, isNot(contains(_overflowSecret)));
      expect(exported, isNot(contains(_memberSecret)));
    },
  );
}
