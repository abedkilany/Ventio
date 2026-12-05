@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S043 local field-policy source assertions. These cases are intentionally
// NOT_RUN until the owner-authorized acceptance batch.
const _module = 'com.example.s043_field_permissions';
const _ownerPassword = 'S043-Local-Owner-Password-2026!';
const _memberPassword = 'S043-Local-Member-Password-2026!';
const _secondMemberPassword = 'S043-Local-Member-B-Password-2026!';
const _scope = RecordScope(
  organizationId: 's043-org',
  companyId: 's043-company',
  branchId: 's043-branch',
);

Map<String, dynamic> _orderDocType() => {
  'name': 'Order',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': 'extension.com_example_s043_field_permissions.order.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s043_field_permissions.order.read',
    'create': 'extension.com_example_s043_field_permissions.order.create',
    'update': 'extension.com_example_s043_field_permissions.order.update',
    'delete': 'extension.com_example_s043_field_permissions.order.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s043_field_permissions.order.title',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s043_field_permissions.order.secret',
    },
    {
      'name': 'status',
      'type': 'text',
      'required': false,
      'default': 'draft',
      'maxLength': 40,
      'label': 'Status',
      'labelKey': 'extension.com_example_s043_field_permissions.order.status',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': true,
      'label': 'Lines',
      'labelKey': 'extension.com_example_s043_field_permissions.order.lines',
      'childDocType': {
        'name': 'OrderLine',
        'label': 'Order line',
        'labelKey': 'extension.com_example_s043_field_permissions.order.line',
        'fields': [
          {
            'name': 'quantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Quantity',
            'labelKey':
                'extension.com_example_s043_field_permissions.order.quantity',
          },
          {
            'name': 'unitPrice',
            'type': 'decimal',
            'required': true,
            'precision': 2,
            'label': 'Unit price',
            'labelKey':
                'extension.com_example_s043_field_permissions.order.unit_price',
          },
          {
            'name': 'lineTotal',
            'type': 'decimal',
            'required': true,
            'precision': 2,
            'calculation': {
              'type': 'multiply',
              'leftField': 'quantity',
              'rightField': 'unitPrice',
            },
            'label': 'Line total',
            'labelKey':
                'extension.com_example_s043_field_permissions.order.line_total',
          },
        ],
      },
    },
    {
      'name': 'total',
      'type': 'decimal',
      'required': true,
      'precision': 2,
      'readOnly': true,
      'calculation': {
        'type': 'sum',
        'rowsField': 'lines',
        'valueField': 'lineTotal',
      },
      'label': 'Total',
      'labelKey': 'extension.com_example_s043_field_permissions.order.total',
    },
  ],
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
  late LocalIdentityRepository memberIdentity;
  late LocalIdentityRepository secondMemberIdentity;
  late LocalSchemaRepository ownerSchema;
  late LocalRecordFieldPermissionsRepository ownerFieldPolicies;
  late LocalRecordPermissionsRepository ownerRowPolicies;
  late LocalRecordFieldPermissionsRepository memberFieldPolicies;
  late LocalRecordRepository memberRecords;
  late String memberUserId;
  late LocalRoleSummary memberRole;
  late LocalRoleSummary secondMemberRole;
  late LocalRoleSummary memberDenyRole;
  late LocalRecordRepository secondMemberRecords;

  DateTime clock() => DateTime.utc(2026, 12, 2, 4);

  Future<void> setRoleFieldPolicy(
    LocalRoleSummary role,
    String fieldPath,
    String operation,
    String effect,
  ) => ownerFieldPolicies.setPolicy(
    roleId: role.roleId,
    moduleId: _module,
    docTypeName: 'Order',
    fieldPath: fieldPath,
    operation: operation,
    effect: effect,
  );

  Future<void> setFieldPolicy(
    String fieldPath,
    String operation,
    String effect,
  ) => setRoleFieldPolicy(memberRole, fieldPath, operation, effect);

  Future<Map<String, Object?>> rawRecord(String recordId) async =>
      (await database.query(
        'local_extension_records',
        where: 'record_id = ? AND module_id = ?',
        whereArgs: [recordId, _module],
        limit: 1,
      )).single;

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
        workspaceName: 'S043 Field Policy Workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await seed.createExtension(
        moduleId: _module,
        displayName: 'S043 Field Policy Fixture',
        description: 'Synthetic field projection and write fixture.',
      );
      await seed.saveDocType(_orderDocType());
      await seed.activate(_module);
      final user = await seed.createLocalUser(
        username: 's043-member',
        displayName: 'S043 Member',
        password: _memberPassword,
      );
      memberUserId = user.userId;
      memberRole = await seed.createLocalRole(name: 'S043 Member Role');
      await seed.assignLocalRole(
        userId: user.userId,
        roleId: memberRole.roleId,
      );
      final secondUser = await seed.createLocalUser(
        username: 's043-member-b',
        displayName: 'S043 Member B',
        password: _secondMemberPassword,
      );
      secondMemberRole = await seed.createLocalRole(name: 'S043 Member B Role');
      await seed.assignLocalRole(
        userId: secondUser.userId,
        roleId: secondMemberRole.roleId,
      );
      memberDenyRole = await seed.createLocalRole(
        name: 'S043 Member A Deny Role',
      );
      await seed.assignLocalRole(
        userId: user.userId,
        roleId: memberDenyRole.roleId,
      );
      await seed.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        values: {
          'title': 'Visible order',
          'secret': 'classified',
          'status': 'approved',
          'lines': [
            {'quantity': 2, 'unitPrice': 3.5},
          ],
        },
      );
      // Host compatibility masks are seeded independently. They cannot act as
      // local grants when the identity-enforced repository is opened below.
      await seed.applyHostFieldPermissions(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        readableFields: const ['title', 'secret', 'status', 'lines', 'total'],
        writableFields: const ['title', 'secret', 'status', 'lines'],
        creatableFields: const ['title', 'secret', 'status', 'lines'],
      );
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
    temporary = await Directory.systemTemp.createTemp('ventio_s043_fields_');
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
    memberIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    addTearDown(memberIdentity.signOutLocalOwner);
    secondMemberIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: clock,
    );
    addTearDown(secondMemberIdentity.signOutLocalOwner);
    await ownerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await memberIdentity.authenticateLocalUser(
      username: 's043-member',
      password: _memberPassword,
    );
    await secondMemberIdentity.authenticateLocalUser(
      username: 's043-member-b',
      password: _secondMemberPassword,
    );
    ownerSchema = LocalSchemaRepository(
      transactions: transactions,
      identity: ownerIdentity,
    );
    ownerFieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: ownerSchema,
    );
    ownerRowPolicies = LocalRecordPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: ownerSchema,
    );
    for (final role in [memberRole, secondMemberRole]) {
      for (final operation in ['read', 'create', 'update']) {
        await ownerRowPolicies.setPolicy(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          operation: operation,
          effect: 'ALLOW',
          predicate: {'op': 'true'},
        );
        await ownerIdentity.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.$operation',
          effect: LocalPermissionEffect.allow,
        );
      }
    }
    final memberSchema = LocalSchemaRepository(
      transactions: transactions,
      identity: memberIdentity,
    );
    memberFieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: memberIdentity,
      schema: memberSchema,
    );
    memberRecords = LocalRecordRepository(
      transactions: transactions,
      identity: memberIdentity,
      identityIds: memberIdentity,
      schema: memberSchema,
      permissions: LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: memberIdentity,
        schema: memberSchema,
      ),
      fieldPermissions: memberFieldPolicies,
      enforceLocalIdentity: true,
      numbering: LocalNumberingRepository(
        transactions: transactions,
        identity: memberIdentity,
        schema: memberSchema,
        clock: clock,
      ),
      clock: clock,
    );
    final secondMemberSchema = LocalSchemaRepository(
      transactions: transactions,
      identity: secondMemberIdentity,
    );
    secondMemberRecords = LocalRecordRepository(
      transactions: transactions,
      identity: secondMemberIdentity,
      identityIds: secondMemberIdentity,
      schema: secondMemberSchema,
      permissions: LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: secondMemberIdentity,
        schema: secondMemberSchema,
      ),
      fieldPermissions: LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: secondMemberIdentity,
        schema: secondMemberSchema,
      ),
      enforceLocalIdentity: true,
      numbering: LocalNumberingRepository(
        transactions: transactions,
        identity: secondMemberIdentity,
        schema: secondMemberSchema,
        clock: clock,
      ),
      clock: clock,
    );
  });

  test('S043-FIELD-READ01 projects only explicit grants recursively', () async {
    await setFieldPolicy('title', 'read', 'ALLOW');
    await setFieldPolicy('secret', 'read', 'ALLOW');
    await setFieldPolicy('secret', 'read', 'DENY');
    await setFieldPolicy('lines', 'read', 'ALLOW');
    await setFieldPolicy('lines.quantity', 'read', 'ALLOW');

    final record = await memberRecords.getRecord(
      moduleId: _module,
      docTypeName: 'Order',
      recordId: 'order-1',
      scope: _scope,
    );
    expect(record, isNotNull);
    expect(record!.values.keys, containsAll(['title', 'lines']));
    expect(record.values, isNot(contains('secret')));
    expect(record.values, isNot(contains('status')));
    expect(record.values, isNot(contains('total')));
    final line = (record.values['lines'] as List).single as Map;
    expect(line['quantity'], 2);
    expect(line, isNot(contains('unitPrice')));
    expect(line, isNot(contains('lineTotal')));
  });

  test(
    'S043-MAT01 active principals retain disjoint field grants and deny wins across roles',
    () async {
      for (final fieldPath in ['title', 'lines', 'lines.quantity']) {
        await setRoleFieldPolicy(memberRole, fieldPath, 'read', 'ALLOW');
      }
      for (final fieldPath in ['secret', 'lines', 'lines.unitPrice']) {
        await setRoleFieldPolicy(secondMemberRole, fieldPath, 'read', 'ALLOW');
      }
      await setRoleFieldPolicy(memberDenyRole, 'title', 'read', 'DENY');

      final memberA = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(memberA.values, {
        'lines': [
          {'quantity': 2},
        ],
      });
      final memberAList = await memberRecords.listRecords(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
      );
      expect(memberAList.single.values, memberA.values);

      final memberB = (await secondMemberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(memberB.values, {
        'secret': 'classified',
        'lines': [
          {'unitPrice': 3.5},
        ],
      });
      final memberBList = await secondMemberRecords.listRecords(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
      );
      expect(memberBList.single.values, memberB.values);

      final ownerRecords = LocalRecordRepository(
        transactions: transactions,
        identity: ownerIdentity,
        identityIds: ownerIdentity,
        schema: ownerSchema,
        permissions: ownerRowPolicies,
        fieldPermissions: LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
        ),
        enforceLocalIdentity: true,
        numbering: LocalNumberingRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
          clock: clock,
        ),
        clock: clock,
      );
      final ownerRecord = (await ownerRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(ownerRecord.values['title'], 'Visible order');
      expect(ownerRecord.values['secret'], 'classified');
      expect(ownerRecord.values['status'], 'approved');
      expect(ownerRecord.values['total'], 7);
      final ownerUpdate = await ownerRecords.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        expectedRevision: ownerRecord.revision,
        values: {'secret': 'owner field-policy bypass'},
      );
      expect(ownerUpdate.values['secret'], 'owner field-policy bypass');
    },
  );

  test(
    'S043-FIELD-CALC01 calculated output requires readable transitive inputs',
    () async {
      for (final field in [
        'title',
        'lines',
        'lines.quantity',
        'lines.unitPrice',
        'lines.lineTotal',
        'total',
      ]) {
        await setFieldPolicy(field, 'read', 'ALLOW');
      }
      final readable = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(readable.values['total'], 7);
      expect((readable.values['lines'] as List).single['lineTotal'], 7);

      await setFieldPolicy('lines.unitPrice', 'read', 'DENY');
      final inputDenied = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(inputDenied.values, isNot(contains('total')));
      expect(
        (inputDenied.values['lines'] as List).single,
        isNot(contains('lineTotal')),
      );
    },
  );

  test(
    'S043-FIELD-WRITE01 rejects denied supplied fields atomically and preserves omitted values',
    () async {
      await setFieldPolicy('title', 'read', 'ALLOW');
      await setFieldPolicy('title', 'create', 'ALLOW');
      await setFieldPolicy('title', 'update', 'ALLOW');
      await setFieldPolicy('lines', 'create', 'ALLOW');
      await setFieldPolicy('lines.quantity', 'create', 'ALLOW');
      await setFieldPolicy('lines.unitPrice', 'create', 'ALLOW');
      await setFieldPolicy('secret', 'create', 'DENY');
      await setFieldPolicy('lines', 'update', 'ALLOW');
      await setFieldPolicy('lines.quantity', 'update', 'ALLOW');
      await setFieldPolicy('secret', 'update', 'DENY');

      await expectLater(
        memberRecords.createRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 'order-denied-create',
          scope: _scope,
          values: {
            'title': 'Rejected',
            'secret': 'injected',
            'lines': [
              {'quantity': 1, 'unitPrice': 1},
            ],
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await database.query(
          'local_extension_records',
          where: 'record_id = ?',
          whereArgs: ['order-denied-create'],
        ),
        isEmpty,
      );

      final created = await memberRecords.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-defaulted',
        scope: _scope,
        values: {
          'title': 'Defaulted order',
          'lines': [
            {'quantity': 1, 'unitPrice': 2},
          ],
        },
      );
      expect(created.values, {'title': 'Defaulted order'});
      final createdRaw =
          jsonDecode(
                (await rawRecord('order-defaulted'))['data_json']! as String,
              )
              as Map;
      expect(createdRaw['status'], 'draft');
      expect(created.values, isNot(contains('status')));

      final original = await rawRecord('order-1');
      final originalData = jsonDecode(original['data_json']! as String);
      await expectLater(
        memberRecords.updateRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 'order-1',
          scope: _scope,
          expectedRevision: original['revision']! as int,
          values: {'title': 'Changed and rejected', 'secret': 'overwrite'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await rawRecord('order-1'), original);

      final updated = await memberRecords.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        expectedRevision: original['revision']! as int,
        values: {'title': 'Updated safely'},
      );
      expect(updated.values, {'title': 'Updated safely'});
      final persisted =
          jsonDecode((await rawRecord('order-1'))['data_json']! as String)
              as Map;
      expect(persisted['secret'], 'classified');
      expect(persisted['status'], 'approved');
      expect(persisted['lines'], originalData['lines']);
    },
  );

  test(
    'S043-FIELD-REQUIRED01 required caller values still need explicit field grants',
    () async {
      await setFieldPolicy('title', 'create', 'DENY');
      await setFieldPolicy('lines', 'create', 'ALLOW');
      await setFieldPolicy('lines.quantity', 'create', 'ALLOW');
      await setFieldPolicy('lines.unitPrice', 'create', 'ALLOW');
      await expectLater(
        memberRecords.createRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 'order-required-denied',
          scope: _scope,
          values: {
            'title': 'Required but not granted',
            'lines': [
              {'quantity': 1, 'unitPrice': 2},
            ],
          },
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await database.query(
          'local_extension_records',
          where: 'record_id = ?',
          whereArgs: ['order-required-denied'],
        ),
        isEmpty,
      );
    },
  );

  test(
    'S043-FIELD-QUERY01 search filter and sort reject unreadable-field inference',
    () async {
      await setFieldPolicy('title', 'read', 'ALLOW');
      await setFieldPolicy('title', 'create', 'ALLOW');
      await setFieldPolicy('title', 'update', 'ALLOW');
      // L-016: free-text search considers only readable fields.
      final hiddenMatches = await memberRecords.listRecords(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        search: 'classified',
      );
      expect(hiddenMatches, isEmpty);

      final visibleMatches = await memberRecords.listRecords(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        search: 'Visible order',
      );
      expect(visibleMatches, hasLength(1));
      expect(visibleMatches.single.values['title'], 'Visible order');
      expect(visibleMatches.single.values.containsKey('secret'), isFalse);
      expect(
        visibleMatches.single.values.toString(),
        isNot(contains('classified')),
      );
      await expectLater(
        memberRecords.listRecords(
          moduleId: _module,
          docTypeName: 'Order',
          scope: _scope,
          filterField: 'secret',
          filterContains: 'class',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        memberRecords.listRecords(
          moduleId: _module,
          docTypeName: 'Order',
          scope: _scope,
          sortField: 'secret',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_FIELD_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await memberRecords.countRecords(_module), 1);
    },
  );

  test('S043-FIELD-LIVE01 a second store revokes a live field grant', () async {
    await setFieldPolicy('title', 'read', 'ALLOW');
    await setFieldPolicy('title', 'update', 'ALLOW');
    expect(
      (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!.values['title'],
      'Visible order',
    );

    final secondDb = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final secondTransactions = LocalStoreTransactionCoordinator(
      secondDb,
      databasePath,
    );
    final secondOwner = LocalIdentityRepository(
      transactions: secondTransactions,
      enforceIdentity: true,
      clock: clock,
    );
    await secondOwner.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final secondSchema = LocalSchemaRepository(
      transactions: secondTransactions,
      identity: secondOwner,
    );
    final secondPolicies = LocalRecordFieldPermissionsRepository(
      transactions: secondTransactions,
      identity: secondOwner,
      schema: secondSchema,
    );
    for (final operation in ['read', 'update']) {
      await secondPolicies.removePolicy(
        roleId: memberRole.roleId,
        moduleId: _module,
        docTypeName: 'Order',
        fieldPath: 'title',
        operation: operation,
      );
    }
    secondOwner.signOutLocalOwner();
    await secondTransactions.close();

    // Keep using the original authenticated identity/repository: a second
    // store's policy change must affect direct reads, queries, and writes in
    // the already-open member session.
    expect(memberIdentity.authenticatedLocalSession?.userId, memberUserId);
    final afterRevoke = (await memberRecords.getRecord(
      moduleId: _module,
      docTypeName: 'Order',
      recordId: 'order-1',
      scope: _scope,
    ))!;
    expect(afterRevoke.values, isNot(contains('title')));

    final afterRevokeQuery = await memberRecords.listRecords(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
    );
    expect(afterRevokeQuery, hasLength(1));
    expect(afterRevokeQuery.single.values, isNot(contains('title')));

    final beforeDeniedUpdate = await rawRecord('order-1');
    await expectLater(
      memberRecords.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
        expectedRevision: beforeDeniedUpdate['revision']! as int,
        values: {'title': 'must remain protected'},
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_FIELD_PERMISSION_DENIED',
        ),
      ),
    );
    expect(await rawRecord('order-1'), beforeDeniedUpdate);
  });

  test(
    'S043-FIELD-HOST01 Host masks do not grant local reads and owner writes',
    () async {
      await setFieldPolicy('title', 'read', 'ALLOW');
      final projected = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      ))!;
      expect(projected.values, {'title': 'Visible order'});

      await expectLater(
        memberFieldPolicies.setPolicy(
          roleId: memberRole.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          fieldPath: 'secret',
          operation: 'read',
          effect: 'ALLOW',
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await setFieldPolicy('secret', 'read', 'ALLOW');
      await setFieldPolicy('secret', 'create', 'ALLOW');
      await setFieldPolicy('secret', 'update', 'ALLOW');
      final ownerAccess = LocalRecordRepository(
        transactions: transactions,
        identity: ownerIdentity,
        identityIds: ownerIdentity,
        schema: ownerSchema,
        permissions: ownerRowPolicies,
        fieldPermissions: LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
        ),
        enforceLocalIdentity: true,
        numbering: LocalNumberingRepository(
          transactions: transactions,
          identity: ownerIdentity,
          schema: ownerSchema,
          clock: clock,
        ),
        clock: clock,
      );
      final ownerRecord = await ownerAccess.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 'order-1',
        scope: _scope,
      );
      expect(ownerRecord!.values['secret'], 'classified');
    },
  );
}
