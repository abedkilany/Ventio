import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044-REPORT01, S044-MAT01, S044-FILTER01, S044-COLS01 and
// S044-REVOKE01. This fixture uses the local S041 identity/operation boundary
// and the S042/S043 repositories composed by LocalExtensionStore. It does not
// grant identity or field authority through report arguments.
const _moduleId = 'com.example.s044_local_reports';
const _ownerPassword = 'S044-Local-Owner-Password-2026!';
const _memberPassword = 'S044-Local-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_local_reports.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s044_local_reports.asset.read',
    'create': 'extension.com_example_s044_local_reports.asset.create',
    'update': 'extension.com_example_s044_local_reports.asset.update',
    'delete': 'extension.com_example_s044_local_reports.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s044_local_reports.asset.field.name',
    },
    {
      'name': 'department',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Department',
      'labelKey':
          'extension.com_example_s044_local_reports.asset.field.department',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s044_local_reports.asset.field.amount',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'department', 'amount'],
    'detailFields': ['name', 'department', 'amount'],
  },
};

Map<String, dynamic> _report({
  required String id,
  List<String> filters = const [],
  String? groupBy,
  String? sortBy,
  String aggregateField = 'amount',
}) => {
  'id': id,
  'docType': 'Asset',
  'label': 'Asset summary',
  'labelKey': 'extension.com_example_s044_local_reports.report.$id',
  'filters': filters,
  ...?groupBy == null ? null : {'groupBy': groupBy},
  ...?sortBy == null ? null : {'sortBy': sortBy},
  'descending': false,
  'aggregates': [
    {
      'id': 'total',
      'operation': 'sum',
      'field': aggregateField,
      'label': 'Total',
      'labelKey': 'extension.com_example_s044_local_reports.report.$id.total',
    },
  ],
};

