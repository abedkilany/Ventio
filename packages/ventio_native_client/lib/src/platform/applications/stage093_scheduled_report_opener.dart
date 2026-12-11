import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Opens a store-validated scheduled report or its containing folder through
/// the Windows shell. The caller must authorize and constrain [filePath].
Future<void> openScheduledReportOutputPath(
  String filePath, {
  required bool revealInFolder,
  required bool Function() isStillAuthorized,
}) async {
  if (!Platform.isWindows ||
      !RegExp(r'^scheduled-[a-f0-9]{64}\.(csv|pdf)$').hasMatch(
        File(filePath).uri.pathSegments.last,
      ) ||
      await FileSystemEntity.type(filePath, followLinks: false) !=
          FileSystemEntityType.file ||
      !isStillAuthorized()) {
    throw const FileSystemException('Scheduled output is unavailable.');
  }

  final target = revealInFolder ? File(filePath).parent.path : filePath;
  using((arena) {
    final result = ShellExecute(
      HWND(nullptr),
      PCWSTR('open'.toNativeUtf16(allocator: arena)),
      PCWSTR(target.toNativeUtf16(allocator: arena)),
      PCWSTR(nullptr),
      PCWSTR(nullptr),
      SW_SHOWNORMAL,
    );
    if (result.address <= 32) {
      throw const FileSystemException('Scheduled output could not be opened.');
    }
  });
}
