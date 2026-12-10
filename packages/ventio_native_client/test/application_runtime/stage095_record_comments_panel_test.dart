import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_runtime/local_record_comments_panel.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/local_record_comment_repository.dart';

const _target = LocalRecordCommentTarget(
  workspaceId: 'workspace-ui',
  moduleId: 'example.assets',
  docTypeName: 'Asset',
  recordId: 'asset-ui',
  scope: RecordScope(
    organizationId: 'org-one',
    companyId: 'company-one',
    branchId: 'branch-one',
  ),
);

class _Authorization implements LocalRecordCommentAuthorizationPort {
  final Object _session = Object();

  @override
  Object? get authenticatedSessionIdentity => _session;

  @override
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) async => 'member-one';

  @override
  Future<bool> mayManageComment(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String operation,
  }) async => actorUserId == authorUserId;
}

void main() {
  sqfliteFfiInit();
  testWidgets('renders hostile markup literally after create and edit', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('ventio-s095-ui-'),
    ))!;
    final path = '${directory.path}/comments.sqlite';
    final database = (await tester.runAsync(() async {
      final database = await databaseFactoryFfiNoIsolate.openDatabase(path);
      await LocalRecordCommentRepository.createSchema(database);
      return database;
    }))!;
    final transactions = LocalStoreTransactionCoordinator(database, path);
    var nextId = 0;
    final repository = LocalRecordCommentRepository(
      transactions: transactions,
      authorization: _Authorization(),
      idGenerator: () => 'ui-comment-${nextId++}',
    );
    var shownTarget = _target;
    addTearDown(
      () => tester.runAsync(() async {
        await transactions.close();
        await directory.delete(recursive: true);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                LocalRecordCommentsPanel(
                  key: ValueKey<String>(
                    '${shownTarget.workspaceId}:${shownTarget.moduleId}:${shownTarget.docTypeName}:${shownTarget.recordId}:${shownTarget.scope.organizationId}:${shownTarget.scope.companyId}:${shownTarget.scope.branchId}',
                  ),
                  loadComments: () => repository.listComments(shownTarget),
                  addComment: (body) async {
                    await repository.addComment(
                      target: shownTarget,
                      body: body,
                    );
                  },
                  editComment: (commentId, body) async {
                    await repository.editComment(
                      target: shownTarget,
                      commentId: commentId,
                      body: body,
                    );
                  },
                  deleteComment: (commentId) => repository.deleteComment(
                    target: shownTarget,
                    commentId: commentId,
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    shownTarget = LocalRecordCommentTarget(
                      workspaceId: _target.workspaceId,
                      moduleId: 'example.other',
                      docTypeName: _target.docTypeName,
                      recordId: _target.recordId,
                      scope: _target.scope,
                    );
                  }),
                  child: const Text('Switch record context'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const hostileBody =
        '<script>alert("run")</script><img src=x onerror="alert(1)">';
    await tester.enterText(find.byType(TextField).first, hostileBody);
    await tester.tap(find.text('Add comment'));
    await tester.pumpAndSettle();

    const renderedBodyKey = ValueKey<String>('body-ui-comment-0');
    expect(find.text(hostileBody), findsOneWidget);
    final renderedBody = tester.widget<Text>(find.byKey(renderedBodyKey));
    expect(renderedBody.data, hostileBody);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('member-one'), findsOneWidget);

    const editedHostileBody =
        '<script>edited()</script><svg onload="alert(2)"></svg>';
    await tester.tap(find.byTooltip('Edit comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, editedHostileBody);
    await tester.tap(find.byKey(const ValueKey('edit-comment-save-button')));
    await tester.pumpAndSettle();
    expect(find.text(editedHostileBody), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(renderedBodyKey)).data,
      editedHostileBody,
    );
    expect(find.byType(Image), findsNothing);

    await tester.tap(find.text('Switch record context'));
    await tester.pumpAndSettle();
    expect(find.text(hostileBody), findsNothing);
    expect(find.text(editedHostileBody), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('panel enforces the UTF-8 byte limit before dispatch', (
    tester,
  ) async {
    var addCalls = 0;
    String? submittedBody;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async => const [],
            addComment: (body) async {
              addCalls++;
              submittedBody = body;
            },
            editComment: (_, _) => Future<void>.value(),
            deleteComment: (_) => Future<void>.value(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final textField = find.byType(TextField).first;
    final addButton = find.byKey(const ValueKey('add-record-comment-button'));
    final byteLimit = LocalRecordCommentRepository.maxBodyUtf8Bytes;
    final atByteLimit = List.filled(byteLimit ~/ 2, 'é').join();
    await tester.enterText(textField, atByteLimit);
    expect(
      find.byKey(const ValueKey('comments-body-limit-error')),
      findsNothing,
    );
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(addCalls, 1);
    expect(submittedBody, atByteLimit);

    final overByteLimit = List.filled(byteLimit ~/ 2 + 1, 'é').join();
    await tester.enterText(textField, overByteLimit);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('comments-body-limit-error')),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(addButton).onPressed, isNull);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(addCalls, 1);
  });

  testWidgets(
    'clears cached comments while covered and reauthorizes on return',
    (tester) async {
      final comment = LocalRecordComment(
        commentId: 'route-comment',
        target: _target,
        authorUserId: 'member-one',
        body: 'Visible before route change',
        createdAtUtc: DateTime.utc(2026, 12, 6),
        updatedAtUtc: DateTime.utc(2026, 12, 6),
      );
      var mayRead = true;
      var loadCount = 0;
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: Column(
              children: [
                LocalRecordCommentsPanel(
                  loadComments: () async {
                    loadCount++;
                    if (!mayRead) throw StateError('permission revoked');
                    return [comment];
                  },
                  addComment: (_) async {},
                  editComment: (_, _) async {},
                  deleteComment: (_) async {},
                ),
                TextButton(
                  onPressed: () {
                    mayRead = false;
                    navigatorKey.currentState!.push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('Settings')),
                      ),
                    );
                  },
                  child: const Text('Open settings'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Visible before route change'), findsOneWidget);

      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(loadCount, 2);
      expect(find.text('Visible before route change'), findsNothing);
      expect(find.byKey(const ValueKey('comments-error')), findsOneWidget);
    },
  );

  testWidgets('panel enforces the UTF-8 byte limit before edit dispatch', (
    tester,
  ) async {
    final comment = LocalRecordComment(
      commentId: 'ui-comment-edit-limit',
      target: _target,
      authorUserId: 'member-one',
      body: 'Original comment',
      createdAtUtc: DateTime.utc(2026, 12, 6),
      updatedAtUtc: DateTime.utc(2026, 12, 6),
    );
    var editCalls = 0;
    String? submittedBody;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async => [comment],
            addComment: (_) => Future<void>.value(),
            editComment: (commentId, body) async {
              editCalls++;
              submittedBody = body;
            },
            deleteComment: (_) => Future<void>.value(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final byteLimit = LocalRecordCommentRepository.maxBodyUtf8Bytes;
    final atByteLimit = List.filled(byteLimit ~/ 2, 'é').join();
    await tester.tap(find.byTooltip('Edit comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, atByteLimit);
    expect(
      find.byKey(const ValueKey('comments-edit-body-limit-error')),
      findsNothing,
    );
    final saveButton = find.byKey(const ValueKey('edit-comment-save-button'));
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(editCalls, 1);
    expect(submittedBody, atByteLimit);

    final overByteLimit = List.filled(byteLimit ~/ 2 + 1, 'é').join();
    await tester.tap(find.byTooltip('Edit comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, overByteLimit);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('comments-edit-body-limit-error')),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(editCalls, 1);
  });

  testWidgets('panel shows a generic error when comments are inaccessible', (
    tester,
  ) async {
    var addCalls = 0;
    var editCalls = 0;
    var deleteCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async =>
                throw StateError('private record authorization details'),
            addComment: (_) async {
              addCalls++;
            },
            editComment: (_, _) async {
              editCalls++;
            },
            deleteComment: (_) async {
              deleteCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('comments-error')), findsOneWidget);
    expect(
      find.text('Comments are unavailable for this record.'),
      findsOneWidget,
    );
    expect(find.textContaining('private record'), findsNothing);
    expect(find.byTooltip('Edit comment'), findsNothing);
    expect(find.byTooltip('Delete comment'), findsNothing);
    expect(addCalls, 0);
    expect(editCalls, 0);
    expect(deleteCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('edit denial shows generic feedback and keeps plain text', (
    tester,
  ) async {
    const body = '<script>private markup</script>';
    final comment = LocalRecordComment(
      commentId: 'ui-comment-edit-denied',
      target: _target,
      authorUserId: 'member-one',
      body: body,
      createdAtUtc: DateTime.utc(2026, 12, 6),
      updatedAtUtc: DateTime.utc(2026, 12, 6),
    );
    var addCalls = 0;
    var editCalls = 0;
    var deleteCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async => [comment],
            addComment: (_) async {
              addCalls++;
            },
            editComment: (_, _) async {
              editCalls++;
              throw StateError('private edit denial details');
            },
            deleteComment: (_) async {
              deleteCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(body), findsOneWidget);
    expect(
      find.byKey(const ValueKey('body-ui-comment-edit-denied')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Edit comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Changed body');
    await tester.tap(find.byKey(const ValueKey('edit-comment-save-button')));
    await tester.pumpAndSettle();

    expect(find.text('Comment could not be edited.'), findsOneWidget);
    expect(find.textContaining('private edit denial'), findsNothing);
    expect(find.text(body), findsOneWidget);
    expect(addCalls, 0);
    expect(editCalls, 1);
    expect(deleteCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('delete denial shows generic feedback and keeps plain text', (
    tester,
  ) async {
    const body = '<b>plain comment text</b>';
    final comment = LocalRecordComment(
      commentId: 'ui-comment-delete-denied',
      target: _target,
      authorUserId: 'member-one',
      body: body,
      createdAtUtc: DateTime.utc(2026, 12, 6),
      updatedAtUtc: DateTime.utc(2026, 12, 6),
    );
    var addCalls = 0;
    var editCalls = 0;
    var deleteCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async => [comment],
            addComment: (_) async {
              addCalls++;
            },
            editComment: (_, _) async {
              editCalls++;
            },
            deleteComment: (_) async {
              deleteCalls++;
              throw StateError('private delete denial details');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(body), findsOneWidget);
    await tester.tap(find.byTooltip('Delete comment'));
    await tester.pumpAndSettle();

    expect(find.text('Comment could not be deleted.'), findsOneWidget);
    expect(find.textContaining('private delete denial'), findsNothing);
    expect(find.text(body), findsOneWidget);
    expect(addCalls, 0);
    expect(editCalls, 0);
    expect(deleteCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('add denial keeps the plain-text draft without retrying', (
    tester,
  ) async {
    const draft = '<b>unsaved note</b>';
    var addCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalRecordCommentsPanel(
            loadComments: () async => const [],
            addComment: (_) async {
              addCalls++;
              throw StateError('private add denial details');
            },
            editComment: (_, _) => Future<void>.value(),
            deleteComment: (_) => Future<void>.value(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bodyField = find.byType(TextField).first;
    await tester.enterText(bodyField, draft);
    await tester.tap(find.byKey(const ValueKey('add-record-comment-button')));
    await tester.pumpAndSettle();

    expect(find.text('Comment could not be saved.'), findsOneWidget);
    expect(find.textContaining('private add denial'), findsNothing);
    expect(tester.widget<TextField>(bodyField).controller!.text, draft);
    expect(addCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
