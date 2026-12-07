import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';

import 'stage089_report_csv_export_service.dart';

/// Raised when the destination already exists. PDF publication never replaces
/// a file selected by the user or created by another process in the meantime.
class Stage092PdfDestinationExists implements Exception {
  const Stage092PdfDestinationExists();

  @override
  String toString() => 'PDF destination already exists.';
}

/// Publishes a complete locally rendered PDF without exposing a partial file.
/// Authorization and rendering stay with the caller; this service accepts
/// bytes only and does not load records, templates, fonts, or external data.
class Stage092PdfFileService {
  const Stage092PdfFileService({
    this.publisher,
    this.tempWriter,
    this.printer,
  });

  static const int maximumPdfBytes = 10 * 1024 * 1024;

  final Stage092PdfFilePublisher? publisher;
  final Stage092PdfTempWriter? tempWriter;
  final Stage092PdfPrinter? printer;

  /// Opens the platform print dialog only when explicitly called by the user
  /// flow. A cancelled or declined dialog is reported as `false`.
  Future<bool> printPdf({
    required Uint8List pdfBytes,
    Future<void> Function()? authorizeBeforePrint,
  }) async {
    _validatePdf(pdfBytes);
    await authorizeBeforePrint?.call();
    final injectedPrinter = printer;
    final result = injectedPrinter == null
        ? await Printing.layoutPdf(onLayout: (_) async => pdfBytes)
        : await injectedPrinter(pdfBytes);
    return result == true;
  }

  Future<File> publish({
    required Uint8List pdfBytes,
    required File destination,
    Future<void> Function()? authorizeBeforePublish,
  }) async {
    _validatePdf(pdfBytes);
    final targetPath = p.absolute(destination.path);
    if (p.extension(targetPath).toLowerCase() != '.pdf') {
      throw const FormatException('PDF destination must use the .pdf extension.');
    }
    final parentPath = p.dirname(targetPath);
    if (await FileSystemEntity.type(parentPath, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException('PDF destination folder is unavailable.', parentPath);
    }
    if (await FileSystemEntity.type(targetPath, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const Stage092PdfDestinationExists();
    }

    final temporary = File(_temporaryPath(targetPath));
    var ownsTemporary = false;
    var published = false;
    try {
      final handle = await temporary.open(mode: FileMode.writeOnlyExclusive);
      ownsTemporary = true;
      try {
        final writer = tempWriter;
        if (writer == null) {
          await handle.writeFrom(pdfBytes);
        } else {
          await writer(handle, pdfBytes);
        }
        await handle.flush();
      } finally {
        await handle.close();
      }
      final stagedBytes = await temporary.readAsBytes();
      if (stagedBytes.length != pdfBytes.length) {
        throw const FileSystemException('The staged PDF is incomplete.');
      }
      for (var i = 0; i < stagedBytes.length; i++) {
        if (stagedBytes[i] != pdfBytes[i]) {
          throw const FileSystemException('The staged PDF differs from its source.');
        }
      }

      // Authorization is checked after staging and immediately before the
      // atomic no-replace publication boundary.
      await authorizeBeforePublish?.call();
      try {
        await (publisher ?? _platformPublisher).call(temporary, File(targetPath));
      } on LocalReportCsvDestinationAlreadyExists {
        // Keep the public PDF API stable even when a competing writer creates
        // the destination after the earlier existence check.
        throw const Stage092PdfDestinationExists();
      }
      if (await temporary.exists() ||
          await FileSystemEntity.type(targetPath, followLinks: false) !=
              FileSystemEntityType.file) {
        throw FileSystemException(
          'The publisher did not publish the complete PDF.',
          targetPath,
        );
      }
      published = true;
      return File(targetPath);
    } finally {
      if (!published && ownsTemporary && await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  static void _validatePdf(Uint8List bytes) {
    const signature = [0x25, 0x50, 0x44, 0x46, 0x2d]; // %PDF-
    if (bytes.length < 32 || bytes.length > maximumPdfBytes) {
      throw const FormatException(
        'PDF bytes are invalid or exceed the size limit.',
      );
    }
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) {
        throw const FormatException('PDF bytes do not have a PDF signature.');
      }
    }
    final validVersion =
        (bytes[5] == 0x31 &&
            bytes[6] == 0x2e &&
            bytes[7] >= 0x30 &&
            bytes[7] <= 0x37) ||
        (bytes[5] == 0x32 && bytes[6] == 0x2e && bytes[7] == 0x30);
    final xrefIndex = _lastIndexOfSequence(
      bytes,
      const [0x73, 0x74, 0x61, 0x72, 0x74, 0x78, 0x72, 0x65, 0x66],
    );
    final eofIndex = _lastIndexOfSequence(
      bytes,
      const [0x25, 0x25, 0x45, 0x4f, 0x46],
    );
    if (!validVersion ||
        xrefIndex < 0 ||
        eofIndex <= xrefIndex ||
        bytes.length - eofIndex > 1024) {
      throw const FormatException(
        'PDF bytes are incomplete or have an invalid version.',
      );
    }
  }

  static int _lastIndexOfSequence(Uint8List bytes, List<int> sequence) {
    for (var start = bytes.length - sequence.length; start >= 0; start--) {
      var matches = true;
      for (var offset = 0; offset < sequence.length; offset++) {
        if (bytes[start + offset] != sequence[offset]) {
          matches = false;
          break;
        }
      }
      if (matches) return start;
    }
    return -1;
  }

  static String _temporaryPath(String targetPath) {
    final random = Random.secure();
    return p.join(
      p.dirname(targetPath),
      '.${p.basename(targetPath)}.${DateTime.now().microsecondsSinceEpoch}.${random.nextInt(1 << 32)}.partial',
    );
  }
}

typedef Stage092PdfTempWriter = Future<void> Function(
  RandomAccessFile temporaryFile,
  Uint8List bytes,
);
typedef Stage092PdfFilePublisher = Future<void> Function(
  File source,
  File destination,
);
typedef Stage092PdfPrinter = Future<bool?> Function(Uint8List pdfBytes);

Future<void> _platformPublisher(File source, File destination) async {
  if (Platform.isWindows) {
    await const WindowsNoReplaceReportCsvPublisher().publish(source, destination);
    return;
  }
  if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid || Platform.isIOS) {
    await const PosixNoReplaceReportCsvPublisher().publish(source, destination);
    return;
  }
  throw UnsupportedError('Atomic PDF publication is unavailable here.');
}
