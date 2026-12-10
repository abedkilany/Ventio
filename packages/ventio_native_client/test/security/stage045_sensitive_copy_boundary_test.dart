import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045-A03 source assertion. Intentionally NOT_RUN under D-005.
const _module = 'com.example.s045_sensitive_copy';
const _ownerPassword = 'S045-Copy-Owner-Password-2026!';
const _memberPassword = 'S045-Copy-Member-Password-2026!';
const _sensitiveValue = 'S045SENTINELVALUE8B32';
const _authorizedTitle = 'VisibleTitle';
const _scope = RecordScope(
  organizationId: 's045-copy-org',
  companyId: 's045-copy-company',
  branchId: 's045-copy-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_sensitive_copy.case.name',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_s045_sensitive_copy.case.read',
    'create': 'extension.com_example_s045_sensitive_copy.case.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_sensitive_copy.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey':
          'extension.com_example_s045_sensitive_copy.case.sensitive_value',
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
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late DocTypeDefinition definition;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s045_copy_');
    workspacePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    definition = DocTypeDefinition.fromJson(_sensitiveDocType());

    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S045 Copy Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'copy-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Sensitive copy fixture',
      description: 'Synthetic same-store owner/member copy fixture.',
    );
    await store.saveDocType(_sensitiveDocType());
    await store.activate(_module);

    final member = await store.createLocalUser(
      username: 'copy-member',
      displayName: 'Copy Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 Copy Reader');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.extensions.read',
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
      recordId: 's045-copy-case-1',
      scope: _scope,
      values: {'title': _authorizedTitle, 'sensitiveValue': _sensitiveValue},
    );

    await store.close();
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
        username: 'copy-owner',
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
    service = LocalApplicationService(store);
  });

  tearDown(() async {
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S045-A03 ordinary detail copy uses the current authorized projection',
    (tester) async {
      final clipboardWrites = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardWrites.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );

      Widget details(LocalExtensionRecord record, {Key? pageKey}) =>
          MaterialApp(
            home: DynamicRecordDetailsPage(
              key: pageKey,
              store: store,
              applicationService: service,
              moduleId: _module,
              definition: definition,
              scope: _scope,
              record: record,
              attachmentServiceFactory: (_) =>
                  Future<LocalRecordAttachmentService>.error(
                    StateError('Attachments are outside this copy fixture.'),
                  ),
            ),
          );

      Future<void> waitForAuthorizedText(String text) async {
        final value = find.widgetWithText(SelectableText, text);
        for (var attempt = 0; attempt < 200; attempt++) {
          if (value.evaluate().length == 1) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(
          value,
          findsOneWidget,
          reason: 'Authorized detail projection must load.',
        );
      }

      Future<void> copySelectableText(WidgetTester tester, String text) async {
        await tester.longPress(find.text(text));
        await tester.pumpAndSettle();
        final copyAction = find.text('Copy');
        expect(copyAction, findsOneWidget);
        await tester.tap(copyAction);
        await tester.pumpAndSettle();
      }

      try {
        final ownerRecord = (await tester.runAsync(() async {
          await store.authenticateLocalOwner(
            username: 'copy-owner',
            password: _ownerPassword,
          );
          return service.getRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's045-copy-case-1',
            scope: _scope,
          );
        }))!;
        expect(ownerRecord.values['sensitiveValue'], _sensitiveValue);
        await tester.runAsync(() => tester.pumpWidget(details(ownerRecord)));
        await waitForAuthorizedText(_sensitiveValue);
        expect(find.text(_sensitiveValue), findsOneWidget);
        await copySelectableText(tester, _sensitiveValue);
        expect(clipboardWrites, [_sensitiveValue]);

        final memberRecord = (await tester.runAsync(() async {
          await store.internalAuthenticateLocalUser(
            username: 'copy-member',
            password: _memberPassword,
          );
          return service.getRecord(
            moduleId: _module,
            docTypeName: 'Case',
            recordId: 's045-copy-case-1',
            scope: _scope,
          );
        }))!;
        expect(memberRecord.values, {'title': _authorizedTitle});
        await tester.runAsync(
          () => tester.pumpWidget(
            details(memberRecord, pageKey: const ValueKey('member-copy-page')),
          ),
        );
        expect(find.text(_sensitiveValue), findsNothing);
        await waitForAuthorizedText(_authorizedTitle);
        expect(find.text(_sensitiveValue), findsNothing);
        expect(
          tester
              .widgetList<SelectableText>(find.byType(SelectableText))
              .map((widget) => widget.data),
          isNot(contains(_sensitiveValue)),
        );

        clipboardWrites.clear();
        await copySelectableText(tester, _authorizedTitle);
        expect(clipboardWrites, [_authorizedTitle]);
        expect(clipboardWrites.join(), isNot(contains(_sensitiveValue)));
      } finally {
        await tester.runAsync(() => tester.pumpWidget(const SizedBox.shrink()));
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      }
    },
  );
}
