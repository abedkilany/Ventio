// S101-only bounded end-to-end profile of the installed local report path.
// Synthetic data only. This is a performance harness, not a broad regression suite.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/records/local_record_condition.dart';

import '../../../ventio_core/test/support/wave2_fixtures.dart';

const _warmups = 8;
const _repetitions = 45;
const _installedPackages = 3;
const _reportsPerPackage = 20;
const _recordsPerPackage = 60;

int _percentile(List<int> values, double percentile) {
  final sorted = [...values]..sort();
  final index = ((sorted.length - 1) * percentile).ceil();
  return sorted[index];
}

Map<String, Object?> _distribution(List<int> values) => {
  'count': values.length,
  'median_us': _percentile(values, .5),
  'p90_us': _percentile(values, .9),
  'p95_us': _percentile(values, .95),
  'min_us': values.reduce((a, b) => a < b ? a : b),
  'max_us': values.reduce((a, b) => a > b ? a : b),
};

Map<String, dynamic> _installedBundle(String moduleId, int packageIndex) {
  final namespace = moduleId.replaceAll(RegExp('[^A-Za-z0-9]'), '_');
  dynamic replaceNamespace(dynamic value) {
    if (value is String) {
      return value
          .replaceAll(w2Module, moduleId)
          .replaceAll('com_example_wave2', namespace);
    }
    if (value is List) return value.map(replaceNamespace).toList();
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          replaceNamespace(entry.key) as String: replaceNamespace(entry.value),
      };
    }
    return value;
  }

  final source = replaceNamespace(w2BundleJson()) as Map<String, dynamic>;
  final manifest = source['manifest'] as Map<String, dynamic>;
  manifest['displayName'] = 'S101 synthetic package $packageIndex';
  manifest['displayNameKey'] = 'extension.$namespace.module';
  final catalog = source['englishCatalog'] as Map<String, dynamic>;
  catalog['extension.$namespace.module'] =
      'S101 synthetic package $packageIndex';
  final reports = source['reports'] as List<dynamic>;
  final baseReport = jsonEncode(reports.single);
  reports.clear();
  for (var index = 0; index < _reportsPerPackage; index++) {
    final report = jsonDecode(baseReport) as Map<String, dynamic>;
    report['id'] = 'asset_count_${index.toString().padLeft(2, '0')}';
    reports.add(report);
  }
  return source;
}

String _signature(LocalSampleReportResult result) => sha256
    .convert(
      utf8.encode(
        jsonEncode({
          'module': result.moduleId,
          'version': result.packageVersion,
          'report': result.reportId,
          'rowCount': result.rowCount,
          'groups': [
            for (final group in result.groups) [group.key, group.aggregates],
          ],
        }),
      ),
    )
    .toString();

