import 'print_format_metadata.dart';
import 'contracts.dart';
import 'metadata.dart';

final RegExp _templateIdentifier = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

/// A packaged, versioned instance of a validated S090 print layout.
///
/// The package contains data only. It cannot add scripts, expressions, assets,
/// or renderer behavior. [layout] must already have been validated against
/// its DocType by [PrintFormatDefinition.fromJson].
class PrintTemplateDefinition {
  const PrintTemplateDefinition({
    required this.id,
    required this.version,
    required this.moduleId,
    required this.layout,
  });

  final String id;
  final int version;
  final String moduleId;
  final PrintFormatDefinition layout;

  /// Placeholder bindings are the validated S090 field and table blocks.
  /// Literal text is never interpolated or evaluated as a template expression.
  Set<String> get placeholderBindings => Set.unmodifiable({
        for (final block in layout.blocks)
          if (block.type == 'field') block.field!,
        for (final block in layout.blocks)
          if (block.type == 'table')
            for (final column in block.columns) '${block.field}.$column',
      });

  factory PrintTemplateDefinition.fromJson(
    Map<String, dynamic> json, {
    required List<DocTypeDefinition> docTypes,
    Set<String>? permittedFields,
  }) {
    _checkTemplateKeys(json, const {'id', 'version', 'moduleId', 'layout'});
    final id = requireString(json, 'id');
    final versionValue = json['version'];
    final moduleId = requireString(json, 'moduleId');
    final rawLayout = requireMap(json['layout'], 'layout');
    if (!_templateIdentifier.hasMatch(id) ||
        versionValue is! int ||
        versionValue < 1 ||
        !RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$').hasMatch(moduleId)) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE',
        'Print template identity or version is invalid.',
      );
    }
    final layout = PrintFormatDefinition.fromJson(
      rawLayout,
      moduleId: moduleId,
      docTypes: docTypes,
      permittedFields: permittedFields,
    );
    return PrintTemplateDefinition(
      id: id,
      version: versionValue,
      moduleId: moduleId,
      layout: layout,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'moduleId': moduleId,
        'layout': layout.toJson(),
      };

  /// Creates a separate, editable copy while leaving this package unchanged.
  PrintTemplateInstance instantiate({
    required String instanceId,
    String? label,
  }) {
    final instanceLabel = label ?? layout.label;
    if (!_templateIdentifier.hasMatch(instanceId) ||
        instanceLabel.trim().isEmpty ||
        instanceLabel.length > 120) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_INSTANCE',
        'Print template instance identity or label is invalid.',
      );
    }
    final json = layout.toJson()
      ..['id'] = instanceId
      ..['label'] = instanceLabel;
    final copy = PrintFormatDefinition(
      id: json['id'] as String,
      docType: layout.docType,
      label: json['label'] as String,
      labelKey: layout.labelKey,
      pageSize: layout.pageSize,
      orientation: layout.orientation,
      blocks: List.unmodifiable(layout.blocks),
      version: layout.version,
      header: layout.header,
      footer: layout.footer,
    );
    return PrintTemplateInstance(
      templateId: id,
      templateVersion: version,
      format: copy,
    );
  }
}

/// A user-owned copy of a packaged layout. Editing a copy never changes its
/// source template or another instance.
class PrintTemplateInstance {
  const PrintTemplateInstance({
    required this.templateId,
    required this.templateVersion,
    required this.format,
  });

