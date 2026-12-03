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

// L-017 carries the S043 LOG01 service-observation source obligation here.
// This authored assertion is intentionally NOT_RUN under D-005.
const _module = 'com.example.s045_log01_observe';
const _ownerPassword = 'S045-LOG01-Owner-Password-2026!';
const _memberPassword = 'S045-LOG01-Member-Password-2026!';
const _sentinel = 'S045-LOG01-RAW-FIELD-SENTINEL-82CA';
const _scope = RecordScope(
  organizationId: 's045-log01-org',
  companyId: 's045-log01-company',
  branchId: 's045-log01-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_log01_observe.case.name',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_s045_log01_observe.case.read',
    'create': 'extension.com_example_s045_log01_observe.case.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_log01_observe.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey': 'extension.com_example_s045_log01_observe.case.secret',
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
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s045_log01_observe_',
    );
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
      workspaceName: 'S045 LOG01 Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'log01-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'LOG01 protected-field fixture',
      description: 'Synthetic real-identity denial fixture.',
    );
    await store.saveDocType(_sensitiveDocType());
    await store.activate(_module);
    final member = await store.createLocalUser(
      username: 'log01-member',
      displayName: 'LOG01 Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 LOG01 Reader');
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
      recordId: 'log01-case-1',
      scope: _scope,
      values: {'title': 'Visible title', 'sensitiveValue': _sentinel},
    );
    await store.close();

    // Seed field policy through the real owner-only repository on the same
    // synthetic workspace the member-backed application service will use.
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
        username: 'log01-owner',
        password: _ownerPassword,
      );
      final fields = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: LocalSchemaRepository(
          transactions: transactions,
          identity: ownerIdentity,
        ),
      );
      await fields.setPolicy(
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
    'S043-LOG01 internal member denial stays generic through production observe',
    () async {
      final service = LocalApplicationService(
        store,
        diagnosticEventSource: diagnostics,
      );
      await store.authenticateLocalOwner(
        username: 'log01-owner',
        password: _ownerPassword,
      );
      final ownerRecord = await service.getRecord(
        moduleId: _module,
        docTypeName: 'Case',
        recordId: 'log01-case-1',
        scope: _scope,
      );
      expect(ownerRecord?.values['sensitiveValue'], _sentinel);

      final memberSession = await store.internalAuthenticateLocalUser(
        username: 'log01-member',
        password: _memberPassword,
      );
      expect(memberSession, isNotNull);

      final projected = await service.getRecord(
        moduleId: _module,
        docTypeName: 'Case',
        recordId: 'log01-case-1',
        scope: _scope,
      );
      expect(projected?.values, {'title': 'Visible title'});
      expect(projected?.values, isNot(contains('sensitiveValue')));

      Object? surfaced;
      try {
        await service.listRecords(
          moduleId: _module,
          docTypeName: 'Case',
          scope: _scope,
          filterField: 'sensitiveValue',
          filterContains: _sentinel,
        );
        fail('The member must not filter on an unreadable field.');
      } on Object catch (error) {
        surfaced = error;
      }
      expect(surfaced, isA<ExtensionStoreException>());
      final failure = surfaced as ExtensionStoreException;
      expect(failure.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(
        failure.toString(),
        contains('The requested local field operation is unavailable.'),
      );
      expect(failure.toString(), isNot(contains(_sentinel)));

      final recent = await diagnostics.recent();
      expect(recent, hasLength(1));
      expect(recent.single.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(recent.single.safeExplanation, isNot(contains(_sentinel)));
      expect(recent.single.recommendedAction, isNot(contains(_sentinel)));
      expect(await diagnostics.exportJson(), isNot(contains(_sentinel)));

      final diagnosticsDatabase = await databaseFactoryFfi.openDatabase(
        diagnosticsPath,
      );
      try {
        final persisted = await diagnosticsDatabase.query(
          'local_diagnostic_events',
        );
        expect(persisted, hasLength(1));
        expect(persisted.single.values.join(' '), isNot(contains(_sentinel)));
      } finally {
        await diagnosticsDatabase.close();
      }

      await diagnostics.close();
      diagnostics = await LocalDiagnosticsStore.open(
        factory: databaseFactoryFfi,
        path: diagnosticsPath,
      );
      final reopened = (await diagnostics.recent()).single;
      expect(reopened.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(reopened.safeExplanation, isNot(contains(_sentinel)));
      expect(await diagnostics.exportJson(), isNot(contains(_sentinel)));
    },
  );
}
