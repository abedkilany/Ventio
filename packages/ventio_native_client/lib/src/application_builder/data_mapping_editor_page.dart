import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

import '../database/app_database.dart' show ventioApplicationSupportDirectory;
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart'
    show WorkspaceRouteLeaveGuard;
import '../records/local_record_models.dart' show RecordScope;
import 'builder_reports_and_widgets.dart' show BuilderLocalOnlyNotice;
import 'local_data_mapping_draft_store.dart';

/// Editor resource with labels projected from the current trusted schema.
class DataMappingEditorResource {
  DataMappingEditorResource({
    required this.definition,
    required this.label,
    required Map<String, String> fieldLabels,
  }) : fieldLabels = Map.unmodifiable(fieldLabels);

  final DataMappingResourceDefinition definition;
  final String label;
  final Map<String, String> fieldLabels;

  String fieldLabel(String name) => fieldLabels[name] ?? name;
}

class DataMappingEditorReferenceChoice {
  const DataMappingEditorReferenceChoice({
    required this.reference,
    required this.label,
    required this.source,
  });

  final BusinessRuleFieldReference reference;
  final String label;
  final DataMappingEditorResource source;

  String get key =>
      '${reference.moduleId}/${reference.docTypeName}/${reference.fieldName}';
}

/// Current target plus current authorized source choices. This catalog is
/// rebuilt by the Extension Details caller whenever the app resumes and again
/// immediately before draft save.
class DataMappingEditorCatalog {
  DataMappingEditorCatalog({
    required this.target,
    required Iterable<DataMappingEditorReferenceChoice> references,
  }) : references = List.unmodifiable(references);

  final DataMappingEditorResource target;
  final List<DataMappingEditorReferenceChoice> references;
}

class DataMappingEditorPage extends StatefulWidget {
  const DataMappingEditorPage({
    required this.moduleId,
    required this.docTypeName,
    required this.loadCatalog,
    required this.scope,
    required this.loadActiveMappings,
    required this.activateMapping,
    required this.deactivateMapping,
    required this.drafts,
    super.key,
  });

  final String moduleId;
  final String docTypeName;
  final Future<DataMappingEditorCatalog> Function() loadCatalog;
  final RecordScope scope;
  final Future<List<DataMappingDefinition>> Function(RecordScope scope)
  loadActiveMappings;
  final Future<void> Function(DataMappingDefinition mapping, RecordScope scope)
  activateMapping;
  final Future<void> Function(String mappingId, RecordScope scope)
  deactivateMapping;
  final LocalDataMappingDraftStore drafts;

  static Future<void> open({
    required BuildContext context,
    required String moduleId,
    required String docTypeName,
    required Future<DataMappingEditorCatalog> Function() loadCatalog,
    required RecordScope scope,
    required Future<List<DataMappingDefinition>> Function(RecordScope scope)
    loadActiveMappings,
    required Future<void> Function(
      DataMappingDefinition mapping,
      RecordScope scope,
    )
    activateMapping,
    required Future<void> Function(String mappingId, RecordScope scope)
    deactivateMapping,
    required String workspaceId,
    required String userId,
  }) async {
    final support = await ventioApplicationSupportDirectory();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => DataMappingEditorPage(
          moduleId: moduleId,
          docTypeName: docTypeName,
          loadCatalog: loadCatalog,
          scope: scope,
          loadActiveMappings: loadActiveMappings,
          activateMapping: activateMapping,
          deactivateMapping: deactivateMapping,
          drafts: LocalDataMappingDraftStore(
            directory: Directory(
              p.join(support.path, 'ventio', 'data-mapping-drafts'),
            ),
            workspaceId: workspaceId,
            userId: userId,
          ),
        ),
      ),
    );
  }

  @override
  State<DataMappingEditorPage> createState() => _DataMappingEditorPageState();
}

