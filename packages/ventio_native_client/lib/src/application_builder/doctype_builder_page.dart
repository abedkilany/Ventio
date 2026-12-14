import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../application_runtime/dynamic_record_details_page.dart';
import '../application_runtime/dynamic_record_form_page.dart';
import '../application_runtime/dynamic_record_grid_page.dart';
import '../application_runtime/page_layout_renderer.dart';
import '../database/local_command_queue.dart';
import '../database/queued_record_reconciliation.dart';
import '../host/host_credentials.dart';
import '../host/host_transport.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import '../synchronization/host_sync_service.dart';
import 'builder_host_support.dart';
import 'builder_reports_and_widgets.dart'
    show
        BuilderFieldCard,
        BuilderLocalOnlyNotice,
        BuilderRecordCard,
        BuilderStateCard,
        builderDocTypeIdentifierError,
        builderEnumValue,
        builderIdentifierError,
        builderRequiredText,
        builderIsHostRecordReadDenial,
        builderMessageNamespace;
import 'builder_support.dart';

String _suggestBuilderIdentifier(
  String label, {
  required String fallback,
  Set<String> used = const {},
  String prefix = '',
}) {
  final words = RegExp(r'[A-Za-z0-9]+')
      .allMatches(label.toLowerCase())
      .map((match) => match.group(0)!)
      .toList(growable: false);
  var base = words.isEmpty ? fallback : words.join('_');
  if (!RegExp(r'^[a-z]').hasMatch(base)) base = '${fallback}_$base';
  base = '$prefix$base';
  if (base.length > 64) {
    base = base.substring(0, 64).replaceFirst(RegExp(r'_+$'), '');
  }
  var candidate = base;
  var suffix = 2;
  while (used.any((id) => id.toLowerCase() == candidate.toLowerCase())) {
    final tail = '_$suffix';
    final head = base.substring(
      0,
      (64 - tail.length).clamp(1, base.length).toInt(),
    );
    candidate = '$head$tail';
    suffix++;
  }
  return candidate;
}

String _suggestDocTypeIdentifier(String label, Set<String> used) {
  final base = _suggestBuilderIdentifier(label, fallback: 'docType')
      .split('_')
      .map(
        (word) => word.isEmpty ? '' : word[0].toUpperCase() + word.substring(1),
      )
      .join();
  var candidate = base;
  var suffix = 2;
  while (used.any((name) => name.toLowerCase() == candidate.toLowerCase())) {
    final tail = '$suffix';
    final headLength = (80 - tail.length).clamp(1, base.length).toInt();
    candidate = '${base.substring(0, headLength)}$tail';
    suffix++;
  }
  return candidate;
}

class _BuilderLayoutSnapshot {
  const _BuilderLayoutSnapshot({
    required this.pageChildren,
    required this.pageDirection,
    required this.pageEnabled,
    required this.listColumns,
    required this.formFields,
    required this.formSections,
    required this.detailFields,
  });

  final List<Map<String, dynamic>> pageChildren;
  final String pageDirection;
  final bool pageEnabled;
  final List<String> listColumns;
  final List<String> formFields;
  final List<Map<String, dynamic>> formSections;
  final List<String> detailFields;
}

void _renameCalculationReferences(
  Iterable<Map<String, dynamic>> fields, {
  Map<String, String> scopeRenames = const {},
  String? childTableFieldName,
  Map<String, String> childRenames = const {},
  Map<String, dynamic>? candidateField,
}) {
  if (scopeRenames.isEmpty && childRenames.isEmpty) return;

  void renameExpression(Object? node, {required bool childScope}) {
    if (node is Map) {
      final operation = node['op'];
      if (operation == 'field') {
        final name = node['name'];
        final renames = childScope ? childRenames : scopeRenames;
        if (name is String && renames.containsKey(name)) {
          node['name'] = renames[name];
        }
        return;
      }
      if (operation == 'sum') {
        final renames = childScope ? childRenames : scopeRenames;
        final rowsField = node['rowsField'];
        if (rowsField is String && renames.containsKey(rowsField)) {
          node['rowsField'] = renames[rowsField];
        }
        if (!childScope &&
            childRenames.isNotEmpty &&
            node['rowsField'] == childTableFieldName) {
          renameExpression(node['value'], childScope: true);
        }
        return;
      }
      for (final key in const [
        'left',
        'right',
        'values',
        'condition',
        'then',
        'else',
        'value',
      ]) {
        renameExpression(node[key], childScope: childScope);
      }
    } else if (node is List) {
      for (final item in node) {
        renameExpression(item, childScope: childScope);
      }
    }
  }

  for (final field in [...fields, ?candidateField]) {
    final calculation = field['calculation'];
    if (calculation is! Map) continue;
    for (final key in const ['leftField', 'rightField', 'rowsField']) {
      final name = calculation[key];
      if (name is String && scopeRenames.containsKey(name)) {
        calculation[key] = scopeRenames[name];
      }
    }
    if (calculation['type'] == 'sum' &&
        childRenames.isNotEmpty &&
        calculation['rowsField'] == childTableFieldName) {
      final valueField = calculation['valueField'];
      if (valueField is String && childRenames.containsKey(valueField)) {
        calculation['valueField'] = childRenames[valueField];
      }
    }
    renameExpression(calculation['expression'], childScope: false);
  }
}

class _FieldEditorResult {
  const _FieldEditorResult({
    required this.field,
    this.childFieldRenames = const {},
  });

  final Map<String, dynamic> field;
  final Map<String, String> childFieldRenames;
}

class _ChildDocTypeEditorResult {
  const _ChildDocTypeEditorResult({
    required this.definition,
    this.fieldRenames = const {},
    this.removedFieldNames = const {},
  });

  final Map<String, dynamic> definition;
  final Map<String, String> fieldRenames;
  final Set<String> removedFieldNames;
}

Object? _copyJsonValue(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        if (entry.key is String)
          entry.key as String: _copyJsonValue(entry.value),
    };
  }
  if (value is List) {
    return value.map(_copyJsonValue).toList(growable: true);
  }
  return value;
}

Map<String, dynamic> _copyJsonMap(Map value) =>
    Map<String, dynamic>.from(_copyJsonValue(value)! as Map);

class DocTypeBuilderPage extends StatefulWidget {
  const DocTypeBuilderPage({
    required this.store,
    this.applicationService,
    required this.moduleId,
    this.existing,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final Map<String, dynamic>? existing;

  @override
  State<DocTypeBuilderPage> createState() => _DocTypeBuilderPageState();
}

class _DocTypeBuilderPageState extends State<DocTypeBuilderPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  final _nameController = TextEditingController();
  final _labelController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _pageTitleController = TextEditingController();
  final _pageOrderController = TextEditingController();
  final _seriesIdController = TextEditingController();
  final _seriesPrefixController = TextEditingController();
  final _seriesPaddingController = TextEditingController(text: '6');
  final _seriesDateFormatController = TextEditingController();
  String? _seriesField;
  String _seriesResetPolicy = 'never';
  String _seriesGapPolicy = 'preserve';
  String _seriesScope = 'doctype';
  bool _namingEnabled = false;
  bool _advancedExpanded = false;
  bool _seriesIdCustomized = false;
  bool _governedLifecycleEnabled = false;
  String _pageIcon = 'list';
  String? _titleField;
  bool _pageTitleCustomized = false;
  bool _docTypeIdCustomized = false;
  final Set<String> _existingDocTypeIds = {};
  final _basicAnchor = GlobalKey();
  final _fieldsAnchor = GlobalKey();
  final _advancedAnchor = GlobalKey();
  final _layoutAnchor = GlobalKey();
  String? _hierarchyParentField;
  int _hierarchyMaxDepth = 16;
  final _formKey = GlobalKey<FormState>();
  final List<Map<String, dynamic>> _fields = [];
  final List<Map<String, dynamic>> _crossFieldRules = [];
  final List<Map<String, dynamic>> _relationships = [];
  final Set<String> _customFieldIds = {};
  final List<String> _listColumns = [];
  final List<String> _formFields = [];
  final List<Map<String, dynamic>> _formSections = [];
  final List<Map<String, dynamic>> _formFieldConditions = [];
  final List<Map<String, dynamic>> _localActions = [];
  final List<Map<String, dynamic>> _pageLayoutChildren = [];
  final List<_BuilderLayoutSnapshot> _layoutUndoStack = [];
  final List<Map<String, dynamic>> _initialPageLayoutChildren = [];
  final List<String> _initialListColumns = [];
  final List<String> _initialFormFields = [];
  final List<Map<String, dynamic>> _initialFormSections = [];
  final List<String> _initialDetailFields = [];
  bool _initialPageLayoutEnabled = false;
  String _initialPageLayoutDirection = 'column';
  bool _pageLayoutEnabled = false;
  String _pageLayoutDirection = 'column';
  int _pageLayoutNodeSequence = 0;
  final _actionIdController = TextEditingController();
  final _actionLabelController = TextEditingController();
  List<String> _actionTargetDocTypes = const [];
  String _actionPlacement = 'listToolbar';
  String _actionKind = 'openList';
  String? _actionTargetDocType;
  bool _actionEditorVisible = false;
  bool _actionIdCustomized = false;
  final _newSectionIdController = TextEditingController();
  final _newSectionLabelController = TextEditingController();
  bool _newSectionIdCustomized = false;
  final _conditionValueController = TextEditingController();
  String? _conditionTarget;
  String? _conditionProperty;
  String? _conditionSource;
  String _conditionOperator = 'eq';
  final List<String> _detailFields = [];
  final List<String> _operations = [];
  final List<Map<String, dynamic>> _migrationSteps = [];
  final List<Map<String, dynamic>> _priorMigrations = [];
  bool _saving = false;
  String _docTypeKind = 'operational';
  late final String _initialDraftFingerprint;
  bool _leaveDialogOpen = false;
  ModalRoute<dynamic>? _leaveGuardRoute;

  @override
  void initState() {
    super.initState();
    unawaited(_loadExistingDocTypeIds());
    final metadata = widget.existing;
    if (metadata != null) {
      // Preserve the existing classification when the Builder edits a
      // DocType. New DocTypes retain the ordinary operational default.
      _docTypeKind = metadata['kind'] as String;
      _nameController.text = metadata['name'] as String;
      _labelController.text = metadata['label'] as String;
      _descriptionController.text = (metadata['description'] as String?) ?? '';
      final ui = metadata['ui'];
      final rawActions = ui is Map ? ui['actions'] : null;
      if (rawActions is Map && rawActions['items'] is List) {
        _localActions.addAll(
          (rawActions['items'] as List).whereType<Map>().map(
            (action) => Map<String, dynamic>.from(action),
          ),
        );
      }
      final rawPageLayout = ui is Map ? ui['pageLayout'] : null;
      if (rawPageLayout is Map && rawPageLayout['root'] is Map) {
        final root = rawPageLayout['root'] as Map;
        _pageLayoutEnabled = true;
        _pageLayoutDirection = root['direction'] == 'row' ? 'row' : 'column';
        final rawChildren = root['children'];
        if (rawChildren is List) {
          _pageLayoutChildren.addAll(
            rawChildren.whereType<Map>().map(_copyPageLayoutNode),
          );
          _pageLayoutNodeSequence = _pageLayoutChildren.length;
        }
      }
      _pageTitleController.text = ui is Map && ui['pageTitle'] is String
          ? ui['pageTitle'] as String
          : metadata['label'] as String;
      _pageTitleCustomized =
          _pageTitleController.text != (metadata['label'] as String);
      _pageOrderController.text = ui is Map && ui['pageOrder'] is int
          ? (ui['pageOrder'] as int).toString()
          : '0';
      _pageIcon =
          ui is Map && builderGeneratedPageIcons.containsKey(ui['pageIcon'])
          ? ui['pageIcon'] as String
          : 'list';
      final rawHierarchy = metadata['hierarchy'];
      if (rawHierarchy is Map) {
        _hierarchyParentField = rawHierarchy['parentField'] as String?;
        _hierarchyMaxDepth = rawHierarchy['maxDepth'] as int? ?? 16;
      }
      final rawNaming = metadata['naming'];
      if (rawNaming is Map) {
        _namingEnabled = true;
        _seriesIdController.text = rawNaming['seriesId'] as String? ?? '';
        _seriesIdCustomized = true;
        _seriesPrefixController.text = rawNaming['prefix'] as String? ?? '';
        _seriesPaddingController.text = (rawNaming['padding'] as int? ?? 6)
            .toString();
        _seriesField = rawNaming['field'] as String?;
        _seriesDateFormatController.text =
            rawNaming['dateFormat'] as String? ?? '';
        _seriesResetPolicy = rawNaming['resetPolicy'] as String? ?? 'never';
        _seriesGapPolicy = rawNaming['gapPolicy'] as String? ?? 'preserve';
        _seriesScope = rawNaming['scope'] as String? ?? 'doctype';
      }
      final rawBusinessOperations = metadata['businessOperations'];
      _governedLifecycleEnabled =
          rawBusinessOperations is List &&
          rawBusinessOperations.any((operation) {
            if (operation is! Map || operation['effects'] is! List) {
              return false;
            }
            return (operation['effects'] as List).any(
              (effect) =>
                  effect is Map &&
                  (effect['type'] == 'document.transition' ||
                      effect['type'] == 'document.amend'),
            );
          });
      final rawMigrations = metadata['migrations'];
      if (rawMigrations is List) {
        _priorMigrations.addAll(
          rawMigrations.map(
            (migration) => Map<String, dynamic>.from(migration as Map),
          ),
        );
      }
      final rawOperations = metadata['operations'];
      _operations.addAll(
        rawOperations is List
            ? rawOperations.whereType<String>().where(
                const {'read', 'create', 'update', 'delete'}.contains,
              )
            : const ['read', 'create', 'update'],
      );
      _fields.addAll(
        (metadata['fields'] as List).map((field) => _copyJsonMap(field as Map)),
      );
      final rawCrossFieldRules = metadata['crossFieldValidations'];
      if (rawCrossFieldRules is List) {
        _crossFieldRules.addAll(
          rawCrossFieldRules.map(
            (rule) => Map<String, dynamic>.from(rule as Map),
          ),
        );
      }
      final rawRelationships = metadata['relationships'];
      if (rawRelationships is List) {
        _relationships.addAll(
          rawRelationships.whereType<Map>().map(
            (item) => Map<String, dynamic>.from(item),
          ),
        );
      }
      final rawCustomFields = metadata['customFields'];
      if (rawCustomFields is List) {
        _customFieldIds.addAll(
          rawCustomFields
              .whereType<Map>()
              .map((field) => field['name'])
              .whereType<String>(),
        );
      }
      final names = _fields.map((field) => field['name']! as String).toList();
      final rawListColumns = ui is Map ? ui['listColumns'] : null;
      final rawFormFields = ui is Map ? ui['formFields'] : null;
      final rawFormSections = ui is Map ? ui['formSections'] : null;
      final rawFormFieldConditions = ui is Map
          ? ui['formFieldConditions']
          : null;
      final rawDetailFields = ui is Map ? ui['detailFields'] : null;
      final rawTitleField = ui is Map ? ui['titleField'] : null;
      _listColumns.addAll(
        rawListColumns is List
            ? rawListColumns.whereType<String>().where(names.contains)
            : names.take(4),
      );
      _formFields.addAll(
        rawFormFields is List
            ? rawFormFields.whereType<String>().where(names.contains)
            : names,
      );
      if (rawFormSections is List) {
        _formSections.addAll(
          rawFormSections.whereType<Map>().map(
            (section) => <String, dynamic>{
              'id': section['id'],
              'label': section['label'],
              'labelKey': section['labelKey'],
              'fields': List<String>.of(
                (section['fields'] as List? ?? const []).whereType<String>(),
              ),
            },
          ),
        );
      }
      if (rawFormFieldConditions is List) {
        _formFieldConditions.addAll(
          rawFormFieldConditions.whereType<Map>().map(
            (condition) => Map<String, dynamic>.from(condition),
          ),
        );
      }
      _detailFields.addAll(
        rawDetailFields is List
            ? rawDetailFields.whereType<String>().where(names.contains)
            : names,
      );
      if (rawTitleField is String &&
          _fields.any(
            (field) =>
                field['name'] == rawTitleField &&
                const {'text', 'long_text'}.contains(field['type']),
          )) {
        _titleField = rawTitleField;
      }
      for (final field in _fields.where((item) => item['required'] == true)) {
        final name = field['name']! as String;
        if (!_formFields.contains(name)) _formFields.add(name);
      }
    } else {
      _pageOrderController.text = '0';
      _operations.addAll(const ['read', 'create', 'update']);
    }
    _captureInitialBuilderLayout();
    _initialDraftFingerprint = _draftFingerprint();
    _loadActionTargetDocTypes();
  }

  Future<void> _loadExistingDocTypeIds() async {
    try {
      final docTypes = await _applications.listDocTypes(widget.moduleId);
      if (!mounted) return;
      setState(() {
        _existingDocTypeIds
          ..clear()
          ..addAll(docTypes.map((item) => item['name']! as String));
      });
    } on Object {
      // Saving still performs a fresh collision check and reports its result.
    }
  }

  Future<void> _loadActionTargetDocTypes() async {
    try {
      final docTypes = await _applications.listDocTypes(widget.moduleId);
      if (!mounted) return;
      final names = <String>{
        for (final item in docTypes)
          if (item['name'] is String) item['name']! as String,
        if (_nameController.text.trim().isNotEmpty) _nameController.text.trim(),
      }.toList()..sort();
      setState(() {
        _actionTargetDocTypes = List.unmodifiable(names);
        if (_actionTargetDocType == null ||
            !names.contains(_actionTargetDocType)) {
          _actionTargetDocType = names.firstOrNull;
        }
      });
    } on Object {
      // A missing package/catalog keeps the editor fail closed.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveGuardRoute)) return;
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _leaveGuardRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, _requestLeave);
    }
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _nameController.dispose();
    _labelController.dispose();
    _descriptionController.dispose();
    _pageTitleController.dispose();
    _pageOrderController.dispose();
    _newSectionIdController.dispose();
    _newSectionLabelController.dispose();
    _conditionValueController.dispose();
    _actionIdController.dispose();
    _actionLabelController.dispose();
    _seriesIdController.dispose();
    _seriesPrefixController.dispose();
    _seriesPaddingController.dispose();
    _seriesDateFormatController.dispose();
    super.dispose();
  }

  // Compare the actual draft, not navigation depth or focus. Keep transient
  // catalog loading and layout undo history out of the persisted fingerprint.
  String _draftFingerprint() => canonicalJson({
    'name': _nameController.text,
    'label': _labelController.text,
    'description': _descriptionController.text,
    'pageTitle': _pageTitleController.text,
    'pageOrder': _pageOrderController.text,
    'pageIcon': _pageIcon,
    'titleField': _titleField,
    'kind': _docTypeKind,
    'fields': _fields,
    'customFieldIds': _customFieldIds.toList()..sort(),
    'rules': _crossFieldRules,
    'relationships': _relationships,
    'hierarchy': [_hierarchyParentField, _hierarchyMaxDepth],
    'namingEnabled': _namingEnabled,
    'naming': [
      _seriesIdController.text,
      _seriesPrefixController.text,
      _seriesPaddingController.text,
      _seriesDateFormatController.text,
      _seriesField,
      _seriesResetPolicy,
      _seriesGapPolicy,
      _seriesScope,
    ],
    'governedLifecycle': _governedLifecycleEnabled,
    'listColumns': _listColumns,
    'formFields': _formFields,
    'formSections': _formSections,
    'conditions': _formFieldConditions,
    'detailFields': _detailFields,
    'actions': _localActions,
    'pageLayoutEnabled': _pageLayoutEnabled,
    'pageLayoutDirection': _pageLayoutDirection,
    'pageLayoutChildren': _pageLayoutChildren,
    'operations': _operations,
    'migrationSteps': _migrationSteps,
  });

