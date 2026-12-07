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
    final validatedBytes = Uint8List.fromList(pdfBytes);
    _validatePdf(validatedBytes);
    final injectedPrinter = printer;
    Future<Uint8List> authorizedBytes() async {
      // The platform may request layout more than once, so authorization is
      // deliberately inside the callback that releases bytes to the printer.
      await authorizeBeforePrint?.call();
      return validatedBytes;
    }

    final result = injectedPrinter == null
        ? await Printing.layoutPdf(onLayout: (_) => authorizedBytes())
        : await injectedPrinter(authorizedBytes);
    return result == true;
  }

  Future<File> publish({
    required Uint8List pdfBytes,
    required File destination,
    Future<void> Function()? authorizeBeforePublish,
  }) async {
    final validatedBytes = Uint8List.fromList(pdfBytes);
    _validatePdf(validatedBytes);
    final targetPath = await _validateSafeDestination(destination);
    if (await FileSystemEntity.type(targetPath, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const Stage092PdfDestinationExists();
    }

    File? temporary;
    RandomAccessFile? handle;
    var ownsTemporary = false;
    var published = false;
    try {
      // FileMode.writeOnlyExclusive is the pinned dart:io exclusive-create
      // mode: it atomically fails if the candidate already exists. Retrying
      // collisions never opens, truncates, or adopts the existing file.
      for (var attempt = 0; attempt < 16; attempt++) {
        final candidate = File(_temporaryPath(targetPath));
        try {
          handle = await candidate.open(mode: FileMode.writeOnlyExclusive);
          temporary = candidate;
          ownsTemporary = true;
          break;
        } on FileSystemException {
          final candidateType = await FileSystemEntity.type(
            candidate.path,
            followLinks: false,
          );
          // Exclusive-create normally fails because the random name already
          // exists. Retry that collision; if no entry exists, preserve the
          // underlying I/O error rather than hiding a permission/device fault.
          if (candidateType == FileSystemEntityType.notFound || attempt == 15) {
            rethrow;
          }
        }
      }
      final stagedFile = temporary;
      final stagedHandle = handle;
      if (stagedFile == null || stagedHandle == null || !ownsTemporary) {
        throw const FileSystemException('Unable to create an exclusive PDF staging file.');
      }
      try {
        final writer = tempWriter;
        if (writer == null) {
          await stagedHandle.writeFrom(validatedBytes);
        } else {
          await writer(stagedHandle, validatedBytes);
        }
        await stagedHandle.flush();
      } finally {
        await stagedHandle.close();
      }
      final stagedBytes = await stagedFile.readAsBytes();
      if (stagedBytes.length != validatedBytes.length) {
        throw const FileSystemException('The staged PDF is incomplete.');
      }
      for (var i = 0; i < stagedBytes.length; i++) {
        if (stagedBytes[i] != validatedBytes[i]) {
          throw const FileSystemException('The staged PDF differs from its source.');
        }
      }

      // Authorization is checked after staging and immediately before the
      // atomic no-replace publication boundary.
      await _validateSafeDestination(destination);
      await authorizeBeforePublish?.call();
      try {
        await (publisher ?? _platformPublisher).call(stagedFile, File(targetPath));
      } on LocalReportCsvDestinationAlreadyExists {
        // Keep the public PDF API stable even when a competing writer creates
        // the destination after the earlier existence check.
        throw const Stage092PdfDestinationExists();
      }
      if (await stagedFile.exists() ||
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
      final stagedFile = temporary;
      if (!published && ownsTemporary && stagedFile != null && await stagedFile.exists()) {
        await stagedFile.delete();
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

  static Future<String> _validateSafeDestination(File destination) async {
    if (p.split(destination.path).contains('..')) {
      throw const FormatException('PDF destination cannot traverse parent folders.');
    }
    final targetPath = p.absolute(destination.path);
    if (p.extension(targetPath).toLowerCase() != '.pdf') {
      throw const FormatException('PDF destination must use the .pdf extension.');
    }
    final parentPath = p.dirname(targetPath);
    if (await FileSystemEntity.type(parentPath, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException('PDF destination folder is unavailable.', parentPath);
    }
    final canonicalParent = await Directory(parentPath).resolveSymbolicLinks();
    if (p.normalize(p.absolute(canonicalParent)) !=
        p.normalize(p.absolute(parentPath))) {
      throw const FormatException('PDF destination folders cannot contain links.');
    }
    return targetPath;
  }

  static String _temporaryPath(String targetPath) {
    final random = Random.secure();
    final nonce = List<int>.generate(4, (_) => random.nextInt(1 << 32))
        .map((part) => part.toRadixString(16).padLeft(8, '0'))
        .join();
    return p.join(
      p.dirname(targetPath),
      '.${p.basename(targetPath)}.${DateTime.now().microsecondsSinceEpoch}.$nonce.partial',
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
typedef Stage092PdfPrinter = Future<bool?> Function(
  Future<Uint8List> Function() provideAuthorizedPdfBytes,
);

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
