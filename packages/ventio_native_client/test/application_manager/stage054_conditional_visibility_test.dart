import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

// S054 parser, persistence, and trusted-service source assertions. Every
// definition remains NOT_RUN under D-005.
const _module = 'com.example.s054_conditions';
const _scope = RecordScope(
  organizationId: 's054-org',
  companyId: 's054-company',
  branchId: 's054-branch',
);
const _ownerPassword = 'S054-Conditional-Owner-2026!';

Map<String, dynamic> _leaf(String op, String field, [Object? value]) => {
  'version': 1,
  'op': op,
  'field': field,
  if (op == 'eq' || op == 'ne') 'value': value,
};

Map<String, dynamic> _group(String op, List<Map<String, dynamic>> children) => {
  'version': 1,
  'op': op,
  'children': children,
};

Map<String, dynamic> _target({
  String field = 'details',
  Map<String, dynamic>? visibleWhen,
  Map<String, dynamic>? enabledWhen,
  Map<String, dynamic>? requiredWhen,
}) => {
  'field': field,
  'visibleWhen': ?visibleWhen,
  'enabledWhen': ?enabledWhen,
  'requiredWhen': ?requiredWhen,
};

Map<String, dynamic> _docType({
  List<Map<String, dynamic>>? conditions,
  bool detailsStaticallyRequired = false,
  bool includeSecretInForm = true,
}) => {
  'name': 'Order',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': 'extension.com_example_s054_conditions.order.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s054_conditions.order.read',
    'create': 'extension.com_example_s054_conditions.order.create',
    'update': 'extension.com_example_s054_conditions.order.update',
  },
  'fields': <Map<String, dynamic>>[
    {
      'name': 'status',
      'type': 'text',
      'required': true,
      'maxLength': 40,
      'label': 'Status',
      'labelKey': 'extension.com_example_s054_conditions.order.status',
    },
    {
      'name': 'details',
      'type': 'text',
      'required': detailsStaticallyRequired,
      'maxLength': 120,
      'label': 'Details',
      'labelKey': 'extension.com_example_s054_conditions.order.details',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Private gate',
      'labelKey': 'extension.com_example_s054_conditions.order.private_gate',
    },
  ],
  'ui': {
    'listColumns': ['status'],
    'formFields': ['status', 'details', if (includeSecretInForm) 'secret'],
    'formSections': [
      {
        'id': 'overview',
        'label': 'Overview',
        'labelKey':
            'extension.com_example_s054_conditions.order.section.overview',
        'fields': ['status'],
      },
      {
        'id': 'additional',
        'label': 'Additional details',
        'labelKey':
            'extension.com_example_s054_conditions.order.section.additional',
        'fields': ['details', if (includeSecretInForm) 'secret'],
      },
    ],
    'detailFields': ['status', 'details', 'secret'],
    'formFieldConditions': ?conditions,
  },
};

