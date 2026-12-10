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
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

const _moduleId = 'com.example.s101_permission_profile';
const _scope = RecordScope(
  organizationId: 's101-org',
  companyId: 's101-company',
  branchId: 's101-branch',
);
const _outsideScope = RecordScope(
  organizationId: 's101-org',
  companyId: 's101-company',
  branchId: 's101-other-branch',
);
const _memberPassword = 'S101-Profile-Member-Password-2026!';

Map<String, Object?> _field(String name, {String type = 'text'}) => {
  'name': name,
  'type': type,
  'required': false,
  'maxLength': 120,
  'label': name,
  'labelKey':
      'extension.com_example_s101_permission_profile.asset.${name.toLowerCase()}',
};

Map<String, Object?> _assetType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    _field('name'),
    _field('visibility'),
    _field('secret'),
    {
      'name': 'contacts',
      'type': 'table',
      'required': false,
      'label': 'contacts',
      'labelKey':
          'extension.com_example_s101_permission_profile.asset.contacts',
      'childDocType': {
        'name': 'Contact',
        'label': 'Contact',
        'labelKey':
            'extension.com_example_s101_permission_profile.contact.label',
        'fields': [_field('publicLabel'), _field('privateLabel')],
      },
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s101_permission_profile.asset.read',
    'create': 'extension.com_example_s101_permission_profile.asset.create',
    'update': 'extension.com_example_s101_permission_profile.asset.update',
    'delete': 'extension.com_example_s101_permission_profile.asset.delete',
  },
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
  },
  'label': 'Asset',
  'labelKey': 'extension.com_example_s101_permission_profile.asset.label',
};

Map<String, dynamic> _sealPackage(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

int _percentile(List<int> values, double fraction) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * fraction).round()];
}

double _sampleStandardDeviation(List<int> values) {
  if (values.length < 2) return 0;
  final mean = values.reduce((a, b) => a + b) / values.length;
  final squared = values
      .map((value) => (value - mean) * (value - mean))
      .reduce((a, b) => a + b);
  return math.sqrt(squared / (values.length - 1));
}

Map<String, int> _linuxMemorySnapshot() {
  if (!Platform.isLinux) return {'rssBytes': ProcessInfo.currentRss};
  final status = File('/proc/self/status').readAsLinesSync();
  int? kib(String key) {
    for (final line in status) {
      if (line.startsWith('$key:')) {
        return int.tryParse(line.split(RegExp(r'\s+'))[1]);
      }
    }
    return null;
  }

  final vmRss = kib('VmRSS');
  final vmHwm = kib('VmHWM');
  return {
    'rssBytes': ProcessInfo.currentRss,
    if (vmRss != null) 'vmRssBytes': vmRss * 1024,
    if (vmHwm != null) 'vmHwmBytes': vmHwm * 1024,
  };
}

Future<LocalExtensionStore> _openProfileStore({
  required String path,
  required String cacheMode,
  required LocalRecordFieldMetadataCacheObserver? observer,
}) {
  if (cacheMode == 'off') {
    return LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: path,
      enforceLocalIdentity: true,
      singleInstance: false,
      enableTransactionMetadataCache: false,
      transactionMetadataCacheObserver: null,
      clock: () => DateTime.utc(2026, 12, 7, 12),
    );
  }
  // Omit the flag to verify LocalExtensionStore's production default-on path.
  return LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
    transactionMetadataCacheObserver: observer,
    clock: () => DateTime.utc(2026, 12, 7, 12),
  );
}

