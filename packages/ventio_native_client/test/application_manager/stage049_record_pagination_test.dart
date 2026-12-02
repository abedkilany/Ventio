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

// S049 repository/service assertions. All definitions remain NOT_RUN under
// D-005; member authorization is exercised only at this internal data seam.
const _moduleId = 'com.example.s049_record_pages';
const _ownerPassword = 'S049-Record-Pages-Owner-Password-2026!';
const _memberPassword = 'S049-Record-Pages-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's049-org',
  companyId: 's049-company',
  branchId: 's049-branch',
);

Map<String, dynamic> _itemDocType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s049_record_pages.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s049_record_pages.item.read',
    'create': 'extension.com_example_s049_record_pages.item.create',
    'update': 'extension.com_example_s049_record_pages.item.update',
    'delete': 'extension.com_example_s049_record_pages.item.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_s049_record_pages.item.name',
    },
    {
      'name': 'visibility',
      'type': 'text',
      'required': true,
      'maxLength': 16,
      'label': 'Visibility',
      'labelKey': 'extension.com_example_s049_record_pages.item.visibility',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s049_record_pages.item.secret',
    },
  ],
  'ui': {
    'listColumns': ['name', 'secret'],
    'formFields': ['name', 'visibility', 'secret'],
    'detailFields': ['name'],
    'pageTitle': 'Items',
    'pageTitleKey': 'extension.com_example_s049_record_pages.item.page_title',
    'pageIcon': 'list',
    'pageOrder': 0,
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late String memberRoleId;
  late LocalIdentityRepository policyOwnerIdentity;
  late LocalStoreTransactionCoordinator policyTransactions;

  final ownerClock = () => DateTime.utc(2026, 12, 2, 10);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s049_pages_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      singleInstance: false,
      clock: ownerClock,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S049 list workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S049 Record Pages',
      description: 'Synthetic page-boundary and policy fixture.',
    );
    await store.saveDocType(_itemDocType());
    await store.activate(_moduleId);

    final member = await store.createLocalUser(
      username: 's049-record-member',
      displayName: 'S049 Record Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S049 Record Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {
        'op': 'eq',
        'field': 'visibility',
        'value': 'visible',
      },
    );

    for (var index = 0; index < 8; index++) {
      final visible = index.isEven;
      final prefix = visible ? 'visible' : 'hidden';
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Item',
        recordId: '$prefix-${index.toString().padLeft(2, '0')}',
        scope: _scope,
        values: {
          'name': 'Group ${index % 4}',
          'visibility': visible ? 'visible' : 'hidden',
          'secret': 'S049-PRIVATE-SENTINEL-$index',
        },
      );
    }

    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    policyTransactions = LocalStoreTransactionCoordinator(
      database,
      databasePath,
    );
    policyOwnerIdentity = LocalIdentityRepository(
      transactions: policyTransactions,
      enforceIdentity: true,
      clock: ownerClock,
    );
    await policyOwnerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final policySchema = LocalSchemaRepository(
      transactions: policyTransactions,
      identity: policyOwnerIdentity,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: policyTransactions,
      identity: policyOwnerIdentity,
      schema: policySchema,
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      fieldPath: 'name',
      operation: 'read',
      effect: 'ALLOW',
    );
    await policyOwnerIdentity.signOutLocalOwner();
    await policyTransactions.close();

    await store.internalAuthenticateLocalUser(
      username: 's049-record-member',
      password: _memberPassword,
    );
  });

  tearDown(() async {
    await store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test('S049 offset follows row filtering, safe projection and stable tie order', () async {
    final rows = await LocalApplicationService(store).listRecords(
      moduleId: _moduleId,
      docTypeName: 'Item',
      scope: _scope,
      sortField: 'name',
      ascending: true,
      offset: 1,
      limit: 2,
    );

    expect(rows.map((row) => row.recordId), ['visible-04', 'visible-02']);
    expect(rows, hasLength(2));
    for (final row in rows) {
      expect(row.values.keys.toSet(), {'name'});
      expect(row.values.toString(), isNot(contains('S049-PRIVATE-SENTINEL')));
      expect(row.values['name'], startsWith('Group '));
    }
    final descendingRows = await LocalApplicationService(store).listRecords(
      moduleId: _moduleId,
      docTypeName: 'Item',
      scope: _scope,
      sortField: 'name',
      ascending: false,
      offset: 1,
      limit: 2,
    );
    expect(
      descendingRows.map((row) => row.recordId),
      ['visible-06', 'visible-00'],
    );
    await expectLater(
      LocalApplicationService(store).listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        offset: -1,
      ),
      throwsArgumentError,
    );
  });

  test('S049 search and query fields cannot observe denied values', () async {
    final service = LocalApplicationService(store);
    final secretSearch = await service.listRecords(
      moduleId: _moduleId,
      docTypeName: 'Item',
      scope: _scope,
      search: 'S049-PRIVATE-SENTINEL',
    );
    expect(secretSearch, isEmpty);

    await expectLater(
      service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        filterField: 'secret',
        filterContains: 'S049-PRIVATE-SENTINEL',
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_FIELD_PERMISSION_DENIED',
        ),
      ),
    );
  });
}
