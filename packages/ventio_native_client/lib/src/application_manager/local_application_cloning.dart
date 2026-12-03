import 'package:ventio_core/ventio_core.dart';

class LocalApplicationCloneResult {
  const LocalApplicationCloneResult({
    required this.sourceModuleId,
    required this.bundle,
    required this.identifierRemaps,
    required this.unsupportedMappings,
  });

  final String sourceModuleId;
  final ExtensionBundle bundle;
  final Map<String, String> identifierRemaps;
  final List<String> unsupportedMappings;
}

class LocalApplicationCloner {
  const LocalApplicationCloner._();

  static LocalApplicationCloneResult clone({
    required ExtensionBundle source,
    required String moduleId,
    required String displayName,
    List<String> unsupportedMappings = const [],
  }) {
    final targetId = moduleId.trim();
    final targetName = displayName.trim();
    if (!isValidModuleId(targetId) || isReservedModuleId(targetId)) {
      throw const ContractError(
        'INVALID_CLONE_MODULE_ID',
        'Enter a valid, unused application ID.',
      );
    }
    if (targetId == source.moduleId) {
      throw const ContractError(
        'CLONE_ID_COLLISION',
        'A clone must use a new application ID.',
      );
    }
    if (targetName.isEmpty || targetName.length > 120) {
      throw const ContractError(
        'INVALID_CLONE_NAME',
        'Enter an application name up to 120 characters.',
      );
    }
    final sourceNamespace = _namespace(source.moduleId);
    final targetNamespace = _namespace(targetId);
    String remapNamespaceIdentifier(String value) =>
        value.startsWith(sourceNamespace)
        ? '$targetNamespace${value.substring(sourceNamespace.length)}'
        : value;
    const identifierFields = {
      'descriptionKey',
      'displayNameKey',
      'labelKey',
      'pageTitleKey',
      'readPermission',
      'writePermission',
    };
    Object? remapSchema(
      Object? value, {
      String? propertyName,
      String? parentName,
    }) => switch (value) {
      Map() => {
        for (final entry in value.entries)
          if (entry.key is String)
            (propertyName == 'englishCatalog'
                ? remapNamespaceIdentifier(entry.key as String)
                : entry.key as String): remapSchema(
              entry.value,
              propertyName: entry.key as String,
              parentName: propertyName,
            ),
      },
      List() =>
        value
            .map(
              (item) => remapSchema(
                item,
                propertyName: propertyName,
                parentName: parentName,
              ),
            )
            .toList(growable: false),
      String text when propertyName == 'moduleId' && text == source.moduleId =>
        targetId,
      String text
          when identifierFields.contains(propertyName) ||
              parentName == 'permissions' =>
        remapNamespaceIdentifier(text),
      _ => value,
    };

    final json = remapSchema(source.toJson()) as Map<String, dynamic>;
    final manifest = Map<String, dynamic>.from(json['manifest'] as Map)
      ..['moduleId'] = targetId
      ..['displayName'] = targetName;
    json['manifest'] = manifest;
    final catalog = Map<String, dynamic>.from(json['englishCatalog'] as Map);
    catalog[manifest['displayNameKey']] = targetName;
    json['englishCatalog'] = catalog;
    final cloned = ExtensionBundle.fromJson(
      json,
      allowSensitiveDocTypes: true,
    );
    return LocalApplicationCloneResult(
      sourceModuleId: source.moduleId,
      bundle: cloned,
      identifierRemaps: Map.unmodifiable({
        source.moduleId: targetId,
        sourceNamespace: targetNamespace,
      }),
      unsupportedMappings: List.unmodifiable(unsupportedMappings),
    );
  }

  static String _namespace(String moduleId) =>
      'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.';
}
