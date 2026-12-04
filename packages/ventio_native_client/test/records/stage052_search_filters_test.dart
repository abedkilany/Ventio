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

// S052 typed local-query source assertions. All cases remain NOT_RUN under
// D-005. Fixtures use only a disposable local SQLite workspace.
const _moduleId = 'com.example.s052_search_filters';
const _ownerPassword = 'S052-Local-Owner-Password-2026!';
const _memberPassword = 'S052-Local-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's052-org',
  companyId: 's052-company',
  branchId: 's052-branch',
);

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
      'extension.com_example_s052_search_filters.item.${name.toLowerCase()}',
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
  'labelKey': 'extension.com_example_s052_search_filters.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s052_search_filters.item.read',
    'create': 'extension.com_example_s052_search_filters.item.create',
    'update': 'extension.com_example_s052_search_filters.item.update',
    'delete': 'extension.com_example_s052_search_filters.item.delete',
  },
  'fields': [
    _field('title', 'text', required: true),
    _field('amount', 'decimal', precision: 2),
    _field('count', 'integer'),
    _field('serviceDate', 'date'),
    _field('createdAt', 'datetime'),
    _field('enabled', 'boolean'),
    _field(
      'state',
      'enum',
      enumValues: ['draft', 'ready'],
      enumLabels: {
        'draft': {
          'label': 'Draft',
          'labelKey': 'extension.com_example_s052_search_filters.state.draft',
        },
        'ready': {
          'label': 'Ready',
          'labelKey': 'extension.com_example_s052_search_filters.state.ready',
        },
      },
    ),
    _field('target', 'reference', referenceTo: 'Target'),
    _field('memo', 'text'),
    _field('visibility', 'text', required: true),
    _field('secret', 'text'),
  ],
  'ui': {
    'listColumns': ['title', 'amount'],
    'formFields': [
      'title',
      'amount',
      'count',
      'serviceDate',
      'createdAt',
      'visibility',
    ],
    'detailFields': ['title', 'amount', 'count', 'serviceDate', 'createdAt'],
  },
};

Map<String, dynamic> _targetDocType() => {
  'name': 'Target',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Target',
  'labelKey': 'extension.com_example_s052_search_filters.target.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s052_search_filters.target.read',
    'create': 'extension.com_example_s052_search_filters.target.create',
    'update': 'extension.com_example_s052_search_filters.target.update',
    'delete': 'extension.com_example_s052_search_filters.target.delete',
  },
  'fields': [_field('name', 'text', required: true)],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Map<String, dynamic> _condition(
  String op, {
  String? field,
  Object? value,
  List<Object?>? children,
}) => {
  'op': op,
  'field': ?field,
  'children': ?children,
  if (!const {'and', 'or', 'isNull', 'notNull'}.contains(op)) 'value': value,
};

LocalRecordCondition _parsed(Object? source) =>
    LocalRecordCondition.parse(source);

