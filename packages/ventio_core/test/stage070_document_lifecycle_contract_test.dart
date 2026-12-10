// S070 metadata lifecycle contract tests. Source-only; NOT_RUN.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

Map<String, dynamic> _lifecycle({
  String initialState = 'draft',
  List<Map<String, dynamic>>? states,
  List<Map<String, dynamic>>? transitions,
}) =>
    {
      'stateField': 'documentState',
      'initialState': initialState,
      'states': states ??
          [
            {'id': 'draft', 'mutable': true, 'deletable': true},
            {'id': 'submitted', 'mutable': false, 'deletable': false},
            {'id': 'cancelled', 'mutable': false, 'deletable': false},
          ],
      'transitions': transitions ??
          [
            {
              'id': 'submit',
              'from': 'draft',
              'to': 'submitted',
              'permission': '$w2Permission.document.submit',
            },
            {
              'id': 'cancel',
              'from': 'submitted',
              'to': 'cancelled',
              'permission': '$w2Permission.document.cancel',
            },
          ],
    };

Map<String, dynamic> _docType({
  String initialState = 'draft',
  List<String> stateValues = const ['draft', 'submitted', 'cancelled'],
  List<Map<String, dynamic>>? states,
  List<Map<String, dynamic>>? transitions,
}) {
  final bundle = w2BundleJson();
  final docType = (bundle['docTypes'] as List).single as Map<String, dynamic>;
  (docType['fields'] as List).add({
    'name': 'documentState',
    'type': 'enum',
    'required': true,
    'readOnly': true,
    'default': initialState,
    'label': 'Document state',
    'labelKey': '$w2Label.document_state',
    'enumValues': stateValues,
    'enumLabels': {
      for (final value in stateValues)
        value: {'label': value, 'labelKey': '$w2Label.document_state.$value'},
    },
  });
  final ui = docType['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('documentState');
  (ui['detailFields'] as List).add('documentState');
  docType['documentLifecycle'] = _lifecycle(
    initialState: initialState,
    states: states,
    transitions: transitions,
  );
  return docType;
}

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S070-CORE01',
    'S070',
    'Metadata parses and serializes declared states and transitions',
    () {
      final definition = DocTypeDefinition.fromJson(_docType());
      final lifecycle = definition.documentLifecycle!;
      w2Expect(lifecycle.stateField == 'documentState', 'State field missing');
      w2Expect(lifecycle.initialState == 'draft', 'Initial state changed');
      w2Expect(
        lifecycle.state('draft')?.mutable == true,
        'Draft mutability lost',
      );
      w2Expect(
        lifecycle.state('submitted')?.deletable == false,
        'Submitted deletion policy lost',
      );
      w2Expect(
        lifecycle.transition('submit')?.to == 'submitted',
        'Submit edge missing',
      );
      w2Equal(
        lifecycle.toJson(),
        _lifecycle(),
        'Lifecycle metadata changed during parse/serialize',
      );
    },
  );

  await cases.run(
    'S070-CORE02',
    'S070',
    'Metadata rejects undeclared and ambiguous lifecycle edges',
    () {
      final undeclaredTarget = _docType(
        transitions: [
          {
            'id': 'submit',
            'from': 'draft',
            'to': 'missing',
            'permission': '$w2Permission.document.submit',
          },
        ],
      );
      w2Contract(
        () => DocTypeDefinition.fromJson(undeclaredTarget),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );

      final duplicateStates = _docType(
        stateValues: const ['draft'],
        states: [
          {'id': 'draft', 'mutable': true, 'deletable': true},
          {'id': 'draft', 'mutable': false, 'deletable': false},
        ],
        transitions: [
          {
            'id': 'submit',
            'from': 'draft',
            'to': 'draft',
            'permission': '$w2Permission.document.submit',
          },
        ],
      );
      w2Contract(
        () => DocTypeDefinition.fromJson(duplicateStates),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );

      final foreignPermission = _docType(
        transitions: [
          {
            'id': 'submit',
            'from': 'draft',
            'to': 'submitted',
            'permission': 'platform.records.update',
          },
        ],
      );
      w2Contract(
        () => DocTypeDefinition.fromJson(foreignPermission),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );

      final writableStateField = _docType();
      final fields =
          (writableStateField['fields'] as List).cast<Map<String, dynamic>>();
      fields.singleWhere((field) => field['name'] == 'documentState')
        ..['readOnly'] = false;
      w2Contract(
        () => DocTypeDefinition.fromJson(writableStateField),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );

      final wrongInitialDefault = _docType();
      final defaultFields =
          (wrongInitialDefault['fields'] as List).cast<Map<String, dynamic>>();
      defaultFields.singleWhere((field) => field['name'] == 'documentState')
        ..['default'] = 'submitted';
      w2Contract(
        () => DocTypeDefinition.fromJson(wrongInitialDefault),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );
    },
  );

  await cases.run(
    'S070-CORE03',
    'S070',
    'State enum values exactly match declared lifecycle states',
    () {
      w2Contract(
        () => DocTypeDefinition.fromJson(
          _docType(
            stateValues: const ['draft', 'submitted', 'cancelled', 'unmanaged'],
          ),
        ),
        code: 'INVALID_DOCUMENT_LIFECYCLE',
      );
    },
  );
}
