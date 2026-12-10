import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/stage096_internal_note_repository.dart';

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

class _Authorization implements Stage096InternalNoteAuthorizationPort {
  String actor = 'owner';
  Object session = Object();
  bool replaceSessionDuringRecordCheck = false;
  final Set<String> visibleAudiences = {'finance'};
  final Set<String> writableAudiences = {'finance'};
  bool exportAllowed = true;

  @override
  Object? get authenticatedSessionIdentity => session;

  @override
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) async {
    final current = actor;
    if (replaceSessionDuringRecordCheck) session = Object();
    return current;
  }

  @override
  Future<bool> mayViewInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
    required String operation,
  }) async =>
      visibleAudiences.contains(visibilityScopeId) &&
      (operation != 'note.export' || exportAllowed);

  @override
  Future<bool> mayWriteInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
  }) async => writableAudiences.contains(visibilityScopeId);

  @override
  Future<bool> mayManageInternalNote(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String visibilityScopeId,
    required String operation,
  }) async =>
      visibleAudiences.contains(visibilityScopeId) &&
      actorUserId == authorUserId;
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late _Authorization authorization;
  late Stage096InternalNoteRepository repository;
  var tick = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  Future<void> openStore() async {
    final path = '${directory.path}/internal-notes.sqlite';
    database = await databaseFactoryFfiNoIsolate.openDatabase(path);
    transactions = LocalStoreTransactionCoordinator(database, path);
    await Stage096InternalNoteRepository.createSchema(database);
    repository = Stage096InternalNoteRepository(
      transactions: transactions,
      authorization: authorization,
      clock: () => tick,
      idGenerator: () => 'internal-note-${nextId++}',
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio-s096-');
    authorization = _Authorization();
    tick = DateTime.utc(2026, 12, 6, 12);
    nextId = 0;
    await openStore();
  });

  tearDown(() async {
    await transactions.close();
    await directory.delete(recursive: true);
  });

  test(
    'audience authorization gates list, direct-ID edit and export',
    () async {
      final note = await repository.addNote(
        target: _target,
        visibilityScopeId: 'finance',
        body: 'Salary review',
      );
      authorization.visibleAudiences.clear(); // actor still reads the record
      await expectLater(
        repository.listNotes(target: _target, visibilityScopeId: 'finance'),
        throwsStateError,
      );
      await expectLater(
        repository.editNote(
          target: _target,
          noteId: note.noteId,
          body: 'Probe',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.audit(target: _target, noteId: note.noteId),
        throwsStateError,
      );
      authorization.visibleAudiences.add('finance');
      authorization.exportAllowed = false;
      await expectLater(
        repository.listNotesForExport(
          target: _target,
          visibilityScopeId: 'finance',
        ),
        throwsStateError,
      );
    },
  );

  test('session replacement during a repository read is denied', () async {
    await repository.addNote(
      target: _target,
      visibilityScopeId: 'finance',
      body: 'Confidential',
    );
    authorization.replaceSessionDuringRecordCheck = true;

    await expectLater(
      repository.listNotes(target: _target, visibilityScopeId: 'finance'),
      throwsStateError,
    );
  });

  test('delegated manager cannot edit another author by default', () async {
    final note = await repository.addNote(
      target: _target,
      visibilityScopeId: 'finance',
      body: 'Author owned',
    );
    authorization.actor = 'delegated-manager';

    await expectLater(
      repository.editNote(
        target: _target,
        noteId: note.noteId,
        body: 'Unauthorized change',
      ),
      throwsStateError,
    );
  });

  test(
    'scoped notes sanitize text, preserve audit and survive reopen',
    () async {
      final note = await repository.addNote(
        target: _target,
        visibilityScopeId: 'finance',
        body: '<script>alert(1)</script>\r\nKeep literal',
      );
      expect(note.body, '<script>alert(1)</script>\nKeep literal');
      tick = tick.add(const Duration(minutes: 1));
      await repository.editNote(
        target: _target,
        noteId: note.noteId,
        body: 'Revised literal',
      );
      tick = tick.add(const Duration(minutes: 1));
      await repository.deleteNote(target: _target, noteId: note.noteId);
      expect(
        (await repository.audit(
          target: _target,
          noteId: note.noteId,
        )).map((event) => event.action),
        ['CREATED', 'EDITED', 'DELETED'],
      );
      expect(
        (await repository.audit(
          target: _target,
          noteId: note.noteId,
        )).every((event) => event.actorUserId == 'owner'),
        isTrue,
      );
      expect(
        await repository.listNotes(
          target: _target,
          visibilityScopeId: 'finance',
        ),
        isEmpty,
      );
      await transactions.close();
      await openStore();
      expect(
        await repository.listNotes(
          target: _target,
          visibilityScopeId: 'finance',
        ),
        isEmpty,
      );
      expect(
        (await repository.audit(target: _target, noteId: note.noteId)).length,
        3,
      );
    },
  );

  test(
    'requires an explicit audience and denies unauthorized scope writes',
    () async {
      expect(
        () => repository.addNote(
          target: _target,
          visibilityScopeId: ' ',
          body: 'secret',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.addNote(
          target: _target,
          visibilityScopeId: 'legal',
          body: 'secret',
        ),
        throwsStateError,
      );
      expect(
        await repository.listNotes(
          target: _target,
          visibilityScopeId: 'finance',
        ),
        isEmpty,
      );
    },
  );
}
