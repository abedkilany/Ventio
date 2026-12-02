import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045 source assertions. These tests are intentionally NOT_RUN under D-005.
const _module = 'com.example.s045_sensitive_records';
const _ownerPassword = 'S045-Local-Owner-Password-2026!';
const _memberPassword = 'S045-Local-Member-Password-2026!';
const _sensitiveValue = 'S045-UNAUTHORIZED-FIELD-SENTINEL-9F82';
const _scope = RecordScope(
  organizationId: 's045-org',
  companyId: 's045-company',
  branchId: 's045-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_sensitive_records.case.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s045_sensitive_records.case.read',
    'create': 'extension.com_example_s045_sensitive_records.case.create',
    'update': 'extension.com_example_s045_sensitive_records.case.update',
    'delete': 'extension.com_example_s045_sensitive_records.case.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_sensitive_records.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey': 'extension.com_example_s045_sensitive_records.case.secret',
    },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String workspacePath;
  late String diagnosticsPath;
  late LocalExtensionStore store;
  late LocalDiagnosticsStore diagnostics;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s045_sensitive_');
    workspacePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    diagnosticsPath =
        '${temporary.path}${Platform.pathSeparator}diagnostics.sqlite3';

    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S045 Synthetic Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Sensitive records fixture',
      description: 'Synthetic S045 authorization fixture.',
    );
    await store.saveDocType(_sensitiveDocType());
    await store.activate(_module);
    final member = await store.createLocalUser(
      username: 's045-member',
      displayName: 'S045 Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 Reader');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _module,
      docTypeName: 'Case',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'true'},
    );
    await store.createRecord(
      moduleId: _module,
      docTypeName: 'Case',
      recordId: 'case-1',
      scope: _scope,
      values: {'title': 'Visible title', 'sensitiveValue': _sensitiveValue},
    );

    await store.close();

    // Seed the policy through the owner-authenticated repository against the
    // same disposable SQLite workspace used by the service under test.
    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      workspacePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final transactions = LocalStoreTransactionCoordinator(
        policyDatabase,
        workspacePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: () => DateTime.utc(2026, 12, 2),
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final policyRepository = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: LocalSchemaRepository(
          transactions: transactions,
          identity: ownerIdentity,
        ),
      );
      await policyRepository.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        fieldPath: 'title',
        operation: 'read',
        effect: 'ALLOW',
      );
    } finally {
      await policyDatabase.close();
    }

    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );

    diagnostics = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 12, 2),
    );
  });

  tearDown(() async {
    await diagnostics.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S045-A02/A04 authenticated field denial stays generic and out of diagnostics',
    () async {
      final service = LocalApplicationService(
        store,
        diagnosticEventSource: diagnostics,
      );

      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final ownerRecord = await store.getRecord(
        moduleId: _module,
        docTypeName: 'Case',
        recordId: 'case-1',
        scope: _scope,
      );
      expect(ownerRecord!.values['sensitiveValue'], _sensitiveValue);

      final memberSession = await store.internalAuthenticateLocalUser(
        username: 's045-member',
        password: _memberPassword,
      );
      expect(memberSession, isNotNull);
      final memberRead = await service.getRecord(
        moduleId: _module,
        docTypeName: 'Case',
        recordId: 'case-1',
        scope: _scope,
      );
      expect(memberRead!.values, {'title': 'Visible title'});
      expect(memberRead.values, isNot(contains('sensitiveValue')));

      Object? surfacedFailure;
      try {
        await service.listRecords(
          moduleId: _module,
          docTypeName: 'Case',
          scope: _scope,
          filterField: 'sensitiveValue',
          filterContains: _sensitiveValue,
        );
        fail('An unreadable field filter must be denied.');
      } on Object catch (failure) {
        surfacedFailure = failure;
      }
      expect(surfacedFailure, isA<ExtensionStoreException>());
      expect(
        (surfacedFailure as ExtensionStoreException).code,
        'LOCAL_FIELD_PERMISSION_DENIED',
      );
      expect(surfacedFailure.toString(), isNot(contains(_sensitiveValue)));
      expect(
        surfacedFailure.toString(),
        contains('The requested local field operation is unavailable.'),
      );

      final events = await diagnostics.recent();
      expect(events, hasLength(1));
      expect(events.single.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(events.single.safeExplanation, isNot(contains(_sensitiveValue)));
      expect(events.single.recommendedAction, isNot(contains(_sensitiveValue)));
      final exported = await diagnostics.exportJson();
      expect(exported, contains('LOCAL_FIELD_PERMISSION_DENIED'));
      expect(exported, isNot(contains(_sensitiveValue)));

      final diagnosticsDatabase = await databaseFactoryFfi.openDatabase(
        diagnosticsPath,
      );
      try {
        final persisted = await diagnosticsDatabase.query(
          'local_diagnostic_events',
        );
        expect(persisted, hasLength(1));
        expect(
          persisted.single.values.join(' '),
          isNot(contains(_sensitiveValue)),
        );
      } finally {
        await diagnosticsDatabase.close();
      }

      await diagnostics.close();
      diagnostics = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      final reopenedEvent = (await diagnostics.recent()).single;
      expect(reopenedEvent.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(reopenedEvent.safeExplanation, isNot(contains(_sensitiveValue)));
      expect(await diagnostics.exportJson(), isNot(contains(_sensitiveValue)));
    },
  );
}
