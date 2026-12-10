// S058 custom interface contract assertions. Source-only; execution is NOT_RUN.
import 'package:test/test.dart';
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_fixtures.dart';

const _action = {
  'id': 'open-assets',
  'labelKey': '$w2Label.action.open_assets',
  'placement': 'listToolbar',
  'kind': 'openList',
  'targetDocType': 'Asset',
};

Map<String, dynamic> _layout() => {
      'version': 1,
      'root': {
        'id': 'root',
        'type': 'container',
        'direction': 'row',
        'children': [
          {
            'id': 'overview',
            'type': 'section',
            'title': 'Overview',
            'direction': 'column',
            'children': [
              {'id': 'heading', 'type': 'text', 'value': 'Assets in review'},
              {
                'id': 'asset-table',
                'type': 'table',
                'binding': {'moduleId': w2Module, 'docType': 'Asset'},
                'columns': ['name', 'amount'],
              },
            ],
          },
          {
            'id': 'total-amount',
            'type': 'metric',
            'binding': {'moduleId': w2Module, 'docType': 'Asset'},
            'aggregation': 'sum',
            'field': 'amount',
          },
          {
            'id': 'asset-count',
            'type': 'metric',
            'binding': {'moduleId': w2Module, 'docType': 'Asset'},
            'aggregation': 'count',
          },
          {'id': 'open-action', 'type': 'action', 'actionId': 'open-assets'},
        ],
      },
    };

Map<String, dynamic> _bundle({Map<String, dynamic>? layout}) {
  final bundle = w2BundleJson();
  final docType = (bundle['docTypes'] as List).single as Map<String, dynamic>;
  final ui = docType['ui'] as Map<String, dynamic>;
  (docType['fields'] as List).add({
    'name': 'amount',
    'type': 'decimal',
    'required': false,
    'precision': 2,
    'label': 'Amount',
    'labelKey': '$w2Label.amount',
  });
  (bundle['englishCatalog'] as Map<String, dynamic>)['$w2Label.amount'] =
      'Amount';
  if (layout != null) {
    ui['pageLayout'] = w2Copy(layout);
    ui['actions'] = {
      'version': 1,
      'items': [_action],
    };
    (bundle['englishCatalog'] as Map<String, dynamic>)[_action['labelKey']!] =
        'Open assets';
  }
  return bundle;
}

Map<String, dynamic> _pageLayout(Map<String, dynamic> bundle) =>
    ((bundle['docTypes'] as List).single as Map<String, dynamic>)['ui']
        ['pageLayout'] as Map<String, dynamic>;

List<Map<String, dynamic>> _children(Map<String, dynamic> bundle) =>
    (((_pageLayout(bundle)['root'] as Map)['children'] as List)
        .cast<Map<String, dynamic>>());

void main() {
  test(
    'S058-CONTRACT01 round-trips bounded components and reusable bindings',
    () {
      final first = ExtensionBundle.fromJson(_bundle(layout: _layout()));
      final second = ExtensionBundle.fromJson(first.toJson());
      expect(
        canonicalJson((second.docTypeJson.single['ui'] as Map)['pageLayout']),
        canonicalJson(_layout()),
      );
      final layout = second.docTypes.single.pageLayout!;
      expect(layout.root.children.map((node) => node.type), [
        'section',
        'metric',
        'metric',
        'action',
      ]);
      expect(layout.root.children[1].metricAggregation, 'sum');
      expect(layout.root.children[1].metricField, 'amount');
      expect(layout.root.children.first.children.last.columns, [
        'name',
        'amount',
      ]);
    },
  );

  test('S058-CONTRACT02 rejects unknown and executable components', () {
    final unknown = _bundle(layout: _layout());
    _children(unknown).add({'id': 'unsupported', 'type': 'plugin'});
    expect(
      () => ExtensionBundle.fromJson(unknown),
      throwsA(isA<ContractError>()),
    );

    final executable = _bundle(layout: _layout());
    _children(executable).add({
      'id': 'html',
      'type': 'text',
      'value': '<script>run()</script>',
      'html': true,
    });
    expect(
      () => ExtensionBundle.fromJson(executable),
      throwsA(isA<ContractError>()),
    );
  });

  test('S058-CONTRACT03 rejects malformed table and metric bindings', () {
    final duplicateColumns = _bundle(layout: _layout());
    final table = (((_children(duplicateColumns)[0]['children'] as List)[1])
        as Map<String, dynamic>);
    table['columns'] = ['name', 'name'];
    expect(
      () => ExtensionBundle.fromJson(duplicateColumns),
      throwsA(isA<ContractError>()),
    );

    final malformedMetric = _bundle(layout: _layout());
    _children(malformedMetric)[1]['aggregation'] = 'execute';
    expect(
      () => ExtensionBundle.fromJson(malformedMetric),
      throwsA(isA<ContractError>()),
    );

    final missingField = _bundle(layout: _layout());
    _children(missingField)[1].remove('field');
    expect(
      () => ExtensionBundle.fromJson(missingField),
      throwsA(isA<ContractError>()),
    );

    final countWithNullField = _bundle(layout: _layout());
    _children(countWithNullField)[2]['field'] = null;
    expect(
      () => ExtensionBundle.fromJson(countWithNullField),
      throwsA(isA<ContractError>()),
    );

    final extraBinding = _bundle(layout: _layout());
    (((_children(extraBinding)[0]['children'] as List)[1])
        as Map<String, dynamic>)['binding']['sql'] = 'select *';
    expect(
      () => ExtensionBundle.fromJson(extraBinding),
      throwsA(isA<ContractError>()),
    );
  });

  test('S058-CONTRACT04 sections and columns honor the layout bounds', () {
    final badSection = _bundle(layout: _layout());
    _children(badSection)[0]['title'] = ' ';
    expect(
      () => ExtensionBundle.fromJson(badSection),
      throwsA(isA<ContractError>()),
    );

    final tooManyColumns = _bundle(layout: _layout());
    final table = (((_children(tooManyColumns)[0]['children'] as List)[1])
        as Map<String, dynamic>);
    table['columns'] = [for (var index = 0; index < 17; index++) 'field$index'];
    expect(
      () => ExtensionBundle.fromJson(tooManyColumns),
      throwsA(isA<ContractError>()),
    );
  });

  test('S058-CONTRACT05 bound components remain package portable', () {
    final portable = ExtensionBundle.fromJson(_bundle(layout: _layout()));
    expect(portable.moduleId, w2Module);
    final missingDependency = _bundle(layout: _layout());
    final metric = _children(missingDependency)[1];
    metric['binding'] = {'moduleId': 'com.example.missing', 'docType': 'Asset'};
    expect(
      () => ExtensionBundle.fromJson(missingDependency),
      throwsA(isA<ContractError>()),
    );
  });
}
