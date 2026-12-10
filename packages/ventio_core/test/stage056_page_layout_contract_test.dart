// S056 versioned declarative page contract assertions. Source-only; NOT_RUN.
import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

const _action = {
  'id': 'create-order',
  'labelKey': '$w2Label.create_order',
  'placement': 'listToolbar',
  'kind': 'createRecord',
  'targetDocType': 'Asset',
};

Map<String, dynamic> _pageLayout() => {
  'version': 1,
  'root': {
    'id': 'root',
    'type': 'container',
    'direction': 'column',
    'children': [
      {
        'id': 'asset-list',
        'type': 'list',
        'binding': {'moduleId': w2Module, 'docType': 'Asset'},
      },
      {
        'id': 'asset-form',
        'type': 'form',
        'binding': {'moduleId': w2Module, 'docType': 'Asset'},
      },
      {'id': 'heading', 'type': 'text', 'value': 'Assets'},
      {'id': 'create', 'type': 'action', 'actionId': 'create-order'},
    ],
  },
};

Map<String, dynamic> _bundle({Map<String, dynamic>? layout}) {
  final bundle = w2BundleJson();
  final docType = (bundle['docTypes'] as List).single as Map<String, dynamic>;
  final ui = docType['ui'] as Map<String, dynamic>;
  if (layout != null) ui['pageLayout'] = layout;
  if (layout != null) {
    ui['actions'] = {
      'version': 1,
      'items': [_action],
    };
    (bundle['englishCatalog']
            as Map<String, dynamic>)['$w2Label.create_order'] =
        'Create order';
  }
  return bundle;
}

Map<String, dynamic> _docType(Map<String, dynamic> bundle) =>
    (bundle['docTypes'] as List).single as Map<String, dynamic>;

void main() async {
  final cases = W2Cases();

  await cases.run(
    'S056-CONTRACT01',
    'S056',
    'Versioned layout parses and serializes deterministically',
    () {
      final bundle = ExtensionBundle.fromJson(_bundle(layout: _pageLayout()));
      final layout = bundle.docTypes.single.pageLayout;
      w2Expect(layout != null && layout.version == 1, 'Layout missing');
      w2Equal(
        jsonDecode(jsonEncode(layout!.toJson())),
        _pageLayout(),
        'Layout order or metadata changed during parsing',
      );
      final roundTrip = ExtensionBundle.fromJson(bundle.toJson());
      w2Equal(
        (roundTrip.docTypeJson.single['ui'] as Map)['pageLayout'],
        _pageLayout(),
        'Package round-trip changed the layout',
      );
    },
  );

  await cases.run(
    'S056-CONTRACT02',
    'S056',
    'Unknown component types and executable keys are rejected',
    () {
      final unknownType = _bundle(layout: _pageLayout());
      final root =
          (((_docType(unknownType)['ui'] as Map)['pageLayout'] as Map)['root']
              as Map);
      (root['children'] as List).add({'id': 'bad', 'type': 'script'});
      w2Contract(() => ExtensionBundle.fromJson(unknownType));

      final executable = _bundle(layout: _pageLayout());
      final execRoot =
          (((_docType(executable)['ui'] as Map)['pageLayout'] as Map)['root']
              as Map);
      (execRoot['children'] as List).add({
        'id': 'html',
        'type': 'text',
        'value': '<script>alert(1)</script>',
        'html': true,
      });
      w2Contract(() => ExtensionBundle.fromJson(executable));

      final query = _bundle(layout: _pageLayout());
      final queryRoot =
          (((_docType(query)['ui'] as Map)['pageLayout'] as Map)['root']
              as Map);
      ((queryRoot['children'] as List).first as Map)['query'] = 'SELECT *';
      w2Contract(() => ExtensionBundle.fromJson(query));
    },
  );

  await cases.run(
    'S056-CONTRACT03',
    'S056',
    'Unique IDs and depth, node and text bounds are enforced',
    () {
      final duplicate = _bundle(layout: _pageLayout());
      final duplicateRoot =
          (((_docType(duplicate)['ui'] as Map)['pageLayout'] as Map)['root']
              as Map);
      (duplicateRoot['children'] as List)[1]['id'] = 'asset-list';
      w2Contract(() => ExtensionBundle.fromJson(duplicate));

      Map<String, dynamic> deep(int depth) => {
        'id': depth == 1 ? 'root' : 'n$depth',
        'type': 'container',
        'direction': 'column',
        'children': [
          if (depth < 8)
            deep(depth + 1)
          else
            {'id': 'end', 'type': 'text', 'value': 'end'},
        ],
      };
      final tooDeep = _bundle(layout: {'version': 1, 'root': deep(1)});
      w2Contract(() => ExtensionBundle.fromJson(tooDeep));

      final tooManyNodes = _bundle(layout: _pageLayout());
      final manyRoot =
          (((_docType(tooManyNodes)['ui']['pageLayout'] as Map)['root']
              as Map));
      (manyRoot['children'] as List).addAll(<Map<String, Object>>[
        for (var i = 0; i < 97; i++)
          <String, Object>{'id': 'text-$i', 'type': 'text', 'value': 'x'},
      ]);
      w2Contract(() => ExtensionBundle.fromJson(tooManyNodes));

      final tooLong = _bundle(layout: _pageLayout());
      final longRoot =
          (((_docType(tooLong)['ui']['pageLayout'] as Map)['root'] as Map));
      (longRoot['children'] as List).add({
        'id': 'long-text',
        'type': 'text',
        'value': List.filled(1001, 'x').join(),
      });
      w2Contract(() => ExtensionBundle.fromJson(tooLong));
    },
  );

  await cases.run(
    'S056-CONTRACT04',
    'S056',
    'Bindings must target package DocTypes or declared dependencies',
    () {
      final missingTarget = _bundle(layout: _pageLayout());
      final child =
          (((_docType(missingTarget)['ui']['pageLayout'] as Map)['root']
                          as Map)['children']
                      as List)
                  .first
              as Map;
      child['binding']['docType'] = 'Missing';
      w2Contract(() => ExtensionBundle.fromJson(missingTarget));

      final unknownDependency = _bundle(layout: _pageLayout());
      final external =
          (((_docType(unknownDependency)['ui']['pageLayout'] as Map)['root']
                          as Map)['children']
                      as List)
                  .first
              as Map;
      external['binding'] = {
        'moduleId': 'com.example.unknown',
        'docType': 'Asset',
      };
      w2Contract(() => ExtensionBundle.fromJson(unknownDependency));
    },
  );

  await cases.run(
    'S056-CONTRACT05',
    'S056',
    'Actions must resolve to declared local actions',
    () {
      final unknownAction = _bundle(layout: _pageLayout());
      final action =
          (((_docType(unknownAction)['ui']['pageLayout'] as Map)['root']
                          as Map)['children']
                      as List)
                  .last
              as Map;
      action['actionId'] = 'not-declared';
      w2Contract(() => ExtensionBundle.fromJson(unknownAction));
    },
  );
  if (cases.count != 5) throw StateError('Incomplete S056 contract cases');
}
