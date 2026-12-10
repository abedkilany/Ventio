import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Isolated staging for atomic, no-replace report publication.
///
/// The unpredictable marker detects ordinary directory replacement even when
/// the replacement occupies the same canonical path. Dart's path-based APIs
/// cannot pin a directory handle against an adversary racing each operation.
final class LocalReportStaging {
  LocalReportStaging._(this._directory, this.file, this._marker, this._token);

  final Directory _directory;
  final File file;
  final File _marker;
  final String _token;
  String? _resolvedDirectoryPath;
  bool _ownsMarker = false;
  bool _ownsFile = false;

  static Future<bool> sameDirectoryIdentity(String left, String right) =>
      FileSystemEntity.identical(left, right);

  static Future<LocalReportStaging> create(String targetPath) async {
    final directory = await Directory(
      p.dirname(targetPath),
    ).createTemp('.ventio-report-');
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final staging = LocalReportStaging._(
      directory,
      File(p.join(directory.path, 'report.partial')),
      File(p.join(directory.path, '.owner-$token')),
      token,
    );
    try {
      staging._resolvedDirectoryPath = await directory.resolveSymbolicLinks();
      await staging._marker.create(exclusive: true);
      await staging._marker.writeAsString(token, flush: true);
      staging._ownsMarker = true;
      await staging._requireOwnedDirectory();
      await staging.file.create(exclusive: true);
      staging._ownsFile = true;
      return staging;
    } on Object {
      if (staging._ownsMarker) {
        try {
          await staging.dispose();
        } on Object {
          // Preserve the original error; never clean an unverified directory.
        }
      }
      rethrow;
    }
  }

  Future<void> _requireOwnedDirectory() async {
    if (!_ownsMarker ||
        _resolvedDirectoryPath == null ||
        await FileSystemEntity.type(_directory.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        !await sameDirectoryIdentity(
          _directory.path,
          _resolvedDirectoryPath!,
        ) ||
        await FileSystemEntity.type(_marker.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _marker.length() != _token.length ||
        await _marker.readAsString() != _token) {
      throw const FileSystemException('Report staging directory changed.');
    }
  }

  /// Revalidate after flushing and immediately before native publication.
  Future<void> validateForPublish() async {
    await _requireOwnedDirectory();
    if (!_ownsFile ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FileSystemException('Report staging entry changed.');
    }
  }

  Future<RandomAccessFile> openForWrite() async {
    await validateForPublish();
    return file.open(mode: FileMode.writeOnly);
  }

  Future<void> dispose() async {
    // Never recursively delete or touch entries in a replacement directory.
    await _requireOwnedDirectory();
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (_ownsFile && type == FileSystemEntityType.file) {
      await file.delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw const FileSystemException('Report staging entry changed.');
    }
    await _requireOwnedDirectory();
    await _marker.delete();
    _ownsMarker = false;
    await _directory.delete();
  }
}