Future<void> _insertItem(
  LocalExtensionStore store, {
  required String id,
  required String title,
  required String visibility,
  num? amount,
  int? count,
  String? serviceDate,
  String? createdAt,
  bool? enabled,
  String? state,
  String? target,
  Object? memo,
  String? secret,
}) => store.createRecord(
  moduleId: _moduleId,
  docTypeName: 'Item',
  recordId: id,
  scope: _scope,
  values: {
    'title': title,
    'visibility': visibility,
    'amount': ?amount,
    'count': ?count,
    'serviceDate': ?serviceDate,
    'createdAt': ?createdAt,
    'enabled': ?enabled,
    'state': ?state,
    'target': ?target,
    if (memo != null || (id == 'item-null')) 'memo': memo,
    'secret': ?secret,
  },
);

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService service;

  DateTime ownerClock() => DateTime.utc(2026, 12, 2, 10);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s052_filters_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      singleInstance: false,
      clock: ownerClock,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S052 search workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S052 Search and Filters',
      description: 'Synthetic typed-query acceptance fixture.',
    );
    await store.saveDocType(_targetDocType());
    await store.saveDocType(_itemDocType());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Target',
      recordId: 'target-a',
      scope: _scope,
      values: {'name': 'Target A'},
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Target',
      recordId: 'target-b',
      scope: _scope,
      values: {'name': 'Target B'},
    );
    await _insertItem(
      store,
      id: 'item-a',
      title: 'Alpha Needle',
      visibility: 'visible',
      amount: 1.1,
      count: 1,
      serviceDate: '2026-12-01',
      createdAt: '2026-12-01T23:30:00-02:00',
      enabled: true,
      state: 'draft',
      target: 'target-a',
      memo: null,
      secret: 'S052-PRIVATE-SENTINEL-A',
    );
    await _insertItem(
      store,
      id: 'item-b',
      title: 'alpha needle',
      visibility: 'visible',
      amount: 2.2,
      count: 2,
      serviceDate: '2026-12-02',
      createdAt: '2026-12-02T01:30:00Z',
      enabled: false,
      state: 'ready',
      target: 'target-b',
      secret: 'S052-PRIVATE-SENTINEL-B',
    );
    await _insertItem(
      store,
      id: 'item-c',
      title: 'Beta [x] OR 1=1',
      visibility: 'hidden',
      amount: 10,
      count: 3,
      serviceDate: '2026-12-03',
      createdAt: '2026-12-02T02:30:00Z',
      enabled: true,
      state: 'ready',
      target: 'target-a',
      memo: '',
      secret: 'S052-PRIVATE-SENTINEL-C',
    );
    await _insertItem(
      store,
      id: 'item-null',
      title: 'Gamma',
      visibility: 'visible',
      amount: 1.2,
      count: 4,
      serviceDate: '2026-12-04',
      createdAt: '2026-12-02T03:30:00Z',
      enabled: false,
      state: 'draft',
      target: 'target-b',
      secret: 'S052-PRIVATE-SENTINEL-D',
    );

    final member = await store.createLocalUser(
      username: 's052-record-member',
      displayName: 'S052 Record Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S052 Record Reader');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'eq', 'field': 'visibility', 'value': 'visible'},
    );

    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final transactions = LocalStoreTransactionCoordinator(
      database,
      databasePath,
    );
    final policyOwnerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: ownerClock,
    );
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
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      fieldPath: 'title',
      operation: 'read',
      effect: 'ALLOW',
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      fieldPath: 'visibility',
      operation: 'read',
      effect: 'ALLOW',
    );
    policyOwnerIdentity.signOutLocalOwner();
    await transactions.close();

    service = LocalApplicationService(store);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S052-TYPE-01 typed scalar operators use declared field types',
    () async {
      final exactDecimal = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('eq', field: 'amount', value: 1.1)),
      );
      expect(exactDecimal.map((row) => row.recordId), ['item-a']);

      final overOneTen = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('gt', field: 'amount', value: 1.1)),
      );
      expect(overOneTen.map((row) => row.recordId), [
        'item-b',
        'item-c',
        'item-null',
      ]);

      final dateRange = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition(
            'and',
            children: [
              _condition('gte', field: 'serviceDate', value: '2026-12-02'),
              _condition('lt', field: 'serviceDate', value: '2026-12-04'),
            ],
          ),
        ),
      );
      expect(dateRange.map((row) => row.recordId), ['item-b', 'item-c']);

      final sameInstant = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition('eq', field: 'createdAt', value: '2026-12-02T01:30:00Z'),
        ),
      );
      expect(sameInstant.map((row) => row.recordId), ['item-a', 'item-b']);

      for (final assertion in [
        ('enabled', true, ['item-a', 'item-c']),
        ('state', 'ready', ['item-b', 'item-c']),
        ('target', 'target-a', ['item-a', 'item-c']),
      ]) {
        final rows = await service.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          condition: _parsed(
            _condition('eq', field: assertion.$1, value: assertion.$2),
          ),
        );
        expect(rows.map((row) => row.recordId), assertion.$3);
      }
    },
  );

  test(
    'S052-SEM-01 text, empty, null, and global search semantics are explicit',
    () async {
      final exactCase = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition('eq', field: 'title', value: 'Alpha Needle'),
        ),
      );
      expect(exactCase.map((row) => row.recordId), ['item-a']);

      final insensitiveContains = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition('contains', field: 'title', value: 'ALPHA'),
        ),
      );
      expect(insensitiveContains.map((row) => row.recordId), [
        'item-a',
        'item-b',
      ]);

      final nulls = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('isNull', field: 'memo')),
      );
      expect(nulls.map((row) => row.recordId), [
        'item-a',
        'item-b',
        'item-null',
      ]);
      final empty = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('eq', field: 'memo', value: '')),
      );
      expect(empty.map((row) => row.recordId), ['item-c']);
      final nonNull = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('notNull', field: 'memo')),
      );
      expect(nonNull.map((row) => row.recordId), ['item-c']);

      final searchAndCondition = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        search: 'needle',
        condition: _parsed(_condition('eq', field: 'state', value: 'ready')),
      );
      expect(searchAndCondition.map((row) => row.recordId), ['item-b']);
      final blankSearch = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        search: '   ',
      );
      expect(blankSearch, hasLength(4));
    },
  );

  test(
    'S052-COMPOSE-01 AND/OR groups compose and preflight every branch',
    () async {
      final rows = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition(
            'and',
            children: [
              _condition(
                'or',
                children: [
                  _condition('eq', field: 'state', value: 'draft'),
                  _condition('eq', field: 'state', value: 'ready'),
                ],
              ),
              _condition('gte', field: 'amount', value: 2.2),
            ],
          ),
        ),
      );
      expect(rows.map((row) => row.recordId), ['item-b', 'item-c']);

      await expectLater(
        service.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          condition: _parsed(
            _condition(
              'or',
              children: [
                _condition('eq', field: 'title', value: 'Alpha Needle'),
                _condition('eq', field: 'missingField', value: 'never'),
              ],
            ),
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'S052-FIELD-01 and S052-ROW-01 deny before filter or search evaluation',
    () async {
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's052-record-member',
        password: _memberPassword,
      );
      final visibleRows = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(_condition('contains', field: 'title', value: 'a')),
        sortField: 'title',
        ascending: true,
      );
      // Legacy ascending text sort is case-sensitive: Alpha, Gamma, alpha.
      expect(visibleRows.map((row) => row.recordId), [
        'item-a',
        'item-null',
        'item-b',
      ]);
      expect(visibleRows.any((row) => row.recordId == 'item-c'), isFalse);
      expect(visibleRows.toString(), isNot(contains('S052-PRIVATE-SENTINEL')));

      final hiddenSentinelSearch = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        search: 'S052-PRIVATE-SENTINEL-C',
      );
      expect(hiddenSentinelSearch, isEmpty);

      for (final condition in [
        _condition('eq', field: 'secret', value: 'S052-PRIVATE-SENTINEL-A'),
        _condition(
          'or',
          children: [
            _condition('eq', field: 'title', value: 'Alpha Needle'),
            _condition('eq', field: 'secret', value: 'S052-PRIVATE-SENTINEL-A'),
          ],
        ),
      ]) {
        await expectLater(
          service.listRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            condition: _parsed(condition),
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_FIELD_PERMISSION_DENIED',
            ),
          ),
        );
      }
    },
  );

  test(
    'S052-INJECT-01 treats wildcard and SQL-shaped text as literal values',
    () async {
      final before = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
      );
      final literal = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition('eq', field: 'title', value: "Beta [x] OR 1=1' -- %_"),
        ),
      );
      expect(literal, isEmpty);
      final after = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
      );
      expect(
        after.map((row) => row.recordId),
        before.map((row) => row.recordId),
      );
      expect(after, hasLength(4));
    },
  );

  test(
    'S052-INVALID-01 rejects malformed trees, unsupported operators and values',
    () async {
      final invalidTrees = <Object?>[
        null,
        42,
        {'op': 'and', 'children': <Object?>[]},
        {
          'op': 'xor',
          'children': [_condition('eq', field: 'title', value: 'x')],
        },
        {'op': 'isNull', 'field': 'title', 'value': true},
        _condition('eq', field: 'amount', value: double.nan),
        _condition('in', field: 'state', value: <String>[]),
        _condition('contains', field: 'title', value: ''),
        _condition('startsWith', field: 'title', value: ''),
      ];
      for (final source in invalidTrees) {
        expect(() => _parsed(source), throwsArgumentError);
      }

      for (final condition in [
        _condition('contains', field: 'amount', value: '1.1'),
        _condition('eq', field: 'count', value: 1.5),
        _condition('eq', field: 'serviceDate', value: '2026-02-30'),
        _condition('eq', field: 'createdAt', value: '2026-12-02T01:30:00'),
      ]) {
        await expectLater(
          service.listRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            condition: _parsed(condition),
          ),
          throwsArgumentError,
        );
      }

      for (final condition in [
        _condition(
          'in',
          field: 'state',
          value: List<String>.generate(101, (i) => '$i'),
        ),
        _condition(
          'eq',
          field: 'title',
          value: List<String>.filled(4097, 'x').join(),
        ),
      ]) {
        expect(() => _parsed(condition), throwsArgumentError);
      }
    },
  );

  test(
    'S052-BOUNDS-01 bounds full query text, tree shape, and scoped scan',
    () async {
      final maximumSearch = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        search: List<String>.filled(256, 'x').join(),
      );
      expect(maximumSearch, isEmpty);
      await expectLater(
        service.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          search: List<String>.filled(257, 'x').join(),
        ),
        throwsArgumentError,
      );

      Object deep = _condition('eq', field: 'title', value: 'x');
      for (var index = 0; index < 7; index++) {
        deep = _condition('and', children: [deep]);
      }
      expect(() => _parsed(deep), returnsNormally);
      deep = _condition('and', children: [deep]);
      expect(() => _parsed(deep), throwsArgumentError);

      final maximumTree = _condition(
        'and',
        children: List<Object?>.generate(
          127,
          (_) => _condition('eq', field: 'title', value: 'x'),
        ),
      );
      expect(() => _parsed(maximumTree), returnsNormally);
      final excessiveTree = _condition(
        'and',
        children: List<Object?>.generate(
          128,
          (_) => _condition('eq', field: 'title', value: 'x'),
        ),
      );
      expect(() => _parsed(excessiveTree), throwsArgumentError);

      final maximumIn = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition(
            'in',
            field: 'state',
            value: List<String>.filled(100, 'ready'),
          ),
        ),
      );
      expect(maximumIn.map((row) => row.recordId), ['item-b', 'item-c']);

      final maximumLiteral = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition(
            'eq',
            field: 'title',
            value: List<String>.filled(4096, 'x').join(),
          ),
        ),
      );
      expect(maximumLiteral, isEmpty);

      Future<void> insertScanCandidates(int start, int count) async {
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          await database.transaction((transaction) async {
            final batch = transaction.batch();
            for (var index = start; index < start + count; index++) {
              const stamp = '2026-12-02T10:00:00.000Z';
              batch.insert(localRecordsTableName, {
                'record_id': 'scan-${index.toString().padLeft(5, '0')}',
                'module_id': _moduleId,
                'doctype_name': 'Item',
                'organization_id': _scope.organizationId,
                'company_id': _scope.companyId,
                'branch_id': _scope.branchId,
                'data_json': jsonEncode({
                  'title': 'scan candidate',
                  'visibility': 'visible',
                }),
                'schema_version': 1,
                'revision': 1,
                'sync_state': 'LOCAL_ONLY',
                'authority_state': 'LOCAL_ONLY',
                'document_status': 0,
                'is_deleted': 0,
                'created_at_utc': stamp,
                'updated_at_utc': stamp,
              });
            }
            await batch.commit(noResult: true);
          });
        } finally {
          await database.close();
        }
      }

      await insertScanCandidates(0, 9996);
      final atScanLimit = await service.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        condition: _parsed(
          _condition('eq', field: 'title', value: 'not-present'),
        ),
      );
      expect(atScanLimit, isEmpty);
      await insertScanCandidates(9996, 5);

      await expectLater(
        service.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          condition: _parsed(
            _condition('eq', field: 'title', value: 'does-not-match'),
          ),
        ),
        throwsArgumentError,
      );
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    'S052-PAGE-01 applies conditions before S049 offset and stable ties',
    () async {
      final pages = <String>[];
      for (var offset = 0; offset < 4; offset += 2) {
        final rows = await service.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Item',
          scope: _scope,
          condition: _parsed(
            _condition('eq', field: 'visibility', value: 'visible'),
          ),
          sortField: 'count',
          ascending: true,
          offset: offset,
          limit: 2,
        );
        pages.addAll(rows.map((row) => row.recordId));
      }
      expect(pages, ['item-a', 'item-b', 'item-null']);
      expect(pages.toSet(), hasLength(pages.length));
    },
  );

  test(
    'S052-LOCAL-01 uses only standalone local state and preserves legacy listRecords',
    () async {
      expect(await store.getHostProfile(), isNull);
      final legacy = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        filterField: 'title',
        filterContains: 'needle',
      );
      expect(legacy.map((row) => row.recordId), ['item-a', 'item-b']);
      expect(legacy.every((row) => row.authorityState == 'LOCAL_ONLY'), isTrue);
    },
  );
}