  Future<bool> _requestLeave() async {
    if (!mounted || _saving || _leaveDialogOpen) return false;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return false;
    if (_draftFingerprint() == _initialDraftFingerprint) {
      Navigator.of(context).pop(false);
      return true;
    }
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.unsaved_record_type_changes'),
          content: const Text(
            'Save your changes before leaving, or discard the draft edits.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'stay'),
              child: const VentioText('native.ui.navigation_stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const VentioText('native.ui.discard_changes'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const VentioText('native.ui.save_changes'),
            ),
          ],
        ),
      );
    } finally {
      _leaveDialogOpen = false;
    }
    if (!mounted || route?.isCurrent != true) return false;
    if (choice == 'discard') {
      Navigator.of(context).pop(false);
      return true;
    } else if (choice == 'save') {
      await _save();
      return route?.isCurrent == false;
    }
    return false;
  }

  void _renameDraftFieldReferences(String oldName, String newName) {
    void renameList(List<String> names) {
      for (var i = 0; i < names.length; i++) {
        if (names[i] == oldName) names[i] = newName;
      }
    }

    void renameSections(List<Map<String, dynamic>> sections) {
      for (final section in sections) {
        renameList(section['fields'] as List<String>);
      }
    }

    void renameCondition(Object? node) {
      if (node is List) {
        for (final item in node) {
          renameCondition(item);
        }
      } else if (node is Map) {
        if (node['field'] == oldName) node['field'] = newName;
        for (final entry in node.entries) {
          // A comparison literal is data, never a field reference.
          if (entry.key != 'value' && entry.key != 'field') {
            renameCondition(entry.value);
          }
        }
      }
    }

    void renameCalculationExpression(Object? node) {
      if (node is Map) {
        if (node['op'] == 'field' && node['name'] == oldName) {
          node['name'] = newName;
        }
        if (node['op'] == 'sum') {
          if (node['rowsField'] == oldName) node['rowsField'] = newName;
          // A sum's value expression is evaluated in the child table scope.
          // A parent field rename must not rewrite child field identities.
          return;
        }
        for (final key in const [
          'left',
          'right',
          'values',
          'condition',
          'then',
          'else',
          'value',
        ]) {
          renameCalculationExpression(node[key]);
        }
      } else if (node is List) {
        for (final item in node) {
          renameCalculationExpression(item);
        }
      }
    }

    void renameCalculations(Iterable<Map<String, dynamic>> fields) {
      for (final field in fields) {
        final calculation = field['calculation'];
        if (calculation is! Map) continue;
        for (final key in const [
          'leftField',
          'rightField',
          'rowsField',
          // valueField is a child-table field, not a parent field.
        ]) {
          if (calculation[key] == oldName) calculation[key] = newName;
        }
        renameCalculationExpression(calculation['expression']);
      }
    }

    void renameLayout(Iterable<Map<String, dynamic>> nodes) {
      for (final node in nodes) {
        final binding = node['binding'];
        if (binding is Map &&
            binding['moduleId'] == widget.moduleId &&
            binding['docType'] == _nameController.text.trim()) {
          if (node['columns'] is List) {
            final columns = List<String>.of(
              (node['columns'] as List).cast<String>(),
            );
            renameList(columns);
            node['columns'] = columns;
          }
          if (node['field'] == oldName) node['field'] = newName;
        }
        final children = node['children'];
        if (children is List) {
          renameLayout(children.cast<Map<String, dynamic>>());
        }
      }
    }

    renameList(_listColumns);
    renameList(_formFields);
    renameList(_detailFields);
    renameSections(_formSections);
    renameCalculations(_fields);
    for (final rule in _crossFieldRules) {
      if (rule['field'] == oldName) rule['field'] = newName;
      if (rule['otherField'] == oldName) rule['otherField'] = newName;
    }
    renameCondition(_formFieldConditions);
    if (_conditionTarget == oldName) _conditionTarget = newName;
    if (_conditionSource == oldName) _conditionSource = newName;
    if (_hierarchyParentField == oldName) _hierarchyParentField = newName;
    if (_titleField == oldName) _titleField = newName;
    if (_seriesField == oldName) _seriesField = newName;
    renameLayout(_pageLayoutChildren);
    // Cancel must restore the renamed draft layout, not the stale pre-rename
    // field reference captured when the builder opened.
    renameList(_initialListColumns);
    renameList(_initialFormFields);
    renameSections(_initialFormSections);
    renameList(_initialDetailFields);
    renameLayout(_initialPageLayoutChildren);
    // Undo must not resurrect references to the former draft identity.
    for (final snapshot in _layoutUndoStack) {
      renameList(snapshot.listColumns);
      renameList(snapshot.formFields);
      renameList(snapshot.detailFields);
      renameSections(snapshot.formSections);
      renameLayout(snapshot.pageChildren);
    }
  }

  Future<void> _addField({
    Map<String, dynamic>? existing,
    bool customField = false,
  }) async {
    final docTypeName = _nameController.text.trim();
    final docTypeNameError = builderDocTypeIdentifierError(docTypeName);
    if (docTypeNameError != null) {
      _message(
        context.ventioText(
          'native.ui.enter_record_type_id_before_adding_fields',
        ),
      );
      return;
    }
    final docTypes = await _applications.listDocTypes(widget.moduleId);
    final targets = <String>{
      ...docTypes
          .map((item) => item['name']! as String)
          .where((name) => name != widget.existing?['name']),
      docTypeName,
    }.toList();
    if (!mounted) return;
    final result = await showDialog<_FieldEditorResult>(
      context: context,
      builder: (context) => _FieldEditorDialog(
        moduleId: widget.moduleId,
        docTypeName: docTypeName,
        relationTargets: targets,
        availableFields: _fields
            .map((field) => Map<String, dynamic>.from(field))
            .toList(),
        customField:
            customField ||
            (existing != null &&
                _customFieldIds.contains(existing['name'] as String?)),
        draftOnlyFieldRename: widget.existing == null,
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;
    final field = result.field;
    final childRenames = result.childFieldRenames;
    final nextName = field['name']! as String;
    if (_fields.any(
      (item) =>
          !identical(item, existing) &&
          (item['name'] as String).toLowerCase() == nextName.toLowerCase(),
    )) {
      _message(context.ventioText('native.ui.field_id_in_use'));
      return;
    }
    final previousName = existing?['name'] as String?;
    final draftRename =
        widget.existing == null &&
        previousName != null &&
        previousName != nextName;
    setState(() {
      if (existing == null) {
        _fields.add(field);
        if (widget.existing == null && childRenames.isNotEmpty) {
          _renameCalculationReferences(
            _fields,
            childTableFieldName: nextName,
            childRenames: childRenames,
            candidateField: field,
          );
        }
        final name = field['name']! as String;
        if (customField) _customFieldIds.add(name);
        _formFields.add(name);
        _detailFields.add(name);
        if (_listColumns.length < 4) _listColumns.add(name);
      } else {
        final index = _fields.indexOf(existing);
        if (index >= 0) {
          final previousName = existing['name']! as String;
          if (draftRename) {
            _renameDraftFieldReferences(previousName, nextName);
          }
          if (widget.existing == null && childRenames.isNotEmpty) {
            _renameCalculationReferences(
              _fields,
              childTableFieldName: nextName,
              childRenames: childRenames,
              candidateField: field,
            );
          }
          _fields[index] = field;
          if (_titleField == previousName || _titleField == nextName) {
            _titleField = const {'text', 'long_text'}.contains(field['type'])
                ? nextName
                : null;
          }
          if (_customFieldIds.remove(previousName)) {
            _customFieldIds.add(field['name']! as String);
          }
        }
      }
    });
  }

  Future<void> _editRelationship({int? index}) async {
    final types = await _applications.listDocTypes(widget.moduleId);
    if (!mounted) return;
    final targets = <String>{
      for (final type in types)
        if (type['name'] is String) type['name']! as String,
      if (_nameController.text.trim().isNotEmpty) _nameController.text.trim(),
    }.toList()..sort();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _RelationshipEditorDialog(
        targetDocTypes: targets,
        usedIds: _relationships
            .asMap()
            .entries
            .where((entry) => entry.key != index)
            .map((entry) => entry.value['id'])
            .whereType<String>()
            .toSet(),
        existing: index == null ? null : _relationships[index],
      ),
    );
    if (!mounted || result == null) return;
    if (_relationships.asMap().entries.any(
      (entry) =>
          entry.key != index &&
          (entry.value['id'] as String).toLowerCase() ==
              (result['id'] as String).toLowerCase(),
    )) {
      _message(context.ventioText('native.ui.relationship_id_in_use'));
      return;
    }
    setState(() {
      if (index == null) {
        _relationships.add(result);
      } else {
        _relationships[index] = result;
      }
    });
  }

  Future<void> _manageRelationships() => showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const VentioText('native.ui.local_relationships'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const VentioText('native.ui.local_connect_records_in_this'),
                for (var index = 0; index < _relationships.length; index++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_relationships[index]['name']! as String),
                    subtitle: Text(
                      '${_relationships[index]['cardinality']} · ${_relationships[index]['targetDocType']} · ${_relationships[index]['onDelete']}',
                    ),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.local_edit_relationship',
                          ),
                          onPressed: () async {
                            await _editRelationship(index: index);
                            setDialogState(() {});
                          },
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.local_remove_relationship',
                          ),
                          onPressed: () {
                            setState(() => _relationships.removeAt(index));
                            setDialogState(() {});
                          },
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await _editRelationship();
                      setDialogState(() {});
                    },
                    icon: const Icon(Icons.add_link),
                    label: const VentioText('native.ui.local_add_relationship'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const VentioText('native.ui.done'),
          ),
        ],
      ),
    ),
  );

  Future<void> _configureHierarchy() async {
    final selfName = _nameController.text.trim();
    final candidates = _fields
        .where(
          (field) =>
              field['type'] == 'reference' &&
              field['referenceTo'] == selfName &&
              field['required'] != true &&
              field['childDocType'] == null,
        )
        .map((field) => field['name']! as String)
        .toList(growable: false);
    String? parentField = _hierarchyParentField;
    var depthText = _hierarchyMaxDepth.toString();
    final result = await showDialog<({String? parentField, int maxDepth})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const VentioText('native.ui.local_hierarchy'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const VentioText('native.ui.local_choose_one_optional_self'),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: candidates.contains(parentField)
                      ? parentField
                      : null,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      'native.ui.local_parent_field',
                    ),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: VentioText('native.ui.local_no_hierarchy'),
                    ),
                    for (final candidate in candidates)
                      DropdownMenuItem<String?>(
                        value: candidate,
                        child: Text(candidate),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => parentField = value),
                ),
                if (parentField != null) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: depthText,
                    keyboardType: TextInputType.number,
                    onChanged: (value) => depthText = value,
                    decoration: InputDecoration(
                      labelText: context.ventioText(
                        'native.ui.local_maximum_hierarchy_depth',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () {
                final depth = int.tryParse(depthText.trim());
                if (parentField != null &&
                    (depth == null || depth < 1 || depth > 32)) {
                  return;
                }
                Navigator.pop(context, (
                  parentField: parentField,
                  maxDepth: parentField == null ? 16 : depth!,
                ));
              },
              child: const VentioText('native.ui.local_apply'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _hierarchyParentField = result.parentField;
      _hierarchyMaxDepth = result.maxDepth;
    });
  }

  void _moveCustomField(String name, int delta) {
    final customFields = _fields
        .where((field) => _customFieldIds.contains(field['name']))
        .toList(growable: false);
    final current = customFields.indexWhere((field) => field['name'] == name);
    final destination = current + delta;
    if (current < 0 || destination < 0 || destination >= customFields.length) {
      return;
    }
    setState(() {
      final firstIndex = _fields.indexOf(customFields[current]);
      final secondIndex = _fields.indexOf(customFields[destination]);
      final field = _fields.removeAt(firstIndex);
      _fields.insert(secondIndex, field);
    });
  }

  Future<void> _removeField(Map<String, dynamic> field) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.remove_field_from_this_draft'),
        content: Text(
          context.ventioText(
            'native.ui.remove_field_confirmation',
            params: {'fieldId': field['name']},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.keep_field'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.remove_field'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() {
        _fields.remove(field);
        final name = field['name']! as String;
        _customFieldIds.remove(name);
        _listColumns.remove(name);
        _formFields.remove(name);
        _detailFields.remove(name);
        if (_titleField == name) _titleField = null;
        _formFieldConditions.removeWhere(
          (condition) =>
              condition['field'] == name ||
              _conditionReferences(condition, name),
        );
        _crossFieldRules.removeWhere(
          (rule) => rule['field'] == name || rule['otherField'] == name,
        );
      });
    }
  }

  Future<void> _editCrossFieldRule([Map<String, dynamic>? existing]) async {
    if (_fields.length < 2) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _CrossFieldValidationEditorDialog(
        fields: _fields
            .map((field) => Map<String, dynamic>.from(field))
            .toList(growable: false),
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;
    final duplicate = _crossFieldRules.any(
      (rule) =>
          !identical(rule, existing) &&
          rule['field'] == result['field'] &&
          rule['operator'] == result['operator'] &&
          rule['otherField'] == result['otherField'],
    );
    if (duplicate) {
      _message(context.ventioText('native.ui.cross_field_rule_duplicate'));
      return;
    }
    setState(() {
      if (existing == null) {
        _crossFieldRules.add(result);
      } else {
        final index = _crossFieldRules.indexOf(existing);
        if (index >= 0) _crossFieldRules[index] = result;
      }
    });
  }

  Future<void> _addMigrationStep({required bool rename}) async {
    final currentFields = _fields
        .map((field) => field['name']! as String)
        .toList(growable: false);
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          _MigrationStepDialog(rename: rename, fields: currentFields),
    );
    if (result != null) setState(() => _migrationSteps.add(result));
  }

  void _toggleLayoutField(List<String> selected, String name, bool checked) {
    setState(() {
      if (checked && !selected.contains(name)) {
        selected.add(name);
      } else if (!checked) {
        selected.remove(name);
      }
    });
  }

  void _moveLayoutField(List<String> selected, int index, int delta) {
    final destination = index + delta;
    if (destination < 0 || destination >= selected.length) return;
    _recordLayoutUndo();
    setState(() {
      final field = selected.removeAt(index);
      selected.insert(destination, field);
    });
  }

  String get _doctypeMessageNamespace =>
      '${builderMessageNamespace(widget.moduleId)}.${_nameController.text.trim().toLowerCase()}';

  void _createFormSection() {
    final id = _newSectionIdController.text.trim();
    final label = _newSectionLabelController.text.trim();
    final labelSlug = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    if (_formSections.any(
          (section) =>
              (section['id'] as String).toLowerCase() == id.toLowerCase(),
        ) ||
        (_formSections.isEmpty &&
            _formFields.isNotEmpty &&
            id.toLowerCase() == 'general')) {
      _message(context.ventioText('native.ui.section_id_in_use'));
      return;
    }
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$').hasMatch(id) ||
        label.isEmpty ||
        label.length > 120) {
      _message(context.ventioText('native.ui.invalid_section_id_or_label'));
      return;
    }
    _recordLayoutUndo();
    setState(() {
      if (_formSections.isEmpty && _formFields.isNotEmpty) {
        _formSections.add({
          'id': 'general',
          'label': 'General',
          'labelKey': '$_doctypeMessageNamespace.section.general.label',
          'fields': List<String>.of(_formFields),
        });
      }
      _formSections.add({
        'id': id,
        'label': label,
        'labelKey': '$_doctypeMessageNamespace.section.$labelSlug.label',
        'fields': <String>[],
      });
      _newSectionIdController.clear();
      _newSectionLabelController.clear();
      _newSectionIdCustomized = false;
    });
  }

  void _toggleSectionField(Map<String, dynamic> section, String fieldName) {
    _recordLayoutUndo();
    setState(() {
      final sectionFields = section['fields'] as List<String>;
      if (sectionFields.contains(fieldName)) {
        sectionFields.remove(fieldName);
      } else {
        for (final other in _formSections) {
          (other['fields'] as List<String>).remove(fieldName);
        }
        sectionFields.add(fieldName);
      }
      _formFields
        ..clear()
        ..addAll(
          _formSections.expand((item) => item['fields'] as List<String>),
        );
    });
  }

  void _moveFormSection(Map<String, dynamic> section, int delta) {
    final index = _formSections.indexOf(section);
    final destination = index + delta;
    if (destination < 0 || destination >= _formSections.length) return;
    _recordLayoutUndo();
    setState(() {
      _formSections.removeAt(index);
      _formSections.insert(destination, section);
      _formFields
        ..clear()
        ..addAll(
          _formSections.expand((item) => item['fields'] as List<String>),
        );
    });
  }

  void _removeFormSection(Map<String, dynamic> section) {
    _recordLayoutUndo();
    setState(() {
      final index = _formSections.indexOf(section);
      final fields = List<String>.of(section['fields'] as List<String>);
      _formSections.removeAt(index);
      if (_formSections.isEmpty) {
        _formFields
          ..clear()
          ..addAll(fields);
      } else {
        final destination =
            _formSections[index == _formSections.length ? index - 1 : index];
        (destination['fields'] as List<String>).insertAll(0, fields);
        _formFields
          ..clear()
          ..addAll(
            _formSections.expand((item) => item['fields'] as List<String>),
          );
      }
    });
  }

  void _moveSectionField(Map<String, dynamic> section, int index, int delta) {
    final fields = section['fields'] as List<String>;
    final destination = index + delta;
    if (destination < 0 || destination >= fields.length) return;
    _recordLayoutUndo();
    setState(() {
      final field = fields.removeAt(index);
      fields.insert(destination, field);
      _formFields
        ..clear()
        ..addAll(
          _formSections.expand((item) => item['fields'] as List<String>),
        );
    });
  }

  void _moveSectionFieldTo(
    Map<String, dynamic> targetSection,
    String fieldName,
    int targetIndex,
  ) {
    if (!_canMoveSectionFieldTo(targetSection, fieldName, targetIndex)) {
      return;
    }
    final targetFields = targetSection['fields'] as List<String>;
    Map<String, dynamic>? sourceSection;
    var sourceIndex = -1;
    for (final section in _formSections) {
      final fields = section['fields'] as List<String>;
      final index = fields.indexOf(fieldName);
      if (index >= 0) {
        sourceSection = section;
        sourceIndex = index;
        break;
      }
    }
    if (sourceSection == null) return;
    final sourceFields = sourceSection['fields'] as List<String>;
    if (identical(sourceSection, targetSection) &&
        (sourceIndex == targetIndex || sourceIndex + 1 == targetIndex)) {
      return;
    }
    _recordLayoutUndo();
    setState(() {
      sourceFields.removeAt(sourceIndex);
      var destination = targetIndex;
      if (identical(sourceSection, targetSection) &&
          sourceIndex < targetIndex) {
        destination--;
      }
      targetFields.insert(destination, fieldName);
      _formFields
        ..clear()
        ..addAll(
          _formSections.expand((section) => section['fields'] as List<String>),
        );
    });
  }

  bool _canMoveSectionFieldTo(
    Map<String, dynamic> targetSection,
    String fieldName,
    int targetIndex,
  ) {
    final targetFields = targetSection['fields'] as List<String>;
    if (!_formFields.contains(fieldName) ||
        targetIndex < 0 ||
        targetIndex > targetFields.length) {
      return false;
    }
    Map<String, dynamic>? sourceSection;
    for (final section in _formSections) {
      if ((section['fields'] as List<String>).contains(fieldName)) {
        sourceSection = section;
        break;
      }
    }
    if (sourceSection == null) return false;
    final sourceFields = sourceSection['fields'] as List<String>;
    if (!identical(sourceSection, targetSection) && sourceFields.length == 1) {
      return false;
    }
    if (identical(sourceSection, targetSection)) {
      final sourceIndex = sourceFields.indexOf(fieldName);
      final adjusted = targetIndex - (sourceIndex < targetIndex ? 1 : 0);
      if (sourceIndex == adjusted) return false;
    }
    return true;
  }

  Widget _sectionFieldDropTarget(
    Map<String, dynamic> section,
    Map<String, dynamic> field,
    int index,
  ) {
    final names = section['fields'] as List<String>;
    final fieldName = field['name']! as String;
    return DragTarget<String>(
      key: ValueKey('s057-field-drop:${section['id']}:$fieldName'),
      onWillAcceptWithDetails: (details) =>
          details.data != fieldName &&
          _canMoveSectionFieldTo(section, details.data, index),
      onAcceptWithDetails: (details) =>
          _moveSectionFieldTo(section, details.data, index),
      builder: (context, candidates, rejected) => LongPressDraggable<String>(
        data: fieldName,
        maxSimultaneousDrags: names.contains(fieldName) ? 1 : 0,
        feedback: Material(
          elevation: 6,
          child: SizedBox(
            width: 300,
            child: ListTile(title: Text(field['label']! as String)),
          ),
        ),
        childWhenDragging: Opacity(
          opacity: 0.35,
          child: _sectionFieldTile(section, field, index),
        ),
        child: DecoratedBox(
          decoration: candidates.isEmpty
              ? const BoxDecoration()
              : BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                ),
          child: _sectionFieldTile(section, field, index),
        ),
      ),
    );
  }

  Widget _sectionFieldTile(
    Map<String, dynamic> section,
    Map<String, dynamic> field,
    int index,
  ) {
    final names = section['fields'] as List<String>;
    final name = field['name']! as String;
    return CheckboxListTile(
      key: ValueKey('s051-section-field:${section['id']}:$name'),
      contentPadding: EdgeInsets.zero,
      title: Text(field['label']! as String),
      subtitle: Text(name),
      value: index >= 0,
      secondary: index < 0
          ? null
          : Wrap(
              children: [
                IconButton(
                  key: ValueKey(
                    's051-section-field-move-up:${section['id']}:$name',
                  ),
                  tooltip: context.ventioText(
                    'native.ui.move_field_up',
                    params: {'label': field['label']},
                  ),
                  onPressed: index == 0
                      ? null
                      : () => _moveSectionField(section, index, -1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  key: ValueKey(
                    's051-section-field-move-down:${section['id']}:$name',
                  ),
                  tooltip: context.ventioText(
                    'native.ui.move_field_down',
                    params: {'label': field['label']},
                  ),
                  onPressed: index == names.length - 1
                      ? null
                      : () => _moveSectionField(section, index, 1),
                  icon: const Icon(Icons.arrow_downward),
                ),
                PopupMenuButton<String>(
                  key: ValueKey('s057-field-move-to:$name'),
                  tooltip: 'Move field to another section',
                  onSelected: (sectionId) {
                    final destination = _formSections.firstWhere(
                      (item) => item['id'] == sectionId,
                    );
                    _moveSectionFieldTo(
                      destination,
                      name,
                      (destination['fields'] as List<String>).length,
                    );
                  },
                  itemBuilder: (context) => [
                    for (final destination in _formSections)
                      if (!identical(destination, section) &&
                          _canMoveSectionFieldTo(
                            destination,
                            name,
                            (destination['fields'] as List<String>).length,
                          ))
                        PopupMenuItem<String>(
                          value: destination['id']! as String,
                          child: Text(destination['label']! as String),
                        ),
                  ],
                  icon: const Icon(Icons.drive_file_move_outline),
                ),
              ],
            ),
      onChanged: (_) => _toggleSectionField(section, name),
    );
  }

  bool _conditionReferences(Object? node, String fieldName) {
    if (node is List) {
      return node.any((item) => _conditionReferences(item, fieldName));
    }
    if (node is! Map) return false;
    if (node['field'] == fieldName) return true;
    return node.entries.any(
      (entry) =>
          entry.key != 'field' && _conditionReferences(entry.value, fieldName),
    );
  }

  List<Map<String, dynamic>> get _conditionSourceFields => _fields
      .where(
        (field) =>
            const {
              'text',
              'long_text',
              'integer',
              'decimal',
              'date',
              'datetime',
              'boolean',
              'enum',
            }.contains(field['type']) &&
            field['calculation'] == null,
      )
      .toList(growable: false);

  List<String> get _conditionTargets => _formFields
      .where((name) => _fields.any((field) => field['name'] == name))
      .toList(growable: false);

  Map<String, dynamic>? get _selectedConditionSource =>
      _fields.where((field) => field['name'] == _conditionSource).firstOrNull;

  Object? _parseConditionLiteral() {
    final source = _selectedConditionSource;
    if (source == null) return null;
    final raw = _conditionValueController.text;
    final type = source['type'];
    return switch (type) {
      'integer' => int.tryParse(raw),
      'decimal' => num.tryParse(raw),
      'boolean' =>
        raw == 'true'
            ? true
            : raw == 'false'
            ? false
            : null,
      _ => raw,
    };
  }

  void _addFormFieldCondition() {
    final target = _conditionTarget;
    final property = _conditionProperty;
    final source = _conditionSource;
    final targetField = _fields
        .where((field) => field['name'] == target)
        .firstOrNull;
    final sourceField = _selectedConditionSource;
    if (target == null ||
        property == null ||
        source == null ||
        targetField == null ||
        sourceField == null ||
        !_formFields.contains(target) ||
        source == target ||
        (property == 'visibleWhen' && targetField['required'] == true)) {
      return;
    }
    final expression = <String, dynamic>{
      'version': 1,
      'op': _conditionOperator,
      'field': source,
      if (_conditionOperator == 'eq' || _conditionOperator == 'ne')
        'value': _parseConditionLiteral(),
    };
    final existingIndex = _formFieldConditions.indexWhere(
      (condition) => condition['field'] == target,
    );
    setState(() {
      if (existingIndex == -1) {
        _formFieldConditions.add({'field': target, property: expression});
      } else {
        _formFieldConditions[existingIndex][property] = expression;
      }
      _conditionValueController.clear();
    });
  }

  void _removeFormFieldCondition(String target, String property) {
    setState(() {
      final index = _formFieldConditions.indexWhere(
        (condition) => condition['field'] == target,
      );
      if (index == -1) return;
      _formFieldConditions[index].remove(property);
      if (_formFieldConditions[index].length == 1) {
        _formFieldConditions.removeAt(index);
      }
    });
  }

  Widget _formFieldConditionEditor() {
    final source = _selectedConditionSource;
    final nullOperator =
        _conditionOperator == 'isNull' || _conditionOperator == 'notNull';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Conditional form fields',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Control visibility, editing, or requiredness from another field.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const ValueKey('s054-condition-target'),
              initialValue: _conditionTargets.contains(_conditionTarget)
                  ? _conditionTarget
                  : null,
              decoration: const InputDecoration(labelText: 'Target field'),
              items: [
                for (final name in _conditionTargets)
                  DropdownMenuItem<String?>(value: name, child: Text(name)),
              ],
              onChanged: (value) => setState(() => _conditionTarget = value),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              key: const ValueKey('s054-condition-property'),
              initialValue: _conditionProperty,
              decoration: const InputDecoration(labelText: 'Behavior'),
              items: const [
                DropdownMenuItem(
                  value: 'visibleWhen',
                  child: Text('Visible when'),
                ),
                DropdownMenuItem(
                  value: 'enabledWhen',
                  child: Text('Enabled when'),
                ),
                DropdownMenuItem(
                  value: 'requiredWhen',
                  child: Text('Required when'),
                ),
              ],
              onChanged: (value) => setState(() => _conditionProperty = value),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              key: const ValueKey('s054-condition-source'),
              initialValue:
                  _conditionSourceFields.any(
                    (field) => field['name'] == _conditionSource,
                  )
                  ? _conditionSource
                  : null,
              decoration: const InputDecoration(labelText: 'When this field'),
              items: [
                for (final field in _conditionSourceFields)
                  DropdownMenuItem<String?>(
                    value: field['name'] as String,
                    child: Text(field['name'] as String),
                  ),
              ],
              onChanged: (value) => setState(() => _conditionSource = value),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('s054-condition-operator'),
              initialValue: _conditionOperator,
              decoration: const InputDecoration(labelText: 'Comparison'),
              items: const [
                DropdownMenuItem(value: 'eq', child: Text('Equals')),
                DropdownMenuItem(value: 'ne', child: Text('Does not equal')),
                DropdownMenuItem(value: 'isNull', child: Text('Is null')),
                DropdownMenuItem(value: 'notNull', child: Text('Is not null')),
              ],
              onChanged: (value) =>
                  setState(() => _conditionOperator = value ?? 'eq'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const ValueKey('s054-condition-value'),
              controller: _conditionValueController,
              enabled: !nullOperator && source != null,
              decoration: InputDecoration(
                labelText:
                    'Comparison value${source == null ? '' : ' (${source['type']})'}',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('s054-condition-add'),
              onPressed:
                  _targetFieldCanAcceptCondition(
                    _conditionTarget,
                    _conditionProperty,
                    source,
                    nullOperator,
                  )
                  ? _addFormFieldCondition
                  : null,
              child: const Text('Add condition'),
            ),
            for (final condition in _formFieldConditions)
              for (final property in const [
                'visibleWhen',
                'enabledWhen',
                'requiredWhen',
              ])
                if (condition[property] case final Map<dynamic, dynamic> node)
                  ListTile(
                    dense: true,
                    title: Text('${condition['field']} · $property'),
                    subtitle: Text('${node['field']} ${node['op']}'),
                    trailing: IconButton(
                      key: ValueKey(
                        's054-condition-remove:${condition['field']}:$property',
                      ),
                      tooltip: 'Remove condition',
                      onPressed: () => _removeFormFieldCondition(
                        condition['field'] as String,
                        property,
                      ),
                      icon: const Icon(Icons.close),
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  bool _targetFieldCanAcceptCondition(
    String? target,
    String? property,
    Map<String, dynamic>? source,
    bool nullOperator,
  ) {
    if (target == null ||
        property == null ||
        source == null ||
        !_conditionTargets.contains(target) ||
        source['name'] == target) {
      return false;
    }
    if (property == 'visibleWhen' &&
        _fields.any(
          (field) => field['name'] == target && field['required'] == true,
        )) {
      return false;
    }
    if (nullOperator) return true;
    final value = _parseConditionLiteral();
    if (value == null) return false;
    final type = source['type'];
    return switch (type) {
      'integer' => value is int,
      'decimal' =>
        value is num &&
            value.isFinite &&
            (source['precision'] is! int ||
                _decimalHasPrecision(value, source['precision'] as int)) &&
            (source['minValue'] == null || value >= source['minValue']) &&
            (source['maxValue'] == null || value <= source['maxValue']),
      'boolean' => value is bool,
      'enum' =>
        value is String &&
            (source['enumValues'] as List? ?? const []).contains(value),
      'date' =>
        value is String &&
            RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
            DateTime.tryParse(value) != null &&
            DateTime.tryParse(value)!.toIso8601String().startsWith(value),
      'datetime' =>
        value is String &&
            RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value) &&
            DateTime.tryParse(value) != null,
      _ => value is String,
    };
  }

  bool _decimalHasPrecision(num value, int precision) {
    try {
      ExactDecimal.toScaledInteger(value, precision);
      return true;
    } on FormatException {
      return false;
    }
  }

  List<String> get _allowedLocalActionKinds => switch (_actionPlacement) {
    'listToolbar' => const ['openList', 'createRecord'],
    'listRow' => const ['openRecord', 'editRecord', 'deleteRecord'],
    'recordDetails' => const ['openList', 'editRecord', 'deleteRecord'],
    _ => const [],
  };

  List<String> get _availableActionTargets {
    final current = _nameController.text.trim();
    final names = <String>{
      ..._actionTargetDocTypes,
      if (RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(current)) current,
    }.toList()..sort();
    return names;
  }

  void _toggleLocalActionEditor() {
    setState(() {
      _actionEditorVisible = !_actionEditorVisible;
      if (_actionEditorVisible) _actionIdCustomized = false;
    });
  }

  void _addLocalAction() {
    final id = _actionIdController.text.trim();
    final label = _actionLabelController.text.trim();
    final target = _actionTargetDocType;
    final isAsciiLabel = RegExp(r'^[\x20-\x7E]+$').hasMatch(label);
    final idPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$');
    final labelToken = isAsciiLabel
        ? 'label_${ascii.encode(label).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}'
        : '';
    if (!idPattern.hasMatch(id) ||
        _localActions.any(
          (action) =>
              (action['id'] as String).toLowerCase() == id.toLowerCase(),
        ) ||
        label.isEmpty ||
        label.length > 120 ||
        !isAsciiLabel ||
        labelToken.length > 246 ||
        !_availableActionTargets.contains(target) ||
        (const {
              'openRecord',
              'editRecord',
              'deleteRecord',
            }.contains(_actionKind) &&
            target != _nameController.text.trim()) ||
        !_allowedLocalActionKinds.contains(_actionKind) ||
        _localActions.length >= LocalUiActionDefinition.maxActions) {
      _message(
        _localActions.any(
              (action) =>
                  (action['id'] as String).toLowerCase() == id.toLowerCase(),
            )
            ? context.ventioText('native.ui.action_id_in_use')
            : context.ventioText('native.ui.action_configuration_invalid'),
      );
      return;
    }
    final typeSlug = _nameController.text.trim().toLowerCase();
    final namespace = builderMessageNamespace(widget.moduleId);
    setState(() {
      _localActions.add({
        'id': id,
        'labelKey': '$namespace.$typeSlug.actions.$labelToken',
        'placement': _actionPlacement,
        'kind': _actionKind,
        'targetDocType': target,
      });
      _actionIdController.clear();
      _actionLabelController.clear();
      _actionIdCustomized = false;
      _actionEditorVisible = false;
    });
  }

  String _localActionLabelForId(String id) {
    for (final action in _localActions) {
      if (action['id'] == id) return _localActionLabel(action);
    }
    return _localActionLabel(const <String, dynamic>{});
  }

  String _localActionLabel(Map<String, dynamic> action) {
    final key = action['labelKey'];
    if (key is! String) return 'Local action';
    final token = key.split('.').last;
    if (!token.startsWith('label_')) return token.replaceAll('_', ' ');
    final encoded = token.substring('label_'.length);
    if (encoded.isEmpty ||
        encoded.length.isOdd ||
        !RegExp(r'^(?:[0-9a-f]{2})+$').hasMatch(encoded)) {
      return 'Local action';
    }
    try {
      return ascii.decode([
        for (var index = 0; index < encoded.length; index += 2)
          int.parse(encoded.substring(index, index + 2), radix: 16),
      ]);
    } on Object {
      return 'Local action';
    }
  }

  Map<String, dynamic> _copyPageLayoutNode(Map node) {
    final copy = Map<String, dynamic>.from(jsonDecode(jsonEncode(node)) as Map);
    final children = copy['children'];
    if (children is List) {
      copy['children'] = children
          .whereType<Map>()
          .map(_copyPageLayoutNode)
          .toList(growable: true);
    }
    return copy;
  }

  List<Map<String, dynamic>> _copyPageLayoutChildren(
    Iterable<Map<String, dynamic>> nodes,
  ) => nodes.map(_copyPageLayoutNode).toList(growable: true);

  String _pageLayoutNodeTitle(String type, Map<String, dynamic> node) =>
      switch (type) {
        'container' => context.ventioText(
          'native.ui.layout_component_container',
        ),
        'section' =>
          node['title'] as String? ??
              context.ventioText('native.ui.layout_component_section'),
        'list' => context.ventioText('native.ui.layout_component_list'),
        'form' => context.ventioText('native.ui.layout_component_form'),
        'table' => context.ventioText('native.ui.layout_component_table'),
        'metric' => context.ventioText('native.ui.layout_component_metric'),
        'text' => context.ventioText('native.ui.layout_component_text'),
        'action' => context.ventioText(
          'native.ui.layout_component_action',
          params: {
            'label': _localActionLabelForId(node['actionId'] as String? ?? ''),
          },
        ),
        _ => context.ventioText('native.ui.layout_component_generic'),
      };

  List<Map<String, dynamic>> _copyFormSections(
    Iterable<Map<String, dynamic>> sections,
  ) => sections
      .map(
        (section) => <String, dynamic>{
          'id': section['id'],
          'label': section['label'],
          'labelKey': section['labelKey'],
          'fields': List<String>.of(section['fields'] as List<String>),
        },
      )
      .toList(growable: true);

  void _captureInitialBuilderLayout() {
    _initialPageLayoutChildren
      ..clear()
      ..addAll(_copyPageLayoutChildren(_pageLayoutChildren));
    _initialPageLayoutDirection = _pageLayoutDirection;
    _initialPageLayoutEnabled = _pageLayoutEnabled;
    _initialListColumns
      ..clear()
      ..addAll(_listColumns);
    _initialFormFields
      ..clear()
      ..addAll(_formFields);
    _initialFormSections
      ..clear()
      ..addAll(_copyFormSections(_formSections));
    _initialDetailFields
      ..clear()
      ..addAll(_detailFields);
  }

  void _recordLayoutUndo() {
    _layoutUndoStack.add(
      _BuilderLayoutSnapshot(
        pageChildren: _copyPageLayoutChildren(_pageLayoutChildren),
        pageDirection: _pageLayoutDirection,
        pageEnabled: _pageLayoutEnabled,
        listColumns: List<String>.of(_listColumns),
        formFields: List<String>.of(_formFields),
        formSections: _copyFormSections(_formSections),
        detailFields: List<String>.of(_detailFields),
      ),
    );
    if (_layoutUndoStack.length > 100) _layoutUndoStack.removeAt(0);
  }

  void _undoBuilderLayout() {
    if (_layoutUndoStack.isEmpty) return;
    final previous = _layoutUndoStack.removeLast();
    setState(() {
      _pageLayoutChildren
        ..clear()
        ..addAll(_copyPageLayoutChildren(previous.pageChildren));
      _pageLayoutDirection = previous.pageDirection;
      _pageLayoutEnabled = previous.pageEnabled;
      _listColumns
        ..clear()
        ..addAll(previous.listColumns);
      _formFields
        ..clear()
        ..addAll(previous.formFields);
      _formSections
        ..clear()
        ..addAll(_copyFormSections(previous.formSections));
      _detailFields
        ..clear()
        ..addAll(previous.detailFields);
    });
  }

  void _cancelBuilderLayoutChanges() {
    setState(() {
      _layoutUndoStack.clear();
      _pageLayoutChildren
        ..clear()
        ..addAll(_copyPageLayoutChildren(_initialPageLayoutChildren));
      _pageLayoutDirection = _initialPageLayoutDirection;
      _pageLayoutEnabled = _initialPageLayoutEnabled;
      _listColumns
        ..clear()
        ..addAll(_initialListColumns);
      _formFields
        ..clear()
        ..addAll(_initialFormFields);
      _formSections
        ..clear()
        ..addAll(_copyFormSections(_initialFormSections));
      _detailFields
        ..clear()
        ..addAll(_initialDetailFields);
    });
  }

  String _nextPageLayoutId(String type) {
    String candidate;
    do {
      _pageLayoutNodeSequence++;
      candidate = 's056-$type-${_pageLayoutNodeSequence.toString()}';
    } while (_pageLayoutChildren.any(
      (node) => _containsPageLayoutId(node, candidate),
    ));
    return candidate;
  }

  bool _containsPageLayoutId(Map<String, dynamic> node, String id) {
    if (node['id'] == id) return true;
    final children = node['children'];
    return children is List &&
        children.whereType<Map>().any(
          (child) =>
              _containsPageLayoutId(Map<String, dynamic>.from(child), id),
        );
  }

  ({
    Map<String, dynamic> node,
    List<Map<String, dynamic>> siblings,
    int depth,
    String parentId,
  })?
  _findPageLayoutNode(
    String id,
    List<Map<String, dynamic>> siblings, {
    int depth = 2,
    String parentId = 'root',
  }) {
    for (final node in siblings) {
      if (node['id'] == id) {
        return (
          node: node,
          siblings: siblings,
          depth: depth,
          parentId: parentId,
        );
      }
      final rawChildren = node['children'];
      if (rawChildren is List) {
        final children = rawChildren.cast<Map<String, dynamic>>();
        final found = _findPageLayoutNode(
          id,
          children,
          depth: depth + 1,
          parentId: node['id']! as String,
        );
        if (found != null) return found;
      }
    }
    return null;
  }

  List<Map<String, dynamic>>? _pageLayoutChildrenOf(String containerId) {
    if (containerId == 'root') return _pageLayoutChildren;
    final found = _findPageLayoutNode(containerId, _pageLayoutChildren);
    if (found == null ||
        !const {'container', 'section'}.contains(found.node['type'])) {
      return null;
    }
    final rawChildren = found.node['children'];
    if (rawChildren is! List) return null;
    return rawChildren.cast<Map<String, dynamic>>();
  }

  List<String> _pageLayoutContainerIds() {
    final ids = <String>['root'];
    void collect(Iterable<Map<String, dynamic>> nodes) {
      for (final node in nodes) {
        if (!const {'container', 'section'}.contains(node['type'])) continue;
        ids.add(node['id']! as String);
        final children = node['children'];
        if (children is List) {
          collect(children.cast<Map<String, dynamic>>());
        }
      }
    }

    collect(_pageLayoutChildren);
    return ids;
  }

  int _pageLayoutNodeHeight(Map<String, dynamic> node) {
    final children = node['children'];
    if (children is! List || children.isEmpty) return 1;
    return 1 +
        children
            .whereType<Map>()
            .map(
              (child) =>
                  _pageLayoutNodeHeight(Map<String, dynamic>.from(child)),
            )
            .fold<int>(
              0,
              (height, childHeight) =>
                  height > childHeight ? height : childHeight,
            );
  }

  bool _canMovePageLayoutNode(
    String nodeId,
    String targetContainerId,
    int targetIndex,
  ) {
    final source = _findPageLayoutNode(nodeId, _pageLayoutChildren);
    final targetChildren = _pageLayoutChildrenOf(targetContainerId);
    if (source == null ||
        targetChildren == null ||
        source.node['id'] == targetContainerId ||
        _containsPageLayoutId(source.node, targetContainerId)) {
      return false;
    }
    final sourceParent = source.parentId == 'root'
        ? null
        : _findPageLayoutNode(source.parentId, _pageLayoutChildren);
    if (source.parentId != targetContainerId &&
        sourceParent?.node['type'] == 'container' &&
        source.siblings.length == 1) {
      return false;
    }
    final targetDepth = targetContainerId == 'root'
        ? 1
        : _findPageLayoutNode(targetContainerId, _pageLayoutChildren)!.depth;
    if (targetDepth + _pageLayoutNodeHeight(source.node) >
        PageLayoutDefinition.maxDepth) {
      return false;
    }
    if (source.parentId == targetContainerId) {
      final sourceIndex = source.siblings.indexOf(source.node);
      final adjustedIndex = targetIndex - (sourceIndex < targetIndex ? 1 : 0);
      if (sourceIndex == adjustedIndex) return false;
    }
    return targetIndex >= 0 && targetIndex <= targetChildren.length;
  }

  void _movePageLayoutNode(
    String nodeId,
    String targetContainerId,
    int targetIndex,
  ) {
    if (!_canMovePageLayoutNode(nodeId, targetContainerId, targetIndex)) {
      return;
    }
    final source = _findPageLayoutNode(nodeId, _pageLayoutChildren)!;
    final targetChildren = _pageLayoutChildrenOf(targetContainerId)!;
    _recordLayoutUndo();
    setState(() {
      final sourceIndex = source.siblings.indexOf(source.node);
      source.siblings.removeAt(sourceIndex);
      var destination = targetIndex;
      if (source.parentId == targetContainerId && sourceIndex < targetIndex) {
        destination--;
      }
      if (destination < 0) destination = 0;
      if (destination > targetChildren.length) {
        destination = targetChildren.length;
      }
      targetChildren.insert(destination, source.node);
    });
  }

  void _addPageLayoutContainer(String direction) {
    if (!_pageLayoutHasRoom()) return;
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId('container'),
        'type': 'container',
        'direction': direction,
        'children': <Map<String, dynamic>>[],
      });
    });
  }

  void _removePageLayoutNode(String nodeId) {
    final found = _findPageLayoutNode(nodeId, _pageLayoutChildren);
    if (found == null) return;
    if (found.parentId != 'root' &&
        found.node['type'] == 'container' &&
        found.siblings.length == 1) {
      _message('A nested container must keep at least one component.');
      return;
    }
    _recordLayoutUndo();
    setState(() {
      found.siblings.remove(found.node);
      if (_pageLayoutChildren.isEmpty) _pageLayoutEnabled = false;
    });
  }

  int _pageLayoutNodeCount(Map<String, dynamic> node) {
    final children = node['children'];
    if (children is! List) return 1;
    return 1 +
        children.whereType<Map>().fold<int>(
          0,
          (total, child) =>
              total + _pageLayoutNodeCount(Map<String, dynamic>.from(child)),
        );
  }

  int get _pageLayoutComponentCount => _pageLayoutChildren.fold<int>(
    0,
    (total, child) => total + _pageLayoutNodeCount(child),
  );

  bool _pageLayoutHasRoom() {
    if (_pageLayoutComponentCount < PageLayoutDefinition.maxNodes - 1) {
      return true;
    }
    _message('A page layout can contain at most 100 nodes.');
    return false;
  }

  Future<void> _addPageLayoutText() async {
    if (!_pageLayoutHasRoom()) return;
    var enteredText = '';
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add page text'),
        content: TextField(
          key: const ValueKey('s056-text-value'),
          onChanged: (text) => enteredText = text,
          maxLength: PageLayoutDefinition.maxTextLength,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Text'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, enteredText),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (value == null || value.length > PageLayoutDefinition.maxTextLength) {
      return;
    }
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId('text'),
        'type': 'text',
        'value': value,
      });
    });
  }

  Future<void> _addPageLayoutSection() async {
    if (!_pageLayoutHasRoom()) return;
    var title = '';
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add page section'),
        content: TextField(
          key: const ValueKey('s058-section-title'),
          maxLength: PageLayoutDefinition.maxTextLength,
          decoration: const InputDecoration(labelText: 'Section title'),
          onChanged: (value) => title = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('s058-section-add'),
            onPressed: () => Navigator.pop(context, title.trim()),
            child: const Text('Add section'),
          ),
        ],
      ),
    );
    if (value == null ||
        value.isEmpty ||
        value.length > PageLayoutDefinition.maxTextLength) {
      return;
    }
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId('section'),
        'type': 'section',
        'title': value,
        'direction': 'column',
        'children': <Map<String, dynamic>>[],
      });
    });
  }

  Future<void> _addPageLayoutTable() async {
    if (!_pageLayoutHasRoom()) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _message(
        context.ventioText(
          'native.ui.enter_record_type_id_before_adding_component',
        ),
      );
      return;
    }
    final fields = _fields
        .where((field) => field['type'] != 'table' && field['name'] is String)
        .toList(growable: false);
    if (fields.isEmpty) {
      _message('Add supported fields before configuring a table.');
      return;
    }
    final available = fields.map((field) => field['name']! as String).toSet();
    final selected = <String>{
      ..._listColumns
          .where(available.contains)
          .take(PageLayoutDefinition.maxTableColumns),
    };
    if (selected.isEmpty) {
      selected.addAll(fields.take(4).map((field) => field['name']! as String));
    }
    final columns = await showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Configure page table'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final field in fields)
                    CheckboxListTile(
                      value: selected.contains(field['name']),
                      title: Text(
                        field['label'] as String? ?? field['name'] as String,
                      ),
                      onChanged: (checked) {
                        final fieldName = field['name']! as String;
                        if (checked == true &&
                            selected.length >=
                                PageLayoutDefinition.maxTableColumns) {
                          return;
                        }
                        setDialogState(() {
                          if (checked == true) {
                            selected.add(fieldName);
                          } else {
                            selected.remove(fieldName);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('s058-table-add'),
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected.toList()),
              child: const Text('Add table'),
            ),
          ],
        ),
      ),
    );
    if (columns == null || columns.isEmpty) return;
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId('table'),
        'type': 'table',
        'binding': {'moduleId': widget.moduleId, 'docType': name},
        'columns': columns,
      });
    });
  }

  Future<void> _addPageLayoutMetric() async {
    if (!_pageLayoutHasRoom()) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _message(
        context.ventioText(
          'native.ui.enter_record_type_id_before_adding_component',
        ),
      );
      return;
    }
    final numericFields = _fields
        .where(
          (field) =>
              (field['type'] == 'integer' || field['type'] == 'decimal') &&
              field['name'] is String,
        )
        .toList(growable: false);
    var aggregation = 'count';
    String? fieldName = numericFields.isEmpty
        ? null
        : numericFields.first['name']! as String;
    final configuration =
        await showDialog<({String aggregation, String? field})>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Configure page metric'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      key: const ValueKey('s058-metric-aggregation'),
                      initialValue: aggregation,
                      decoration: const InputDecoration(
                        labelText: 'Aggregation',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'count',
                          child: Text('Count records'),
                        ),
                        if (numericFields.isNotEmpty) ...[
                          const DropdownMenuItem(
                            value: 'sum',
                            child: Text('Sum'),
                          ),
                          const DropdownMenuItem(
                            value: 'average',
                            child: Text('Average'),
                          ),
                          const DropdownMenuItem(
                            value: 'minimum',
                            child: Text('Minimum'),
                          ),
                          const DropdownMenuItem(
                            value: 'maximum',
                            child: Text('Maximum'),
                          ),
                        ],
                      ],
                      onChanged: (value) =>
                          setDialogState(() => aggregation = value ?? 'count'),
                    ),
                    if (aggregation != 'count')
                      DropdownButtonFormField<String>(
                        key: const ValueKey('s058-metric-field'),
                        initialValue: fieldName,
                        decoration: const InputDecoration(
                          labelText: 'Numeric field',
                        ),
                        items: [
                          for (final field in numericFields)
                            DropdownMenuItem<String>(
                              value: field['name']! as String,
                              child: Text(
                                field['label'] as String? ??
                                    field['name']! as String,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => fieldName = value),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey('s058-metric-add'),
                  onPressed: aggregation != 'count' && fieldName == null
                      ? null
                      : () => Navigator.pop(context, (
                          aggregation: aggregation,
                          field: aggregation == 'count' ? null : fieldName,
                        )),
                  child: const Text('Add metric'),
                ),
              ],
            ),
          ),
        );
    if (configuration == null) return;
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId('metric'),
        'type': 'metric',
        'binding': {'moduleId': widget.moduleId, 'docType': name},
        'aggregation': configuration.aggregation,
        if (configuration.field != null) 'field': configuration.field,
      });
    });
  }

  void _addPageLayoutComponent(String type) {
    if (!_pageLayoutHasRoom()) return;
    if (type == 'text') {
      _addPageLayoutText();
      return;
    }
    if (type == 'action') {
      if (_localActions.isEmpty) {
        _message('Configure a local action before adding an action component.');
        return;
      }
      _recordLayoutUndo();
      setState(() {
        _pageLayoutEnabled = true;
        _pageLayoutChildren.add({
          'id': _nextPageLayoutId('action'),
          'type': 'action',
          'actionId': _localActions.first['id'],
        });
      });
      return;
    }
    if (type == 'section') {
      _addPageLayoutSection();
      return;
    }
    if (type == 'table') {
      _addPageLayoutTable();
      return;
    }
    if (type == 'metric') {
      _addPageLayoutMetric();
      return;
    }
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _message(
        context.ventioText(
          'native.ui.enter_record_type_id_before_adding_component',
        ),
      );
      return;
    }
    _recordLayoutUndo();
    setState(() {
      _pageLayoutEnabled = true;
      _pageLayoutChildren.add({
        'id': _nextPageLayoutId(type),
        'type': type,
        'binding': {'moduleId': widget.moduleId, 'docType': name},
      });
    });
  }

  Map<String, dynamic> _pageLayoutJson() => {
    'version': _pageLayoutUsesV2Properties(_pageLayoutChildren)
        ? PageLayoutDefinition.currentVersion
        : 1,
    'root': {
      'id': 'root',
      'type': 'container',
      'direction': _pageLayoutDirection,
      'children': _copyPageLayoutChildren(_pageLayoutChildren),
    },
  };

  bool _pageLayoutUsesV2Properties(List<Map<String, dynamic>> nodes) {
    for (final node in nodes) {
      if (node['type'] == 'action' &&
          ((node['width'] != null && node['width'] != 'compact') ||
              (node['alignment'] != null && node['alignment'] != 'start') ||
              node['iconId'] != null)) {
        return true;
      }
      final children = node['children'];
      if (children is List) {
        final childNodes = children.whereType<Map<String, dynamic>>().toList();
        if (_pageLayoutUsesV2Properties(childNodes)) return true;
      }
    }
    return false;
  }

  void _setPageLayoutActionProperty(String nodeId, String key, String? value) {
    final found = _findPageLayoutNode(nodeId, _pageLayoutChildren);
    if (found == null || found.node['type'] != 'action') return;
    if (found.node[key] == value) return;
    _recordLayoutUndo();
    setState(() {
      if (value == null) {
        found.node.remove(key);
      } else {
        found.node[key] = value;
      }
    });
  }

  Widget _pageLayoutNodeListEditor(String containerId, int depth) {
    final nodes = _pageLayoutChildrenOf(containerId) ?? const [];
    return Column(
      key: ValueKey('s057-node-list:$containerId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < nodes.length; index++) ...[
          DragTarget<String>(
            key: ValueKey('s057-drop-before:$containerId:$index'),
            onWillAcceptWithDetails: (details) =>
                _canMovePageLayoutNode(details.data, containerId, index),
            onAcceptWithDetails: (details) =>
                _movePageLayoutNode(details.data, containerId, index),
            builder: (context, candidates, rejected) => Container(
              height: candidates.isEmpty ? 6 : 18,
              color: candidates.isEmpty
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.primaryContainer,
            ),
          ),
          _pageLayoutDraggableNode(nodes[index], containerId, index, depth),
        ],
        DragTarget<String>(
          key: ValueKey('s057-drop-end:$containerId'),
          onWillAcceptWithDetails: (details) =>
              _canMovePageLayoutNode(details.data, containerId, nodes.length),
          onAcceptWithDetails: (details) =>
              _movePageLayoutNode(details.data, containerId, nodes.length),
          builder: (context, candidates, rejected) => Container(
            constraints: BoxConstraints(
              minHeight: candidates.isEmpty ? 20 : 48,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: candidates.isEmpty
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.primaryContainer,
              border: Border.all(
                color: candidates.isEmpty
                    ? Theme.of(context).dividerColor
                    : Theme.of(context).colorScheme.primary,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              candidates.isEmpty ? 'Drop component here' : 'Move here',
            ),
          ),
        ),
      ],
    );
  }

  Widget _pageLayoutDraggableNode(
    Map<String, dynamic> node,
    String parentId,
    int index,
    int depth,
  ) {
    final id = node['id']! as String;
    final type = node['type']! as String;
    final isContainer = const {'container', 'section'}.contains(type);
    final direction = node['direction'] as String? ?? 'column';
    final binding = node['binding'] as Map?;
    final boundName = binding?['docType'] as String?;
    final sourceLabel =
        boundName == _nameController.text.trim() &&
            _labelController.text.trim().isNotEmpty
        ? _labelController.text.trim()
        : boundName ?? '';
    final subtitle = switch (type) {
      'text' => node['value'] as String? ?? '',
      'action' => _localActionLabelForId(node['actionId'] as String? ?? ''),
      'container' => context.ventioText(
        direction == 'row'
            ? 'native.ui.layout_row_container'
            : 'native.ui.layout_column_container',
      ),
      'section' => node['title'] as String? ?? '',
      'table' => context.ventioText(
        'native.ui.layout_table_columns',
        params: {'count': '${(node['columns'] as List?)?.length ?? 0}'},
      ),
      'metric' => context.ventioText(
        'native.ui.layout_metric_type',
        params: {'type': '${node['aggregation']}'},
      ),
      _ => context.ventioText(
        'native.ui.layout_records_from',
        params: {'label': sourceLabel},
      ),
    };
    return LongPressDraggable<String>(
      key: ValueKey('s057-drag:$id'),
      data: id,
      feedback: Material(
        elevation: 6,
        child: SizedBox(
          width: 320,
          child: ListTile(
            title: Text(_pageLayoutNodeTitle(type, node)),
            subtitle: Text(subtitle),
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.35,
        child: _pageLayoutNodeCard(
          node,
          parentId,
          index,
          depth,
          subtitle,
          isContainer,
        ),
      ),
      child: _pageLayoutNodeCard(
        node,
        parentId,
        index,
        depth,
        subtitle,
        isContainer,
      ),
    );
  }

  Widget _pageLayoutNodeCard(
    Map<String, dynamic> node,
    String parentId,
    int index,
    int depth,
    String subtitle,
    bool isContainer,
  ) {
    final id = node['id']! as String;
    final type = node['type']! as String;
    return Card(
      margin: EdgeInsets.only(left: (depth - 1) * 16.0, top: 2, bottom: 2),
      child: Column(
        children: [
          ListTile(
            key: ValueKey('s056-node:$id'),
            leading: Icon(switch (type) {
              'list' => Icons.list_alt,
              'form' => Icons.edit_note,
              'text' => Icons.text_fields,
              'metric' => Icons.query_stats_outlined,
              'table' => Icons.table_chart_outlined,
              'section' => Icons.view_agenda_outlined,
              'container' => Icons.view_column_outlined,
              _ => Icons.bolt_outlined,
            }),
            title: Text(_pageLayoutNodeTitle(type, node)),
            subtitle: Text(subtitle),
            trailing: Wrap(
              spacing: 0,
              children: [
                IconButton(
                  key: ValueKey('s057-move-up:$id'),
                  tooltip: context.ventioText(
                    'native.ui.layout_move_component_up',
                  ),
                  onPressed: index == 0
                      ? null
                      : () => _movePageLayoutNode(id, parentId, index - 1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  key: ValueKey('s057-move-down:$id'),
                  tooltip: context.ventioText(
                    'native.ui.layout_move_component_down',
                  ),
                  onPressed:
                      index ==
                          (_pageLayoutChildrenOf(parentId)?.length ?? 0) - 1
                      ? null
                      : () => _movePageLayoutNode(id, parentId, index + 2),
                  icon: const Icon(Icons.arrow_downward),
                ),
                PopupMenuButton<String>(
                  key: ValueKey('s057-move-to:$id'),
                  tooltip: context.ventioText(
                    'native.ui.layout_move_component_to_container',
                  ),
                  onSelected: (targetContainerId) {
                    final targets = _pageLayoutChildrenOf(targetContainerId);
                    if (targets != null) {
                      _movePageLayoutNode(
                        id,
                        targetContainerId,
                        targets.length,
                      );
                    }
                  },
                  itemBuilder: (context) => [
                    for (final targetContainerId in _pageLayoutContainerIds())
                      if (_canMovePageLayoutNode(
                        id,
                        targetContainerId,
                        (_pageLayoutChildrenOf(targetContainerId)?.length ?? 0),
                      ))
                        PopupMenuItem<String>(
                          value: targetContainerId,
                          child: Text(() {
                            if (targetContainerId == 'root') {
                              return context.ventioText(
                                'native.ui.layout_page_root',
                              );
                            }
                            final target = _findPageLayoutNode(
                              targetContainerId,
                              _pageLayoutChildren,
                            )?.node;
                            if (target?['type'] == 'section') {
                              return target?['title'] as String? ??
                                  context.ventioText(
                                    'native.ui.layout_component_section',
                                  );
                            }
                            return context.ventioText(
                              target?['direction'] == 'row'
                                  ? 'native.ui.layout_row_container'
                                  : 'native.ui.layout_column_container',
                            );
                          }()),
                        ),
                  ],
                  icon: const Icon(Icons.drive_file_move_outline),
                ),
                IconButton(
                  key: ValueKey('s056-remove:$id'),
                  tooltip: context.ventioText(
                    'native.ui.layout_remove_component',
                  ),
                  onPressed: () => _removePageLayoutNode(id),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
          if (isContainer)
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 12, bottom: 12),
              child: _pageLayoutNodeListEditor(id, depth + 1),
            ),
          if (type == 'action')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: 160,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('s056-action-width:$id:${node['width']}'),
                      initialValue: node['width'] as String? ?? 'compact',
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.layout_action_width',
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'full',
                          child: VentioText(
                            'native.ui.layout_action_width_full',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'compact',
                          child: VentioText(
                            'native.ui.layout_action_width_compact',
                          ),
                        ),
                      ],
                      onChanged: (value) => _setPageLayoutActionProperty(
                        id,
                        'width',
                        value == 'compact' ? null : value,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        's056-action-alignment:$id:${node['alignment']}',
                      ),
                      initialValue: node['alignment'] as String? ?? 'start',
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.layout_action_alignment',
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'start',
                          child: VentioText(
                            'native.ui.layout_action_align_start',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'center',
                          child: VentioText(
                            'native.ui.layout_action_align_center',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'end',
                          child: VentioText(
                            'native.ui.layout_action_align_end',
                          ),
                        ),
                      ],
                      onChanged: (value) => _setPageLayoutActionProperty(
                        id,
                        'alignment',
                        value == 'start' ? null : value,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('s056-action-icon:$id:${node['iconId']}'),
                      isExpanded: true,
                      initialValue: node['iconId'] as String?,
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.layout_action_icon',
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: VentioText(
                            'native.ui.layout_action_icon_default',
                          ),
                        ),
                        for (final iconId in pageLayoutActionIconIds)
                          DropdownMenuItem<String>(
                            value: iconId,
                            child: Text(builderGeneratedPageIconLabel(iconId)),
                          ),
                      ],
                      onChanged: (value) =>
                          _setPageLayoutActionProperty(id, 'iconId', value),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _previewPageLayout() async {
    if (_pageLayoutChildren.isEmpty) {
      _message('Add a page component before previewing the layout.');
      return;
    }
    final name = _nameController.text.trim();
    try {
      final actions = _localActions
          .map(LocalUiActionDefinition.fromJson)
          .toList(growable: false);
      final pageLayout = PageLayoutDefinition.fromJson(
        _pageLayoutJson(),
        actions: actions,
      );
      final label = _labelController.text.trim().isEmpty
          ? name
          : _labelController.text.trim();
      final namespace = builderMessageNamespace(widget.moduleId);
      final previewDefinition = DocTypeDefinition(
        name: name,
        moduleId: widget.moduleId,
        schemaVersion: 1,
        kind: 'operational',
        label: label,
        labelKey: '$namespace.preview.label',
        operations: const ['read', 'create'],
        permissions: const {
          'read': 'platform.records.read',
          'create': 'platform.records.create',
        },
        fields: _fields
            .map((field) => FieldDefinition.fromJson(field))
            .toList(growable: false),
        listColumns: List<String>.of(_listColumns),
        formFields: List<String>.of(_formFields),
        detailFields: List<String>.of(_detailFields),
        titleField: _titleField,
        pageTitle: _pageTitleController.text.trim().isEmpty
            ? label
            : _pageTitleController.text.trim(),
        pageIcon: _pageIcon,
        actions: actions,
        pageLayout: pageLayout,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => PageLayoutRenderer(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: previewDefinition,
            scope: const RecordScope(
              organizationId: 'preview-organization',
              companyId: 'preview-company',
              branchId: 'preview-branch',
            ),
            previewOnly: true,
            previewActionLabels: {
              for (final action in _localActions)
                (action['id']! as String): _localActionLabel(action),
            },
          ),
        ),
      );
    } on ContractError catch (error) {
      _message(error.details);
    }
  }

  Future<void> _choosePageIcon() async {
    var query = '';
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final matches = builderGeneratedPageIcons.entries
              .where((entry) {
                final id = entry.key.toLowerCase();
                return id.contains(query.trim().toLowerCase());
              })
              .toList(growable: false);
          return AlertDialog(
            title: const VentioText('native.ui.choose_a_page_icon'),
            content: SizedBox(
              width: 480,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.search_icons'),
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setDialogState(() => query = value),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(
                            child: VentioText('native.ui.no_matching_icons'),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final entry = matches[index];
                              return ListTile(
                                leading: Icon(entry.value),
                                title: Text(
                                  builderGeneratedPageIconLabel(entry.key),
                                ),
                                selected: entry.key == _pageIcon,
                                onTap: () =>
                                    Navigator.of(dialogContext).pop(entry.key),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const VentioText('native.ui.cancel'),
              ),
            ],
          );
        },
      ),
    );
    if (selected != null && mounted) {
      setState(() => _pageIcon = selected);
    }
  }

  Widget _pageLayoutEditor() => Card(
    key: const ValueKey('s056-page-layout-editor'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Declarative page layout'),
          const SizedBox(height: 4),
          const Text(
            'Compose a native page from validated components and local bindings.',
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('s056-page-layout-direction'),
            initialValue: _pageLayoutDirection,
            decoration: const InputDecoration(labelText: 'Root direction'),
            items: const [
              DropdownMenuItem(value: 'column', child: Text('Column')),
              DropdownMenuItem(value: 'row', child: Text('Row')),
            ],
            onChanged: (value) {
              final next = value ?? 'column';
              if (next == _pageLayoutDirection) return;
              _recordLayoutUndo();
              setState(() => _pageLayoutDirection = next);
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final component in const [
                'list',
                'form',
                'text',
                'metric',
                'table',
                'section',
                'action',
              ])
                OutlinedButton(
                  key: ValueKey('s056-add-$component'),
                  onPressed: () => _addPageLayoutComponent(component),
                  child: Text('Add $component'),
                ),
              for (final direction in const ['row', 'column'])
                OutlinedButton(
                  key: ValueKey('s057-add-container-$direction'),
                  onPressed: () => _addPageLayoutContainer(direction),
                  child: Text('Add $direction container'),
                ),
              OutlinedButton.icon(
                key: const ValueKey('s056-preview-layout'),
                onPressed: _previewPageLayout,
                icon: const Icon(Icons.preview_outlined),
                label: const Text('Preview layout'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('s057-layout-undo'),
                onPressed: _layoutUndoStack.isEmpty ? null : _undoBuilderLayout,
                icon: const Icon(Icons.undo),
                label: const Text('Undo layout change'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('s057-layout-cancel'),
                onPressed: _cancelBuilderLayoutChanges,
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancel layout changes'),
              ),
            ],
          ),
          _pageLayoutNodeListEditor('root', 1),
        ],
      ),
    ),
  );

  Widget _localActionEditor() => Card(
    key: const ValueKey('s055-actions-editor'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Custom local actions'),
          const SizedBox(height: 8),
          for (final action in _localActions)
            ListTile(
              key: ValueKey('s055-action-row:${action['id']}'),
              dense: true,
              title: Text(_localActionLabel(action)),
              subtitle: Text(
                '${action['id']} · ${action['placement']} · ${action['kind']} → ${action['targetDocType']}',
              ),
              trailing: IconButton(
                key: ValueKey('s055-action-remove:${action['id']}'),
                tooltip: 'Remove action',
                onPressed: () => setState(() => _localActions.remove(action)),
                icon: const Icon(Icons.close),
              ),
            ),
          if (_actionEditorVisible) ...[
            TextFormField(
              key: const ValueKey('s055-action-id'),
              controller: _actionIdController,
              onChanged: (_) => _actionIdCustomized = true,
              decoration: const InputDecoration(labelText: 'Action ID'),
            ),
            TextFormField(
              key: const ValueKey('s055-action-label'),
              controller: _actionLabelController,
              onChanged: (label) {
                if (_actionIdCustomized) return;
                _actionIdController.text = _suggestBuilderIdentifier(
                  label,
                  fallback: 'action',
                  used: _localActions
                      .map((action) => action['id'])
                      .whereType<String>()
                      .toSet(),
                );
              },
              decoration: const InputDecoration(
                labelText: 'English button label',
              ),
            ),
            DropdownButtonFormField<String>(
              key: const ValueKey('s055-action-placement'),
              decoration: const InputDecoration(labelText: 'Placement'),
              initialValue: _actionPlacement,
              items: const [
                DropdownMenuItem(
                  value: 'listToolbar',
                  child: Text('List toolbar'),
                ),
                DropdownMenuItem(value: 'listRow', child: Text('List row')),
                DropdownMenuItem(
                  value: 'recordDetails',
                  child: Text('Record details'),
                ),
              ],
              onChanged: (value) => setState(() {
                _actionPlacement = value ?? 'listToolbar';
                if (!_allowedLocalActionKinds.contains(_actionKind)) {
                  _actionKind = _allowedLocalActionKinds.first;
                }
              }),
            ),
            DropdownButtonFormField<String>(
              key: const ValueKey('s055-action-kind'),
              decoration: const InputDecoration(labelText: 'Action type'),
              initialValue: _allowedLocalActionKinds.contains(_actionKind)
                  ? _actionKind
                  : _allowedLocalActionKinds.first,
              items: [
                for (final kind in _allowedLocalActionKinds)
                  DropdownMenuItem(
                    value: kind,
                    child: Text(switch (kind) {
                      'openList' => 'Open list',
                      'createRecord' => 'Create record',
                      'openRecord' => 'Open record',
                      'editRecord' => 'Edit record',
                      'deleteRecord' => 'Delete record',
                      _ => kind,
                    }),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _actionKind = value ?? _actionKind),
            ),
            DropdownButtonFormField<String>(
              key: const ValueKey('s055-action-target-doctype'),
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.target_record_type'),
              ),
              initialValue:
                  _availableActionTargets.contains(_actionTargetDocType)
                  ? _actionTargetDocType
                  : _availableActionTargets.firstOrNull,
              items: [
                for (final name in _availableActionTargets)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: _availableActionTargets.isEmpty
                  ? null
                  : (value) => setState(() => _actionTargetDocType = value),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('s055-action-add'),
            onPressed: _actionEditorVisible
                ? _addLocalAction
                : _toggleLocalActionEditor,
            icon: const Icon(Icons.add),
            label: Text(
              _actionEditorVisible ? 'Add action' : 'Configure action',
            ),
          ),
        ],
      ),
    ),
  );

  Widget _formSectionEditor() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VentioText(
            'native.ui.form_sections',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('s051-section-add'),
                onPressed: () => setState(() {
                  _newSectionIdController.text = '';
                  _newSectionLabelController.text = '';
                  _newSectionIdCustomized = false;
                }),
                icon: const Icon(Icons.add),
                label: const VentioText('native.ui.add_section'),
              ),
              SizedBox(
                width: 150,
                child: TextField(
                  key: const ValueKey('s051-section-new-id'),
                  controller: _newSectionIdController,
                  onChanged: (_) => _newSectionIdCustomized = true,
                  decoration: const InputDecoration(
                    label: VentioText('native.ui.section_id'),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: TextField(
                  key: const ValueKey('s051-section-new-label'),
                  controller: _newSectionLabelController,
                  onChanged: (label) {
                    if (_newSectionIdCustomized) return;
                    final used = _formSections
                        .map((section) => section['id'])
                        .whereType<String>()
                        .toSet();
                    if (_formSections.isEmpty && _formFields.isNotEmpty) {
                      used.add('general');
                    }
                    _newSectionIdController.text = _suggestBuilderIdentifier(
                      label,
                      fallback: 'section',
                      used: used,
                    );
                  },
                  decoration: const InputDecoration(
                    label: VentioText('native.ui.section_label'),
                  ),
                ),
              ),
              FilledButton(
                key: const ValueKey('s051-section-create'),
                onPressed: _createFormSection,
                child: const VentioText('native.ui.create_section'),
              ),
            ],
          ),
          for (final section in _formSections) ...[
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    section['label'] as String,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: ValueKey('s051-section-move-up:${section['id']}'),
                  tooltip: context.ventioText('native.ui.move_section_up'),
                  onPressed: _formSections.indexOf(section) == 0
                      ? null
                      : () => _moveFormSection(section, -1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  key: ValueKey('s051-section-move-down:${section['id']}'),
                  tooltip: context.ventioText('native.ui.move_section_down'),
                  onPressed:
                      _formSections.indexOf(section) == _formSections.length - 1
                      ? null
                      : () => _moveFormSection(section, 1),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  tooltip: context.ventioText('native.ui.remove_section'),
                  onPressed: () => _removeFormSection(section),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            for (final field in _fields)
              Builder(
                builder: (context) {
                  final names = section['fields'] as List<String>;
                  final fieldName = field['name']! as String;
                  return _sectionFieldDropTarget(
                    section,
                    field,
                    names.indexOf(fieldName),
                  );
                },
              ),
            DragTarget<String>(
              key: ValueKey('s057-field-drop-end:${section['id']}'),
              onWillAcceptWithDetails: (details) => _canMoveSectionFieldTo(
                section,
                details.data,
                (section['fields'] as List<String>).length,
              ),
              onAcceptWithDetails: (details) => _moveSectionFieldTo(
                section,
                details.data,
                (section['fields'] as List<String>).length,
              ),
              builder: (context, candidates, rejected) => Container(
                constraints: const BoxConstraints(minHeight: 20),
                alignment: Alignment.center,
                color: candidates.isEmpty
                    ? Colors.transparent
                    : Theme.of(context).colorScheme.primaryContainer,
                child: const Text('Drop field here'),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  List<Map<String, dynamic>> get _namingFieldCandidates => _fields
      .where(
        (field) =>
            field['type'] == 'text' &&
            field['readOnly'] == true &&
            field['required'] != true &&
            field['default'] == null &&
            (field['maxLength'] == null || (field['maxLength'] as int) >= 42),
      )
      .toList(growable: false);

  Widget _layoutCard({
    required String title,
    required String description,
    required List<String> selected,
    required bool requiredFieldsOnly,
  }) {
    final selectedRequired = _fields
        .where((field) => field['required'] == true)
        .map((field) => field['name']! as String)
        .toSet();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(description),
            if (_fields.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: VentioText(
                  'native.ui.add_fields_to_configure_this_layout',
                ),
              ),
            for (final field in _fields)
              Builder(
                builder: (context) {
                  final name = field['name']! as String;
                  final index = selected.indexOf(name);
                  final isRequired = selectedRequired.contains(name);
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: index >= 0,
                    title: Text(field['label']! as String),
                    subtitle: Text('$name · ${field['type']}'),
                    secondary: index < 0
                        ? null
                        : Wrap(
                            spacing: 0,
                            children: [
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_field_up',
                                  params: {'label': field['label']},
                                ),
                                onPressed: index == 0
                                    ? null
                                    : () =>
                                          _moveLayoutField(selected, index, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_field_down',
                                  params: {'label': field['label']},
                                ),
                                onPressed: index == selected.length - 1
                                    ? null
                                    : () =>
                                          _moveLayoutField(selected, index, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                    onChanged: requiredFieldsOnly && isRequired
                        ? null
                        : (checked) => _toggleLayoutField(
                            selected,
                            name,
                            checked ?? false,
                          ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<bool> _reviewSchemaChange(LocalSchemaChangePreview preview) async {
    if (preview.blockingReasons.isEmpty &&
        (!preview.hasChanges || preview.recordCount == 0)) {
      return true;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.local_schema_change_preview'),
        content: SizedBox(
          width: MediaQuery.sizeOf(context).width * .9 < 520
              ? MediaQuery.sizeOf(context).width * .9
              : 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                VentioText(
                  'native.ui.local_schema_existing_record_s',
                  params: {
                    'value1': preview.currentVersion,
                    'value2': preview.nextVersion,
                    'value3': preview.recordCount,
                    'value4': preview.changedRecordCount,
                  },
                ),
                for (final section in [
                  ('Added fields', preview.addedFields),
                  ('Renamed fields', preview.renamedFields),
                  ('Removed fields', preview.removedFields),
                  ('Type changes', preview.typeChanges),
                  ('Constraint changes', preview.constraintChanges),
                ])
                  if (section.$2.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      section.$1,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final item in section.$2) Text('• $item'),
                  ],
                if (preview.blockingReasons.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const VentioText('native.ui.local_changes_blocked'),
                  for (final reason in preview.blockingReasons)
                    Text('• $reason'),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(preview.canApply ? 'Cancel' : 'Close'),
          ),
          if (preview.canApply)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.ui.local_apply_changes'),
            ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      if (!_advancedExpanded) {
        setState(() => _advancedExpanded = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _formKey.currentState?.validate();
        });
      }
      return;
    }
    final candidateName = _nameController.text.trim();
    final currentName = widget.existing?['name'] as String?;
    late final List<Map<String, dynamic>> existingTypes;
    try {
      existingTypes = await _applications.listDocTypes(widget.moduleId);
    } on Object {
      if (!mounted) return;
      _message(context.ventioText('native.ui.doctype_id_check_unavailable'));
      return;
    }
    if (!mounted) return;
    final nameConflict = existingTypes.any((item) {
      final existingName = item['name'];
      return existingName is String &&
          existingName.toLowerCase() == candidateName.toLowerCase() &&
          (currentName == null ||
              currentName.toLowerCase() != candidateName.toLowerCase());
    });
    if (nameConflict) {
      _message(context.ventioText('native.ui.doctype_id_in_use'));
      return;
    }
    if (_fields.isEmpty) {
      _message(
        context.ventioText('native.ui.add_one_field_before_saving_record_type'),
      );
      return;
    }
    if (_listColumns.isEmpty) {
      _message('Choose at least one list column.');
      return;
    }
    final serializedFormFields = _formSections.isEmpty
        ? List<String>.of(_formFields)
        : _formSections
              .expand((section) => section['fields'] as List<String>)
              .toList(growable: false);
    final serializedFormFieldConditions = _formFieldConditions
        .where((condition) => serializedFormFields.contains(condition['field']))
        .toList(growable: false);
    if (serializedFormFields.isEmpty) {
      _message(context.ventioText('native.ui.choose_at_least_one_form_field'));
      return;
    }
    if (_formSections.any(
      (section) => (section['fields'] as List<String>).isEmpty,
    )) {
      _message(
        context.ventioText('native.ui.every_form_section_needs_a_field'),
      );
      return;
    }
    if (_formSections.isNotEmpty &&
        (serializedFormFields.toSet().length != serializedFormFields.length ||
            serializedFormFields.length != _formFields.length ||
            !_formFields.toSet().containsAll(serializedFormFields))) {
      _message(
        context.ventioText('native.ui.assign_each_form_field_to_a_section'),
      );
      return;
    }
    if (_detailFields.isEmpty) {
      _message('Choose at least one detail page field.');
      return;
    }
    if (_localActions.any(
      (action) =>
          !_availableActionTargets.contains(action['targetDocType']) ||
          (const {
                'openRecord',
                'editRecord',
                'deleteRecord',
              }.contains(action['kind']) &&
              action['targetDocType'] != _nameController.text.trim()),
    )) {
      _message('A local action target is no longer available in this app.');
      return;
    }
    final name = _nameController.text.trim();
    final label = _labelController.text.trim();
    final pageTitle = _pageTitleController.text.trim();
    final pageOrder = int.parse(_pageOrderController.text.trim());
    final previousVersion = widget.existing?['schemaVersion'] as int?;
    final fields = List<Map<String, dynamic>>.from(_fields);
    final namespace = builderMessageNamespace(widget.moduleId);
    final labelKey =
        widget.existing?['labelKey'] as String? ??
        '$namespace.doctype.${name.toLowerCase()}.label';
    final previousPermissions = widget.existing?['permissions'] as Map?;
    final permissions = <String, String>{
      for (final operation in _operations)
        operation:
            previousPermissions?[operation] as String? ??
            permissionKey(widget.moduleId, name, operation),
    };
    if (_governedLifecycleEnabled) {
      final amendedFromIndex = fields.indexWhere(
        (field) => field['name'] == 'amendedFrom',
      );
      if (amendedFromIndex == -1) {
        fields.add({
          'name': 'amendedFrom',
          'type': 'reference',
          'label': 'Amended From',
          'labelKey': '$namespace.${name.toLowerCase()}.amended_from',
          'referenceTo': name,
          'required': false,
          'readOnly': true,
        });
        if (!_detailFields.contains('amendedFrom')) {
          _detailFields.add('amendedFrom');
        }
      } else {
        final existingLink = fields[amendedFromIndex];
        if (existingLink['type'] != 'reference' ||
            existingLink['referenceTo'] != name ||
            existingLink['required'] == true ||
            existingLink['readOnly'] != true) {
          _message('native.ui.amendment_field_conflict');
          return;
        }
      }
    }
    final previousUi = widget.existing?['ui'] as Map?;
    final previousPageTitle =
        previousUi?['pageTitle'] as String? ??
        widget.existing?['label'] as String?;
    final previousPageTitleKey = previousUi?['pageTitleKey'] as String?;
    final pageTitleKey =
        widget.existing != null && pageTitle == previousPageTitle
        ? (previousPageTitleKey ?? labelKey)
        : '$namespace.${name.toLowerCase()}.page_title';
    final priorBusinessOperations =
        (widget.existing?['businessOperations'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where(
              (operation) => !const {
                'document.submit',
                'document.cancel',
                'document.amend',
              }.contains(operation['id']),
            )
            .toList(growable: true);
    final businessOperations = <Map<String, dynamic>>[
      ...priorBusinessOperations,
      if (_governedLifecycleEnabled)
        {
          'id': 'document.amend',
          'version': 1,
          'permission': permissionKey(widget.moduleId, name, 'amend'),
          'inputs': <String, dynamic>{},
          'outputs': <String, dynamic>{
            'amendedRecordId': {'type': 'text', 'required': true},
          },
          'effects': [
            {
              'type': 'document.amend',
              'linkField': 'amendedFrom',
              'output': 'amendedRecordId',
            },
          ],
        },
      if (_governedLifecycleEnabled)
        {
          'id': 'document.submit',
          'version': 1,
          'permission': permissionKey(widget.moduleId, name, 'submit'),
          'inputs': <String, dynamic>{},
          'outputs': <String, dynamic>{
            'status': {'type': 'integer', 'required': true},
            if (_namingEnabled)
              'officialNumber': {'type': 'text', 'required': true},
          },
          'effects': [
            if (_namingEnabled)
              {
                'type': 'document.allocate_number',
                'field': _seriesField,
                'output': 'officialNumber',
              },
            {'type': 'document.transition', 'targetStatus': 1},
          ],
        },
      if (_governedLifecycleEnabled)
        {
          'id': 'document.cancel',
          'version': 1,
          'permission': permissionKey(widget.moduleId, name, 'cancel'),
          'inputs': <String, dynamic>{},
          'outputs': <String, dynamic>{
            'status': {'type': 'integer', 'required': true},
          },
          'effects': [
            {'type': 'document.transition', 'targetStatus': 2},
          ],
        },
    ];
    final metadata = <String, dynamic>{
      'name': name,
      'moduleId': widget.moduleId,
      'schemaVersion': (previousVersion ?? 0) + 1,
      'kind': _docTypeKind,
      'fields': fields,
      if (_crossFieldRules.isNotEmpty)
        'crossFieldValidations': _crossFieldRules
            .map((rule) => Map<String, dynamic>.from(rule))
            .toList(growable: false),
      if (_relationships.isNotEmpty)
        'relationships': _relationships
            .map((relationship) => Map<String, dynamic>.from(relationship))
            .toList(growable: false),
      if (_hierarchyParentField != null)
        'hierarchy': {
          'parentField': _hierarchyParentField,
          'maxDepth': _hierarchyMaxDepth,
        },
      'customFields': fields
          .where((field) => _customFieldIds.contains(field['name']))
          .map((field) => Map<String, dynamic>.from(field))
          .toList(growable: false),
      'operations': List<String>.of(_operations),
      'permissions': permissions,
      if (businessOperations.isNotEmpty)
        'businessOperations': businessOperations,
      'ui': {
        'listColumns': List<String>.of(_listColumns),
        'formFields': serializedFormFields,
        if (_localActions.isNotEmpty)
          'actions': {
            'version': 1,
            'items': _localActions
                .map((action) => Map<String, dynamic>.from(action))
                .toList(growable: false),
          },
        if (_formSections.isNotEmpty)
          'formSections': _formSections
              .map(
                (section) => <String, dynamic>{
                  'id': section['id'],
                  'label': section['label'],
                  'labelKey': section['labelKey'],
                  'fields': List<String>.of(section['fields'] as List<String>),
                },
              )
              .toList(growable: false),
        if (serializedFormFieldConditions.isNotEmpty)
          'formFieldConditions': serializedFormFieldConditions
              .map((condition) => Map<String, dynamic>.from(condition))
              .toList(growable: false),
        'detailFields': List<String>.of(_detailFields),
        if (_titleField != null) 'titleField': _titleField,
        'pageTitle': pageTitle,
        'pageTitleKey': pageTitleKey,
        'pageIcon': _pageIcon,
        'pageOrder': pageOrder,
        if (_pageLayoutEnabled) 'pageLayout': _pageLayoutJson(),
      },
      'label': label,
      'labelKey': labelKey,
      'description': _descriptionController.text.trim(),
      'descriptionKey': '$namespace.${name.toLowerCase()}.description',
    };
    if (_namingEnabled) {
      final field = _seriesField;
      if (field == null) {
        _message(context.ventioText('native.ui.choose_a_valid_number_field'));
        return;
      }
      metadata['naming'] = {
        'seriesId': _seriesIdController.text.trim(),
        'field': field,
        'prefix': _seriesPrefixController.text.trim(),
        'padding': int.tryParse(_seriesPaddingController.text.trim()),
        if (_seriesDateFormatController.text.trim().isNotEmpty)
          'dateFormat': _seriesDateFormatController.text.trim(),
        if (_seriesResetPolicy != 'never') 'resetPolicy': _seriesResetPolicy,
        if (_seriesGapPolicy != 'preserve') 'gapPolicy': _seriesGapPolicy,
        if (_seriesScope != 'doctype') 'scope': _seriesScope,
      };
    }
    if (previousVersion != null) {
      metadata['migrations'] = [
        ..._priorMigrations,
        {
          'fromVersion': previousVersion,
          'toVersion': previousVersion + 1,
          'steps': List<Map<String, dynamic>>.of(_migrationSteps),
        },
      ];
    }
    setState(() => _saving = true);
    try {
      DocTypeDefinition.fromJson(metadata);
      final preview = await _applications.previewDocTypeUpgrade(metadata);
      if (!mounted || !await _reviewSchemaChange(preview) || !mounted) return;
      await _applications.saveDocType(metadata);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      _message(
        error is ContractError && error.code == 'INVALID_CALCULATION'
            ? context.ventioText('native.ui.invalid_calculation_expression')
            : error.toString(),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: VentioText(
            editing ? 'native.ui.edit_schema' : 'native.ui.create_doctype',
          ),
          actions: MediaQuery.sizeOf(context).width < 600
              ? null
              : [
                  IconButton(
                    tooltip: context.ventioText(
                      'native.ui.local_manage_relationships',
                    ),
                    onPressed: _manageRelationships,
                    icon: const Icon(Icons.hub_outlined),
                  ),
                  IconButton(
                    tooltip: context.ventioText(
                      'native.ui.local_configure_hierarchy',
                    ),
                    onPressed: _configureHierarchy,
                    icon: const Icon(Icons.account_tree_outlined),
                  ),
                ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: double.infinity),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final item in [
                          (
                            context.ventioText(
                              'native.ui.builder_section_basic',
                            ),
                            _basicAnchor,
                          ),
                          (
                            context.ventioText(
                              'native.ui.builder_section_fields',
                            ),
                            _fieldsAnchor,
                          ),
                          (
                            context.ventioText(
                              'native.ui.builder_section_advanced',
                            ),
                            _advancedAnchor,
                          ),
                          (
                            context.ventioText(
                              'native.ui.builder_section_page_layout',
                            ),
                            _layoutAnchor,
                          ),
                        ])
                          OutlinedButton(
                            onPressed: () {
                              if (identical(item.$2, _advancedAnchor) &&
                                  !_advancedExpanded) {
                                setState(() => _advancedExpanded = true);
                              }
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                final target = item.$2.currentContext;
                                if (target != null && mounted) {
                                  Scrollable.ensureVisible(
                                    target,
                                    duration: const Duration(milliseconds: 200),
                                  );
                                }
                              });
                            },
                            child: Text(item.$1),
                          ),
                        FilledButton.icon(
                          key: const ValueKey('doctype-builder-toolbar-save'),
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('Save'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: const ValueKey('doctype-builder-scroll'),
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.ventioText('native.ui.basic_configuration'),
                            key: _basicAnchor,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          if (MediaQuery.sizeOf(context).width < 600)
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _manageRelationships,
                                  icon: const Icon(Icons.hub_outlined),
                                  label: const VentioText(
                                    'native.ui.local_manage_relationships',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _configureHierarchy,
                                  icon: const Icon(Icons.account_tree_outlined),
                                  label: const VentioText(
                                    'native.ui.local_configure_hierarchy',
                                  ),
                                ),
                              ],
                            ),
                          BuilderLocalOnlyNotice(
                            title: context.ventioText(
                              'native.ui.schema_designer',
                            ),
                            body: context.ventioText(
                              'native.ui.doctype_definitions_are_validated_metadata_they_cannot_contain_sql_scrip',
                            ),
                            icon: Icons.schema_outlined,
                          ),
                          const SizedBox(height: 20),
                          TextFormField(
                            controller: _nameController,
                            readOnly: editing,
                            decoration: InputDecoration(
                              labelText: context.ventioText(
                                'native.ui.doctype_id',
                              ),
                              hintText: context.ventioText('native.ui.asset'),
                              helperText: context.ventioText(
                                'native.ui.stable_identifier_use_letters_numbers_and_underscores',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final candidate = value?.trim() ?? '';
                              final syntaxError = builderDocTypeIdentifierError(
                                value,
                              );
                              if (syntaxError != null) return syntaxError;
                              final current =
                                  widget.existing?['name'] as String?;
                              if (_existingDocTypeIds.any(
                                (id) =>
                                    id.toLowerCase() ==
                                        candidate.toLowerCase() &&
                                    (current == null ||
                                        current.toLowerCase() !=
                                            candidate.toLowerCase()),
                              )) {
                                return context.ventioText(
                                  'native.ui.doctype_id_in_use',
                                );
                              }
                              return null;
                            },
                            onChanged: (_) =>
                                setState(() => _docTypeIdCustomized = true),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _labelController,
                            decoration: InputDecoration(
                              labelText: context.ventioText(
                                'native.ui.display_name',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) {
                              if (!_pageTitleCustomized) {
                                _pageTitleController.text = value;
                              }
                              if (!_seriesIdCustomized) {
                                _seriesIdController.text =
                                    _suggestBuilderIdentifier(
                                      '$value series',
                                      fallback: 'numbering_series',
                                    );
                              }
                              if (!editing && !_docTypeIdCustomized) {
                                final existingName =
                                    (widget.existing?['name'] as String? ?? '')
                                        .toLowerCase();
                                final usedNames = _existingDocTypeIds
                                    .where(
                                      (name) =>
                                          name.toLowerCase() != existingName,
                                    )
                                    .toSet();
                                _nameController.text =
                                    _suggestDocTypeIdentifier(value, usedNames);
                              }
                            },
                            validator: (value) => builderRequiredText(
                              value,
                              'Enter a display name.',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _descriptionController,
                            minLines: 2,
                            maxLines: 4,
                            decoration: InputDecoration(
                              labelText: context.ventioText(
                                'native.ui.description',
                              ),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  VentioText(
                                    'native.ui.generated_page_settings',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  const VentioText(
                                    'native.ui.each_doctype_creates_a_records_page_these_settings_control_its_navigatio',
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _pageTitleController,
                                    maxLength: 120,
                                    decoration: InputDecoration(
                                      labelText: context.ventioText(
                                        'native.ui.page_title',
                                      ),
                                      helperText: context.ventioText(
                                        'native.ui.shown_in_extension_navigation_and_on_the_records_page',
                                      ),
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (value) {
                                      _pageTitleCustomized =
                                          value.trim() !=
                                          _labelController.text.trim();
                                    },
                                    validator: (value) {
                                      final trimmed = value?.trim() ?? '';
                                      if (trimmed.isEmpty) {
                                        return context.ventioText(
                                          'native.ui.enter_page_title',
                                        );
                                      }
                                      if (trimmed.length > 120) {
                                        return context.ventioText(
                                          'native.ui.use_120_characters_or_fewer',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  DropdownButtonFormField<String?>(
                                    key: const ValueKey(
                                      'doctype-reference-title-field',
                                    ),
                                    isExpanded: true,
                                    initialValue: _titleField,
                                    decoration: InputDecoration(
                                      labelText: context.ventioText(
                                        'native.ui.reference_title_field',
                                      ),
                                      helperText: context.ventioText(
                                        'native.ui.reference_title_field_help',
                                      ),
                                    ),
                                    items: [
                                      DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(
                                          context.ventioText(
                                            'native.ui.reference_title_field_auto',
                                          ),
                                        ),
                                      ),
                                      for (final field in _fields.where(
                                        (field) => const {
                                          'text',
                                          'long_text',
                                        }.contains(field['type']),
                                      ))
                                        DropdownMenuItem<String?>(
                                          value: field['name'] as String,
                                          child: Text(field['label'] as String),
                                        ),
                                    ],
                                    onChanged: (value) =>
                                        setState(() => _titleField = value),
                                  ),
                                  const SizedBox(height: 8),
                                  TextFormField(
                                    controller: _pageOrderController,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      labelText: context.ventioText(
                                        'native.ui.navigation_order',
                                      ),
                                      helperText: context.ventioText(
                                        'native.ui.lower_values_appear_first_values_from_0_to_10000_are_supported',
                                      ),
                                      border: OutlineInputBorder(),
                                    ),
                                    validator: (value) {
                                      final order = int.tryParse(
                                        value?.trim() ?? '',
                                      );
                                      if (order == null || order > 10000) {
                                        return context.ventioText(
                                          'native.ui.enter_navigation_order',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  InputDecorator(
                                    decoration: InputDecoration(
                                      labelText: context.ventioText(
                                        'native.ui.navigation_icon',
                                      ),
                                      border: const OutlineInputBorder(),
                                    ),
                                    child: Wrap(
                                      spacing: 10,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Icon(
                                          builderGeneratedPageIcon(_pageIcon),
                                        ),
                                        Text(
                                          builderGeneratedPageIconLabel(
                                            _pageIcon,
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: _choosePageIcon,
                                          icon: const Icon(Icons.search),
                                          label: const VentioText(
                                            'native.ui.choose_icon',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const VentioText(
                                      'native.ui.enable_governed_document_lifecycle',
                                    ),
                                    value: _governedLifecycleEnabled,
                                    onChanged: (enabled) => setState(
                                      () => _governedLifecycleEnabled = enabled,
                                    ),
                                  ),
                                  const VentioText(
                                    'native.ui.governed_document_lifecycle_help',
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            context.ventioText(
                              'native.ui.builder_section_fields',
                            ),
                            key: _fieldsAnchor,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 16,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                context.ventioText(
                                  'native.ui.fields_count',
                                  params: {'count': _fields.length},
                                ),
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: () => _addField(),
                                    icon: const Icon(Icons.add),
                                    label: const VentioText(
                                      'native.ui.add_field',
                                    ),
                                  ),
                                  if (widget.existing != null)
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _addField(customField: true),
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                      label: const VentioText(
                                        'native.ui.add_custom_field',
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (_fields.isEmpty)
                            BuilderStateCard(
                              icon: Icons.view_list_outlined,
                              title: context.ventioText(
                                'native.ui.add_the_first_field',
                              ),
                              body: context.ventioText(
                                'native.ui.fields_define_what_the_generated_form_validates_and_stores',
                              ),
                            )
                          else
                            for (var index = 0; index < _fields.length; index++)
                              BuilderFieldCard(
                                field: _fields[index],
                                isCustom: _customFieldIds.contains(
                                  _fields[index]['name'],
                                ),
                                onEdit: () =>
                                    _addField(existing: _fields[index]),
                                onDelete: () => _removeField(_fields[index]),
                                onMoveUp:
                                    _customFieldIds.contains(
                                      _fields[index]['name'],
                                    )
                                    ? () => _moveCustomField(
                                        _fields[index]['name']! as String,
                                        -1,
                                      )
                                    : null,
                                onMoveDown:
                                    _customFieldIds.contains(
                                      _fields[index]['name'],
                                    )
                                    ? () => _moveCustomField(
                                        _fields[index]['name']! as String,
                                        1,
                                      )
                                    : null,
                              ),
                          const SizedBox(height: 24),
                          KeyedSubtree(
                            key: _advancedAnchor,
                            child: ExpansionTile(
                              key: ValueKey(
                                'doctype-advanced:$_advancedExpanded',
                              ),
                              initiallyExpanded: _advancedExpanded,
                              maintainState: true,
                              onExpansionChanged: (expanded) =>
                                  setState(() => _advancedExpanded = expanded),
                              title: Text(
                                context.ventioText(
                                  'native.ui.advanced_configuration',
                                ),
                              ),
                              subtitle: Text(
                                context.ventioText(
                                  'native.ui.advanced_configuration_help',
                                ),
                              ),
                              children: [
                                const SizedBox(height: 8),
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: VentioText(
                                                'native.ui.cross_field_validation',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleMedium,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: context.ventioText(
                                                'native.ui.add_cross_field_rule',
                                              ),
                                              onPressed: _fields.length < 2
                                                  ? null
                                                  : () => _editCrossFieldRule(),
                                              icon: const Icon(Icons.add),
                                            ),
                                          ],
                                        ),
                                        const VentioText(
                                          'native.ui.cross_field_rules_compare_known_fields_without_scripts',
                                        ),
                                        if (_crossFieldRules.isEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 8,
                                            ),
                                            child: Text(
                                              context.ventioText(
                                                'native.ui.no_cross_field_rules',
                                              ),
                                            ),
                                          ),
                                        for (final rule in _crossFieldRules)
                                          ListTile(
                                            contentPadding: EdgeInsets.zero,
                                            title: Text(
                                              '${rule['field']}  ${rule['operator']}  ${rule['otherField']}',
                                            ),
                                            onTap: () =>
                                                _editCrossFieldRule(rule),
                                            trailing: IconButton(
                                              tooltip: context.ventioText(
                                                'native.ui.remove_cross_field_rule',
                                              ),
                                              onPressed: () => setState(
                                                () => _crossFieldRules.remove(
                                                  rule,
                                                ),
                                              ),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        CheckboxListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: const VentioText(
                                            'native.ui.enable_document_numbering',
                                          ),
                                          value: _namingEnabled,
                                          onChanged: (enabled) => setState(
                                            () => _namingEnabled =
                                                enabled ?? false,
                                          ),
                                        ),
                                        const VentioText(
                                          'native.ui.document_numbers_are_provisional_offline_and_assigned_by_the_host_on_submit',
                                        ),
                                        if (_namingEnabled) ...[
                                          const SizedBox(height: 12),
                                          TextFormField(
                                            controller: _seriesIdController,
                                            onChanged: (_) =>
                                                _seriesIdCustomized = true,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.numbering_series_id',
                                              ),
                                              helperText: context.ventioText(
                                                'native.ui.stable_series_id_lowercase_letters_numbers_hyphens_or_underscores',
                                              ),
                                            ),
                                            validator: (value) {
                                              if (!_namingEnabled) return null;
                                              return RegExp(
                                                    r'^[a-z][a-z0-9_-]{0,63}$',
                                                  ).hasMatch(
                                                    value?.trim() ?? '',
                                                  )
                                                  ? null
                                                  : context.ventioText(
                                                      'native.ui.enter_a_valid_numbering_series_id',
                                                    );
                                            },
                                          ),
                                          const SizedBox(height: 8),
                                          DropdownButtonFormField<String>(
                                            initialValue:
                                                _seriesField != null &&
                                                    _namingFieldCandidates.any(
                                                      (field) =>
                                                          field['name'] ==
                                                          _seriesField,
                                                    )
                                                ? _seriesField
                                                : null,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.official_number_field',
                                              ),
                                              helperText: context.ventioText(
                                                'native.ui.choose_an_optional_read_only_text_field_with_room_for_a_provisional_name',
                                              ),
                                            ),
                                            items: [
                                              for (final field
                                                  in _namingFieldCandidates)
                                                DropdownMenuItem<String>(
                                                  value:
                                                      field['name']! as String,
                                                  child: Text(
                                                    field['label']! as String,
                                                  ),
                                                ),
                                            ],
                                            onChanged: (field) => setState(
                                              () => _seriesField = field,
                                            ),
                                            validator: (value) =>
                                                !_namingEnabled ||
                                                    (value != null &&
                                                        _namingFieldCandidates
                                                            .any(
                                                              (field) =>
                                                                  field['name'] ==
                                                                  value,
                                                            ))
                                                ? null
                                                : context.ventioText(
                                                    'native.ui.choose_a_valid_number_field',
                                                  ),
                                          ),
                                          const SizedBox(height: 8),
                                          TextFormField(
                                            controller: _seriesPrefixController,
                                            maxLength: 24,
                                            inputFormatters: [
                                              FilteringTextInputFormatter.allow(
                                                RegExp(r'[A-Z0-9._/-]'),
                                              ),
                                            ],
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.number_prefix',
                                              ),
                                            ),
                                            validator: (value) =>
                                                !_namingEnabled ||
                                                    RegExp(
                                                      r'^[A-Z0-9._/-]{0,24}$',
                                                    ).hasMatch(
                                                      value?.trim() ?? '',
                                                    )
                                                ? null
                                                : context.ventioText(
                                                    'native.ui.enter_a_literal_number_prefix',
                                                  ),
                                          ),
                                          const SizedBox(height: 8),
                                          TextFormField(
                                            controller:
                                                _seriesPaddingController,
                                            keyboardType: TextInputType.number,
                                            inputFormatters: [
                                              FilteringTextInputFormatter
                                                  .digitsOnly,
                                            ],
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.number_zero_padding',
                                              ),
                                              helperText: context.ventioText(
                                                'native.ui.choose_a_width_between_1_and_12',
                                              ),
                                            ),
                                            validator: (value) {
                                              if (!_namingEnabled) return null;
                                              final padding = int.tryParse(
                                                value?.trim() ?? '',
                                              );
                                              return padding != null &&
                                                      padding >= 1 &&
                                                      padding <= 12
                                                  ? null
                                                  : context.ventioText(
                                                      'native.ui.choose_a_width_between_1_and_12',
                                                    );
                                            },
                                          ),
                                          const SizedBox(height: 8),
                                          TextFormField(
                                            controller:
                                                _seriesDateFormatController,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.local_optional_date_format',
                                              ),
                                              helperText: context.ventioText(
                                                'native.ui.local_use_yyyy_yy_mm',
                                              ),
                                            ),
                                            validator: (value) {
                                              if (!_namingEnabled ||
                                                  (value?.trim().isEmpty ??
                                                      true)) {
                                                return null;
                                              }
                                              return RegExp(
                                                    r'^(yyyy|yy)(?:[-/.]MM)?(?:[-/.]dd)?$',
                                                  ).hasMatch(value!.trim())
                                                  ? null
                                                  : 'Use yyyy, yy-MM, or yyyy-MM-dd.';
                                            },
                                          ),
                                          const SizedBox(height: 8),
                                          DropdownButtonFormField<String>(
                                            initialValue: _seriesResetPolicy,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.local_sequence_reset_period',
                                              ),
                                            ),
                                            items: const [
                                              DropdownMenuItem(
                                                value: 'never',
                                                child: VentioText(
                                                  'native.ui.local_never',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'yearly',
                                                child: VentioText(
                                                  'native.ui.local_yearly',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'monthly',
                                                child: VentioText(
                                                  'native.ui.local_monthly',
                                                ),
                                              ),
                                            ],
                                            onChanged: (value) => setState(
                                              () => _seriesResetPolicy =
                                                  value ?? 'never',
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          DropdownButtonFormField<String>(
                                            initialValue: _seriesScope,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.local_numbering_scope',
                                              ),
                                            ),
                                            items: const [
                                              DropdownMenuItem(
                                                value: 'doctype',
                                                child: VentioText(
                                                  'native.ui.local_doctype',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'organization',
                                                child: VentioText(
                                                  'native.ui.host_wizard_organization',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'company',
                                                child: VentioText(
                                                  'native.ui.company',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'branch',
                                                child: VentioText(
                                                  'native.ui.branch',
                                                ),
                                              ),
                                            ],
                                            onChanged: (value) => setState(
                                              () => _seriesScope =
                                                  value ?? 'doctype',
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          DropdownButtonFormField<String>(
                                            initialValue: _seriesGapPolicy,
                                            decoration: InputDecoration(
                                              labelText: context.ventioText(
                                                'native.ui.local_deleted_number_policy',
                                              ),
                                            ),
                                            items: const [
                                              DropdownMenuItem(
                                                value: 'preserve',
                                                child: VentioText(
                                                  'native.ui.local_preserve_deleted_numbers',
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'reuse_latest',
                                                child: VentioText(
                                                  'native.ui.local_reuse_the_latest_deleted',
                                                ),
                                              ),
                                            ],
                                            onChanged: (value) => setState(
                                              () => _seriesGapPolicy =
                                                  value ?? 'preserve',
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                          Text(
                            'Page and form layout',
                            key: _layoutAnchor,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          _layoutCard(
                            title: context.ventioText(
                              'native.ui.list_page_columns',
                            ),
                            description: context.ventioText(
                              'native.ui.choose_visible_columns_and_their_order_in_generated_lists',
                            ),
                            selected: _listColumns,
                            requiredFieldsOnly: false,
                          ),
                          const SizedBox(height: 12),
                          _localActionEditor(),
                          const SizedBox(height: 12),
                          _pageLayoutEditor(),
                          const SizedBox(height: 12),
                          _formSectionEditor(),
                          const SizedBox(height: 12),
                          _formFieldConditionEditor(),
                          if (_formSections.isEmpty)
                            _layoutCard(
                              title: context.ventioText(
                                'native.ui.generated_form_fields',
                              ),
                              description: context.ventioText(
                                'native.ui.choose_and_order_fields_shown_on_create_and_edit_forms_required_fields_s',
                              ),
                              selected: _formFields,
                              requiredFieldsOnly: true,
                            ),
                          const SizedBox(height: 12),
                          _layoutCard(
                            title: context.ventioText(
                              'native.ui.details_page_fields',
                            ),
                            description: context.ventioText(
                              'native.ui.choose_and_order_fields_shown_when_a_saved_record_is_opened_this_affects',
                            ),
                            selected: _detailFields,
                            requiredFieldsOnly: false,
                          ),
                          const SizedBox(height: 12),
                          if (editing) ...[
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    VentioText(
                                      'native.ui.data_migration',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    const VentioText(
                                      'native.ui.supported_operations_preserve_data_rename_a_field_or_populate_a_constant',
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _addMigrationStep(rename: true),
                                          icon: const Icon(
                                            Icons.drive_file_rename_outline,
                                          ),
                                          label: const VentioText(
                                            'native.ui.add_field_rename',
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _addMigrationStep(rename: false),
                                          icon: const Icon(Icons.data_object),
                                          label: const VentioText(
                                            'native.ui.add_default',
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_migrationSteps.isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.only(top: 8),
                                        child: VentioText(
                                          'native.ui.no_data_transformations_safe_optional_additions_and_widened_constraints',
                                        ),
                                      ),
                                    for (final step in _migrationSteps)
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(
                                          Icons.transform_outlined,
                                        ),
                                        title: Text(
                                          step['op'] == 'renameField'
                                              ? 'Rename ${step['from']} → ${step['to']}'
                                              : 'Default ${step['field']} to ${jsonEncode(step['value'])}',
                                        ),
                                        trailing: IconButton(
                                          tooltip: context.ventioText(
                                            'native.ui.remove_migration_step',
                                          ),
                                          onPressed: () => setState(
                                            () => _migrationSteps.remove(step),
                                          ),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  VentioText(
                                    'native.ui.declared_record_operations',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  const VentioText(
                                    'native.ui.choose_which_local_record_operations_this_doctype_supports_permission_ke',
                                  ),
                                  for (final operation in const [
                                    'read',
                                    'create',
                                    'update',
                                    'delete',
                                  ])
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(operation),
                                      value: _operations.contains(operation),
                                      onChanged: (checked) => setState(() {
                                        if (checked == true &&
                                            !_operations.contains(operation)) {
                                          _operations.add(operation);
                                        } else if (checked == false) {
                                          _operations.remove(operation);
                                        }
                                      }),
                                    ),
                                  if (_operations.isEmpty)
                                    const VentioText(
                                      'native.ui.no_record_operations_are_enabled_for_this_doctype',
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              key: const ValueKey('s055-action-save'),
                              onPressed: _saving ? null : _save,
                              icon: const Icon(Icons.save_outlined),
                              label: Text(
                                context.ventioText(
                                  _saving
                                      ? 'native.ui.saving'
                                      : 'native.ui.save_record_type',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MigrationStepDialog extends StatefulWidget {
  const _MigrationStepDialog({required this.rename, required this.fields});

  final bool rename;
  final List<String> fields;

  @override
  State<_MigrationStepDialog> createState() => _MigrationStepDialogState();
}

class _MigrationStepDialogState extends State<_MigrationStepDialog> {
  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  final _fieldController = TextEditingController();
  final _valueController = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.fields.isNotEmpty) _fieldController.text = widget.fields.first;
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _fieldController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final step = widget.rename
          ? <String, dynamic>{
              'op': 'renameField',
              'from': _fromController.text.trim(),
              'to': _toController.text.trim(),
            }
          : <String, dynamic>{
              'op': 'setDefault',
              'field': _fieldController.text,
              'value': jsonDecode(_valueController.text),
            };
      DocTypeMigrationStep.fromJson(step);
      Navigator.pop(context, step);
    } catch (error) {
      setState(
        () => _error = context.ventioText(
          'native.wave2.invalid_migration_step_8bed6ee4',
          params: {'v0': (error)},
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final contentWidth = (MediaQuery.sizeOf(context).width - 72)
        .clamp(220.0, 420.0)
        .toDouble();
    return AlertDialog(
      title: Text(
        widget.rename ? 'Rename a saved field' : 'Set a default value',
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: contentWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.rename) ...[
                TextField(
                  controller: _fromController,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      'native.ui.existing_field_id',
                    ),
                    helperText: context.ventioText(
                      'native.ui.the_old_value_is_retained_under_the_new_id',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _toController,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.new_field_id'),
                    helperText: context.ventioText(
                      'native.ui.it_must_exist_in_the_new_schema',
                    ),
                  ),
                ),
              ] else ...[
                if (widget.fields.isEmpty)
                  const VentioText(
                    'native.ui.add_a_field_to_the_new_schema_first',
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: widget.fields.first,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.target_field'),
                    ),
                    items: [
                      for (final name in widget.fields)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: (value) => _fieldController.text = value ?? '',
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _valueController,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      'native.ui.json_scalar_value',
                    ),
                    hintText: '"Unknown", 0, or false',
                    helperText: context.ventioText(
                      'native.ui.applied_only_when_the_saved_value_is_missing_or_null',
                    ),
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const VentioText('native.ui.cancel'),
        ),
        FilledButton(
          onPressed: !widget.rename && widget.fields.isEmpty ? null : _submit,
          child: const VentioText('native.ui.add_step'),
        ),
      ],
    );
  }
}

class _FieldEditorDialog extends StatefulWidget {
  const _FieldEditorDialog({
    required this.moduleId,
    required this.docTypeName,
    required this.relationTargets,
    required this.draftOnlyFieldRename,
    this.customField = false,
    this.availableFields = const [],
    this.childField = false,
    this.existing,
  });

  final String moduleId;
  final String docTypeName;
  final List<String> relationTargets;
  final bool draftOnlyFieldRename;
  final bool customField;
  final List<Map<String, dynamic>> availableFields;
  final bool childField;
  final Map<String, dynamic>? existing;

  @override
  State<_FieldEditorDialog> createState() => _FieldEditorDialogState();
}

class _FieldEditorDialogState extends State<_FieldEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _nameCustomized = false;
  late final TextEditingController _name;
  late final TextEditingController _label;
  late final TextEditingController _minLength;
  late final TextEditingController _maxLength;
  late final TextEditingController _pattern;
  late final TextEditingController _minValue;
  late final TextEditingController _maxValue;
  late final TextEditingController _precision;
  late final TextEditingController _defaultValue;
  late final TextEditingController _description;
  late final TextEditingController _enumValues;
  late final TextEditingController _readPermission;
  late final TextEditingController _writePermission;
  String _type = 'text';
  String? _referenceTo;
  Map<String, dynamic>? _childDocType;
  bool _required = false;
  bool _readOnly = false;
  bool _useCurrentDate = false;
  String? _calculationType;
  String? _calculationLeft;
  String? _calculationRight;
  String? _calculationRows;
  String? _calculationValue;
  String _calculationRounding = 'reject';
  Map<String, dynamic>? _expression;
  String? _calculationError;
  final Set<String> _initialChildFieldNames = {};
  final Map<String, String> _childFieldRenames = {};

  @override
  void initState() {
    super.initState();
    final field = widget.existing;
    _name = TextEditingController(text: field?['name'] as String? ?? '');
    _nameCustomized = field != null;
    _label = TextEditingController(text: field?['label'] as String? ?? '');
    _minLength = TextEditingController(
      text: field?['minLength']?.toString() ?? '',
    );
    _maxLength = TextEditingController(
      text:
          field?['maxLength']?.toString() ??
          (field?['type'] == 'long_text' ? '2000' : '160'),
    );
    _pattern = TextEditingController(text: field?['pattern'] as String? ?? '');
    _minValue = TextEditingController(
      text: field?['minValue']?.toString() ?? '',
    );
    _maxValue = TextEditingController(
      text: field?['maxValue']?.toString() ?? '',
    );
    _precision = TextEditingController(
      text: field?['precision']?.toString() ?? '',
    );
    final existingDefault = field?['default'];
    _useCurrentDate =
        existingDefault is Map &&
        existingDefault['context'] == currentDateDefaultContext;
    _defaultValue = TextEditingController(
      text: existingDefault is Map ? '' : existingDefault?.toString() ?? '',
    );
    _description = TextEditingController(
      text: field?['description'] as String? ?? '',
    );
    _enumValues = TextEditingController(
      text: ((field?['enumValues'] as List?) ?? const []).join(', '),
    );
    _readPermission = TextEditingController(
      text: field?['readPermission'] as String? ?? '',
    );
    _writePermission = TextEditingController(
      text: field?['writePermission'] as String? ?? '',
    );
    _type = field?['type'] as String? ?? 'text';
    _referenceTo = field?['referenceTo'] as String?;
    _childDocType = field?['childDocType'] is Map
        ? _copyJsonMap(field!['childDocType'] as Map)
        : null;
    final initialChildFields = _childDocType?['fields'];
    if (initialChildFields is List) {
      _initialChildFieldNames.addAll(
        initialChildFields
            .whereType<Map>()
            .map((childField) => childField['name'])
            .whereType<String>(),
      );
    }
    _required = field?['required'] as bool? ?? false;
    _readOnly = field?['readOnly'] as bool? ?? false;
    final calculation = field?['calculation'];
    if (calculation is Map) {
      _calculationType = calculation['type'] as String?;
      _calculationLeft = calculation['leftField'] as String?;
      _calculationRight = calculation['rightField'] as String?;
      _calculationRows = calculation['rowsField'] as String?;
      _calculationValue = calculation['valueField'] as String?;
      if (calculation['type'] == 'expression') {
        _calculationRounding = calculation['rounding'] as String? ?? 'reject';
        final expression = calculation['expression'];
        if (expression is Map) {
          _expression = _copyExpressionMap(expression);
        }
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _label.dispose();
    _minLength.dispose();
    _maxLength.dispose();
    _pattern.dispose();
    _minValue.dispose();
    _maxValue.dispose();
    _precision.dispose();
    _defaultValue.dispose();
    _description.dispose();
    _enumValues.dispose();
    _readPermission.dispose();
    _writePermission.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final fieldName = _name.text.trim();
    final label = _label.text.trim();
    final fieldNamespace = widget.customField
        ? '${builderMessageNamespace(widget.moduleId)}.custom.'
              '${widget.docTypeName.toLowerCase()}.field.${fieldName.toLowerCase()}'
        : '${builderMessageNamespace(widget.moduleId)}.'
              '${widget.docTypeName.toLowerCase()}.field.${fieldName.toLowerCase()}';
    final metadata = <String, dynamic>{
      'name': fieldName,
      'type': _type,
      'required': widget.customField ? false : _required,
      'label': label,
      'labelKey': '$fieldNamespace.label',
    };
    final readPermission = _readPermission.text.trim();
    final writePermission = _writePermission.text.trim();
    if (!widget.customField && readPermission.isNotEmpty) {
      metadata['readPermission'] = readPermission;
    }
    if (!widget.customField && writePermission.isNotEmpty) {
      metadata['writePermission'] = writePermission;
    }
    if (_type == 'text' || _type == 'long_text') {
      metadata['maxLength'] = int.parse(_maxLength.text);
      final minimumLength = int.tryParse(_minLength.text.trim());
      if (minimumLength != null) metadata['minLength'] = minimumLength;
      if (_pattern.text.trim().isNotEmpty) metadata['pattern'] = _pattern.text;
    }
    if (_type == 'integer' || _type == 'decimal') {
      final minimum = _parseBound(_minValue.text);
      final maximum = _parseBound(_maxValue.text);
      if (minimum != null) metadata['minValue'] = minimum;
      if (maximum != null) metadata['maxValue'] = maximum;
    }
    if (_type == 'decimal' && _precision.text.trim().isNotEmpty) {
      metadata['precision'] = int.parse(_precision.text.trim());
    }
    if ((_type == 'decimal' || _type == 'integer') &&
        _calculationType != null) {
      metadata['calculation'] = switch (_calculationType) {
        'multiply' => {
          'type': 'multiply',
          'leftField': _calculationLeft,
          'rightField': _calculationRight,
        },
        'sum' => {
          'type': 'sum',
          'rowsField': _calculationRows,
          'valueField': _calculationValue,
        },
        'expression' => {
          'type': 'expression',
          'version': 1,
          'expression': _expression,
          'rounding': _calculationRounding,
        },
        _ => throw StateError('Unsupported calculation selection.'),
      };
      metadata['required'] = true;
      if (!widget.childField || _calculationType == 'expression') {
        metadata['readOnly'] = true;
      }
      if (_calculationType == 'expression') {
        try {
          FieldCalculationDefinition.fromJson(
            Map<String, dynamic>.from(metadata['calculation'] as Map),
          );
        } on ContractError {
          setState(
            () =>
                _calculationError = 'native.ui.invalid_calculation_expression',
          );
          return;
        }
      }
    }
    final rawDefault = _calculationType == null ? _defaultValue.text : '';
    if (_useCurrentDate && _type == 'date' && !widget.customField) {
      metadata['default'] = {'context': currentDateDefaultContext};
    } else if (rawDefault.isNotEmpty) {
      metadata['default'] = switch (_type) {
        'integer' => int.parse(rawDefault.trim()),
        'decimal' => num.parse(rawDefault.trim()),
        'boolean' => rawDefault.trim() == 'true',
        _ => rawDefault,
      };
    }
    metadata['readOnly'] = widget.customField
        ? false
        : _readOnly ||
              _calculationType == 'expression' ||
              (_calculationType == 'sum' && !widget.childField);
    final description = _description.text.trim();
    if (description.isNotEmpty) {
      metadata['description'] = description;
      metadata['descriptionKey'] = '$fieldNamespace.description';
    }
    if (_type == 'reference') metadata['referenceTo'] = _referenceTo;
    if (_type == 'table' && _childDocType != null) {
      metadata['childDocType'] = _childDocType;
    }
    if (_type == 'enum') {
      final values = _enumValues.text
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      metadata['enumValues'] = values;
      metadata['enumLabels'] = {
        for (final value in values)
          value: {
            'label': value,
            'labelKey': '$fieldNamespace.enum.${value.toLowerCase()}',
          },
      };
    }
    Navigator.pop(
      context,
      _FieldEditorResult(
        field: metadata,
        childFieldRenames: widget.draftOnlyFieldRename
            ? Map<String, String>.unmodifiable(_childFieldRenames)
            : const {},
      ),
    );
  }

  Future<void> _configureChildDocType() async {
    final result = await showDialog<_ChildDocTypeEditorResult>(
      context: context,
      builder: (context) => _ChildDocTypeEditorDialog(
        moduleId: widget.moduleId,
        parentDocTypeName: widget.docTypeName,
        relationTargets: widget.relationTargets,
        draftOnlyFieldRename: widget.draftOnlyFieldRename,
        existing: _childDocType,
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _childDocType = result.definition;
        if (widget.draftOnlyFieldRename) {
          final previous = Map<String, String>.of(_childFieldRenames);
          previous.removeWhere(
            (_, currentName) => result.removedFieldNames.contains(currentName),
          );
          _childFieldRenames
            ..clear()
            ..addEntries(
              previous.entries.map(
                (entry) => MapEntry(
                  entry.key,
                  result.fieldRenames[entry.value] ?? entry.value,
                ),
              ),
            );
          for (final entry in result.fieldRenames.entries) {
            if (_initialChildFieldNames.contains(entry.key) &&
                !previous.containsKey(entry.key)) {
              _childFieldRenames[entry.key] = entry.value;
            }
          }
          _childFieldRenames.removeWhere((key, value) => key == value);
        }
      });
    }
  }

  num? _parseBound(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    return _type == 'integer' ? int.tryParse(raw) : num.tryParse(raw);
  }

  String? _boundError(String? value, {required bool minimum}) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return null;
    final parsed = _parseBound(raw);
    if (parsed == null || !parsed.isFinite) {
      return _type == 'integer'
          ? context.ventioText('native.ui.enter_whole_number')
          : context.ventioText('native.ui.enter_finite_number');
    }
    final other = _parseBound(minimum ? _maxValue.text : _minValue.text);
    if (other != null && (minimum ? parsed > other : parsed < other)) {
      return minimum
          ? context.ventioText('native.ui.minimum_must_not_exceed_maximum')
          : context.ventioText('native.ui.maximum_must_not_be_below_minimum');
    }
    return null;
  }

  String? _lengthError(String? value, {required bool minimum}) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty && minimum) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 65535) {
      return context.ventioText('native.ui.enter_length_bound');
    }
    final other = int.tryParse(
      (minimum ? _maxLength.text : _minLength.text).trim(),
    );
    if (other != null && (minimum ? parsed > other : parsed < other)) {
      return minimum
          ? context.ventioText(
              'native.ui.minimum_length_must_not_exceed_maximum',
            )
          : context.ventioText(
              'native.ui.maximum_length_must_not_be_below_minimum',
            );
    }
    return null;
  }

  String? _precisionError(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) {
      final isLegacyUnscaledDecimal =
          widget.existing?['type'] == 'decimal' &&
          widget.existing?['precision'] == null;
      return _type != 'decimal' || isLegacyUnscaledDecimal
          ? null
          : context.ventioText('native.ui.precision_required');
    }
    final parsed = int.tryParse(raw);
    return parsed != null && parsed >= 0 && parsed <= 9
        ? null
        : context.ventioText('native.ui.precision_error');
  }

  String? _defaultError(String? value) {
    if (_useCurrentDate && _type == 'date' && !widget.customField) return null;
    final raw = value ?? '';
    if (raw.isEmpty) return null;
    dynamic parsed;
    switch (_type) {
      case 'integer':
        parsed = int.tryParse(raw.trim());
        break;
      case 'decimal':
        parsed = num.tryParse(raw.trim());
        if (parsed is num && !parsed.isFinite) parsed = null;
        break;
      case 'boolean':
        if (raw.trim() != 'true' && raw.trim() != 'false') {
          parsed = null;
        } else {
          parsed = raw.trim() == 'true';
        }
        break;
      case 'enum':
        final values = _enumValues.text
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty);
        if (!values.contains(raw)) {
          parsed = null;
        } else {
          parsed = raw;
        }
        break;
      case 'date':
        parsed = _validIsoDate(raw) ? raw : null;
        break;
      case 'datetime':
        parsed =
            RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(raw) &&
                DateTime.tryParse(raw) != null
            ? raw
            : null;
        break;
      default:
        parsed = raw;
    }
    if (parsed == null) {
      return context.ventioText('native.ui.invalid_field_default');
    }
    if (_type == 'text' || _type == 'long_text') {
      final minimum = int.tryParse(_minLength.text.trim());
      final maximum = int.tryParse(_maxLength.text.trim());
      if ((minimum != null && (parsed as String).runes.length < minimum) ||
          (maximum != null && (parsed as String).runes.length > maximum)) {
        return context.ventioText('native.ui.invalid_field_default');
      }
    }
    if (_type == 'decimal') {
      final precision = int.tryParse(_precision.text.trim());
      if (precision != null && _fractionalDigits(parsed) > precision) {
        return context.ventioText('native.ui.invalid_field_default');
      }
    }
    if (parsed is num) {
      final minimum = _parseBound(_minValue.text);
      final maximum = _parseBound(_maxValue.text);
      if ((minimum != null && parsed < minimum) ||
          (maximum != null && parsed > maximum)) {
        return context.ventioText('native.ui.invalid_field_default');
      }
    }
    return null;
  }

  int _fractionalDigits(num value) {
    final parts = value.abs().toString().toLowerCase().split('e');
    final mantissa = parts.first;
    final exponent = parts.length == 2 ? int.tryParse(parts.last) ?? 0 : 0;
    final fraction = mantissa.split('.').skip(1).firstOrNull ?? '';
    return fraction.replaceFirst(RegExp(r'0+$'), '').length - exponent;
  }

  bool _validIsoDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.toIso8601String().startsWith(value);
  }

  String? _permissionError(String? value) {
    final permission = value?.trim() ?? '';
    if (permission.isEmpty) return null;
    final prefix = permissionKey(
      widget.moduleId,
      widget.docTypeName,
      'read',
    ).replaceFirst(RegExp(r'\.read$'), '.');
    if (!permission.startsWith(prefix) ||
        permission.length > 200 ||
        !RegExp(r'^[a-z][a-z0-9_.-]*$').hasMatch(permission)) {
      return 'Use a permission key under $prefix';
    }
    return null;
  }

  List<Map<String, dynamic>> get _numericCalculationFields => widget
      .availableFields
      .where(
        (field) =>
            field['name'] != _name.text.trim() &&
            {'integer', 'decimal'}.contains(field['type']) &&
            field['calculation'] == null,
      )
      .toList(growable: false);

  List<Map<String, dynamic>> get _calculationTables => widget.availableFields
      .where(
        (field) =>
            field['name'] != _name.text.trim() &&
            field['type'] == 'table' &&
            field['childDocType'] is Map,
      )
      .toList(growable: false);

  List<Map<String, dynamic>> get _calculationValues {
    final table = _calculationTables.where(
      (field) => field['name'] == _calculationRows,
    );
    if (table.isEmpty) return const [];
    final child = table.single['childDocType'] as Map;
    final fields = child['fields'];
    if (fields is! List) return const [];
    return fields
        .whereType<Map>()
        .map((field) => Map<String, dynamic>.from(field))
        .where((field) => {'integer', 'decimal'}.contains(field['type']))
        .toList(growable: false);
  }

  List<Map<String, dynamic>> get _expressionTables => widget.availableFields
      .where(
        (field) =>
            field['type'] == 'table' &&
            field['childDocType'] is Map &&
            field['readPermission'] == null,
      )
      .toList(growable: false);

  List<Map<String, dynamic>> get _expressionFields => widget.availableFields
      .where(
        (field) =>
            field['name'] != _name.text.trim() &&
            field['readPermission'] == null &&
            {'integer', 'decimal', 'boolean'}.contains(field['type']),
      )
      .toList(growable: false);

  Widget _calculationEditor(BuildContext context) {
    final canMultiply =
        _type == 'decimal' &&
        widget.childField &&
        _numericCalculationFields.length >= 2;
    final canSum =
        _type == 'decimal' &&
        !widget.childField &&
        _calculationTables.isNotEmpty;
    final canExpression =
        !widget.customField && {'integer', 'decimal'}.contains(_type);
    final selectedType = switch (_calculationType) {
      'multiply' when canMultiply => 'multiply',
      'sum' when canSum => 'sum',
      'expression' when canExpression => 'expression',
      _ => null,
    };
    return Column(
      children: [
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          key: const ValueKey<String>('calculation-type'),
          initialValue: selectedType,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.ventioText('native.ui.calculation'),
          ),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.no_calculation'),
            ),
            if (canMultiply)
              DropdownMenuItem<String?>(
                value: 'multiply',
                child: VentioText('native.ui.multiply_fields'),
              ),
            if (canSum)
              DropdownMenuItem<String?>(
                value: 'sum',
                child: VentioText('native.ui.sum_child_rows'),
              ),
            if (canExpression)
              DropdownMenuItem<String?>(
                value: 'expression',
                child: VentioText('native.ui.expression_calculation'),
              ),
          ],
          onChanged: (value) => setState(() {
            _calculationType = value;
            if (value == null) {
              _calculationLeft = null;
              _calculationRight = null;
              _calculationRows = null;
              _calculationValue = null;
            } else {
              _defaultValue.clear();
              if (value == 'expression') {
                _expression ??= {'op': 'literal', 'value': '0'};
              }
            }
            _calculationError = null;
          }),
          validator: (value) =>
              value == 'multiply' &&
                      (_calculationLeft == null || _calculationRight == null) ||
                  value == 'sum' &&
                      (_calculationRows == null || _calculationValue == null) ||
                  value == 'expression' && _expression == null
              ? context.ventioText('native.ui.complete_calculation')
              : null,
        ),
        if (selectedType == 'multiply') ...[
          const SizedBox(height: 8),
          for (final pair in [
            ('left', 'native.ui.calculation_left_field', _calculationLeft),
            ('right', 'native.ui.calculation_right_field', _calculationRight),
          ])
            DropdownButtonFormField<String?>(
              key: ValueKey<String>('calculation-${pair.$1}'),
              initialValue:
                  _numericCalculationFields.any(
                    (field) => field['name'] == pair.$3,
                  )
                  ? pair.$3
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.ventioText(pair.$2),
              ),
              items: [
                for (final field in _numericCalculationFields)
                  DropdownMenuItem<String?>(
                    value: field['name'] as String,
                    child: Text(field['name'] as String),
                  ),
              ],
              onChanged: (value) => setState(() {
                if (pair.$1 == 'left') _calculationLeft = value;
                if (pair.$1 == 'right') _calculationRight = value;
              }),
            ),
        ],
        if (selectedType == 'sum') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue:
                _calculationTables.any(
                  (field) => field['name'] == _calculationRows,
                )
                ? _calculationRows
                : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.ventioText('native.ui.calculation_table'),
            ),
            items: [
              for (final field in _calculationTables)
                DropdownMenuItem<String?>(
                  value: field['name'] as String,
                  child: Text(field['name'] as String),
                ),
            ],
            onChanged: (value) => setState(() {
              _calculationRows = value;
              _calculationValue = null;
            }),
          ),
          if (_calculationValues.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue:
                  _calculationValues.any(
                    (field) => field['name'] == _calculationValue,
                  )
                  ? _calculationValue
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.calculation_value'),
              ),
              items: [
                for (final field in _calculationValues)
                  DropdownMenuItem<String?>(
                    value: field['name'] as String,
                    child: Text(field['name'] as String),
                  ),
              ],
              onChanged: (value) => setState(() => _calculationValue = value),
            ),
          ],
        ],
        if (selectedType == 'expression') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey<String>('expression-rounding'),
            initialValue: _calculationRounding,
            decoration: InputDecoration(
              labelText: context.ventioText('native.ui.expression_rounding'),
            ),
            items: const [
              DropdownMenuItem(
                value: 'reject',
                child: VentioText('native.ui.expression_round_exact'),
              ),
              DropdownMenuItem(
                value: 'halfAwayFromZero',
                child: VentioText('native.ui.expression_round_nearest'),
              ),
            ],
            onChanged: (value) => setState(() {
              if (value != null) _calculationRounding = value;
            }),
          ),
          const SizedBox(height: 8),
          _ExpressionNodeEditor(
            node: _expression ?? const {'op': 'literal', 'value': '0'},
            expectedType: _ExpressionValueType.number,
            fields: _expressionFields,
            tables: widget.childField ? const [] : _expressionTables,
            path: 'root',
            onChanged: (node) => setState(() {
              _expression = node;
              _calculationError = null;
            }),
          ),
          if (_calculationError != null) ...[
            const SizedBox(height: 6),
            VentioText(_calculationError!),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add field' : 'Edit field'),
      content: SizedBox(
        width: MediaQuery.sizeOf(context).width < 600 ? null : 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  onChanged: (_) => _nameCustomized = true,
                  readOnly: widget.customField && widget.existing != null,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.field_id'),
                    hintText: widget.customField
                        ? 'custom_serial_number'
                        : 'serialNumber',
                  ),
                  validator: (value) => widget.customField
                      ? builderIdentifierError(
                          value,
                          RegExp(r'^custom_[a-z][A-Za-z0-9_]{0,72}$'),
                          'Use a stable custom ID such as custom_serial_number.',
                        )
                      : builderIdentifierError(
                          value,
                          RegExp(r'^[a-z][A-Za-z0-9_]*$'),
                          'Use lower camel case, such as serialNumber.',
                        ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _label,
                  onChanged: (label) {
                    if (_nameCustomized || widget.existing != null) return;
                    final used = widget.availableFields
                        .map((field) => field['name'])
                        .whereType<String>()
                        .toSet();
                    _name.text = _suggestBuilderIdentifier(
                      label,
                      fallback: 'field',
                      used: used,
                      prefix: widget.customField ? 'custom_' : '',
                    );
                  },
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.label'),
                  ),
                  validator: (value) =>
                      builderRequiredText(value, 'Enter a field label.'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _description,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: context.ventioText(
                      'native.ui.field_description',
                    ),
                  ),
                  validator: (value) => (value?.length ?? 0) > 500
                      ? context.ventioText('native.ui.description_too_long')
                      : null,
                ),
                if (!widget.childField && !widget.customField)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: VentioText('native.ui.read_only'),
                    value: _readOnly,
                    onChanged: (value) =>
                        setState(() => _readOnly = value ?? false),
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.data_type'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'text',
                      child: VentioText('native.ui.text'),
                    ),
                    DropdownMenuItem(
                      value: 'long_text',
                      child: VentioText('native.ui.long_text'),
                    ),
                    if (!widget.childField && !widget.customField)
                      const DropdownMenuItem(
                        value: 'table',
                        child: VentioText('native.ui.child_table'),
                      ),
                    DropdownMenuItem(
                      value: 'integer',
                      child: VentioText('native.ui.whole_number'),
                    ),
                    DropdownMenuItem(
                      value: 'decimal',
                      child: VentioText('native.ui.decimal'),
                    ),
                    DropdownMenuItem(
                      value: 'boolean',
                      child: VentioText('native.ui.yes_no'),
                    ),
                    DropdownMenuItem(
                      value: 'date',
                      child: VentioText('native.ui.date'),
                    ),
                    DropdownMenuItem(
                      value: 'datetime',
                      child: VentioText('native.ui.date_and_time'),
                    ),
                    if (!widget.customField)
                      DropdownMenuItem(
                        value: 'enum',
                        child: VentioText('native.ui.choice_list'),
                      ),
                    if (!widget.customField)
                      DropdownMenuItem(
                        value: 'reference',
                        child: VentioText('native.ui.relationship'),
                      ),
                  ],
                  onChanged: widget.customField && widget.existing != null
                      ? null
                      : (value) => setState(() {
                          if (value == 'long_text' &&
                              _maxLength.text.trim() == '160') {
                            _maxLength.text = '2000';
                          } else if (value == 'text' &&
                              _maxLength.text.trim() == '2000') {
                            _maxLength.text = '160';
                          }
                          if (value == 'decimal' &&
                              _type != 'decimal' &&
                              _precision.text.trim().isEmpty) {
                            _precision.text = '2';
                          }
                          if (value != 'date') _useCurrentDate = false;
                          final nextType = value ?? 'text';
                          if (nextType != 'decimal' &&
                              _calculationType != 'expression') {
                            _calculationType = null;
                            _calculationLeft = null;
                            _calculationRight = null;
                            _calculationRows = null;
                            _calculationValue = null;
                          }
                          if (!{'decimal', 'integer'}.contains(nextType)) {
                            _calculationType = null;
                            _expression = null;
                          }
                          _calculationError = null;
                          _type = nextType;
                        }),
                ),
                if (widget.childField)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.ventioText(
                        'native.ui.child_field_uses_parent_table_access',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (_type == 'table') ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey(
                      'doctype-builder-configure-child-record-type',
                    ),
                    onPressed: _configureChildDocType,
                    icon: const Icon(Icons.table_rows_outlined),
                    label: Text(
                      _childDocType == null
                          ? context.ventioText(
                              'native.ui.configure_child_doctype',
                            )
                          : context.ventioText(
                              'native.ui.edit_child_doctype',
                              params: {'name': _childDocType!['name']},
                            ),
                    ),
                  ),
                ],
                if (_type == 'text' || _type == 'long_text') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _minLength,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.minimum_length'),
                      hintText: context.ventioText('native.ui.optional'),
                    ),
                    validator: (value) => _lengthError(value, minimum: true),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _maxLength,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.maximum_length'),
                    ),
                    validator: (value) => _lengthError(value, minimum: false),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _pattern,
                    maxLength: SafeTextPattern.maxPatternScalars,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.text_pattern'),
                      hintText: '[A-Z]+',
                      helperText: context.ventioText(
                        'native.ui.safe_pattern_syntax_help',
                      ),
                    ),
                    validator: (value) {
                      final raw = value ?? '';
                      if (raw.trim().isEmpty) return null;
                      try {
                        SafeTextPattern.parse(raw);
                        return null;
                      } on FormatException {
                        return context.ventioText(
                          'native.ui.invalid_safe_text_pattern',
                        );
                      }
                    },
                  ),
                ],
                if (_type == 'integer' || _type == 'decimal') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _minValue,
                    keyboardType: _type == 'integer'
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.minimum_value'),
                      hintText: context.ventioText('native.ui.optional'),
                    ),
                    validator: (value) => _boundError(value, minimum: true),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _maxValue,
                    keyboardType: _type == 'integer'
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.maximum_value'),
                      hintText: context.ventioText('native.ui.optional'),
                    ),
                    validator: (value) => _boundError(value, minimum: false),
                  ),
                  if (_type == 'decimal' || _type == 'integer') ...[
                    const SizedBox(height: 8),
                    if (_type == 'decimal')
                      TextFormField(
                        controller: _precision,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: context.ventioText('native.ui.precision'),
                          hintText: '0–9',
                        ),
                        validator: _precisionError,
                      ),
                    if (!widget.customField) _calculationEditor(context),
                  ],
                ],
                if (!widget.customField && _type == 'date')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: VentioText('native.ui.use_current_date'),
                    subtitle: VentioText(
                      'native.ui.current_date_default_created_once',
                    ),
                    value: _useCurrentDate,
                    onChanged: (value) => setState(() {
                      _useCurrentDate = value ?? false;
                      if (_useCurrentDate) _defaultValue.clear();
                    }),
                  ),
                if (!widget.customField &&
                    !['table', 'reference'].contains(_type) &&
                    !_useCurrentDate) ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _defaultValue,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.field_default'),
                      hintText: context.ventioText('native.ui.optional'),
                    ),
                    validator: _defaultError,
                  ),
                ],
                if (_type == 'enum' && !widget.customField) ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _enumValues,
                    minLines: 2,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: context.ventioText('native.ui.choice_values'),
                      hintText: 'new, active, retired',
                      helperText: context.ventioText(
                        'native.ui.separate_stable_values_with_commas',
                      ),
                    ),
                    validator: (value) {
                      final values = (value ?? '')
                          .split(',')
                          .map((item) => item.trim())
                          .where((item) => item.isNotEmpty)
                          .toList();
                      if (values.isEmpty) {
                        return context.ventioText(
                          'native.ui.add_at_least_one_choice',
                        );
                      }
                      if (values.toSet().length != values.length) {
                        return context.ventioText(
                          'native.ui.choice_values_must_be_unique',
                        );
                      }
                      if (values.any(
                        (item) => !builderEnumValue.hasMatch(item),
                      )) {
                        return context.ventioText(
                          'native.ui.use_lowercase_stable_choice_ids',
                        );
                      }
                      return null;
                    },
                  ),
                ],
                if (_type == 'reference' && !widget.customField) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _referenceTo,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.ventioText(
                        'native.ui.related_doctype',
                      ),
                    ),
                    items: [
                      for (final target in widget.relationTargets)
                        DropdownMenuItem(value: target, child: Text(target)),
                    ],
                    onChanged: (value) => setState(() => _referenceTo = value),
                    validator: (value) => value == null
                        ? context.ventioText('native.ui.select_a_doctype')
                        : null,
                  ),
                ],
                const SizedBox(height: 8),
                if (!widget.customField)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const VentioText('native.ui.required_field'),
                    value: _required,
                    onChanged: (value) => setState(() => _required = value),
                  ),
                const SizedBox(height: 8),
                if (!widget.childField && !widget.customField)
                  TextFormField(
                    controller: _readPermission,
                    decoration: InputDecoration(
                      labelText: context.ventioText(
                        'native.ui.read_permission_optional',
                      ),
                      helperText: context.ventioText(
                        'native.ui.adds_a_host_grant_required_to_receive_this_field',
                      ),
                    ),
                    validator: _permissionError,
                  ),
                const SizedBox(height: 8),
                if (!widget.childField && !widget.customField)
                  TextFormField(
                    controller: _writePermission,
                    decoration: InputDecoration(
                      labelText: context.ventioText(
                        'native.ui.write_permission_optional',
                      ),
                      helperText: context.ventioText(
                        'native.ui.adds_a_host_grant_required_to_create_or_change_this_field',
                      ),
                    ),
                    validator: _permissionError,
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const VentioText('native.ui.cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const VentioText('native.ui.save_field'),
        ),
      ],
    );
  }
}

