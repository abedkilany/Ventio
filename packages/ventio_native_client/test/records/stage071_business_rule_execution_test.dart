// S071 Native adapter source cases. Authored, NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';

const _moduleId = 'com.example.s071_rules';
const _username = 's071_adapter_owner';
const _password = 'S071-native-adapter-owner-password';
const _scope = RecordScope(
  organizationId: 's071-adapter-org',
  companyId: 's071-adapter-company',
  branchId: 's071-adapter-branch',
);

Map<String, dynamic> _assetDefinition({bool lifecycle = true}) => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s071_rules.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  if (lifecycle)
    'documentLifecycle': {
      'stateField': 'documentState',
      'initialState': 'draft',
      'states': [
        {'id': 'draft', 'mutable': true, 'deletable': true},
        {'id': 'submitted', 'mutable': false, 'deletable': false},
      ],
      'transitions': [
        {
          'id': 'submit',
          'from': 'draft',
          'to': 'submitted',
          'permission': 'extension.com_example_s071_rules.asset.submit',
        },
      ],
    },
  'permissions': {
    'read': 'extension.com_example_s071_rules.asset.read',
    'create': 'extension.com_example_s071_rules.asset.create',
    'update': 'extension.com_example_s071_rules.asset.update',
    'delete': 'extension.com_example_s071_rules.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s071_rules.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s071_rules.asset.amount',
    },
    if (lifecycle)
      {
        'name': 'documentState',
        'type': 'enum',
        'required': true,
        'readOnly': true,
        'default': 'draft',
        'label': 'Document state',
        'labelKey': 'extension.com_example_s071_rules.asset.state',
        'enumValues': ['draft', 'submitted'],
        'enumLabels': {
          'draft': {
            'label': 'Draft',
            'labelKey': 'extension.com_example_s071_rules.asset.draft',
          },
          'submitted': {
            'label': 'Submitted',
            'labelKey': 'extension.com_example_s071_rules.asset.submitted',
          },
        },
      },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount', if (lifecycle) 'documentState'],
    'detailFields': ['name', 'amount', if (lifecycle) 'documentState'],
  },
};

Map<String, dynamic> _noteDefinition() => {
  'name': 'Note',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Note',
  'labelKey': 'extension.com_example_s071_rules.note.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s071_rules.note.read',
    'create': 'extension.com_example_s071_rules.note.create',
    'update': 'extension.com_example_s071_rules.note.update',
    'delete': 'extension.com_example_s071_rules.note.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s071_rules.note.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s071_rules.note.amount',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount'],
    'detailFields': ['name', 'amount'],
  },
};

BusinessRuleFieldReference _field(
  String name, {
  String alias = 'asset',
  String docTypeName = 'Asset',
}) => BusinessRuleFieldReference(
  recordAlias: alias,
  moduleId: _moduleId,
  docTypeName: docTypeName,
  fieldName: name,
);

BusinessRuleExpression _fieldExpr(
  String name, {
  String alias = 'asset',
  String docTypeName = 'Asset',
}) => BusinessRuleFieldExpression(
  _field(name, alias: alias, docTypeName: docTypeName),
);

BusinessRuleExpression _literal(BusinessRuleValueType type, Object? value) =>
    BusinessRuleLiteralExpression(type, value);

BusinessRuleExpression _call(
  BusinessRuleOperator operator,
  List<BusinessRuleExpression> arguments,
) => BusinessRuleCallExpression(operator, arguments);

BusinessRuleDefinition _rule({
  required BusinessRuleExpression condition,
  required List<BusinessRuleOperation> operations,
}) => BusinessRuleDefinition(
  id: 's071_rule',
  version: 1,
  condition: condition,
  operations: operations,
);

BusinessRuleSetFieldOperation _setField(
  BusinessRuleFieldReference target,
  BusinessRuleExpression value,
) => BusinessRuleSetFieldOperation(
  target: target,
  value: value,
  permission:
      'extension.com_example_s071_rules.${target.docTypeName.toLowerCase()}.update',
);

LocalBusinessRuleInvocation _invocation(
  Map<String, LocalBusinessRuleRecordBinding> recordsByAlias,
) => LocalBusinessRuleInvocation(recordsByAlias: recordsByAlias);

LocalBusinessRuleRecordBinding _binding(
  String recordId, {
  String docTypeName = 'Asset',
  int revision = 1,
}) => LocalBusinessRuleRecordBinding(
  moduleId: _moduleId,
  docTypeName: docTypeName,
  recordId: recordId,
  expectedRevision: revision,
);

