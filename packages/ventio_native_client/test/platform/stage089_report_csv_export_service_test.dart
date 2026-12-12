import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:flutter/services.dart';
import 'package:ventio_native_client/src/platform/applications/local_report_staging.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage089_report_csv_export_service.dart';

void main() {
  test(
    'S089-STAGING-IDENTITY rejects a replaced directory before write, publish and cleanup',
    () async {
      final root = await Directory.systemTemp.createTemp('s089-staging-');
      addTearDown(() => root.delete(recursive: true));
      final destination = File('${root.path}${Platform.pathSeparator}out.csv');
      final staging = await LocalReportStaging.create(destination.path);
      final originalPath = staging.file.parent.path;
      final handle = await staging.openForWrite();
      await handle.writeString('original export');
      await handle.flush();
      await handle.close();

      final moved = await Directory(originalPath).rename('$originalPath-moved');
      await Directory(originalPath).create();
      await staging.file.writeAsString('foreign file');
      await expectLater(
        staging.openForWrite(),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(
        staging.validateForPublish(),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(staging.dispose(), throwsA(isA<FileSystemException>()));
      expect(await staging.file.readAsString(), 'foreign file');
      expect(await destination.exists(), isFalse);
      final movedFile = File(
        '${moved.path}${Platform.pathSeparator}report.partial',
      );
      expect(await movedFile.readAsString(), 'original export');
    },
  );

  test('S089-LEAD01 calculated output IDs are not physical source fields', () {
    const report = ReportDefinition(
      id: 'revenue',
      docType: 'Invoice',
      label: 'Revenue',
      labelKey: 'extension.sales.revenue',
      filterFields: ['region'],
      descending: false,
      aggregates: [
        ReportAggregateDefinition(
          id: 'total',
          operation: 'sum',
          field: 'amount',
          label: 'Total',
          labelKey: 'extension.sales.total',
        ),
        ReportAggregateDefinition(
          id: 'count',
          operation: 'count',
          label: 'Count',
          labelKey: 'extension.sales.count',
        ),
      ],
      calculatedColumns: [
        ReportCalculatedColumnDefinition(
          id: 'mean',
          label: 'Mean',
          labelKey: 'extension.sales.mean',
          operation: 'divide',
          left: 'total',
          right: 'count',
          resultScale: 9,
        ),
        ReportCalculatedColumnDefinition(
          id: 'twice_mean',
          label: 'Twice mean',
          labelKey: 'extension.sales.twice_mean',
          operation: 'add',
          left: 'mean',
          right: 'mean',
          resultScale: 9,
        ),
      ],
    );
    expect(requiredReportCsvSourceFields(report), {'region', 'amount'});
  });

  group('S089 local report CSV serialization', () {
    const serializer = LocalReportCsvExportService();

    test('S089-CSV-DETAIL preserves authorized projected field order', () {
      final result = LocalSampleReportResult(
        moduleId: 'sales',
        packageVersion: '1.0.0',
        reportId: 'invoice_details',
        rowCount: 2,
        rows: [
          LocalSampleReportRow(
            recordId: 'invoice_1',
            values: const {'number': 'INV-1', 'total': 12.5},
          ),
          LocalSampleReportRow(
            recordId: 'invoice_2',
            values: const {'number': 'INV-2', 'total': 9},
          ),
        ],
      );

      final output = _decodeCsvWithBom(
        serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.detailField(
              fieldName: 'number',
              label: 'Invoice',
            ),
            LocalReportCsvColumn.detailField(
              fieldName: 'total',
              label: 'Total',
            ),
          ],
        ),
      );

      expect(output, '"Invoice","Total"\r\n"INV-1","12.5"\r\n"INV-2","9"\r\n');
    });

    test('S089-CSV-GROUPS preserves report group and aggregate order', () {
      final result = _result(
        rowCount: 5,
        groups: const [
          LocalSampleReportGroup(
            key: 'North',
            aggregates: {'orders': 3, 'revenue': 125.5},
          ),
          LocalSampleReportGroup(
            key: 'South',
            aggregates: {'orders': 2, 'revenue': 91},
          ),
        ],
      );

      final bytes = serializer.serialize(
        result,
        columns: const [
          LocalReportCsvColumn.groupKey(label: 'Region'),
          LocalReportCsvColumn.aggregate(
            aggregateId: 'revenue',
            label: 'Revenue',
          ),
          LocalReportCsvColumn.aggregate(
            aggregateId: 'orders',
            label: 'Order count',
          ),
        ],
      );

      expect(
        _decodeCsvWithBom(bytes),
        '"Region","Revenue","Order count"\r\n'
        '"North","125.5","3"\r\n'
        '"South","91","2"\r\n',
      );
    });

    test('S089-CSV-UNGROUPED writes one aggregate row', () {
      final result = _result(
        rowCount: 12,
        groups: const [
          LocalSampleReportGroup(
            key: null,
            aggregates: {'records': 12, 'total': -42.75},
          ),
        ],
      );

      final bytes = serializer.serialize(
        result,
        columns: const [
          LocalReportCsvColumn.aggregate(
            aggregateId: 'records',
            label: 'Records',
          ),
          LocalReportCsvColumn.aggregate(aggregateId: 'total', label: 'Total'),
        ],
      );

      expect(
        _decodeCsvWithBom(bytes),
        '"Records","Total"\r\n"12","-42.75"\r\n',
      );
    });

    test(
      'S089-CSV-QUOTING preserves Unicode, quotes, commas, and line breaks',
      () {
        final result = _result(
          rowCount: 1,
          groups: const [
            LocalSampleReportGroup(
              key: 'Zoë, "North"\nWing',
              aggregates: {'count': 1},
            ),
          ],
        );

        final output = _decodeCsvWithBom(
          serializer.serialize(
            result,
            columns: const [
              LocalReportCsvColumn.groupKey(label: '区域'),
              LocalReportCsvColumn.aggregate(
                aggregateId: 'count',
                label: 'Count',
              ),
            ],
          ),
        );

        expect(output, contains('"区域","Count"\r\n'));
        expect(output, contains('"Zoë, ""North""\nWing","1"\r\n'));
      },
    );

    test('S089-CSV-FORMULA neutralizes formula-like text cells and labels', () {
      final result = _result(
        rowCount: 2,
        groups: const [
          LocalSampleReportGroup(
            key: '  \t=HYPERLINK("https://bad")',
            aggregates: {'count': 1},
          ),
          LocalSampleReportGroup(key: '+SUM(1,2)', aggregates: {'count': 1}),
        ],
      );

      final output = _decodeCsvWithBom(
        serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.groupKey(label: '@group'),
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
      );

      expect(output, contains('"\'@group","Count"'));
      expect(output, contains('"\'  \t=HYPERLINK'));
      expect(output, contains('"\'+SUM(1,2)"'));
    });

    test('S089-CSV-EMPTY preserves an empty grouped result header', () {
      final result = _result(rowCount: 0, groups: const []);

      final output = utf8.decode(
        serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.groupKey(label: 'Category'),
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
      );

      expect(output, '"Category","Count"\r\n');
    });

    test('S089-CSV-BOUNDS rejects an oversized report result', () {
      final groups = List<LocalSampleReportGroup>.generate(
        LocalReportCsvExportService.maximumRows + 1,
        (index) => LocalSampleReportGroup(
          key: 'group-$index',
          aggregates: const {'count': 1},
        ),
      );
      final result = _result(rowCount: groups.length, groups: groups);

      expect(
        () => serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.groupKey(label: 'Group'),
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
        throwsA(isA<LocalReportCsvSerializationException>()),
      );
    });

    test('S089-CSV-CELL-BOUND rejects a cell larger than its byte bound', () {
      final result = _result(
        rowCount: 1,
        groups: [
          LocalSampleReportGroup(
            key: List.filled(
              LocalReportCsvExportService.maximumCellBytes + 1,
              'x',
            ).join(),
            aggregates: const {'count': 1},
          ),
        ],
      );

      expect(
        () => serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.groupKey(label: 'Group'),
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
        throwsA(isA<LocalReportCsvLimitExceeded>()),
      );
    });

    test('S089-CSV-CELL-BOUND includes formula prefix bytes', () {
      final maximum = LocalReportCsvExportService.maximumCellBytes;
      final atLimit = '=${List.filled(maximum - 4, 'x').join()}';
      final overLimit = '=${List.filled(maximum - 3, 'x').join()}';

      expect(_serializeGroupKey(atLimit), isNotEmpty);
      expect(
        () => _serializeGroupKey(overLimit),
        throwsA(isA<LocalReportCsvLimitExceeded>()),
      );
    });

    test('S089-CSV-CELL-BOUND includes doubled quote bytes', () {
      final maximum = LocalReportCsvExportService.maximumCellBytes;
      final quotesAtLimit = List.filled((maximum - 2) ~/ 2, '"').join();
      final quotesOverLimit = List.filled((maximum - 2) ~/ 2 + 1, '"').join();

      expect(_serializeGroupKey(quotesAtLimit), isNotEmpty);
      expect(
        () => _serializeGroupKey(quotesOverLimit),
        throwsA(isA<LocalReportCsvLimitExceeded>()),
      );
    });

    test('S089-CSV-OUTPUT-BOUND rejects output above the byte limit', () {
      final largeGroup = List.filled(5000, 'x').join();
      final groups = List<LocalSampleReportGroup>.generate(
        900,
        (index) => LocalSampleReportGroup(
          key: '$index$largeGroup',
          aggregates: const {'count': 1},
        ),
      );
      final result = _result(rowCount: groups.length, groups: groups);

      expect(
        () => serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.groupKey(label: 'Group'),
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
        throwsA(isA<LocalReportCsvLimitExceeded>()),
      );
    });

    test('S089-CSV-SHAPE rejects missing or extra aggregate columns', () {
      final result = _result(
        rowCount: 1,
        groups: const [
          LocalSampleReportGroup(
            key: null,
            aggregates: {'count': 1, 'total': 4},
          ),
        ],
      );

      expect(
        () => serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
        throwsA(isA<LocalReportCsvSerializationException>()),
      );
    });

    test('S089-CSV-SCALARS rejects unstable collection values', () {
      final result = _result(
        rowCount: 1,
        groups: const [
          LocalSampleReportGroup(
            key: null,
            aggregates: {
              'count': [1, 2],
            },
          ),
        ],
      );

      expect(
        () => serializer.serialize(
          result,
          columns: const [
            LocalReportCsvColumn.aggregate(
              aggregateId: 'count',
              label: 'Count',
            ),
          ],
        ),
        throwsA(isA<LocalReportCsvSerializationException>()),
      );
    });
  });

  group('S089 local report CSV publication workflow', () {
    const columns = [
      LocalReportCsvColumn.groupKey(label: 'Region'),
      LocalReportCsvColumn.aggregate(aggregateId: 'count', label: 'Count'),
    ];
    final context = _testExportContext();
    Future<LocalReportCsvExportContext> readContext() async => context;

    test('S089-WORKFLOW-CANCEL skips the authorized report load', () async {
      var loadCalls = 0;
      final outcome = await const LocalReportCsvExportWorkflow().export(
        initialContext: context,
        readCurrentContext: readContext,
        pickDestination: () async => null,
        loadAuthorizedResult: () async {
          loadCalls++;
          return _result(
            rowCount: 1,
            groups: const [
              LocalSampleReportGroup(key: 'North', aggregates: {'count': 1}),
            ],
          );
        },
        columns: columns,
      );

      expect(outcome.status, LocalReportCsvExportStatus.cancelled);
      expect(outcome.file, isNull);
      expect(loadCalls, 0);
    });

    test(
      'S089-WORKFLOW-DESTINATION preserves an existing file before loading',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-existing-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        const original = 'keep this existing report';
        await destination.writeAsString(original);
        var loadCalls = 0;

        await expectLater(
          const LocalReportCsvExportWorkflow().export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async {
              loadCalls++;
              return _result(
                rowCount: 1,
                groups: const [
                  LocalSampleReportGroup(
                    key: 'North',
                    aggregates: {'count': 1},
                  ),
                ],
              );
            },
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.destination,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvDestinationAlreadyExists>(),
                ),
          ),
        );

        expect(loadCalls, 0);
        expect(await destination.readAsString(), original);
        expect(directory.listSync().whereType<File>(), hasLength(1));
      },
    );

    test(
      'S089-WORKFLOW-ATOMIC writes then publishes only the finished file',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-publish-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        var loadCalls = 0;
        final order = <String>[];
        final report = _result(
          rowCount: 1,
          groups: const [
            LocalSampleReportGroup(key: 'North', aggregates: {'count': 7}),
          ],
        );
        final expectedBytes = const LocalReportCsvExportService().serialize(
          report,
          columns: columns,
        );
        final workflow = LocalReportCsvExportWorkflow(
          publisher: (source, target) async {
            order.add('publish-complete-temp');
            expect(await source.readAsBytes(), expectedBytes);
            expect(await target.exists(), isFalse);
            await source.rename(target.path);
          },
        );

        final outcome = await workflow.export(
          initialContext: context,
          readCurrentContext: readContext,
          pickDestination: () async {
            order.add('destination');
            return destination;
          },
          loadAuthorizedResult: () async {
            loadCalls++;
            order.add('authorized-result');
            return report;
          },
          columns: columns,
        );

        expect(outcome.status, LocalReportCsvExportStatus.succeeded);
        expect(outcome.isSuccess, isTrue);
        expect(outcome.file?.path, destination.absolute.path);
        expect(outcome.exportedRows, 1);
        expect(loadCalls, 2);
        expect(order, [
          'destination',
          'authorized-result',
          'authorized-result',
          'publish-complete-temp',
        ]);
        expect(await destination.readAsBytes(), expectedBytes);
        final files = directory.listSync().whereType<File>().toList();
        expect(files, hasLength(1));
        expect(
          await FileSystemEntity.identical(files.single.path, destination.path),
          isTrue,
        );
      },
    );

    test('S089-WORKFLOW-DETAIL reports exported detail row count', () async {
      final directory = await Directory.systemTemp.createTemp('s089-detail-');
      addTearDown(() => directory.delete(recursive: true));
      final destination = File('${directory.path}/details.csv');
      final result = LocalSampleReportResult(
        moduleId: 'sales',
        packageVersion: '1.0.0',
        reportId: 'invoice_details',
        rowCount: 2,
        rows: [
          LocalSampleReportRow(recordId: 'i1', values: {'number': 'INV-1'}),
          LocalSampleReportRow(recordId: 'i2', values: {'number': 'INV-2'}),
        ],
      );

      final outcome =
          await LocalReportCsvExportWorkflow(
            publisher: (source, target) async => source.rename(target.path),
          ).export(
            initialContext: _testExportContext(
              moduleId: 'sales',
              reportId: 'invoice_details',
            ),
            readCurrentContext: () async => _testExportContext(
              moduleId: 'sales',
              reportId: 'invoice_details',
            ),
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => result,
            columns: const [
              LocalReportCsvColumn.detailField(
                fieldName: 'number',
                label: 'Invoice',
              ),
            ],
          );

      expect(outcome.isSuccess, isTrue);
      expect(outcome.exportedRows, 2);
    });

    test(
      'S089-CONTEXT rejects a session replacement during destination selection',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-session-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        var current = context;
        var loadCalls = 0;

        await expectLater(
          const LocalReportCsvExportWorkflow().export(
            initialContext: context,
            readCurrentContext: () async => current,
            pickDestination: () async {
              current = _testExportContext(sessionIdentity: 'session-b');
              return destination;
            },
            loadAuthorizedResult: () async {
              loadCalls++;
              return _result(
                rowCount: 1,
                groups: const [
                  LocalSampleReportGroup(
                    key: 'North',
                    aggregates: {'count': 1},
                  ),
                ],
              );
            },
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.context,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvExportContextChanged>(),
                ),
          ),
        );

        expect(loadCalls, 0);
        expect(directory.listSync(), isEmpty);
      },
    );

    test(
      'S089-CONTEXT removes the temporary report after a scope change before publish',
      () async {
        final directory = await Directory.systemTemp.createTemp('s089-scope-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        var current = context;
        final workflow = LocalReportCsvExportWorkflow(
          tempWriter: (temporaryFile, bytes) async {
            await temporaryFile.writeFrom(bytes);
            current = _testExportContext(scopeIdentity: 'other-scope');
          },
        );

        await expectLater(
          workflow.export(
            initialContext: context,
            readCurrentContext: () async => current,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => _result(
              rowCount: 1,
              groups: const [
                LocalSampleReportGroup(key: 'North', aggregates: {'count': 1}),
              ],
            ),
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.context,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvExportContextChanged>(),
                ),
          ),
        );

        expect(await destination.exists(), isFalse);
        expect(directory.listSync(), isEmpty);
      },
    );

    test(
      'S089-CONTEXT rejects a result from another package or report',
      () async {
        final directory = await Directory.systemTemp.createTemp('s089-result-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');

        await expectLater(
          const LocalReportCsvExportWorkflow().export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => LocalSampleReportResult(
              moduleId: 'example',
              packageVersion: '2.0.0',
              reportId: 'summary',
              rowCount: 1,
              groups: [
                LocalSampleReportGroup(key: 'North', aggregates: {'count': 1}),
              ],
            ),
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.context,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvExportContextChanged>(),
                ),
          ),
        );

        expect(directory.listSync(), isEmpty);
      },
    );

    test('S089-CONTEXT rejects metadata or resolved-filter changes', () async {
      final directory = await Directory.systemTemp.createTemp('s089-metadata-');
      addTearDown(() => directory.delete(recursive: true));
      final destination = File('${directory.path}/report.csv');
      var current = context;
      var loadCalls = 0;

      await expectLater(
        const LocalReportCsvExportWorkflow().export(
          initialContext: context,
          readCurrentContext: () async => current,
          pickDestination: () async {
            current = _testExportContext(
              reportMetadataIdentity: 'new-metadata',
              resolvedFilters: const {'status': 'open'},
            );
            return destination;
          },
          loadAuthorizedResult: () async {
            loadCalls++;
            return _result(
              rowCount: 1,
              groups: const [
                LocalSampleReportGroup(key: 'North', aggregates: {'count': 1}),
              ],
            );
          },
          columns: columns,
        ),
        throwsA(
          isA<LocalReportCsvExportFailure>()
              .having(
                (failure) => failure.stage,
                'stage',
                LocalReportCsvExportFailureStage.context,
              )
              .having(
                (failure) => failure.cause,
                'cause',
                isA<LocalReportCsvExportContextChanged>(),
              ),
        ),
      );

      expect(loadCalls, 0);
      expect(directory.listSync(), isEmpty);
    });

    test(
      'S089-CONTEXT checks field authorization again after report reload',
      () async {
        final directory = await Directory.systemTemp.createTemp('s089-revoke-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        var authorizationCurrent = true;

        await expectLater(
          const LocalReportCsvExportWorkflow().export(
            initialContext: context,
            readCurrentContext: () async {
              if (!authorizationCurrent) {
                throw StateError('required field permission was revoked');
              }
              return context;
            },
            pickDestination: () async => destination,
            loadAuthorizedResult: () async {
              authorizationCurrent = false;
              return _result(
                rowCount: 1,
                groups: const [
                  LocalSampleReportGroup(
                    key: 'North',
                    aggregates: {'count': 1},
                  ),
                ],
              );
            },
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>().having(
              (failure) => failure.stage,
              'stage',
              LocalReportCsvExportFailureStage.context,
            ),
          ),
        );

        expect(destination.existsSync(), isFalse);
        expect(directory.listSync(), isEmpty);
      },
    );

    test(
      'S089-WORKFLOW-SERIALIZE failure leaves no destination or partial file',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-serialize-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/invalid.csv');

        await expectLater(
          const LocalReportCsvExportWorkflow().export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => _result(
              rowCount: 1,
              groups: const [
                LocalSampleReportGroup(
                  key: 'North',
                  aggregates: {
                    'count': [1],
                  },
                ),
              ],
            ),
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.serialize,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvSerializationException>(),
                ),
          ),
        );

        expect(directory.listSync(), isEmpty);
      },
    );

    test(
      'S089-WORKFLOW-WRITE failure removes the partial temporary file',
      () async {
        final directory = await Directory.systemTemp.createTemp('s089-write-');
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/write-failed.csv');
        final workflow = LocalReportCsvExportWorkflow(
          tempWriter: (temporaryFile, bytes) async {
            await temporaryFile.writeFrom(bytes.take(5).toList());
            throw const FileSystemException('Synthetic write failure.');
          },
        );

        await expectLater(
          workflow.export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => _result(
              rowCount: 1,
              groups: const [
                LocalSampleReportGroup(key: 'North', aggregates: {'count': 1}),
              ],
            ),
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>().having(
              (failure) => failure.stage,
              'stage',
              LocalReportCsvExportFailureStage.publish,
            ),
          ),
        );

        expect(await destination.exists(), isFalse);
        expect(directory.listSync(), isEmpty);
      },
    );
  });

  group('S089 POSIX no-replace publication', () {
    const publisher = PosixNoReplaceReportCsvPublisher();
    final context = _testExportContext();
    Future<LocalReportCsvExportContext> readContext() async => context;
    const columns = [
      LocalReportCsvColumn.groupKey(label: 'Region'),
      LocalReportCsvColumn.aggregate(aggregateId: 'count', label: 'Count'),
    ];

    test(
      'S089-POSIX-PUBLISH creates the complete destination atomically',
      () async {
        if (Platform.isWindows) return;
        final directory = await Directory.systemTemp.createTemp(
          's089-posix-ok-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        final report = _result(
          rowCount: 1,
          groups: const [
            LocalSampleReportGroup(key: 'North', aggregates: {'count': 3}),
          ],
        );

        final outcome =
            await LocalReportCsvExportWorkflow(
              publisher: publisher.publish,
            ).export(
              initialContext: context,
              readCurrentContext: readContext,
              pickDestination: () async => destination,
              loadAuthorizedResult: () async => report,
              columns: columns,
            );

        expect(outcome.isSuccess, isTrue);
        expect(
          await destination.readAsBytes(),
          const LocalReportCsvExportService().serialize(
            report,
            columns: columns,
          ),
        );
        expect(directory.listSync().whereType<File>(), hasLength(1));
      },
      skip: Platform.isWindows ? 'POSIX publication requires Linux' : false,
    );

    test(
      'S089-POSIX-PUBLISH preserves a destination created during publication and cleans temp',
      () async {
        if (Platform.isWindows) return;
        final directory = await Directory.systemTemp.createTemp(
          's089-posix-race-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        const original = 'a different file created in the publish window';
        var loadCalls = 0;
        final workflow = LocalReportCsvExportWorkflow(
          tempWriter: (temporaryFile, bytes) async {
            await temporaryFile.writeFrom(bytes);
            await destination.writeAsString(original);
          },
          publisher: publisher.publish,
        );

        await expectLater(
          workflow.export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async {
              loadCalls++;
              return _result(
                rowCount: 1,
                groups: const [
                  LocalSampleReportGroup(
                    key: 'North',
                    aggregates: {'count': 3},
                  ),
                ],
              );
            },
            columns: columns,
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>()
                .having(
                  (failure) => failure.stage,
                  'stage',
                  LocalReportCsvExportFailureStage.publish,
                )
                .having(
                  (failure) => failure.cause,
                  'cause',
                  isA<LocalReportCsvDestinationAlreadyExists>(),
                ),
          ),
        );

        expect(loadCalls, 2);
        expect(await destination.readAsString(), original);
        expect(directory.listSync().whereType<File>(), hasLength(1));
      },
      skip: Platform.isWindows ? 'POSIX publication requires Linux' : false,
    );
  });

  group('S089 Windows no-replace native handoff', () {
    const channel = MethodChannel('ventio/stage089_no_replace_publisher');
    const publisher = WindowsNoReplaceReportCsvPublisher(channel: channel);
    final context = _testExportContext();
    Future<LocalReportCsvExportContext> readContext() async => context;

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'S089-WINDOWS-PUBLISH hands source and destination to native code',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-native-ok-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        MethodCall? observedCall;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              observedCall = call;
              final arguments = Map<Object?, Object?>.from(
                call.arguments as Map,
              );
              await File(
                arguments['sourcePath']! as String,
              ).rename(arguments['destinationPath']! as String);
              return true;
            });
        final report = _result(
          rowCount: 1,
          groups: const [
            LocalSampleReportGroup(key: 'North', aggregates: {'count': 3}),
          ],
        );

        final outcome =
            await LocalReportCsvExportWorkflow(
              publisher: publisher.publish,
            ).export(
              initialContext: context,
              readCurrentContext: readContext,
              pickDestination: () async => destination,
              loadAuthorizedResult: () async => report,
              columns: const [
                LocalReportCsvColumn.groupKey(label: 'Region'),
                LocalReportCsvColumn.aggregate(
                  aggregateId: 'count',
                  label: 'Count',
                ),
              ],
            );

        final arguments = Map<Object?, Object?>.from(
          observedCall!.arguments as Map,
        );
        expect(observedCall!.method, 'moveFileNoReplace');
        expect(arguments['sourcePath'], isA<String>());
        expect(arguments['sourcePath'], endsWith('.partial'));
        expect(arguments['destinationPath'], destination.absolute.path);
        expect(outcome.isSuccess, isTrue);
        expect(
          await destination.readAsBytes(),
          const LocalReportCsvExportService().serialize(
            report,
            columns: const [
              LocalReportCsvColumn.groupKey(label: 'Region'),
              LocalReportCsvColumn.aggregate(
                aggregateId: 'count',
                label: 'Count',
              ),
            ],
          ),
        );
        expect(directory.listSync().whereType<File>(), hasLength(1));
      },
    );

    test(
      'S089-WINDOWS-PUBLISH maps native failure and cleans the source temp',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          's089-native-fail-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final destination = File('${directory.path}/report.csv');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'destination_exists',
                message: 'Export destination already exists.',
              );
            });

        await expectLater(
          LocalReportCsvExportWorkflow(publisher: publisher.publish).export(
            initialContext: context,
            readCurrentContext: readContext,
            pickDestination: () async => destination,
            loadAuthorizedResult: () async => _result(
              rowCount: 1,
              groups: const [
                LocalSampleReportGroup(key: 'North', aggregates: {'count': 3}),
              ],
            ),
            columns: const [
              LocalReportCsvColumn.groupKey(label: 'Region'),
              LocalReportCsvColumn.aggregate(
                aggregateId: 'count',
                label: 'Count',
              ),
            ],
          ),
          throwsA(
            isA<LocalReportCsvExportFailure>().having(
              (failure) => failure.cause,
              'cause',
              isA<LocalReportCsvDestinationAlreadyExists>(),
            ),
          ),
        );

        expect(await destination.exists(), isFalse);
        expect(directory.listSync(), isEmpty);
      },
    );
  });
}

