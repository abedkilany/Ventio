import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/platform/attachments/local_attachment_store.dart';

const _scope = AttachmentScope(
  workspaceId: 'workspace-1',
  applicationId: 'app-1',
  docTypeId: 'Asset',
  recordId: 'record-1',
  ownerId: 'owner-1',
);
const _other = AttachmentScope(
  workspaceId: 'workspace-1',
  applicationId: 'app-1',
  docTypeId: 'Asset',
  recordId: 'record-2',
  ownerId: 'owner-1',
);
const _otherOwner = AttachmentScope(
  workspaceId: 'workspace-1',
  applicationId: 'app-1',
  docTypeId: 'Asset',
  recordId: 'record-1',
  ownerId: 'owner-2',
);

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

Matcher _error(AttachmentError code) =>
    isA<AttachmentException>().having((error) => error.code, 'code', code);

void main() {
  late Directory temp;
  late Directory root;
  LocalAttachmentStore? store;
  var denied = <AttachmentAction>{};
  var failPolicy = false;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ventio_s015_');
    root = Directory(p.join(temp.path, 'attachments'));
    denied = {};
    failPolicy = false;
  });

  tearDown(() async {
    await store?.close();
    store = null;
    await temp.delete(recursive: true);
  });

  Future<LocalAttachmentStore> open({
    int maxFileBytes = 64,
    int maxTotalBytes = 128,
    AttachmentWriteProbe? probe,
  }) async {
    await store?.close();
    store = null;
    final opened = await LocalAttachmentStore.open(
      factory: databaseFactoryFfi,
      root: root,
      authorize: (action, scope) {
        if (failPolicy) throw StateError('Synthetic policy failure');
        return !denied.contains(action);
      },
      maxFileBytes: maxFileBytes,
      maxTotalBytes: maxTotalBytes,
      writeProbe: probe,
    );
    store = opened;
    return opened;
  }

  Future<AttachmentMetadata> upload(
    LocalAttachmentStore target, {
    AttachmentScope scope = _scope,
    String filename = 'note.txt',
    String contentType = 'text/plain',
    String text = 'attachment',
    Uint8List? bytes,
  }) => target.upload(
    scope: scope,
    filename: filename,
    contentType: contentType,
    bytes: bytes ?? _bytes(text),
  );

  Directory files() => Directory(p.join(root.path, 'files'));

  File blob(String id) => File(p.join(files().path, '$id.blob'));

  Future<List<String>> managedNames() async =>
      (await files().list(followLinks: false).toList())
          .map((entity) => p.basename(entity.path))
          .toList()
        ..sort();

  test('AC01: on-disk upload, metadata and SHA-256 survive reopen', () async {
    final first = await open();
    final original = _bytes('Ventio attachment');
    final saved = await upload(
      first,
      filename: 'Receipt 1.txt',
      bytes: original,
    );
    final expectedDigest = sha256.convert(original).toString();
    expect(saved.sha256Hex, expectedDigest);
    expect(saved.byteCount, original.length);
    expect(await managedNames(), ['${saved.id}.blob']);
    expect(await blob(saved.id).readAsBytes(), original);

    final reopened = await open();
    final content = await reopened.read(_scope, saved.id);
    expect(content.bytes, orderedEquals(original));
    expect(content.metadata.id, saved.id);
    expect(content.metadata.filename, 'Receipt 1.txt');
    expect(content.metadata.contentType, 'text/plain');
    expect(content.metadata.byteCount, original.length);
    expect(content.metadata.sha256Hex, expectedDigest);
    expect(content.metadata.scope.workspaceId, _scope.workspaceId);
    expect(content.metadata.scope.applicationId, _scope.applicationId);
    expect(content.metadata.scope.docTypeId, _scope.docTypeId);
    expect(content.metadata.scope.recordId, _scope.recordId);
    expect(content.metadata.scope.ownerId, _scope.ownerId);
    expect((await reopened.list(_scope)).single.id, saved.id);
  });

  test(
    'upgrades version-1 storage without losing existing attachments',
    () async {
      const id = '0123456789abcdef0123456789abcdef';
      final original = _bytes('legacy attachment');
      final legacyFiles = Directory(p.join(root.path, 'files'));
      await legacyFiles.create(recursive: true);
      await File(
        p.join(legacyFiles.path, '$id.blob'),
      ).writeAsBytes(original, flush: true);
      final legacy = await databaseFactoryFfi.openDatabase(
        p.join(root.path, 'attachments.sqlite3'),
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
            CREATE TABLE attachments (
              id TEXT PRIMARY KEY NOT NULL CHECK(length(id) = 32),
              workspace_id TEXT NOT NULL,
              application_id TEXT NOT NULL,
              doctype_id TEXT NOT NULL,
              record_id TEXT NOT NULL,
              owner_id TEXT NOT NULL,
              filename TEXT NOT NULL,
              content_type TEXT NOT NULL,
              byte_count INTEGER NOT NULL CHECK(byte_count > 0),
              sha256_hex TEXT NOT NULL CHECK(length(sha256_hex) = 64)
            )
          ''');
            await db.execute('''
            CREATE INDEX attachment_scope ON attachments(
              workspace_id, application_id, doctype_id, record_id, owner_id
            )
          ''');
          },
        ),
      );
      await legacy.insert('attachments', {
        'id': id,
        'workspace_id': _scope.workspaceId,
        'application_id': _scope.applicationId,
        'doctype_id': _scope.docTypeId,
        'record_id': _scope.recordId,
        'owner_id': _scope.ownerId,
        'filename': 'legacy.txt',
        'content_type': 'text/plain',
        'byte_count': original.length,
        'sha256_hex': sha256.convert(original).toString(),
      });
      await legacy.close();

      final migrated = await open();
      expect((await migrated.read(_scope, id)).bytes, orderedEquals(original));
      await migrated.prepareRecordDeletion(_scope);
      expect(
        await migrated.pendingRecordDeletions(
          workspaceId: _scope.workspaceId,
          ownerId: _scope.ownerId,
        ),
        hasLength(1),
      );
    },
  );

  test(
    'AC02: rejects traversal, reserved names and invalid Windows names',
    () async {
      final target = await open();
      for (final filename in [
        '../note.txt',
        r'..\note.txt',
        '/note.txt',
        r'C:\note.txt',
        'a/b.txt',
        'a:b.txt',
        'CON.txt',
        'aux.txt',
        'LPT1.txt',
        'COM9.txt',
        'note.txt.',
        'note.txt ',
        'a..b.txt',
        'note.txt\n',
        '.hidden.txt',
        'a?.txt',
        '',
      ]) {
        await expectLater(
          upload(target, filename: filename),
          throwsA(_error(AttachmentError.invalidName)),
          reason: filename,
        );
      }
      expect(await target.list(_scope), isEmpty);
      expect(await managedNames(), isEmpty);
    },
  );

  test(
    'AC02: rejects unsupported types and disguised executable bytes',
    () async {
      final target = await open(maxFileBytes: 256, maxTotalBytes: 512);
      await expectLater(
        upload(
          target,
          filename: 'program.exe',
          contentType: 'application/octet-stream',
        ),
        throwsA(_error(AttachmentError.unsupportedType)),
      );
      await expectLater(
        upload(target, filename: 'photo.png', contentType: 'text/plain'),
        throwsA(_error(AttachmentError.unsupportedType)),
      );
      for (final bytes in [
        Uint8List.fromList([77, 90, 0, 0, 0]),
        _bytes('MZ executable'),
        Uint8List.fromList([127, 69, 76, 70, 1]),
        _bytes('#!/bin/sh\nexit 0'),
        _bytes('@echo off\nexit'),
        Uint8List.fromList([0xff, 0xfe, 0x00]),
      ]) {
        await expectLater(
          upload(target, bytes: bytes),
          throwsA(_error(AttachmentError.invalidContent)),
        );
      }
      await expectLater(
        upload(target, filename: 'fake.pdf', contentType: 'application/pdf'),
        throwsA(_error(AttachmentError.invalidContent)),
      );
      await expectLater(
        upload(target, filename: 'fake.png', contentType: 'image/png'),
        throwsA(_error(AttachmentError.invalidContent)),
      );
      expect(await target.list(_scope), isEmpty);
      expect(await managedNames(), isEmpty);

      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a6LkAAAAASUVORK5CYII=',
      );
      final saved = await upload(
        target,
        filename: 'pixel.png',
        contentType: 'image/png',
        bytes: png,
      );
      expect((await target.read(_scope, saved.id)).bytes, orderedEquals(png));
    },
  );

  test(
    'AC02: per-file and aggregate quota include exact boundary and all scopes',
    () async {
      final target = await open(maxFileBytes: 8, maxTotalBytes: 12);
      await expectLater(
        upload(target, bytes: Uint8List(0)),
        throwsA(_error(AttachmentError.quotaExceeded)),
      );
      await expectLater(
        upload(target, text: '123456789'),
        throwsA(_error(AttachmentError.quotaExceeded)),
      );
      final one = await upload(target, text: '12345678');
      final two = await upload(target, scope: _other, text: '1234');
      await expectLater(
        upload(target, scope: _otherOwner, text: 'x'),
        throwsA(_error(AttachmentError.quotaExceeded)),
      );
      expect(await managedNames(), hasLength(2));
      await target.remove(_scope, one.id);
      final replacement = await upload(target, text: 'abcdefgh');
      expect((await target.read(_scope, replacement.id)).metadata.byteCount, 8);
      expect((await target.read(_other, two.id)).metadata.byteCount, 4);
    },
  );

  test(
    'AC02: concurrent upload cannot oversubscribe committed quota',
    () async {
      final target = await open(maxFileBytes: 8, maxTotalBytes: 12);
      Future<Object> attempt(AttachmentScope scope) async {
        try {
          return await upload(target, scope: scope, text: '12345678');
        } on AttachmentException catch (error) {
          return error;
        }
      }

      final results = await Future.wait([attempt(_scope), attempt(_other)]);
      expect(results.whereType<AttachmentMetadata>(), hasLength(1));
      expect(
        results.whereType<AttachmentException>().single.code,
        AttachmentError.quotaExceeded,
      );
      expect(await managedNames(), hasLength(1));
      final reopened = await open(maxFileBytes: 8, maxTotalBytes: 12);
      expect(
        (await reopened.list(_scope)).length +
            (await reopened.list(_other)).length,
        1,
      );
    },
  );

  test(
    'AC03: service authorization fails closed for every operation',
    () async {
      final target = await open();
      final saved = await upload(target);
      final destination = await Directory(p.join(temp.path, 'export')).create();

      denied = AttachmentAction.values.toSet();
      await expectLater(
        upload(target),
        throwsA(_error(AttachmentError.denied)),
      );
      await expectLater(
        target.list(_scope),
        throwsA(_error(AttachmentError.denied)),
      );
      await expectLater(
        target.read(_scope, saved.id),
        throwsA(_error(AttachmentError.denied)),
      );
      await expectLater(
        target.remove(_scope, saved.id),
        throwsA(_error(AttachmentError.denied)),
      );
      await expectLater(
        target.removeForRecord(_scope),
        throwsA(_error(AttachmentError.denied)),
      );
      await expectLater(
        target.export(scope: _scope, id: saved.id, destination: destination),
        throwsA(_error(AttachmentError.denied)),
      );
      expect(await destination.list().toList(), isEmpty);

      denied = {AttachmentAction.read};
      await expectLater(
        target.export(scope: _scope, id: saved.id, destination: destination),
        throwsA(_error(AttachmentError.denied)),
      );
      denied = {};
      failPolicy = true;
      await expectLater(
        target.read(_scope, saved.id),
        throwsA(_error(AttachmentError.denied)),
      );
      failPolicy = false;
      expect((await target.list(_scope)).single.id, saved.id);
      expect(await blob(saved.id).exists(), isTrue);
    },
  );

  test(
    'AC03: identical record IDs cannot cross owner or record scope',
    () async {
      final target = await open();
      final saved = await upload(target);
      for (final other in [_other, _otherOwner]) {
        expect(await target.list(other), isEmpty);
        await expectLater(
          target.read(other, saved.id),
          throwsA(_error(AttachmentError.notFound)),
        );
        await expectLater(
          target.remove(other, saved.id),
          throwsA(_error(AttachmentError.notFound)),
        );
        expect(await target.removeForRecord(other), 0);
      }
      await expectLater(
        target.read(_scope, '../note.txt'),
        throwsA(_error(AttachmentError.notFound)),
      );
      expect(await blob(saved.id).exists(), isTrue);
      expect((await target.list(_scope)).single.id, saved.id);
    },
  );

  for (final point in AttachmentWritePoint.values) {
    test('AC04: rollback and recovery after $point', () async {
      final first = await open();
      final saved = await upload(first);
      final target = await open(
        probe: (actual) {
          if (actual == point) {
            throw const AttachmentException(AttachmentError.storageFailure);
          }
        },
      );
      await expectLater(
        upload(target, text: 'interrupted'),
        throwsA(_error(AttachmentError.storageFailure)),
      );
      expect((await target.list(_scope)).single.id, saved.id);
      expect(await managedNames(), ['${saved.id}.blob']);
      final reopened = await open();
      expect(
        (await reopened.read(_scope, saved.id)).bytes,
        _bytes('attachment'),
      );
      expect(await reopened.reconcile(), 0);
      await upload(reopened, text: 'retry');
      expect(await reopened.list(_scope), hasLength(2));
    });
  }

  test(
    'AC04: real SQLite trigger abort rolls back published attachment',
    () async {
      final first = await open();
      final valid = await upload(first);
      await first.close();
      store = null;

      final db = await databaseFactoryFfi.openDatabase(
        p.join(root.path, 'attachments.sqlite3'),
      );
      try {
        await db.execute('''
        CREATE TRIGGER fail_attachment_insert
        BEFORE INSERT ON attachments
        BEGIN
          SELECT RAISE(ABORT, 'synthetic S015 failure');
        END
      ''');
      } finally {
        await db.close();
      }
      final target = await open();
      await expectLater(
        upload(target, text: 'will not commit'),
        throwsA(_error(AttachmentError.storageFailure)),
      );
      expect((await target.list(_scope)).single.id, valid.id);
      expect(await managedNames(), ['${valid.id}.blob']);
    },
  );

  test(
    'AC04: startup removes crash remnants but preserves valid and unknown files',
    () async {
      final target = await open();
      final saved = await upload(target);
      await target.close();
      store = null;

      final part = File(
        p.join(files().path, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.part'),
      );
      final orphan = File(
        p.join(files().path, 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.blob'),
      );
      final unrelated = File(p.join(files().path, 'unmanaged.txt'));
      await part.writeAsBytes(_bytes('partial'));
      await orphan.writeAsBytes(_bytes('not committed'));
      await unrelated.writeAsBytes(_bytes('preserve'));
      final reopened = await open();
      expect(await part.exists(), isFalse);
      expect(await orphan.exists(), isFalse);
      expect(await unrelated.exists(), isTrue);
      expect(await reopened.reconcile(), 0);
      expect(
        (await reopened.read(_scope, saved.id)).bytes,
        _bytes('attachment'),
      );
    },
  );

  test(
    'AC05: detects missing, truncated, expanded and modified files',
    () async {
      final target = await open();
      final missing = await upload(target, text: 'missing');
      final truncated = await upload(target, text: '123456');
      final expanded = await upload(target, text: 'abcdef');
      final tampered = await upload(target, text: 'original');
      await blob(missing.id).delete();
      await blob(truncated.id).writeAsBytes(_bytes('1'));
      await blob(expanded.id).writeAsBytes(_bytes('abcdefg'));
      await blob(tampered.id).writeAsBytes(_bytes('changed!'));
      final reopened = await open();
      await expectLater(
        reopened.read(_scope, missing.id),
        throwsA(_error(AttachmentError.missingBytes)),
      );
      for (final metadata in [truncated, expanded, tampered]) {
        await expectLater(
          reopened.read(_scope, metadata.id),
          throwsA(_error(AttachmentError.corruptBytes)),
        );
      }
      expect(await reopened.reconcile(), 0);
      expect(await reopened.list(_scope), hasLength(4));
      await reopened.remove(_scope, missing.id);
      expect(await reopened.list(_scope), hasLength(3));
    },
  );

  test('AC06: remove and record cascade are scoped and persistent', () async {
    final target = await open();
    final one = await upload(target);
    final two = await upload(target);
    final three = await upload(target);
    final other = await upload(target, scope: _other);
    await target.remove(_scope, one.id);
    expect(await blob(one.id).exists(), isFalse);
    await expectLater(
      target.read(_scope, one.id),
      throwsA(_error(AttachmentError.notFound)),
    );
    expect(await target.removeForRecord(_scope), 2);
    expect(await target.removeForRecord(_scope), 0);
    expect(await blob(two.id).exists(), isFalse);
    expect(await blob(three.id).exists(), isFalse);
    final reopened = await open();
    expect(await reopened.list(_scope), isEmpty);
    expect(await managedNames(), ['${other.id}.blob']);
    expect((await reopened.read(_other, other.id)).bytes, _bytes('attachment'));
  });

  test(
    'AC07: export is explicit, bounded and refuses overwrite/storage',
    () async {
      final target = await open();
      final saved = await upload(target, filename: 'Export.txt');
      final destination = await Directory(p.join(temp.path, 'export')).create();
      final exported = await target.export(
        scope: _scope,
        id: saved.id,
        destination: destination,
      );
      expect(
        exported.path,
        p.join(await destination.resolveSymbolicLinks(), 'Export.txt'),
      );
      expect(await exported.readAsBytes(), _bytes('attachment'));
      await exported.writeAsBytes(_bytes('do not overwrite'));
      await expectLater(
        target.export(scope: _scope, id: saved.id, destination: destination),
        throwsA(_error(AttachmentError.destinationExists)),
      );
      expect(await exported.readAsBytes(), _bytes('do not overwrite'));

      for (final unsafe in [
        root,
        files(),
        Directory(p.join(temp.path, 'missing')),
        Directory('relative-export'),
        Directory(r'\\example.invalid\share'),
      ]) {
        await expectLater(
          target.export(scope: _scope, id: saved.id, destination: unsafe),
          throwsA(_error(AttachmentError.unsafeDestination)),
        );
      }
      expect(await managedNames(), ['${saved.id}.blob']);
      expect((await target.read(_scope, saved.id)).bytes, _bytes('attachment'));
    },
  );
}
