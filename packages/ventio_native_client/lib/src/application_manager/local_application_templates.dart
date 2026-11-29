import 'package:ventio_core/ventio_core.dart';

class LocalApplicationTemplate {
  const LocalApplicationTemplate({
    required this.templateId,
    required this.name,
    required this.description,
  });

  final String templateId;
  final String name;
  final String description;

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
}

class LocalApplicationTemplateCatalog {
  static const templates = <LocalApplicationTemplate>[
    LocalApplicationTemplate(
      templateId: 'inventory_starter',
      name: 'Inventory starter',
      description:
          'A simple item catalog with SKU, name and optional quantity fields.',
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
