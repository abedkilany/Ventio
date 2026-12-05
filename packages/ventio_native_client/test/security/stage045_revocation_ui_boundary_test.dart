import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045-A06 source assertions. Intentionally NOT_RUN under D-005.
const _module = 'com.example.s045_revocation_ui';
const _ownerPassword = 'S045-Revocation-Owner-Password-2026!';
const _memberPassword = 'S045-Revocation-Member-Password-2026!';
const _protectedValue = 'S045-REVOKED-FORM-CONTROLLER-SENTINEL-62E1';
const _scope = RecordScope(
  organizationId: 's045-revoke-org',
  companyId: 's045-revoke-company',
  branchId: 's045-revoke-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_revocation_ui.case.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s045_revocation_ui.case.read',
    'create': 'extension.com_example_s045_revocation_ui.case.create',
    'update': 'extension.com_example_s045_revocation_ui.case.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_revocation_ui.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey': 'extension.com_example_s045_revocation_ui.case.secret',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'sensitiveValue'],
    'detailFields': ['title', 'sensitiveValue'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String workspacePath;
  late String memberUserId;
  late LocalExtensionStore memberStore;
  late LocalExtensionStore ownerStore;
  late LocalApplicationService service;
  late DocTypeDefinition definition;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s045_revocation_ui_',
    );
    workspacePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    definition = DocTypeDefinition.fromJson(_sensitiveDocType());

    final seed = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await seed.createLocalWorkspace(
      workspaceName: 'S045 Revocation Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'revocation-owner',
      password: _ownerPassword,
    );
    await seed.createExtension(
      moduleId: _module,
      displayName: 'Revocation UI fixture',
      description: 'Synthetic live identity and field revocation fixture.',
    );
    await seed.saveDocType(_sensitiveDocType());
    await seed.activate(_module);
    final member = await seed.createLocalUser(
      username: 'revocation-member',
      displayName: 'Revocation Member',
      password: _memberPassword,
    );
    memberUserId = member.userId;
    final role = await seed.createLocalRole(name: 'S045 Revocation Reader');
    await seed.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await seed.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await seed.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.update',
      effect: LocalPermissionEffect.allow,
    );
    await seed.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );
    await seed.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _module,
      docTypeName: 'Case',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'true'},
    );
    await seed.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _module,
      docTypeName: 'Case',
      operation: 'update',
      effect: 'ALLOW',
      predicate: {'op': 'true'},
    );
    await seed.createRecord(
      moduleId: _module,
      docTypeName: 'Case',
      recordId: 'revoke-case-1',
      scope: _scope,
      values: {'title': 'Visible title', 'sensitiveValue': _protectedValue},
    );
    await seed.close();

    final policyDb = await databaseFactoryFfiNoIsolate.openDatabase(
      workspacePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final transactions = LocalStoreTransactionCoordinator(
        policyDb,
        workspacePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: () => DateTime.utc(2026, 12, 2),
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 'revocation-owner',
        password: _ownerPassword,
      );
      final fieldPolicies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: LocalSchemaRepository(
          transactions: transactions,
          identity: ownerIdentity,
        ),
      );
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        fieldPath: 'title',
        operation: 'read',
        effect: 'ALLOW',
      );
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        fieldPath: 'title',
        operation: 'update',
        effect: 'ALLOW',
      );
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        fieldPath: 'sensitiveValue',
        operation: 'update',
        effect: 'ALLOW',
      );
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        fieldPath: 'sensitiveValue',
        operation: 'read',
        effect: 'ALLOW',
      );
    } finally {
      await policyDb.close();
    }

    memberStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    ownerStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await ownerStore.authenticateLocalOwner(
      username: 'revocation-owner',
      password: _ownerPassword,
    );
    service = LocalApplicationService(memberStore);
  });

  tearDown(() async {
    await ownerStore.close();
    await memberStore.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S045-A06 revoked member save clears form and stale detail projection',
    (tester) async {
      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; attempt < 200; attempt++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue, reason: 'UI readiness timed out');
      }

      final authorizedRecord = (await tester.runAsync(() async {
        await memberStore.internalAuthenticateLocalUser(
          username: 'revocation-member',
          password: _memberPassword,
        );
        return await service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'revoke-case-1',
          scope: _scope,
        );
      }))!;
      expect(authorizedRecord.values['sensitiveValue'], _protectedValue);

      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordDetailsPage(
            store: memberStore,
            applicationService: service,
            moduleId: _module,
            definition: definition,
            scope: _scope,
            record: authorizedRecord,
            attachmentServiceFactory: (_) async => throw StateError(
              'Attachment storage is outside this assertion.',
            ),
          ),
        ),
      );
      await waitFor(
        () => find.byType(FloatingActionButton).evaluate().length == 1,
      );
      await tester.pumpAndSettle();
      expect(find.text(_protectedValue), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .map((editor) => editor.controller.text),
        contains(_protectedValue),
      );

      // S041/S043 live identity checks read this owner change at the next
      // protected service boundary without member-session replacement.
      final saveButton = find.widgetWithIcon(FilledButton, Icons.save_outlined);
      expect(saveButton, findsOneWidget);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
      await tester.ensureVisible(saveButton);

      await tester.runAsync(() async {
        await ownerStore.setLocalUserEnabled(
          userId: memberUserId,
          enabled: false,
        );
      });

      await tester.tap(saveButton);
      await tester.pump();
      await waitFor(
        () => find
            .byType(DynamicRecordFormPage, skipOffstage: false)
            .evaluate()
            .isEmpty,
      );
      await tester.pumpAndSettle();

      final retainedEditors = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .toList();
      expect(
        retainedEditors.every(
          (editor) => !editor.controller.text.contains(_protectedValue),
        ),
        isTrue,
      );
      expect(find.text(_protectedValue), findsNothing);
      expect(find.textContaining(_protectedValue), findsNothing);
      expect(find.byType(DynamicRecordFormPage), findsNothing);
      expect(find.byType(DynamicRecordDetailsPage), findsOneWidget);
    },
  );
}