String _decodeCsvWithBom(Uint8List bytes) {
  expect(bytes.take(3), [0xef, 0xbb, 0xbf]);
  return utf8.decode(bytes.sublist(3));
}

LocalReportCsvExportContext _testExportContext({
  String sessionIdentity = 'session-a',
  String moduleId = 'example',
  String scopeIdentity = 'scope-a',
  String packageVersion = '1.0.0',
  String reportId = 'summary',
  String? reportMetadataIdentity,
  Map<String, Object?> resolvedFilters = const {},
}) => LocalReportCsvExportContext(
  sessionIdentity: sessionIdentity,
  moduleId: moduleId,
  scopeIdentity: scopeIdentity,
  packageVersion: packageVersion,
  reportId: reportId,
  reportMetadataIdentity: reportMetadataIdentity ?? 'metadata-$reportId',
  resolvedFilters: resolvedFilters,
);

LocalSampleReportResult _result({
  required int rowCount,
  required List<LocalSampleReportGroup> groups,
}) => LocalSampleReportResult(
  moduleId: 'example',
  packageVersion: '1.0.0',
  reportId: 'summary',
  rowCount: rowCount,
  groups: groups,
);

String _serializeGroupKey(String key) => utf8.decode(
  const LocalReportCsvExportService().serialize(
    _result(
      rowCount: 1,
      groups: [
        LocalSampleReportGroup(key: key, aggregates: const {'count': 1}),
      ],
    ),
    columns: const [
      LocalReportCsvColumn.groupKey(label: 'Group'),
      LocalReportCsvColumn.aggregate(aggregateId: 'count', label: 'Count'),
    ],
  ),
);
