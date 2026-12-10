import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_global_search_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _scope = RecordScope(
  organizationId: 's101-query-org',
  companyId: 's101-query-company',
  branchId: 's101-query-branch',
);
const _ownerPassword = 'S101-Query-Owner-Password-2026!';
const _readerPassword = 'S101-Query-Reader-Password-2026!';
const _packageCount = 3;
const _pageCountPerPackage = 2;
const _rowsPerPage = 20;
const _warmupCount = 2;
const _sampleCount = 20;

Map<String, dynamic> _docType(String moduleId, String name) {
  final namespace = moduleId.replaceAll('.', '_');
  final key = name.toLowerCase();
  return {
    'name': name,
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': name,
    'labelKey': 'extension.$namespace.$key.label',
    'operations': ['read', 'create', 'update', 'delete'],
    'permissions': {
      'read': 'extension.$namespace.$key.read',
      'create': 'extension.$namespace.$key.create',
      'update': 'extension.$namespace.$key.update',
      'delete': 'extension.$namespace.$key.delete',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Title',
        'labelKey': 'extension.$namespace.$key.title',
      },
      {
        'name': 'status',
        'type': 'text',
        'required': true,
        'maxLength': 30,
        'label': 'Status',
        'labelKey': 'extension.$namespace.$key.status',
      },
      {
        'name': 'description',
        'type': 'long_text',
        'required': false,
        'maxLength': 300,
        'label': 'Description',
        'labelKey': 'extension.$namespace.$key.description',
      },
      {
        'name': 'secret',
        'type': 'text',
        'required': false,
        'maxLength': 120,
        'label': 'Secret',
        'labelKey': 'extension.$namespace.$key.secret',
      },
      {
        'name': 'lines',
        'type': 'table',
        'required': false,
        'label': 'Lines',
        'labelKey': 'extension.$namespace.$key.lines',
        'childDocType': {
          'name': 'ItemLine',
          'label': 'Item line',
          'labelKey': 'extension.$namespace.$key.item_line',
          'fields': [
            {
              'name': 'item',
              'type': 'text',
              'required': true,
              'maxLength': 60,
              'label': 'Item',
              'labelKey': 'extension.$namespace.$key.line_item',
            },
            {
              'name': 'quantity',
              'type': 'integer',
              'required': true,
              'minValue': 1,
              'label': 'Quantity',
              'labelKey': 'extension.$namespace.$key.line_quantity',
            },
          ],
        },
      },
    ],
    'ui': {
      'listColumns': ['title', 'status'],
      'formFields': ['title', 'status', 'description', 'secret', 'lines'],
      'detailFields': ['title', 'status', 'description', 'secret', 'lines'],
      'pageTitle': '$name Search Page',
      'pageTitleKey': 'extension.$namespace.$key.page_title',
      'pageIcon': 'list',
      'pageOrder': name == 'ItemA' ? 0 : 1,
    },
  };
}

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

Future<void> _installPackage(LocalExtensionStore store, String moduleId) async {
  await store.createExtension(
    moduleId: moduleId,
    displayName: 'S101 Synthetic $moduleId',
    description: 'Synthetic installed searchable workload.',
  );
  for (final name in ['ItemA', 'ItemB']) {
    await store.saveDocType(_docType(moduleId, name));
  }
  final exported = await store.exportLocalPackage(moduleId);
  final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
    ..['entryPoints'] = const ['ItemA', 'ItemB'];
  await store.remove(moduleId);
  await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
  await store.activate(moduleId);
}

List<int> _percentiles(List<int> sorted, List<int> percentiles) => [
  for (final percentile in percentiles)
    sorted[((sorted.length - 1) * percentile / 100).ceil()],
];