Map<String, dynamic> _memberReadableReport() => {
  'id': 'asset_counts_by_name',
  'docType': 'Asset',
  'label': 'Asset counts by name',
  'labelKey':
      'extension.com_example_s044_local_reports.report.asset_counts_by_name',
  'filters': const <String>[],
  'groupBy': 'name',
  'sortBy': 'name',
  'descending': false,
  'aggregates': [
    {
      'id': 'count',
      'operation': 'count',
      'label': 'Count',
      'labelKey':
          'extension.com_example_s044_local_reports.report.asset_counts_by_name.count',
    },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late Database database;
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
      username: 'Local.Report.Member',
      password: _memberPassword,
    );
  }

  Future<void> allowMember(String permission) async {
    await authenticateOwner();
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: permission,
      effect: LocalPermissionEffect.allow,
    );
  }

  Future<ExtensionStoreException> reportFailure(String reportId) async {
    try {
      await service.runLocalReport(
        moduleId: _moduleId,
        reportId: reportId,
        scope: _scope,
      );
    } on ExtensionStoreException catch (failure) {
      return failure;
    }
    throw StateError('Expected report $reportId to be denied.');
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s044_reports_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 report workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.Report.Member',
      displayName: 'Report Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(name: 'Report reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: memberId, roleId: memberRoleId);
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Local report fixture',
      description: 'Synthetic local report authorization data.',
    );
    await store.saveDocType(_assetDocType());
    await store.activate(_moduleId);
    await store.setLocalRecordPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'read',
      effect: 'ALLOW',
      predicate: const {'op': 'true'},
    );
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(
        id: 'department_totals',
        filters: const ['department'],
        groupBy: 'department',
        sortBy: 'department',
      ),
    );
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(id: 'amount_totals', aggregateField: 'amount'),
    );
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _memberReadableReport(),
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-one',
      scope: _scope,
      values: const {
        'name': 'Asset One',
        'department': 'S044-PRIVATE-DEPARTMENT-ONE',
        'amount': 11,
      },
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-two',
      scope: _scope,
      values: const {
        'name': 'Asset Two',
        'department': 'S044-PRIVATE-DEPARTMENT-TWO',
        'amount': 19,
      },
    );
    // The additional handle reads only fixture counts; all report execution
    // goes through the actual service and the store's S041-S043 repositories.
    database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    fieldTransactions = LocalStoreTransactionCoordinator(
      database,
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
    // Keep the second identity strictly as an owner fixture writer for S043.
    // Report calls below still use LocalExtensionStore's authenticated identity.
    await fieldPermissions.setPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldPath: 'name',
      operation: 'read',
      effect: 'ALLOW',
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
    'S044-REPORT01 owner runs the saved local report through the service',
    () async {
      final result = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'department_totals',
        scope: _scope,
      );
      final currentPackage = await store.getExtension(_moduleId);

      expect(result.moduleId, _moduleId);
      expect(result.packageVersion, currentPackage!.version);
      expect(result.reportId, 'department_totals');
      expect(result.rowCount, 2);
      expect(result.groups, hasLength(2));
      expect(
        result.groups.map((group) => group.key),
        containsAll([
          'S044-PRIVATE-DEPARTMENT-ONE',
          'S044-PRIVATE-DEPARTMENT-TWO',
        ]),
      );
      expect(
        result.groups.map((group) => group.aggregates['total']),
        containsAll([11, 19]),
      );
    },
  );

  test(
    'S044-MAT01 member runs only the report covered by row and field grants',
    () async {
      await allowMember('platform.records.read');
      await authenticateMember();

      final result = await service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'asset_counts_by_name',
        scope: _scope,
      );

      expect(result.rowCount, 2);
      expect(
        result.groups.map((group) => group.key),
        containsAll(['Asset One', 'Asset Two']),
      );
      expect(
        result.groups.map((group) => group.aggregates['count']),
        everyElement(1),
      );
    },
  );

  test(
    'S044-MAT01 anonymous and missing operation grants fail closed',
    () async {
      store.signOutLocalOwner();
      await expectLater(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'department_totals',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (failure) => failure.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );

      await authenticateMember();
      // A service call that bypasses any navigation still requires both frozen
      // operation grants before it can read a saved report.
      await expectLater(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'department_totals',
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

  test('S044-MAT01 records.read alone cannot look up a local report', () async {
    await allowMember('platform.records.read');
    await store.removeLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.extensions.read',
    );
    await authenticateMember();

    await expectLater(
      service.runLocalReport(
        moduleId: _moduleId,
        reportId: 'department_totals',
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
  });

  test(
    'S044-REPORT01 ext.read without records.read cannot infer report IDs',
    () async {
      await authenticateMember();

      final savedReportFailure = await reportFailure('department_totals');
      final guessedReportFailure = await reportFailure('guessed_report_id');

      expect(savedReportFailure.code, 'LOCAL_PERMISSION_DENIED');
      expect(guessedReportFailure.code, savedReportFailure.code);
      expect(guessedReportFailure.message, savedReportFailure.message);
      expect(savedReportFailure.message, isNot(contains('department_totals')));
      expect(
        guessedReportFailure.message,
        isNot(contains('guessed_report_id')),
      );
    },
  );

  test(
    'S044-REPORT01 operation revocation applies to an already-authenticated member',
    () async {
      await allowMember('platform.extensions.read');
      await allowMember('platform.records.read');
      await authenticateMember();
      await store.requireLocalPermission('platform.extensions.read');
      await authenticateOwner();
      await store.removeLocalRolePermission(
        roleId: memberRoleId,
        permission: 'platform.records.read',
      );
      await authenticateMember();

      await expectLater(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'department_totals',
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
    'S044-FILTER01 and S044-COLS01 use generic field denial with no field leakage',
    () async {
      await allowMember('platform.extensions.read');
      await allowMember('platform.records.read');
      await authenticateMember();

      final failures = <ExtensionStoreException>[];
      Future<void> capture(Future<LocalSampleReportResult> operation) async {
        try {
          await operation;
          fail(
            'A report source field without a member read grant was exposed.',
          );
        } on ExtensionStoreException catch (failure) {
          failures.add(failure);
        }
      }

      await capture(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'department_totals',
          scope: _scope,
          filters: const {'department': 'S044-PRIVATE-DEPARTMENT-ONE'},
        ),
      );
      await capture(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'department_totals',
          scope: _scope,
        ),
      );
      await capture(
        service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'amount_totals',
          scope: _scope,
        ),
      );

      expect(failures, hasLength(3));
      expect(failures.map((failure) => failure.code).toSet(), {
        'LOCAL_FIELD_PERMISSION_DENIED',
      });
      expect(failures.map((failure) => failure.message).toSet(), hasLength(1));
      for (final failure in failures) {
        expect(failure.message, isNot(contains('department')));
        expect(failure.message, isNot(contains('amount')));
        expect(failure.message, isNot(contains('S044-PRIVATE-DEPARTMENT')));
      }
    },
  );
}
