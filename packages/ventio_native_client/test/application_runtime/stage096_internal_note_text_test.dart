import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_runtime/stage096_internal_note_text.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/stage096_internal_note_models.dart';

void main() {
  testWidgets('renders markup characters as inert text', (tester) async {
    const body = '<img src=x onerror=alert(1)> internal';
    final note = LocalInternalNote(
      noteId: 'note-one',
      target: LocalRecordCommentTarget(
        workspaceId: 'workspace-one',
        moduleId: 'assets',
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: RecordScope(
          organizationId: 'org',
          companyId: 'company',
          branchId: 'branch',
        ),
      ),
      visibilityScopeId: 'finance',
      authorUserId: 'manager',
      body: body,
      createdAtUtc: DateTime.utc(2026),
      updatedAtUtc: DateTime.utc(2026),
    );
    await tester.pumpWidget(
      MaterialApp(home: Stage096InternalNoteText(note: note)),
    );
    expect(find.text(body), findsOneWidget);
    expect(find.byType(RichText), findsOneWidget);
  });
}
