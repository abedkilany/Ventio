@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_deletion_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/records/local_relationship_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S042 source assertions. Every case in this file remains NOT_RUN under D-005.
const _moduleId = 'com.example.s042_record_permissions';
const _ownerPassword = 'S042-Local-Owner-Password-2026!';
const _memberAPassword = 'S042-Local-Member-A-Password-2026!';
const _memberBPassword = 'S042-Local-Member-B-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);
const _otherOrganizationScope = RecordScope(
  organizationId: 'org-two',
  companyId: 'company-one',
  branchId: 'branch-one',
);
const _otherCompanyScope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-two',
  branchId: 'branch-one',
);
const _otherBranchScope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-two',
);

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s042_record_permissions.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'hierarchy': {'parentField': 'parentAsset', 'maxDepth': 4},
  'relationships': [
    {
      'id': 'cascadeAssets',
      'name': 'Cascaded assets',
      'targetDocType': 'Asset',
      'cardinality': 'manyToMany',
      'onDelete': 'cascade',
    },
    {
      'id': 'relatedAssets',
      'name': 'Related assets',
      'targetDocType': 'Asset',
      'cardinality': 'manyToMany',
      'onDelete': 'restrict',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s042_record_permissions.asset.read',
    'create': 'extension.com_example_s042_record_permissions.asset.create',
    'update': 'extension.com_example_s042_record_permissions.asset.update',
    'delete': 'extension.com_example_s042_record_permissions.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s042_record_permissions.asset.name',
    },
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Owner key',
      'labelKey': 'extension.com_example_s042_record_permissions.asset.owner',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s042_record_permissions.asset.amount',
    },
    {
      'name': 'policyPayload',
      'type': 'text',
      'required': false,
      'maxLength': 8192,
      'label': 'Policy payload',
      'labelKey':
          'extension.com_example_s042_record_permissions.asset.policy_payload',
    },
    {
      'name': 'parentAsset',
      'type': 'reference',
      'referenceTo': 'Asset',
      'required': false,
      'label': 'Parent asset',
      'labelKey': 'extension.com_example_s042_record_permissions.asset.parent',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'ownerKey', 'amount', 'parentAsset'],
    'detailFields': ['name', 'ownerKey', 'amount', 'parentAsset'],
  },
};

Map<String, dynamic> _rowPredicate(
  String ownerKey, {
  String field = 'ownerKey',
}) => {'op': 'eq', 'field': field, 'value': ownerKey};

Map<String, dynamic> _sessionUserPredicate() => {
  'op': 'eq',
  'field': 'ownerKey',
  'value': {'context': 'session.userId'},
};

Map<String, dynamic> _truePredicate() => {'op': 'true'};