Map<String, dynamic> _withTable(Map<String, dynamic> source) {
  final json = Map<String, dynamic>.from(source);
  (json['fields'] as List).add({
    'name': 'lines',
    'type': 'table',
    'required': false,
    'label': 'Lines',
    'labelKey': 'extension.com_example_s054_conditions.order.lines',
    'childDocType': {
      'name': 'Line',
      'label': 'Line',
      'labelKey': 'extension.com_example_s054_conditions.line.label',
      'fields': [
        {
          'name': 'lineValue',
          'type': 'text',
          'required': false,
          'maxLength': 80,
          'label': 'Line value',
          'labelKey': 'extension.com_example_s054_conditions.line.value',
        },
      ],
    },
  });
  final ui = json['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('lines');
  (ui['detailFields'] as List).add('lines');
  (((ui['formSections'] as List).last as Map)['fields'] as List).add('lines');
  return json;
}

Map<String, dynamic> _withReference(Map<String, dynamic> source) {
  final json = Map<String, dynamic>.from(source);
  (json['fields'] as List).add({
    'name': 'reference',
    'type': 'reference',
    'required': false,
    'maxLength': 80,
    'referenceTo': 'Other',
    'label': 'Reference',
    'labelKey': 'extension.com_example_s054_conditions.order.reference',
  });
  final ui = json['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('reference');
  (ui['detailFields'] as List).add('reference');
  (((ui['formSections'] as List).last as Map)['fields'] as List).add(
    'reference',
  );
  return json;
}

Map<String, dynamic> _withLongText(Map<String, dynamic> source) {
  final json = Map<String, dynamic>.from(source);
  (json['fields'] as List).add({
    'name': 'longValue',
    'type': 'long_text',
    'required': false,
    'maxLength': 1200,
    'label': 'Long value',
    'labelKey': 'extension.com_example_s054_conditions.order.long_value',
  });
  final ui = json['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('longValue');
  (ui['detailFields'] as List).add('longValue');
  (((ui['formSections'] as List).last as Map)['fields'] as List).add(
    'longValue',
  );
  return json;
}

Map<String, dynamic> _withConditionScalarFields(Map<String, dynamic> source) {
  final json = Map<String, dynamic>.from(source);
  final additions = <Map<String, dynamic>>[
    {
      'name': 'occurredOn',
      'type': 'date',
      'required': false,
      'label': 'Occurred on',
      'labelKey': 'extension.com_example_s054_conditions.order.occurred_on',
    },
    {
      'name': 'occurredAt',
      'type': 'datetime',
      'required': false,
      'label': 'Occurred at',
      'labelKey': 'extension.com_example_s054_conditions.order.occurred_at',
    },
    {
      'name': 'isUrgent',
      'type': 'boolean',
      'required': false,
      'label': 'Urgent',
      'labelKey': 'extension.com_example_s054_conditions.order.is_urgent',
    },
    {
      'name': 'quantity',
      'type': 'integer',
      'required': false,
      'label': 'Quantity',
      'labelKey': 'extension.com_example_s054_conditions.order.quantity',
    },
    {
      'name': 'priority',
      'type': 'enum',
      'required': false,
      'enumValues': ['low', 'high'],
      'enumLabels': {
        'low': {
          'label': 'Low',
          'labelKey':
              'extension.com_example_s054_conditions.order.priority.low',
        },
        'high': {
          'label': 'High',
          'labelKey':
              'extension.com_example_s054_conditions.order.priority.high',
        },
      },
      'label': 'Priority',
      'labelKey': 'extension.com_example_s054_conditions.order.priority',
    },
  ];
  (json['fields'] as List).addAll(additions);
  final ui = json['ui'] as Map<String, dynamic>;
  final fieldNames = additions.map((field) => field['name'] as String);
  for (final key in ['formFields', 'detailFields']) {
    (ui[key] as List<String>).addAll(fieldNames);
  }
  (((ui['formSections'] as List).last as Map)['fields'] as List<String>).addAll(
    fieldNames,
  );
  return json;
}

Map<String, dynamic> _withCalculatedField(Map<String, dynamic> source) {
  final json = Map<String, dynamic>.from(source);
  (json['fields'] as List).addAll(<Map<String, dynamic>>[
    {
      'name': 'amount',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s054_conditions.order.amount',
    },
    {
      'name': 'calculated',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'readOnly': true,
      'calculation': {
        'type': 'expression',
        'version': 1,
        'rounding': 'reject',
        'expression': {
          'op': 'multiply',
          'left': {'op': 'field', 'name': 'amount'},
          'right': {'op': 'field', 'name': 'amount'},
        },
      },
      'label': 'Calculated',
      'labelKey': 'extension.com_example_s054_conditions.order.calculated',
    },
  ]);
  final ui = json['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List<String>).addAll(['amount', 'calculated']);
  (ui['detailFields'] as List<String>).addAll(['amount', 'calculated']);
  (((ui['formSections'] as List).last as Map)['fields'] as List<String>).addAll(
    ['amount', 'calculated'],
  );
  return json;
}

List<Map<String, dynamic>> _standardConditions() => [
  _target(
    visibleWhen: _leaf('eq', 'status', 'open'),
    enabledWhen: _group('and', [
      _leaf('ne', 'status', 'closed'),
      _leaf('notNull', 'status'),
    ]),
    requiredWhen: _leaf('eq', 'status', 'open'),
  ),
];

void _expectInvalid(Map<String, dynamic> json) {
  expect(() => DocTypeDefinition.fromJson(json), throwsA(isA<ContractError>()));
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S054-DECL-01 exact v1 grammar saves, round-trips, and reopens',
    () async {
      final source = _docType(conditions: _standardConditions());
      expect(() => DocTypeDefinition.fromJson(source), returnsNormally);

      final directory = await Directory.systemTemp.createTemp('s054_metadata_');
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S054 conditions',
        ownerDisplayName: 'Workspace Owner',
        username: 's054-owner',
        password: _ownerPassword,
      );
      await store.createExtension(
        moduleId: _module,
        displayName: 'S054 Conditions',
        description: 'Synthetic conditional-form metadata.',
      );
      await store.saveDocType(source);
      final first = await store.getDocType(_module, 'Order');
      expect(first?['ui']['formFieldConditions'], _standardConditions());
      expect(first?['ui']['formFields'], ['status', 'details', 'secret']);
      expect(
        (first?['ui']['formSections'] as List)
            .map((section) => section['id'])
            .toList(),
        ['overview', 'additional'],
      );
      final exportedRoundTrip = ExtensionBundle.fromJson(
        (await store.exportBundle(_module)).toJson(),
      );
      expect(
        exportedRoundTrip.docTypeJson.single['ui']['formFieldConditions'],
        _standardConditions(),
      );
      expect(exportedRoundTrip.docTypeJson.single['ui']['formFields'], [
        'status',
        'details',
        'secret',
      ]);

      final invalid = _docType(
        conditions: [
          _target(
            visibleWhen: _group('or', [
              _leaf('eq', 'status', 'open'),
              _leaf('eq', 'unknown', 'unreachable branch'),
            ]),
          ),
        ],
      );
      await expectLater(
        store.saveDocType(invalid),
        throwsA(isA<ContractError>()),
      );
      expect(await store.getDocType(_module, 'Order'), first);

      await store.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: 's054-owner',
        password: _ownerPassword,
      );
      expect((await store.getDocType(_module, 'Order'))?['ui'], first?['ui']);
    },
  );

  test('S054-DECL-02 rejects malformed, extra, and mixed-version nodes', () {
    final invalid = <List<Map<String, dynamic>>>[
      [
        _target(visibleWhen: {'version': 1, 'op': 'eq', 'field': 'status'}),
      ],
      [
        _target(visibleWhen: {..._leaf('isNull', 'status'), 'value': null}),
      ],
      [
        _target(
          visibleWhen: {..._leaf('eq', 'status', 'open'), 'script': 'run'},
        ),
      ],
      [
        _target(visibleWhen: {'version': 1, 'op': 'and'}),
      ],
      [
        _target(
          visibleWhen: {
            'version': 1,
            'op': 'xor',
            'field': 'status',
            'value': 'open',
          },
        ),
      ],
      [
        _target(visibleWhen: {'version': 1, 'op': 'and', 'children': []}),
      ],
      [
        _target(visibleWhen: {'op': 'eq', 'field': 'status', 'value': 'open'}),
      ],
      [
        _target(
          visibleWhen: {
            ..._group('or', [
              _leaf('eq', 'status', 'open'),
              _leaf('eq', 'status', 'closed'),
            ]),
            'script': 'run',
          },
        ),
      ],
      [
        _target(
          visibleWhen: _group('and', [
            _leaf('eq', 'status', 'open'),
            {..._leaf('eq', 'status', 'closed'), 'version': 2},
          ]),
        ),
      ],
      [
        {'field': 'details'},
      ],
    ];
    for (final conditions in invalid) {
      _expectInvalid(_docType(conditions: conditions));
    }
  });

  test('S054-DECL-03 enforces exact scalar operand types', () {
    final definition = _withLongText(
      _docType(
        conditions: [
          _target(visibleWhen: _leaf('eq', 'longValue', 'multi-line text')),
        ],
      ),
    );
    expect(() => DocTypeDefinition.fromJson(definition), returnsNormally);
    final decimal = _withCalculatedField(
      _docType(conditions: [_target(visibleWhen: _leaf('eq', 'amount', 1.25))]),
    );
    expect(() => DocTypeDefinition.fromJson(decimal), returnsNormally);
    _expectInvalid(
      _withCalculatedField(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'amount', '1.25'))],
        ),
      ),
    );

    const validOperands = <String, Object>{
      'occurredOn': '2026-12-02',
      'occurredAt': '2026-12-02T14:30:00Z',
      'isUrgent': true,
      'quantity': 12,
      'priority': 'high',
    };
    const invalidOperands = <String, Object>{
      'occurredOn': '2026-12-02T00:00:00Z',
      'occurredAt': '2026-12-02',
      'isUrgent': 'true',
      'quantity': 12.0,
      'priority': 'urgent',
    };
    for (final entry in validOperands.entries) {
      for (final op in ['eq', 'ne']) {
        expect(
          () => DocTypeDefinition.fromJson(
            _withConditionScalarFields(
              _docType(
                conditions: [
                  _target(visibleWhen: _leaf(op, entry.key, entry.value)),
                ],
              ),
            ),
          ),
          returnsNormally,
          reason: '$op accepts the exact ${entry.key} operand type',
        );
      }
    }
    for (final entry in invalidOperands.entries) {
      for (final op in ['eq', 'ne']) {
        _expectInvalid(
          _withConditionScalarFields(
            _docType(
              conditions: [
                _target(visibleWhen: _leaf(op, entry.key, entry.value)),
              ],
            ),
          ),
        );
      }
    }
  });

  test('S054-BOUND-01 enforces depth 8 and total-node 128 limits', () {
    Map<String, dynamic> nested(int groupCount) {
      var current = _leaf('eq', 'status', 'open');
      for (var index = 0; index < groupCount; index++) {
        current = _group('and', [current, _leaf('ne', 'status', 'closed')]);
      }
      return current;
    }

    expect(
      () => DocTypeDefinition.fromJson(
        _docType(conditions: [_target(visibleWhen: nested(7))]),
      ),
      returnsNormally,
    );
    _expectInvalid(_docType(conditions: [_target(visibleWhen: nested(8))]));

    Map<String, dynamic> nodeTree({required bool over}) => _group('or', [
      for (var index = 0; index < 15; index++)
        _group(
          'and',
          List.generate(
            index < (over ? 8 : 7) ? 8 : 7,
            (_) => _leaf('eq', 'status', 'open'),
          ),
        ),
    ]);
    final maxNodes = nodeTree(over: false);
    final overNodes = nodeTree(over: true);
    expect(
      () => DocTypeDefinition.fromJson(
        _docType(conditions: [_target(visibleWhen: maxNodes)]),
      ),
      returnsNormally,
    );
    _expectInvalid(_docType(conditions: [_target(visibleWhen: overNodes)]));
  });

  test(
    'S054-REF-01 preflights all typed scalar references and dependency graph',
    () {
      _expectInvalid(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'missing', 'x'))],
        ),
      );
      final layoutOmittedScalarDependency = DocTypeDefinition.fromJson(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'secret', 'x'))],
          includeSecretInForm: false,
        ),
      );
      expect(
        layoutOmittedScalarDependency
            .formFieldConditions
            .single
            .visibleWhen!
            .referencedFields,
        {'secret'},
      );
      _expectInvalid(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'status', true))],
        ),
      );
      _expectInvalid(
        _withReference(
          _docType(
            conditions: [
              _target(visibleWhen: _leaf('eq', 'reference', 'record-id')),
            ],
          ),
        ),
      );
      _expectInvalid(
        _withTable(
          _docType(
            conditions: [_target(visibleWhen: _leaf('eq', 'lines', 'x'))],
          ),
        ),
      );
      _expectInvalid(
        _withTable(
          _docType(
            conditions: [
              _target(visibleWhen: _leaf('eq', 'lines.lineValue', 'x')),
            ],
          ),
        ),
      );
      _expectInvalid(
        _withCalculatedField(
          _docType(
            conditions: [_target(visibleWhen: _leaf('eq', 'calculated', 1.0))],
          ),
        ),
      );
      _expectInvalid(
        _docType(
          conditions: [
            _target(visibleWhen: _leaf('eq', 'status', 'open')),
            _target(requiredWhen: _leaf('eq', 'status', 'closed')),
          ],
        ),
      );
      _expectInvalid(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'details', 'x'))],
        ),
      );
      _expectInvalid(
        _docType(
          conditions: [
            _target(field: 'details', visibleWhen: _leaf('eq', 'details', 'x')),
          ],
        ),
      );
      _expectInvalid(
        _docType(
          conditions: [
            _target(field: 'details', visibleWhen: _leaf('eq', 'secret', 'x')),
            _target(field: 'secret', enabledWhen: _leaf('eq', 'details', 'x')),
          ],
        ),
      );
      _expectInvalid(
        _docType(
          conditions: [_target(visibleWhen: _leaf('eq', 'status', 'open'))],
          detailsStaticallyRequired: true,
        ),
      );
    },
  );

  test(
    'S054-VALID-01 service enforces conditional requiredness atomically',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's054_validation_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S054 validation',
        ownerDisplayName: 'Workspace Owner',
        username: 's054-validation-owner',
        password: _ownerPassword,
      );
      await store.createExtension(
        moduleId: _module,
        displayName: 'S054 Validation',
        description: '',
      );
      await store.saveDocType(_docType(conditions: _standardConditions()));
      await store.activate(_module);

      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 's054-invalid-create',
          scope: _scope,
          values: {'status': 'open'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'REQUIRED_FIELD_MISSING',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: 's054-invalid-create',
          scope: _scope,
        ),
        isNull,
      );

      final created = await store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 's054-update-record',
        scope: _scope,
        values: {'status': 'closed'},
      );
      final before = await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      );
      await expectLater(
        store.updateRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: {'status': 'open'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'REQUIRED_FIELD_MISSING',
          ),
        ),
      );
      final after = await store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
      );
      expect(after?.values, before?.values);
      expect(after?.revision, before?.revision);
      expect(after?.updatedAtUtc, before?.updatedAtUtc);

      final valid = await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: {'status': 'open', 'details': 'Required value'},
      );
      expect(valid.values['details'], 'Required value');
    },
  );
}
