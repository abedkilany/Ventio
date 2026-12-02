// Source-only Core metadata contract tests for S034. NOT_RUN under D-005.
// These tests target the L-030 public metadata shape that will be integrated
// with the pending S054 Core metadata contract before the final wave gate.
import 'dart:async';
import 'dart:io';

import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

const _targetModule = 'com.example.target';
const _targetMinimumVersion = '1.2.0';

Map<String, dynamic> _docType(Map<String, dynamic> bundle) =>
    (bundle['docTypes'] as List).single as Map<String, dynamic>;

Map<String, dynamic> _manifest(Map<String, dynamic> bundle) =>
    bundle['manifest'] as Map<String, dynamic>;

Map<String, dynamic> _withQualifiedReference({
  String? referenceModuleId = _targetModule,
  String referenceTo = 'TargetRecord',
  bool declareDependency = true,
}) {
  final bundle = w2BundleJson();
  final manifest = _manifest(bundle);
  manifest['dependencies'] = declareDependency ? [_targetModule] : <String>[];
  bundle['dependencyVersions'] = declareDependency
      ? {_targetModule: _targetMinimumVersion}
      : <String, String>{};
  final field = <String, dynamic>{
    'name': 'linked_record',
    'type': 'reference',
    'referenceTo': referenceTo,
    'required': false,
    'label': 'Linked record',
    'labelKey': '$w2Label.linked_record',
    if (referenceModuleId != null) 'referenceModuleId': referenceModuleId,
  };
  (_docType(bundle)['fields'] as List).add(field);
  final ui = _docType(bundle)['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('linked_record');
  (ui['detailFields'] as List).add('linked_record');
  (bundle['englishCatalog'] as Map<String, dynamic>)[
    '$w2Label.linked_record'
  ] = 'Linked record';
  return bundle;
}

Map<String, dynamic> _fieldJson({
  required String name,
  required String type,
  String? referenceModuleId,
  String? referenceTo,
}) => {
      'name': name,
      'type': type,
      'required': false,
      'label': name,
      'labelKey': '$w2Label.$name',
      if (type == 'text' || type == 'long_text') 'maxLength': 120,
      if (type == 'reference') 'referenceTo': referenceTo ?? 'Asset',
      if (referenceModuleId != null) 'referenceModuleId': referenceModuleId,
    };

Map<String, dynamic> _withSharedOperations(
  List<Map<String, dynamic>> operations, {
  void Function(Map<String, dynamic> bundle)? customize,
}) {
  final bundle = w2BundleJson();
  _docType(bundle)['sharedOperations'] = operations;
  customize?.call(bundle);
  return bundle;
}

Future<void> main() async {
  final cases = W2Cases();

  await cases.run(
    'S034-CORE-REF-01',
    'S034',
    'Omitted module qualifiers preserve legacy same-module references and opaque IDs',
    () {
      final bundleJson = _withQualifiedReference(
        referenceModuleId: null,
        referenceTo: 'Asset',
      );
      final bundle = ExtensionBundle.fromJson(bundleJson);
      final field = bundle.docTypes.single.fields.singleWhere(
        (item) => item.name == 'linked_record',
      );
      w2Expect(field.referenceModuleId == null, 'Legacy qualifier changed');
      w2Expect(
        bundle.docTypes.single.sharedOperations.isEmpty,
        'Omitted sharedOperations did not preserve legacy metadata',
      );
      final reference = bundle.docTypes.single
          .referencesIn({'linked_record': 'opaque-record-id'})
          .single;
      w2Expect(reference.targetModuleId == null, 'Legacy target changed');
      w2Equal(reference.recordId, 'opaque-record-id', 'Record ID was rewritten');
      w2Equal(
        ExtensionBundle.fromJson(bundleJson).toJson()['docTypes'],
        bundleJson['docTypes'],
        'Legacy package metadata did not round-trip',
      );
    },
  );

  await cases.run(
    'S034-CORE-REF-02',
    'S034',
    'Qualified scalar references retain module, DocType and opaque record identity',
    () {
      final bundleJson = _withQualifiedReference();
      final bundle = ExtensionBundle.fromJson(bundleJson);
      final field = bundle.docTypes.single.fields.singleWhere(
        (item) => item.name == 'linked_record',
      );
      w2Equal(field.referenceModuleId, _targetModule, 'Target module was lost');
      final reference = bundle.docTypes.single
          .referencesIn({'linked_record': 'opaque-record-id'})
          .single;
      w2Equal(reference.targetModuleId, _targetModule, 'Target identity was lost');
      w2Equal(reference.targetDocType, 'TargetRecord', 'Target DocType changed');
      w2Equal(reference.recordId, 'opaque-record-id', 'Record ID was rewritten');
      w2Equal(
        ExtensionBundle.fromJson(bundleJson).toJson()['docTypes'],
        bundleJson['docTypes'],
        'Qualified package metadata did not round-trip',
      );
    },
  );

  await cases.run(
    'S034-CORE-REF-03',
    'S034',
    'Qualified references require a non-self declared dependency and valid target module',
    () {
      w2Contract(() => ExtensionBundle.fromJson(
            _withQualifiedReference(declareDependency: false),
          ));
      final missingMinimum = _withQualifiedReference();
      missingMinimum['dependencyVersions'] = <String, String>{};
      w2Contract(() => ExtensionBundle.fromJson(missingMinimum));
      w2Contract(() => ExtensionBundle.fromJson(
            _withQualifiedReference(referenceModuleId: w2Module),
          ));
      w2Contract(() => ExtensionBundle.fromJson(
            _withQualifiedReference(referenceModuleId: 'ventio.audit'),
          ));
      w2Contract(() => ExtensionBundle.fromJson(
            _withQualifiedReference(referenceModuleId: 'Invalid.Module'),
          ));
    },
  );

  await cases.run(
    'S034-CORE-REF-04',
    'S034',
    'Module qualifiers are rejected on non-reference and child fields',
    () {
      w2Contract(() => FieldDefinition.fromJson(
            _fieldJson(
              name: 'external_name',
              type: 'text',
              referenceModuleId: _targetModule,
            ),
          ));
      w2Contract(() => FieldDefinition.fromJson(
            _fieldJson(
              name: 'child_reference',
              type: 'reference',
              referenceModuleId: _targetModule,
            ),
            childField: true,
          ));
    },
  );

  await cases.run(
    'S034-CORE-OP-01',
    'S034',
    'Target DocTypes parse bounded lookup and field-update operation contracts',
    () {
      final bundleJson = _withSharedOperations([
        {'id': 'asset.lookup', 'version': 1, 'kind': 'record.lookup'},
        {
          'id': 'asset.update',
          'version': 2,
          'kind': 'record.updateFields',
          'fields': [
            'name',
            'long_note',
            'quantity',
            'price',
            'active',
            'day',
            'occurred_at',
            'state',
          ],
        },
      ], customize: (bundle) {
        final fields = _docType(bundle)['fields'] as List;
        final catalog = bundle['englishCatalog'] as Map<String, dynamic>;
        for (final (name, type) in const [
          ('long_note', 'long_text'),
          ('quantity', 'integer'),
          ('price', 'decimal'),
          ('active', 'boolean'),
          ('day', 'date'),
          ('occurred_at', 'datetime'),
          ('state', 'enum'),
        ]) {
          final field = _fieldJson(name: name, type: type);
          if (type == 'decimal') field['precision'] = 2;
          if (type == 'enum') {
            field['enumValues'] = ['open'];
            field['enumLabels'] = {
              'open': {
                'label': 'Open',
                'labelKey': '$w2Label.state.open',
              },
            };
            catalog['$w2Label.state.open'] = 'Open';
          }
          fields.add(field);
          catalog['$w2Label.$name'] = name;
        }
      });
      final bundle = ExtensionBundle.fromJson(bundleJson);
      final operations = bundle.docTypes.single.sharedOperations;
      w2Expect(operations.length == 2, 'Shared operation list changed');
      final lookup = operations.firstWhere((item) => item.id == 'asset.lookup');
      w2Equal(lookup.kind, 'record.lookup', 'Lookup kind changed');
      w2Equal(lookup.version, 1, 'Lookup version changed');
      w2Equal(lookup.fields, const <String>[], 'Lookup gained writable fields');
      final update = operations.firstWhere((item) => item.id == 'asset.update');
      w2Equal(update.kind, 'record.updateFields', 'Update kind changed');
      w2Equal(update.version, 2, 'Update version changed');
      w2Equal(
        update.fields,
        [
          'name',
          'long_note',
          'quantity',
          'price',
          'active',
          'day',
          'occurred_at',
          'state',
        ],
        'Update field allowlist changed',
      );
      w2Equal(
        ExtensionBundle.fromJson(bundle.toJson()).docTypes.single.sharedOperations
            .map((item) => item.id).toList(),
        ['asset.lookup', 'asset.update'],
        'Shared operations did not survive package round-trip',
      );
      final roundTrippedOperations = ExtensionBundle.fromJson(
        bundle.toJson(),
      ).docTypes.single.sharedOperations;
      w2Equal(
        roundTrippedOperations
            .map(
              (item) => {
                'id': item.id,
                'version': item.version,
                'kind': item.kind,
                'fields': item.fields,
              },
            )
            .toList(),
        [
          {
            'id': 'asset.lookup',
            'version': 1,
            'kind': 'record.lookup',
            'fields': <String>[],
          },
          {
            'id': 'asset.update',
            'version': 2,
            'kind': 'record.updateFields',
            'fields': [
              'name',
              'long_note',
              'quantity',
              'price',
              'active',
              'day',
              'occurred_at',
              'state',
            ],
          },
        ],
        'Operation fields, kinds, or versions changed across round-trip',
      );
      final oneCharacterId = ExtensionBundle.fromJson(_withSharedOperations([
        {'id': 'x', 'version': 1, 'kind': 'record.lookup'},
      ]));
      w2Equal(
        oneCharacterId.docTypes.single.sharedOperations.single.id,
        'x',
        'One-character operation ID was rejected or rewritten',
      );
    },
  );

  await cases.run(
    'S034-CORE-OP-02',
    'S034',
    'Shared operation declarations reject unknown shapes, duplicate IDs and invalid versions',
    () {
      for (final malformed in <List<Map<String, dynamic>>>[
        [
          {
            'id': 'asset.lookup',
            'version': 1,
            'kind': 'record.lookup',
            'fields': ['name'],
          },
        ],
        [
          {'id': 'asset.lookup', 'version': 1, 'kind': 'record.delete'},
        ],
        [
          {'id': 'asset.lookup', 'version': 0, 'kind': 'record.lookup'},
        ],
        [
          {'id': 'asset.lookup', 'version': 256, 'kind': 'record.lookup'},
        ],
        [
          {'id': 'Bad ID', 'version': 1, 'kind': 'record.lookup'},
        ],
        [
          {
            'id': List.filled(129, 'a').join(),
            'version': 1,
            'kind': 'record.lookup',
          },
        ],
        [
          {'id': 'asset.lookup', 'version': 1, 'kind': 'record.lookup'},
          {'id': 'asset.lookup', 'version': 1, 'kind': 'record.lookup'},
        ],
        [
          {'id': '', 'version': 1, 'kind': 'record.lookup'},
        ],
        [
          {'id': 'asset.update', 'version': 1, 'kind': 'record.updateFields'},
        ],
        [
          {
            'id': 'asset.lookup',
            'version': 1,
            'kind': 'record.lookup',
            'extra': true,
          },
        ],
        [
          {
            'id': 'asset.update',
            'version': 1,
            'kind': 'record.updateFields',
            'fields': ['name'],
            'extra': true,
          },
        ],
        [
          {
            'id': 'asset.rename',
            'version': 1,
            'kind': 'record.updateFields',
            'fields': <String>[],
          },
        ],
        [
          {
            'id': 'asset.rename',
            'version': 1,
            'kind': 'record.updateFields',
            'fields': ['name', 'name'],
          },
        ],
      ]) {
        w2Contract(() => ExtensionBundle.fromJson(_withSharedOperations(malformed)));
      }
      w2Contract(() => ExtensionBundle.fromJson(_withSharedOperations([
            {
              'id': 'asset.rename',
              'version': 1,
              'kind': 'record.updateFields',
              'fields': ['not_declared'],
            },
          ])));

      for (final invalidField in ['lines', 'lines.item']) {
        final tableOrChildPath = _withSharedOperations([
          {
            'id': 'asset.update',
            'version': 1,
            'kind': 'record.updateFields',
            'fields': [invalidField],
          },
        ], customize: (bundle) {
          final docType = _docType(bundle);
          (docType['fields'] as List).add({
            'name': 'lines',
            'type': 'table',
            'required': false,
            'label': 'Lines',
            'labelKey': '$w2Label.lines',
            'childDocType': {
              'name': 'AssetLine',
              'label': 'Asset line',
              'labelKey': '$w2Label.line',
              'fields': [
                {
                  'name': 'item',
                  'type': 'text',
                  'required': true,
                  'maxLength': 60,
                  'label': 'Item',
                  'labelKey': '$w2Label.line.item',
                },
              ],
            },
          });
          final ui = docType['ui'] as Map<String, dynamic>;
          (ui['formFields'] as List).add('lines');
          (ui['detailFields'] as List).add('lines');
          final catalog = bundle['englishCatalog'] as Map<String, dynamic>;
          catalog['$w2Label.lines'] = 'Lines';
          catalog['$w2Label.line'] = 'Asset line';
          catalog['$w2Label.line.item'] = 'Item';
        });
        w2Contract(() => ExtensionBundle.fromJson(tableOrChildPath));
      }
    },
  );

  await cases.run(
    'S034-CORE-OP-03',
    'S034',
    'Update operation fields are declared top-level writable stored scalars only',
    () {
      final readOnly = _withSharedOperations([
        {
          'id': 'asset.rename',
          'version': 1,
          'kind': 'record.updateFields',
          'fields': ['name'],
        },
      ], customize: (bundle) {
        final fields = _docType(bundle)['fields'] as List;
        (fields.first as Map<String, dynamic>)['readOnly'] = true;
      });
      w2Contract(() => ExtensionBundle.fromJson(readOnly));

      final referenceField = _withSharedOperations([
        {
          'id': 'asset.rename',
          'version': 1,
          'kind': 'record.updateFields',
          'fields': ['linked_record'],
        },
      ], customize: (bundle) {
        (_docType(bundle)['fields'] as List).add(_fieldJson(
          name: 'linked_record',
          type: 'reference',
          referenceTo: 'Asset',
        ));
        (bundle['englishCatalog'] as Map<String, dynamic>)[
          '$w2Label.linked_record'
        ] = 'Linked record';
      });
      w2Contract(() => ExtensionBundle.fromJson(referenceField));

      final calculated = _withSharedOperations([
        {
          'id': 'asset.rename',
          'version': 1,
          'kind': 'record.updateFields',
          'fields': ['name'],
        },
      ], customize: (bundle) {
        final amount = _fieldJson(name: 'amount', type: 'decimal')
          ..['precision'] = 2;
        final field = _fieldJson(name: 'computed_amount', type: 'decimal')
          ..['precision'] = 2
          ..['readOnly'] = false;
        (_docType(bundle)['fields'] as List).addAll([amount, field]);
        (bundle['englishCatalog'] as Map<String, dynamic>)[
          '$w2Label.computed_amount'
        ] = 'Computed amount';
        (bundle['englishCatalog'] as Map<String, dynamic>)[
          '$w2Label.amount'
        ] = 'Amount';
        final operation = (_docType(bundle)['sharedOperations'] as List)
            .single as Map<String, dynamic>;
        operation['fields'] = ['computed_amount'];
        field['calculation'] = {
          'type': 'multiply',
          'leftField': 'amount',
          'rightField': 'amount',
        };
      });
      w2Contract(() => ExtensionBundle.fromJson(calculated));
    },
  );

  await cases.run(
    'S034-CORE-OP-04',
    'S034',
    'Shared operation declarations are bounded to 32 entries and update fields',
    () {
      final tooManyOperations = List.generate(
        33,
        (index) => {
          'id': 'asset.lookup_$index',
          'version': 1,
          'kind': 'record.lookup',
        },
      );
      w2Contract(() => ExtensionBundle.fromJson(
            _withSharedOperations(tooManyOperations),
          ));

      final tooManyFields = List.generate(
        33,
        (index) => 's034_field_${index.toString().padLeft(2, '0')}',
      );
      final tooManyDeclaredScalars = _withSharedOperations([
        {
          'id': 'asset.update',
          'version': 1,
          'kind': 'record.updateFields',
          'fields': tooManyFields,
        },
      ], customize: (bundle) {
        final docType = _docType(bundle);
        final fields = docType['fields'] as List;
        final ui = docType['ui'] as Map<String, dynamic>;
        final catalog = bundle['englishCatalog'] as Map<String, dynamic>;
        for (final name in tooManyFields) {
          fields.add(_fieldJson(name: name, type: 'text'));
          (ui['formFields'] as List).add(name);
          (ui['detailFields'] as List).add(name);
          catalog['$w2Label.$name'] = name;
        }
      });
      w2Contract(() => ExtensionBundle.fromJson(tooManyDeclaredScalars));
    },
  );

  stdout.writeln('S034 Core metadata source assertions authored: ${cases.count}; NOT_RUN.');
}
