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
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045 local sensitive-display source assertions. Intentionally NOT_RUN.
const _module = 'com.example.s045_sensitive_display';
const _ownerPassword = 'S045-Display-Owner-Password-2026!';
const _memberPassword = 'S045-Display-Member-Password-2026!';
const _sensitiveValue = 'S045-DISPLAY-ONLY-SECRET-SENTINEL-8B32';
const _ownerUnsavedEdit = 'S045-OWNER-UNSAVED-EDIT-91A4';
const _scope = RecordScope(
  organizationId: 's045-display-org',
  companyId: 's045-display-company',
  branchId: 's045-display-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_sensitive_display.case.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s045_sensitive_display.case.read',
    'create': 'extension.com_example_s045_sensitive_display.case.create',
    'update': 'extension.com_example_s045_sensitive_display.case.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_sensitive_display.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey':
          'extension.com_example_s045_sensitive_display.case.sensitive_value',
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
    temporary = await Directory.systemTemp.createTemp('ventio_s045_display_');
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
      workspaceName: 'S045 Display Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'display-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Sensitive display fixture',
      description: 'Synthetic local sensitive display fixture.',
    );
    await store.saveDocType(_sensitiveDocType());
    await store.activate(_module);

    final member = await store.createLocalUser(
      username: 'display-member',
      displayName: 'Display Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 Display Reader');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    for (final operation in ['read', 'update']) {
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.$operation',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _module,
        docTypeName: 'Case',
        operation: operation,
        effect: 'ALLOW',
        predicate: {'op': 'true'},
      );
    }
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.createRecord(
      moduleId: _module,
      docTypeName: 'Case',
      recordId: 'display-case-1',
      scope: _scope,
      values: {'title': 'Visible title', 'sensitiveValue': _sensitiveValue},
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
        username: 'display-owner',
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
      for (final operation in ['read', 'update']) {
        await fieldPolicies.setPolicy(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Case',
          fieldPath: 'title',
          operation: operation,
          effect: 'ALLOW',
        );
      }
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

  Future<void> waitForProjection(
    WidgetTester tester,
    bool Function() ready,
  ) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue, reason: 'Authorized projection must load.');
  }

  bool hasSelectableValue(WidgetTester tester, String value) => tester
      .widgetList<SelectableText>(find.byType(SelectableText))
      .any((widget) => widget.data == value);

  bool hasEditableValue(WidgetTester tester, String value) => tester
      .widgetList<EditableText>(find.byType(EditableText))
      .any((widget) => widget.controller.text == value);

  testWidgets(
    'S045-A01 owner detail is exact and member selectable projection omits sentinel',
    (tester) async {
      final ownerRecord = (await tester.runAsync(() async {
        await store.authenticateLocalOwner(
          username: 'display-owner',
          password: _ownerPassword,
        );
        return service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'display-case-1',
          scope: _scope,
        );
      }))!;
      expect(ownerRecord.values['sensitiveValue'], _sensitiveValue);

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
                    StateError('Attachments are outside this display fixture.'),
                  ),
            ),
          );

      addTearDown(() async {
        await tester.runAsync(() => tester.pumpWidget(const SizedBox.shrink()));
      });
      await tester.runAsync(() => tester.pumpWidget(details(ownerRecord)));
      await waitForProjection(
        tester,
        () => hasSelectableValue(tester, _sensitiveValue),
      );
      expect(
        tester
            .widgetList<SelectableText>(find.byType(SelectableText))
            .map((widget) => widget.data),
        contains(_sensitiveValue),
      );

      final memberRecord = (await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: 'display-member',
          password: _memberPassword,
        );
        return service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'display-case-1',
          scope: _scope,
        );
      }))!;
      expect(memberRecord.values, {'title': 'Visible title'});
      await tester.runAsync(() => tester.pumpWidget(details(memberRecord)));
      await tester.pump();
      expect(
        tester
            .widgetList<SelectableText>(find.byType(SelectableText))
            .map((widget) => widget.data),
        isNot(contains(_sensitiveValue)),
      );
      expect(find.text(_sensitiveValue), findsNothing);

      await waitForProjection(
        tester,
        () => hasSelectableValue(tester, 'Visible title'),
      );
      final selectableText = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((widget) => widget.data ?? '')
          .toList();
      expect(selectableText, contains('Visible title'));
      expect(selectableText, isNot(contains(_sensitiveValue)));
      expect(find.text(_sensitiveValue), findsNothing);
      // SelectableText is the existing local detail copy surface. Its values
      // are the trusted projected values; no caller mask is supplied here.
      expect(find.byType(SelectableText), findsWidgets);

      // A newly-created member page must not briefly display an owner snapshot
      // supplied as its route input while its current-session read is pending.
      await tester.runAsync(
        () => tester.pumpWidget(
          details(ownerRecord, pageKey: const ValueKey('fresh-member-details')),
        ),
      );
      expect(find.text(_sensitiveValue), findsNothing);
      expect(find.byType(SelectableText), findsNothing);
      await waitForProjection(
        tester,
        () => hasSelectableValue(tester, 'Visible title'),
      );
      final freshMemberText = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((widget) => widget.data ?? '')
          .toList();
      expect(freshMemberText, contains('Visible title'));
      expect(freshMemberText, isNot(contains(_sensitiveValue)));
      expect(find.text(_sensitiveValue), findsNothing);
    },
  );

  testWidgets(
    'S045-A01 local form clears owner state when the real member projection arrives',
    (tester) async {
      final ownerRecord = (await tester.runAsync(() async {
        await store.authenticateLocalOwner(
          username: 'display-owner',
          password: _ownerPassword,
        );
        return service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'display-case-1',
          scope: _scope,
        );
      }))!;
      Widget form(LocalExtensionRecord record) => MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          applicationService: service,
          moduleId: _module,
          definition: definition,
          scope: _scope,
          record: record,
        ),
      );

      await tester.pumpWidget(form(ownerRecord));
      await tester.pumpAndSettle();
      await waitForProjection(
        tester,
        () => hasEditableValue(tester, _sensitiveValue),
      );
      final ownerEditors = tester.widgetList<EditableText>(
        find.byType(EditableText),
      );
      expect(
        ownerEditors.map((editor) => editor.controller.text),
        contains(_sensitiveValue),
      );
      final titleField = find.widgetWithText(TextFormField, 'Title');
      await tester.enterText(titleField, _ownerUnsavedEdit);
      await tester.pump();
      expect(find.text(_ownerUnsavedEdit), findsOneWidget);

      final memberRecord = (await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: 'display-member',
          password: _memberPassword,
        );
        return service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'display-case-1',
          scope: _scope,
        );
      }))!;
      expect(memberRecord.values, {'title': 'Visible title'});
      await tester.pumpWidget(form(memberRecord));
      await tester.pumpAndSettle();

      await waitForProjection(
        tester,
        () => hasEditableValue(tester, 'Visible title'),
      );
      final memberEditors = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .toList();
      expect(
        memberEditors.map((editor) => editor.controller.text),
        contains('Visible title'),
      );
      expect(
        memberEditors.every(
          (editor) =>
              !editor.controller.text.contains(_sensitiveValue) &&
              !editor.controller.text.contains(_ownerUnsavedEdit),
        ),
        isTrue,
      );
      expect(find.text(_sensitiveValue), findsNothing);
      expect(find.text(_ownerUnsavedEdit), findsNothing);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: titleField,
                matching: find.byType(EditableText),
              ),
            )
            .readOnly,
        isFalse,
      );
    },
  );
}
