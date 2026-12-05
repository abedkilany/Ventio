import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/application_catalog_repository.dart';
import 'package:ventio_native_client/src/applications/application_lifecycle_repository.dart';
import 'package:ventio_native_client/src/applications/local_extension.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_deletion_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/records/local_relationship_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _moduleId = 'com.example.s041_operations';
const _hierarchyModuleId = 'com.example.s041_operation_hierarchy';
const _ownerPassword = 'S041-Local-Owner-Password-2026!';
const _memberPassword = 'S041-Local-Member-Password-2026!';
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
  'labelKey': 'extension.com_example_s041_operations.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'relationships': [
    {
      'id': 'relatedAssets',
      'name': 'Related assets',
      'targetDocType': 'Asset',
      'cardinality': 'manyToMany',
      'onDelete': 'restrict',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s041_operations.asset.read',
    'create': 'extension.com_example_s041_operations.asset.create',
    'update': 'extension.com_example_s041_operations.asset.update',
    'delete': 'extension.com_example_s041_operations.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s041_operations.asset.field.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Map<String, dynamic> _numberedDocType() => {
  'name': 'NumberedAsset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Numbered asset',
  'labelKey': 'extension.com_example_s041_operations.numbered_asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'naming': {
    'seriesId': 'numbered-asset',
    'field': 'documentNumber',
    'prefix': 'AST-',
    'padding': 4,
    'resetPolicy': 'never',
    'gapPolicy': 'preserve',
    'scope': 'doctype',
  },
  'permissions': {
    'read': 'extension.com_example_s041_operations.numbered_asset.read',
    'create': 'extension.com_example_s041_operations.numbered_asset.create',
    'update': 'extension.com_example_s041_operations.numbered_asset.update',
    'delete': 'extension.com_example_s041_operations.numbered_asset.delete',
  },
  'fields': [
    {
      'name': 'documentNumber',
      'type': 'text',
      'required': false,
      'readOnly': true,
      'maxLength': 80,
      'label': 'Document number',
      'labelKey':
          'extension.com_example_s041_operations.numbered_asset.document_number',
    },
  ],
  'ui': {
    'listColumns': ['documentNumber'],
    'formFields': ['documentNumber'],
    'detailFields': ['documentNumber'],
  },
};

Map<String, dynamic> _hierarchyDocType() => {
  'name': 'Category',
  'moduleId': _hierarchyModuleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Category',
  'labelKey': 'extension.com_example_s041_operation_hierarchy.category.name',
  'hierarchy': {'parentField': 'parent', 'maxDepth': 8},
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s041_operation_hierarchy.category.read',
    'create': 'extension.com_example_s041_operation_hierarchy.category.create',
    'update': 'extension.com_example_s041_operation_hierarchy.category.update',
    'delete': 'extension.com_example_s041_operation_hierarchy.category.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey':
          'extension.com_example_s041_operation_hierarchy.category.title',
    },
    {
      'name': 'parent',
      'type': 'reference',
      'referenceTo': 'Category',
      'required': false,
      'label': 'Parent',
      'labelKey':
          'extension.com_example_s041_operation_hierarchy.category.parent',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'parent'],
    'detailFields': ['title', 'parent'],
  },
};

class _RevokingOperationIdentity extends LocalIdentityRepository {
  _RevokingOperationIdentity({
    required super.transactions,
    required super.clock,
  }) : super(enforceIdentity: true);

  Future<void> Function()? revokeAfterOuterCheck;

  @override
  Future<void> requireLocalPermission(String permission) async {
    await super.requireLocalPermission(permission);
    final revoke = revokeAfterOuterCheck;
    revokeAfterOuterCheck = null;
    await revoke?.call();
  }
}

