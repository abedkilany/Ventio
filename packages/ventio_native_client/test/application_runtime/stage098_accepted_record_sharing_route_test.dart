import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

import '../support/stage098_accepted_record_fixture.dart';

const _moduleId = 'com.example.s098_accepted_share_route';
const _scope = RecordScope(
  organizationId: 's098-route-org',
  companyId: 's098-route-company',
  branchId: 's098-route-branch',
);
const _ownerUsername = 's098-route-owner';
const _ownerPassword = 'S098-route-owner-password-2026!';
const _readerUsername = 's098-route-reader';
const _readerPassword = 'S098-route-reader-password-2026!';
const _acceptedValue = 'S098-owner-canonical-accepted-value';
const _routeSensitiveSentinel = 'S098-route-snapshot-sensitive-value';

Map<String, dynamic> _assetType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s098_accepted_share_route.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s098_accepted_share_route.asset.read',
    'create': 'extension.com_example_s098_accepted_share_route.asset.create',
    'update': 'extension.com_example_s098_accepted_share_route.asset.update',
    'delete': 'extension.com_example_s098_accepted_share_route.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey':
          'extension.com_example_s098_accepted_share_route.asset.name_field',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late DocTypeDefinition definition;
  late LocalExtensionRecord acceptedRecord;
  late LocalRecordSharingTarget shareTarget;
  late String readerId;
  late String grantId;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s098_accepted_share_route_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: true,
      clock: () => DateTime.utc(2026, 12, 7, 15),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S098 accepted sharing route workspace',
      ownerDisplayName: 'S098 Route Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S098 accepted sharing route asset',
      description: 'Authenticated same-workspace owner route fixture.',
    );
    await store.saveDocType(_assetType());
    await store.activate(_moduleId);
    definition = DocTypeDefinition.fromJson(_assetType());

    final reader = await store.createLocalUser(
      username: _readerUsername,
      displayName: 'S098 Route Reader',
      password: _readerPassword,
    );
    readerId = reader.userId;
    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 's098-accepted-route-record',
      values: const {'name': _acceptedValue},
    );
    final ownerSession = store.authenticatedLocalSession!;
    shareTarget = LocalRecordSharingTarget(
      workspaceId: ownerSession.workspaceId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    );
    final grant = await store.recordSharing.createGrant(
      target: shareTarget,
      recipientUserId: readerId,
      access: LocalRecordShareAccess.read,
    );
    grantId = grant.grantId;
    await seedLegacyAcceptedRecord(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      recordId: created.recordId,
      scope: _scope,
      commandId: 's098-accepted-route-receipt',
    );
    expect(
      await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      ),
      isNull,
    );
    // Model a route snapshot captured before the accepted-record local-read
    // boundary stopped returning accepted values to the owner UI.
    acceptedRecord = LocalExtensionRecord(
      recordId: created.recordId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      schemaVersion: created.schemaVersion,
      revision: created.revision,
      values: const {'name': _routeSensitiveSentinel},
      updatedAtUtc: created.updatedAtUtc,
      hostRevision: 1,
      authorityState: 'HOST_ACCEPTED',
      documentStatus: 1,
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final deadline = Stopwatch()..start();
    while (finder.evaluate().isEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsOneWidget);
  }

  // Route regression source; NOT_RUN. Host acceptance is simulated only by the
  // store's receipt boundary; no Host service or runtime acceptance is claimed.
  testWidgets(
    'owner can manage existing grants from accepted details without creating new shares',
    (tester) async {
      try {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ownerSession = store.authenticatedLocalSession!;
        expect(shareTarget.workspaceId, ownerSession.workspaceId);
        expect(shareTarget.moduleId, _moduleId);
        expect(shareTarget.docTypeName, 'Asset');
        expect(shareTarget.recordId, acceptedRecord.recordId);
        expect(shareTarget.scope.organizationId, _scope.organizationId);
        expect(shareTarget.scope.companyId, _scope.companyId);
        expect(shareTarget.scope.branchId, _scope.branchId);
        expect(acceptedRecord.authorityState, 'HOST_ACCEPTED');
        expect(acceptedRecord.values['name'], _routeSensitiveSentinel);
        expect(
          (await tester.runAsync(
            () => store.recordSharing.listActiveGrants(shareTarget),
          ))!.map((grant) => grant.grantId),
          [grantId],
        );

        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: DynamicRecordDetailsPage(
                store: store,
                moduleId: _moduleId,
                definition: definition,
                scope: _scope,
                record: acceptedRecord,
              ),
            ),
          );
        });
        await waitFor(tester, find.text('Local sharing cleanup'));
        await waitFor(tester, find.text('S098 Route Reader'));
        expect(find.byTooltip('Revoke local share'), findsOneWidget);
        expect(find.text(_routeSensitiveSentinel), findsNothing);
        expect(find.text(_acceptedValue), findsNothing);
        expect(
          find.byKey(const ValueKey('stage098-create-share')),
          findsNothing,
        );
        expect(find.text('Share record'), findsNothing);
        expect(find.text('Local user or role'), findsNothing);
        // Existing grant badge; creation controls must remain unavailable.
        expect(find.text('Read only'), findsOneWidget);
        expect(find.text('Expiry'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    },
  );

  testWidgets(
    'session change clears the accepted owner grant cleanup projection',
    (tester) async {
      try {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: DynamicRecordDetailsPage(
                store: store,
                moduleId: _moduleId,
                definition: definition,
                scope: _scope,
                record: acceptedRecord,
              ),
            ),
          );
        });
        await waitFor(tester, find.text('Local sharing cleanup'));
        await waitFor(tester, find.text('S098 Route Reader'));
        expect(find.byTooltip('Revoke local share'), findsOneWidget);

        store.signOutLocalOwner();
        await tester.pump();
        expect(find.text('S098 Route Reader'), findsNothing);
        expect(find.byTooltip('Revoke local share'), findsNothing);
        expect(find.text(_routeSensitiveSentinel), findsNothing);
        expect(find.text(_acceptedValue), findsNothing);
        expect(
          find.byKey(const ValueKey('stage098-create-share')),
          findsNothing,
        );
        expect(find.text('Share record'), findsNothing);
        expect(find.text('Local sharing cleanup'), findsNothing);

        expect(
          await tester.runAsync(
            () => store.internalAuthenticateLocalUser(
              username: _readerUsername,
              password: _readerPassword,
            ),
          ),
          isNotNull,
        );
        await tester.pump();
        final deadline = Stopwatch()..start();
        while (find.byType(CircularProgressIndicator).evaluate().isNotEmpty &&
            deadline.elapsed < const Duration(seconds: 8)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }

        expect(
          find.text('The record could not be saved. Try again.'),
          findsWidgets,
        );
        expect(find.text('Local sharing'), findsNothing);
        expect(find.text('Local sharing cleanup'), findsNothing);
        expect(find.text('S098 Route Reader'), findsNothing);
        expect(find.byTooltip('Revoke local share'), findsNothing);
        expect(find.text(_routeSensitiveSentinel), findsNothing);
        expect(find.text(_acceptedValue), findsNothing);
        expect(
          find.byKey(const ValueKey('stage098-create-share')),
          findsNothing,
        );
        expect(find.text('Share record'), findsNothing);
        expect(find.text('Local user or role'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    },
  );
}
