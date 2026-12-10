import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_runtime/stage098_record_sharing_panel.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

const _target = LocalRecordSharingTarget(
  workspaceId: 'workspace-one',
  moduleId: 'example.assets',
  docTypeName: 'Asset',
  recordId: 'asset-one',
  scope: RecordScope(
    organizationId: 'org-one',
    companyId: 'company-one',
    branchId: 'branch-one',
  ),
);

void main() {
  testWidgets(
    'uses curated local user/role choices and submits read-only expiry',
    (tester) async {
      Stage098ShareRecipientChoice? selected;
      LocalRecordShareAccess? access;
      DateTime? expiry;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stage098RecordSharingPanel(
              eligibleRecipients: const [
                Stage098ShareRecipientChoice(
                  kind: LocalRecordShareRecipientKind.role,
                  id: 'role-reviewers',
                  label: 'Reviewers',
                ),
              ],
              grants: const [],
              recipientLabels: const {},
              canManage: true,
              createGrant: (recipient, right, expiresAtUtc) async {
                selected = recipient;
                access = right;
                expiry = expiresAtUtc;
              },
              revokeGrant: (_) async {},
              refreshGrants: () async {},
            ),
          ),
        ),
      );

      await tester.tap(
        find.byType(DropdownButtonFormField<Stage098ShareRecipientChoice>),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reviewers').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 days').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stage098-create-share')));
      await tester.pumpAndSettle();

      expect(selected?.kind, LocalRecordShareRecipientKind.role);
      expect(selected?.id, 'role-reviewers');
      expect(access, LocalRecordShareAccess.read);
      expect(expiry, isNotNull);
      expect(expiry!.isAfter(DateTime.now().toUtc()), isTrue);
    },
  );

  testWidgets('revoke control carries the exact active grant identity', (
    tester,
  ) async {
    String? revokedId;
    final grant = LocalRecordSharingGrant(
      grantId: 'grant-one',
      target: _target,
      grantorUserId: 'owner',
      recipientKind: LocalRecordShareRecipientKind.user,
      recipientId: 'user-one',
      access: LocalRecordShareAccess.write,
      createdAtUtc: DateTime.utc(2026, 12, 7),
      updatedAtUtc: DateTime.utc(2026, 12, 7),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage098RecordSharingPanel(
            eligibleRecipients: const [],
            grants: [grant],
            recipientLabels: const {'user:user-one': 'Morgan'},
            canManage: true,
            createGrant: (_, _, _) async {},
            revokeGrant: (grantId) async => revokedId = grantId,
            refreshGrants: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Revoke local share'));
    await tester.pumpAndSettle();
    expect(revokedId, 'grant-one');
  });

  testWidgets(
    'management-only panel lists and revokes without creation controls',
    (tester) async {
      String? revokedId;
      var createCalls = 0;
      final grant = LocalRecordSharingGrant(
        grantId: 'accepted-grant',
        target: _target,
        grantorUserId: 'owner',
        recipientKind: LocalRecordShareRecipientKind.user,
        recipientId: 'user-one',
        access: LocalRecordShareAccess.write,
        createdAtUtc: DateTime.now().toUtc(),
        updatedAtUtc: DateTime.now().toUtc(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stage098RecordSharingPanel(
              eligibleRecipients: const [
                Stage098ShareRecipientChoice(
                  kind: LocalRecordShareRecipientKind.user,
                  id: 'user-two',
                  label: 'Another user',
                ),
              ],
              grants: [grant],
              recipientLabels: const {'user:user-one': 'Morgan'},
              canManage: true,
              allowCreate: false,
              createGrant: (_, _, _) async {
                createCalls += 1;
              },
              revokeGrant: (grantId) async => revokedId = grantId,
              refreshGrants: () async {},
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('stage098-grant-accepted-grant')),
        findsOneWidget,
      );
      expect(find.text('Morgan'), findsOneWidget);
      expect(find.byKey(const ValueKey('stage098-create-share')), findsNothing);
      expect(
        find.byType(DropdownButtonFormField<Stage098ShareRecipientChoice>),
        findsNothing,
      );
      expect(
        find.byType(DropdownButtonFormField<LocalRecordShareAccess>),
        findsNothing,
      );
      expect(find.byType(DropdownButtonFormField<int?>), findsNothing);

      await tester.tap(find.byTooltip('Revoke local share'));
      await tester.pumpAndSettle();
      expect(revokedId, 'accepted-grant');
      expect(createCalls, 0);
    },
  );
}