void main() {
  late Directory temporary;
  late String databasePath;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late LocalIdentityRepository ownerIdentity;
  late LocalIdentityRepository memberIdentity;
  late LocalApplicationCatalogRepository catalog;
  late LocalApplicationLifecycleRepository lifecycle;
  late LocalRecordRepository records;
  late LocalRecordDeletionRepository recordDeletion;
  late ExtensionBundle operationBundle;
  late Map<String, dynamic> operationPackage;
  late LocalNumberingRepository numbering;
  late LocalRelationshipRepository relationships;
  late LocalRecordFieldPermissionsRepository ownerFieldPermissions;
  late LocalRecordFieldPermissionsRepository memberFieldPermissions;
  late LocalRoleSummary operatorRole;
  late LocalRoleSummary denyRole;
  _RevokingOperationIdentity? revocationIdentity;

  DateTime clock() => DateTime.utc(2026, 12, 1, 12);

  Future<void> allow(String key) => ownerIdentity
      .setLocalRolePermission(
        roleId: operatorRole.roleId,
        permission: key,
        effect: LocalPermissionEffect.allow,
      )
      .then((_) {});

  Future<void> deny(String key) => ownerIdentity
      .setLocalRolePermission(
        roleId: denyRole.roleId,
        permission: key,
        effect: LocalPermissionEffect.deny,
      )
      .then((_) {});

  Future<void> remove(String roleId, String key) => ownerIdentity
      .removeLocalRolePermission(roleId: roleId, permission: key)
      .then((_) {});

  Future<void> allowField({
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) => ownerFieldPermissions.setPolicy(
    roleId: operatorRole.roleId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    fieldPath: fieldPath,
    operation: operation,
    effect: 'ALLOW',
  );

  Future<int> recordCount() async =>
      (await database.rawQuery(
            'SELECT COUNT(*) AS row_count FROM local_extension_records WHERE module_id = ?',
            [_moduleId],
          )).single['row_count']!
          as int;

  Future<int> recordDeletedFlag() async =>
      (await database.query(
            'local_extension_records',
            columns: const ['is_deleted'],
            where: 'record_id = ? AND module_id = ?',
            whereArgs: ['record-one', _moduleId],
            limit: 1,
          )).single['is_deleted']!
          as int;

  Future<String> extensionState() async =>
      (await database.query(
            localExtensionsTableName,
            columns: const ['state'],
            where: 'module_id = ?',
            whereArgs: [_moduleId],
            limit: 1,
          )).single['state']!
          as String;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    revocationIdentity = null;
    temporary = await Directory.systemTemp.createTemp('ventio_s041_ops_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    final setup = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: false,
    );
    await setup.createLocalWorkspace(
      workspaceName: 'S041 Operation Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await setup.createExtension(
      moduleId: _moduleId,
      displayName: 'Operation Fixture',
      description: 'A local service boundary fixture.',
    );
    await setup.saveDocType(_docType());
    await setup.activate(_moduleId);
    await setup.createExtension(
      moduleId: _hierarchyModuleId,
      displayName: 'Hierarchy Operation Fixture',
      description: 'A separate local hierarchy read boundary fixture.',
    );
    await setup.saveDocType(_hierarchyDocType());
    await setup.activate(_hierarchyModuleId);
    await setup.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'record-one',
      scope: _scope,
      values: const {'name': 'Original'},
    );
    await setup.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'record-two',
      scope: _scope,
      values: const {'name': 'Related target'},
    );
    operationPackage = await setup.exportLocalPackage(_moduleId);
    await setup.saveDocType(_numberedDocType());
    operationBundle = await setup.exportBundle(_moduleId);
    await setup.createRecord(
      moduleId: _hierarchyModuleId,
      docTypeName: 'Category',
      recordId: 'category-root',
      scope: _scope,
      values: const {'title': 'Root', 'parent': null},
    );
    await setup.createRecord(
      moduleId: _hierarchyModuleId,
      docTypeName: 'Category',
      recordId: 'category-child',
      scope: _scope,
      values: const {'title': 'Child', 'parent': 'category-root'},
    );
    final member = await setup.createLocalUser(
      username: 'operation-member',
      displayName: 'Operation Member',
      password: _memberPassword,
    );
    operatorRole = await setup.createLocalRole(name: 'S041 Operator');
    denyRole = await setup.createLocalRole(name: 'S041 Denials');
    await setup.assignLocalRole(
      userId: member.userId,
      roleId: operatorRole.roleId,
    );
    await setup.assignLocalRole(userId: member.userId, roleId: denyRole.roleId);
    await setup.close();

    database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    ownerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    memberIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    await ownerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await memberIdentity.authenticateLocalUser(
      username: 'operation-member',
      password: _memberPassword,
    );

    final ownerSchema = LocalSchemaRepository(
      transactions: transactions,
      identity: ownerIdentity,
    );
    ownerFieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: ownerSchema,
    );
    for (final operation in const ['read', 'create', 'update']) {
      await allowField(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'name',
        operation: operation,
      );
    }
    await allowField(
      moduleId: _moduleId,
      docTypeName: 'NumberedAsset',
      fieldPath: 'documentNumber',
      operation: 'read',
    );
    for (final fieldPath in const ['title', 'parent']) {
      await allowField(
        moduleId: _hierarchyModuleId,
        docTypeName: 'Category',
        fieldPath: fieldPath,
        operation: 'read',
      );
    }

    final schema = LocalSchemaRepository(
      transactions: transactions,
      identity: memberIdentity,
    );
    memberFieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: memberIdentity,
      schema: schema,
    );
    numbering = LocalNumberingRepository(
      transactions: transactions,
      identity: memberIdentity,
      schema: schema,
      clock: clock,
    );
    records = LocalRecordRepository(
      transactions: transactions,
      identity: memberIdentity,
      identityIds: memberIdentity,
      schema: schema,
      fieldPermissions: memberFieldPermissions,
      enforceLocalIdentity: true,
      numbering: numbering,
      clock: clock,
    );
    relationships = LocalRelationshipRepository(
      transactions: transactions,
      identity: memberIdentity,
      schema: schema,
      records: records,
      clock: clock,
    );
    recordDeletion = LocalRecordDeletionRepository(
      transactions: transactions,
      identity: memberIdentity,
      schema: schema,
      relationships: relationships,
      numbering: numbering,
      clock: clock,
    );
    catalog = LocalApplicationCatalogRepository(
      transactions: transactions,
      identity: memberIdentity,
      clock: clock,
    );
    lifecycle = LocalApplicationLifecycleRepository(
      transactions: transactions,
      identity: memberIdentity,
      catalog: catalog,
      records: records,
      identityIds: memberIdentity,
      relationships: relationships,
      schema: schema,
      platformApiVersion: currentPlatformApiVersion,
      numbering: numbering,
      clock: clock,
    );
  });

  tearDown(() async {
    ownerIdentity.signOutLocalOwner();
    memberIdentity.signOutLocalOwner();
    revocationIdentity?.signOutLocalOwner();
    await transactions.close();
    await temporary.delete(recursive: true);
  });

  test(
    'CRUD service boundaries deny missing grants before side effects',
    () async {
      final initialCount = await recordCount();
      await expectLater(
        records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        records.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        records.countRecords(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-denied',
          scope: _scope,
          values: const {'name': 'Must not appear'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
          expectedRevision: 1,
          values: const {'name': 'Must not replace'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await recordCount(), initialCount);
      final unchanged = await database.query(
        'local_extension_records',
        columns: const ['data_json', 'revision'],
        where: 'record_id = ?',
        whereArgs: ['record-one'],
        limit: 1,
      );
      expect(unchanged.single['revision'], 1);
      expect(unchanged.single['data_json'], contains('Original'));

      await allow('platform.records.read');
      final readable = await records.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'record-one',
        scope: _scope,
      );
      expect(readable?.values['name'], 'Original');
      expect(
        await records.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        hasLength(initialCount),
      );
      expect(await records.countRecords(_moduleId), initialCount);

      await allow('platform.records.create');
      await records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'record-created-by-grant',
        scope: _scope,
        values: const {'name': 'Created by grant'},
      );
      expect(await recordCount(), initialCount + 1);

      await deny('platform.records.create');
      await expectLater(
        records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-created-denied',
          scope: _scope,
          values: const {'name': 'DENY must override ALLOW'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await recordCount(), initialCount + 1);
      expect(
        await database.query(
          'local_extension_records',
          where: 'record_id = ? AND module_id = ?',
          whereArgs: ['record-created-denied', _moduleId],
        ),
        isEmpty,
      );
      await remove(denyRole.roleId, 'platform.records.create');

      await allow('platform.records.update');
      final updated = await records.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'record-one',
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Updated by grant'},
      );
      expect(updated.values['name'], 'Updated by grant');

      await deny('platform.records.update');
      await expectLater(
        records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
          expectedRevision: 2,
          values: const {'name': 'DENY must preserve the granted update'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      final afterDeniedUpdate = await database.query(
        'local_extension_records',
        columns: const ['data_json', 'revision'],
        where: 'record_id = ? AND module_id = ?',
        whereArgs: ['record-one', _moduleId],
        limit: 1,
      );
      expect(afterDeniedUpdate.single['revision'], 2);
      expect(
        afterDeniedUpdate.single['data_json'],
        contains('Updated by grant'),
      );
      await remove(denyRole.roleId, 'platform.records.update');

      await deny('platform.records.read');
      await expectLater(
        records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await remove(denyRole.roleId, 'platform.records.read');
      await remove(operatorRole.roleId, 'platform.records.read');
      await expectLater(
        records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'owner session retains the complete direct repository CRUD matrix',
    () async {
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      final ownerNumbering = LocalNumberingRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
        clock: clock,
      );
      final ownerRecords = LocalRecordRepository(
        transactions: transactions,
        identity: ownerIdentity,
        identityIds: ownerIdentity,
        schema: ownerSchema,
        fieldPermissions: ownerFieldPermissions,
        enforceLocalIdentity: true,
        numbering: ownerNumbering,
        clock: clock,
      );
      final ownerRelationships = LocalRelationshipRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
        records: ownerRecords,
        clock: clock,
      );
      final ownerDeletion = LocalRecordDeletionRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
        relationships: ownerRelationships,
        numbering: ownerNumbering,
        clock: clock,
      );

      expect(
        (await ownerRecords.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ))?.values['name'],
        'Original',
      );
      expect(
        await ownerRecords.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        hasLength(2),
      );
      expect(await ownerRecords.countRecords(_moduleId), 2);

      await ownerRecords.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'owner-created-record',
        scope: _scope,
        values: const {'name': 'Owner created'},
      );
      final updated = await ownerRecords.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'owner-created-record',
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Owner updated'},
      );
      expect(updated.values['name'], 'Owner updated');
      await ownerDeletion.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'owner-created-record',
        scope: _scope,
      );
      expect(
        (await database.query(
          'local_extension_records',
          columns: const ['is_deleted'],
          where: 'record_id = ? AND module_id = ?',
          whereArgs: ['owner-created-record', _moduleId],
        )).single['is_deleted'],
        1,
      );
    },
  );

  test('hierarchy and list queries require the records read grant', () async {
    await expectLater(
      records.getHierarchyDescendants(
        moduleId: _hierarchyModuleId,
        docTypeName: 'Category',
        recordId: 'category-root',
        scope: _scope,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_PERMISSION_DENIED',
        ),
      ),
    );
    await expectLater(
      records.listHierarchyParentCandidates(
        moduleId: _hierarchyModuleId,
        docTypeName: 'Category',
        scope: _scope,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_PERMISSION_DENIED',
        ),
      ),
    );

    await allow('platform.records.read');
    expect(
      (await records.getHierarchyDescendants(
        moduleId: _hierarchyModuleId,
        docTypeName: 'Category',
        recordId: 'category-root',
        scope: _scope,
      )).map((record) => record.recordId),
      ['category-child'],
    );
    expect(
      await records.listHierarchyParentCandidates(
        moduleId: _hierarchyModuleId,
        docTypeName: 'Category',
        scope: _scope,
      ),
      hasLength(2),
    );
  });

  test(
    'write transactions recheck revocation before record or link effects',
    () async {
      final raceIdentity = _RevokingOperationIdentity(
        transactions: transactions,
        clock: clock,
      );
      revocationIdentity = raceIdentity;
      await raceIdentity.authenticateLocalUser(
        username: 'operation-member',
        password: _memberPassword,
      );
      final raceSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: raceIdentity,
      );
      final raceFieldPermissions = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: raceIdentity,
        schema: raceSchema,
      );
      final raceNumbering = LocalNumberingRepository(
        transactions: transactions,
        identity: raceIdentity,
        schema: raceSchema,
        clock: clock,
      );
      final raceRecords = LocalRecordRepository(
        transactions: transactions,
        identity: raceIdentity,
        identityIds: raceIdentity,
        schema: raceSchema,
        fieldPermissions: raceFieldPermissions,
        enforceLocalIdentity: true,
        numbering: raceNumbering,
        clock: clock,
      );
      final raceRelationships = LocalRelationshipRepository(
        transactions: transactions,
        identity: raceIdentity,
        schema: raceSchema,
        records: raceRecords,
        clock: clock,
      );

      await allow('platform.records.create');
      final originalRecordCount = await recordCount();
      raceIdentity.revokeAfterOuterCheck = () =>
          remove(operatorRole.roleId, 'platform.records.create');
      await expectLater(
        raceRecords.createRecord(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          recordId: 'numbered-revoked-before-write',
          scope: _scope,
          values: const {},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await recordCount(), originalRecordCount);
      expect(
        await database.query(
          'local_numbering_counters',
          where: 'module_id = ? AND doctype_name = ? AND series_id = ?',
          whereArgs: const [_moduleId, 'NumberedAsset', 'numbered-asset'],
        ),
        isEmpty,
      );

      await allow('platform.records.update');
      raceIdentity.revokeAfterOuterCheck = () =>
          remove(operatorRole.roleId, 'platform.records.update');
      await expectLater(
        raceRelationships.addRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'related-assets',
          sourceRecordId: 'record-one',
          targetRecordId: 'record-two',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await database.query('local_relationship_links'), isEmpty);
    },
  );

  test(
    'catalog and lifecycle entry points enforce extensions keys directly',
    () async {
      await expectLater(
        catalog.listExtensions(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        catalog.createExtension(
          moduleId: 'com.example.denied_package',
          displayName: 'Denied package',
          description: 'Must not persist without manage.',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await database.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: ['com.example.denied_package'],
        ),
        isEmpty,
      );
      await expectLater(
        lifecycle.disable(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await extensionState(), ExtensionState.active.databaseValue);

      await allow('platform.extensions.read');
      expect(
        (await catalog.listExtensions()).map((extension) => extension.moduleId),
        unorderedEquals([_moduleId, _hierarchyModuleId]),
      );
      await allow('platform.extensions.manage');
      await catalog.createExtension(
        moduleId: 'com.example.granted_package',
        displayName: 'Granted package',
        description: 'Created through the local catalog service.',
      );
      expect(
        await database.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: ['com.example.granted_package'],
        ),
        hasLength(1),
      );

      await lifecycle.disable(_moduleId);
      expect(await extensionState(), ExtensionState.disabled.databaseValue);
      await remove(operatorRole.roleId, 'platform.extensions.manage');
      await expectLater(
        lifecycle.activate(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await extensionState(), ExtensionState.disabled.databaseValue);
      await allow('platform.extensions.manage');
      await lifecycle.activate(_moduleId);
      expect(await extensionState(), ExtensionState.active.databaseValue);
    },
  );

  test(
    'package edit, install, update, and uninstall enforce manage grants',
    () async {
      final beforeEdit = await database.query(
        localExtensionsTableName,
        columns: const ['display_name', 'description', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      await expectLater(
        catalog.updateExtensionDetails(
          moduleId: _moduleId,
          displayName: 'Denied edit',
          description: 'Must remain unchanged.',
          version: '0.1.0',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      final afterDeniedEdit = await database.query(
        localExtensionsTableName,
        columns: const ['display_name', 'description', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(afterDeniedEdit.single, beforeEdit.single);

      await allow('platform.extensions.manage');
      await deny('platform.extensions.manage');
      await expectLater(
        catalog.updateExtensionDetails(
          moduleId: _moduleId,
          displayName: 'Denied role override',
          description: 'An explicit DENY overrides another role grant.',
          version: '0.1.0',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      final afterDeniedOverride = await database.query(
        localExtensionsTableName,
        columns: const ['display_name', 'description', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(afterDeniedOverride.single, beforeEdit.single);
      await remove(denyRole.roleId, 'platform.extensions.manage');

      await allow('platform.extensions.manage');
      await lifecycle.disable(_moduleId);
      await lifecycle.uninstall(_moduleId);
      final uninstalled = await database.query(
        localExtensionsTableName,
        columns: const ['state', 'installation_state', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(uninstalled.single['installation_state'], 'UNINSTALLED');
      await remove(operatorRole.roleId, 'platform.extensions.manage');

      await expectLater(
        lifecycle.installBundle(operationBundle),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      final afterDeniedInstall = await database.query(
        localExtensionsTableName,
        columns: const ['state', 'installation_state', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(afterDeniedInstall.single, uninstalled.single);

      await allow('platform.extensions.manage');
      await lifecycle.installBundle(operationBundle);
      final reinstalled = await database.query(
        localExtensionsTableName,
        columns: const ['state', 'installation_state', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(reinstalled.single['installation_state'], 'INSTALLED');

      final updatedManifest =
          Map<String, dynamic>.from(operationBundle.manifestJson)..addAll({
            'version': '0.2.0',
            'displayName': 'Updated Operation Fixture',
            'description': 'Installed through the member lifecycle boundary.',
          });
      final updatedBundle = ExtensionBundle.fromJson({
        ...operationBundle.toJson(),
        'manifest': updatedManifest,
      });
      await lifecycle.installBundle(updatedBundle);
      final updated = await database.query(
        localExtensionsTableName,
        columns: const ['display_name', 'description', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(updated.single['display_name'], 'Updated Operation Fixture');
      expect(updated.single['version'], '0.2.0');

      await lifecycle.disable(_moduleId);
      await remove(operatorRole.roleId, 'platform.extensions.manage');
      await expectLater(
        lifecycle.uninstall(_moduleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      final afterDeniedUninstall = await database.query(
        localExtensionsTableName,
        columns: const ['state', 'installation_state', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(
        afterDeniedUninstall.single['state'],
        ExtensionState.disabled.databaseValue,
      );
      expect(afterDeniedUninstall.single['installation_state'], 'INSTALLED');
      expect(afterDeniedUninstall.single['version'], '0.2.0');

      await allow('platform.extensions.manage');
      await lifecycle.uninstall(_moduleId);
      final afterUninstall = await database.query(
        localExtensionsTableName,
        columns: const ['state', 'installation_state', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(
        afterUninstall.single['state'],
        ExtensionState.disabled.databaseValue,
      );
      expect(afterUninstall.single['installation_state'], 'UNINSTALLED');
      expect(afterUninstall.single['version'], '0.2.0');

      await catalog.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Edited through catalog',
        description: 'Explicit member manage grant permits catalog edits.',
        version: '0.2.0',
      );
      final afterGrantedEdit = await database.query(
        localExtensionsTableName,
        columns: const ['display_name', 'description', 'version'],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      expect(afterGrantedEdit.single['display_name'], 'Edited through catalog');
      expect(afterGrantedEdit.single['version'], '0.2.0');
    },
  );

  test(
    'relationship and numbering variants deny missing grants before writes',
    () async {
      await expectLater(
        relationships.listLocalRelationships(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        relationships.addRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'related-assets',
          sourceRecordId: 'record-one',
          targetRecordId: 'record-two',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        relationships.removeRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'related-assets',
          sourceRecordId: 'record-one',
          targetRecordId: 'record-two',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        numbering.resetDocumentNumberSequence(
          moduleId: _moduleId,
          docTypeName: 'Asset',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          recordId: 'numbered-denied',
          scope: _scope,
          values: const {},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        numbering.resetDocumentNumberSequence(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_relationship_links',
        ),
        everyElement(containsPair('row_count', 0)),
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_numbering_counters',
        ),
        everyElement(containsPair('row_count', 0)),
      );
      expect(await recordCount(), 2);

      await allow('platform.extensions.read');
      await allow('platform.records.read');
      expect(
        await numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          scope: _scope,
        ),
        'AST-0001',
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_numbering_counters',
        ),
        everyElement(containsPair('row_count', 0)),
      );

      await allow('platform.records.update');
      await numbering.resetDocumentNumberSequence(
        moduleId: _moduleId,
        docTypeName: 'NumberedAsset',
      );
      expect(await recordCount(), 2);
      expect(
        await database.query(
          'local_numbering_counters',
          where: 'module_id = ? AND doctype_name = ? AND series_id = ?',
          whereArgs: const [_moduleId, 'NumberedAsset', 'numbered-asset'],
        ),
        isEmpty,
      );
      expect(
        await numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          scope: _scope,
        ),
        'AST-0001',
      );

      await allow('platform.records.create');
      final numbered = await records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'NumberedAsset',
        recordId: 'numbered-allowed',
        scope: _scope,
        values: const {},
      );
      expect(numbered.values['documentNumber'], 'AST-0001');
      final sequence = await database.query(
        'local_numbering_counters',
        columns: const ['next_value'],
        where: 'module_id = ? AND doctype_name = ? AND series_id = ?',
        whereArgs: const [_moduleId, 'NumberedAsset', 'numbered-asset'],
      );
      expect(sequence, hasLength(1));
      expect(sequence.single['next_value'], 2);
      expect(
        await numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          scope: _scope,
        ),
        'AST-0002',
      );
      expect(
        (await database.query(
          'local_numbering_counters',
          columns: const ['next_value'],
          where: 'module_id = ? AND doctype_name = ? AND series_id = ?',
          whereArgs: const [_moduleId, 'NumberedAsset', 'numbered-asset'],
        )).single['next_value'],
        2,
      );

      await allow('platform.records.read');
      expect(
        await relationships.listLocalRelationships(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
        ),
        hasLength(1),
      );
      await allow('platform.records.update');
      await relationships.addRelationshipLink(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'record-one',
        targetRecordId: 'record-two',
        scope: _scope,
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_relationship_links',
        ),
        everyElement(containsPair('row_count', 1)),
      );
      expect(
        await relationships.getRelationshipTargets(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'record-one',
          scope: _scope,
        ),
        hasLength(1),
      );
      await relationships.removeRelationshipLink(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'record-one',
        targetRecordId: 'record-two',
        scope: _scope,
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_relationship_links',
        ),
        everyElement(containsPair('row_count', 0)),
      );

      await allow('platform.extensions.read');
      expect(
        await numbering.previewDocumentNumber(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        ),
        isNull,
      );
      await numbering.resetDocumentNumberSequence(
        moduleId: _moduleId,
        docTypeName: 'Asset',
      );
      expect(
        await database.rawQuery(
          'SELECT COUNT(*) AS row_count FROM local_numbering_counters WHERE module_id = ? AND doctype_name = ?',
          [_moduleId, 'Asset'],
        ),
        everyElement(containsPair('row_count', 0)),
      );
    },
  );

  test(
    'application service write boundaries deny anonymous actor without mutation',
    () async {
      final securedStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      final service = LocalApplicationService(
        securedStore,
        databaseFactory: databaseFactoryFfiNoIsolate,
        supportDirectory: temporary,
      );
      final archiveParent = Directory(
        '${temporary.path}${Platform.pathSeparator}purge-archives',
      );
      await archiveParent.create();
      final extensionBefore = await database.query(
        localExtensionsTableName,
        columns: const [
          'display_name',
          'version',
          'reports_json',
          'print_formats_json',
          'state',
          'installation_state',
        ],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
        limit: 1,
      );
      final versionCountBefore = await database.rawQuery(
        'SELECT COUNT(*) AS row_count FROM local_extension_versions',
      );
      final customizationCountBefore = await database.rawQuery(
        'SELECT COUNT(*) AS row_count FROM local_extension_customizations',
      );
      final recordsBefore = await recordCount();

      Future<void> expectAuthenticationRequired(
        Future<void> Function() action,
      ) async {
        await expectLater(
          action(),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_AUTH_REQUIRED',
            ),
          ),
        );
      }

      try {
        await expectAuthenticationRequired(() => service.remove(_moduleId));
        await expectAuthenticationRequired(
          () => service.installLocalPackage(operationPackage),
        );
        await expectAuthenticationRequired(
          () => service.releaseExtensionVersion(_moduleId).then((_) {}),
        );
        await expectAuthenticationRequired(
          () => service.importCustomization(const {}).then((_) {}),
        );
        await expectAuthenticationRequired(
          () => service.setCustomizationEnabled(
            moduleId: _moduleId,
            customizationId: 'not-installed',
            enabled: false,
          ),
        );
        await expectAuthenticationRequired(
          () => service.saveReportDefinition(
            moduleId: _moduleId,
            metadata: const {},
          ),
        );
        await expectAuthenticationRequired(
          () => service.savePrintFormatDefinition(
            moduleId: _moduleId,
            metadata: const {},
          ),
        );
        await expectAuthenticationRequired(() async {
          await service.purgeExtensionRecords(
            moduleId: _moduleId,
            archiveParent: archiveParent,
            confirmed: true,
          );
        });

        expect(
          await database.query(
            localExtensionsTableName,
            columns: const [
              'display_name',
              'version',
              'reports_json',
              'print_formats_json',
              'state',
              'installation_state',
            ],
            where: 'module_id = ?',
            whereArgs: [_moduleId],
            limit: 1,
          ),
          extensionBefore,
        );
        expect(
          await database.rawQuery(
            'SELECT COUNT(*) AS row_count FROM local_extension_versions',
          ),
          versionCountBefore,
        );
        expect(
          await database.rawQuery(
            'SELECT COUNT(*) AS row_count FROM local_extension_customizations',
          ),
          customizationCountBefore,
        );
        expect(await recordCount(), recordsBefore);
        expect(await archiveParent.list().toList(), isEmpty);
      } finally {
        await securedStore.close();
      }
    },
  );

  test(
    'records delete direct store call denies anonymous actor without mutation',
    () async {
      final securedStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      try {
        await expectLater(
          securedStore.deleteLocalRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'record-one',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_AUTH_REQUIRED',
            ),
          ),
        );
        expect(await recordDeletedFlag(), 0);
      } finally {
        await securedStore.close();
      }

      final ownerStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      try {
        await ownerStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        await ownerStore.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        );
        expect(await recordDeletedFlag(), 1);
      } finally {
        await ownerStore.close();
      }
    },
  );

  test(
    'member delete boundary denies missing and explicit DENY grants atomically',
    () async {
      final original = await database.query(
        'local_extension_records',
        columns: const ['data_json', 'revision', 'updated_at_utc'],
        where: 'record_id = ? AND module_id = ?',
        whereArgs: ['record-one', _moduleId],
        limit: 1,
      );
      await expectLater(
        recordDeletion.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await recordDeletedFlag(), 0);

      await allow('platform.records.delete');
      await deny('platform.records.delete');
      await expectLater(
        recordDeletion.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'record-one',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await recordDeletedFlag(), 0);
      final unchanged = await database.query(
        'local_extension_records',
        columns: const ['data_json', 'revision', 'updated_at_utc'],
        where: 'record_id = ? AND module_id = ?',
        whereArgs: ['record-one', _moduleId],
        limit: 1,
      );
      expect(unchanged.single['data_json'], original.single['data_json']);
      expect(
        unchanged.single['updated_at_utc'],
        original.single['updated_at_utc'],
      );
      expect(unchanged.single['revision'], 1);

      await remove(denyRole.roleId, 'platform.records.delete');
      await recordDeletion.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'record-one',
        scope: _scope,
      );
      expect(await recordDeletedFlag(), 1);
    },
  );
}
