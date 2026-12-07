import 'dart:io';

import 'package:path/path.dart' as p;

/// Creates an isolated, uniquely allocated staging directory on the same
/// filesystem as the destination. The public Dart FileMode has no exclusive
/// open mode. Never open/truncate a candidate in the shared destination folder.
/// Final publication remains the caller's platform-specific no-replace move.
final class LocalReportStaging {
  LocalReportStaging._(this._directory, this.file);

  final Directory _directory;
  final File file;
  bool _ownsFile = false;

  static Future<LocalReportStaging> create(String targetPath) async {
    final directory = await Directory(p.dirname(targetPath))
        .createTemp('.ventio-report-');
    final staging = LocalReportStaging._(
      directory,
      File(p.join(directory.path, 'report.partial')),
    );
    try {
      await staging.file.create(exclusive: true);
      staging._ownsFile = true;
      return staging;
    } on Object {
      await staging.dispose();
      rethrow;
    }
  }

  Future<RandomAccessFile> openForWrite() async {
    if (!_ownsFile ||
        await FileSystemEntity.type(_directory.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        p.normalize(await _directory.resolveSymbolicLinks()) !=
            p.normalize(p.absolute(_directory.path))) {
      throw const FileSystemException('Report staging identity changed.');
    }
    return file.open(mode: FileMode.writeOnly);
  }

  Future<void> dispose() async {
    // Never recursively delete a staging directory or follow a substituted
    // directory link. Only the allocated temporary name may be removed.
    if (await FileSystemEntity.type(_directory.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        p.normalize(await _directory.resolveSymbolicLinks()) !=
            p.normalize(p.absolute(_directory.path))) {
      throw const FileSystemException('Report staging directory changed.');
    }
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (_ownsFile && type == FileSystemEntityType.file) {
      await file.delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw const FileSystemException('Report staging entry changed.');
    }
    await _directory.delete();
  }
}