  final String templateId;
  final int templateVersion;
  final PrintFormatDefinition format;

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'templateVersion': templateVersion,
        'format': format.toJson(),
      };

  factory PrintTemplateInstance.fromJson(
    Map<String, dynamic> json, {
    required PrintTemplateCatalog catalog,
    required List<DocTypeDefinition> currentDocTypes,
    Set<String>? permittedFields,
  }) {
    _checkTemplateKeys(json, const {'templateId', 'templateVersion', 'format'});
    final templateId = requireString(json, 'templateId');
    final version = json['templateVersion'];
    final template = catalog.templates.where((item) => item.id == templateId);
    if (version is! int ||
        template.length != 1 ||
        version < 1 ||
        version > template.single.version) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_INSTANCE',
        'The template instance does not reference a compatible package version.',
      );
    }
    final rawFormat = requireMap(json['format'], 'format');
    final format = PrintFormatDefinition.fromJson(
      rawFormat,
      moduleId: template.single.moduleId,
      docTypes: currentDocTypes,
      permittedFields: permittedFields,
    );
    if (format.docType != template.single.layout.docType ||
        format.version != PrintFormatDefinition.currentVersion) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE',
        'The editable copy is incompatible with its packaged template.',
      );
    }
    return PrintTemplateInstance(
      templateId: templateId,
      templateVersion: version,
      format: format,
    );
  }

  /// Explicitly replaces this instance with a newer compatible package copy.
  /// The caller must opt in; resolution never upgrades an instance silently.
  PrintTemplateInstance upgradeTo(
    PrintTemplateDefinition newerTemplate, {
    required List<DocTypeDefinition> currentDocTypes,
    Set<String>? permittedFields,
  }) {
    if (newerTemplate.id != templateId ||
        newerTemplate.version <= templateVersion) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_UPGRADE',
        'Upgrade must target a newer version of the same template.',
      );
    }
    final compatible = PrintFormatDefinition.fromJson(
      newerTemplate.layout.toJson(),
      moduleId: newerTemplate.moduleId,
      docTypes: currentDocTypes,
      permittedFields: permittedFields,
    );
    if (compatible.docType != format.docType) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE',
        'An upgrade must retain the instance DocType.',
      );
    }
    return PrintTemplateInstance(
      templateId: newerTemplate.id,
      templateVersion: newerTemplate.version,
      format: PrintFormatDefinition(
        id: format.id,
        docType: compatible.docType,
        label: format.label,
        labelKey: compatible.labelKey,
        pageSize: compatible.pageSize,
        orientation: compatible.orientation,
        blocks: List.unmodifiable(compatible.blocks),
        version: compatible.version,
        header: compatible.header,
        footer: compatible.footer,
      ),
    );
  }

  PrintTemplateInstance withFormat(PrintFormatDefinition editedFormat) {
    if (editedFormat.docType != format.docType ||
        editedFormat.id != format.id) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE',
        'An edited instance must retain its identity and template DocType.',
      );
    }
    return PrintTemplateInstance(
      templateId: templateId,
      templateVersion: templateVersion,
      format: editedFormat,
    );
  }
}