enum _ExpressionValueType { number, boolean }

Map<String, dynamic> _copyExpressionMap(Map source) => {
  for (final entry in source.entries)
    entry.key as String: switch (entry.value) {
      Map value => _copyExpressionMap(value),
      List value => [
        for (final item in value)
          if (item is Map) _copyExpressionMap(item) else item,
      ],
      final value => value,
    },
};

class _ExpressionNodeEditor extends StatelessWidget {
  const _ExpressionNodeEditor({
    super.key,
    required this.node,
    required this.expectedType,
    required this.fields,
    required this.tables,
    required this.path,
    required this.onChanged,
  });

  final Map<String, dynamic> node;
  final _ExpressionValueType expectedType;
  final List<Map<String, dynamic>> fields;
  final List<Map<String, dynamic>> tables;
  final String path;
  final ValueChanged<Map<String, dynamic>> onChanged;

  static const _numericOps = {'add', 'subtract', 'multiply', 'divide'};
  static const _comparisonOps = {
    'equal',
    'notEqual',
    'lessThan',
    'lessThanOrEqual',
    'greaterThan',
    'greaterThanOrEqual',
  };
  static const _booleanOps = {'and', 'or', 'not'};

  String _messageKey(String op) => switch (op) {
    'literal' => 'native.ui.expression_literal',
    'field' => 'native.ui.expression_field',
    'add' => 'native.ui.expression_add',
    'subtract' => 'native.ui.expression_subtract',
    'multiply' => 'native.ui.expression_multiply',
    'divide' => 'native.ui.expression_divide',
    'equal' => 'native.ui.expression_equal',
    'notEqual' => 'native.ui.expression_not_equal',
    'lessThan' => 'native.ui.expression_less_than',
    'lessThanOrEqual' => 'native.ui.expression_less_than_or_equal',
    'greaterThan' => 'native.ui.expression_greater_than',
    'greaterThanOrEqual' => 'native.ui.expression_greater_than_or_equal',
    'and' => 'native.ui.expression_and',
    'or' => 'native.ui.expression_or',
    'not' => 'native.ui.expression_not',
    'if' => 'native.ui.expression_if',
    'sum' => 'native.ui.expression_sum_rows',
    _ => 'native.ui.expression_field',
  };