Future<Map<String, Object>> _measure(
  Future<Object?> Function() action, {
  required int warmups,
  required int samples,
}) async {
  final cold = Stopwatch()..start();
  await action();
  cold.stop();
  for (var index = 0; index < warmups; index++) {
    await action();
  }
  final elapsed = <int>[];
  var resultCount = 0;
  String? outputFingerprint;
  String? identityFingerprint;
  var outputStable = true;
  var identityStable = true;
  List<String>? sortedFields(Iterable<String>? fields) {
    if (fields == null) return null;
    return fields.toList()..sort();
  }

  for (var index = 0; index < samples; index++) {
    final watch = Stopwatch()..start();
    final value = await action();
    watch.stop();
    elapsed.add(watch.elapsedMicroseconds);
    if (value is List) resultCount = value.length;
    if (value is LocalGlobalSearchResponse) resultCount = value.results.length;
    final observableResults = value is List<LocalExtensionRecord>
        ? value
              .map(
                (record) => {
                  'recordId': record.recordId,
                  'values': record.values,
                  'readableFields': sortedFields(record.readableFields),
                  'writableFields': sortedFields(record.writableFields),
                  'creatableFields': sortedFields(record.creatableFields),
                },
              )
              .toList()
        : value is LocalGlobalSearchResponse
        ? value.results
              .map(
                (result) => {
                  'moduleId': result.moduleId,
                  'docTypeName': result.docTypeName,
                  'recordId': result.recordId,
                  'recordLabel': result.recordLabel,
                },
              )
              .toList()
        : const <String>[];
    final digest = sha256
        .convert(utf8.encode(jsonEncode(observableResults)))
        .toString();
    final identityValues = value is List<LocalExtensionRecord>
        ? value.map((record) => record.recordId).toList()
        : value is LocalGlobalSearchResponse
        ? value.results
              .map(
                (result) =>
                    '${result.moduleId}::${result.docTypeName}::${result.recordId}',
              )
              .toList()
        : const <String>[];
    final identityDigest = sha256
        .convert(utf8.encode(jsonEncode(identityValues)))
        .toString();
    if (identityFingerprint == null) {
      identityFingerprint = identityDigest;
    } else if (identityFingerprint != identityDigest) {
      identityStable = false;
    }
    if (outputFingerprint == null) {
      outputFingerprint = digest;
    } else if (outputFingerprint != digest) {
      outputStable = false;
    }
  }
  expect(
    outputStable,
    isTrue,
    reason: 'Fixed synthetic query output changed between samples.',
  );
  expect(
    identityStable,
    isTrue,
    reason: 'Fixed synthetic result identities changed between samples.',
  );
  elapsed.sort();
  final p = _percentiles(elapsed, [50, 90, 95]);
  final mean = elapsed.reduce((left, right) => left + right) / elapsed.length;
  final variance =
      elapsed
          .map((sample) => (sample - mean) * (sample - mean))
          .reduce((left, right) => left + right) /
      elapsed.length;
  return {
    'first_call_us': cold.elapsedMicroseconds,
    'warmup_count': warmups,
    'sample_count': samples,
    'median_us': p[0],
    'p90_us': p[1],
    'p95_us': p[2],
    'min_us': elapsed.first,
    'max_us': elapsed.last,
    'stddev_us': math.sqrt(variance),
    'result_count_last_sample': resultCount,
    'result_fingerprint_sha256': outputFingerprint!,
    'result_identity_fingerprint_sha256': identityFingerprint!,
    'results_stable_across_samples': outputStable,
    'warm_elapsed_us': elapsed,
  };
}

