// S091 user-state persistence regression definitions; source-only, NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/stage091_print_template_state_repository.dart';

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
      'labelKey': 'extension.com_example_inventory.print.receipt',
      'pageSize': 'a4',
      'orientation': 'portrait',
      'version': PrintFormatDefinition.currentVersion,
      'blocks': [
        {'type': 'field', 'field': 'name'},
      ],
    },
    moduleId: 'com.example.inventory',
    docTypes: [product],
  );
  final template = PrintTemplateDefinition(
    id: 'product_receipt_template',
    version: 1,
    moduleId: 'com.example.inventory',
    layout: layout,
  );
  final catalog = PrintTemplateCatalog(templates: [template]);

  test('S091 user copies and per-DocType default survive persistent JSON', () {
    final first = template.instantiate(instanceId: 'product_receipt_copy');
    final second = template.instantiate(instanceId: 'product_receipt_copy_two');
    final saved = Stage091PrintTemplateState.empty(
      'Product',
    ).withInstance(first).withInstance(second).withDefault(first.format.id);
    final restored = Stage091PrintTemplateState.fromJson(
      saved.toJson(),
      docTypeName: 'Product',
      catalog: catalog,
      currentDocTypes: [product],
    );

    expect(restored.instances.map((item) => item.format.id), [
      'product_receipt_copy',
      'product_receipt_copy_two',
    ]);
    expect(restored.defaultInstanceId, 'product_receipt_copy');
    expect(restored.instances.first.templateId, template.id);
  });

  test('S091 deleting the selected instance clears only that default', () {
    final first = template.instantiate(instanceId: 'product_receipt_copy');
    final second = template.instantiate(instanceId: 'product_receipt_copy_two');
    final initial = Stage091PrintTemplateState.empty(
      'Product',
    ).withInstance(first).withInstance(second).withDefault(first.format.id);

    final afterDelete = initial.withoutInstance(first.format.id);
    expect(afterDelete.instances.map((item) => item.format.id), [
      'product_receipt_copy_two',
    ]);
    expect(afterDelete.defaultInstanceId, isNull);
    expect(initial.instances, hasLength(2));
    expect(initial.defaultInstanceId, 'product_receipt_copy');
  });

  test('S091 state rejects a default that does not name a saved copy', () {
    expect(
      () => Stage091PrintTemplateState.empty(
        'Product',
      ).withDefault('missing_copy'),
      throwsA(isA<ContractError>()),
    );
  });

  test('S091 instances reject incompatible template or DocType versions', () {
    final serialized = template
        .instantiate(instanceId: 'product_receipt_copy')
        .toJson();
    expect(
      () => PrintTemplateInstance.fromJson(
        {...serialized, 'templateId': 'missing_template'},
        catalog: catalog,
        currentDocTypes: [product],
      ),
      throwsA(isA<ContractError>()),
    );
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
    expect(
      () => PrintTemplateInstance.fromJson(
        serialized,
        catalog: catalog,
        currentDocTypes: [incompatible],
      ),
      throwsA(isA<ContractError>()),
    );
  });
}