Future<void> _assertForeignExecutorBypass({
  required String databasePath,
  required LocalStoreTransactionCoordinator transactions,
  required LocalRecordFieldPermissionsRepository permissions,
}) async {
  final foreignDatabase = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await transactions.runReadTransaction((cachedTransaction) async {
      final cache = LocalRecordFieldMetadataCache(cachedTransaction);
      expect(cache.isBoundTo(cachedTransaction), isTrue);
      final cachedAllows = await permissions.allowsFieldWithin(
        cachedTransaction,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'name',
        operation: 'read',
        metadataCache: cache,
      );
      expect(cachedAllows, isTrue);
      final cachedStats = cache.stats;
      expect(cachedStats.admissions, greaterThan(0));

      // A second transaction on the same SQLite file would try to acquire an
      // immediate write reservation while this read transaction is active.
      // Pass the independently opened database executor directly to exercise
      // the cache's foreign-executor bypass without introducing that lock.
      expect(cache.isBoundTo(foreignDatabase), isFalse);
      final liveAllows = await permissions.allowsFieldWithin(
        foreignDatabase,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'name',
        operation: 'read',
        metadataCache: cache,
      );
      expect(liveAllows, isTrue);

      expect(cache.stats.hits, cachedStats.hits);
      expect(cache.stats.misses, cachedStats.misses);
      expect(cache.stats.admissions, cachedStats.admissions);
      cache.dispose();
      expect(cache.isBoundTo(cachedTransaction), isFalse);
    });
  } finally {
    await foreignDatabase.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late LocalExtensionStore store;
  late String cacheMode;
  final observedCacheStats = <Map<String, int>>[];
  LocalExtensionStore? memberStore;
  LocalStoreTransactionCoordinator? policyTransactions;
  LocalIdentityRepository? policyIdentity;
  LocalRecordFieldPermissionsRepository? fieldPolicies;

  setUp(() async {
    cacheMode = Platform.environment['S101_CACHE_MODE'] ?? 'on';
    if (cacheMode != 'off' && cacheMode != 'on') {
      throw StateError('S101_CACHE_MODE must be off or on, got $cacheMode.');
    }
    observedCacheStats.clear();
    directory = await Directory.systemTemp.createTemp(
      'ventio-s101-permission-',
    );
    store = await _openProfileStore(
      path: '${directory.path}${Platform.pathSeparator}profile.sqlite3',
      cacheMode: cacheMode,
      observer: cacheMode == 'on'
          ? (stats) => observedCacheStats.add({
              'hits': stats.hits,
              'misses': stats.misses,
              'admissions': stats.admissions,
              'admission_bypasses': stats.admissionBypasses,
              'evictions': stats.evictions,
              'disposals': stats.disposals,
              'peak_estimated_bytes': stats.peakEstimatedBytes,
            })
          : null,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S101 synthetic permission profile',
      ownerDisplayName: 'S101 Profile Owner',
      username: 's101-owner',
      password: 'S101-Profile-Owner-Password-2026!',
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S101 profile assets',
      description: 'Synthetic, disposable permission workload.',
    );
    await store.saveDocType(_assetType());
    await store.activate(_moduleId);
    final databasePath =
        '${directory.path}${Platform.pathSeparator}profile.sqlite3';
    final database = await databaseFactoryFfi.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    policyTransactions = LocalStoreTransactionCoordinator(
      database,
      databasePath,
    );
    policyIdentity = LocalIdentityRepository(
      transactions: policyTransactions!,
      enforceIdentity: true,
      clock: () => DateTime.utc(2026, 12, 7, 12),
    );
    await policyIdentity!.authenticateLocalOwner(
      username: 's101-owner',
      password: 'S101-Profile-Owner-Password-2026!',
    );
    final schema = LocalSchemaRepository(
      transactions: policyTransactions!,
      identity: policyIdentity!,
    );
    fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: policyTransactions!,
      identity: policyIdentity!,
      schema: schema,
    );
  });

  tearDown(() async {
    await memberStore?.close();
    policyIdentity?.signOutLocalOwner();
    await policyTransactions?.close();
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'profiles canonical row and field authorization with RSS samples',
    () async {
      final user = await store.createLocalUser(
        username: 's101-profile-member',
        displayName: 'S101 Profile Member',
        password: _memberPassword,
      );
      final role = await store.createLocalRole(name: 'S101 Profile Reader');
      await store.assignLocalRole(userId: user.userId, roleId: role.roleId);
      for (final permission in [
        'platform.records.read',
        'platform.extensions.read',
        'platform.records.update',
        'platform.records.delete',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      for (final fieldPath in [
        'name',
        'visibility',
        'contacts',
        'contacts.publicLabel',
        'secret',
      ]) {
        await fieldPolicies!.setPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: fieldPath,
          operation: 'read',
          effect: 'ALLOW',
        );
      }
      if (cacheMode == 'on') {
        await _assertForeignExecutorBypass(
          databasePath:
              '${directory.path}${Platform.pathSeparator}profile.sqlite3',
          transactions: policyTransactions!,
          permissions: fieldPolicies!,
        );
      }
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      final denyRole = await store.createLocalRole(name: 'S101 Row Denials');
      await store.assignLocalRole(userId: user.userId, roleId: denyRole.roleId);
      await store.setLocalRecordPolicy(
        roleId: denyRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'DENY',
        predicate: const {
          'op': 'eq',
          'field': 'visibility',
          'value': 'restricted',
        },
      );
      final shareUser = await store.createLocalUser(
        username: 's101-share-member',
        displayName: 'S101 Share Member',
        password: 'S101-Share-Member-Password-2026!',
      );
      final shareRole = await store.createLocalRole(name: 'S101 Shared Reader');
      await store.assignLocalRole(
        userId: shareUser.userId,
        roleId: shareRole.roleId,
      );
      for (final permission in [
        'platform.records.read',
        'platform.extensions.read',
      ]) {
        await store.setLocalRolePermission(
          roleId: shareRole.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      for (final fieldPath in [
        'name',
        'visibility',
        'contacts',
        'contacts.publicLabel',
      ]) {
        await fieldPolicies!.setPolicy(
          roleId: shareRole.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: fieldPath,
          operation: 'read',
          effect: 'ALLOW',
        );
      }

      for (var i = 0; i < 120; i++) {
        await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's101-asset-${i.toString().padLeft(3, '0')}',
          values: {
            'name': 'profile-record-${i.toString().padLeft(3, '0')}',
            'visibility': i % 4 == 0 ? 'restricted' : 'normal',
            'secret': 'synthetic-secret-$i',
            'contacts': [
              {'publicLabel': 'visible-$i', 'privateLabel': 'private-$i'},
            ],
          },
        );
      }
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _outsideScope,
        recordId: 's101-out-of-scope',
        values: const {
          'name': 'profile-record-out-of-scope',
          'visibility': 'normal',
          'secret': 'synthetic-out-of-scope-secret',
          'contacts': [
            {'publicLabel': 'outside', 'privateLabel': 'outside-private'},
          ],
        },
      );
      final workspaceId = store.authenticatedLocalSession!.workspaceId;
      final sharedGrantIds = <String, String>{};
      for (final recordId in ['s101-asset-001', 's101-asset-002']) {
        final grant = await store.recordSharing.createGrant(
          target: LocalRecordSharingTarget(
            workspaceId: workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: recordId,
            scope: _scope,
          ),
          recipientUserId: shareUser.userId,
          access: LocalRecordShareAccess.read,
        );
        sharedGrantIds[recordId] = grant.grantId;
      }

      memberStore = await _openProfileStore(
        path: '${directory.path}${Platform.pathSeparator}profile.sqlite3',
        cacheMode: cacheMode,
        observer: cacheMode == 'on'
            ? (stats) => observedCacheStats.add({
                'hits': stats.hits,
                'misses': stats.misses,
                'admissions': stats.admissions,
                'admission_bypasses': stats.admissionBypasses,
                'evictions': stats.evictions,
                'disposals': stats.disposals,
                'peak_estimated_bytes': stats.peakEstimatedBytes,
              })
            : null,
      );
      await memberStore!.internalAuthenticateLocalUser(
        username: 's101-profile-member',
        password: _memberPassword,
      );

      observedCacheStats.clear();
      final latenciesMicros = <int>[];
      final rssSamples = <Map<String, int>>[];
      final resultSignatures = <String>{};
      for (var i = 0; i < 12; i++) {
        await memberStore!.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          search: 'profile-record',
          filterField: 'visibility',
          filterContains: 'normal',
          sortField: 'name',
          ascending: true,
          limit: 120,
        );
      }
      final queryCount = 60;
      final rssBefore = _linuxMemorySnapshot();
      for (var i = 0; i < queryCount; i++) {
        final watch = Stopwatch()..start();
        final rows = await memberStore!.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          search: 'profile-record',
          filterField: 'visibility',
          filterContains: 'normal',
          sortField: 'name',
          ascending: true,
          limit: 120,
        );
        watch.stop();
        latenciesMicros.add(watch.elapsedMicroseconds);
        expect(rows, hasLength(90));
        expect(
          rows.every((row) => row.values['visibility'] == 'normal'),
          isTrue,
        );
        expect(rows.every((row) => row.values.containsKey('secret')), isTrue);
        final firstContact = rows.first.values['contacts']! as List;
        expect((firstContact.single as Map).containsKey('publicLabel'), isTrue);
        expect(
          (firstContact.single as Map).containsKey('privateLabel'),
          isFalse,
        );
        resultSignatures.add(
          sha256
              .convert(
                utf8.encode(
                  jsonEncode(
                    rows.map((row) => [row.recordId, row.values]).toList(),
                  ),
                ),
              )
              .toString(),
        );
        if ((i + 1) % 10 == 0) rssSamples.add(_linuxMemorySnapshot());
      }
      final rssAfter = _linuxMemorySnapshot();
      expect(resultSignatures, hasLength(1));
      final performanceCacheCounters = {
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
          (peak, stats) => peak > stats['peak_estimated_bytes']!
              ? peak
              : stats['peak_estimated_bytes']!,
        ),
      };
      observedCacheStats.clear();

      // A live role-permission revocation is observed without replacing the
      // authenticated session; the secret field is redacted while its public
      // child label stays visible.
      await fieldPolicies!.removePolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'secret',
        operation: 'read',
      );
      final revoked = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(revoked, hasLength(90));
      expect(revoked.every((row) => !row.values.containsKey('secret')), isTrue);
      expect(
        revoked.every((row) => row.values.containsKey('contacts')),
        isTrue,
      );
      expect(
        ((revoked.first.values['contacts']! as List).single as Map).containsKey(
          'publicLabel',
        ),
        isTrue,
      );
      expect(
        ((revoked.first.values['contacts']! as List).single as Map).containsKey(
          'privateLabel',
        ),
        isFalse,
      );

      // Change the active role's row policy in place and verify that the next
      // canonical query reflects it, including a denied sentinel row.
      await store.setLocalRecordPolicy(
        roleId: denyRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'DENY',
        predicate: const {'op': 'eq', 'field': 'visibility', 'value': 'normal'},
      );
      final denyNormalRows = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(denyNormalRows, hasLength(30));
      expect(
        denyNormalRows.every((row) => row.values['visibility'] == 'restricted'),
        isTrue,
      );

      // Switch this same store connection to a second session. The second role
      // sees only its explicitly shared rows and receives no protected values.
      await memberStore!.internalAuthenticateLocalUser(
        username: 's101-share-member',
        password: 'S101-Share-Member-Password-2026!',
      );
      final shareWatch = Stopwatch()..start();
      final sharedRows = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      shareWatch.stop();
      expect(sharedRows.map((row) => row.recordId).toSet(), {
        's101-asset-001',
        's101-asset-002',
      });
      expect(
        sharedRows.every((row) => !row.values.containsKey('secret')),
        isTrue,
      );
      expect(
        ((sharedRows.first.values['contacts']! as List).single as Map)
            .containsKey('publicLabel'),
        isTrue,
      );
      expect(
        ((sharedRows.first.values['contacts']! as List).single as Map)
            .containsKey('privateLabel'),
        isFalse,
      );
      await store.recordSharing.revokeGrant(
        target: LocalRecordSharingTarget(
          workspaceId: workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 's101-asset-001',
          scope: _scope,
        ),
        grantId: sharedGrantIds['s101-asset-001']!,
      );
      final afterShareRevocation = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(afterShareRevocation.map((row) => row.recordId).toList(), [
        's101-asset-002',
      ]);
      expect(
        afterShareRevocation.any((row) => row.recordId == 's101-out-of-scope'),
        isFalse,
      );

      await memberStore!.internalAuthenticateLocalUser(
        username: 's101-profile-member',
        password: _memberPassword,
      );
      final switchedBackToFirstUser = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(switchedBackToFirstUser, hasLength(30));
      expect(
        switchedBackToFirstUser.every(
          (row) => row.values['visibility'] == 'restricted',
        ),
        isTrue,
      );
      expect(
        switchedBackToFirstUser.every(
          (row) => !row.values.containsKey('secret'),
        ),
        isTrue,
      );
      expect(
        switchedBackToFirstUser.every((row) {
          final contacts = row.values['contacts'] as List?;
          if (contacts == null) return false;
          final fields = contacts.single as Map;
          return fields.containsKey('publicLabel') &&
              !fields.containsKey('privateLabel');
        }),
        isTrue,
      );
      expect(
        switchedBackToFirstUser.any(
          (row) => row.recordId == 's101-out-of-scope',
        ),
        isFalse,
      );
      final sampledRss = [
        rssBefore,
        ...rssSamples,
        rssAfter,
      ].map((snapshot) => snapshot['rssBytes']!).toList(growable: false);
      final lastThreeRss = sampledRss.sublist(sampledRss.length - 3);

      // Insert, edit, and delete while the member session stays active. Each
      // follow-up read is a fresh transaction and must return current data.
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 's101-cache-crud',
        values: {
          'name': 'profile-record-crud',
          'visibility': 'restricted',
          'secret': 'crud-secret',
          'contacts': [
            {'publicLabel': 'crud-visible', 'privateLabel': 'crud-private'},
          ],
        },
      );
      var afterInsert = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(
        afterInsert.any((row) => row.recordId == 's101-cache-crud'),
        isTrue,
      );
      final inserted = afterInsert.singleWhere(
        (row) => row.recordId == 's101-cache-crud',
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: inserted.recordId,
        scope: _scope,
        expectedRevision: inserted.revision,
        values: {
          'name': 'profile-record-crud-edited',
          'visibility': 'restricted',
          'secret': 'crud-secret-edited',
          'contacts': [
            {
              'publicLabel': 'crud-visible-edited',
              'privateLabel': 'crud-private-edited',
            },
          ],
        },
      );
      afterInsert = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(
        afterInsert
            .singleWhere((row) => row.recordId == 's101-cache-crud')
            .values['name'],
        'profile-record-crud-edited',
      );
      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: inserted.recordId,
        scope: _scope,
        expectedRevision: inserted.revision + 1,
      );
      final afterDelete = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(
        afterDelete.any((row) => row.recordId == 's101-cache-crud'),
        isFalse,
      );

      // Closing and reopening starts a new session and a fresh transaction
      // cache. Existing policy revocations remain effective after restart.
      await memberStore!.close();
      memberStore = null;
      memberStore = await _openProfileStore(
        path: '${directory.path}${Platform.pathSeparator}profile.sqlite3',
        cacheMode: cacheMode,
        observer: cacheMode == 'on'
            ? (stats) => observedCacheStats.add({
                'hits': stats.hits,
                'misses': stats.misses,
                'admissions': stats.admissions,
                'admission_bypasses': stats.admissionBypasses,
                'evictions': stats.evictions,
                'disposals': stats.disposals,
                'peak_estimated_bytes': stats.peakEstimatedBytes,
              })
            : null,
      );
      await memberStore!.internalAuthenticateLocalUser(
        username: 's101-profile-member',
        password: _memberPassword,
      );
      final afterRestart = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(afterRestart, hasLength(30));
      expect(
        afterRestart.every((row) => !row.values.containsKey('secret')),
        isTrue,
      );

      // Install a new active schema version while the member remains
      // authenticated. A subsequent transaction must use the changed field
      // shape and its current field grants.
      final nextSchema = _assetType()
        ..['schemaVersion'] = 2
        ..['fields'] = [
          ...(_assetType()['fields'] as List),
          _field('postChange'),
        ];
      await store.saveDocType(nextSchema);
      await fieldPolicies!.setPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'postChange',
        operation: 'read',
        effect: 'ALLOW',
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 's101-cache-schema-change',
        values: {
          'name': 'schema-change-record',
          'visibility': 'restricted',
          'secret': 'schema-secret',
          'postChange': 'schema-visible',
          'contacts': [
            {'publicLabel': 'schema-child', 'privateLabel': 'schema-private'},
          ],
        },
      );
      final afterSchemaChange = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(
        afterSchemaChange
            .singleWhere((row) => row.recordId == 's101-cache-schema-change')
            .values['postChange'],
        'schema-visible',
      );

      // Toggle package activation and then install a metadata-only version
      // upgrade. A fresh query must still use the active package/schema.
      await store.disable(_moduleId);
      await store.activate(_moduleId);
      final afterReactivation = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(afterReactivation, hasLength(31));
      final packageUpdate = await store.exportLocalPackage(_moduleId);
      final updatedManifest = Map<String, dynamic>.from(
        packageUpdate['manifest'] as Map,
      )..['version'] = '2.0.0';
      await store.disable(_moduleId);
      await store.installLocalPackage(
        _sealPackage({...packageUpdate, 'manifest': updatedManifest}),
      );
      await store.activate(_moduleId);
      expect((await store.getExtension(_moduleId))!.version, '2.0.0');
      final afterPackageUpgrade = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(afterPackageUpgrade, hasLength(31));
      expect(
        afterPackageUpgrade.every((row) => !row.values.containsKey('secret')),
        isTrue,
      );

      // Replace the member's read role while retaining the same session.
      // The next transaction must rebuild role/policy metadata for the new
      // assignment and continue redacting fields without a grant.
      final replacementRole = await store.createLocalRole(
        name: 'S101 Profile Replacement Reader',
      );
      await store.setLocalRolePermission(
        roleId: replacementRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: replacementRole.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: replacementRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      for (final fieldPath in [
        'name',
        'visibility',
        'contacts',
        'contacts.publicLabel',
      ]) {
        await fieldPolicies!.setPolicy(
          roleId: replacementRole.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: fieldPath,
          operation: 'read',
          effect: 'ALLOW',
        );
      }
      await fieldPolicies!.setPolicy(
        roleId: replacementRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: 'secret',
        operation: 'read',
        effect: 'DENY',
      );
      // Adding the new role while keeping the member session active updates
      // the assigned role set; the explicit DENY must win on the next query.
      await store.assignLocalRole(
        userId: user.userId,
        roleId: replacementRole.roleId,
      );
      final afterRoleChange = await memberStore!.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        limit: 120,
      );
      expect(afterRoleChange, hasLength(31));
      expect(
        afterRoleChange.every((row) => !row.values.containsKey('secret')),
        isTrue,
      );

      // RSS is process-wide and GC-sensitive; it is not per-query allocation data.
      // Preserve the raw vector and every memory sample for independent review.
      final profile = <String, Object?>{
        'transactionMetadataCache': cacheMode,
        'cacheCounters': performanceCacheCounters,
        'sourceCommit':
            Platform.environment['S101_A_SOURCE_SHA'] ?? 'not supplied',
        'sourceTree':
            Platform.environment['S101_A_SOURCE_TREE'] ?? 'not supplied',
        'checkoutCommit':
            Platform.environment['S101_A_CHECKOUT_SHA'] ?? 'not supplied',
        'checkoutTree':
            Platform.environment['S101_A_CHECKOUT_TREE'] ?? 'not supplied',
        'checkoutDirty':
            Platform.environment['S101_A_WORKTREE_DIRTY'] == 'true',
        'platform': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'dartVersion': Platform.version,
        'flutterVersion':
            Platform.environment['S101_A_FLUTTER_VERSION'] ?? 'not supplied',
        'processorCount': Platform.numberOfProcessors,
        'command':
            Platform.environment['S101_A_COMMAND'] ??
            'flutter test --no-pub --reporter expanded --timeout 10m '
                'test/records/stage101_permission_memory_profile_test.dart',
        'rows': 120,
        'allowedRows': 90,
        'queryCount': queryCount,
        'warmupCount': 12,
        'latencyMicros': latenciesMicros,
        'medianMicros': _percentile(latenciesMicros, .5),
        'p90Micros': _percentile(latenciesMicros, .9),
        'p95Micros': _percentile(latenciesMicros, .95),
        'rssBefore': rssBefore,
        'rssSamples': rssSamples,
        'rssAfter': rssAfter,
        'rssDeltaBytes': rssAfter['rssBytes']! - rssBefore['rssBytes']!,
        'peakSampledRssBytes': sampledRss.reduce((a, b) => a > b ? a : b),
        'rssSampleSpreadBytes':
            sampledRss.reduce((a, b) => a > b ? a : b) -
            sampledRss.reduce((a, b) => a < b ? a : b),
        'rssSampleStddevBytes': _sampleStandardDeviation(sampledRss),
        'lastThreeSampleMedianRssBytes': _percentile(lastThreeRss, .5),
        'peakVmHwmBytes': [rssBefore, ...rssSamples, rssAfter]
            .map((snapshot) => snapshot['vmHwmBytes'] ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b),
        'authorizationEquivalenceSignatures': resultSignatures.length,
        'authorizationResultFingerprintSha256': resultSignatures.single,
        'sharedSessionVisibleRows': sharedRows.length,
        'sharedSessionQueryMicros': shareWatch.elapsedMicroseconds,
        'rowsAfterShareRevocation': afterShareRevocation.length,
        'rowsAfterSwitchBackToFirstUser': switchedBackToFirstUser.length,
        'rowsAfterRestart': afterRestart.length,
        'rowsAfterSchemaChange': afterSchemaChange.length,
        'rowsAfterPackageReactivation': afterReactivation.length,
        'packageVersionAfterUpgrade': (await store.getExtension(
          _moduleId,
        ))!.version,
        'rowsAfterPackageUpgrade': afterPackageUpgrade.length,
        'rowsAfterRoleChange': afterRoleChange.length,
        'outOfScopeRows': 1,
      };
      final evidencePath = File(
        '${Directory.current.path}${Platform.pathSeparator}'
        '../../docs/evidence/mission/2026-12-08/s101-d017-r2/'
        'permission-profile-cache-$cacheMode.json',
      );
      evidencePath.parent.createSync(recursive: true);
      evidencePath.writeAsStringSync('${jsonEncode(profile)}\n');
      stdout.writeln('S101_PERMISSION_PROFILE_JSON:${jsonEncode(profile)}');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