  Map<String, dynamic> _newNode(String op) => switch (op) {
    'literal' => {'op': op, 'value': '0'},
    'field' => {'op': op, 'name': null},
    'add' || 'subtract' || 'multiply' || 'divide' => {
      'op': op,
      'left': {'op': 'literal', 'value': '0'},
      'right': {'op': 'literal', 'value': '0'},
    },
    'equal' ||
    'notEqual' ||
    'lessThan' ||
    'lessThanOrEqual' ||
    'greaterThan' ||
    'greaterThanOrEqual' => {
      'op': op,
      'left': {'op': 'literal', 'value': '0'},
      'right': {'op': 'literal', 'value': '0'},
    },
    'and' || 'or' => {
      'op': op,
      'values': [
        {'op': 'field', 'name': null},
        {'op': 'field', 'name': null},
      ],
    },
    'not' => {
      'op': op,
      'value': {'op': 'field', 'name': null},
    },
    'if' => {
      'op': op,
      'condition': {'op': 'field', 'name': null},
      'then': {'op': 'literal', 'value': '0'},
      'else': {'op': 'literal', 'value': '0'},
    },
    'sum' => {
      'op': op,
      'rowsField': null,
      'value': {'op': 'literal', 'value': '0'},
    },
    _ => {'op': 'literal', 'value': '0'},
  };