void main() {
  setUpAll(sqfliteFfiInit);

  test('S101 profile: installed report metadata and repeated requests', () async {
    final directory = await Directory.systemTemp.createTemp(
      's101-report-profile-',
    );
    final store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}/workspace.sqlite',
      singleInstance: false,
    );
    try {
      await store.createLocalWorkspace(
        workspaceName: 'S101 synthetic workspace',
        ownerDisplayName: 'S101 synthetic owner',
        username: 's101-owner',
        password: 'S101-local-owner-password-44!',
      );

      final moduleIds = [
        for (var index = 0; index < _installedPackages; index++)
          'com.example.s101report$index',
      ];
      final scopes = [
        for (var index = 0; index < _installedPackages; index++)
          RecordScope(
            organizationId: 's101-org-$index',
            companyId: 's101-company-$index',
            branchId: 's101-branch-$index',
          ),
      ];
      final bundleFingerprints = <String, String>{};
      for (var package = 0; package < _installedPackages; package++) {
        final bundleJson = _installedBundle(moduleIds[package], package);
        bundleFingerprints[moduleIds[package]] = sha256
            .convert(utf8.encode(jsonEncode(bundleJson)))
            .toString();
        await store.installBundle(ExtensionBundle.fromJson(bundleJson));
        await store.activate(moduleIds[package]);
        for (var record = 0; record < _recordsPerPackage; record++) {
          await store.createRecord(
            moduleId: moduleIds[package],
            docTypeName: 'Asset',
            recordId: w2Id(package * _recordsPerPackage + record + 1),
            scope: scopes[package],
            values: {
              'name': 'asset-${record % 15}',
              'secret': 'synthetic-secret-$record',
            },
          );
        }
      }

      final rssBefore = ProcessInfo.currentRss;
      final metadataTimings = <int>[];
      final metadataMeasuredTimings = <int>[];
      final planBuildTimings = <int>[];
      final planBuildMeasuredTimings = <int>[];
      final canonicalQueryTimings = <int>[];
      final canonicalQueryMeasuredTimings = <int>[];
      final endToEndTimings = <int>[];
      final signatures = <String, String>{};
      final rssSamples = <int>[];
      final reportService = LocalSampleReportService(store);

      Future<void> request(
        int index,
        List<int> target, {
        required bool warmup,
      }) async {
        final package = index % _installedPackages;
        final reportIndex = (index ~/ _installedPackages) % 5;
        final reportId =
            'asset_count_${reportIndex.toString().padLeft(2, '0')}';
        final metadataWatch = Stopwatch()..start();
        final bundle = await store.readInstalledBundle(moduleIds[package]);
        metadataWatch.stop();
        metadataTimings.add(metadataWatch.elapsedMicroseconds);
        if (!warmup) {
          metadataMeasuredTimings.add(metadataWatch.elapsedMicroseconds);
        }
        if (bundle.reports.length != _reportsPerPackage ||
            bundle.moduleId != moduleIds[package]) {
          throw StateError(
            'Installed metadata integrity/workload signature changed.',
          );
        }
        final report = bundle.reports.singleWhere(
          (value) => value.id == reportId,
        );
        final sourceDocType = bundle.docTypes.singleWhere(
          (value) => value.name == report.docType,
        );
        final planWatch = Stopwatch()..start();
        report.buildAggregatePlan(
          suppliedValues: const {'name': 'asset-3'},
          sourceDocType: sourceDocType,
        );
        planWatch.stop();
        planBuildTimings.add(planWatch.elapsedMicroseconds);
        if (!warmup) {
          planBuildMeasuredTimings.add(planWatch.elapsedMicroseconds);
        }

        final queryWatch = Stopwatch()..start();
        final query = await store.queryLocalRecordPage(
          moduleId: moduleIds[package],
          docTypeName: 'Asset',
          scope: scopes[package],
          offset: 0,
          limit: _recordsPerPackage + 1,
          readableFields: const {'name'},
          condition: LocalRecordCondition.parse(const {
            'op': 'eq',
            'field': 'name',
            'value': 'asset-3',
          }),
        );
        queryWatch.stop();
        canonicalQueryTimings.add(queryWatch.elapsedMicroseconds);
        if (!warmup) {
          canonicalQueryMeasuredTimings.add(queryWatch.elapsedMicroseconds);
        }
        if (query.records.length != 4) {
          throw StateError(
            'Canonical query returned ${query.records.length} rows, expected 4.',
          );
        }

        final watch = Stopwatch()..start();
        final result = await reportService.run(
          moduleId: moduleIds[package],
          reportId: reportId,
          scope: scopes[package],
          filters: const {'name': 'asset-3'},
        );
        watch.stop();
        if (result.rowCount != 4 || result.groups.length != 1) {
          throw StateError('Unexpected report result for synthetic workload.');
        }
        final signature = _signature(result);
        final signatureKey = '${moduleIds[package]}/$reportId';
        final priorSignature = signatures[signatureKey];
        if (priorSignature != null && priorSignature != signature) {
          throw StateError(
            'Repeated report result signature changed for $signatureKey.',
          );
        }
        signatures[signatureKey] = signature;
        if (!warmup) target.add(watch.elapsedMicroseconds);
      }

      for (var index = 0; index < _warmups; index++) {
        await request(index, endToEndTimings, warmup: true);
      }
      for (var index = 0; index < _repetitions; index++) {
        await request(index, endToEndTimings, warmup: false);
        if (index % 5 == 4) rssSamples.add(ProcessInfo.currentRss);
      }
      final rssAfter = ProcessInfo.currentRss;
      if (signatures.length != _installedPackages * 5) {
        throw StateError(
          'The measurement did not cover every installed package/report pair.',
        );
      }

      final cpuInfo = File('/proc/cpuinfo').existsSync()
          ? File('/proc/cpuinfo').readAsLinesSync()
          : const <String>[];
      final cpuModels = cpuInfo
          .where((line) => line.startsWith('model name\t:'))
          .map((line) => line.split(':').skip(1).join(':').trim())
          .toList(growable: false);
      final memoryLimit = File('/sys/fs/cgroup/memory.max').existsSync()
          ? File('/sys/fs/cgroup/memory.max').readAsStringSync().trim()
          : 'unavailable';
      final raw = {
        'mission': 'D-FINAL16-015 / S101',
        'lane': 'B / installed report and metadata',
        'run_id': Platform.environment['S101_PROFILE_RUN_ID'] ?? 'run1',
        'baseline_source_sha': '259c6d17c95e01a74ff1e9ff011628edd5c4f0c5',
        'product_implementation_ancestor_sha':
            'ec329246be80292d2c1949a76bf77e3c128878b3',
        'current_main_sha': '6dc760858e957d9e5a9ff960613781ee23282cfe',
        'original_compile_blocker_sha':
            '259c6d17c95e01a74ff1e9ff011628edd5c4f0c5',
        'compile_repair_reference_sha':
            'cc9f2fa79e8b2b73ed5cd62c11b8a97537e9738e',
        'measurement_path_repair_reference_sha':
            '0955da77da4bf2f25e25185396df6e2332cd4ea7',
        'measurement_candidate_sha': Process.runSync('git', [
          'rev-parse',
          'HEAD',
        ]).stdout.toString().trim(),
        'measurement_candidate_tree': Process.runSync('git', [
          'rev-parse',
          'HEAD^{tree}',
        ]).stdout.toString().trim(),
        'harness_source_sha256': sha256
            .convert(
              File(
                'test/records/stage101_installed_report_profile_test.dart',
              ).readAsBytesSync(),
            )
            .toString(),
        'revision': Process.runSync('git', [
          'rev-parse',
          'HEAD',
        ]).stdout.toString().trim(),
        'tree': Process.runSync('git', [
          'rev-parse',
          'HEAD^{tree}',
        ]).stdout.toString().trim(),
        'sdk': Platform.version,
        'platform': {
          'os': Platform.operatingSystem,
          'version': Platform.operatingSystemVersion,
          'processors': Platform.numberOfProcessors,
          'cpu_model': cpuModels.isEmpty ? null : cpuModels.first,
          'cgroup_memory_limit_bytes': memoryLimit,
        },
        'dependency_setup': {
          'enforce_lockfile_command':
              'PUB_CACHE=/workspace/work/s101/pub-cache FLUTTER_SUPPRESS_ANALYTICS=true flutter pub get --enforce-lockfile',
          'enforce_lockfile_exit': 65,
          'enforce_lockfile_reason':
              'Flutter 3.50.2 requested seven transitive dependency changes.',
          'effective_setup_command':
              'PUB_CACHE=/workspace/work/s101/pub-cache FLUTTER_SUPPRESS_ANALYTICS=true flutter pub get',
          'tracked_pubspec_lock_restored': true,
          'resolved_transitive_changes': [
            'clock 1.1.2 -> 1.1.3',
            'matcher 0.12.19 -> 0.12.20',
            'meta 1.18.0 -> 1.19.0',
            'stack_trace 1.12.1 -> 1.12.2',
            'test_api 0.7.11 -> 0.7.14',
            'vector_math 2.2.0 -> 2.4.4',
            'listen added at 1.0.1',
          ],
          'flutter_analysis_options_edit_restored': true,
        },
        'workload': {
          'installed_packages': _installedPackages,
          'reports_per_package': _reportsPerPackage,
          'synthetic_records_per_package': _recordsPerPackage,
          'warmups': _warmups,
          'repetitions': _repetitions,
          'filter': 'name == asset-3',
          'result_signatures': signatures,
          'bundle_fingerprints_sha256': bundleFingerprints,
          'dataset_spec_sha256': sha256
              .convert(
                utf8.encode(
                  jsonEncode({
                    'module_ids': moduleIds,
                    'scope': [
                      for (var index = 0; index < _installedPackages; index++)
                        [
                          's101-org-$index',
                          's101-company-$index',
                          's101-branch-$index',
                        ],
                    ],
                    'record_count_per_package': _recordsPerPackage,
                    'name_pattern': 'asset-<record-index mod 15>',
                    'secret_pattern': 'synthetic-secret-<record-index>',
                  }),
                ),
              )
              .toString(),
        },
        'commands': [
          'env S101_PROFILE_RUN_ID=<run> PUB_CACHE=/workspace/work/s101/pub-cache FLUTTER_SUPPRESS_ANALYTICS=true /workspace/work/s101/flutter-sdk/bin/flutter test --no-pub --reporter expanded test/records/stage101_installed_report_profile_test.dart --plain-name "S101 profile: installed report metadata and repeated requests"',
        ],
        'metadata_load': {
          'note':
              'readInstalledBundle is a standalone production metadata read; end-to-end run also performs its own current integrity validation.',
          'timings_us': metadataTimings,
          'distribution': _distribution(metadataTimings),
          'measured_after_warmup': {
            'timings_us': metadataMeasuredTimings,
            'distribution': _distribution(metadataMeasuredTimings),
          },
        },
        'plan_validation_and_build': {
          'note':
              'ReportDefinition.buildAggregatePlan over the just-verified active installed definition; parser/database work is separately included in metadata_load.',
          'timings_us': planBuildTimings,
          'distribution': _distribution(planBuildTimings),
          'measured_after_warmup': {
            'timings_us': planBuildMeasuredTimings,
            'distribution': _distribution(planBuildMeasuredTimings),
          },
        },
        'canonical_row_query': {
          'note':
              'Production queryLocalRecordPage with current local authorization, scoped SQLite read, equality filter, and readable-field projection; authorization and projection are not individually instrumented.',
          'timings_us': canonicalQueryTimings,
          'distribution': _distribution(canonicalQueryTimings),
          'measured_after_warmup': {
            'timings_us': canonicalQueryMeasuredTimings,
            'distribution': _distribution(canonicalQueryMeasuredTimings),
          },
        },
        'report_run': {
          'timings_us': endToEndTimings,
          'distribution': _distribution(endToEndTimings),
        },
        'memory': {
          'measurement':
              'process-wide RSS; includes test runner and SQLite/native allocations; not per-call allocation',
          'rss_before_bytes': rssBefore,
          'rss_periodic_bytes': rssSamples,
          'rss_after_bytes': rssAfter,
        },
        'cache': {
          'implemented': false,
          'hits': null,
          'misses': null,
          'evictions': null,
        },
      };
      final evidence = Directory(
        '../../docs/evidence/mission/2026-12-07/s101-e2e/b',
      );
      await evidence.create(recursive: true);
      await File(
        '${evidence.path}/lane-b-installed-report-${raw['run_id']}.json',
      ).writeAsString('${const JsonEncoder.withIndent('  ').convert(raw)}\n');
      // Keep a concise copy in test output as a fallback if a harness runner
      // rewrites package-local relative paths.
      stdout.writeln('S101_REPORT_PROFILE_JSON=${jsonEncode(raw)}');
      expect(signatures.length, _installedPackages * 5);
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });
}
