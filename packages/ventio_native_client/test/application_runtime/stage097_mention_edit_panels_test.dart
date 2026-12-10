import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_runtime/local_record_comments_panel.dart';
import 'package:ventio_native_client/src/application_runtime/stage096_internal_notes_panel.dart';
import 'package:ventio_native_client/src/application_runtime/stage097_mention_composer.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/stage096_internal_note_models.dart';

const _target = LocalRecordCommentTarget(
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

const _eligible = [
  Stage097MentionRecipient(userId: 'user-morgan', displayName: 'Morgan'),
  Stage097MentionRecipient(userId: 'user-alex', displayName: 'Alex'),
];

void main() {
  testWidgets(
    'comment edit seeds recipients, permits changes and drops stale IDs',
    (tester) async {
      final comment = LocalRecordComment(
        commentId: 'comment-one',
        target: _target,
        authorUserId: 'owner',
        body: 'A comment',
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
      );
      Set<String>? savedRecipients;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LocalRecordCommentsPanel(
                loadComments: () async => [comment],
                addComment: (_) async {},
                editComment: (_, _) async {},
                deleteComment: (_) async {},
                eligibleMentionRecipients: _eligible,
                loadMentionRecipientUserIds: (_) async => {
                  'user-morgan',
                  'disabled-user',
                },
                editCommentWithMentions: (_, _, recipients) async {
                  savedRecipients = recipients;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit comment'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('stage097-recipient-user-morgan')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('stage097-recipient-disabled-user')),
        findsNothing,
      );

      tester
          .widget<InputChip>(
            find.byKey(const ValueKey('stage097-recipient-user-morgan')),
          )
          .onDeleted!();
      await tester.pumpAndSettle();
      final recipientDropdown = find.descendant(
        of: find.byKey(const ValueKey('comments-edit-mention-composer')),
        matching: find.byType(DropdownButtonFormField<String>),
      );
      await tester.ensureVisible(recipientDropdown);
      await tester.tap(recipientDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alex').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('comments-edit-mention-composer')),
          matching: find.byKey(const ValueKey('stage097-add-recipient')),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('edit-comment-save-button')));
      await tester.pumpAndSettle();
      expect(savedRecipients, {'user-alex'});
    },
  );

  testWidgets('internal note edit seeds and sends stable mention IDs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = Object();
    final note = LocalInternalNote(
      noteId: 'note-one',
      target: _target,
      visibilityScopeId: 'internal',
      authorUserId: 'owner',
      body: 'Private note body',
      createdAtUtc: DateTime.utc(2026),
      updatedAtUtc: DateTime.utc(2026),
    );
    Set<String>? savedRecipients;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Stage096InternalNotesPanel(
              loadNotes: () async => [note],
              addNote: (_) async {},
              editNote: (_, _) async {},
              deleteNote: (_) async {},
              canManageNote: (_) => true,
              currentSession: () => session,
              eligibleMentionRecipients: _eligible,
              loadMentionRecipientUserIds: (_) async => {'user-morgan'},
              editNoteWithMentions: (_, body, recipients) async {
                expect(body, 'Private note body');
                savedRecipients = recipients;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit internal note'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('stage097-recipient-user-morgan')),
      findsOneWidget,
    );
    tester
        .widget<InputChip>(
          find.byKey(const ValueKey('stage097-recipient-user-morgan')),
        )
        .onDeleted!();
    await tester.pumpAndSettle();
    final recipientDropdown = find.descendant(
      of: find.byKey(const ValueKey('stage096-edit-composer-1')),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await tester.ensureVisible(recipientDropdown);
    final dropdownButton = find.descendant(
      of: recipientDropdown,
      matching: find.byType(DropdownButton<String>),
    );
    tester.widget<DropdownButton<String>>(dropdownButton).onChanged!(
      'user-alex',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('stage096-edit-composer-1')),
        matching: find.byKey(const ValueKey('stage097-add-recipient')),
      ),
    );
    await tester.ensureVisible(find.text('Save edit'));
    await tester.tap(find.text('Save edit'));
    await tester.pumpAndSettle();
    expect(savedRecipients, {'user-alex'});
    expect(find.text('Private note body'), findsOneWidget);
  });
}
