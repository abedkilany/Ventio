import 'package:ventio_core/ventio_core.dart';

class LocalApplicationTemplate {
  const LocalApplicationTemplate({
    required this.templateId,
    required this.name,
    required this.description,
    this.productCatalog = false,
  });

  final String templateId;
  final String name;
  final String description;
  final bool productCatalog;

  ExtensionBundle instantiate({
    required String moduleId,
    required String displayName,
  }) {
    final normalizedId = moduleId.trim();
    final normalizedName = displayName.trim();
    if (!isValidModuleId(normalizedId) || isReservedModuleId(normalizedId)) {
      throw const ContractError(
        'INVALID_TEMPLATE_MODULE_ID',
        'Enter a valid, unused application ID.',
      );
    }
    if (normalizedName.isEmpty || normalizedName.length > 120) {
      throw const ContractError(
        'INVALID_TEMPLATE_NAME',
        'Enter an application name up to 120 characters.',
      );
    }
    if (productCatalog) {
      return _instantiateProductCatalog(normalizedId, normalizedName);
    }
    final slug = normalizedId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    final namespace = 'extension.$slug';
    final itemKey = '$namespace.item';
    final readPermission = '$itemKey.read';
    final createPermission = '$itemKey.create';
    final updatePermission = '$itemKey.update';
    return ExtensionBundle.fromJson({
      'manifest': {
        'manifestVersion': 0,
        'moduleId': normalizedId,
        'version': '0.1.0',
        'minPlatformApi': currentPlatformApiVersion,
        'displayName': normalizedName,
        'displayNameKey': '$namespace.module.name',
        'description': description,
        'descriptionKey': '$namespace.module.description',
        'englishCatalog': 'localization/en.$slug.json',
        'dependencies': <Object>[],
        'docTypes': ['Item'],
        'entryPoints': ['Item'],
        'commands': <Object>[],
        'requiredCapabilities': <Object>[],
        'offline': {'enabled': false, 'allowedCommands': <Object>[]},
      },
      'docTypes': [
        {
          'name': 'Item',
          'moduleId': normalizedId,
          'schemaVersion': 1,
          'kind': 'operational',
          'label': 'Inventory item',
          'labelKey': '$itemKey.label',
          'operations': ['read', 'create', 'update'],
          'permissions': {
            'read': readPermission,
            'create': createPermission,
            'update': updatePermission,
          },
          'fields': [
            {
              'name': 'sku',
              'type': 'text',
              'required': true,
              'maxLength': 64,
              'label': 'SKU',
              'labelKey': '$itemKey.sku',
            },
            {
              'name': 'name',
              'type': 'text',
              'required': true,
              'maxLength': 120,
              'label': 'Name',
              'labelKey': '$itemKey.name',
            },
            {
              'name': 'quantity',
              'type': 'decimal',
              'required': false,
              'precision': 2,
              'label': 'Quantity',
              'labelKey': '$itemKey.quantity',
              'readPermission': readPermission,
              'writePermission': updatePermission,
            },
          ],
          'ui': {
            'listColumns': ['sku', 'name', 'quantity'],
            'formFields': ['sku', 'name', 'quantity'],
            'detailFields': ['sku', 'name', 'quantity'],
          },
        },
      ],
      'reports': <Object>[],
      'printFormats': <Object>[],
      'dependencyVersions': <String, String>{},
      'englishCatalog': {
        '$namespace.module.name': normalizedName,
        '$namespace.module.description': description,
        '$itemKey.label': 'Inventory item',
        '$itemKey.sku': 'SKU',
        '$itemKey.name': 'Name',
        '$itemKey.quantity': 'Quantity',
      },
    });
  }