  List<String> get _allowedOps => expectedType == _ExpressionValueType.number
      ? ['literal', 'field', ..._numericOps, 'if', if (tables.isNotEmpty) 'sum']
      : ['field', ..._comparisonOps, ..._booleanOps];

  Widget _child(
    String labelKey,
    Map<String, dynamic> childNode,
    _ExpressionValueType type,
    String childPath, {
    List<Map<String, dynamic>>? childFields,
    List<Map<String, dynamic>>? childTables,
    required ValueChanged<Map<String, dynamic>> onChildChanged,
  }) => Padding(
    padding: const EdgeInsets.only(left: 12, top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VentioText(labelKey),
        _ExpressionNodeEditor(
          key: ValueKey<String>('expression-$childPath'),
          node: childNode,
          expectedType: type,
          fields: childFields ?? fields,
          tables: childTables ?? tables,
          path: childPath,
          onChanged: onChildChanged,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final op = node['op'] is String && _allowedOps.contains(node['op'])
        ? node['op'] as String
        : _allowedOps.first;
    final numericFields = fields
        .where((field) => {'integer', 'decimal'}.contains(field['type']))
        .toList(growable: false);
    final booleanFields = fields
        .where((field) => field['type'] == 'boolean')
        .toList(growable: false);
    final selectableFields = expectedType == _ExpressionValueType.number
        ? numericFields
        : booleanFields;
    final children = <Widget>[];
    if (op == 'literal') {
      children.add(
        TextFormField(
          key: ValueKey<String>('expression-literal-$path'),
          initialValue: node['value']?.toString() ?? '0',
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(
            labelText: context.ventioText('native.ui.expression_literal'),
            helperText: context.ventioText('native.ui.expression_literal_help'),
          ),
          onChanged: (value) => onChanged({...node, 'value': value}),
          validator: (value) => _canonicalLiteral(value ?? '')
              ? null
              : context.ventioText('native.ui.invalid_expression_literal'),
        ),
      );
    } else if (op == 'field') {
      final selected =
          selectableFields.any((field) => field['name'] == node['name'])
          ? node['name'] as String
          : null;
      children.add(
        DropdownButtonFormField<String?>(
          key: ValueKey<String>('expression-field-$path'),
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.ventioText('native.ui.expression_field'),
          ),
          items: [
            for (final field in selectableFields)
              DropdownMenuItem<String?>(
                value: field['name'] as String,
                child: Text(field['name'] as String),
              ),
          ],
          onChanged: (value) => onChanged({...node, 'name': value}),
          validator: (value) => value == null
              ? context.ventioText('native.ui.expression_field_required')
              : null,
        ),
      );
    } else if (_numericOps.contains(op) || _comparisonOps.contains(op)) {
      for (final side in ['left', 'right']) {
        final child = node[side] is Map
            ? Map<String, dynamic>.from(node[side] as Map)
            : {'op': 'literal', 'value': '0'};
        children.add(
          _child(
            side == 'left'
                ? 'native.ui.expression_left_operand'
                : 'native.ui.expression_right_operand',
            child,
            _ExpressionValueType.number,
            '$path.$side',
            onChildChanged: (value) => onChanged({...node, side: value}),
          ),
        );
      }
    } else if (op == 'and' || op == 'or') {
      final rawValues = node['values'];
      final values = rawValues is List
          ? rawValues
                .whereType<Map>()
                .map((value) => Map<String, dynamic>.from(value))
                .toList(growable: true)
          : <Map<String, dynamic>>[
              {'op': 'field', 'name': null},
              {'op': 'field', 'name': null},
            ];
      while (values.length < 2) {
        values.add({'op': 'field', 'name': null});
      }
      for (var index = 0; index < values.length; index++) {
        final childIndex = index;
        children.add(
          _child(
            'native.ui.expression_boolean_operand',
            values[index],
            _ExpressionValueType.boolean,
            '$path.values.$index',
            childFields: fields,
            childTables: const [],
            onChildChanged: (value) {
              values[childIndex] = value;
              onChanged({...node, 'values': values});
            },
          ),
        );
        if (values.length > 2) {
          children.add(
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: context.ventioText('native.ui.expression_remove_term'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () {
                  values.removeAt(childIndex);
                  onChanged({...node, 'values': values});
                },
              ),
            ),
          );
        }
      }
      if (values.length < 16) {
        children.add(
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => onChanged({
                ...node,
                'values': [
                  ...values,
                  {'op': 'field', 'name': null},
                ],
              }),
              icon: const Icon(Icons.add),
              label: const VentioText('native.ui.expression_add_term'),
            ),
          ),
        );
      }
    } else if (op == 'not') {
      final child = node['value'] is Map
          ? Map<String, dynamic>.from(node['value'] as Map)
          : {'op': 'field', 'name': null};
      children.add(
        _child(
          'native.ui.expression_boolean_operand',
          child,
          _ExpressionValueType.boolean,
          '$path.value',
          childFields: fields,
          childTables: const [],
          onChildChanged: (value) => onChanged({...node, 'value': value}),
        ),
      );
    } else if (op == 'if') {
      for (final entry in [
        ('condition', _ExpressionValueType.boolean),
        ('then', _ExpressionValueType.number),
        ('else', _ExpressionValueType.number),
      ]) {
        final key = entry.$1;
        final type = entry.$2;
        final child = node[key] is Map
            ? Map<String, dynamic>.from(node[key] as Map)
            : type == _ExpressionValueType.boolean
            ? {'op': 'field', 'name': null}
            : {'op': 'literal', 'value': '0'};
        children.add(
          _child(
            'native.ui.expression_$key',
            child,
            type,
            '$path.$key',
            childFields: type == _ExpressionValueType.boolean
                ? fields
                : numericFields,
            childTables: type == _ExpressionValueType.boolean
                ? const []
                : tables,
            onChildChanged: (value) => onChanged({...node, key: value}),
          ),
        );
      }
    } else if (op == 'sum') {
      final selectedTable = tables.where(
        (field) => field['name'] == node['rowsField'],
      );
      final currentTable = selectedTable.isEmpty ? null : selectedTable.first;
      final childType = currentTable?['childDocType'];
      final rawChildFields = childType is Map ? childType['fields'] : null;
      final childFields = rawChildFields is List
          ? rawChildFields
                .whereType<Map>()
                .map((field) => Map<String, dynamic>.from(field))
                .where((field) => field['readPermission'] == null)
                .toList(growable: false)
          : const <Map<String, dynamic>>[];
      children.add(
        DropdownButtonFormField<String?>(
          key: ValueKey<String>('expression-table-$path'),
          initialValue: currentTable?['name'] as String?,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.ventioText('native.ui.expression_table'),
          ),
          items: [
            for (final table in tables)
              DropdownMenuItem<String?>(
                value: table['name'] as String,
                child: Text(table['name'] as String),
              ),
          ],
          onChanged: (value) => onChanged({
            ...node,
            'rowsField': value,
            'value': {'op': 'literal', 'value': '0'},
          }),
          validator: (value) => value == null
              ? context.ventioText('native.ui.expression_table_required')
              : null,
        ),
      );
      final child = node['value'] is Map
          ? Map<String, dynamic>.from(node['value'] as Map)
          : {'op': 'literal', 'value': '0'};
      children.add(
        _child(
          'native.ui.expression_sum_value',
          child,
          _ExpressionValueType.number,
          '$path.value',
          childFields: childFields,
          childTables: const [],
          onChildChanged: (value) => onChanged({...node, 'value': value}),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(top: 6),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey<String>('expression-op-$path'),
              initialValue: op,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.expression_operator'),
              ),
              items: [
                for (final option in _allowedOps)
                  DropdownMenuItem<String>(
                    value: option,
                    child: VentioText(_messageKey(option)),
                  ),
              ],
              onChanged: (value) {
                if (value != null) onChanged(_newNode(value));
              },
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

bool _canonicalLiteral(String value) =>
    RegExp(r'^-?(0|[1-9][0-9]{0,29})(\.[0-9]{1,18})?$').hasMatch(value);

class _ChildDocTypeEditorDialog extends StatefulWidget {
  const _ChildDocTypeEditorDialog({
    required this.moduleId,
    required this.parentDocTypeName,
    required this.relationTargets,
    required this.draftOnlyFieldRename,
    this.existing,
  });

  final String moduleId;
  final String parentDocTypeName;
  final List<String> relationTargets;
  final bool draftOnlyFieldRename;
  final Map<String, dynamic>? existing;

  @override
  State<_ChildDocTypeEditorDialog> createState() =>
      _ChildDocTypeEditorDialogState();
}

class _ChildDocTypeEditorDialogState extends State<_ChildDocTypeEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _label;
  bool _nameCustomized = false;
  final List<Map<String, dynamic>> _fields = [];
  final Set<String> _initialFieldNames = {};
  final Map<String, String> _draftFieldRenames = {};
  final Set<String> _removedFieldNames = {};

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameCustomized = existing != null;
    _name = TextEditingController(text: existing?['name'] as String? ?? '');
    _label = TextEditingController(text: existing?['label'] as String? ?? '');
    final rawFields = existing?['fields'];
    if (rawFields is List) {
      _fields.addAll(rawFields.map((field) => _copyJsonMap(field as Map)));
      _initialFieldNames.addAll(
        _fields.map((field) => field['name']).whereType<String>(),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _label.dispose();
    super.dispose();
  }

  void _removeField(Map<String, dynamic> field) {
    final name = field['name']! as String;
    setState(() {
      _fields.remove(field);
      _removedFieldNames.add(name);
      _draftFieldRenames.removeWhere((_, currentName) => currentName == name);
    });
  }

  Future<void> _editField([Map<String, dynamic>? existing]) async {
    final childName = _name.text.trim();
    if (!RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(childName)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: VentioText('native.ui.enter_child_doctype_name_first'),
        ),
      );
      return;
    }
    if (existing == null && _fields.length >= 50) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: VentioText('native.ui.child_doctype_field_limit')),
      );
      return;
    }
    final result = await showDialog<_FieldEditorResult>(
      context: context,
      builder: (context) => _FieldEditorDialog(
        moduleId: widget.moduleId,
        docTypeName: childName,
        relationTargets: widget.relationTargets,
        availableFields: _fields
            .map((field) => Map<String, dynamic>.from(field))
            .toList(),
        childField: true,
        draftOnlyFieldRename: widget.draftOnlyFieldRename,
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;
    final field = result.field;
    final nestedRenames = widget.draftOnlyFieldRename
        ? result.childFieldRenames
        : const <String, String>{};
    field
      ..remove('readPermission')
      ..remove('writePermission');
    if ((field['calculation'] as Map?)?['type'] != 'expression') {
      field.remove('readOnly');
    }
    try {
      FieldDefinition.fromJson(field, childField: true);
      final duplicate = _fields.any(
        (item) =>
            !identical(item, existing) &&
            (item['name'] as String).toLowerCase() ==
                (field['name'] as String).toLowerCase(),
      );
      if (duplicate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: VentioText('native.ui.child_field_ids_unique')),
        );
        return;
      }
      final oldName = existing?['name'] as String?;
      final nextName = field['name']! as String;
      setState(() {
        if (existing == null) {
          _fields.add(field);
          if (nestedRenames.isNotEmpty) {
            _renameCalculationReferences(
              _fields,
              childTableFieldName: nextName,
              childRenames: nestedRenames,
              candidateField: field,
            );
          }
        } else {
          final index = _fields.indexOf(existing);
          if (index >= 0) {
            if (widget.draftOnlyFieldRename &&
                oldName != null &&
                oldName != nextName) {
              final rename = <String, String>{oldName: nextName};
              _renameCalculationReferences(
                _fields,
                scopeRenames: rename,
                candidateField: field,
              );
              final previous = Map<String, String>.of(_draftFieldRenames);
              final originalName =
                  previous.entries
                      .where((entry) => entry.value == oldName)
                      .map((entry) => entry.key)
                      .firstOrNull ??
                  (_initialFieldNames.contains(oldName) ? oldName : null);
              if (originalName != null) {
                if (originalName == nextName) {
                  _draftFieldRenames.remove(originalName);
                } else {
                  _draftFieldRenames[originalName] = nextName;
                }
              }
            }
            if (nestedRenames.isNotEmpty) {
              _renameCalculationReferences(
                _fields,
                childTableFieldName: nextName,
                childRenames: nestedRenames,
                candidateField: field,
              );
            }
            _fields[index] = field;
          }
        }
      });
    } on ContractError catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: VentioText(
            error.code == 'INVALID_CALCULATION'
                ? 'native.ui.invalid_calculation_expression'
                : 'native.ui.invalid_child_field_schema',
          ),
        ),
      );
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_fields.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: VentioText('native.ui.add_child_doctype_field')),
      );
      return;
    }
    final name = _name.text.trim();
    final namespace =
        '${builderMessageNamespace(widget.moduleId)}.'
        '${widget.parentDocTypeName.toLowerCase()}.child.${name.toLowerCase()}';
    final child = <String, dynamic>{
      'name': name,
      'label': _label.text.trim(),
      'labelKey': '$namespace.label',
      'fields': List<Map<String, dynamic>>.of(_fields),
    };
    try {
      ChildDocTypeDefinition.fromJson(child);
    } on ContractError catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: VentioText(
            error.code == 'INVALID_CALCULATION'
                ? 'native.ui.invalid_calculation_expression'
                : 'native.ui.invalid_child_doctype',
          ),
        ),
      );
      return;
    }
    Navigator.pop(
      context,
      _ChildDocTypeEditorResult(
        definition: child,
        fieldRenames: widget.draftOnlyFieldRename
            ? Map<String, String>.unmodifiable(_draftFieldRenames)
            : const {},
        removedFieldNames: widget.draftOnlyFieldRename
            ? Set<String>.unmodifiable(_removedFieldNames)
            : const {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.child_doctype'),
    content: SizedBox(
      width: MediaQuery.sizeOf(context).width < 600 ? null : 560,
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          children: [
            TextFormField(
              controller: _name,
              onChanged: (_) => _nameCustomized = true,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.child_doctype_id'),
              ),
              validator: (value) {
                final raw = value?.trim() ?? '';
                if (!RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(raw)) {
                  return context.ventioText(
                    'native.ui.invalid_child_doctype_id',
                  );
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _label,
              onChanged: (value) {
                if (_nameCustomized || widget.existing != null) return;
                final slug = _suggestBuilderIdentifier(
                  value,
                  fallback: 'child_record',
                );
                _name.text = slug
                    .split('_')
                    .map(
                      (word) => word.isEmpty
                          ? ''
                          : word[0].toUpperCase() + word.substring(1),
                    )
                    .join();
              },
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.child_doctype_label'),
              ),
              validator: (value) => (value?.trim().isNotEmpty ?? false)
                  ? null
                  : context.ventioText('native.ui.enter_child_doctype_label'),
            ),
            const SizedBox(height: 12),
            Text(
              context.ventioText(
                'native.ui.child_fields_inherit_parent_table_access',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final field in _fields)
              ListTile(
                title: Text(field['label'] as String),
                subtitle: Text(
                  '${field['name']} · ${field['type']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'edit') _editField(field);
                    if (action == 'remove') {
                      _removeField(field);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: VentioText('native.ui.edit_field'),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      child: VentioText('native.ui.remove_field'),
                    ),
                  ],
                ),
              ),
            OutlinedButton.icon(
              onPressed: () => _editField(),
              icon: const Icon(Icons.add),
              label: const VentioText('native.ui.add_child_field'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.save_child_doctype'),
      ),
    ],
  );
}

class _CrossFieldValidationEditorDialog extends StatefulWidget {
  const _CrossFieldValidationEditorDialog({
    required this.fields,
    this.existing,
  });

  final List<Map<String, dynamic>> fields;
  final Map<String, dynamic>? existing;

  @override
  State<_CrossFieldValidationEditorDialog> createState() =>
      _CrossFieldValidationEditorDialogState();
}

class _CrossFieldValidationEditorDialogState
    extends State<_CrossFieldValidationEditorDialog> {
  late String? _field;
  late String? _otherField;
  late String _operator;

  List<Map<String, dynamic>> get _scalarFields => widget.fields
      .where((field) => field['type'] != 'table')
      .toList(growable: false);

  String? get _fieldType =>
      _scalarFields
              .where((field) => field['name'] == _field)
              .firstOrNull?['type']
          as String?;

  List<String> get _otherFieldNames => _scalarFields
      .where((field) => field['type'] == _fieldType && field['name'] != _field)
      .map((field) => field['name']! as String)
      .toList(growable: false);

  List<String> get _operators {
    const equality = ['equals', 'notEquals'];
    final type = _fieldType;
    if (type == 'integer' ||
        type == 'decimal' ||
        type == 'date' ||
        type == 'datetime') {
      return [
        ...equality,
        'greaterThan',
        'greaterThanOrEqual',
        'lessThan',
        'lessThanOrEqual',
      ];
    }
    return equality;
  }

  @override
  void initState() {
    super.initState();
    final available = _scalarFields;
    final previousField = widget.existing?['field'] as String?;
    final fieldsWithCompatiblePeers = available
        .where(
          (field) => available.any(
            (candidate) =>
                candidate['type'] == field['type'] &&
                candidate['name'] != field['name'],
          ),
        )
        .toList(growable: false);
    _field =
        fieldsWithCompatiblePeers.any((field) => field['name'] == previousField)
        ? previousField
        : fieldsWithCompatiblePeers.firstOrNull?['name'] as String?;
    final otherFields = _otherFieldNames;
    final previousOther = widget.existing?['otherField'] as String?;
    _otherField = otherFields.contains(previousOther)
        ? previousOther
        : otherFields.firstOrNull;
    final previousOperator = widget.existing?['operator'] as String?;
    _operator = _operators.contains(previousOperator)
        ? previousOperator!
        : _operators.first;
  }

  void _changeField(String? value) {
    if (value == null) return;
    setState(() {
      _field = value;
      if (!_otherFieldNames.contains(_otherField)) {
        _otherField = _otherFieldNames.firstOrNull;
      }
      if (!_operators.contains(_operator)) _operator = _operators.first;
    });
  }

  void _submit() {
    final otherFields = _otherFieldNames;
    if (_field == null ||
        _otherField == null ||
        !otherFields.contains(_otherField)) {
      return;
    }
    Navigator.pop(context, {
      'field': _field,
      'operator': _operator,
      'otherField': _otherField,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.edit_cross_field_rule'),
    content: SizedBox(
      width: 460,
      child: _scalarFields.length < 2 || _otherFieldNames.isEmpty
          ? const VentioText(
              'native.ui.cross_field_rule_needs_compatible_fields',
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _field,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.validation_field'),
                  ),
                  items: [
                    for (final field in _scalarFields)
                      DropdownMenuItem(
                        value: field['name'] as String,
                        child: Text(field['name'] as String),
                      ),
                  ],
                  onChanged: _changeField,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _operator,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.validation_rule'),
                  ),
                  items: [
                    for (final operator in _operators)
                      DropdownMenuItem(value: operator, child: Text(operator)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _operator = value);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _otherField,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.compared_field'),
                  ),
                  items: [
                    for (final name in _otherFieldNames)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (value) => setState(() => _otherField = value),
                ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _otherFieldNames.isEmpty ? null : _submit,
        child: const VentioText('native.ui.save'),
      ),
    ],
  );
}

class DynamicDocTypePage extends StatefulWidget {
  const DynamicDocTypePage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.metadata,
    required this.scope,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.previewOnly = false,
    this.previewValues,
    this.previewReferenceLoader,
    this.attachmentServiceFactory,
    super.key,
  });
  final LocalRecordAttachmentServiceFactory? attachmentServiceFactory;

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final Map<String, dynamic> metadata;
  final RecordScope scope;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final bool previewOnly;
  final Map<String, dynamic>? previewValues;
  final Future<List<LocalExtensionRecord>> Function(String docType)?
  previewReferenceLoader;

  @override
  State<DynamicDocTypePage> createState() => _DynamicDocTypePageState();
}

const _localRecordPageSize = 50;

class _DynamicDocTypePageState extends State<DynamicDocTypePage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  final _searchController = TextEditingController();
  final _filterController = TextEditingController();
  final _pageScrollController = ScrollController();
  List<LocalExtensionRecord> _records = const [];
  bool _loading = false;
  String? _error;
  String? _filterField;
  String? _sortField;
  bool _ascending = true;
  int _loadGeneration = 0;
  int _hostOffset = 0;
  String? _hostCursor;
  bool _hostHasMore = false;
  bool _hostQuerySucceeded = false;
  bool _hostAccessDenied = false;
  String? _hostAccessDenialCode;
  String? _hostWarning;
  Set<String>? _hostReadableFields;
  Set<String>? _hostWritableFields;
  Set<String>? _hostCreatableFields;
  Set<String> _localReadableFields = const {};
  String? _localAuthorizationRevision;
  bool _localSortInitialized = false;
  int _localPageIndex = 0;
  bool _localHasNextPage = false;

  // Route builders can run again when the desktop window regains focus.
  // Keep definition identity stable for equivalent metadata so the record
  // grid does not invalidate its projection and clear active field masks,
  // selection, sorting, or editors on an ordinary rebuild. Compare the
  // complete metadata, not just the schema version: real changes must
  // still produce a new definition and trigger the existing security checks.
  String? _definitionFingerprint;
  DocTypeDefinition? _cachedDefinition;

  DocTypeDefinition get _definition {
    final fingerprint = canonicalJson(widget.metadata);
    final cached = _cachedDefinition;
    if (cached != null && _definitionFingerprint == fingerprint) {
      return cached;
    }
    final definition = DocTypeDefinition.fromJson(widget.metadata);
    _cachedDefinition = definition;
    _definitionFingerprint = fingerprint;
    return definition;
  }

  RecordScope get _recordScope {
    final profile = widget.hostProfile;
    return profile == null
        ? widget.scope
        : RecordScope(
            organizationId: profile.tenantId,
            companyId: profile.companyId,
            branchId: profile.branchId,
          );
  }

  @override
  void initState() {
    super.initState();
    if (widget.hostProfile == null && !widget.previewOnly) {
      // Local field rights are resolved by the trusted record service below;
      // static metadata must not seed an optimistic local sort choice.
      _sortField = null;
    } else {
      final defaultSortFields = _definition.fields
          .where((field) => field.readPermission == null)
          .toList(growable: false);
      _sortField = defaultSortFields.isEmpty
          ? null
          : defaultSortFields.first.name;
    }
    if (!widget.previewOnly &&
        widget.hostProfile != null &&
        _definition.operations.contains('read')) {
      _loadRecords();
    } else if (widget.previewOnly) {
      _records = [
        LocalExtensionRecord(
          recordId: 'preview-sample',
          moduleId: widget.moduleId,
          docTypeName: _definition.name,
          scope: widget.scope,
          schemaVersion: _definition.schemaVersion,
          revision: 0,
          values: Map<String, dynamic>.of(widget.previewValues ?? const {}),
          updatedAtUtc: DateTime.utc(2000),
        ),
      ];
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _filterController.dispose();
    _pageScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadRecords({bool resetLocalPage = false}) async {
    if (!_definition.operations.contains('read')) return;
    final profile = widget.hostProfile;
    final localList = profile == null;
    if (resetLocalPage && localList) {
      _localPageIndex = 0;
      if (_pageScrollController.hasClients) _pageScrollController.jumpTo(0);
    }
    final generation = ++_loadGeneration;
    _hostOffset = 0;
    _hostCursor = null;
    _hostHasMore = false;
    setState(() {
      _loading = true;
      _error = null;
      _hostWarning = null;
      _hostQuerySucceeded = false;
      if (localList) _localHasNextPage = false;
    });
    try {
      _hostAccessDenialCode =
          profile != null && profile.actorId != null && profile.deviceId != null
          ? await widget.store.hostRecordReadDenialCode(
              profile: profile,
              moduleId: widget.moduleId,
            )
          : null;
      _hostAccessDenied = _hostAccessDenialCode != null;
      final cachedFieldPermissions = profile == null
          ? null
          : await widget.store.getHostFieldPermissions(
              profile: profile,
              moduleId: widget.moduleId,
              docTypeName: _definition.name,
            );
      _hostReadableFields = cachedFieldPermissions?.readableFields;
      _hostWritableFields = cachedFieldPermissions?.writableFields;
      _hostCreatableFields = cachedFieldPermissions?.creatableFields;
      if (widget.queue != null) {
        await reconcileQueuedRecords(widget.store, widget.queue!);
      }
      try {
        await _queryHostRecords(offset: 0, generation: generation);
      } catch (error) {
        _hostWarning = error.toString();
        await _rememberHostRecordReadDenial(error, generation: generation);
      }
      if (localList) {
        final localReadableFields = await _applications.listReadableLocalFields(
          moduleId: widget.moduleId,
          docTypeName: _definition.name,
        );
        if (!mounted || generation != _loadGeneration) return;
        final authorizationRevision = _localAuthorizationRevisionFor(
          localReadableFields,
        );
        final authorizationChanged =
            authorizationRevision != _localAuthorizationRevision;
        String? nextFilterField = _filterField;
        String? nextSortField = _sortField;
        if (nextFilterField != null &&
            !localReadableFields.contains(nextFilterField)) {
          nextFilterField = null;
        }
        if (nextSortField != null &&
            !localReadableFields.contains(nextSortField)) {
          nextSortField = null;
        }
        if (!_localSortInitialized) {
          for (final field in _definition.fields) {
            if (localReadableFields.contains(field.name)) {
              nextSortField = field.name;
              break;
            }
          }
        }
        final selectorChanged =
            nextFilterField != _filterField || nextSortField != _sortField;
        final resetForAuthorizationChange =
            authorizationChanged && _localPageIndex > 0;
        setState(() {
          _localReadableFields = localReadableFields;
          _localAuthorizationRevision = authorizationRevision;
          _localSortInitialized = true;
          _filterField = nextFilterField;
          _sortField = nextSortField;
          if (resetForAuthorizationChange || selectorChanged) {
            _localPageIndex = 0;
          }
        });
        if (resetForAuthorizationChange || selectorChanged) {
          if (_pageScrollController.hasClients) {
            _pageScrollController.jumpTo(0);
          }
        }
      }
      var requestedPage = _localPageIndex;
      List<LocalExtensionRecord> records;
      while (true) {
        records = await _applications.listRecords(
          moduleId: widget.moduleId,
          docTypeName: _definition.name,
          scope: _recordScope,
          search: _searchController.text,
          filterField: _filterField,
          filterContains: _filterController.text,
          sortField: _sortField,
          ascending: _ascending,
          offset: localList ? requestedPage * _localRecordPageSize : 0,
          limit: localList ? _localRecordPageSize + 1 : 1000,
          readableFields: _hostReadableFields,
        );
        if (!localList || records.isNotEmpty || requestedPage == 0) break;
        requestedPage--;
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _localPageIndex = requestedPage;
        _localHasNextPage =
            localList &&
            !_hostAccessDenied &&
            records.length > _localRecordPageSize;
        _records = _hostAccessDenied
            ? const []
            : localList
            ? records.take(_localRecordPageSize).toList(growable: false)
            : records;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (localList) {
          _localReadableFields = const {};
          _localAuthorizationRevision = null;
          _filterField = null;
          _sortField = null;
          _localSortInitialized = true;
        }
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadMoreHostRecords() async {
    if (_loading || !_hostHasMore) return;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _hostWarning = null;
    });
    try {
      await _queryHostRecords(
        cursor: _hostCursor,
        offset: _hostCursor == null ? _hostOffset : 0,
        generation: generation,
      );
      final records = await _applications.listRecords(
        moduleId: widget.moduleId,
        docTypeName: _definition.name,
        scope: _recordScope,
        search: _searchController.text,
        filterField: _filterField,
        filterContains: _filterController.text,
        sortField: _sortField,
        ascending: _ascending,
        limit: 1000,
        readableFields: _hostReadableFields,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _records = records;
        _loading = false;
      });
    } catch (error) {
      await _rememberHostRecordReadDenial(error, generation: generation);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (_hostAccessDenied) _records = const [];
        _loading = false;
        _hostWarning = error.toString();
      });
    }
  }

  Future<void> _rememberHostRecordReadDenial(
    Object error, {
    required int generation,
  }) async {
    if (!mounted ||
        generation != _loadGeneration ||
        !builderIsHostRecordReadDenial(error)) {
      return;
    }
    _hostAccessDenied = true;
    final reasonCode = (error as HostPackageTransportException).code;
    _hostAccessDenialCode = RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(reasonCode)
        ? reasonCode
        : 'HOST_ACCESS_DENIED';
    final profile = widget.hostProfile;
    if (profile == null ||
        profile.actorId == null ||
        profile.deviceId == null) {
      return;
    }
    try {
      await widget.store.markHostRecordReadDenied(
        profile: profile,
        moduleId: widget.moduleId,
        reasonCode: _hostAccessDenialCode!,
      );
    } catch (storageError) {
      _hostWarning =
          '${error.toString()} (the local denial marker could not be saved: $storageError)';
    }
  }

  Future<void> _queryHostRecords({
    int offset = 0,
    String? cursor,
    required int generation,
  }) async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final version = widget.moduleVersion;
    if (widget.previewOnly || profile == null) {
      return;
    }
    if (vault == null || version == null) {
      throw const HostPackageTransportException(
        'HOST_CONFIGURATION_INCOMPLETE',
      );
    }
    final client =
        widget.hostPackageClientFactory?.call(
          endpoint: Uri.parse(profile.endpoint),
          credentials: vault,
        ) ??
        HostExtensionPackageClient(
          endpoint: Uri.parse(profile.endpoint),
          credentials: vault,
        );
    final localBundle = await _applications.readInstalledBundle(
      widget.moduleId,
    );
    final localDigest = sha256
        .convert(utf8.encode(canonicalJson(localBundle.toJson())))
        .toString();
    final page = await client.queryRecords(
      companyId: profile.companyId,
      branchId: profile.branchId,
      moduleId: widget.moduleId,
      version: version,
      docType: _definition.name,
      search: _searchController.text,
      filterField: _filterField,
      filterContains: _filterController.text,
      sortField: _sortField,
      descending: !_ascending,
      cursor: cursor,
      offset: offset,
      limit: 50,
    );
    if (page.packageSha256 != localDigest) {
      throw const HostPackageTransportException(
        'LOCAL_PACKAGE_DIFFERS_FROM_HOST_APPROVED_RELEASE',
      );
    }
    if (_definition.fields.any(
          (field) =>
              field.readPermission != null || field.writePermission != null,
        ) &&
        (page.readableFields == null ||
            page.writableFields == null ||
            page.creatableFields == null)) {
      throw const HostPackageTransportException(
        'HOST_FIELD_PERMISSIONS_MISSING',
      );
    }
    _hostReadableFields = page.readableFields;
    _hostWritableFields = page.writableFields;
    _hostCreatableFields = page.creatableFields;
    final readableFields = page.readableFields;
    if (_filterField != null &&
        readableFields != null &&
        !readableFields.contains(_filterField)) {
      _filterField = null;
    }
    if (_sortField != null &&
        readableFields != null &&
        !readableFields.contains(_sortField)) {
      _sortField = readableFields.isEmpty
          ? null
          : (_definition.fields
                .where((field) => readableFields.contains(field.name))
                .toList(growable: false)
                .first
                .name);
    }
    if (readableFields != null && page.writableFields != null) {
      final creatableFields = page.creatableFields;
      if (creatableFields == null) {
        throw const HostPackageTransportException(
          'HOST_FIELD_PERMISSIONS_MISSING',
        );
      }
      await widget.store.applyHostFieldPermissions(
        moduleId: widget.moduleId,
        docTypeName: _definition.name,
        scope: _recordScope,
        readableFields: readableFields,
        writableFields: page.writableFields!,
        creatableFields: creatableFields,
        profile: profile,
      );
    }
    for (final record in page.records) {
      if (!mounted || generation != _loadGeneration) return;
      await widget.store.applyHostRecord(
        moduleId: widget.moduleId,
        docTypeName: _definition.name,
        scope: _recordScope,
        recordId: record.recordId,
        revision: record.revision,
        values: record.values,
        updatedAtUtc: DateTime.parse(record.updatedAtUtc),
        readableFields: page.readableFields,
        writableFields: page.writableFields,
        creatableFields: page.creatableFields,
      );
    }
    if (!mounted || generation != _loadGeneration) return;
    if (profile.actorId != null && profile.deviceId != null) {
      await widget.store.clearHostRecordReadDenial(
        profile: profile,
        moduleId: widget.moduleId,
      );
    }
    _hostAccessDenied = false;
    _hostAccessDenialCode = null;
    _hostWarning = null;
    _hostHasMore = page.hasMore;
    _hostOffset = offset + page.records.length;
    _hostCursor = page.nextCursor;
    _hostQuerySucceeded = true;
  }

  Future<void> _syncPendingCommands() async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final queue = widget.queue;
    if (profile == null || vault == null || queue == null) return;
    try {
      final client =
          widget.hostPackageClientFactory?.call(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          ) ??
          HostExtensionPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          );
      final identity = await builderRequireHostSyncIdentity(client, profile);
      final count = await HostSyncService(
        queue: queue,
        identity: identity,
        transport: HttpHostCommandTransport(
          endpoint: Uri.parse(profile.endpoint),
          credentials: vault,
        ),
      ).syncPending();
      await reconcileQueuedRecords(widget.store, queue);
      await _loadRecords();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: VentioText(
              'native.ui.host_resolved_commands',
              params: {'count': count},
            ),
          ),
        );
      }
    } catch (error) {
      await reconcileQueuedRecords(widget.store, queue);
      final failure = await builderRecordHostSyncFailure(error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.ventioText(
                'native.ui.sync_failed_message',
                params: {
                  'code': failure.code,
                  'correlationId': failure.correlationId,
                },
              ),
            ),
          ),
        );
      }
      await _loadRecords();
    }
  }

  List<LocalExtensionRecord> get _visibleRecords => _records;

  String _localAuthorizationRevisionFor(Set<String> readableFields) {
    final session = widget.store.authenticatedLocalSession;
    final permissions = session?.permissions.toList() ?? <String>[];
    permissions.sort();
    final fields = readableFields.toList()..sort();
    return jsonEncode([
      session?.workspaceId,
      session?.userId,
      permissions,
      fields,
    ]);
  }

  bool _canReadField(FieldDefinition field) =>
      widget.hostProfile == null && !widget.previewOnly
      ? _localReadableFields.contains(field.name)
      : _hostReadableFields?.contains(field.name) ??
            field.readPermission == null;

  List<FieldDefinition> get _readableFields =>
      _definition.fields.where(_canReadField).toList(growable: false);

  bool _canCreateField(FieldDefinition field) =>
      _hostCreatableFields?.contains(field.name) ??
      (field.writePermission == null && field.readPermission == null);

  Future<void> _openForm([LocalExtensionRecord? record]) async {
    if (widget.previewOnly) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => DynamicRecordFormPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: _definition,
            scope: _recordScope,
            readableFields: _hostReadableFields,
            writableFields: _hostWritableFields,
            creatableFields: _hostCreatableFields,
            previewOnly: true,
            initialValues: record?.values ?? widget.previewValues,
            referenceLoader: widget.previewReferenceLoader,
          ),
        ),
      );
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: _applications,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: _definition,
          scope: _recordScope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          record: record,
          readableFields: _hostReadableFields,
          writableFields: _hostWritableFields,
          creatableFields: _hostCreatableFields,
        ),
      ),
    );
    if (changed == true) {
      await _loadRecords(resetLocalPage: record == null);
    }
  }

  Future<void> _openDetails(LocalExtensionRecord record) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordDetailsPage(
          store: widget.store,
          applicationService: _applications,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: _definition,
          scope: _recordScope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: _hostReadableFields,
          writableFields: _hostWritableFields,
          creatableFields: _hostCreatableFields,
          attachmentServiceFactory: widget.attachmentServiceFactory,
          record: record,
        ),
      ),
    );
    if (changed == true) await _loadRecords();
  }

  Future<void> _showLocalPreviousPage() async {
    if (widget.hostProfile != null || _loading || _localPageIndex == 0) return;
    setState(() => _localPageIndex--);
    if (_pageScrollController.hasClients) _pageScrollController.jumpTo(0);
    await _loadRecords();
  }

  Future<void> _showLocalNextPage() async {
    if (widget.hostProfile != null || _loading || !_localHasNextPage) return;
    setState(() => _localPageIndex++);
    if (_pageScrollController.hasClients) _pageScrollController.jumpTo(0);
    await _loadRecords();
  }

  @override
  Widget build(BuildContext context) {
    if (_definition.pageLayout != null && widget.hostProfile == null) {
      return PageLayoutRenderer(
        store: widget.store,
        applicationService: _applications,
        moduleId: widget.moduleId,
        definition: _definition,
        scope: widget.scope,
        previewOnly: widget.previewOnly,
        previewValues: widget.previewValues,
      );
    }
    if (widget.hostProfile == null && !widget.previewOnly) {
      return DynamicRecordGridPage(
        store: widget.store,
        applicationService: _applications,
        moduleId: widget.moduleId,
        definition: _definition,
        scope: widget.scope,
        attachmentServiceFactory: widget.attachmentServiceFactory,
      );
    }
    final metadata = widget.metadata;
    final title = context.extensionMetadataText(
      _definition.pageTitleKey,
      _definition.pageTitle,
    );
    final canRead = _definition.operations.contains('read');
    final canCreate =
        _definition.operations.contains('create') &&
        _definition.fields
            .where((field) => field.required && field.calculation == null)
            .every(_canCreateField);
    final readableFields = _readableFields;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget.hostProfile != null)
            IconButton(
              tooltip: context.ventioText(
                'native.ui.sync_pending_commands_with_host',
              ),
              onPressed:
                  widget.credentialVault == null ||
                      widget.queue == null ||
                      _loading
                  ? null
                  : _syncPendingCommands,
              icon: const Icon(Icons.sync),
            ),
          IconButton(
            tooltip: context.ventioText('native.ui.refresh_records'),
            onPressed: _loading ? null : _loadRecords,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: widget.previewOnly || canCreate
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: Icon(
                widget.previewOnly ? Icons.preview_outlined : Icons.add,
              ),
              label: VentioText(
                widget.previewOnly
                    ? 'native.ui.preview_form'
                    : 'native.ui.new_record',
              ),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: ListView(
            controller: _pageScrollController,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 96),
            children: [
              BuilderLocalOnlyNotice(
                title: _hostAccessDenied
                    ? context.ventioText(
                        'native.ui.host_authorization_required',
                      )
                    : widget.previewOnly
                    ? context.ventioText('native.ui.metadata_preview')
                    : widget.hostProfile == null
                    ? context.ventioText('native.ui.provisional_local_records')
                    : _hostQuerySucceeded
                    ? context.ventioText('native.ui.host_authoritative_records')
                    : context.ventioText(
                        'native.ui.local_records_host_unavailable',
                      ),
                body: _hostAccessDenied
                    ? context.ventioText(
                        'native.ui.host_denied_list_query_body',
                      )
                    : widget.previewOnly
                    ? context.ventioText(
                        'native.ui.list_preview_activation_body',
                      )
                    : widget.hostProfile == null
                    ? context.ventioText(
                        'native.ui.local_records_need_host_connection',
                      )
                    : _hostQuerySucceeded
                    ? context.ventioText(
                        'native.ui.host_records_list_verified_scope',
                      )
                    : context.ventioText(
                        'native.ui.local_records_host_scope_unavailable',
                      ),
                icon: _hostAccessDenied
                    ? Icons.lock_outline
                    : widget.previewOnly
                    ? Icons.visibility_outlined
                    : _hostQuerySucceeded
                    ? Icons.verified_user_outlined
                    : Icons.storage_outlined,
              ),
              if (_hostAccessDenied && _hostAccessDenialCode != null) ...[
                const SizedBox(height: 8),
                SelectableText(
                  context.ventioText(
                    'native.ui.host_error_code',
                    params: {'code': _hostAccessDenialCode},
                  ),
                ),
              ],
              if (_hostWarning != null) ...[
                const SizedBox(height: 10),
                BuilderStateCard(
                  icon: Icons.cloud_off_outlined,
                  title: context.ventioText(
                    'native.ui.host_records_were_not_refreshed',
                  ),
                  body: context.ventioText(
                    'native.ui.host_record_refresh_failed_body',
                  ),
                  action: TextButton.icon(
                    onPressed: _loadRecords,
                    icon: const Icon(Icons.refresh),
                    label: const VentioText('native.ui.retry_host_query'),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
              if (metadata['description'] case final String description
                  when description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(description),
              ],
              const SizedBox(height: 12),
              if (!widget.previewOnly && canRead && !_hostAccessDenied) ...[
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.search_records'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      onPressed: () {
                        _searchController.clear();
                        _loadRecords(resetLocalPage: true);
                      },
                      icon: const Icon(Icons.clear),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => _loadRecords(resetLocalPage: true),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String?>(
                        initialValue: _filterField,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.filter_field',
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: VentioText('native.ui.no_filter'),
                          ),
                          for (final field in readableFields)
                            DropdownMenuItem<String?>(
                              value: field.name,
                              child: Text(
                                context.extensionMetadataText(
                                  field.labelKey,
                                  field.label,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          setState(() => _filterField = value);
                          _loadRecords(resetLocalPage: true);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _filterController,
                        enabled: _filterField != null,
                        decoration: InputDecoration(
                          labelText: context.ventioText('native.ui.contains'),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => _loadRecords(resetLocalPage: true),
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String?>(
                        initialValue: _sortField,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.ventioText('native.ui.sort_by'),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: VentioText('native.ui.last_updated'),
                          ),
                          for (final field in readableFields)
                            DropdownMenuItem<String?>(
                              value: field.name,
                              child: Text(
                                context.extensionMetadataText(
                                  field.labelKey,
                                  field.label,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          setState(() => _sortField = value);
                          _loadRecords(resetLocalPage: true);
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: context.ventioText(
                        _ascending
                            ? 'native.ui.ascending'
                            : 'native.ui.descending',
                      ),
                      onPressed: () {
                        setState(() => _ascending = !_ascending);
                        _loadRecords(resetLocalPage: true);
                      },
                      icon: Icon(
                        _ascending ? Icons.arrow_upward : Icons.arrow_downward,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (widget.previewOnly)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BuilderStateCard(
                      key: const ValueKey('generated-list-view-preview'),
                      icon: Icons.view_list_outlined,
                      title: context.ventioText(
                        'native.ui.generated_list_view',
                      ),
                      body: context.ventioText(
                        'native.ui.generated_list_preview_summary',
                        params: {
                          'count': _definition.listColumns.length,
                          'columns': _definition.listColumns.length == 1
                              ? 'column'
                              : 'columns',
                        },
                      ),
                      action: OutlinedButton.icon(
                        onPressed: () => _openForm(),
                        icon: const Icon(Icons.open_in_new),
                        label: const VentioText(
                          'native.ui.open_generated_form',
                        ),
                      ),
                    ),
                    for (final record in _visibleRecords)
                      BuilderRecordCard(
                        key: ValueKey(record.recordId),
                        record: record,
                        columns: _listColumns,
                        onTap: () => _openForm(record),
                      ),
                  ],
                )
              else if (!canRead)
                BuilderStateCard(
                  icon: Icons.lock_outline,
                  title: context.ventioText(
                    'native.ui.read_operation_is_not_declared',
                  ),
                  body: context.ventioText(
                    'native.ui.this_doctype_does_not_permit_listing_or_opening_records_on_this_device',
                  ),
                )
              else if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_hostAccessDenied)
                BuilderStateCard(
                  icon: Icons.lock_outline,
                  title: context.ventioText(
                    'native.ui.host_denied_record_access',
                  ),
                  body: context.ventioText(
                    'native.ui.cached_records_hidden_until_authorized',
                  ),
                )
              else if (_error != null)
                BuilderStateCard(
                  icon: Icons.error_outline,
                  title: context.ventioText(
                    'native.ui.records_could_not_be_loaded',
                  ),
                  body: context.ventioText(
                    'native.ui.record_list_load_failed_body',
                  ),
                  action: TextButton.icon(
                    onPressed: _loadRecords,
                    icon: const Icon(Icons.refresh),
                    label: const VentioText('native.ui.try_again'),
                  ),
                )
              else if (_visibleRecords.isEmpty)
                BuilderStateCard(
                  icon: Icons.inbox_outlined,
                  title: context.ventioText('native.ui.no_matching_records'),
                  body: context.ventioText(
                    'native.ui.create_a_record_on_this_device_or_change_your_search_and_filters',
                  ),
                )
              else
                for (final record in _visibleRecords)
                  BuilderRecordCard(
                    key: ValueKey(record.recordId),
                    record: record,
                    columns: _listColumns,
                    onTap: () => _openDetails(record),
                  ),
              if (!widget.previewOnly && _hostHasMore && !_loading)
                Center(
                  child: OutlinedButton.icon(
                    onPressed: _loadMoreHostRecords,
                    icon: const Icon(Icons.expand_more),
                    label: const VentioText('native.ui.load_more_host_records'),
                  ),
                ),
              if (!widget.previewOnly &&
                  widget.hostProfile == null &&
                  _visibleRecords.isNotEmpty)
                _localPaginationControls(context),
            ],
          ),
        ),
      ),
    );
  }

  List<FieldDefinition> get _listColumns {
    final byName = {for (final field in _definition.fields) field.name: field};
    return _definition.listColumns
        .map((name) => byName[name]!)
        .where(_canReadField)
        .toList(growable: false);
  }

  Widget _localPaginationControls(BuildContext context) {
    final position = context.ventioText(
      'native.wave2.record_list_page_s049',
      params: {'v0': _localPageIndex + 1},
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            key: const ValueKey('record-list-previous-page'),
            tooltip: context.ventioText('native.wave2.previous_page_s049'),
            onPressed: _loading || _localPageIndex == 0
                ? null
                : _showLocalPreviousPage,
            icon: const Icon(Icons.chevron_left),
          ),
          Semantics(
            key: const ValueKey('record-list-page-position'),
            label: position,
            child: Text(position),
          ),
          IconButton(
            key: const ValueKey('record-list-next-page'),
            tooltip: context.ventioText('native.wave2.next_page_c08ac736'),
            onPressed: _loading || !_localHasNextPage
                ? null
                : _showLocalNextPage,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _RelationshipEditorDialog extends StatefulWidget {
  const _RelationshipEditorDialog({
    required this.targetDocTypes,
    this.usedIds = const {},
    this.existing,
  });

  final List<String> targetDocTypes;
  final Set<String> usedIds;
  final Map<String, dynamic>? existing;

  @override
  State<_RelationshipEditorDialog> createState() =>
      _RelationshipEditorDialogState();
}

class _RelationshipEditorDialogState extends State<_RelationshipEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _idCustomized = false;
  late final TextEditingController _id;
  late final TextEditingController _name;
  late String? _target;
  late String _cardinality;
  late String _onDelete;

  @override
  void initState() {
    super.initState();
    _id = TextEditingController(text: widget.existing?['id'] as String? ?? '');
    _idCustomized = widget.existing != null;
    _name = TextEditingController(
      text: widget.existing?['name'] as String? ?? '',
    );
    final existingTarget = widget.existing?['targetDocType'] as String?;
    _target =
        existingTarget != null && widget.targetDocTypes.contains(existingTarget)
        ? existingTarget
        : null;
    _cardinality = widget.existing?['cardinality'] as String? ?? 'manyToMany';
    _onDelete = widget.existing?['onDelete'] as String? ?? 'restrict';
  }

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate() || _target == null) return;
    Navigator.pop(context, <String, dynamic>{
      'id': _id.text.trim(),
      'name': _name.text.trim(),
      'targetDocType': _target,
      'cardinality': _cardinality,
      'onDelete': _onDelete,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.existing == null ? 'Add relationship' : 'Edit relationship',
    ),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _id,
              onChanged: (_) => _idCustomized = true,
              enabled: widget.existing == null,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.ui.local_relationship_id',
                ),
              ),
              validator: (value) =>
                  value == null ||
                      !RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,63}$').hasMatch(value)
                  ? 'Use letters, numbers, and underscores.'
                  : null,
            ),
            TextFormField(
              controller: _name,
              onChanged: (label) {
                if (_idCustomized || widget.existing != null) return;
                _id.text = _suggestBuilderIdentifier(
                  label,
                  fallback: 'relationship',
                  used: widget.usedIds,
                );
              },
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.display_name'),
              ),
              validator: (value) =>
                  value == null ||
                      value.trim().isEmpty ||
                      value.trim().length > 100
                  ? 'Enter a name up to 100 characters.'
                  : null,
            ),
            DropdownButtonFormField<String>(
              initialValue: _target,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.local_target_doctype'),
              ),
              items: [
                for (final target in widget.targetDocTypes)
                  DropdownMenuItem(value: target, child: Text(target)),
              ],
              onChanged: widget.existing == null
                  ? (value) => setState(() => _target = value)
                  : null,
              validator: (value) => value == null ? 'Choose a target.' : null,
            ),
            DropdownButtonFormField<String>(
              initialValue: _cardinality,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.local_cardinality'),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'oneToOne',
                  child: VentioText('native.ui.local_one_to_one'),
                ),
                DropdownMenuItem(
                  value: 'oneToMany',
                  child: VentioText('native.ui.local_one_to_many'),
                ),
                DropdownMenuItem(
                  value: 'manyToMany',
                  child: VentioText('native.ui.local_many_to_many'),
                ),
              ],
              onChanged: widget.existing == null
                  ? (value) {
                      if (value != null) setState(() => _cardinality = value);
                    }
                  : null,
            ),
            DropdownButtonFormField<String>(
              initialValue: _onDelete,
              decoration: InputDecoration(
                labelText: context.ventioText('native.ui.local_on_delete'),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'restrict',
                  child: VentioText('native.ui.local_restrict'),
                ),
                DropdownMenuItem(
                  value: 'cascade',
                  child: VentioText('native.ui.local_cascade_links'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _onDelete = value);
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: const VentioText('native.ui.local_save_relationship'),
      ),
    ],
  );
}
