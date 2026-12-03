import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _module = 'com.example.calculation';
const _scope = RecordScope(
  organizationId: 'calculation-org',
  companyId: 'calculation-company',
  branchId: 'calculation-branch',
);
const _password = 'Calculations-owner-password-2026!';

Map<String, dynamic> _calculatedDocType() => {
  'name': 'Order',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_calculation.order.title',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': true,
      'label': 'Lines',
      'labelKey': 'extension.com_example_calculation.order.lines',
      'childDocType': {
        'name': 'OrderLine',
        'label': 'Order line',
        'labelKey': 'extension.com_example_calculation.order.line',
        'fields': [
          {
            'name': 'quantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Quantity',
            'labelKey': 'extension.com_example_calculation.order.quantity',
          },
          {
            'name': 'unitPrice',
            'type': 'decimal',
            'required': true,
            'precision': 2,
            'label': 'Unit price',
            'labelKey': 'extension.com_example_calculation.order.unit_price',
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
            'labelKey': 'extension.com_example_calculation.order.line_total',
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
      'labelKey': 'extension.com_example_calculation.order.total',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_calculation.order.read',
    'create': 'extension.com_example_calculation.order.create',
    'update': 'extension.com_example_calculation.order.update',
    'delete': 'extension.com_example_calculation.order.delete',
  },
  'ui': {
    'listColumns': ['title', 'total'],
    'formFields': ['title', 'lines', 'total'],
    'detailFields': ['title', 'lines', 'total'],
  },
  'label': 'Order',
  'labelKey': 'extension.com_example_calculation.order.label',
};

Map<String, dynamic> _expressionDocType({
  required int schemaVersion,
  required Map<String, dynamic> expression,
  required List<Map<String, dynamic>> migrations,
}) {
  final definition = _calculatedDocType()..['schemaVersion'] = schemaVersion;
  final fields = (definition['fields'] as List).cast<Map<String, dynamic>>();
  fields.singleWhere((field) => field['name'] == 'total')['calculation'] = {
    'type': 'expression',
    'version': 1,
    'expression': expression,
    'rounding': 'reject',
  };
  definition['migrations'] = migrations;
  return definition;
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String databasePath;
  late LocalExtensionStore store;

  Future<LocalExtensionStore> openStore() => LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: databasePath,
    singleInstance: false,
    enforceLocalIdentity: true,
  );

  Future<Map<String, dynamic>> storedValues(String recordId) async {
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final row = (await database.query(
        'local_extension_records',
        columns: const ['data_json'],
        where: 'record_id = ?',
        whereArgs: [recordId],
      )).single;
      return Map<String, dynamic>.from(
        jsonDecode(row['data_json']! as String) as Map,
      );
    } finally {
      await database.close();
    }
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s013-calculation-');
    databasePath = '${temp.path}/workspace.sqlite3';
    store = await openStore();
    await store.createLocalWorkspace(
      workspaceName: 'Calculation workspace',
      ownerDisplayName: 'Test owner',
      username: 'calculation-owner',
      password: _password,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Calculation fixture',
      description: '',
    );
    await store.saveDocType(_calculatedDocType());
    await store.activate(_module);
  });

  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test(
    'exact calculations recompute with inputs and preserve row identity',
    () async {
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-1',
        values: {
          'title': 'Fractional order',
          'lines': [
            {'quantity': 1, 'unitPrice': 0.2},
            {'quantity': 2, 'unitPrice': 0.15},
          ],
        },
      );
      expect(created.values['total'], 0.5);
      final createdLines = (created.values['lines'] as List).cast<Map>();
      expect(
        createdLines.every((row) => !row.containsKey(childRowIdentityKey)),
        isTrue,
      );
      final persistedCreatedLines =
          (((await storedValues(created.recordId))['lines'] as List)
                  .cast<Map>());
      final rowIds = persistedCreatedLines
          .map((row) => row[childRowIdentityKey] as String)
          .toList(growable: false);
      expect(rowIds.every((id) => id is String && id.isNotEmpty), isTrue);

      final updated = await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'lines': [
            {'quantity': 3, 'unitPrice': 0.2},
            {'quantity': 2, 'unitPrice': 0.15},
          ],
        },
      );
      expect(updated.values['total'], 0.9);
      final updatedLines = (updated.values['lines'] as List).cast<Map>();
      expect(updatedLines.map((row) => row['lineTotal']), [0.6, 0.3]);
      expect(
        updatedLines.every((row) => !row.containsKey(childRowIdentityKey)),
        isTrue,
      );
      final persistedUpdatedLines =
          (((await storedValues(updated.recordId))['lines'] as List)
                  .cast<Map>());
      expect(
        persistedUpdatedLines.map((row) => row[childRowIdentityKey]),
        rowIds,
        reason: 'Recalculation must preserve S011 child row identity.',
      );

      await store.close();
      store = await openStore();
      await store.authenticateLocalOwner(
        username: 'calculation-owner',
        password: _password,
      );
      final reopened = await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: updated.recordId,
        scope: _scope,
      );
      expect(reopened!.values, updated.values);
      final persistedReopenedLines =
          (((await storedValues(reopened.recordId))['lines'] as List)
                  .cast<Map>());
      expect(
        persistedReopenedLines.map((row) => row[childRowIdentityKey]),
        rowIds,
      );
    },
  );

  test(
    'calculated child and parent values require every transitive read input',
    () async {
      const memberPassword = 'S013-Calculation-Member-Password-2026!';
      final member = await store.createLocalUser(
        username: 's013-calculation-member',
        displayName: 'Calculation member',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'S013 Calculation Reader');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-field-calculation',
        values: {
          'title': 'Private calculation',
          'lines': [
            {'quantity': 2, 'unitPrice': 3.5},
          ],
        },
      );

      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(
        database,
        databasePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      final memberIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 'calculation-owner',
        password: _password,
      );
      await memberIdentity.authenticateLocalUser(
        username: 's013-calculation-member',
        password: memberPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      final memberSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: memberIdentity,
      );
      final rowPolicies = LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      await rowPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Order',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {'op': 'true'},
      );
      final fieldPolicies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final fieldPath in [
        'title',
        'lines',
        'lines.quantity',
        'lines.unitPrice',
        'lines.lineTotal',
        'total',
      ]) {
        await fieldPolicies.setPolicy(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          fieldPath: fieldPath,
          operation: 'read',
          effect: 'ALLOW',
        );
      }
      final memberRecords = LocalRecordRepository(
        transactions: transactions,
        identity: memberIdentity,
        identityIds: memberIdentity,
        schema: memberSchema,
        permissions: LocalRecordPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        fieldPermissions: LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        enforceLocalIdentity: true,
        numbering: LocalNumberingRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
          clock: DateTime.now,
        ),
        clock: DateTime.now,
      );

      final fullyReadable = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(fullyReadable.values['total'], 7);
      expect((fullyReadable.values['lines'] as List).single['lineTotal'], 7);

      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Order',
        fieldPath: 'lines.unitPrice',
        operation: 'read',
        effect: 'DENY',
      );
      final inputDenied = (await memberRecords.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(inputDenied.values['title'], 'Private calculation');
      expect(inputDenied.values, isNot(contains('total')));
      final projectedLine = (inputDenied.values['lines'] as List).single as Map;
      expect(projectedLine['quantity'], 2);
      expect(projectedLine, isNot(contains('unitPrice')));
      expect(projectedLine, isNot(contains('lineTotal')));
      expect(
        (await store.getRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: created.recordId,
          scope: _scope,
        ))!.values['total'],
        7,
        reason:
            'Local projection must not mutate the owner-visible persisted calculation.',
      );

      ownerIdentity.signOutLocalOwner();
      memberIdentity.signOutLocalOwner();
      await transactions.close();
    },
  );

  test(
    'S043-CALC01 rejects caller supplied calculations atomically on create and update',
    () async {
      const memberPassword = 'S013-Calculated-Write-Member-Password-2026!';
      final member = await store.createLocalUser(
        username: 's013-calculated-write-member',
        displayName: 'Calculated write member',
        password: memberPassword,
      );
      final role = await store.createLocalRole(
        name: 'S013 Calculated Write Role',
      );
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final operation in ['read', 'create', 'update']) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.$operation',
          effect: LocalPermissionEffect.allow,
        );
      }

      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(
        database,
        databasePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      final memberIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 'calculation-owner',
        password: _password,
      );
      await memberIdentity.authenticateLocalUser(
        username: 's013-calculated-write-member',
        password: memberPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      final memberSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: memberIdentity,
      );
      final ownerRows = LocalRecordPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final operation in ['read', 'create', 'update']) {
        await ownerRows.setPolicy(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          operation: operation,
          effect: 'ALLOW',
          predicate: {'op': 'true'},
        );
      }
      final ownerFields = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final fieldPath in [
        'title',
        'lines',
        'lines.quantity',
        'lines.unitPrice',
        'lines.lineTotal',
        'total',
      ]) {
        for (final operation in ['read', 'create', 'update']) {
          await ownerFields.setPolicy(
            roleId: role.roleId,
            moduleId: _module,
            docTypeName: 'Order',
            fieldPath: fieldPath,
            operation: operation,
            effect: 'ALLOW',
          );
        }
      }
      final memberRecords = LocalRecordRepository(
        transactions: transactions,
        identity: memberIdentity,
        identityIds: memberIdentity,
        schema: memberSchema,
        permissions: LocalRecordPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        fieldPermissions: LocalRecordFieldPermissionsRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
        ),
        enforceLocalIdentity: true,
        numbering: LocalNumberingRepository(
          transactions: transactions,
          identity: memberIdentity,
          schema: memberSchema,
          clock: DateTime.now,
        ),
        clock: DateTime.now,
      );

      await expectLater(
        memberRecords.createRecord(
          moduleId: _module,
          docTypeName: 'Order',
          scope: _scope,
          recordId: 'order-forged-calculation-create',
          values: {
            'title': 'Forged calculation create',
            'lines': [
              {'quantity': 2, 'unitPrice': 3.5, 'lineTotal': 700},
            ],
            'total': 700,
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
          whereArgs: ['order-forged-calculation-create'],
        ),
        isEmpty,
      );

      final created = await memberRecords.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-forged-calculation-update',
        values: {
          'title': 'Original calculated order',
          'lines': [
            {'quantity': 2, 'unitPrice': 3.5},
          ],
        },
      );
      expect(created.values['total'], 7);
      final beforeRejectedPatch = (await database.query(
        'local_extension_records',
        where: 'record_id = ?',
        whereArgs: [created.recordId],
        limit: 1,
      )).single;
      await expectLater(
        memberRecords.updateRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: {
            'title': 'Changed with forged calculation',
            'lines': [
              {'quantity': 3, 'unitPrice': 3.5, 'lineTotal': 999},
            ],
            'total': 999,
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
        (await database.query(
          'local_extension_records',
          where: 'record_id = ?',
          whereArgs: [created.recordId],
          limit: 1,
        )).single,
        beforeRejectedPatch,
        reason:
            'Rejecting calculated child/parent values must preserve the whole raw record and revision.',
      );

      ownerIdentity.signOutLocalOwner();
      memberIdentity.signOutLocalOwner();
      await transactions.close();
    },
  );

  test(
    'schema migration persists recalculated values and child identities',
    () async {
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-migrated',
        values: {
          'title': 'Migrated order',
          'lines': [
            {'quantity': 1, 'unitPrice': 0.2},
            {'quantity': 2, 'unitPrice': 0.15},
          ],
        },
      );
      final originalLines = (created.values['lines'] as List).cast<Map>();
      final originalLineIds = originalLines
          .map((line) => line[childRowIdentityKey])
          .toList(growable: false);

      final next = _calculatedDocType();
      next['schemaVersion'] = 2;
      final fields = (next['fields'] as List).cast<Map<String, dynamic>>();
      final lines = fields.singleWhere((field) => field['name'] == 'lines');
      lines['name'] = 'items';
      fields.singleWhere((field) => field['name'] == 'total')['calculation'] = {
        'type': 'sum',
        'rowsField': 'items',
        'valueField': 'unitPrice',
      };
      final ui = next['ui'] as Map<String, dynamic>;
      for (final key in ['listColumns', 'formFields', 'detailFields']) {
        ui[key] = List<String>.from(
          (ui[key] as List).map((field) => field == 'lines' ? 'items' : field),
        );
      }
      next['migrations'] = [
        {
          'fromVersion': 1,
          'toVersion': 2,
          'steps': [
            {'op': 'renameField', 'from': 'lines', 'to': 'items'},
          ],
        },
      ];

      await store.saveDocType(next);
      await store.close();
      store = await openStore();
      await store.authenticateLocalOwner(
        username: 'calculation-owner',
        password: _password,
      );

      final reopened = (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(reopened.schemaVersion, 2);
      expect(reopened.values['total'], 0.35);
      final migratedLines = (reopened.values['items'] as List).cast<Map>();
      expect(migratedLines.map((line) => line['lineTotal']), [0.2, 0.3]);
      expect(
        migratedLines.map((line) => line[childRowIdentityKey]),
        originalLineIds,
      );
    },
  );

  test(
    'same-type expression edits require a schema version and preview recomputation',
    () async {
      final productExpression = {
        'op': 'sum',
        'rowsField': 'lines',
        'value': {
          'op': 'multiply',
          'left': {'op': 'field', 'name': 'quantity'},
          'right': {'op': 'field', 'name': 'unitPrice'},
        },
      };
      final quantityExpression = {
        'op': 'sum',
        'rowsField': 'lines',
        'value': {'op': 'field', 'name': 'quantity'},
      };
      final versionTwoMigrations = [
        {'fromVersion': 1, 'toVersion': 2, 'steps': <Object>[]},
      ];
      await store.saveDocType(
        _expressionDocType(
          schemaVersion: 2,
          expression: productExpression,
          migrations: versionTwoMigrations,
        ),
      );
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-expression-edit',
        values: {
          'title': 'Expression order',
          'lines': [
            {'quantity': 1, 'unitPrice': 0.2},
            {'quantity': 2, 'unitPrice': 0.15},
          ],
        },
      );
      expect(created.values['total'], 0.5);

      final sameVersionEdit = _expressionDocType(
        schemaVersion: 2,
        expression: quantityExpression,
        migrations: versionTwoMigrations,
      );
      final blockedPreview = await store.previewDocTypeUpgrade(sameVersionEdit);
      expect(
        blockedPreview.blockingReasons,
        contains(startsWith('SCHEMA_VERSION_REQUIRED')),
      );
      expect(blockedPreview.constraintChanges, isNotEmpty);
      await expectLater(
        store.saveDocType(sameVersionEdit),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'SCHEMA_VERSION_REQUIRED',
          ),
        ),
      );

      final versionThreeMigrations = [
        ...versionTwoMigrations,
        {'fromVersion': 2, 'toVersion': 3, 'steps': <Object>[]},
      ];
      final versionThree = _expressionDocType(
        schemaVersion: 3,
        expression: quantityExpression,
        migrations: versionThreeMigrations,
      );
      final applicablePreview = await store.previewDocTypeUpgrade(versionThree);
      expect(applicablePreview.canApply, isTrue);
      expect(applicablePreview.changedRecordCount, 1);

      await store.saveDocType(versionThree);
      await store.close();
      store = await openStore();
      await store.authenticateLocalOwner(
        username: 'calculation-owner',
        password: _password,
      );
      final reopened = (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      ))!;
      expect(reopened.values['total'], 3);
    },
  );

  test(
    'inexact precision and unsupported formula are rejected atomically',
    () async {
      final definition = DocTypeDefinition.fromJson(_calculatedDocType());
      expect(
        () => definition.calculateValues({
          'title': 'Needs rounding',
          'lines': [
            {'quantity': 1, 'unitPrice': 0.155},
          ],
        }),
        throwsA(isA<ContractError>()),
      );

      final invalid = _calculatedDocType();
      final lineField = (invalid['fields'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((field) => field['name'] == 'lines');
      final child = lineField['childDocType'] as Map<String, dynamic>;
      final lineTotal = (child['fields'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((field) => field['name'] == 'lineTotal');
      lineTotal['calculation'] = {
        'type': 'multiply',
        'leftField': 'lineTotal',
        'rightField': 'unitPrice',
      };
      await expectLater(
        store.saveDocType(invalid),
        throwsA(isA<ContractError>()),
      );
      expect((await store.getExtension(_module))!.state, ExtensionState.active);
      expect(await store.getDocType(_module, 'Order'), _calculatedDocType());
    },
  );

  test(
    'reordered child rows without identities retain identity by row content',
    () async {
      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        scope: _scope,
        recordId: 'order-reordered',
        values: {
          'title': 'Reordered order',
          'lines': [
            {'quantity': 1, 'unitPrice': 0.2},
            {'quantity': 2, 'unitPrice': 0.15},
          ],
        },
      );
      final rows = (created.values['lines'] as List).cast<Map>();
      final originalIds = rows
          .map((row) => row[childRowIdentityKey])
          .toList(growable: false);

      final updated = await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'lines': [
            {'quantity': 2, 'unitPrice': 0.15},
            {'quantity': 1, 'unitPrice': 0.2},
          ],
        },
      );
      final reordered = (updated.values['lines'] as List).cast<Map>();
      expect(
        reordered.map((row) => row[childRowIdentityKey]),
        originalIds.reversed,
      );
      expect(updated.values['total'], 0.5);
    },
  );

  test('ambiguous identity-free child update fails without mutation', () async {
    final created = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Order',
      scope: _scope,
      recordId: 'order-ambiguous',
      values: {
        'title': 'Ambiguous order',
        'lines': [
          {'quantity': 1, 'unitPrice': 0.2},
          {'quantity': 1, 'unitPrice': 0.2},
        ],
      },
    );
    final before = created.values;

    await expectLater(
      store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {
          'lines': [
            {'quantity': 1, 'unitPrice': 0.2},
            {'quantity': 1, 'unitPrice': 0.2},
          ],
        },
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'AMBIGUOUS_CHILD_ROW_IDENTITY',
        ),
      ),
    );
    expect(
      (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      ))!.values,
      before,
    );
  });
}
