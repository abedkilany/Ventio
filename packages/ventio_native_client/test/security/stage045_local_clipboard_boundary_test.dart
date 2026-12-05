import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/administration/diagnostics_center_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045 local clipboard boundary assertions. Intentionally NOT_RUN under D-005.
const _module = 'com.example.s045_clipboard_boundary';
const _ownerPassword = 'S045-Clipboard-Owner-Password-2026!';
const _memberPassword = 'S045-Clipboard-Member-Password-2026!';
const _sensitiveValue = 'S045-CLIPBOARD-UNAUTHORIZED-VALUE-SENTINEL-63BC';
const _scope = RecordScope(
  organizationId: 's045-clipboard-org',
  companyId: 's045-clipboard-company',
  branchId: 's045-clipboard-branch',
);

Map<String, dynamic> _sensitiveDocType() => {
  'name': 'Case',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_clipboard_boundary.case.name',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_s045_clipboard_boundary.case.read',
    'create': 'extension.com_example_s045_clipboard_boundary.case.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s045_clipboard_boundary.case.title',
    },
    {
      'name': 'sensitiveValue',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Sensitive value',
      'labelKey': 'extension.com_example_s045_clipboard_boundary.case.secret',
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
  late LocalApplicationService service;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s045_clipboard_');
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
      workspaceName: 'S045 Clipboard Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'clipboard-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Clipboard boundary fixture',
      description: 'Synthetic local sensitive clipboard fixture.',
    );
    await store.saveDocType(_sensitiveDocType());
    await store.activate(_module);
    final member = await store.createLocalUser(
      username: 'clipboard-member',
      displayName: 'Clipboard Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 Clipboard Reader');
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
      recordId: 'clipboard-case-1',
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
        username: 'clipboard-owner',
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
    diagnostics = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    service = LocalApplicationService(
      store,
      diagnosticEventSource: diagnostics,
    );
  });

  tearDown(() async {
    await diagnostics.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S045-A03/A04 local diagnostics clipboard copies safe denial only',
    (tester) async {
      await tester.runAsync(() async {
        await store.authenticateLocalOwner(
          username: 'clipboard-owner',
          password: _ownerPassword,
        );
        final ownerRecord = await service.getRecord(
          moduleId: _module,
          docTypeName: 'Case',
          recordId: 'clipboard-case-1',
          scope: _scope,
        );
        expect(ownerRecord!.values['sensitiveValue'], _sensitiveValue);

        await store.internalAuthenticateLocalUser(
          username: 'clipboard-member',
          password: _memberPassword,
        );
        Object? denial;
        try {
          await service.listRecords(
            moduleId: _module,
            docTypeName: 'Case',
            scope: _scope,
            filterField: 'sensitiveValue',
            filterContains: _sensitiveValue,
          );
          fail('The unreadable field filter must be denied.');
        } on Object catch (error) {
          denial = error;
        }
        expect(denial, isA<ExtensionStoreException>());
        expect(
          (denial as ExtensionStoreException).code,
          'LOCAL_FIELD_PERMISSION_DENIED',
        );
        expect(denial.toString(), isNot(contains(_sensitiveValue)));
        expect(await diagnostics.recent(), hasLength(1));
        expect(
          await diagnostics.exportJson(),
          isNot(contains(_sensitiveValue)),
        );
      });

      String? clipboardText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardText = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      try {
        await tester.pumpWidget(
          MaterialApp(home: DiagnosticsCenterPage(store: diagnostics)),
        );
        final copyIcon = find.byIcon(Icons.copy_outlined);
        final copyButton = find.ancestor(
          of: copyIcon,
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        );

        for (var attempt = 0; attempt < 200; attempt++) {
          if (copyButton.evaluate().length == 1 &&
              tester.widget<ButtonStyleButton>(copyButton).onPressed != null) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(copyButton, findsOneWidget);
        expect(
          tester.widget<ButtonStyleButton>(copyButton).onPressed,
          isNotNull,
        );
        await tester.ensureVisible(copyIcon);
        await tester.tap(copyIcon);

        for (
          var attempt = 0;
          attempt < 200 && clipboardText == null;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();

        expect(clipboardText, isNotNull);
        expect(clipboardText, contains('LOCAL_FIELD_PERMISSION_DENIED'));
        expect(clipboardText, isNot(contains(_sensitiveValue)));
      } finally {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      }
    },
  );
}
