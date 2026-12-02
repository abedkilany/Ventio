// Source-only S034 local operation assertions. NOT_RUN under D-005.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _targetModule = 'com.example.s034_target';
const _sourceModule = 'com.example.s034_source';
const _scope = RecordScope(
  organizationId: 's034-org',
  companyId: 's034-company',
  branchId: 's034-branch',
);
const _ownerPassword = 'S034-Local-Owner-Password-2026!';
const _memberPassword = 'S034-Local-Member-Password-2026!';

Map<String, dynamic> _targetDocType() => {
  'name': 'Asset',
  'moduleId': _targetModule,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s034_target.asset.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s034_target.asset.read',
    'create': 'extension.com_example_s034_target.asset.create',
    'update': 'extension.com_example_s034_target.asset.update',
    'delete': 'extension.com_example_s034_target.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Name',
      'labelKey': 'extension.com_example_s034_target.asset.name',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 100,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s034_target.asset.secret',
    },
  ],
  'sharedOperations': [
    {'id': 'asset.lookup', 'version': 1, 'kind': 'record.lookup'},
    {
      'id': 'asset.rename',
      'version': 1,
      'kind': 'record.updateFields',
      'fields': ['name'],
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'secret'],
    'detailFields': ['name', 'secret'],
  },
};

Map<String, dynamic> _sourceDocType({
  String moduleId = _sourceModule,
  String targetDocType = 'Asset',
}) {
  final namespace = moduleId.replaceAll('.', '_');
  return {
  'name': 'Invoice',
  'moduleId': moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Invoice',
  'labelKey': 'extension.$namespace.invoice.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.$namespace.invoice.read',
    'create': 'extension.$namespace.invoice.create',
    'update': 'extension.$namespace.invoice.update',
    'delete': 'extension.$namespace.invoice.delete',
  },
  'fields': [
    {
      'name': 'asset_ref',
      'type': 'reference',
      'referenceTo': targetDocType,
      'referenceModuleId': _targetModule,
      'required': false,
      'label': 'Asset',
      'labelKey': 'extension.$namespace.invoice.asset',
    },
  ],
  'ui': {
    'listColumns': ['asset_ref'],
    'formFields': ['asset_ref'],
    'detailFields': ['asset_ref'],
  },
  };
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService sourceRoute;
  var memberNumber = 0;

  Future<void> installPackage({
    required String moduleId,
    required String name,
    required Map<String, dynamic> docType,
    Map<String, String> dependencies = const {},
  }) async {
    await store.createExtension(
      moduleId: moduleId,
      displayName: name,
      description: 'Synthetic S034 package fixture.',
      version: '1.0.0',
      dependencies: dependencies,
    );
    await store.saveDocType(docType);
    final package = await store.exportLocalPackage(moduleId);
    await store.installLocalPackage(package);
    await store.activate(moduleId);
  }

  Future<(LocalExtensionStore, LocalApplicationService)> openMemberRoute({
    required String updateEffect,
    String readPermissionEffect = 'allow',
    String rowReadEffect = 'ALLOW',
    String rowUpdateEffect = 'ALLOW',
  }) async {
    final username = 's034-member-${++memberNumber}';
    final member = await store.createLocalUser(
      username: username,
      displayName: 'S034 Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(
      name: 'S034 operation role $memberNumber',
    );
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    for (final operation in ['read', 'update']) {
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.$operation',
        effect: operation == 'read' && readPermissionEffect == 'deny'
            ? LocalPermissionEffect.deny
            : LocalPermissionEffect.allow,
      );
    }
    final adminDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final adminTransactions = LocalStoreTransactionCoordinator(
      adminDatabase,
      databasePath,
    );
    final adminIdentity = LocalIdentityRepository(
      transactions: adminTransactions,
      enforceIdentity: true,
    );
    await adminIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final adminSchema = LocalSchemaRepository(
      transactions: adminTransactions,
      identity: adminIdentity,
    );
    final rowPolicies = LocalRecordPermissionsRepository(
      transactions: adminTransactions,
      identity: adminIdentity,
      schema: adminSchema,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: adminTransactions,
      identity: adminIdentity,
      schema: adminSchema,
    );
    for (final operation in ['read', 'update']) {
      await rowPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _targetModule,
        docTypeName: 'Asset',
        operation: operation,
        effect: operation == 'read' ? rowReadEffect : rowUpdateEffect,
        predicate: const {'op': 'true'},
      );
    }
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _targetModule,
      docTypeName: 'Asset',
      fieldPath: 'name',
      operation: 'read',
      effect: 'ALLOW',
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _targetModule,
      docTypeName: 'Asset',
      fieldPath: 'secret',
      operation: 'read',
      effect: 'DENY',
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _targetModule,
      docTypeName: 'Asset',
      fieldPath: 'name',
      operation: 'update',
      effect: updateEffect,
    );
    await adminTransactions.close();
    final memberStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
    );
    await memberStore.internalAuthenticateLocalUser(
      username: username,
      password: _memberPassword,
    );
    return (
      memberStore,
      LocalApplicationService.forTrustedLocalPageRoute(
        memberStore,
        moduleId: _sourceModule,
        docTypeName: 'Invoice',
        scope: _scope,
      ),
    );
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s034_shared_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S034 Shared Operations Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await installPackage(
      moduleId: _targetModule,
      name: 'S034 Target',
      docType: _targetDocType(),
    );
    await installPackage(
      moduleId: _sourceModule,
      name: 'S034 Source',
      docType: _sourceDocType(),
      dependencies: const {_targetModule: '1.0.0'},
    );
    await store.createRecord(
      moduleId: _targetModule,
      docTypeName: 'Asset',
      recordId: 'opaque-target-01',
      scope: _scope,
      values: {'name': 'Original name', 'secret': 'target-secret-sentinel'},
    );
    sourceRoute = LocalApplicationService.forTrustedLocalPageRoute(
      store,
      moduleId: _sourceModule,
      docTypeName: 'Invoice',
      scope: _scope,
    );
  });

  tearDown(() async {
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S034-SVC-01 target lookup resolves opaque ID through same-scope S043 projection',
    () async {
      final invoice = await store.createRecord(
        moduleId: _sourceModule,
        docTypeName: 'Invoice',
        recordId: 'invoice-01',
        scope: _scope,
        values: const {'asset_ref': 'opaque-target-01'},
      );
      expect(invoice.values['asset_ref'], 'opaque-target-01');
      final auditBeforeLookup = await LocalAuditTrailService(store).readRecent(
        limit: 100,
      );
      final result = await sourceRoute.invokeSharedOperation(
        targetModuleId: _targetModule,
        targetDocTypeName: 'Asset',
        operationId: 'asset.lookup',
        operationVersion: 1,
        recordId: 'opaque-target-01',
      );

      expect(result.recordId, 'opaque-target-01');
      expect(result.values['name'], 'Original name');
      expect(result.values['secret'], 'target-secret-sentinel');
      expect(result.values.keys, containsAll(['name', 'secret']));
      expect(result.values.keys, isNot(contains('moduleId')));
      final targetAfterLookup = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      expect(targetAfterLookup!.revision, 1);
      expect(
        await LocalAuditTrailService(store).readRecent(limit: 100),
        hasLength(auditBeforeLookup.length),
      );

      await expectLater(
        store.createRecord(
          moduleId: _sourceModule,
          docTypeName: 'Invoice',
          recordId: 'invoice-missing-target',
          scope: _scope,
          values: const {'asset_ref': 'missing-target'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'SHARED_OPERATION_UNAVAILABLE',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _sourceModule,
          docTypeName: 'Invoice',
          recordId: 'invoice-missing-target',
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'S034-SVC-02 target field update is one CAS with one audit/history append',
    () async {
      await store.createRecord(
        moduleId: _sourceModule,
        docTypeName: 'Invoice',
        recordId: 'invoice-untouched',
        scope: _scope,
        values: const {'asset_ref': 'opaque-target-01'},
      );
      final result = await sourceRoute.invokeSharedOperation(
        targetModuleId: _targetModule,
        targetDocTypeName: 'Asset',
        operationId: 'asset.rename',
        operationVersion: 1,
        recordId: 'opaque-target-01',
        expectedRevision: 1,
        values: const {'name': 'Renamed asset'},
      );
      expect(result.revision, 2);
      expect(result.values, isEmpty);

      final stored = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      expect(stored!.revision, 2);
      expect(stored.values['name'], 'Renamed asset');
      expect(stored.values['secret'], 'target-secret-sentinel');
      final source = await store.getRecord(
        moduleId: _sourceModule,
        docTypeName: 'Invoice',
        recordId: 'invoice-untouched',
        scope: _scope,
      );
      expect(source!.revision, 1);
      expect(source.values['asset_ref'], 'opaque-target-01');
      final audit = await LocalAuditTrailService(store).readRecent(limit: 100);
      expect(
        audit.where(
          (event) =>
              event.action == 'record.update' &&
              event.targetId == 'opaque-target-01',
        ),
        hasLength(1),
      );
      final history = await LocalRecordRevisionHistoryService(store).readHistory(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        limit: 100,
      );
      expect(history, hasLength(2));

      await expectLater(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.rename',
          operationVersion: 1,
          recordId: 'opaque-target-01',
          expectedRevision: 1,
          values: const {'name': 'Stale overwrite'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'REVISION_CONFLICT',
          ),
        ),
      );
      final afterStaleReplay = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      expect(afterStaleReplay!.revision, 2);
      expect(afterStaleReplay.values['name'], 'Renamed asset');
      expect(
        (await LocalAuditTrailService(store).readRecent(limit: 100)).where(
          (event) =>
              event.action == 'record.update' &&
              event.targetId == 'opaque-target-01',
        ),
        hasLength(1),
      );
    },
  );

  test(
    'S034-SVC-03 undeclared target operation and non-allowlisted field fail generically',
    () async {
      Future<void> expectUnavailable(Future<Object?> action) => expectLater(
        action,
        throwsA(
          isA<ExtensionStoreException>()
              .having((error) => error.code, 'code', 'SHARED_OPERATION_UNAVAILABLE')
              .having(
                (error) => error.message,
                'message',
                'The local operation is unavailable for the current workspace policy.',
              ),
        ),
      );

      await expectUnavailable(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.rename',
          operationVersion: 2,
          recordId: 'opaque-target-01',
          expectedRevision: 1,
          values: const {'name': 'Never changed'},
        ),
      );
      await expectUnavailable(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.rename',
          operationVersion: 1,
          recordId: 'opaque-target-01',
          expectedRevision: 1,
          values: const {'name': 12},
        ),
      );
      await expectUnavailable(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'MissingAsset',
          operationId: 'asset.lookup',
          operationVersion: 1,
          recordId: 'opaque-target-01',
        ),
      );
      final staleSourceRoute =
          LocalApplicationService.forTrustedLocalPageRoute(
            store,
            moduleId: 'com.example.s034_removed_source',
            docTypeName: 'Invoice',
            scope: _scope,
          );
      await expectUnavailable(
        staleSourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.lookup',
          operationVersion: 1,
          recordId: 'opaque-target-01',
        ),
      );
      await expectUnavailable(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.rename',
          operationVersion: 1,
          recordId: 'opaque-target-01',
          expectedRevision: 1,
          values: const {'secret': 'target-secret-sentinel'},
        ),
      );
      final stored = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      expect(stored!.revision, 1);
      expect(stored.values['name'], 'Original name');
      expect(stored.values['secret'], 'target-secret-sentinel');
    },
  );

  test(
    'S034-AUTH-01 verified member lookup is S042/S043 scoped and update rechecks field rights',
    () async {
      final (memberStore, memberRoute) = await openMemberRoute(
        updateEffect: 'DENY',
      );
      try {
        final projected = await memberRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.lookup',
          operationVersion: 1,
          recordId: 'opaque-target-01',
        );
        expect(projected.values, {'name': 'Original name'});
        expect(projected.values.values, isNot(contains('target-secret-sentinel')));
        await expectLater(
          memberRoute.invokeSharedOperation(
            targetModuleId: _targetModule,
            targetDocTypeName: 'Asset',
            operationId: 'asset.rename',
            operationVersion: 1,
            recordId: 'opaque-target-01',
            expectedRevision: 1,
            values: const {'name': 'Denied field change'},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_FIELD_PERMISSION_DENIED',
            ),
          ),
        );
      } finally {
        await memberStore.close();
      }
      final unchanged = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      expect(unchanged!.revision, 1);
      expect(unchanged.values['name'], 'Original name');
    },
  );

  test(
    'S034-SCOPE-01 bound source scope cannot be widened by a lookup request',
    () async {
      final foreignRoute = LocalApplicationService.forTrustedLocalPageRoute(
        store,
        moduleId: _sourceModule,
        docTypeName: 'Invoice',
        scope: const RecordScope(
          organizationId: 'other-org',
          companyId: 'other-company',
          branchId: 'other-branch',
        ),
      );
      await expectLater(
        foreignRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.lookup',
          operationVersion: 1,
          recordId: 'opaque-target-01',
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'SHARED_OPERATION_UNAVAILABLE',
          ),
        ),
      );
    },
  );

  test(
    'S034-DEP-01 activation rejects a qualified target DocType absent from the dependency package',
    () async {
      const invalidSource = 'com.example.s034_missing_target_source';
      await store.createExtension(
        moduleId: invalidSource,
        displayName: 'S034 Invalid Target Source',
        description: 'Synthetic missing target DocType fixture.',
        version: '1.0.0',
        dependencies: const {_targetModule: '1.0.0'},
      );
      await store.saveDocType(
        _sourceDocType(moduleId: invalidSource, targetDocType: 'MissingAsset'),
      );
      await store.installLocalPackage(
        await store.exportLocalPackage(invalidSource),
      );
      await expectLater(
        store.activate(invalidSource),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'SHARED_OPERATION_UNAVAILABLE',
          ),
        ),
      );
      expect(
        (await store.getExtension(invalidSource))?.state,
        ExtensionState.draft,
      );
    },
  );

  test(
    'S034-AUTH-02 S041 and S042 denial do not reveal target row sentinels',
    () async {
      final (permissionDeniedStore, permissionDeniedRoute) =
          await openMemberRoute(
            updateEffect: 'ALLOW',
            readPermissionEffect: 'deny',
          );
      try {
        await expectLater(
          permissionDeniedRoute.invokeSharedOperation(
            targetModuleId: _targetModule,
            targetDocTypeName: 'Asset',
            operationId: 'asset.lookup',
            operationVersion: 1,
            recordId: 'opaque-target-01',
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.toString(),
              'sanitized failure',
              isNot(contains('target-secret-sentinel')),
            ),
          ),
        );
      } finally {
        await permissionDeniedStore.close();
      }

      final (rowDeniedStore, rowDeniedRoute) = await openMemberRoute(
        updateEffect: 'ALLOW',
        rowReadEffect: 'DENY',
      );
      try {
        await expectLater(
          rowDeniedRoute.invokeSharedOperation(
            targetModuleId: _targetModule,
            targetDocTypeName: 'Asset',
            operationId: 'asset.lookup',
            operationVersion: 1,
            recordId: 'opaque-target-01',
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.toString(),
              'sanitized failure',
              isNot(contains('target-secret-sentinel')),
            ),
          ),
        );
      } finally {
        await rowDeniedStore.close();
      }
    },
  );

  test(
    'S034-TX-01 history append failure rolls back target values revision and audit',
    () async {
      final auditBefore = await LocalAuditTrailService(store).readRecent(
        limit: 100,
      );
      final historyBefore = await LocalRecordRevisionHistoryService(store)
          .readHistory(
            moduleId: _targetModule,
            docTypeName: 'Asset',
            recordId: 'opaque-target-01',
            limit: 100,
          );
      final setup = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await setup.execute('''
        CREATE TRIGGER s034_fail_revision_append
        BEFORE INSERT ON local_record_revision_history
        BEGIN SELECT RAISE(ABORT, 's034-fixture-rollback'); END
      ''');
      await setup.close();

      await expectLater(
        sourceRoute.invokeSharedOperation(
          targetModuleId: _targetModule,
          targetDocTypeName: 'Asset',
          operationId: 'asset.rename',
          operationVersion: 1,
          recordId: 'opaque-target-01',
          expectedRevision: 1,
          values: const {'name': 'Mutation before rollback'},
        ),
        throwsA(
          predicate(
            (failure) => failure.toString().contains('s034-fixture-rollback'),
            'the injected revision-history failure after the target CAS',
          ),
        ),
      );

      final cleanup = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await cleanup.execute('DROP TRIGGER s034_fail_revision_append');
      await cleanup.close();
      final stored = await store.getRecord(
        moduleId: _targetModule,
        docTypeName: 'Asset',
        recordId: 'opaque-target-01',
        scope: _scope,
      );
      final auditAfter = await LocalAuditTrailService(store).readRecent(
        limit: 100,
      );
      final historyAfter = await LocalRecordRevisionHistoryService(store)
          .readHistory(
            moduleId: _targetModule,
            docTypeName: 'Asset',
            recordId: 'opaque-target-01',
            limit: 100,
          );
      expect(stored!.revision, 1);
      expect(stored.values['name'], 'Original name');
      expect(auditAfter, hasLength(auditBefore.length));
      expect(historyAfter, hasLength(historyBefore.length));
    },
  );
}