Directory _findRepositoryRoot() {
  var current = Directory.current;
  while (true) {
    if (File('${current.path}${Platform.pathSeparator}.git').existsSync() ||
        Directory(
          '${current.path}${Platform.pathSeparator}.git',
        ).existsSync()) {
      return current;
    }
    final parent = current.parent;
    if (parent.path == current.path) {
      throw StateError(
        'Could not locate the repository root for S101 evidence.',
      );
    }
    current = parent;
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S101-A profile authorized SQLite query and global search paths',
    () async {
      final cacheMode = Platform.environment['S101_CACHE_MODE'] ?? 'on';
      if (cacheMode != 'off' && cacheMode != 'on') {
        throw StateError('S101_CACHE_MODE must be off or on, got $cacheMode.');
      }
      final directory = await Directory.systemTemp.createTemp('ventio_s101_a_');
      final databasePath =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final observedCacheStats = <Map<String, int>>[];
      var throwNextCacheObserver = false;
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
        enforceLocalIdentity: true,
        singleInstance: false,
        enableTransactionMetadataCache: cacheMode == 'on',
        transactionMetadataCacheObserver: cacheMode == 'on'
            ? (stats) {
                if (throwNextCacheObserver) {
                  throwNextCacheObserver = false;
                  throw StateError('synthetic observer failure');
                }
                observedCacheStats.add({
                  'hits': stats.hits,
                  'misses': stats.misses,
                  'admissions': stats.admissions,
                  'admission_bypasses': stats.admissionBypasses,
                  'evictions': stats.evictions,
                  'disposals': stats.disposals,
                  'peak_estimated_bytes': stats.peakEstimatedBytes,
                });
              }
            : null,
      );
      LocalStoreTransactionCoordinator? permissionTransactions;
      LocalIdentityRepository? permissionOwner;
      late LocalRecordFieldPermissionsRepository fieldPermissions;
      try {
        await store.createLocalWorkspace(
          workspaceName: 'S101 query workload',
          ownerDisplayName: 'Workspace Owner',
          username: 's101-owner',
          password: _ownerPassword,
        );
        final modules = [
          for (var index = 0; index < _packageCount; index++)
            'com.example.s101_query_$index',
        ];
        for (final moduleId in modules) {
          await _installPackage(store, moduleId);
          for (final type in ['ItemA', 'ItemB']) {
            for (var row = 0; row < _rowsPerPage; row++) {
              await store.createRecord(
                moduleId: moduleId,
                docTypeName: type,
                recordId:
                    '${moduleId.split('_').last}-$type-${row.toString().padLeft(4, '0')}',
                scope: _scope,
                values: {
                  'title': row % 2 == 0
                      ? 'Needle inventory ${row.toString().padLeft(4, '0')}'
                      : 'Inventory item ${row.toString().padLeft(4, '0')}',
                  'status': row % 2 == 0 ? 'active' : 'archived',
                  'description':
                      'Synthetic row ${row % 8} with stable bounded text.',
                  'secret': 'private synthetic row ${row % 8}',
                  'lines': [
                    {'item': 'line item ${row % 5}', 'quantity': row + 1},
                  ],
                },
              );
            }
          }
        }

        final role = await store.createLocalRole(name: 'S101 Read Profile');
        final reader = await store.createLocalUser(
          username: 's101-reader',
          displayName: 'S101 Read Profile',
          password: _readerPassword,
        );
        await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
        for (final permission in [
          'platform.records.read',
          'platform.extensions.read',
        ]) {
          await store.setLocalRolePermission(
            roleId: role.roleId,
            permission: permission,
            effect: LocalPermissionEffect.allow,
          );
        }
        final permissionDatabase = await databaseFactoryFfiNoIsolate
            .openDatabase(
              databasePath,
              options: OpenDatabaseOptions(singleInstance: false),
            );
        permissionTransactions = LocalStoreTransactionCoordinator(
          permissionDatabase,
          databasePath,
        );
        permissionOwner = LocalIdentityRepository(
          transactions: permissionTransactions,
          enforceIdentity: true,
          clock: DateTime.now,
        );
        await permissionOwner.authenticateLocalOwner(
          username: 's101-owner',
          password: _ownerPassword,
        );
        final permissionSchema = LocalSchemaRepository(
          transactions: permissionTransactions,
          identity: permissionOwner,
        );
        fieldPermissions = LocalRecordFieldPermissionsRepository(
          transactions: permissionTransactions,
          identity: permissionOwner,
          schema: permissionSchema,
        );
        for (final moduleId in modules) {
          for (final type in ['ItemA', 'ItemB']) {
            await store.setLocalRecordPolicy(
              roleId: role.roleId,
              moduleId: moduleId,
              docTypeName: type,
              operation: 'read',
              effect: 'ALLOW',
              predicate: {'op': 'true'},
            );
            for (final field in ['title', 'status', 'lines', 'lines.item']) {
              await fieldPermissions.setPolicy(
                roleId: role.roleId,
                moduleId: moduleId,
                docTypeName: type,
                fieldPath: field,
                operation: 'read',
                effect: 'ALLOW',
              );
            }
            for (final field in ['secret', 'lines.quantity']) {
              await fieldPermissions.setPolicy(
                roleId: role.roleId,
                moduleId: moduleId,
                docTypeName: type,
                fieldPath: field,
                operation: 'read',
                effect: 'DENY',
              );
            }
          }
        }

        final apps = LocalApplicationService(store);
        final firstModule = modules.first;
        final direct = {
          'listRecords_search_filter_sort_page': () => apps.listRecords(
            moduleId: firstModule,
            docTypeName: 'ItemA',
            scope: _scope,
            search: 'needle',
            filterField: 'status',
            filterContains: 'active',
            sortField: 'title',
            offset: 4,
            limit: 8,
          ),
          'queryRecords_search_only': () => apps
              .queryRecords(
                moduleId: firstModule,
                docTypeName: 'ItemA',
                scope: _scope,
                search: 'needle',
                offset: 4,
                limit: 8,
              )
              .then((result) => result.records.toList(growable: false)),
          'queryRecords_search_filter_sort_page': () => apps
              .queryRecords(
                moduleId: firstModule,
                docTypeName: 'ItemA',
                scope: _scope,
                search: 'needle',
                filterField: 'status',
                filterContains: 'active',
                sortTerms: const [LocalRecordSortTerm(fieldName: 'title')],
                offset: 4,
                limit: 8,
              )
              .then((result) => result.records.toList(growable: false)),
        };
        final search = LocalGlobalSearchService(
          store: store,
          applications: apps,
          scope: _scope,
        );
        // Exclude fixture setup and policy provisioning from the measured cache
        // counters. Retain only the query workload below.
        observedCacheStats.clear();
        final perRole = <String, Object>{};
        Map<String, int>? measuredCacheCounters;
        for (final roleName in ['owner', 'reader']) {
          if (roleName == 'reader') {
            store.signOutLocalOwner();
            await store.internalAuthenticateLocalUser(
              username: 's101-reader',
              password: _readerPassword,
            );
          }
          final roleResults = <String, Object>{};
          for (final entry in direct.entries) {
            roleResults[entry.key] = await _measure(
              () async => (await entry.value()).toList(growable: false),
              warmups: _warmupCount,
              samples: _sampleCount,
            );
            expect(
              (roleResults[entry.key]! as Map)['result_count_last_sample'],
              6,
              reason:
                  '$roleName ${entry.key}: expected 6 results after 10 matches with offset 4',
            );
          }
          roleResults['globalSearch_6_pages'] = await _measure(
            () => search.search('needle'),
            warmups: _warmupCount,
            samples: _sampleCount,
          );
          expect(
            (roleResults['globalSearch_6_pages']!
                as Map)['result_count_last_sample'],
            50,
            reason:
                'Six synthetic pages should exercise global result truncation.',
          );
          if (roleName == 'reader') {
            // Freeze counters before the following live-policy probes, so the
            // reported benchmark totals describe only timed query workload.
            measuredCacheCounters = {
              'query_count': observedCacheStats.length,
              for (final key in [
                'hits',
                'misses',
                'admissions',
                'admission_bypasses',
                'evictions',
                'disposals',
              ])
                key: observedCacheStats.fold<int>(
                  0,
                  (sum, stats) => sum + stats[key]!,
                ),
              'peak_estimated_bytes': observedCacheStats.fold<int>(
                0,
                (peak, stats) => math.max(peak, stats['peak_estimated_bytes']!),
              ),
            };
            final beforeChange = await apps.queryRecords(
              moduleId: firstModule,
              docTypeName: 'ItemA',
              scope: _scope,
              search: 'needle',
              limit: 1,
            );
            final beforeValues = beforeChange.records.single.values;
            expect(beforeValues, contains('title'));
            expect(beforeValues, contains('status'));
            expect(beforeValues, isNot(contains('secret')));
            expect(beforeValues, isNot(contains('description')));
            final beforeLines = beforeValues['lines'] as List;
            expect(beforeLines.single, contains('item'));
            expect(beforeLines.single, isNot(contains('quantity')));

            // Change effective grants while the member session stays active.
            // The following calls open distinct read transactions and must see
            // the current field policy rather than cached prior authorization.
            for (final policy in const [
              ('title', 'DENY'),
              ('secret', 'ALLOW'),
              ('lines.item', 'DENY'),
              ('lines.quantity', 'ALLOW'),
            ]) {
              await fieldPermissions.setPolicy(
                roleId: role.roleId,
                moduleId: firstModule,
                docTypeName: 'ItemA',
                fieldPath: policy.$1,
                operation: 'read',
                effect: policy.$2,
              );
            }
            final afterChange = await apps.queryRecords(
              moduleId: firstModule,
              docTypeName: 'ItemA',
              scope: _scope,
              limit: 1,
            );
            final afterValues = afterChange.records.single.values;
            expect(afterValues, isNot(contains('title')));
            expect(afterValues, contains('secret'));
            expect(afterValues, contains('status'));
            final afterLines = afterValues['lines'] as List;
            expect(afterLines.single, isNot(contains('item')));
            expect(afterLines.single, contains('quantity'));

            if (cacheMode == 'on') {
              throwNextCacheObserver = true;
              await expectLater(
                apps.queryRecords(
                  moduleId: firstModule,
                  docTypeName: 'ItemA',
                  scope: _scope,
                  limit: 1,
                ),
                throwsStateError,
              );
              var recoveryObserved = false;
              final recoveryStore = await LocalExtensionStore.open(
                factory: databaseFactoryFfiNoIsolate,
                path: databasePath,
                enforceLocalIdentity: true,
                singleInstance: false,
                enableTransactionMetadataCache: true,
                transactionMetadataCacheObserver: (_) =>
                    recoveryObserved = true,
              );
              try {
                await recoveryStore.internalAuthenticateLocalUser(
                  username: 's101-reader',
                  password: _readerPassword,
                );
                final recovered = await LocalApplicationService(recoveryStore)
                    .queryRecords(
                      moduleId: firstModule,
                      docTypeName: 'ItemA',
                      scope: _scope,
                      limit: 1,
                    );
                expect(recovered.records, hasLength(1));
                expect(recoveryObserved, isTrue);
              } finally {
                recoveryStore.signOutLocalOwner();
                await recoveryStore.close();
              }
            }
          }
          perRole[roleName] = roleResults;
        }
        final ownerResults = perRole['owner']! as Map<String, Object>;
        final readerResults = perRole['reader']! as Map<String, Object>;
        for (final key in ownerResults.keys) {
          expect(
            (ownerResults[key]! as Map)['result_identity_fingerprint_sha256'],
            (readerResults[key]! as Map)['result_identity_fingerprint_sha256'],
            reason:
                'Owner and read-only role results must match for the shared fixture.',
          );
        }
        final output = {
          'benchmark': 'S101-A authorized SQLite query and global search',
          'transaction_metadata_cache': cacheMode,
          'cache_counters': measuredCacheCounters!,
          'prior_baseline_sha': '259c6d17c95e01a74ff1e9ff011628edd5c4f0c5',
          'compile_repair_commit': 'cc9f2fa79e8b2b73ed5cd62c11b8a97537e9738e',
          'measurement_commit':
              Platform.environment['S101_A_SOURCE_SHA'] ?? 'not supplied',
          'measurement_tree':
              Platform.environment['S101_A_SOURCE_TREE'] ?? 'not supplied',
          'local_checkout_commit':
              Platform.environment['S101_A_CHECKOUT_SHA'] ?? 'not supplied',
          'local_checkout_tree':
              Platform.environment['S101_A_CHECKOUT_TREE'] ?? 'not supplied',
          'local_checkout_dirty':
              Platform.environment['S101_A_WORKTREE_DIRTY'] == 'true',
          'platform': Platform.operatingSystem,
          'os_version': Platform.operatingSystemVersion,
          'dart_version': Platform.version,
          'flutter_version':
              Platform.environment['S101_A_FLUTTER_VERSION'] ?? 'not supplied',
          'processor_count': Platform.numberOfProcessors,
          'dataset': {
            'installed_packages': _packageCount,
            'searchable_pages': _packageCount * _pageCountPerPackage,
            'rows_per_page': _rowsPerPage,
            'total_rows': _packageCount * _pageCountPerPackage * _rowsPerPage,
            'needle_rows_per_page': (_rowsPerPage / 2).floor(),
            'reader_field_grants': ['title', 'status'],
            'query': 'needle',
            'scope': 'one synthetic organization/company/branch',
          },
          'repetitions': {'warmup': _warmupCount, 'measured': _sampleCount},
          'results': perRole,
          'command':
              Platform.environment['S101_A_COMMAND'] ??
              'flutter test --no-pub --reporter expanded --timeout 10m test/records/s101_query_global_search_benchmark_test.dart',
          'limitations': [
            'End-to-end elapsed time only; no internal phase hooks were added.',
            'The first call follows fixture creation and is not a process/OS cold start.',
            'The local FFI SQLite executor is not a native mobile-device profile.',
            'Single synthetic workspace and fixed data shape; no customer data.',
          ],
          'targeted_test_outcome': 'PASS',
        };
        final repositoryRoot = _findRepositoryRoot();
        final evidenceDirectory = Directory(
          '${repositoryRoot.path}${Platform.pathSeparator}docs'
          '${Platform.pathSeparator}evidence${Platform.pathSeparator}mission'
          '${Platform.pathSeparator}2026-12-08${Platform.pathSeparator}s101-d017-r2'
          '${Platform.pathSeparator}cache-$cacheMode',
        );
        await evidenceDirectory.create(recursive: true);
        final resultsDirectory =
            '${evidenceDirectory.path}${Platform.pathSeparator}results.json';
        final rawDirectory =
            '${evidenceDirectory.path}${Platform.pathSeparator}per-call-times.json';
        final summary = Map<String, Object>.from(output)
          ..['results'] = {
            for (final roleEntry in perRole.entries)
              roleEntry.key: {
                for (final measurement
                    in (roleEntry.value as Map<String, Object>).entries)
                  measurement.key: {
                    for (final metric
                        in (measurement.value as Map<String, Object>).entries)
                      if (metric.key != 'warm_elapsed_us')
                        metric.key: metric.value,
                  },
              },
          };
        final raw = {
          'measurement_commit': output['measurement_commit'],
          'dataset': output['dataset'],
          'repetitions': output['repetitions'],
          'samples': {
            for (final roleEntry in perRole.entries)
              roleEntry.key: {
                for (final measurement
                    in (roleEntry.value as Map<String, Object>).entries)
                  measurement.key: {
                    'warm_elapsed_us':
                        (measurement.value
                            as Map<String, Object>)['warm_elapsed_us'],
                    'result_fingerprint_sha256':
                        (measurement.value
                            as Map<
                              String,
                              Object
                            >)['result_fingerprint_sha256'],
                    'result_identity_fingerprint_sha256':
                        (measurement.value
                            as Map<
                              String,
                              Object
                            >)['result_identity_fingerprint_sha256'],
                    'result_count_last_sample':
                        (measurement.value
                            as Map<String, Object>)['result_count_last_sample'],
                  },
              },
          },
        };
        await File(resultsDirectory).writeAsString(
          '${const JsonEncoder.withIndent('  ').convert(summary)}\n',
        );
        await File(
          rawDirectory,
        ).writeAsString('${const JsonEncoder.withIndent('  ').convert(raw)}\n');
        stdout.writeln('S101_A_RESULT_JSON:${jsonEncode(summary)}');
      } finally {
        permissionOwner?.signOutLocalOwner();
        await permissionTransactions?.close();
        store.signOutLocalOwner();
        await store.close();
        await directory.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
