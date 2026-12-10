@Timeout(Duration(seconds: 90))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_condition.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S053 assertions use only the trusted local service and a disposable
// SQLite workspace. Hosted Windows setup includes repeated authentication and
// database writes; the file is still bounded by the VITO subprocess watchdog.
const _moduleId = 'com.example.s053_sort_group';
const _ownerPassword = 'S053-Local-Owner-Password-2026!';
const _memberPassword = 'S053-Local-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's053-org',
  companyId: 's053-company',
  branchId: 's053-branch',
);
const _privateSentinel = 'S053-PRIVATE-SENTINEL';

Map<String, dynamic> _field(
  String name,
  String type, {
  bool required = false,
  int? precision,
  List<String>? enumValues,
  Map<String, dynamic>? enumLabels,
  String? referenceTo,
}) => {
  'name': name,
  'type': type,
  'required': required,
  'label': name,
  'labelKey':
      'extension.com_example_s053_sort_group.item.${name.toLowerCase()}',
  'precision': ?precision,
  'enumValues': ?enumValues,
  'enumLabels': ?enumLabels,
  'referenceTo': ?referenceTo,
};

Map<String, dynamic> _itemDocType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s053_sort_group.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s053_sort_group.item.read',
    'create': 'extension.com_example_s053_sort_group.item.create',
    'update': 'extension.com_example_s053_sort_group.item.update',
    'delete': 'extension.com_example_s053_sort_group.item.delete',
  },
  'fields': [
    _field('title', 'text', required: true),
    _field('amount', 'decimal', precision: 2),
    _field('quantity', 'integer'),
    _field('enabled', 'boolean'),
    _field('serviceDate', 'date'),
    _field('createdAt', 'datetime'),
    _field(
      'state',
      'enum',
      enumValues: ['draft', 'ready'],
      enumLabels: {
        'draft': {
          'label': 'Draft',
          'labelKey': 'extension.com_example_s053_sort_group.state.draft',
        },
        'ready': {
          'label': 'Ready',
          'labelKey': 'extension.com_example_s053_sort_group.state.ready',
        },
      },
    ),
    _field('target', 'reference', referenceTo: 'Target'),
    _field('bucket', 'text'),
    _field('visibility', 'text', required: true),
    _field('secret', 'text'),
  ],
  'ui': {
    'listColumns': ['title', 'amount'],
    'formFields': ['title', 'amount', 'quantity', 'bucket', 'visibility'],
    'detailFields': ['title', 'amount', 'quantity', 'bucket'],
  },
};

Map<String, dynamic> _targetDocType() => {
  'name': 'Target',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Target',
  'labelKey': 'extension.com_example_s053_sort_group.target.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s053_sort_group.target.read',
    'create': 'extension.com_example_s053_sort_group.target.create',
    'update': 'extension.com_example_s053_sort_group.target.update',
    'delete': 'extension.com_example_s053_sort_group.target.delete',
  },
  'fields': [_field('name', 'text', required: true)],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Future<void> _insertItem(
  LocalExtensionStore store, {
  required String id,
  required String title,
  required String visibility,
  num? amount,
  int? quantity,
  bool? enabled,
  String? serviceDate,
  String? createdAt,
  String? state,
  String? target,
  Object? bucket,
  String? secret,
}) => store.createRecord(
  moduleId: _moduleId,
  docTypeName: 'Item',
  recordId: id,
  scope: _scope,
  values: {
    'title': title,
    'visibility': visibility,
    if (amount != null || id == 'item-null') 'amount': amount,
    'quantity': ?quantity,
    'enabled': ?enabled,
    'serviceDate': ?serviceDate,
    'createdAt': ?createdAt,
    'state': ?state,
    'target': ?target,
    if (bucket != null || id == 'item-null' || id == 'item-empty')
      'bucket': bucket,
    'secret': ?secret,
  },
);

Map<String, Object?> _condition(String field, Object? value) => {
  'op': 'eq',
  'field': field,
  'value': value,
};

Future<void> _seedInScopeRows(
  LocalStoreTransactionCoordinator transactions, {
  required int count,
  required String prefix,
}) => transactions.runRetryingWrite((transaction) async {
  final batch = transaction.batch();
  for (var index = 0; index < count; index++) {
    final id = '$prefix-${index.toString().padLeft(5, '0')}';
    batch.insert(localRecordsTableName, {
      'record_id': id,
      'module_id': _moduleId,
      'doctype_name': 'Item',
      'organization_id': _scope.organizationId,
      'company_id': _scope.companyId,
      'branch_id': _scope.branchId,
      'data_json': jsonEncode({'title': id, 'visibility': 'visible'}),
      'schema_version': 1,
      'revision': 1,
      'sync_state': 'LOCAL_ONLY',
      'authority_state': 'LOCAL_ONLY',
      'document_status': 0,
      'is_deleted': 0,
      'created_at_utc': '2026-12-02T10:00:00.000Z',
      'updated_at_utc': '2026-12-02T10:00:00.000Z',
    });
  }
  await batch.commit(noResult: true);
});