  ExtensionBundle _instantiateProductCatalog(
    String normalizedId,
    String normalizedName,
  ) {
    final slug = normalizedId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    final namespace = 'extension.$slug';
    final productKey = '$namespace.product';
    final readPermission = '$productKey.read';
    final createPermission = '$productKey.create';
    final updatePermission = '$productKey.update';
    const fieldNames = [
      'sku',
      'product_name',
      'category',
      'cost_price',
      'selling_price',
      'stock_quantity',
    ];
    final fields = [
      {
        'name': 'sku',
        'type': 'text',
        'required': true,
        'maxLength': 64,
        'label': 'SKU',
        'labelKey': '$productKey.sku',
      },
      {
        'name': 'product_name',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Product name',
        'labelKey': '$productKey.product_name',
      },
      {
        'name': 'category',
        'type': 'text',
        'required': false,
        'maxLength': 120,
        'label': 'Category',
        'labelKey': '$productKey.category',
      },
      {
        'name': 'cost_price',
        'type': 'decimal',
        'required': false,
        'precision': 2,
        'label': 'Cost price',
        'labelKey': '$productKey.cost_price',
      },
      {
        'name': 'selling_price',
        'type': 'decimal',
        'required': false,
        'precision': 2,
        'label': 'Selling price',
        'labelKey': '$productKey.selling_price',
      },
      {
        'name': 'stock_quantity',
        'type': 'decimal',
        'required': false,
        'precision': 2,
        'label': 'Stock quantity',
        'labelKey': '$productKey.stock_quantity',
        'readPermission': readPermission,
        'writePermission': updatePermission,
      },
    ];
    return ExtensionBundle.fromJson({
      'manifest': {
        'manifestVersion': 0,
        'moduleId': normalizedId,
        'version': '0.1.0',
        'minPlatformApi': currentPlatformApiVersion,
        'displayName': normalizedName,
        'displayNameKey': '$namespace.module.name',
        'description': description,
        'descriptionKey': '$namespace.module.description',
        'englishCatalog': 'localization/en.$slug.json',
        'dependencies': <Object>[],
        'docTypes': ['Product'],
        'entryPoints': ['Product'],
        'commands': <Object>[],
        'requiredCapabilities': <Object>[],
        'offline': {'enabled': false, 'allowedCommands': <Object>[]},
      },
      'docTypes': [
        {
          'name': 'Product',
          'moduleId': normalizedId,
          'schemaVersion': 1,
          'kind': 'operational',
          'label': 'Product',
          'labelKey': '$productKey.label',
          'operations': ['read', 'create', 'update'],
          'permissions': {
            'read': readPermission,
            'create': createPermission,
            'update': updatePermission,
          },
          'fields': fields,
          'ui': {
            'listColumns': fieldNames,
            'formFields': fieldNames,
            'detailFields': fieldNames,
          },
        },
      ],
      'reports': <Object>[],
      'printFormats': <Object>[],
      'dependencyVersions': <String, String>{},
      'englishCatalog': {
        '$namespace.module.name': normalizedName,
        '$namespace.module.description': description,
        '$productKey.label': 'Product',
        '$productKey.sku': 'SKU',
        '$productKey.product_name': 'Product name',
        '$productKey.category': 'Category',
        '$productKey.cost_price': 'Cost price',
        '$productKey.selling_price': 'Selling price',
        '$productKey.stock_quantity': 'Stock quantity',
      },
    });
  }
}

class LocalApplicationTemplateCatalog {
  static const templates = <LocalApplicationTemplate>[
    LocalApplicationTemplate(
      templateId: 'inventory_starter',
      name: 'Inventory starter',
      description:
          'A simple item catalog with SKU, name and optional quantity fields.',
    ),
    LocalApplicationTemplate(
      templateId: 'product_catalog_starter',
      name: 'Product catalog',
      description:
          'A product catalog with SKU, name, category, cost, selling price and stock quantity.',
      productCatalog: true,
    ),
  ];

  static LocalApplicationTemplate byId(String templateId) {
    for (final template in templates) {
      if (template.templateId == templateId) return template;
    }
    throw const ContractError(
      'APPLICATION_TEMPLATE_NOT_FOUND',
      'Choose an available application template.',
    );
  }
}
