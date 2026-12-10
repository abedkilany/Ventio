import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/platform/applications/local_csv_export_service.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const publisherChannel = MethodChannel(
    'ventio/stage089_no_replace_publisher',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('S069 local CSV export', () {
    setUp(() {
      if (!Platform.isWindows) return;
      // These unit tests have no native Windows runner. Model only the
      // publisher boundary; keep the real export, staging and CSV checks.
      messenger.setMockMethodCallHandler(publisherChannel, (call) async {
        expect(call.method, 'moveFileNoReplace');
        final arguments = Map<Object?, Object?>.from(call.arguments as Map);
        final source = File(arguments['sourcePath']! as String);
        final destination = File(arguments['destinationPath']! as String);
        if (await destination.exists()) {
          throw PlatformException(code: 'destination_exists');
        }
        await source.rename(destination.path);
        return true;
      });
    });

    tearDown(() {
      if (Platform.isWindows) {
        messenger.setMockMethodCallHandler(publisherChannel, null);
      }
    });
    test(
      'S069-CSV-ROUNDTRIP quotes Unicode, quotes, and embedded newlines',
      () async {
        final source = _FakeSource(
          readable: {'name'},
          records: [
            _record({'name': 'Zoë, "Z"\nSecond line'}),
          ],
        );
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/records.csv');

        final result = await LocalCsvExportService(source).export(
          destination: destination,
          moduleId: 'example',
          docTypeName: 'Person',
          scope: _scope,
          selectedFields: const ['name'],
        );

        expect(result.recordCount, 1);
        final contents = await destination.readAsBytes();
        expect(contents.take(3), [0xef, 0xbb, 0xbf]);
        expect(
          utf8.decode(contents.sublist(3)),
          '"name"\r\n"Zoë, ""Z""\nSecond line"\r\n',
        );
        expect(source.offsets, [0]);
      },
    );

    test(
      'S069-CSV-FORMULA neutralizes leading spreadsheet operators',
      () async {
        final source = _FakeSource(
          readable: {'formula'},
          records: [
            _record({'formula': '  \t=HYPERLINK("https://bad")'}),
            _record({'formula': '+SUM(1,2)'}),
            _record({'formula': '-1+2'}),
            _record({'formula': '@cmd'}),
            _record({'formula': 'ordinary text'}),
          ],
        );
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/safe.csv');

        await LocalCsvExportService(source, pageSize: 2).export(
          destination: destination,
          moduleId: 'example',
          docTypeName: 'Person',
          scope: _scope,
          selectedFields: const ['formula'],
        );

        final output = await destination.readAsString();
        expect(output, contains("\"'  \t=HYPERLINK"));
        expect(output, contains("\"'+SUM(1,2)\""));
        expect(output, contains("\"'-1+2\""));
        expect(output, contains("\"'@cmd\""));
        expect(output, contains('"ordinary text"'));
      },
    );

    test(
      'S069-CSV-PAGING preserves filter and multi-column sort across pages',
      () async {
        final source = _FakeSource(
          readable: {'name', 'status', 'secret'},
          records: [
            _record({'name': 'A', 'status': 'open', 'secret': 'hidden'}),
            _record({'name': 'B', 'status': 'open', 'secret': 'hidden'}),
            _record({'name': 'C', 'status': 'open', 'secret': 'hidden'}),
          ],
        );
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));

        final result = await LocalCsvExportService(source, pageSize: 2).export(
          destination: File('${directory.path}/records.csv'),
          moduleId: 'example',
          docTypeName: 'Person',
          scope: _scope,
          selectedFields: const ['name'],
          filterField: 'status',
          filterContains: 'open',
          sortTerms: const [
            LocalRecordSortTerm(fieldName: 'status'),
            LocalRecordSortTerm(fieldName: 'name', ascending: false),
          ],
        );

        expect(result.recordCount, 3);
        expect(source.offsets, [0, 2]);
        expect(source.filters, ['open', 'open']);
        expect(source.sorts, hasLength(2));
        final output = await result.file.readAsString();
        expect(output, isNot(contains('secret')));
        expect(output, contains('"A"'));
      },
    );

    test(
      'S069-CSV-DENIAL rejects unreadable selection, filter, and sort fields',
      () async {
        final source = _FakeSource(readable: {'name'});
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final service = LocalCsvExportService(source);

        Future<void> run({
          required List<String> selectedFields,
          String? filterField,
          List<LocalRecordSortTerm> sortTerms = const [],
        }) => service.export(
          destination: File('${directory.path}/${selectedFields.first}.csv'),
          moduleId: 'example',
          docTypeName: 'Person',
          scope: _scope,
          selectedFields: selectedFields,
          filterField: filterField,
          filterContains: filterField == null ? '' : 'x',
          sortTerms: sortTerms,
        );

        await expectLater(
          run(selectedFields: const ['secret']),
          throwsArgumentError,
        );
        await expectLater(
          run(selectedFields: const ['name'], filterField: 'secret'),
          throwsArgumentError,
        );
        await expectLater(
          run(
            selectedFields: const ['name'],
            sortTerms: const [LocalRecordSortTerm(fieldName: 'secret')],
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'S069-CSV-CANCEL removes the partial artifact and publishes no result',
      () async {
        final source = _FakeSource(
          readable: {'name'},
          records: [
            _record({'name': 'first'}),
            _record({'name': 'second'}),
          ],
        );
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/cancelled.csv');
        var checks = 0;

        await expectLater(
          LocalCsvExportService(source, pageSize: 1).export(
            destination: destination,
            moduleId: 'example',
            docTypeName: 'Person',
            scope: _scope,
            selectedFields: const ['name'],
            isCancelled: () => ++checks >= 3,
          ),
          throwsA(isA<LocalCsvExportCancelled>()),
        );

        expect(await destination.exists(), isFalse);
        expect(directory.listSync().whereType<File>(), isEmpty);
      },
    );

    test(
      'S069-CSV-BOUNDS rejects oversized output without leaving a file',
      () async {
        final source = _FakeSource(
          readable: {'name'},
          records: [
            _record({'name': 'one'}),
            _record({'name': 'two'}),
            _record({'name': 'three'}),
          ],
        );
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/too-many.csv');

        await expectLater(
          LocalCsvExportService(source, pageSize: 2, maximumRecords: 2).export(
            destination: destination,
            moduleId: 'example',
            docTypeName: 'Person',
            scope: _scope,
            selectedFields: const ['name'],
          ),
          throwsA(isA<LocalCsvExportLimitExceeded>()),
        );

        expect(await destination.exists(), isFalse);
        expect(directory.listSync().whereType<File>(), isEmpty);
      },
    );

    test(
      'S069-CSV-DISKFAIL refuses an existing destination and preserves it',
      () async {
        final directory = await Directory.systemTemp.createTemp('s069-csv-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/existing.csv');
        await destination.writeAsString('keep');

        await expectLater(
          LocalCsvExportService(_FakeSource(readable: {'name'})).export(
            destination: destination,
            moduleId: 'example',
            docTypeName: 'Person',
            scope: _scope,
            selectedFields: const ['name'],
          ),
          throwsA(isA<FileSystemException>()),
        );

        expect(await destination.readAsString(), 'keep');
        expect(directory.listSync().whereType<File>(), hasLength(1));
      },
    );

    test(
      'S069-CSV-WRITEFAIL cleans the partial file after an OS write failure',
      () async {
        final restrictedDirectory = Directory('/proc');
        if (!await restrictedDirectory.exists()) return;
        final destination = File('/proc/s069-export-must-not-exist.csv');
        await expectLater(
          LocalCsvExportService(_FakeSource(readable: {'name'})).export(
            destination: destination,
            moduleId: 'example',
            docTypeName: 'Person',
            scope: _scope,
            selectedFields: const ['name'],
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(await destination.exists(), isFalse);
      },
    );
  });
}

const _scope = RecordScope(
  organizationId: 'org',
  companyId: 'company',
  branchId: 'branch',
);

LocalExtensionRecord _record(Map<String, Object?> values) =>
    LocalExtensionRecord(
      recordId: 'record-${values.hashCode}',
      moduleId: 'example',
      docTypeName: 'Person',
      scope: _scope,
      schemaVersion: 1,
      revision: 1,
      values: values,
      updatedAtUtc: DateTime.utc(2026),
    );

class _FakeSource implements LocalCsvExportSource {
  _FakeSource({required this.readable, this.records = const []});

  final Set<String> readable;
  final List<LocalExtensionRecord> records;
  final List<int> offsets = [];
  final List<String> filters = [];
  List<LocalRecordSortTerm> sorts = const [];

  @override
  Future<Set<String>> listReadableFields({
    required String moduleId,
    required String docTypeName,
  }) async => readable;

  @override
  Future<LocalRecordQueryResult> queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String search,
    required String? filterField,
    required String filterContains,
    required List<LocalRecordSortTerm> sortTerms,
    required int offset,
    required int limit,
    required Set<String> readableFields,
  }) async {
    offsets.add(offset);
    filters.add(filterContains);
    sorts = sortTerms;
    return LocalRecordQueryResult(
      records: records.skip(offset).take(limit),
      groupCounts: const [],
    );
  }
}
