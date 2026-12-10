import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_runtime/stage096_internal_notes_panel.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/stage096_internal_note_models.dart';

void main() {
  testWidgets('S096-LEAD01 inline editing saves without self-invalidating', (
    tester,
  ) async {
    final session = Object();
    var body = 'Original private note';
    var edits = 0;
    LocalInternalNote note() => LocalInternalNote(
      noteId: 'note-one',
      target: const LocalRecordCommentTarget(
        workspaceId: 'workspace-one',
        moduleId: 'example.assets',
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: RecordScope(
          organizationId: 'org-one',
          companyId: 'co-one',
          branchId: 'branch-one',
        ),
      ),
      visibilityScopeId: 'internal',
      authorUserId: 'owner',
      body: body,
      createdAtUtc: DateTime.utc(2026),
      updatedAtUtc: DateTime.utc(2026),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Stage096InternalNotesPanel(
              loadNotes: () async => [note()],
              addNote: (_) async {},
              editNote: (id, text) async {
                expect(id, 'note-one');
                edits++;
                body = text;
              },
              deleteNote: (_) async {},
              canManageNote: (_) => true,
              currentSession: () => session,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Edit internal note'));
    await tester.tap(find.byTooltip('Edit internal note'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('stage096-inline-editor')),
      'Updated private note',
    );
    await tester.ensureVisible(find.text('Save edit'));
    await tester.tap(find.text('Save edit'));
    await tester.pumpAndSettle();
    expect(edits, 1);
    expect(find.text('Updated private note'), findsOneWidget);
    expect(find.byKey(const ValueKey('stage096-inline-editor')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