Map<String, dynamic> _numberedAssetDocType() => {
  'name': 'NumberedAsset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Numbered asset',
  'labelKey':
      'extension.com_example_s042_record_permissions.numbered_asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'naming': {
    'seriesId': 'numbered-asset',
    'field': 'documentNumber',
    'prefix': 'S42-',
    'padding': 4,
    'resetPolicy': 'never',
    'gapPolicy': 'preserve',
    'scope': 'doctype',
  },
  'permissions': {
    'read': 'extension.com_example_s042_record_permissions.numbered_asset.read',
    'create':
        'extension.com_example_s042_record_permissions.numbered_asset.create',
    'update':
        'extension.com_example_s042_record_permissions.numbered_asset.update',
    'delete':
        'extension.com_example_s042_record_permissions.numbered_asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey':
          'extension.com_example_s042_record_permissions.numbered_asset.field.name',
    },
    {
      'name': 'ownerKey',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Owner key',
      'labelKey':
          'extension.com_example_s042_record_permissions.numbered_asset.field.owner',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s042_record_permissions.numbered_asset.field.amount',
    },
    {
      'name': 'documentNumber',
      'type': 'text',
      'required': false,
      'readOnly': true,
      'maxLength': 80,
      'label': 'Document number',
      'labelKey':
          'extension.com_example_s042_record_permissions.numbered_asset.number',
    },
  ],
  'ui': {
    'listColumns': ['documentNumber', 'name'],
    'formFields': ['name', 'ownerKey', 'amount'],
    'detailFields': ['documentNumber', 'name', 'ownerKey', 'amount'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  Directory? seedDirectory;
  late String seedPath;
  tearDownAll(() async {
    await seedDirectory?.delete(recursive: true);
  });

  late Directory temporary;
  late String databasePath;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late LocalIdentityRepository ownerIdentity;
  late LocalIdentityRepository memberAIdentity;
  late LocalIdentityRepository memberBIdentity;
  late _MemberAccess memberA;
  late _MemberAccess memberB;
  late LocalRecordPermissionsRepository ownerPolicies;
  late LocalRecordFieldPermissionsRepository ownerFieldPolicies;
  late LocalRoleSummary memberARole;
  late LocalRoleSummary memberBRole;
  late LocalUserSummary memberAUser;
  late LocalUserSummary memberBUser;

  DateTime clock() => DateTime.utc(2026, 12, 2, 3);

  Future<void> allowOperation(LocalRoleSummary role, String operation) =>
      ownerIdentity.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.$operation',
        effect: LocalPermissionEffect.allow,
      );

  Future<void> setPolicy(
    LocalRoleSummary role,
    String operation,
    String effect,
    Map<String, dynamic> predicate, {
    String docTypeName = 'Asset',
  }) => ownerPolicies.setPolicy(
    roleId: role.roleId,
    moduleId: _moduleId,
    docTypeName: docTypeName,
    operation: operation,
    effect: effect,
    predicate: predicate,
  );

  Future<int> rawRecordCount() async =>
      (await database.rawQuery(
            'SELECT COUNT(*) AS row_count FROM local_extension_records WHERE module_id = ?',
            [_moduleId],
          )).single['row_count']!
          as int;

  Future<List<Map<String, Object?>>> row(String recordId) => database.query(
    'local_extension_records',
    where: 'record_id = ? AND module_id = ?',
    whereArgs: [recordId, _moduleId],
    limit: 1,
  );

  setUpAll(() async {
    final directory = await Directory.systemTemp.createTemp(
      'ventio_security_seed_',
    );
    seedDirectory = directory;
    seedPath = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    final seed = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: seedPath,
      enforceLocalIdentity: false,
      singleInstance: false,
      clock: clock,
    );
    try {
      await seed.createLocalWorkspace(
        workspaceName: 'S042 Row Policy Workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await seed.createExtension(
        moduleId: _moduleId,
        displayName: 'S042 Row Policy Fixture',
        description: 'Synthetic two-role record-policy fixture.',
      );
      await seed.saveDocType(_assetDocType());
      await seed.activate(_moduleId);

      memberAUser = await seed.createLocalUser(
        username: 's042-member-a',
        displayName: 'S042 Member A',
        password: _memberAPassword,
      );
      memberBUser = await seed.createLocalUser(
        username: 's042-member-b',
        displayName: 'S042 Member B',
        password: _memberBPassword,
      );
      memberARole = await seed.createLocalRole(name: 'S042 Member A Role');
      memberBRole = await seed.createLocalRole(name: 'S042 Member B Role');
      await seed.assignLocalRole(
        userId: memberAUser.userId,
        roleId: memberARole.roleId,
      );
      await seed.assignLocalRole(
        userId: memberBUser.userId,
        roleId: memberBRole.roleId,
      );
      for (final role in [memberARole, memberBRole]) {
        for (final operation in ['read', 'create', 'update', 'delete']) {
          await seed.setLocalRolePermission(
            roleId: role.roleId,
            permission: 'platform.records.$operation',
            effect: LocalPermissionEffect.allow,
          );
        }
      }
      for (final record in const [
        (
          id: 'asset-a-1',
          name: 'Alpha A one',
          owner: 'member-a',
          amount: 10,
          parent: null,
          scope: _scope,
        ),
        (
          id: 'asset-a-2',
          name: 'Gamma A two',
          owner: 'member-a',
          amount: 30,
          parent: 'asset-a-1',
          scope: _scope,
        ),
        (
          id: 'asset-b-1',
          name: 'Beta B one',
          owner: 'member-b',
          amount: 20,
          parent: null,
          scope: _scope,
        ),
        (
          id: 'asset-b-child',
          name: 'Delta B child',
          owner: 'member-b',
          amount: 40,
          parent: 'asset-a-1',
          scope: _scope,
        ),
        (
          id: 'asset-a-other-org',
          name: 'Other organization A',
          owner: 'member-a',
          amount: 50,
          parent: null,
          scope: _otherOrganizationScope,
        ),
        (
          id: 'asset-a-other-company',
          name: 'Other company A',
          owner: 'member-a',
          amount: 60,
          parent: null,
          scope: _otherCompanyScope,
        ),
        (
          id: 'asset-a-other-branch',
          name: 'Other branch A',
          owner: 'member-a',
          amount: 70,
          parent: null,
          scope: _otherBranchScope,
        ),
      ]) {
        await seed.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.id,
          scope: record.scope,
          values: {
            'name': record.name,
            'ownerKey': record.owner,
            'amount': record.amount,
            'parentAsset': record.parent,
          },
        );
      }
      await seed.saveDocType(_numberedAssetDocType());
    } finally {
      await seed.close();
    }
    // Only copy a closed, fully flushed fixture. Each case gets its own database.
    for (final suffix in ['-wal', '-shm', '-journal']) {
      if (await File('$seedPath$suffix').exists()) {
        throw StateError('Seed database still has an active sidecar: $suffix');
      }
    }
  });

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s042_rows_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';

    final caseDirectory = temporary;
    addTearDown(() => caseDirectory.delete(recursive: true));
    await File(seedPath).copy(databasePath);

    database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    addTearDown(transactions.close);
    ownerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    addTearDown(ownerIdentity.signOutLocalOwner);
    memberAIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    addTearDown(memberAIdentity.signOutLocalOwner);
    memberBIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    addTearDown(memberBIdentity.signOutLocalOwner);
    await ownerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await memberAIdentity.authenticateLocalUser(
      username: 's042-member-a',
      password: _memberAPassword,
    );
    await memberBIdentity.authenticateLocalUser(
      username: 's042-member-b',
      password: _memberBPassword,
    );

    final ownerSchema = LocalSchemaRepository(
      transactions: transactions,
      identity: ownerIdentity,
    );
    ownerPolicies = LocalRecordPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: ownerSchema,
    );
    ownerFieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: ownerSchema,
    );
    // S042 assertions exercise row policy and operation scope. Give both
    // fixture roles explicit field grants so the new S043 default-deny field
    // layer does not silently change those earlier assertions.
    for (final role in [memberARole, memberBRole]) {
      for (final (docTypeName, fields) in [
        (
          'Asset',
          ['name', 'ownerKey', 'amount', 'policyPayload', 'parentAsset'],
        ),
        ('NumberedAsset', ['name', 'ownerKey', 'amount', 'documentNumber']),
      ]) {
        for (final fieldPath in fields) {
          for (final operation in ['read', 'create', 'update']) {
            await ownerFieldPolicies.setPolicy(
              roleId: role.roleId,
              moduleId: _moduleId,
              docTypeName: docTypeName,
              fieldPath: fieldPath,
              operation: operation,
              effect: 'ALLOW',
            );
          }
        }
      }
    }
    memberA = _MemberAccess(transactions, memberAIdentity, clock);
    memberB = _MemberAccess(transactions, memberBIdentity, clock);
  });



  test(
    'S042-ROW01 disjoint roles filter direct, list, search, sort and count reads',
    () async {
      await allowOperation(memberARole, 'read');
      await allowOperation(memberBRole, 'read');
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));
      await setPolicy(memberBRole, 'read', 'ALLOW', _rowPredicate('member-b'));
      final ownerAccess = _MemberAccess(transactions, ownerIdentity, clock);
      await ownerAccess.records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-a-0',
        scope: _scope,
        values: {
          'name': 'Hidden row sorts before authorized rows',
          'ownerKey': 'unassigned',
          'amount': 0,
          'parentAsset': null,
        },
      );

      expect(
        (await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ))?.recordId,
        'asset-a-1',
      );
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b-1',
          scope: _scope,
        ),
        isNull,
        reason: 'A direct-ID probe must not reveal another role’s row.',
      );
      final missing = await memberA.records.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-does-not-exist',
        scope: _scope,
      );
      expect(
        missing,
        isNull,
        reason: 'Hidden and absent direct IDs have the same result.',
      );

      for (final outsideScope in [
        ('asset-a-other-org', _otherOrganizationScope),
        ('asset-a-other-company', _otherCompanyScope),
        ('asset-a-other-branch', _otherBranchScope),
      ]) {
        expect(
          await memberA.records.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: outsideScope.$1,
            scope: _scope,
          ),
          isNull,
          reason:
              'A row-policy ALLOW must not broaden the organization/company/branch RecordScope.',
        );
        expect(
          (await memberA.records.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: outsideScope.$1,
            scope: outsideScope.$2,
          ))?.recordId,
          outsideScope.$1,
        );
      }
      await expectLater(
        memberA.records.hasActiveLocalRecordForAttachments(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_OWNER_REQUIRED',
          ),
        ),
        reason:
            'Scope-free attachment existence is restricted to the current owner.',
      );
      expect(
        await ownerAccess.records.hasActiveLocalRecordForAttachments(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
        ),
        isTrue,
        reason: 'The owner attachment recovery path remains available.',
      );

      final rows = await memberA.records.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        sortField: 'amount',
        ascending: true,
        limit: 2,
      );
      expect(
        rows.map((record) => record.recordId),
        ['asset-a-1', 'asset-a-2'],
        reason:
            'The hidden lowest-ID row is filtered before output limit is applied.',
      );
      expect(
        (await memberA.records.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          sortField: 'amount',
          ascending: true,
          limit: 1,
        )).map((record) => record.recordId),
        ['asset-a-1'],
        reason:
            'The hidden lowest-sort-value row does not consume the visible page limit.',
      );
      expect(
        await memberA.records.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          search: 'Beta',
        ),
        isEmpty,
        reason:
            'Search must run only over rows authorized for the active role.',
      );
      expect(
        (await memberA.records.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          filterField: 'name',
          filterContains: 'Gamma',
        )).map((record) => record.recordId),
        ['asset-a-2'],
      );
      expect(await memberA.records.countRecords(_moduleId), 5);
      expect(await memberB.records.countRecords(_moduleId), 2);
      final legacyS041Fixture = _MemberAccess(
        transactions,
        memberAIdentity,
        clock,
        enforceLocalIdentity: false,
        includeRowPolicy: false,
      );
      expect(
        (await legacyS041Fixture.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b-1',
          scope: _scope,
        ))?.recordId,
        'asset-b-1',
        reason:
            'The explicit legacy S041 fixture omits S042 only when identity enforcement is disabled.',
      );
      expect(
        (await memberA.records.listUnqueuedRecords(
          scope: _scope,
        )).map((record) => record.recordId),
        ['asset-a-1', 'asset-a-2'],
      );
      expect(
        (await memberA.records.listHierarchyParentCandidates(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          currentRecordId: 'asset-a-2',
        )).map((record) => record.recordId),
        ['asset-a-1'],
        reason:
            'Hierarchy selectors must omit rows outside the active role scope.',
      );
      expect(
        (await memberA.records.getHierarchyDescendants(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        )).map((record) => record.recordId),
        ['asset-a-2'],
      );
      expect(
        await rawRecordCount(),
        8,
        reason: 'Authorization must not delete hidden rows.',
      );
    },
  );

  test(
    'S042-WRITE01 create checks proposed values and update checks old and new rows atomically',
    () async {
      await allowOperation(memberARole, 'create');
      await allowOperation(memberARole, 'update');
      await setPolicy(memberARole, 'create', 'ALLOW', _sessionUserPredicate());
      await setPolicy(
        memberARole,
        'update',
        'ALLOW',
        _rowPredicate('member-a'),
      );

      await setPolicy(
        memberARole,
        'create',
        'ALLOW',
        _rowPredicate('member-a'),
        docTypeName: 'NumberedAsset',
      );
      final counterRowsBefore = await database.query(
        'local_numbering_counters',
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [_moduleId, 'NumberedAsset'],
      );
      await expectLater(
        memberA.records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'NumberedAsset',
          recordId: 'number-denied-by-row-policy',
          scope: _scope,
          values: {
            'name': 'Denied numbered record',
            'ownerKey': 'member-b',
            'amount': 1,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        await database.query(
          'local_numbering_counters',
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [_moduleId, 'NumberedAsset'],
        ),
        counterRowsBefore,
        reason:
            'A row denial rolls back numbering allocation in the same transaction.',
      );
      expect(await row('number-denied-by-row-policy'), isEmpty);

      await memberA.records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-created-a',
        scope: _scope,
        values: {
          'name': 'Created for A',
          'ownerKey': memberAUser.userId,
          'amount': 40,
          'parentAsset': null,
        },
      );
      await setPolicy(memberARole, 'create', 'ALLOW', {
        'op': 'in',
        'field': 'ownerKey',
        'value': {'context': 'session.userId'},
      });
      await memberA.records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-created-a-session-in',
        scope: _scope,
        values: {
          'name': 'Created for A through singleton in predicate',
          'ownerKey': memberAUser.userId,
          'amount': 41,
          'parentAsset': null,
        },
      );
      await setPolicy(memberARole, 'create', 'ALLOW', {
        'op': 'in',
        'field': 'ownerKey',
        'value': {'context': 'session.roleIds'},
      });
      await memberA.records.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-created-a-role-in',
        scope: _scope,
        values: {
          'name': 'Created for A through role context in predicate',
          'ownerKey': memberARole.roleId,
          'amount': 42,
          'parentAsset': null,
        },
      );
      final beforeRejectedCreate = await rawRecordCount();
      await expectLater(
        memberA.records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-forged-b',
          scope: _scope,
          values: {
            'name': 'Forged for B',
            'ownerKey': memberBUser.userId,
            'amount': 50,
            'parentAsset': null,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await rawRecordCount(), beforeRejectedCreate);
      expect(await row('asset-forged-b'), isEmpty);

      await expectLater(
        memberA.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b-1',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Hidden update',
            'ownerKey': 'member-b',
            'amount': 20,
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        memberA.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-does-not-exist',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Missing update',
            'ownerKey': 'member-a',
            'amount': 20,
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
        reason: 'Hidden and missing update IDs have the same denial code.',
      );
      await expectLater(
        memberA.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-other-org',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Out of scope update',
            'ownerKey': 'member-a',
            'amount': 20,
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
        reason: 'An ALLOW in another organization cannot bypass RecordScope.',
      );

      await expectLater(
        memberA.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Transfer attempted by A',
            'ownerKey': 'member-b',
            'amount': 10,
            'parentAsset': null,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final unchanged = await row('asset-a-1');
      expect(unchanged.single['revision'], 1);
      expect(unchanged.single['data_json'], contains('Alpha A one'));
      expect(unchanged.single['data_json'], contains('member-a'));
    },
  );

  test(
    'S042-WRITE02 proposed-row denial precedes reference probes and keeps audit redacted',
    () async {
      await allowOperation(memberARole, 'create');
      await setPolicy(memberARole, 'create', 'DENY', _rowPredicate('member-a'));
      final deniedBefore = await database.query(
        'local_audit_events',
        columns: const ['sequence'],
        where: 'action = ?',
        whereArgs: ['authorization.denied'],
      );

      await expectLater(
        memberA.records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'denied-create-with-reference-sentinel',
          scope: _scope,
          values: {
            'name': 'Denied before reference lookup',
            'ownerKey': 'member-a',
            'amount': 1,
            'parentAsset': 'missing-reference-probe-sentinel',
          },
        ),
        throwsA(
          isA<ExtensionStoreException>()
              .having(
                (error) => error.code,
                'code',
                'LOCAL_RECORD_PERMISSION_DENIED',
              )
              .having(
                (error) => error.message,
                'message',
                'The record is not available.',
              ),
        ),
      );
      expect(await row('denied-create-with-reference-sentinel'), isEmpty);

      final deniedAfter = await database.query(
        'local_audit_events',
        columns: const ['target_id', 'reason_code'],
        where: 'action = ?',
        whereArgs: ['authorization.denied'],
        orderBy: 'sequence DESC',
        limit: 1,
      );
      expect(deniedAfter, hasLength(1));
      expect(deniedAfter.length, deniedBefore.length + 1);
      expect(deniedAfter.single['reason_code'], 'local_policy_unavailable');
      expect(deniedAfter.single['target_id'], isNull);
      expect(
        canonicalJson(deniedAfter),
        isNot(contains('missing-reference-probe-sentinel')),
      );
    },
  );

  test(
    'S042-REF02 hidden, absent, and out-of-scope targets share one generic reference failure',
    () async {
      await allowOperation(memberARole, 'create');
      await allowOperation(memberARole, 'read');
      await setPolicy(
        memberARole,
        'create',
        'ALLOW',
        _rowPredicate('member-a'),
      );
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));

      Future<ExtensionStoreException> rejectedReference(
        String recordId,
        String targetId,
      ) async {
        try {
          await memberA.records.createRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: recordId,
            scope: _scope,
            values: {
              'name': 'Reference target unavailable',
              'ownerKey': 'member-a',
              'amount': 1,
              'parentAsset': targetId,
            },
          );
        } on ExtensionStoreException catch (error) {
          return error;
        }
        fail('The unavailable reference target must be rejected.');
      }

      final hidden = await rejectedReference(
        'reference-hidden-target',
        'asset-b-1',
      );
      final absent = await rejectedReference(
        'reference-absent-target',
        'absent-reference-sentinel',
      );
      final outsideScope = await rejectedReference(
        'reference-outside-scope-target',
        'asset-a-other-org',
      );

      for (final error in [hidden, absent, outsideScope]) {
        expect(error.code, 'INVALID_REFERENCE');
        expect(error.message, 'The reference target is unavailable.');
        expect(error.toString(), isNot(contains('asset-b-1')));
        expect(error.toString(), isNot(contains('absent-reference-sentinel')));
        expect(error.toString(), isNot(contains('asset-a-other-org')));
      }
      expect(absent.code, hidden.code);
      expect(absent.message, hidden.message);
      expect(outsideScope.code, hidden.code);
      expect(outsideScope.message, hidden.message);
    },
  );

  test(
    'S042-REF03 create and row ALLOW cannot replace S041 reference read authority',
    () async {
      await allowOperation(memberARole, 'create');
      await ownerIdentity.setLocalRolePermission(
        roleId: memberARole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.deny,
      );
      await setPolicy(
        memberARole,
        'create',
        'ALLOW',
        _rowPredicate('member-a'),
      );

      await expectLater(
        memberA.records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'reference-without-read-authority',
          scope: _scope,
          values: {
            'name': 'Reference without S041 read authority',
            'ownerKey': 'member-a',
            'amount': 1,
            'parentAsset': 'asset-a-1',
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await row('reference-without-read-authority'), isEmpty);
    },
  );

  test(
    'S042-DELETE01 delete checks the persisted row and preserves denied state',
    () async {
      await allowOperation(memberARole, 'delete');
      await setPolicy(
        memberARole,
        'delete',
        'ALLOW',
        _rowPredicate('member-a'),
      );

      await expectLater(
        memberA.deletion.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect((await row('asset-b-1')).single['is_deleted'], 0);
      expect(await rawRecordCount(), 7);

      await memberA.deletion.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-a-2',
        scope: _scope,
      );
      expect((await row('asset-a-2')).single['is_deleted'], 1);
      expect(await rawRecordCount(), 7);
    },
  );

  test(
    'S042-REL01 both relationship endpoints and reference targets require row access',
    () async {
      await allowOperation(memberARole, 'read');
      await allowOperation(memberARole, 'create');
      await allowOperation(memberARole, 'update');
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));
      await setPolicy(
        memberARole,
        'create',
        'ALLOW',
        _rowPredicate('member-a'),
      );
      await setPolicy(
        memberARole,
        'update',
        'ALLOW',
        _rowPredicate('member-a'),
      );
      await allowOperation(memberARole, 'delete');
      await setPolicy(
        memberARole,
        'delete',
        'ALLOW',
        _rowPredicate('member-a'),
      );

      final ownerAccess = _MemberAccess(transactions, ownerIdentity, clock);
      await ownerAccess.relationships.addRelationshipLink(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'cascadeAssets',
        sourceRecordId: 'asset-a-1',
        targetRecordId: 'asset-a-2',
        scope: _scope,
      );
      await ownerAccess.relationships.addRelationshipLink(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'asset-a-1',
        targetRecordId: 'asset-b-1',
        scope: _scope,
      );

      await memberA.relationships.addRelationshipLink(
        moduleId: _moduleId,
        sourceDocType: 'Asset',
        relationshipId: 'relatedAssets',
        sourceRecordId: 'asset-a-1',
        targetRecordId: 'asset-a-2',
        scope: _scope,
      );
      expect(
        (await memberA.relationships.getRelationshipTargets(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'asset-a-1',
          scope: _scope,
        )).map((record) => record.recordId),
        ['asset-a-2'],
      );

      final linksBeforeDenied = await database.query(
        'local_relationship_links',
        columns: const [
          'relationship_id',
          'source_record_id',
          'target_record_id',
        ],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
      );
      await expectLater(
        memberA.relationships.addRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'asset-a-1',
          targetRecordId: 'asset-b-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        memberA.relationships.removeRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'asset-a-1',
          targetRecordId: 'asset-b-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
        reason:
            'A member cannot remove an edge whose target row is outside its update scope.',
      );
      await expectLater(
        memberA.relationships.addRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'asset-b-1',
          targetRecordId: 'asset-a-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        memberA.relationships.getRelationshipTargets(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: 'asset-b-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final linksAfterDenied = await database.query(
        'local_relationship_links',
        columns: const [
          'relationship_id',
          'source_record_id',
          'target_record_id',
        ],
        where: 'module_id = ?',
        whereArgs: [_moduleId],
      );
      expect(linksAfterDenied, linksBeforeDenied);

      await expectLater(
        memberA.deletion.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b-1',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
        reason:
            'A linked row denial must happen before delete cascade or restrict side effects.',
      );
      expect((await row('asset-b-1')).single['is_deleted'], 0);
      expect(
        await database.query(
          'local_relationship_links',
          columns: const [
            'relationship_id',
            'source_record_id',
            'target_record_id',
          ],
          where: 'module_id = ?',
          whereArgs: [_moduleId],
        ),
        linksBeforeDenied,
      );

      await expectLater(
        memberA.deletion.deleteLocalRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-2',
          scope: _scope,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'RELATIONSHIP_IN_USE',
          ),
        ),
        reason:
            'A restrictive link rolls back the earlier cascade-edge deletion in the same transaction.',
      );
      expect((await row('asset-a-2')).single['is_deleted'], 0);
      expect(
        await database.query(
          'local_relationship_links',
          columns: const [
            'relationship_id',
            'source_record_id',
            'target_record_id',
          ],
          where: 'module_id = ?',
          whereArgs: [_moduleId],
        ),
        linksBeforeDenied,
      );

      await expectLater(
        memberA.records.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-reference-to-b',
          scope: _scope,
          values: {
            'name': 'A cannot reference B',
            'ownerKey': 'member-a',
            'amount': 60,
            'parentAsset': 'asset-b-1',
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await row('asset-reference-to-b'), isEmpty);
    },
  );

  test(
    'S042-ROLE01 deny overrides allow and live revocation applies across sessions',
    () async {
      await allowOperation(memberARole, 'read');
      final denialRole = await ownerIdentity.createLocalRole(
        name: 'S042 Read Denial',
      );
      await ownerIdentity.assignLocalRole(
        userId: memberAUser.userId,
        roleId: denialRole.roleId,
      );
      await ownerIdentity.setLocalRolePermission(
        roleId: denialRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));
      await setPolicy(denialRole, 'read', 'DENY', _truePredicate());
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ),
        isNull,
        reason: 'An applicable row DENY overrides every role ALLOW.',
      );

      await ownerPolicies.removePolicy(
        roleId: denialRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
      );
      expect(
        (await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ))?.recordId,
        'asset-a-1',
        reason:
            'An already-open session observes the current policy on its next operation.',
      );

      await ownerPolicies.removePolicy(
        roleId: memberARole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
      );
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ),
        isNull,
        reason:
            'Removing the only applicable grant revokes access immediately.',
      );
    },
  );

  test(
    'S042-XSTORE01 live policy changes from a second store affect the next member operation',
    () async {
      await allowOperation(memberARole, 'read');
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));
      final secondDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final secondTransactions = LocalStoreTransactionCoordinator(
        secondDatabase,
        databasePath,
      );
      final secondOwnerIdentity = LocalIdentityRepository(
        transactions: secondTransactions,
        enforceIdentity: true,
        clock: clock,
      );
      try {
        await secondOwnerIdentity.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        final secondOwnerSchema = LocalSchemaRepository(
          transactions: secondTransactions,
          identity: secondOwnerIdentity,
        );
        final secondOwnerPolicies = LocalRecordPermissionsRepository(
          transactions: secondTransactions,
          identity: secondOwnerIdentity,
          schema: secondOwnerSchema,
        );
        expect(
          (await memberA.records.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'asset-a-1',
            scope: _scope,
          ))?.recordId,
          'asset-a-1',
        );
        await secondOwnerPolicies.removePolicy(
          roleId: memberARole.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
        );
        expect(
          await memberA.records.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'asset-a-1',
            scope: _scope,
          ),
          isNull,
          reason:
              'An already-open member store observes policy revocation from the other store.',
        );
        await secondOwnerPolicies.setPolicy(
          roleId: memberARole.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
          effect: 'ALLOW',
          predicate: _rowPredicate('member-a'),
        );
        expect(
          (await memberA.records.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'asset-a-1',
            scope: _scope,
          ))?.recordId,
          'asset-a-1',
          reason:
              'An already-open member store observes a subsequent grant from the other store.',
        );
      } finally {
        secondOwnerIdentity.signOutLocalOwner();
        await secondTransactions.close();
      }
    },
  );

  test(
    'S042-POLICY01 owner-only mutation, malformed policy denial and bounded AST validation',
    () async {
      await allowOperation(memberARole, 'read');
      await setPolicy(memberARole, 'read', 'ALLOW', _rowPredicate('member-a'));

      await expectLater(
        memberA.rowPermissions!.setPolicy(
          roleId: memberARole.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
          effect: 'ALLOW',
          predicate: _truePredicate(),
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      Map<String, dynamic> validDepth = {'op': 'true'};
      for (
        var i = 0;
        i < LocalRecordPermissionsRepository.maxBooleanDepth;
        i++
      ) {
        validDepth = {
          'op': 'and',
          'children': [validDepth],
        };
      }
      await setPolicy(memberARole, 'read', 'ALLOW', validDepth);
      final excessiveDepth = Map<String, dynamic>.from(validDepth);
      excessiveDepth
        ..clear()
        ..addAll({
          'op': 'and',
          'children': [validDepth],
        });
      await expectLater(
        setPolicy(memberARole, 'read', 'ALLOW', excessiveDepth),
        throwsA(isA<ExtensionStoreException>()),
      );

      final maximumNodes = {
        'op': 'or',
        'children': List.generate(
          LocalRecordPermissionsRepository.maxAstNodes - 1,
          (_) => {'op': 'true'},
        ),
      };
      await setPolicy(memberARole, 'read', 'ALLOW', maximumNodes);
      final excessiveNodes = {
        'op': 'or',
        'children': List.generate(
          LocalRecordPermissionsRepository.maxAstNodes,
          (_) => {'op': 'true'},
        ),
      };
      await expectLater(
        setPolicy(memberARole, 'read', 'ALLOW', excessiveNodes),
        throwsA(isA<ExtensionStoreException>()),
      );

      final maxLiteral = List<String>.filled(
        LocalRecordPermissionsRepository.maxStringLiteralUtf8Bytes,
        'x',
      ).join();
      await setPolicy(
        memberARole,
        'read',
        'ALLOW',
        _rowPredicate(maxLiteral, field: 'policyPayload'),
      );
      await expectLater(
        setPolicy(
          memberARole,
          'read',
          'ALLOW',
          _rowPredicate('${maxLiteral}x', field: 'policyPayload'),
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        setPolicy(
          memberARole,
          'read',
          'ALLOW',
          _rowPredicateThatUsesUnknownField(),
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      final maxIn = {
        'op': 'in',
        'field': 'ownerKey',
        'value': List.generate(
          LocalRecordPermissionsRepository.maxInValues,
          (i) => 'v$i',
        ),
      };
      await setPolicy(memberARole, 'read', 'ALLOW', maxIn);
      final excessiveIn = {
        'op': 'in',
        'field': 'ownerKey',
        'value': List.generate(
          LocalRecordPermissionsRepository.maxInValues + 1,
          (i) => 'v$i',
        ),
      };
      await expectLater(
        setPolicy(memberARole, 'read', 'ALLOW', excessiveIn),
        throwsA(isA<ExtensionStoreException>()),
      );

      await setPolicy(memberARole, 'read', 'ALLOW', {
        'op': 'ne',
        'field': 'ownerKey',
        'value': 'member-b',
      });
      expect(
        (await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ))?.recordId,
        'asset-a-1',
      );
      await setPolicy(memberARole, 'read', 'ALLOW', {
        'op': 'isNull',
        'field': 'parentAsset',
      });
      expect(
        (await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ))?.recordId,
        'asset-a-1',
      );
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-2',
          scope: _scope,
        ),
        isNull,
      );
      await setPolicy(memberARole, 'read', 'ALLOW', {
        'op': 'notNull',
        'field': 'parentAsset',
      });
      expect(
        (await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-2',
          scope: _scope,
        ))?.recordId,
        'asset-a-2',
      );

      final serializedBoundary = _predicateAtSerializedLimit(
        LocalRecordPermissionsRepository.maxSerializedPolicyBytes,
      );
      await setPolicy(memberARole, 'read', 'ALLOW', serializedBoundary);
      await expectLater(
        setPolicy(
          memberARole,
          'read',
          'ALLOW',
          _predicateAtSerializedLimit(
            LocalRecordPermissionsRepository.maxSerializedPolicyBytes + 1,
          ),
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      final bundleStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        clock: clock,
      );
      try {
        await bundleStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        final bundle = jsonEncode(
          (await bundleStore.exportBundle(_moduleId)).toJson(),
        );
        final package = jsonEncode(
          await bundleStore.exportLocalPackage(_moduleId),
        );
        expect(bundle, isNot(contains('local_record_policies')));
        expect(package, isNot(contains('local_record_policies')));
        expect(bundle, isNot(contains(memberARole.roleId)));
        expect(package, isNot(contains(memberARole.roleId)));
      } finally {
        await bundleStore.close();
      }

      await database.update(
        'local_record_policies',
        {
          'policy_json':
              '{"version":99,"effect":"ALLOW","predicate":{"op":"true"}}',
        },
        where:
            'role_id = ? AND module_id = ? AND doctype_name = ? AND operation = ?',
        whereArgs: [memberARole.roleId, _moduleId, 'Asset', 'read'],
      );
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ),
        isNull,
        reason:
            'Unknown stored policy versions must have the same unavailable result as a hidden or absent row.',
      );
      await database.update(
        'local_record_policies',
        {'policy_json': '{malformed'},
        where:
            'role_id = ? AND module_id = ? AND doctype_name = ? AND operation = ?',
        whereArgs: [memberARole.roleId, _moduleId, 'Asset', 'read'],
      );
      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ),
        isNull,
        reason:
            'Malformed stored JSON must not distinguish an existing hidden row.',
      );
    },
  );

  test(
    'S042-HOST01 denied row writes leave Host-pending state and markers untouched',
    () async {
      await allowOperation(memberARole, 'update');
      await setPolicy(
        memberARole,
        'update',
        'ALLOW',
        _rowPredicate('member-a'),
      );
      await database.update(
        'local_extension_records',
        {
          'authority_state': 'PENDING',
          'pending_command_id': 'synthetic-host-command',
        },
        where: 'record_id = ?',
        whereArgs: ['asset-a-1'],
      );
      final before = await row('asset-a-1');

      await expectLater(
        memberA.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Host marker must survive',
            'ownerKey': 'member-a',
            'amount': 10,
            'parentAsset': null,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final after = await row('asset-a-1');
      expect(after.single['authority_state'], before.single['authority_state']);
      expect(
        after.single['pending_command_id'],
        before.single['pending_command_id'],
      );
      expect(after.single['data_json'], before.single['data_json']);

      final ownerAccess = _MemberAccess(transactions, ownerIdentity, clock);
      await expectLater(
        ownerAccess.records.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
          expectedRevision: 1,
          values: {
            'name': 'Owner cannot bypass Host-pending state',
            'ownerKey': 'member-a',
            'amount': 10,
            'parentAsset': null,
          },
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final afterOwnerAttempt = await row('asset-a-1');
      expect(
        afterOwnerAttempt.single['authority_state'],
        before.single['authority_state'],
      );
      expect(
        afterOwnerAttempt.single['pending_command_id'],
        before.single['pending_command_id'],
      );
      expect(afterOwnerAttempt.single['data_json'], before.single['data_json']);
      expect(await rawRecordCount(), 7);
    },
  );

  test(
    'S042-MIG01 v28 reopen creates policy storage without changing user_version and keeps default deny',
    () async {
      await allowOperation(memberARole, 'read');
      expect(
        (await database.rawQuery('PRAGMA user_version')).single.values.single,
        28,
      );
      await database.execute('DROP TABLE local_record_policies');
      ownerIdentity.signOutLocalOwner();
      memberAIdentity.signOutLocalOwner();
      memberBIdentity.signOutLocalOwner();
      await transactions.close();

      final reopenedStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        clock: clock,
      );
      try {
        final inspection = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          expect(
            (await inspection.rawQuery(
              'PRAGMA user_version',
            )).single.values.single,
            28,
          );
          expect(
            await inspection.rawQuery(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_record_policies'",
            ),
            hasLength(1),
          );
        } finally {
          await inspection.close();
        }
      } finally {
        await reopenedStore.close();
      }

      final reopenedAgain = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        clock: clock,
      );
      await reopenedAgain.close();
      final secondInspection = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        expect(
          (await secondInspection.rawQuery(
            'PRAGMA user_version',
          )).single.values.single,
          28,
        );
        expect(
          await secondInspection.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_record_policies'",
          ),
          hasLength(1),
        );
      } finally {
        await secondInspection.close();
      }

      database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      transactions = LocalStoreTransactionCoordinator(database, databasePath);
      addTearDown(transactions.close);
      ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: clock,
      );
      addTearDown(ownerIdentity.signOutLocalOwner);
      memberAIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: clock,
      );
      addTearDown(memberAIdentity.signOutLocalOwner);
      memberBIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: clock,
      );
      addTearDown(memberBIdentity.signOutLocalOwner);
      await ownerIdentity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await memberAIdentity.authenticateLocalUser(
        username: 's042-member-a',
        password: _memberAPassword,
      );
      await memberBIdentity.authenticateLocalUser(
        username: 's042-member-b',
        password: _memberBPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      ownerPolicies = LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      memberA = _MemberAccess(transactions, memberAIdentity, clock);
      memberB = _MemberAccess(transactions, memberBIdentity, clock);

      expect(
        await memberA.records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a-1',
          scope: _scope,
        ),
        isNull,
        reason:
            'A v28 workspace with no saved S042 policy must default deny members.',
      );
    },
  );
}

