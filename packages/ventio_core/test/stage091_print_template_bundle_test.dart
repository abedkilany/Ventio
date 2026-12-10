// S091 portable package regression definitions; source-only, NOT_RUN.
import 'package:test/test.dart';
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_fixtures.dart';

void main() {
  test('S091 package round trip preserves templates and DocType defaults', () {
    final source = w2BundleJson();
    final labelKey = '$w2Label.print.asset';
    (source['englishCatalog'] as Map<String, dynamic>)[labelKey] =
        'Asset print layout';
    source['printTemplateCatalog'] = {
      'templates': [
        {
          'id': 'asset_receipt_template',
          'version': 1,
          'moduleId': w2Module,
          'layout': {
            'id': 'asset_receipt',
            'docType': 'Asset',
            'label': 'Asset receipt',
            'labelKey': labelKey,
            'pageSize': 'a4',
            'orientation': 'portrait',
            'version': PrintFormatDefinition.currentVersion,
            'blocks': [
              {'type': 'field', 'field': 'name'},
            ],
          },
        },
      ],
      'defaults': [
        {'docType': 'Asset', 'templateId': 'asset_receipt_template'},
      ],
    };

    final first = ExtensionBundle.fromJson(source);
    final serialized = first.toJson();
    final restored = ExtensionBundle.fromJson(serialized);

    expect(
      restored.printTemplateCatalog?.templates.single.id,
      'asset_receipt_template',
    );
    expect(
      restored.printTemplateCatalog?.defaultFor('Asset')?.layout.id,
      'asset_receipt',
    );
    expect(serialized['printTemplateCatalog'], source['printTemplateCatalog']);
  });

  test('S091 package rejects templates owned by another module', () {
    final source = w2BundleJson();
    final labelKey = '$w2Label.print.asset';
    (source['englishCatalog'] as Map<String, dynamic>)[labelKey] =
        'Asset print layout';
    source['printTemplateCatalog'] = {
      'templates': [
        {
          'id': 'asset_receipt_template',
          'version': 1,
          'moduleId': 'com.example.other',
          'layout': {
            'id': 'asset_receipt',
            'docType': 'Asset',
            'label': 'Asset receipt',
            'labelKey': labelKey,
            'pageSize': 'a4',
            'orientation': 'portrait',
            'version': PrintFormatDefinition.currentVersion,
            'blocks': [
              {'type': 'field', 'field': 'name'},
            ],
          },
        },
      ],
      'defaults': <Object>[],
    };

    expect(
      () => ExtensionBundle.fromJson(source),
      throwsA(isA<ContractError>()),
    );
  });
}