class _DataMappingEditorPageState extends State<DataMappingEditorPage>
    with WidgetsBindingObserver {
  final _mappingIdController = TextEditingController();
  final _sourceFieldController = TextEditingController();
  final _targetFieldController = TextEditingController();
  DataMappingEditorCatalog? _catalog;
  String? _selectedReferenceKey;
  DataMappingSemantics _semantics = DataMappingSemantics.snapshot;
  DataMappingRefresh _refresh = DataMappingRefresh.onReferenceSelection;
  final List<DataMappingRule> _rules = [];
  bool _loading = true;
  bool _saving = false;
  bool _hasDraft = false;
  Set<String> _activeMappingIds = const {};
  String? _message;
  Route<dynamic>? _leaveGuardRoute;
  String? _initialDraftFingerprint;
  bool _leaveDialogOpen = false;

  DataMappingEditorReferenceChoice? get _selectedReference {
    final key = _selectedReferenceKey;
    if (key == null) return null;
    return _catalog?.references.where((item) => item.key == key).firstOrNull;
  }

  String? _mappingIdError(BuildContext context) =>
      RegExp(
        r'^[a-z][a-z0-9_-]{0,63}$',
      ).hasMatch(_mappingIdController.text.trim())
      ? null
      : context.ventioText('native.ui.invalid_mapping_id');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final seed = 'mapping_${widget.docTypeName.toLowerCase()}';
    _mappingIdController.text = seed.length <= 64
        ? seed
        : seed.substring(0, 64);
    _loadInitial();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshCurrentCatalog());
    }
  }

  Future<void> _loadInitial() async {
    try {
      final catalog = await widget.loadCatalog();
      final activeMappings = await widget.loadActiveMappings(widget.scope);
      final draft = await widget.drafts.load(
        moduleId: widget.moduleId,
        docTypeName: widget.docTypeName,
      );
      if (!mounted) return;
      _catalog = catalog;
      _activeMappingIds = activeMappings.map((mapping) => mapping.id).toSet();
      if (draft != null) {
        _mappingIdController.text = draft.id;
        _rules
          ..clear()
          ..addAll(draft.rules);
        final first = draft.rules.first;
        _selectedReferenceKey = _referenceKey(first.reference);
        _semantics = first.semantics;
        _refresh = first.refresh;
        _validateCurrentMapping(catalog);
        _hasDraft = true;
      } else {
        _selectedReferenceKey = catalog.references.firstOrNull?.key;
      }
    } on Object catch (error) {
      _catalog = null;
      _message = error.toString();
    } finally {
      if (mounted) {
        _initialDraftFingerprint = _draftFingerprint();
        setState(() => _loading = false);
      }
    }
  }

  String _draftFingerprint() => jsonEncode({
    'mappingId': _mappingIdController.text,
    'sourceField': _sourceFieldController.text,
    'targetField': _targetFieldController.text,
    'reference': _selectedReferenceKey,
    'semantics': _semantics.name,
    'refresh': _refresh.name,
    'rules': _rules.map((rule) => rule.toJson()).toList(),
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveGuardRoute)) return;
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _leaveGuardRoute = route;
    if (route != null) WorkspaceRouteLeaveGuard.register(route, _requestLeave);
  }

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
          title: const VentioText('native.ui.navigation_leave_page_title'),
          content: const VentioText('native.ui.navigation_leave_page_warning'),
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
    }
    if (choice == 'save') {
      await _saveDraft();
      if (!mounted || route?.isCurrent != true) return false;
      if (_draftFingerprint() == _initialDraftFingerprint) {
        Navigator.of(context).pop(false);
        return true;
      }
    }
    return false;
  }

  Future<void> _refreshCurrentCatalog() async {
    try {
      final catalog = await widget.loadCatalog();
      final activeMappings = await widget.loadActiveMappings(widget.scope);
      if (!mounted) return;
      if (_selectedReferenceKey != null &&
          !catalog.references.any(
            (item) => item.key == _selectedReferenceKey,
          )) {
        setState(() {
          _catalog = null;
          _message = context.ventioText(
            'native.ui.s074_mapping_catalog_changed',
          );
        });
        return;
      }
      _validateCurrentMapping(catalog);
      final selected = catalog.references
          .where((item) => item.key == _selectedReferenceKey)
          .firstOrNull;
      if (selected == null ||
          !sourceFieldsFor(
            selected,
          ).any((field) => field.name == _sourceFieldController.text)) {
        _sourceFieldController.clear();
      }
      if (!_copyableFields(
        catalog.target,
        read: false,
      ).any((field) => field.name == _targetFieldController.text)) {
        _targetFieldController.clear();
      }
      setState(() {
        _catalog = catalog;
        _activeMappingIds = activeMappings.map((mapping) => mapping.id).toSet();
        _message = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _catalog = null;
        _activeMappingIds = const {};
        _message = error.toString();
      });
    }
  }

  void _validateCurrentMapping(DataMappingEditorCatalog catalog) {
    if (_rules.isEmpty) return;
    final mapping = _buildDefinition();
    final reference = catalog.references
        .where((item) => item.key == _selectedReferenceKey)
        .firstOrNull;
    if (reference == null ||
        !_rules.every((rule) => rule.reference == reference.reference)) {
      throw const ContractError(
        'INVALID_DATA_MAPPING',
        'The selected reference is no longer in the authorized catalog.',
      );
    }
    DataMappingValidator([
      catalog.target.definition,
      reference.source.definition,
    ]).validate(mapping);
  }

  String _referenceKey(BusinessRuleFieldReference reference) =>
      '${reference.moduleId}/${reference.docTypeName}/${reference.fieldName}';

  List<DataMappingFieldDefinition> _copyableFields(
    DataMappingEditorResource? resource, {
    required bool read,
  }) => [
    for (final field in resource?.definition.fields ?? const [])
      if (field.type != 'reference' &&
          BusinessRuleValueType.fromFieldType(field.type) != null &&
          (read ? field.readable : field.writable))
        field,
  ];

  List<DataMappingFieldDefinition> sourceFieldsFor(
    DataMappingEditorReferenceChoice choice,
  ) => _copyableFields(choice.source, read: true);

  DataMappingDefinition _buildDefinition() => DataMappingDefinition.fromJson({
    'id': _mappingIdController.text.trim(),
    'version': 1,
    'rules': _rules.map((rule) => rule.toJson()).toList(growable: false),
  });

  void _selectReference(String? key) {
    if (key == null || key == _selectedReferenceKey) return;
    setState(() {
      _selectedReferenceKey = key;
      _rules.clear();
      _hasDraft = false;
      _message = null;
      _sourceFieldController.clear();
      _targetFieldController.clear();
    });
  }

  void _selectSemantics(DataMappingSemantics? value) {
    if (value == null) return;
    setState(() {
      _semantics = value;
      if (value == DataMappingSemantics.snapshot) {
        _refresh = DataMappingRefresh.onReferenceSelection;
      } else if (_refresh == DataMappingRefresh.onReferenceSelection) {
        _refresh = DataMappingRefresh.manual;
      }
      _rewriteRuleBehavior();
    });
  }

  void _selectRefresh(DataMappingRefresh? value) {
    if (value == null || _semantics == DataMappingSemantics.snapshot) return;
    setState(() {
      _refresh = value;
      _rewriteRuleBehavior();
    });
  }

  void _rewriteRuleBehavior() {
    for (var index = 0; index < _rules.length; index++) {
      final rule = _rules[index];
      _rules[index] = DataMappingRule(
        id: rule.id,
        reference: rule.reference,
        source: rule.source,
        target: rule.target,
        cardinality: rule.cardinality,
        semantics: _semantics,
        refresh: _refresh,
      );
    }
  }

  Future<void> _addRule() async {
    final mappingIdError = _mappingIdError(context);
    if (mappingIdError != null) {
      setState(() => _message = mappingIdError);
      return;
    }
    late final DataMappingEditorCatalog catalog;
    try {
      catalog = await widget.loadCatalog();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _catalog = null;
        _message = error.toString();
      });
      return;
    }
    if (!mounted) return;
    if (_selectedReferenceKey == null ||
        !catalog.references.any((item) => item.key == _selectedReferenceKey)) {
      setState(() {
        _catalog = null;
        _message = context.ventioText('native.ui.s074_mapping_catalog_changed');
      });
      return;
    }
    final reference = catalog.references
        .where((item) => item.key == _selectedReferenceKey)
        .firstOrNull;
    final sourceField = _sourceFieldController.text;
    final targetField = _targetFieldController.text;
    if (reference == null || sourceField.isEmpty || targetField.isEmpty) {
      return;
    }
    _validateCurrentMapping(catalog);
    if (!sourceFieldsFor(reference).any((field) => field.name == sourceField) ||
        !_copyableFields(
          catalog.target,
          read: false,
        ).any((field) => field.name == targetField)) {
      setState(() {
        _catalog = null;
        _message = context.ventioText('native.ui.s074_mapping_catalog_changed');
      });
      return;
    }
    if (_rules.length >= maxDataMappingRules ||
        _rules.any((rule) => rule.target.fieldName == targetField)) {
      setState(() {
        _message = context.ventioText(
          'native.ui.s074_mapping_rule_limit_or_duplicate',
        );
      });
      return;
    }
    final id = _nextRuleId();
    final source = reference.source.definition;
    final target = catalog.target.definition;
    final rule = DataMappingRule(
      id: id,
      reference: reference.reference,
      source: BusinessRuleFieldReference(
        recordAlias: source.recordAlias,
        moduleId: source.moduleId,
        docTypeName: source.docTypeName,
        fieldName: sourceField,
      ),
      target: BusinessRuleFieldReference(
        recordAlias: target.recordAlias,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        fieldName: targetField,
      ),
      cardinality: DataMappingCardinality.one,
      semantics: _semantics,
      refresh: _refresh,
    );
    try {
      final candidate = DataMappingDefinition.fromJson({
        'id': _mappingIdController.text.trim(),
        'version': 1,
        'rules': [..._rules.map((item) => item.toJson()), rule.toJson()],
      });
      DataMappingValidator([target, source]).validate(candidate);
      setState(() {
        _catalog = catalog;
        _rules.add(rule);
        _hasDraft = false;
        _message = null;
      });
    } on Object catch (error) {
      setState(() => _message = error.toString());
    }
  }

  String _nextRuleId() {
    final ids = _rules.map((rule) => rule.id).toSet();
    for (var index = 1; index <= maxDataMappingRules; index++) {
      final candidate = 'copy_$index';
      if (!ids.contains(candidate)) return candidate;
    }
    throw const ContractError(
      'INVALID_DATA_MAPPING',
      'The mapping rule limit has been reached.',
    );
  }

  Future<void> _saveDraft() async {
    if (_saving) return;
    final mappingIdError = _mappingIdError(context);
    if (mappingIdError != null) {
      setState(() => _message = mappingIdError);
      return;
    }
    setState(() => _saving = true);
    try {
      final catalog = await widget.loadCatalog();
      final mapping = _buildDefinition();
      final submittedFingerprint = _draftFingerprint();
      _validateCurrentMapping(catalog);
      await widget.drafts.save(
        moduleId: widget.moduleId,
        docTypeName: widget.docTypeName,
        mapping: mapping,
      );
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _hasDraft = true;
        _message = context.ventioText('native.ui.s074_mapping_draft_saved');
        _initialDraftFingerprint = submittedFingerprint;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteDraft() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.loadCatalog();
      await widget.drafts.delete(
        moduleId: widget.moduleId,
        docTypeName: widget.docTypeName,
      );
      if (!mounted) return;
      setState(() {
        _rules.clear();
        _hasDraft = false;
        _message = context.ventioText('native.ui.s074_mapping_draft_deleted');
        _initialDraftFingerprint = _draftFingerprint();
      });
    } on Object catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _activateMapping() async {
    if (_saving || _rules.isEmpty) return;
    final mappingIdError = _mappingIdError(context);
    if (mappingIdError != null) {
      setState(() => _message = mappingIdError);
      return;
    }
    setState(() => _saving = true);
    try {
      final catalog = await widget.loadCatalog();
      _validateCurrentMapping(catalog);
      final mapping = _buildDefinition();
      await widget.activateMapping(mapping, widget.scope);
      final active = await widget.loadActiveMappings(widget.scope);
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _activeMappingIds = active.map((item) => item.id).toSet();
        _message = context.ventioText('native.ui.s074_mapping_activated');
      });
    } on Object catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivateMapping() async {
    if (_saving) return;
    final mappingId = _mappingIdController.text.trim();
    if (!_activeMappingIds.contains(mappingId)) return;
    setState(() => _saving = true);
    try {
      await widget.deactivateMapping(mappingId, widget.scope);
      final active = await widget.loadActiveMappings(widget.scope);
      if (!mounted) return;
      setState(() {
        _activeMappingIds = active.map((item) => item.id).toSet();
        _message = context.ventioText('native.ui.s074_mapping_deactivated');
      });
    } on Object catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    WidgetsBinding.instance.removeObserver(this);
    _mappingIdController.dispose();
    _sourceFieldController.dispose();
    _targetFieldController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final choice = _selectedReference;
    final sourceFields = _copyableFields(choice?.source, read: true);
    final targetFields = _copyableFields(catalog?.target, read: false);
    final canEdit = !_loading && !_saving && catalog != null && choice != null;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_requestLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const VentioText('native.ui.s074_data_mapping_editor'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : catalog == null
            ? Center(
                child: VentioText('native.ui.s074_mapping_catalog_unavailable'),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      BuilderLocalOnlyNotice(
                        title: context.ventioText(
                          'native.ui.s074_mapping_draft_only',
                        ),
                        body: context.ventioText(
                          'native.ui.s074_mapping_draft_only_body',
                        ),
                        icon: Icons.rule_folder_outlined,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('s074-mapping-id'),
                        controller: _mappingIdController,
                        maxLength: 64,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.s074_mapping_id',
                          ),
                          errorText: _mappingIdError(context),
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('s074-reference-field'),
                        initialValue: _selectedReferenceKey,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.s074_reference_field',
                          ),
                        ),
                        items: [
                          for (final item in catalog.references)
                            DropdownMenuItem(
                              value: item.key,
                              child: Text(item.label),
                            ),
                        ],
                        onChanged: _loading || _saving
                            ? null
                            : _selectReference,
                      ),
                      if (catalog.references.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: VentioText(
                            'native.ui.s074_no_authorized_reference_fields',
                          ),
                        ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('s074-source-field'),
                        initialValue: _sourceFieldController.text.isEmpty
                            ? null
                            : _sourceFieldController.text,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.s074_source_field',
                          ),
                        ),
                        items: [
                          for (final field in sourceFields)
                            DropdownMenuItem(
                              value: field.name,
                              child: Text(
                                choice!.source.fieldLabel(field.name),
                              ),
                            ),
                        ],
                        onChanged: !canEdit
                            ? null
                            : (value) => setState(
                                () => _sourceFieldController.text = value ?? '',
                              ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('s074-target-field'),
                        initialValue: _targetFieldController.text.isEmpty
                            ? null
                            : _targetFieldController.text,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.s074_target_field',
                          ),
                        ),
                        items: [
                          for (final field in targetFields)
                            DropdownMenuItem(
                              value: field.name,
                              child: Text(
                                catalog.target.fieldLabel(field.name),
                              ),
                            ),
                        ],
                        onChanged: !canEdit
                            ? null
                            : (value) => setState(
                                () => _targetFieldController.text = value ?? '',
                              ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<DataMappingSemantics>(
                        key: const ValueKey('s074-semantics'),
                        initialValue: _semantics,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.s074_semantics',
                          ),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: DataMappingSemantics.snapshot,
                            child: Text(
                              context.ventioText('native.ui.s074_snapshot'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: DataMappingSemantics.live,
                            child: Text(
                              context.ventioText('native.ui.s074_live'),
                            ),
                          ),
                        ],
                        onChanged: !canEdit ? null : _selectSemantics,
                      ),
                      if (_semantics == DataMappingSemantics.live) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: VentioText(
                            'native.ui.s074_live_mapping_authoring_notice',
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<DataMappingRefresh>(
                          key: const ValueKey('s074-refresh-policy'),
                          initialValue: _refresh,
                          decoration: InputDecoration(
                            labelText: context.ventioText(
                              'native.ui.s074_refresh_policy',
                            ),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: DataMappingRefresh.manual,
                              child: Text(
                                context.ventioText(
                                  'native.ui.s074_manual_refresh',
                                ),
                              ),
                            ),
                            DropdownMenuItem(
                              value: DataMappingRefresh.onSourceChange,
                              child: Text(
                                context.ventioText(
                                  'native.ui.s074_on_source_change',
                                ),
                              ),
                            ),
                          ],
                          onChanged: !canEdit ? null : _selectRefresh,
                        ),
                      ],
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        key: const ValueKey('s074-add-mapping-rule'),
                        onPressed: !canEdit ? null : () => _addRule(),
                        icon: const Icon(Icons.add),
                        label: const VentioText('native.ui.s074_add_copy_rule'),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.ventioText('native.ui.s074_copy_rules'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (_rules.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: VentioText('native.ui.s074_no_copy_rules'),
                        ),
                      for (final rule in _rules)
                        Card(
                          child: ListTile(
                            title: Text(
                              '${choice?.source.fieldLabel(rule.source.fieldName) ?? rule.source.fieldName} → '
                              '${catalog.target.fieldLabel(rule.target.fieldName)}',
                            ),
                            subtitle: Text(
                              '${rule.semantics.wireName} · ${rule.refresh.wireName}',
                            ),
                            trailing: IconButton(
                              tooltip: context.ventioText('native.ui.remove'),
                              onPressed: _saving
                                  ? null
                                  : () => setState(() {
                                      _rules.removeWhere(
                                        (item) => item.id == rule.id,
                                      );
                                      _hasDraft = false;
                                    }),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        ),
                      if (_message case final message?) ...[
                        const SizedBox(height: 12),
                        Text(message),
                      ],
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('s074-save-mapping-draft'),
                            onPressed:
                                !_saving &&
                                    !_loading &&
                                    _mappingIdError(context) == null
                                ? (_rules.isEmpty || _catalog == null
                                      ? null
                                      : _saveDraft)
                                : null,
                            icon: const Icon(Icons.save_outlined),
                            label: const VentioText(
                              'native.ui.s074_save_draft',
                            ),
                          ),
                          FilledButton.icon(
                            key: const ValueKey('s074-activate-mapping'),
                            onPressed:
                                canEdit &&
                                    _rules.isNotEmpty &&
                                    _mappingIdError(context) == null
                                ? _activateMapping
                                : null,
                            icon: const Icon(Icons.play_circle_outline),
                            label: const VentioText(
                              'native.ui.s074_activate_mapping',
                            ),
                          ),
                          if (_activeMappingIds.contains(
                            _mappingIdController.text.trim(),
                          ))
                            OutlinedButton.icon(
                              key: const ValueKey('s074-deactivate-mapping'),
                              onPressed: _saving ? null : _deactivateMapping,
                              icon: const Icon(Icons.pause_circle_outline),
                              label: const VentioText(
                                'native.ui.s074_deactivate_mapping',
                              ),
                            ),
                          Text(
                            _activeMappingIds.contains(
                                  _mappingIdController.text.trim(),
                                )
                                ? context.ventioText(
                                    'native.ui.s074_mapping_active',
                                  )
                                : context.ventioText(
                                    'native.ui.s074_mapping_inactive',
                                  ),
                          ),
                          if (_hasDraft)
                            OutlinedButton.icon(
                              key: const ValueKey('s074-delete-mapping-draft'),
                              onPressed: _saving ? null : _deleteDraft,
                              icon: const Icon(Icons.delete_outline),
                              label: const VentioText(
                                'native.ui.s074_delete_draft',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

extension on Iterable<DataMappingEditorReferenceChoice> {
  DataMappingEditorReferenceChoice? get firstOrNull => isEmpty ? null : first;
}