Map<String, dynamic> _rowPredicateThatUsesUnknownField() => {
  'op': 'eq',
  'field': 'notAField',
  'value': 'member-a',
};

Map<String, dynamic> _predicateAtSerializedLimit(int bytes) {
  const valueCount = 8;
  final values = List<String>.filled(
    valueCount - 1,
    List<String>.filled(
      LocalRecordPermissionsRepository.maxStringLiteralUtf8Bytes,
      'x',
    ).join(),
  );
  final predicate = <String, dynamic>{
    'op': 'in',
    'field': 'policyPayload',
    'value': [...values, ''],
  };
  final document = <String, dynamic>{
    'version': 1,
    'effect': 'ALLOW',
    'predicate': predicate,
  };
  final baseline = utf8.encode(canonicalJson(document)).length;
  final tailLength = bytes - baseline;
  if (tailLength < 0 ||
      tailLength > LocalRecordPermissionsRepository.maxStringLiteralUtf8Bytes) {
    throw StateError('The fixture cannot represent the requested policy size.');
  }
  predicate['value'] = [...values, List<String>.filled(tailLength, 'x').join()];
  return predicate;
}

final class _MemberAccess {
  _MemberAccess(
    LocalStoreTransactionCoordinator transactions,
    LocalIdentityRepository identity,
    DateTime Function() clock, {
    bool enforceLocalIdentity = true,
    bool includeRowPolicy = true,
  }) {
    final schema = LocalSchemaRepository(
      transactions: transactions,
      identity: identity,
    );
    final permissions = includeRowPolicy
        ? LocalRecordPermissionsRepository(
            transactions: transactions,
            identity: identity,
            schema: schema,
          )
        : null;
    final fieldPermissions = enforceLocalIdentity
        ? LocalRecordFieldPermissionsRepository(
            transactions: transactions,
            identity: identity,
            schema: schema,
          )
        : null;
    rowPermissions = permissions;
    final numbering = LocalNumberingRepository(
      transactions: transactions,
      identity: identity,
      schema: schema,
      clock: clock,
    );
    final auditEvents = LocalAuditEventRepository(
      transactions: transactions,
      identity: identity,
      clock: clock,
      newId: identity.newLocalIdentityId,
    );
    records = LocalRecordRepository(
      transactions: transactions,
      identity: identity,
      identityIds: identity,
      schema: schema,
      permissions: permissions,
      fieldPermissions: fieldPermissions,
      enforceLocalIdentity: enforceLocalIdentity,
      numbering: numbering,
      clock: clock,
      auditEvents: auditEvents,
    );
    relationships = LocalRelationshipRepository(
      transactions: transactions,
      identity: identity,
      schema: schema,
      records: records,
      permissions: permissions,
      clock: clock,
    );
    deletion = LocalRecordDeletionRepository(
      transactions: transactions,
      identity: identity,
      schema: schema,
      relationships: relationships,
      numbering: numbering,
      permissions: permissions,
      clock: clock,
    );
  }

  late final LocalRecordPermissionsRepository? rowPermissions;
  late final LocalRecordRepository records;
  late final LocalRelationshipRepository relationships;
  late final LocalRecordDeletionRepository deletion;
}
