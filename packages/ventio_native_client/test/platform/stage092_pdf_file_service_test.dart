import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/platform/applications/stage089_report_csv_export_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage092_pdf_file_service.dart';

Uint8List _pdfBytes() => Uint8List.fromList(
  '%PDF-1.7\n1 0 obj\n<<>>\nendobj\nstartxref\n0\n%%EOF\n'.codeUnits,
);

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio-stage092-');
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('publishes a complete PDF to a new local destination', () async {
    File? observedSource;
    var printInvoked = false;
    final service = Stage092PdfFileService(
      printer: (_) async {
        printInvoked = true;
        return true;
      },
      publisher: (source, destination) async {
        observedSource = source;
        expect(await source.readAsBytes(), _pdfBytes());
        await source.rename(destination.path);
      },
    );
    final destination = File('${directory.path}/receipt.pdf');

    final published = await service.publish(
      pdfBytes: _pdfBytes(),
      destination: destination,
    );

    expect(published.path, destination.path);
    expect(await published.readAsBytes(), _pdfBytes());
    expect(await observedSource!.exists(), isFalse);
    expect(printInvoked, isFalse);
  });

  test('explicit print returns false when the user cancels', () async {
    Uint8List? receivedBytes;
    final service = Stage092PdfFileService(
      printer: (provideBytes) async {
        receivedBytes = await provideBytes();
        return null;
      },
    );
    final bytes = _pdfBytes();

    final printed = await service.printPdf(pdfBytes: bytes);

    expect(printed, isFalse);
    expect(receivedBytes, equals(bytes));
  });

  test('reauthorizes each injected printer byte release', () async {
    var authorizationCount = 0;
    var printerInvoked = false;
    final service = Stage092PdfFileService(
      printer: (provideBytes) async {
        expect(await provideBytes(), _pdfBytes());
        expect(await provideBytes(), _pdfBytes());
        printerInvoked = true;
        return true;
      },
    );

    await service.printPdf(
      pdfBytes: _pdfBytes(),
      authorizeBeforePrint: () async {
        authorizationCount++;
      },
    );

    expect(printerInvoked, isTrue);
    expect(authorizationCount, 2);
  });

  test('does not release print bytes when callback authorization is stale', () async {
    var bytesReleased = false;
    final service = Stage092PdfFileService(
      printer: (provideBytes) async {
        await provideBytes();
        bytesReleased = true;
        return true;
      },
    );

    await expectLater(
      service.printPdf(
        pdfBytes: _pdfBytes(),
        authorizeBeforePrint: () async =>
            throw StateError('authorization changed'),
      ),
      throwsStateError,
    );
    expect(bytesReleased, isFalse);
  });

  test('denied publication authorization removes the staged PDF', () async {
    final destination = File('${directory.path}/revoked.pdf');
    var publisherInvoked = false;
    final service = Stage092PdfFileService(
      publisher: (_, _) async {
        publisherInvoked = true;
        fail('publication must not run after authorization is revoked');
      },
    );

    await expectLater(
      service.publish(
        pdfBytes: _pdfBytes(),
        destination: destination,
        authorizeBeforePublish: () async =>
            throw StateError('authorization revoked'),
      ),
      throwsStateError,
    );

    expect(publisherInvoked, isFalse);
    expect(await destination.exists(), isFalse);
    expect(directory.listSync(), isEmpty);
  });

  test('invalid PDF bytes never reach the printer', () async {
    var printInvoked = false;
    final service = Stage092PdfFileService(
      printer: (_) async {
        printInvoked = true;
        return true;
      },
    );

    await expectLater(
      service.printPdf(
        pdfBytes: Uint8List.fromList([0x4e, 0x4f, 0x54, 0x50, 0x44, 0x46]),
      ),
      throwsFormatException,
    );
    expect(printInvoked, isFalse);
  });

  test('rejects a non-PDF signature before touching the destination', () async {
    final destination = File('${directory.path}/receipt.pdf');
    final service = Stage092PdfFileService(
      publisher: (_, _) async => fail('publisher must not run'),
    );

    await expectLater(
      service.publish(
        pdfBytes: Uint8List.fromList([0x4e, 0x4f, 0x54, 0x50, 0x44, 0x46]),
        destination: destination,
      ),
      throwsFormatException,
    );
    expect(await destination.exists(), isFalse);
  });

  test('rejects parent traversal before creating a staging file', () async {
    final destination = File('${directory.path}/../receipt.pdf');
    final service = Stage092PdfFileService(
      publisher: (_, _) async => fail('publisher must not run'),
      tempWriter: (_, _) async => fail('staging must not start'),
    );

    await expectLater(
      service.publish(pdfBytes: _pdfBytes(), destination: destination),
      throwsFormatException,
    );
    expect(directory.listSync(), isEmpty);
  });

  test('rejects a symlinked destination parent before staging', () async {
    if (!Platform.isLinux) return;
    final realParent = Directory('${directory.path}/real-parent');
    await realParent.create();
    final linkedParent = Link('${directory.path}/linked-parent');
    try {
      await linkedParent.create(realParent.path);
    } on FileSystemException {
      // Symlink creation may be unavailable in a restricted test host.
      return;
    }
    var stagingStarted = false;
    final service = Stage092PdfFileService(
      tempWriter: (_, _) async {
        stagingStarted = true;
      },
      publisher: (_, _) async => fail('a symlinked parent must be rejected'),
    );

    await expectLater(
      service.publish(
        pdfBytes: _pdfBytes(),
        destination: File('${linkedParent.path}/receipt.pdf'),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(stagingStarted, isFalse);
    expect(await File('${realParent.path}/receipt.pdf').exists(), isFalse);
  });

  test('rejects a PDF header without a trailer before publication', () async {
    final destination = File('${directory.path}/incomplete.pdf');
    final service = Stage092PdfFileService(
      publisher: (_, _) async => fail('publisher must not run'),
    );

    await expectLater(
      service.publish(
        pdfBytes: Uint8List.fromList('%PDF-1.7\n'.codeUnits),
        destination: destination,
      ),
      throwsFormatException,
    );
    expect(await destination.exists(), isFalse);
  });

  test('preserves an existing destination', () async {
    final destination = File('${directory.path}/receipt.pdf');
    await destination.writeAsString('existing');
    final service = Stage092PdfFileService(
      publisher: (_, _) async => fail('publisher must not run'),
    );

    await expectLater(
      service.publish(
        pdfBytes: _pdfBytes(),
        destination: destination,
      ),
      throwsA(isA<Stage092PdfDestinationExists>()),
    );
    expect(await destination.readAsString(), 'existing');
  });

  test('maps a publication race to the PDF destination error', () async {
    final destination = File('${directory.path}/receipt.pdf');
    final service = Stage092PdfFileService(
      publisher: (_, _) async =>
          throw const LocalReportCsvDestinationAlreadyExists(),
    );

    await expectLater(
      service.publish(
        pdfBytes: _pdfBytes(),
        destination: destination,
      ),
      throwsA(isA<Stage092PdfDestinationExists>()),
    );
    expect(await destination.exists(), isFalse);
    expect(directory.listSync(), isEmpty);
  });

  test('removes an incomplete temporary file after a write failure', () async {
    final destination = File('${directory.path}/receipt.pdf');
    final service = Stage092PdfFileService(
      tempWriter: (_, _) async => throw const FileSystemException('disk full'),
      publisher: (_, _) async => fail('publisher must not run'),
    );

    await expectLater(
      service.publish(
        pdfBytes: _pdfBytes(),
        destination: destination,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await destination.exists(), isFalse);
    expect(directory.listSync(), isEmpty);
  });
}