/// Immutable template catalog and per-DocType defaults.
class PrintTemplateCatalog {
  PrintTemplateCatalog({
    required List<PrintTemplateDefinition> templates,
    Map<String, String> defaultsByDocType = const {},
  })  : templates = List.unmodifiable(templates),
        defaultsByDocType = Map.unmodifiable(defaultsByDocType) {
    if (templates.length > PrintFormatDefinition.maxFormatsPerBundle ||
        templates.map((template) => template.id).toSet().length !=
            templates.length) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_CATALOG',
        'Template catalog has duplicate identities or exceeds its limit.',
      );
    }
    for (final entry in defaultsByDocType.entries) {
      final match = templates.where((template) => template.id == entry.value);
      if (match.length != 1 || match.single.layout.docType != entry.key) {
        throw const ContractError(
          'INCOMPATIBLE_PRINT_TEMPLATE_DEFAULT',
          'A DocType default must select a compatible packaged template.',
        );
      }
    }
  }

  final List<PrintTemplateDefinition> templates;
  final Map<String, String> defaultsByDocType;

  factory PrintTemplateCatalog.fromJson(
    Map<String, dynamic> json, {
    required List<DocTypeDefinition> docTypes,
    Set<String>? permittedFields,
  }) {
    _checkCatalogKeys(json, const {'templates', 'defaults'});
    final rawTemplates = requireList(json, 'templates');
    final rawDefaults = requireList(json, 'defaults');
    if (rawTemplates.length > PrintFormatDefinition.maxFormatsPerBundle ||
        rawDefaults.length > PrintFormatDefinition.maxFormatsPerBundle) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_CATALOG',
        'Template catalog exceeds its supported size.',
      );
    }
    final templates = rawTemplates
        .map(
          (raw) => PrintTemplateDefinition.fromJson(
            requireMap(raw, 'templates[]'),
            docTypes: docTypes,
            permittedFields: permittedFields,
          ),
        )
        .toList(growable: false);
    final defaults = <String, String>{};
    for (final raw in rawDefaults) {
      final entry = requireMap(raw, 'defaults[]');
      _checkCatalogKeys(entry, const {'docType', 'templateId'});
      final docType = requireString(entry, 'docType');
      final templateId = requireString(entry, 'templateId');
      if (defaults.containsKey(docType)) {
        throw const ContractError(
          'INVALID_PRINT_TEMPLATE_CATALOG',
          'A DocType may have only one default template.',
        );
      }
      defaults[docType] = templateId;
    }
    return PrintTemplateCatalog(
      templates: templates,
      defaultsByDocType: defaults,
    );
  }

  /// Produces a canonical JSON shape independent of input map/list ordering.
  Map<String, dynamic> toJson() {
    final sortedTemplates = templates.toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    final sortedDocTypes = defaultsByDocType.keys.toList(growable: false)
      ..sort();
    return {
      'templates': sortedTemplates
          .map((template) => template.toJson())
          .toList(growable: false),
      'defaults': sortedDocTypes
          .map(
            (docType) => {
              'docType': docType,
              'templateId': defaultsByDocType[docType],
            },
          )
          .toList(growable: false),
    };
  }

  PrintTemplateDefinition? defaultFor(String docType) {
    final id = defaultsByDocType[docType];
    if (id == null) return null;
    return templates.firstWhere((template) => template.id == id);
  }

  PrintTemplateCatalog withDefault({
    required String docType,
    required String templateId,
  }) {
    final template = templates.where((item) => item.id == templateId);
    if (template.length != 1 || template.single.layout.docType != docType) {
      throw const ContractError(
        'INCOMPATIBLE_PRINT_TEMPLATE_DEFAULT',
        'The selected template is missing or targets another DocType.',
      );
    }
    return PrintTemplateCatalog(
      templates: templates,
      defaultsByDocType: {...defaultsByDocType, docType: templateId},
    );
  }

  /// Adds a new versioned template or publishes the next version of an
  /// existing template. The caller supplies the live DocType schema and field
  /// projection captured by the trusted authoring transaction; the catalog
  /// remains immutable, so editing never mutates an earlier package snapshot.
  PrintTemplateCatalog withTemplate(
    PrintTemplateDefinition template, {
    required List<DocTypeDefinition> currentDocTypes,
    Set<String>? permittedFields,
  }) {
    final matches = templates.where((item) => item.id == template.id);
    if (matches.length > 1) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_CATALOG',
        'The existing template identity is ambiguous.',
      );
    }
    final previous = matches.isEmpty ? null : matches.single;
    if (previous == null) {
      if (template.version != 1 ||
          templates.length >= PrintFormatDefinition.maxFormatsPerBundle) {
        throw const ContractError(
          'INVALID_PRINT_TEMPLATE_VERSION',
          'A new template must begin at version one within the catalog limit.',
        );
      }
    } else if (template.moduleId != previous.moduleId ||
        template.layout.docType != previous.layout.docType ||
        template.version != previous.version + 1) {
      throw const ContractError(
        'INVALID_PRINT_TEMPLATE_VERSION',
        'A template update must preserve its module and DocType and increment its version once.',
      );
    }
    final validated = PrintTemplateDefinition.fromJson(
      template.toJson(),
      docTypes: currentDocTypes,
      permittedFields: permittedFields,
    );
    final next = [...templates];
    final index = next.indexWhere((item) => item.id == template.id);
    if (index < 0) {
      next.add(validated);
    } else {
      next[index] = validated;
    }
    return PrintTemplateCatalog(
      templates: next,
      defaultsByDocType: defaultsByDocType,
    );
  }

  /// Revalidates the packaged layout against the currently installed schema.
  /// A changed or missing field makes the template incompatible.
  PrintFormatDefinition resolveCompatibleLayout(
    PrintTemplateDefinition template, {
    required List<DocTypeDefinition> currentDocTypes,
    Set<String>? permittedFields,
  }) {
    final matches = templates.where((item) => item.id == template.id);
    if (matches.length != 1) {
      throw const ContractError(
        'UNKNOWN_PRINT_TEMPLATE',
        'The template is not part of this catalog.',
      );
    }
    final canonical = matches.single;
    return PrintFormatDefinition.fromJson(
      canonical.layout.toJson(),
      moduleId: canonical.moduleId,
      docTypes: currentDocTypes,
      permittedFields: permittedFields,
    );
  }
}

void _checkTemplateKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const ContractError(
      'INVALID_PRINT_TEMPLATE',
      'Print template contains unsupported properties.',
    );
  }
}

void _checkCatalogKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const ContractError(
      'INVALID_PRINT_TEMPLATE_CATALOG',
      'Print template catalog contains unsupported properties.',
    );
  }
}