void main() {
  setUpAll(sqfliteFfiInit);

  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late String memberRoleId;

  DateTime fixtureClock() => DateTime.utc(2026, 12, 2, 10);

  setUp(() async {
    final temporary = await Directory.systemTemp.createTemp(
      'ventio_s053_sort_group_',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final fixturePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    final fixtureStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: fixturePath,
      singleInstance: false,
      clock: fixtureClock,
    );
    addTearDown(() async {
      try {
        fixtureStore.signOutLocalOwner();
      } finally {
        await fixtureStore.close();
      }
    });
    await fixtureStore.createLocalWorkspace(
      workspaceName: 'S053 sort and group workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await fixtureStore.createExtension(
      moduleId: _moduleId,
      displayName: 'S053 Sorting and Grouping',
      description: 'Synthetic typed sort and group fixture.',
    );
    await fixtureStore.saveDocType(_targetDocType());
    await fixtureStore.saveDocType(_itemDocType());
    await fixtureStore.activate(_moduleId);
    await fixtureStore.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Target',
      recordId: 'target-a',
      scope: _scope,
      values: {'name': 'Target A'},
    );
    await fixtureStore.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Target',
      recordId: 'target-b',
      scope: _scope,
      values: {'name': 'Target B'},
    );
    await _insertItem(
      fixtureStore,
      id: 'item-a',
      title: 'Beta',
      visibility: 'visible',
      amount: 1.2,
      quantity: 10,
      enabled: true,
      serviceDate: '2026-12-02',
      createdAt: '2026-12-02T01:30:00Z',
      state: 'ready',
      target: 'target-b',
      bucket: 'zeta',
      secret: '$_privateSentinel-A',
    );
    await _insertItem(
      fixtureStore,
      id: 'item-b',
      title: 'Alpha',
      visibility: 'visible',
      amount: 1.15,
      quantity: 2,
      enabled: false,
      serviceDate: '2026-12-01',
      createdAt: '2026-12-02T03:30:00+02:00',
      state: 'draft',
      target: 'target-a',
      bucket: '',
      secret: '$_privateSentinel-B',
    );
    await _insertItem(
      fixtureStore,
      id: 'item-c',
      title: 'Alpha',
      visibility: 'visible',
      amount: 1.15,
      quantity: 10,
      enabled: true,
      serviceDate: '2026-12-03',
      createdAt: '2026-12-02T01:30:00Z',
      state: 'ready',
      target: 'target-a',
      bucket: 'zeta',
      secret: '$_privateSentinel-C',
    );
    await _insertItem(
      fixtureStore,
      id: 'item-empty',
      title: 'Gamma',
      visibility: 'visible',
      amount: 2,
      quantity: 1,
      enabled: false,
      serviceDate: '2026-12-04',
      createdAt: '2026-12-04T00:00:00Z',
      state: 'draft',
      target: 'target-b',
      bucket: '',
      secret: '$_privateSentinel-EMPTY',
    );
    await _insertItem(
      fixtureStore,
      id: 'item-null',
      title: 'Omega',
      visibility: 'visible',
      quantity: 3,
      enabled: true,
      serviceDate: '2026-12-05',
      createdAt: '2026-12-05T00:00:00Z',
      target: 'target-b',
      bucket: null,
      secret: '$_privateSentinel-NULL',
    );
    await _insertItem(
      fixtureStore,
      id: 'item-missing',
      title: 'Hidden Row',
      visibility: 'hidden',
      quantity: 4,
      enabled: false,
      serviceDate: '2026-12-06',
      createdAt: '2026-12-06T00:00:00Z',
      state: 'ready',
      target: 'target-a',
      secret: '$_privateSentinel-HIDDEN',
    );

    final member = await fixtureStore.createLocalUser(
      username: 's053-record-member',
      displayName: 'S053 Record Member',
      password: _memberPassword,
    );
    final role = await fixtureStore.createLocalRole(name: 'S053 Record Reader');
    await fixtureStore.assignLocalRole(
      userId: member.userId,
      roleId: role.roleId,
    );
    await fixtureStore.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await fixtureStore.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      operation: 'read',
      effect: 'ALLOW',
      predicate: _condition('visibility', 'visible'),
    );

    // S043 grants are seeded through a separate owner-authenticated repository
    // over the same synthetic workspace. The query service still uses the
    // identity owned by `store`; the fixture does not inject a caller identity.
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      fixturePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final transactions = LocalStoreTransactionCoordinator(
      database,
      fixturePath,
    );
    final policyOwnerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: fixtureClock,
    );
    try {
      await policyOwnerIdentity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final schema = LocalSchemaRepository(
        transactions: transactions,
        identity: policyOwnerIdentity,
      );
      final fieldPolicies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: policyOwnerIdentity,
        schema: schema,
      );
      for (final field in ['title', 'visibility']) {
        await fieldPolicies.setPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Item',
          fieldPath: field,
          operation: 'read',
          effect: 'ALLOW',
        );
      }
    } finally {
      try {
        policyOwnerIdentity.signOutLocalOwner();
      } finally {
        await transactions.close();
      }
    }

    databasePath = fixturePath;
    store = fixtureStore;
    memberRoleId = role.roleId;
    service = LocalApplicationService(fixtureStore);
  });

  test(
    'S053-SORT01 declared scalar fields use typed ascending and descending order',
    () async {
      final decimals = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        sortTerms: const [
          LocalRecordSortTerm(fieldName: 'amount', ascending: true),
        ],
      );
      expect(decimals.records.map((record) => record.recordId), [
        'item-b',
        'item-c',
        'item-a',
        'item-empty',
        'item-missing',
        'item-null',
      ]);

      final integers = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        sortTerms: const [
          LocalRecordSortTerm(fieldName: 'quantity', ascending: false),
        ],
      );
      expect(integers.records.map((record) => record.recordId), [
        'item-a',
        'item-c',
        'item-missing',
        'item-null',
        'item-b',
        'item-empty',
      ]);

      for (final (field, ascending, expected) in [
        (
          'title',
          true,
          [
            'item-b',
            'item-c',
            'item-a',
            'item-empty',
            'item-missing',
            'item-null',
          ],
        ),
        (
          'enabled',
          true,
          [
            'item-b',
            'item-empty',
            'item-missing',
            'item-a',
            'item-c',
            'item-null',
          ],
        ),
        (
          'serviceDate',
          false,
          [
            'item-missing',
            'item-null',
            'item-empty',
            'item-c',
            'item-a',
            'item-b',
          ],
        ),
        (
          'createdAt',
          true,
          [
            'item-a',
            'item-b',
            'item-c',
            'item-empty',
            'item-null',
            'item-missing',
          ],
        ),
        (
          'state',
          true,
          [
            'item-b',
            'item-empty',
            'item-a',
            'item-c',
            'item-missing',
            'item-null',
          ],
        ),
        (
          'target',
          true,
          [
            'item-b',
            'item-c',
            'item-missing',
            'item-a',
            'item-empty',
            'item-null',
          ],
        ),
      ]) {
        final page = await service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: [
            LocalRecordSortTerm(fieldName: field, ascending: ascending),
          ],
        );
        expect(
          page.records.map((record) => record.recordId),
          expected,
          reason: field,
        );
      }
    },
  );

  test(
    'S053-NULL01 null and missing sort last both ways; empty stays distinct',
    () async {
      for (final ascending in [true, false]) {
        final page = await service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: [
            LocalRecordSortTerm(fieldName: 'amount', ascending: ascending),
          ],
        );
        final ids = page.records.map((record) => record.recordId).toList();
        expect(ids.sublist(ids.length - 2), ['item-missing', 'item-null']);
        expect(ids, contains('item-empty'));
      }
      final emptyFirst = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        sortTerms: const [
          LocalRecordSortTerm(fieldName: 'bucket', ascending: true),
        ],
      );
      expect(emptyFirst.records.take(2).map((record) => record.recordId), [
        'item-b',
        'item-empty',
      ]);
    },
  );

  test(
    'S053-TIE01 up to three sort keys have a stable record ID tie break',
    () async {
      final terms = const [
        LocalRecordSortTerm(fieldName: 'amount', ascending: true),
        LocalRecordSortTerm(fieldName: 'title', ascending: false),
        LocalRecordSortTerm(fieldName: 'bucket', ascending: true),
      ];
      final first = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        sortTerms: terms,
      );
      final second = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        sortTerms: terms,
      );
      // Both final rows have null amounts; descending title is the next key.
      expect(first.records.map((record) => record.recordId), [
        'item-b',
        'item-c',
        'item-a',
        'item-empty',
        'item-null',
        'item-missing',
      ]);
      expect(
        second.records.map((record) => record.recordId),
        first.records.map((record) => record.recordId),
      );
    },
  );

  test(
    'S053-PAGE01 concatenated sorted pages have no duplicates or omissions',
    () async {
      final seen = <String>[];
      for (var offset = 0; offset < 6; offset += 2) {
        final page = await service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: const [
            LocalRecordSortTerm(fieldName: 'amount', ascending: true),
            LocalRecordSortTerm(fieldName: 'title', ascending: false),
          ],
          offset: offset,
          limit: 2,
        );
        seen.addAll(page.records.map((record) => record.recordId));
      }
      // Both final rows have null amounts; descending title is the next key.
      expect(seen, [
        'item-b',
        'item-c',
        'item-a',
        'item-empty',
        'item-null',
        'item-missing',
      ]);
      expect(seen.toSet(), hasLength(seen.length));
    },
  );

  test(
    'S053-GROUP01 counts the full authorized filtered set before page slicing',
    () async {
      final page = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: LocalRecordCondition.parse(
          _condition('visibility', 'visible'),
        ),
        groupBy: 'bucket',
        offset: 0,
        limit: 1,
      );
      expect(page.records, hasLength(1));
      expect(page.groupCounts.map((group) => (group.value, group.count)), [
        ('', 2),
        ('zeta', 2),
        (null, 1),
      ]);
      expect(
        page.groupCounts.fold<int>(0, (sum, group) => sum + group.count),
        5,
      );
    },
  );

  test(
    'S053-GROUP02 null and missing share a group while empty is separate',
    () async {
      final result = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        groupBy: 'bucket',
      );
      expect(result.groupCounts.map((group) => (group.value, group.count)), [
        ('', 2),
        ('zeta', 2),
        (null, 2),
      ]);
    },
  );

  test(
    'S053-PERM01 hidden sort and group keys deny before exposing order or counts',
    () async {
      await store.internalAuthenticateLocalUser(
        username: 's053-record-member',
        password: _memberPassword,
      );
      final attempts = <Future<void> Function()>[
        () async {
          await service.queryRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            sortTerms: const [
              LocalRecordSortTerm(fieldName: 'secret', ascending: true),
            ],
          );
        },
        () async {
          await service.queryRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            groupBy: 'secret',
          );
        },
      ];
      for (final attempt in attempts) {
        try {
          await attempt();
          fail('A hidden field must not be used as a sort or group key.');
        } on ExtensionStoreException catch (error) {
          expect(error.code, 'LOCAL_FIELD_PERMISSION_DENIED');
          expect(error.toString(), isNot(contains(_privateSentinel)));
        }
      }
    },
  );

  test(
    'S053-PERM02 group totals exclude S042-denied rows for the current member',
    () async {
      await store.internalAuthenticateLocalUser(
        username: 's053-record-member',
        password: _memberPassword,
      );
      final result = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        groupBy: 'visibility',
      );
      expect(result.groupCounts.map((group) => (group.value, group.count)), [
        ('visible', 5),
      ]);
      expect(
        result.groupCounts.fold<int>(0, (sum, group) => sum + group.count),
        5,
      );
    },
  );

  test('S053-PERM03 S041 record-read denial returns no query result', () async {
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.deny,
    );
    await store.internalAuthenticateLocalUser(
      username: 's053-record-member',
      password: _memberPassword,
    );
    await expectLater(
      service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        groupBy: 'bucket',
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
  });

  test(
    'S053-QUERY01 undeclared keys and more than three sort terms fail closed',
    () async {
      for (final query in [
        () => service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: const [
            LocalRecordSortTerm(fieldName: 'undeclared', ascending: true),
          ],
        ),
        () => service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          groupBy: 'undeclared',
        ),
        () => service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: const [
            LocalRecordSortTerm(fieldName: 'title', ascending: true),
            LocalRecordSortTerm(fieldName: 'amount', ascending: true),
            LocalRecordSortTerm(fieldName: 'quantity', ascending: true),
            LocalRecordSortTerm(fieldName: 'enabled', ascending: true),
          ],
        ),
      ]) {
        await expectLater(query(), throwsArgumentError);
      }
    },
  );

  test(
    'S053-BOUND01 exactly 10,000 in-scope rows return complete group counts',
    () async {
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(
        database,
        databasePath,
      );
      try {
        await _seedInScopeRows(
          transactions,
          count: 9994,
          prefix: 's053-bound-exact',
        );
      } finally {
        await transactions.close();
      }

      final result = await service.queryRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        groupBy: 'visibility',
        limit: 1,
      );
      expect(result.records, hasLength(1));
      expect(result.groupCounts.map((group) => (group.value, group.count)), [
        ('hidden', 1),
        ('visible', 9999),
      ]);
      expect(
        result.groupCounts.fold<int>(0, (sum, group) => sum + group.count),
        10000,
      );
    },
  );

  test(
    'S053-BOUND02 more than 10,000 in-scope candidates fail closed',
    () async {
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(
        database,
        databasePath,
      );
      try {
        await _seedInScopeRows(
          transactions,
          count: 10001,
          prefix: 's053-bound-over',
        );
      } finally {
        await transactions.close();
      }

      await expectLater(
        service.queryRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          sortTerms: const [
            LocalRecordSortTerm(fieldName: 'title', ascending: true),
          ],
          groupBy: 'visibility',
        ),
        throwsA(anything),
      );
    },
  );
}
