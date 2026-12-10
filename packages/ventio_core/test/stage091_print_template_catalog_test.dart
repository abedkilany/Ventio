// S091 regression definitions. Source authored for review; NOT_RUN.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:ventio_core/src/contracts.dart';
import 'package:ventio_core/src/metadata.dart';
import 'package:ventio_core/src/print_format_metadata.dart';
import 'package:ventio_core/src/stage091_print_template_catalog.dart';

void main() {
  final product = DocTypeDefinition.fromJson({
    'name': 'Product',
    'moduleId': 'com.example.inventory',
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Product',
    'labelKey': 'extension.com_example_inventory.product.label',
    'operations': ['read'],
    'permissions': {'read': 'extension.com_example_inventory.product.read'},
    'fields': [
      {
        'name': 'name',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Name',
        'labelKey': 'extension.com_example_inventory.product.name',
      },
    ],
    'ui': {
      'listColumns': ['name'],
      'formFields': ['name'],
      'detailFields': ['name'],
    },
  });

  final layout = PrintFormatDefinition.fromJson(
    {
      'id': 'product_receipt',
      'docType': 'Product',
      'label': 'Product receipt',
      'labelKey': 'extension.com_example_inventory.print.product_receipt',
      'pageSize': 'a4',
      'orientation': 'portrait',
      'version': PrintFormatDefinition.currentVersion,
      'header': 'Receipt header',
      'footer': 'Receipt footer',
      'blocks': [
        {'type': 'text', 'text': 'Packaged text'},
        {'type': 'field', 'field': 'name'},
      ],
    },
    moduleId: 'com.example.inventory',
    docTypes: [product],
  );

  PrintTemplateDefinition template() => PrintTemplateDefinition(
        id: 'product_receipt_template',
        version: 1,
        moduleId: 'com.example.inventory',
        layout: layout,
      );

  test('package round trip retains version and revalidates the layout', () {
    final restored = PrintTemplateDefinition.fromJson(
      template().toJson(),
      docTypes: [product],
    );

    expect(restored.id, 'product_receipt_template');
    expect(restored.version, 1);
    expect(restored.layout.blocks[1].field, 'name');
    expect(restored.layout.header, 'Receipt header');
    expect(restored.layout.footer, 'Receipt footer');
    expect(restored.layout.blocks.first.type, 'text');
    expect(restored.layout.blocks.first.text, 'Packaged text');
  });

  test('instances are independent copies of the packaged original', () {
    final original = template();
    final first = original.instantiate(
      instanceId: 'receipt_copy',
      label: 'Copy',
    );
    final second = original.instantiate(instanceId: 'receipt_copy_two');

    expect(first.format.id, 'receipt_copy');
    expect(first.format.label, 'Copy');
    expect(second.format.id, 'receipt_copy_two');
    expect(original.layout.id, 'product_receipt');
    expect(original.layout.label, 'Product receipt');
    expect(first.templateVersion, original.version);
    expect(first.format.version, layout.version);
    expect(first.format.header, layout.header);
    expect(first.format.footer, layout.footer);
    expect(first.format.blocks.first.text, 'Packaged text');
  });

  test('instance upgrades are explicit and retain the local instance ID', () {
    final old = template().instantiate(instanceId: 'receipt_copy');
    final newer = PrintTemplateDefinition(
      id: 'product_receipt_template',
      version: 2,
      moduleId: 'com.example.inventory',
      layout: PrintFormatDefinition(
        id: 'product_receipt_v2',
        docType: 'Product',
        label: 'Receipt v2',
        labelKey: layout.labelKey,
        pageSize: 'letter',
        orientation: 'landscape',
        blocks: layout.blocks,
        version: PrintFormatDefinition.currentVersion,
        header: 'New header',
        footer: 'New footer',
      ),
    );
    final upgraded = old.upgradeTo(newer, currentDocTypes: [product]);

    expect(upgraded.templateVersion, 2);
    expect(upgraded.format.id, 'receipt_copy');
    expect(upgraded.format.label, old.format.label);
    expect(upgraded.format.pageSize, 'letter');
    expect(upgraded.format.version, PrintFormatDefinition.currentVersion);
    expect(upgraded.format.header, 'New header');
    expect(upgraded.format.footer, 'New footer');
    expect(upgraded.format.blocks.first.text, 'Packaged text');
    expect(old.templateVersion, 1);
    expect(old.format.pageSize, 'a4');
    expect(old.format.header, 'Receipt header');
    expect(old.format.footer, 'Receipt footer');
  });

  test('defaults require a template compatible with the selected DocType', () {
    final catalog = PrintTemplateCatalog(templates: [template()]);
    final selected = catalog.withDefault(
      docType: 'Product',
      templateId: 'product_receipt_template',
    );

    expect(selected.defaultFor('Product')?.id, 'product_receipt_template');
    expect(
      () => catalog.withDefault(
        docType: 'Invoice',
        templateId: 'product_receipt_template',
      ),
      throwsA(isA<ContractError>()),
    );
    expect(catalog.defaultFor('Product'), isNull);
  });

  test('catalog JSON round trip is deterministic and preserves defaults', () {
    final alternate = PrintTemplateDefinition(
      id: 'product_summary_template',
      version: 1,
      moduleId: 'com.example.inventory',
      layout: PrintFormatDefinition(
        id: 'product_summary',
        docType: 'Product',
        label: 'Product summary',
        labelKey: layout.labelKey,
        pageSize: 'letter',
        orientation: 'portrait',
        blocks: layout.blocks,
        version: layout.version,
        header: 'Summary header',
      ),
    );
    final first = PrintTemplateCatalog(
      templates: [template(), alternate],
      defaultsByDocType: {'Product': 'product_summary_template'},
    );
    final second = PrintTemplateCatalog(
      templates: [alternate, template()],
      defaultsByDocType: {'Product': 'product_summary_template'},
    );
    final encoded = jsonEncode(first.toJson());
    final restored = PrintTemplateCatalog.fromJson(
      jsonDecode(encoded) as Map<String, dynamic>,
      docTypes: [product],
    );

    expect(encoded, jsonEncode(second.toJson()));
    expect(jsonEncode(restored.toJson()), encoded);
    expect(restored.defaultFor('Product')?.id, 'product_summary_template');
    expect(restored.templates.first.layout.header, 'Receipt header');
  });

  test(
    'catalog loader rejects duplicates, unknown keys, and invalid defaults',
    () {
      final serializedTemplate = template().toJson();
      final duplicated = {
        'templates': [serializedTemplate, serializedTemplate],
        'defaults': <Object>[],
      };
      expect(
        () => PrintTemplateCatalog.fromJson(duplicated, docTypes: [product]),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => PrintTemplateCatalog.fromJson(
          {
            'templates': [serializedTemplate],
            'defaults': [
              {'docType': 'Product', 'templateId': 'product_receipt_template'},
              {'docType': 'Product', 'templateId': 'product_receipt_template'},
            ],
          },
          docTypes: [product],
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => PrintTemplateCatalog.fromJson(
          {
            'templates': [serializedTemplate],
            'defaults': [
              {'docType': 'Product', 'templateId': 'missing_template'},
            ],
          },
          docTypes: [product],
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        () => PrintTemplateCatalog.fromJson(
          {
            'templates': [serializedTemplate],
            'defaults': <Object>[],
            'unexpected': true,
          },
          docTypes: [product],
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'catalog loader revalidates package layouts against current DocTypes',
    () {
      expect(
        () => PrintTemplateCatalog.fromJson({
          'templates': [template().toJson()],
          'defaults': <Object>[],
        }, docTypes: const <DocTypeDefinition>[]),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test('catalog rejects a template whose required field disappeared', () {
    final incompatible = DocTypeDefinition.fromJson({
      'name': 'Product',
      'moduleId': 'com.example.inventory',
      'schemaVersion': 2,
      'kind': 'operational',
      'label': 'Product',
      'labelKey': 'extension.com_example_inventory.product.label',
      'operations': ['read'],
      'permissions': {'read': 'extension.com_example_inventory.product.read'},
      'fields': [
        {
          'name': 'sku',
          'type': 'text',
          'required': true,
          'maxLength': 120,
          'label': 'SKU',
          'labelKey': 'extension.com_example_inventory.product.sku',
        },
      ],
      'ui': {
        'listColumns': ['sku'],
        'formFields': ['sku'],
        'detailFields': ['sku'],
      },
    });
    final catalog = PrintTemplateCatalog(templates: [template()]);

    expect(
      () => catalog.resolveCompatibleLayout(
        catalog.templates.single,
        currentDocTypes: [incompatible],
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test(
    'field blocks are typed placeholders constrained by permission projection',
    () {
      final catalog = PrintTemplateCatalog(templates: [template()]);
      final packaged = catalog.templates.single;

      expect(packaged.placeholderBindings, {'name'});
      expect(
        () => catalog.resolveCompatibleLayout(
          packaged,
          currentDocTypes: [product],
          permittedFields: const <String>{},
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        catalog
            .resolveCompatibleLayout(
              packaged,
              currentDocTypes: [product],
              permittedFields: const {'name'},
            )
            .blocks
            .first
            .type,
        'text',
      );
    },
  );

  test('editing an instance cannot change its template DocType', () {
    final instance = template().instantiate(instanceId: 'receipt_copy');
    final wrongDocType = PrintFormatDefinition(
      id: 'receipt_copy',
      docType: 'Invoice',
      label: 'Invoice',
      labelKey: layout.labelKey,
      pageSize: layout.pageSize,
      orientation: layout.orientation,
      blocks: layout.blocks,
    );

    expect(
      () => instance.withFormat(wrongDocType),
      throwsA(isA<ContractError>()),
    );
  });

  test('authoring publishes versioned immutable catalog snapshots', () {
    final empty = PrintTemplateCatalog(templates: []);
    final versionOne = empty.withTemplate(
      template(),
      currentDocTypes: [product],
      permittedFields: const {'name'},
    );
    final upgradedTemplate = PrintTemplateDefinition(
      id: template().id,
      version: 2,
      moduleId: template().moduleId,
      layout: PrintFormatDefinition(
        id: 'product_receipt_v2',
        docType: 'Product',
        label: 'Updated receipt',
        labelKey: layout.labelKey,
        pageSize: 'letter',
        orientation: 'landscape',
        blocks: layout.blocks,
        version: PrintFormatDefinition.currentVersion,
      ),
    );
    final versionTwo = versionOne.withTemplate(
      upgradedTemplate,
      currentDocTypes: [product],
      permittedFields: const {'name'},
    );

    expect(versionOne.templates.single.version, 1);
    expect(versionOne.templates.single.layout.pageSize, 'a4');
    expect(versionTwo.templates.single.version, 2);
    expect(versionTwo.templates.single.layout.pageSize, 'letter');
    expect(versionTwo.toJson()['templates'], isNotEmpty);
    expect(
      () => versionOne.withTemplate(
        upgradedTemplate,
        currentDocTypes: [product],
        permittedFields: const <String>{},
      ),
      throwsA(isA<ContractError>()),
    );
  });
}