LocalBusinessRuleBatchRequest _request(
  BusinessRuleDefinition definition,
  Iterable<LocalBusinessRuleInvocation> invocations, {
  RecordScope scope = _scope,
}) => LocalBusinessRuleBatchRequest(
  definition: definition,
  scope: scope,
  invocations: invocations,
);

class _Fixture {
  _Fixture(this.directory, this.store);
  final Directory directory;
  final LocalExtensionStore store;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s071_adapter_');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S071 rule adapter workspace',
    ownerDisplayName: 'S071 Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S071 business rules',
    description: 'Synthetic Native business-rule adapter fixture.',
  );
  await store.saveDocType(_assetDefinition());
  await store.saveDocType(_noteDefinition());
  await store.activate(_moduleId);
  return _Fixture(directory, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

Future<LocalExtensionRecord> _createAsset(
  LocalExtensionStore store,
  String recordId,
  int amount,
) => store.createRecord(
  moduleId: _moduleId,
  docTypeName: 'Asset',
  scope: _scope,
  recordId: recordId,
  values: {'name': recordId, 'amount': amount},
);

Future<LocalExtensionRecord> _createNote(
  LocalExtensionStore store,
  String recordId,
  int amount,
) => store.createRecord(
  moduleId: _moduleId,
  docTypeName: 'Note',
  scope: _scope,
  recordId: recordId,
  values: {'name': recordId, 'amount': amount},
);

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S071-NATIVE-EXEC01 service applies one validated rule atomically',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(
          fixture.store,
          '4d9a0710-0001-4000-8000-000000000001',
          2,
        );
        final rule = _rule(
          condition: _call(BusinessRuleOperator.greaterThan, [
            _fieldExpr('amount'),
            _literal(BusinessRuleValueType.integer, 0),
          ]),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 8),
            ),
          ],
        );
        final report = await LocalApplicationService(fixture.store)
            .applyBusinessRuleBatch(
              request: _request(rule, [
                _invocation({
                  'asset': _binding('4d9a0710-0001-4000-8000-000000000001'),
                }),
              ]),
            );

        expect(report.committed, isTrue);
        expect(report.succeeded, 1);
        expect(report.failed, 0);
        expect(report.rows.single.status, 'SUCCEEDED');
        expect(report.rows.single.changedRecords, 1);
        final saved = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: '4d9a0710-0001-4000-8000-000000000001',
          scope: _scope,
        );
        expect(saved?.values['amount'], 8);
        expect(saved?.revision, 2);
        final history = await LocalRecordRevisionHistoryService(fixture.store)
            .readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: '4d9a0710-0001-4000-8000-000000000001',
            );
        expect(history.map((entry) => entry.reason), [
          'record.update',
          'record.create',
        ]);
        final audit = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          audit
              .where(
                (entry) =>
                    entry.targetId == '4d9a0710-0001-4000-8000-000000000001',
              )
              .map((entry) => entry.action),
          ['record.update', 'record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC02 cross-alias invocations use their own snapshots',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(fixture.store, 'asset-a', 1);
        await _createNote(fixture.store, 'note-a', 5);
        await _createAsset(fixture.store, 'asset-b', 2);
        await _createNote(fixture.store, 'note-b', 8);
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _fieldExpr('amount', alias: 'note', docTypeName: 'Note'),
            ),
            _setField(
              _field('amount', alias: 'note', docTypeName: 'Note'),
              _fieldExpr('amount'),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({
              'asset': _binding('asset-a'),
              'note': _binding('note-a', docTypeName: 'Note'),
            }),
            _invocation({
              'asset': _binding('asset-b'),
              'note': _binding('note-b', docTypeName: 'Note'),
            }),
          ]),
        );

        expect(report.committed, isTrue);
        expect(report.succeeded, 2);
        expect(report.rows.map((row) => row.changedRecords), [2, 2]);
        final assetA = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-a',
          scope: _scope,
        );
        final noteA = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Note',
          recordId: 'note-a',
          scope: _scope,
        );
        final assetB = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-b',
          scope: _scope,
        );
        final noteB = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Note',
          recordId: 'note-b',
          scope: _scope,
        );
        expect([assetA?.values['amount'], noteA?.values['amount']], [5, 1]);
        expect([assetB?.values['amount'], noteB?.values['amount']], [8, 2]);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC03 false condition reports skip without writes',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(fixture.store, 'asset-false', 2);
        final rule = _rule(
          condition: _call(BusinessRuleOperator.greaterThan, [
            _fieldExpr('amount'),
            _literal(BusinessRuleValueType.integer, 99),
          ]),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 50),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );

        expect(report.committed, isTrue);
        expect(report.succeeded, 0);
        expect(report.skipped, 1);
        expect(report.rows.single.status, 'CONDITION_FALSE');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 2);
        expect(unchanged?.revision, 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC04 current schema rejects a removed rule field',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(fixture.store, 'asset-schema', 2);
        final rule = _rule(
          condition: _call(BusinessRuleOperator.equal, [
            _fieldExpr('missingField'),
            _literal(BusinessRuleValueType.text, 'x'),
          ]),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 4),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding('asset-schema')}),
          ]),
        );
        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'INVALID_BUSINESS_RULE');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-schema',
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 2);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC05 stale binding revision fails before effect',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(fixture.store, 'asset-stale', 2);
        await fixture.store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
          expectedRevision: 1,
          values: const {'amount': 3},
        );
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 40),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId, revision: 1)}),
          ]),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.errorCode, 'REVISION_CONFLICT');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 3);
        expect(unchanged?.revision, 2);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test('S071-NATIVE-EXEC06 active role denial prevents rule writes', () async {
    final fixture = await _openFixture();
    try {
      final record = await _createAsset(fixture.store, 'asset-denied', 2);
      final member = await fixture.store.createLocalUser(
        username: 's071_rule_reader',
        displayName: 'S071 Reader',
        password: 'S071-reader-password',
      );
      final role = await fixture.store.createLocalRole(
        name: 'S071 Rule Reader',
      );
      await fixture.store.assignLocalRole(
        userId: member.userId,
        roleId: role.roleId,
      );
      fixture.store.signOutLocalOwner();
      await fixture.store.internalAuthenticateLocalUser(
        username: 's071_rule_reader',
        password: 'S071-reader-password',
      );
      final rule = _rule(
        condition: _literal(BusinessRuleValueType.boolean, true),
        operations: [
          _setField(
            _field('amount'),
            _literal(BusinessRuleValueType.integer, 20),
          ),
        ],
      );
      final report = await fixture.store.applyBusinessRuleBatch(
        request: _request(rule, [
          _invocation({'asset': _binding(record.recordId)}),
        ]),
      );

      expect(report.committed, isFalse);
      expect(report.rows.single.status, 'FAILED');
      expect(report.rows.single.errorCode, 'LOCAL_PERMISSION_DENIED');
      fixture.store.signOutLocalOwner();
      await fixture.store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      final unchanged = await fixture.store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: record.recordId,
        scope: _scope,
      );
      expect(unchanged?.values['amount'], 2);
      expect(unchanged?.revision, 1);
    } finally {
      await _closeFixture(fixture);
    }
  });

  test(
    'S071-NATIVE-EXEC07 later lifecycle denial rolls back earlier writes',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(
          fixture.store,
          '4d9a0710-0002-4000-8000-000000000002',
          2,
        );
        final locked = await _createAsset(fixture.store, 'asset-locked', 3);
        final submitted = await fixture.store.transitionDocument(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: locked.recordId,
          scope: _scope,
          transitionId: 'submit',
          expectedRevision: locked.revision,
        );
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 77),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({
              'asset': _binding('4d9a0710-0002-4000-8000-000000000002'),
            }),
            _invocation({
              'asset': _binding('asset-locked', revision: submitted.revision),
            }),
          ]),
        );

        expect(report.committed, isFalse);
        expect(report.succeeded, 0);
        expect(report.failed, 1);
        expect(report.rows.map((row) => row.status), ['ROLLED_BACK', 'FAILED']);
        expect(report.rows.last.errorCode, 'DOCUMENT_NOT_MUTABLE');
        final draft = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: '4d9a0710-0002-4000-8000-000000000002',
          scope: _scope,
        );
        final lockedAfter = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
          scope: _scope,
        );
        expect(draft?.values['amount'], 2);
        expect(draft?.revision, 1);
        expect(lockedAfter?.values['documentState'], 'submitted');
        expect(lockedAfter?.revision, submitted.revision);
        final draftHistory =
            await LocalRecordRevisionHistoryService(fixture.store).readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: '4d9a0710-0002-4000-8000-000000000002',
            );
        expect(draftHistory.map((entry) => entry.reason), ['record.create']);
        final events = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          events.where(
            (event) => event.targetId == '4d9a0710-0002-4000-8000-000000000002',
          ),
          hasLength(1),
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC08 malformed declarations and duplicate targets fail closed',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(fixture.store, 'asset-malformed', 2);
        final malformed = _rule(
          condition: _literal(BusinessRuleValueType.boolean, 'not-boolean'),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
          ],
        );
        final invalid = await fixture.store.applyBusinessRuleBatch(
          request: _request(malformed, [
            _invocation({'asset': _binding('asset-malformed')}),
          ]),
        );
        expect(invalid.committed, isFalse);
        expect(invalid.rows.single.errorCode, 'INVALID_BUSINESS_RULE');

        final valid = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
          ],
        );
        final duplicate = await fixture.store.applyBusinessRuleBatch(
          request: _request(valid, [
            _invocation({'asset': _binding('asset-malformed')}),
            _invocation({'asset': _binding('asset-malformed')}),
          ]),
        );
        expect(duplicate.committed, isFalse);
        expect(
          duplicate.rows.first.errorCode,
          'DUPLICATE_BUSINESS_RULE_TARGET',
        );

        final duplicateAliasesRule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount', alias: 'asset'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
            _setField(
              _field('amount', alias: 'other'),
              _literal(BusinessRuleValueType.integer, 10),
            ),
          ],
        );
        final duplicateAliases = await fixture.store.applyBusinessRuleBatch(
          request: _request(duplicateAliasesRule, [
            _invocation({
              'asset': _binding('asset-malformed'),
              'other': _binding('asset-malformed'),
            }),
          ]),
        );
        expect(duplicateAliases.committed, isFalse);
        expect(
          duplicateAliases.rows.first.errorCode,
          'DUPLICATE_BUSINESS_RULE_BINDING',
        );
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-malformed',
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 2);
        expect(unchanged?.revision, 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC09 repeat invocation has stable ordered results',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(fixture.store, 'asset-replay-a', 1);
        await _createAsset(fixture.store, 'asset-replay-b', 1);
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('name'),
              _literal(BusinessRuleValueType.text, 'Replayed'),
            ),
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 6),
            ),
          ],
        );
        Future<LocalBusinessRuleBatchReport> apply(String id) =>
            fixture.store.applyBusinessRuleBatch(
              request: _request(rule, [
                _invocation({'asset': _binding(id)}),
              ]),
            );
        final first = await apply('asset-replay-a');
        final second = await apply('asset-replay-b');

        expect(first.committed, isTrue);
        expect(second.committed, isTrue);
        expect(first.rows.map((row) => row.status), ['SUCCEEDED']);
        expect(second.rows.map((row) => row.status), ['SUCCEEDED']);
        for (final id in ['asset-replay-a', 'asset-replay-b']) {
          final record = await fixture.store.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: id,
            scope: _scope,
          );
          expect(record?.values['name'], 'Replayed');
          expect(record?.values['amount'], 6);
          expect(record?.revision, 2);
        }
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC10 unavailable scoped bindings cannot read out of scope',
    () async {
      final fixture = await _openFixture();
      try {
        await _createAsset(fixture.store, 'asset-other-scope', 2);
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
          ],
        );
        final otherScope = const RecordScope(
          organizationId: 'different-org',
          companyId: 'different-company',
          branchId: 'different-branch',
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding('asset-other-scope')}),
          ], scope: otherScope),
        );
        expect(report.committed, isFalse);
        expect(report.rows.single.errorCode, 'LOCAL_RECORD_PERMISSION_DENIED');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC11 failed assertion aborts before later effects',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(fixture.store, 'asset-assert', 2);
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            BusinessRuleAssertOperation(
              _call(BusinessRuleOperator.greaterThan, [
                _fieldExpr('amount'),
                _literal(BusinessRuleValueType.integer, 99),
              ]),
              'amount_below_minimum',
            ),
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 10),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'amount_below_minimum');
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['amount'], 2);
        expect(unchanged?.revision, 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC12 batches above the invocation bound fail closed',
    () async {
      final fixture = await _openFixture();
      try {
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
          ],
        );
        final invocation = _invocation({'asset': _binding('asset-limit')});
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, List.filled(101, invocation)),
        );

        expect(report.committed, isFalse);
        expect(report.attempted, 101);
        expect(report.failed, 101);
        expect(report.rows, hasLength(100));
        expect(
          report.rows.every(
            (row) => row.errorCode == 'BUSINESS_RULE_BATCH_LIMIT',
          ),
          isTrue,
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC13 unchanged patches report no changed records',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(fixture.store, 'asset-noop', 2);
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 2),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );

        expect(report.committed, isTrue);
        expect(report.rows.single.status, 'SUCCEEDED');
        expect(report.rows.single.changedRecords, 0);
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.revision, record.revision);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC14 transaction denial persists a redacted audit event',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(
          fixture.store,
          '4d9a0710-0014-4000-8000-000000000014',
          2,
        );
        final member = await fixture.store.createLocalUser(
          username: 's071_rule_policy_reader',
          displayName: 'S071 Policy Reader',
          password: 'S071-policy-reader-password',
        );
        final role = await fixture.store.createLocalRole(
          name: 'S071 Policy Reader',
        );
        await fixture.store.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.update',
          effect: LocalPermissionEffect.allow,
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's071_rule_policy_reader',
          password: 'S071-policy-reader-password',
        );
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          // Read-only rules can reach row policy without an extension write
          // declaration. The owner-only write gate must not mask this check.
          operations: [
            BusinessRuleAssertOperation(
              _call(BusinessRuleOperator.greaterThan, [
                _fieldExpr('amount'),
                _literal(BusinessRuleValueType.integer, 0),
              ]),
              'amount_below_minimum',
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'LOCAL_RECORD_PERMISSION_DENIED');
        fixture.store.signOutLocalOwner();
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final denials =
            (await LocalAuditTrailService(fixture.store).readRecent(limit: 100))
                .where(
                  (event) =>
                      event.actorUserId == member.userId &&
                      event.action == 'authorization.denied' &&
                      event.targetKind == 'record' &&
                      event.reasonCode == 'local_policy_unavailable',
                )
                .toList();
        expect(denials, hasLength(1));
        expect(denials.single.targetId, isNull);
        expect(denials.single.outcome, LocalAuditOutcome.denied);
        expect(denials.single.correlationId, isNotEmpty);
        // Prove the same rule and binding are valid under an admitted identity.
        final admitted = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );
        expect(admitted.committed, isTrue);
        expect(admitted.rows.single.status, 'SUCCEEDED');
        expect(admitted.rows.single.changedRecords, 0);
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.revision, record.revision);
        expect(unchanged?.values['amount'], 2);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S071-NATIVE-EXEC15 update denial sanitizes nested audit targets',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await _createAsset(
          fixture.store,
          '4d9a0710-0015-4000-8000-000000000015',
          2,
        );
        final directRecord = await _createAsset(
          fixture.store,
          'asset-update-private',
          2,
        );
        final member = await fixture.store.createLocalUser(
          username: 's071_rule_update_reader',
          displayName: 'S071 Update Reader',
          password: 'S071-update-reader-password',
        );
        final role = await fixture.store.createLocalRole(
          name: 'S071 Update Reader',
        );
        await fixture.store.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.update',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRecordPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
          effect: 'ALLOW',
          predicate: const {'op': 'true'},
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's071_rule_update_reader',
          password: 'S071-update-reader-password',
        );
        final visible = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(visible?.recordId, record.recordId);
        // Independently exercise the row update policy. The rule writer must
        // fail before entering that nested write under the owner-only contract.
        await expectLater(
          fixture.store.updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: directRecord.recordId,
            scope: _scope,
            expectedRevision: directRecord.revision,
            values: const {'amount': 9},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_RECORD_PERMISSION_DENIED',
            ),
          ),
        );
        final rule = _rule(
          condition: _literal(BusinessRuleValueType.boolean, true),
          operations: [
            _setField(
              _field('amount'),
              _literal(BusinessRuleValueType.integer, 9),
            ),
          ],
        );
        final report = await fixture.store.applyBusinessRuleBatch(
          request: _request(rule, [
            _invocation({'asset': _binding(record.recordId)}),
          ]),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'LOCAL_PERMISSION_DENIED');
        fixture.store.signOutLocalOwner();
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final denials =
            (await LocalAuditTrailService(fixture.store).readRecent(limit: 100))
                .where(
                  (event) =>
                      event.actorUserId == member.userId &&
                      event.action == 'authorization.denied' &&
                      event.targetKind == 'record',
                )
                .toList();
        expect(denials, hasLength(2));
        expect(
          denials.map((event) => event.reasonCode),
          unorderedEquals([
            'local_policy_unavailable',
            'local_permission_denied',
          ]),
        );
        for (final denial in denials) {
          expect(denial.targetId, isNull);
          expect(denial.outcome, LocalAuditOutcome.denied);
          expect(denial.correlationId, isNotEmpty);
        }
        expect(
          denials.map((event) => event.correlationId).toSet(),
          hasLength(2),
        );
        for (final original in [record, directRecord]) {
          final unchanged = await fixture.store.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: original.recordId,
            scope: _scope,
          );
          expect(unchanged?.revision, original.revision);
          expect(unchanged?.values['amount'], 2);
        }
      } finally {
        await _closeFixture(fixture);
      }
    },
  );
}
