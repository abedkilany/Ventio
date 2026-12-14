import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../synchronization/command_id.dart';
import '../host/host_credentials.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import '../records/local_form_child_identity.dart';
import 'dynamic_record_command_support.dart';
import 'runtime_presentation_support.dart';

class DynamicRecordFormPage extends StatefulWidget {
  const DynamicRecordFormPage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.record,
    this.initialValues,
    this.initialChangedFields = const {},
    this.initialRecordId,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    this.previewOnly = false,
    this.submitGovernedDraft,
    this.referenceLoader,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final LocalExtensionRecord? record;
  final Map<String, dynamic>? initialValues;
  final Set<String> initialChangedFields;
  final String? initialRecordId;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;
  final bool previewOnly;

  /// Optional persistence adapter for separately governed effective metadata.
  /// The default Wave 1 local-record and command behavior remains unchanged.
  final Future<void> Function(String recordId, Map<String, dynamic> values)?
  submitGovernedDraft;
  final Future<List<LocalExtensionRecord>> Function(String docType)?
  referenceLoader;

  @override
  State<DynamicRecordFormPage> createState() => _DynamicRecordFormPageState();
}

class _DynamicRecordFormPageState extends State<DynamicRecordFormPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  int _projectionGeneration = 0;
  int _referenceLoadGeneration = 0;
  String? _newRecordId;
  final Map<String, TextEditingController> _controllers = {};
  // A missing protected value is unknown, never an empty value. Replacement
  // requires explicit intent for every field, including booleans and tables.
  final Set<String> _replaceProtected = {};
  Map<String, dynamic> _initialControlValues = {};
  final Map<String, bool?> _booleans = {};
  final Map<String, String?> _selections = {};
  final Map<String, List<LocalExtensionRecord>> _references = {};
  final Map<(String, String), _ReferenceTitleMetadata> _referenceTitleMetadata =
      {};
  final Map<String, List<Map<String, dynamic>>> _childRows = {};
  final Map<String, List<Object>> _childRowKeys = {};
  final Set<String> _changedConditionInputs = {};
  bool _loadingReferences = false;
  List<DataMappingDefinition> _activeDataMappings = const [];
  bool _loadingActiveDataMappings = false;
  bool _activeDataMappingsUnavailable = false;
  int _activeDataMappingGeneration = 0;
  String? _selectedMappingReferenceField;
  bool _saving = false;
  bool _leaveDialogOpen = false;
  String _initialDraftFingerprint = '';
  ModalRoute<dynamic>? _leaveRoute;
  bool _leaveRouteWasCurrent = false;
  bool _authorizationInvalidated = false;
  bool _conditionAuthorizationLoading = false;
  bool _conditionAuthorizationFailed = false;
  bool _conditionEvaluationFailed = false;
  Set<String> _liveReadableConditionFields = const {};
  Map<String, dynamic> _authorizedConditionRecordValues = const {};
  int _conditionAuthorizationGeneration = 0;

  // Local policy and Host masks are distinct. Missing or mismatched
  // local edit evidence must not fall back to unrestricted metadata.
  bool get _usesLocalEditProjection =>
      !widget.previewOnly &&
      widget.submitGovernedDraft == null &&
      widget.hostProfile == null &&
      widget.store.enforceLocalIdentity &&
      widget.record?.authorityState == 'LOCAL_ONLY';

  bool get _canUseLocalMappingAction =>
      widget.record != null &&
      widget.record!.authorityState == 'LOCAL_ONLY' &&
      !widget.record!.isDeleted &&
      !widget.previewOnly &&
      widget.submitGovernedDraft == null &&
      widget.hostProfile == null &&
      widget.referenceLoader == null &&
      _usesLocalEditProjection &&
      _localEditPermissions != null &&
      !_authorizationInvalidated;

  LocalRecordFieldPermissions? get _localEditPermissions {
    final record = widget.record;
    final session = widget.store.authenticatedLocalSession;
    if (record == null ||
        session == null ||
        !identical(record.localFormPermissionSession, session)) {
      return null;
    }
    return record.localFormPermissions;
  }

  Set<String> _restrictLocalFields(
    Set<String>? allowed,
    Set<String>? additionalMask,
  ) {
    if (allowed == null) return const <String>{};
    return additionalMask == null
        ? allowed
        : allowed.intersection(additionalMask);
  }

  // An existing record's projection bounds any additional UI mask.
  // Metadata defaults apply only when neither projection supplies a mask.
  Set<String>? _restrictRecordFields(
    Set<String>? recordMask,
    Set<String>? additionalMask,
  ) {
    if (recordMask == null) return additionalMask;
    return _restrictLocalFields(recordMask, additionalMask);
  }

  Set<String> get _effectiveReadableFields => _usesLocalEditProjection
      ? _restrictLocalFields(
          _localEditPermissions?.readableFields,
          widget.readableFields,
        )
      : _restrictRecordFields(
              widget.record?.readableFields,
              widget.readableFields,
            ) ??
            widget.definition.fields
                .where((field) => field.readPermission == null)
                .map((field) => field.name)
                .toSet();

  Set<String> get _effectiveWritableFields => _usesLocalEditProjection
      ? _restrictLocalFields(
          _localEditPermissions?.writableFields,
          widget.writableFields,
        )
      : _restrictRecordFields(
              widget.record?.writableFields,
              widget.writableFields,
            ) ??
            widget.definition.fields
                .where((field) => field.writePermission == null)
                .map((field) => field.name)
                .toSet();

  Set<String> get _effectiveCreatableFields => _usesLocalEditProjection
      ? _restrictLocalFields(
          _localEditPermissions?.creatableFields,
          widget.creatableFields,
        )
      : widget.creatableFields ??
            widget.definition.fields
                .where(
                  (field) =>
                      field.writePermission == null &&
                      field.readPermission == null,
                )
                .map((field) => field.name)
                .toSet();

  bool get _hasLocalFieldConditions =>
      widget.submitGovernedDraft == null &&
      widget.definition.formFieldConditions.isNotEmpty;

  bool _isEditable(FieldDefinition field) => widget.previewOnly
      ? !field.readOnly && _conditionState(field).enabled
      : widget.record == null
      ? !field.readOnly &&
            _effectiveCreatableFields.contains(field.name) &&
            _conditionState(field).enabled
      : !field.readOnly &&
            _effectiveWritableFields.contains(field.name) &&
            _conditionState(field).enabled;

  bool get _canSaveOperation {
    final editing = widget.record != null;
    if (_hasLocalFieldConditions &&
        (_conditionAuthorizationLoading || _conditionAuthorizationFailed)) {
      return false;
    }
    if (!widget.definition.operations.contains(editing ? 'update' : 'create')) {
      return false;
    }
    if (editing) return _formFields.any(_isEditable);
    final values = _conditionValues();
    final requiredFields = widget.definition.fields.where(
      (field) =>
          _isConditionRequired(field, values) &&
          !field.hasDefault &&
          field.calculation == null,
    );
    return requiredFields.every(
      (field) => _effectiveCreatableFields.contains(field.name),
    );
  }

  List<FieldDefinition> get _formFields {
    final byName = {
      for (final field in widget.definition.fields) field.name: field,
    };
    return widget.definition.formFields
        .map((name) => byName[name]!)
        .where(
          (field) =>
              widget.previewOnly ||
              (widget.record == null
                  ? _effectiveCreatableFields.contains(field.name) ||
                        (field.readOnly &&
                            _effectiveReadableFields.contains(field.name))
                  : _effectiveReadableFields.contains(field.name) ||
                        _effectiveWritableFields.contains(field.name)),
        )
        .toList(growable: false);
  }

  Map<String, FieldDefinition> get _fieldsByName => {
    for (final field in widget.definition.fields) field.name: field,
  };

  Set<String> get _conditionDependencies => {
    for (final condition
        in _hasLocalFieldConditions
            ? widget.definition.formFieldConditions
            : const <FormFieldConditionDefinition>[])
      for (final expression in condition.expressions)
        ...expression.referencedFields,
  };

  FormFieldConditionDefinition? _conditionFor(String fieldName) =>
      (_hasLocalFieldConditions
              ? widget.definition.formFieldConditions
              : const <FormFieldConditionDefinition>[])
          .where((condition) => condition.field == fieldName)
          .firstOrNull;

  bool _isConditionFieldVisible(FieldDefinition field) {
    if (_hasLocalFieldConditions &&
        (_conditionAuthorizationLoading ||
            _conditionAuthorizationFailed ||
            _conditionEvaluationFailed) &&
        _conditionDependencies.contains(field.name)) {
      return false;
    }
    return _conditionState(field).visible;
  }

  void _markConditionEvaluationUnavailable() {
    if (_conditionEvaluationFailed) return;
    _conditionEvaluationFailed = true;
    _liveReadableConditionFields = const {};
    _authorizedConditionRecordValues = const {};
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  Map<String, dynamic> _conditionValues() {
    final values = <String, dynamic>{
      if (widget.record != null) ...widget.record!.values,
      ...widget.store.defaultValuesForNewRecord(widget.definition),
      ..._authorizedConditionRecordValues,
      if (widget.initialValues != null) ...widget.initialValues!,
    };
    final currentControls = _values(
      changedOnly: false,
      includeReadOnlySources: true,
      includeHidden: true,
    );
    if (widget.record == null) {
      // An untouched blank text control represents its initial value, not
      // an explicitly entered empty string. Preserve missing/null/empty
      // distinctions in the condition map without changing form submission.
      for (final field in _formFields) {
        if (_conditionDependencies.contains(field.name) &&
            (field.type == 'text' || field.type == 'long_text') &&
            field.calculation == null &&
            !_changedConditionInputs.contains(field.name) &&
            _controllers[field.name]?.text.isEmpty == true) {
          currentControls.remove(field.name);
        }
      }
      values.addAll(currentControls);
    } else {
      for (final field in _changedConditionInputs) {
        if (currentControls.containsKey(field)) {
          values[field] = currentControls[field];
        }
      }
    }
    // Form submission keeps its established normalization (blank text becomes
    // null). Conditions also need to distinguish an explicitly empty text
    // value from null, so overlay raw text only in this private evaluation map.
    for (final field in _formFields) {
      if (!_conditionDependencies.contains(field.name) ||
          (field.type != 'text' && field.type != 'long_text') ||
          !_controllers.containsKey(field.name)) {
        continue;
      }
      if (widget.record != null &&
          !_changedConditionInputs.contains(field.name)) {
        continue;
      }
      final raw = _controllers[field.name]!.text;
      if (widget.record == null &&
          field.calculation == null &&
          !_changedConditionInputs.contains(field.name) &&
          raw.isEmpty) {
        continue;
      }
      values[field.name] = raw;
    }
    if (_hasLocalFieldConditions) {
      values.removeWhere(
        (field, _) => !_liveReadableConditionFields.contains(field),
      );
    }
    return values;
  }

  ({bool visible, bool enabled, bool required}) _conditionState(
    FieldDefinition field,
  ) {
    final condition = _conditionFor(field.name);
    if (condition == null) {
      return (visible: true, enabled: true, required: field.required);
    }
    if (_conditionAuthorizationLoading ||
        _conditionAuthorizationFailed ||
        _conditionEvaluationFailed ||
        !_liveReadableConditionFields.containsAll(_conditionDependencies)) {
      return (visible: false, enabled: false, required: false);
    }
    final values = _conditionValues();
    try {
      final visible = condition.isVisible(values, _fieldsByName);
      return (
        visible: visible,
        enabled: visible && condition.isEnabled(values, _fieldsByName),
        required:
            field.required ||
            (visible &&
                (condition.requiredWhen?.evaluate(values, _fieldsByName) ??
                    false)),
      );
    } on ContractError {
      _markConditionEvaluationUnavailable();
      return (visible: false, enabled: false, required: false);
    }
  }

  bool _isConditionRequired(
    FieldDefinition field,
    Map<String, dynamic> values,
  ) {
    final condition = _conditionFor(field.name);
    if (condition == null || field.required) return field.required;
    if (_conditionAuthorizationLoading ||
        _conditionAuthorizationFailed ||
        _conditionEvaluationFailed ||
        !_liveReadableConditionFields.containsAll(_conditionDependencies)) {
      return false;
    }
    try {
      return condition.isRequired(values, _fieldsByName);
    } on ContractError {
      _markConditionEvaluationUnavailable();
      return false;
    }
  }

  void _refreshConditionAuthorization() {
    final generation = ++_conditionAuthorizationGeneration;
    if (!_hasLocalFieldConditions || widget.previewOnly) {
      _conditionAuthorizationLoading = false;
      _conditionAuthorizationFailed = false;
      _conditionEvaluationFailed = false;
      _liveReadableConditionFields = widget.definition.fields
          .map((field) => field.name)
          .toSet();
      _authorizedConditionRecordValues = const {};
      return;
    }
    _conditionAuthorizationLoading = true;
    _conditionAuthorizationFailed = false;
    _conditionEvaluationFailed = false;
    _liveReadableConditionFields = const {};
    _authorizedConditionRecordValues = const {};
    final applications = _applications;
    final moduleId = widget.moduleId;
    final docTypeName = widget.definition.name;
    final record = widget.record;
    final scope = widget.scope;
    Future<void>.microtask(() async {
      try {
        if (!mounted || generation != _conditionAuthorizationGeneration) return;
        final readable = await applications.listReadableLocalFields(
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
        // Do not continue a superseded policy read into another workspace.
        if (!mounted || generation != _conditionAuthorizationGeneration) return;
        final currentRecord =
            record == null || record.authorityState != 'LOCAL_ONLY'
            ? null
            : await applications.getRecord(
                moduleId: moduleId,
                docTypeName: docTypeName,
                recordId: record.recordId,
                scope: scope,
              );
        if (!mounted || generation != _conditionAuthorizationGeneration) return;
        setState(() {
          _liveReadableConditionFields = readable;
          _authorizedConditionRecordValues = currentRecord?.values ?? const {};
          _conditionAuthorizationFailed =
              !_liveReadableConditionFields.containsAll(
                _conditionDependencies,
              ) ||
              (widget.record?.authorityState == 'LOCAL_ONLY' &&
                  currentRecord == null);
          _conditionAuthorizationLoading = false;
        });
      } on Object {
        if (!mounted || generation != _conditionAuthorizationGeneration) return;
        setState(() {
          _liveReadableConditionFields = const {};
          _authorizedConditionRecordValues = const {};
          _conditionAuthorizationFailed = true;
          _conditionAuthorizationLoading = false;
        });
      }
    });
  }

  void _loadActiveDataMappings() {
    final generation = ++_activeDataMappingGeneration;
    _activeDataMappings = const [];
    _activeDataMappingsUnavailable = false;
    _loadingActiveDataMappings =
        _canUseLocalMappingAction &&
        _formFields.any((field) => field.type == 'reference');
    if (!_loadingActiveDataMappings) return;
    final applications = _applications;
    final moduleId = widget.moduleId;
    final docTypeName = widget.definition.name;
    final scope = widget.scope;
    Future<void>.microtask(() async {
      try {
        final mappings = await applications.listActiveLocalDataMappings(
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
        );
        if (!mounted || generation != _activeDataMappingGeneration) return;
        setState(() {
          _activeDataMappings = List.unmodifiable(mappings);
          _loadingActiveDataMappings = false;
        });
      } on Object {
        if (!mounted || generation != _activeDataMappingGeneration) return;
        setState(() {
          _activeDataMappings = const [];
          _activeDataMappingsUnavailable = true;
          _loadingActiveDataMappings = false;
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeProjectionState();
    _loadNumberPreview();
    _loadReferences();
    _loadActiveDataMappings();
    _refreshConditionAuthorization();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _traceFocusProjection('lifecycle $state');
    if (state != AppLifecycleState.resumed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _traceFocusProjection('resumed frame');
    });
    final hasReferences = _formFields.any(
      (field) =>
          field.type == 'reference' ||
          (field.type == 'table' &&
              (field.childDocType?.fields.any(
                    (child) => child.type == 'reference',
                  ) ??
                  false)),
    );
    if (hasReferences) {
      _loadActiveDataMappings();
      _reloadReferencePresentation();
    }
    if (_hasLocalFieldConditions) _refreshConditionAuthorization();
    // Even a plain form must repaint if its bound session is no longer valid.
    if (mounted &&
        (hasReferences ||
            _hasLocalFieldConditions ||
            (_usesLocalEditProjection && _localEditPermissions == null))) {
      setState(() {});
    }
  }

  void _traceFocusProjection(String event) {
    assert(() {
      final session = widget.store.authenticatedLocalSession;
      debugPrint(
        '[VENTIO-FOCUS] form $event '
        'sessionPresent=${session != null} '
        'permissionSessionMatch=${identical(widget.record?.localFormPermissionSession, session)} '
        'localProjection=$_usesLocalEditProjection '
        'invalidated=$_authorizationInvalidated '
        'readable=${_effectiveReadableFields.length} '
        'writable=${_effectiveWritableFields.length}',
      );
      return true;
    }());
  }

  @override
  void didUpdateWidget(covariant DynamicRecordFormPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _traceFocusProjection('widget updated');
    if (_sameAuthorizedProjectionInputs(oldWidget, widget)) {
      _refreshConditionAuthorization();
      return;
    }
    _resetProjectionState();
    _refreshConditionAuthorization();
  }

  String? _childIdentityForForm(FieldDefinition field, Map row) {
    if (!_usesLocalEditProjection) {
      final identity = row[childRowIdentityKey];
      return identity is String ? identity : null;
    }
    if (_localEditPermissions == null) return null;
    final projectedRows = widget.record?.values[field.name];
    if (projectedRows is! List ||
        !projectedRows.any((candidate) => identical(candidate, row))) {
      return null;
    }
    return localFormChildIdentity(row, widget.store.authenticatedLocalSession);
  }

  void _initializeProjectionState() {
    _newRecordId = widget.initialRecordId;
    if (widget.record == null && widget.definition.namingSeries != null) {
      _newRecordId ??= createCommandId();
    }
    final creationDefaults = widget.record == null
        ? widget.store.defaultValuesForNewRecord(widget.definition)
        : const <String, dynamic>{};
    for (final field in _formFields) {
      final initialValues = widget.initialValues;
      final canRead =
          widget.previewOnly || _effectiveReadableFields.contains(field.name);
      final value = !canRead
          ? null
          : initialValues != null && initialValues.containsKey(field.name)
          ? initialValues[field.name]
          : widget.record != null &&
                widget.record!.values.containsKey(field.name)
          ? widget.record!.values[field.name]
          : creationDefaults[field.name];
      final displayValue =
          value == null && widget.definition.namingSeries?.field == field.name
          ? widget.hostProfile == null
                ? null
                : widget.definition.namingSeries!.provisionalName(_newRecordId!)
          : value;
      if (field.type == 'boolean') {
        _booleans[field.name] = displayValue as bool?;
      } else if (field.type == 'enum' || field.type == 'reference') {
        _selections[field.name] = displayValue as String?;
      } else if (field.type == 'table' && field.childDocType != null) {
        final child = field.childDocType!;
        final sourceRows = displayValue is List
            ? displayValue.whereType<Map>().toList()
            : [];
        final identities = [
          for (final row in sourceRows) _childIdentityForForm(field, row),
        ];
        _childRows[field.name] = [
          for (var index = 0; index < sourceRows.length; index++)
            {
              if (identities[index] != null)
                childRowIdentityKey: identities[index],
              for (final childField in child.fields)
                if (sourceRows[index].containsKey(childField.name))
                  childField.name: sourceRows[index][childField.name],
            },
        ];
        _childRowKeys[field.name] = List<Object>.generate(
          sourceRows.length,
          (index) => identities[index] ?? Object(),
        );
      } else if (field.type == 'table') {
        _controllers[field.name] = TextEditingController(
          text: displayValue == null ? '[]' : jsonEncode(displayValue),
        );
      } else {
        _controllers[field.name] = TextEditingController(
          text: displayValue?.toString() ?? '',
        );
      }
    }
    _initialControlValues = requireMap(
      jsonDecode(
        canonicalJson(_values(changedOnly: false, includeHidden: true)),
      ),
      'initial controls',
    );
    _initialDraftFingerprint = _draftFingerprint();
  }

  // Compare raw inputs so even invalid or incomplete edits are protected.
  // Derived values and allocated document-number previews are not user edits.
  String _draftFingerprint() {
    final input = <String, Object?>{};
    for (final field in _formFields) {
      if (field.readOnly ||
          field.calculation != null ||
          widget.definition.namingSeries?.field == field.name) {
        continue;
      }
      if (field.childDocType != null) {
        final derived = field.childDocType!.fields
            .where((child) => child.calculation != null)
            .map((child) => child.name)
            .toSet();
        input[field.name] = [
          for (final row in _childRows[field.name] ?? const [])
            Map<String, dynamic>.of(row)
              ..removeWhere((name, _) => derived.contains(name)),
        ];
      } else if (field.type == 'boolean') {
        input[field.name] = _booleans[field.name];
      } else if (field.type == 'reference' || field.type == 'enum') {
        input[field.name] = _selections[field.name];
      } else {
        input[field.name] = _controllers[field.name]?.text;
      }
    }
    return canonicalJson({
      'values': input,
      'replaceProtected': _replaceProtected.toList()..sort(),
    });
  }

  bool get _hasDraftChanges =>
      !_authorizationInvalidated &&
      !widget.previewOnly &&
      (widget.initialChangedFields.isNotEmpty ||
          _draftFingerprint() != _initialDraftFingerprint);

  Future<bool> _requestLeave() async {
    if (!mounted || _saving || _leaveDialogOpen) return false;
    final route = ModalRoute.of(context);
    final generation = _projectionGeneration;
    if (!_hasDraftChanges) {
      Navigator.of(context).pop(false);
      return true;
    }
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Unsaved record changes'),
          content: const Text('Save or discard your changes before leaving.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'stay'),
              child: const Text('Stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const Text('Discard changes'),
            ),
            if (_canSaveOperation)
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, 'save'),
                child: const Text('Save changes'),
              ),
          ],
        ),
      );
    } finally {
      _leaveDialogOpen = false;
    }
    if (!mounted ||
        generation != _projectionGeneration ||
        route?.isCurrent != true) {
      return false;
    }
    if (choice == 'discard') {
      Navigator.of(context).pop(false);
      return true;
    }
    if (choice == 'save') {
      await _save();
      return route?.isCurrent == false;
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveRoute)) {
      final isCurrent = route?.isCurrent == true;
      if (isCurrent && !_leaveRouteWasCurrent) {
        _reloadReferencePresentation();
      }
      _leaveRouteWasCurrent = isCurrent;
      return;
    }
    if (_leaveRoute != null) WorkspaceRouteLeaveGuard.unregister(_leaveRoute!);
    _leaveRoute = route;
    _leaveRouteWasCurrent = route?.isCurrent == true;
    if (route != null) WorkspaceRouteLeaveGuard.register(route, _requestLeave);
  }

  void _reloadReferencePresentation() {
    _references.clear();
    _referenceTitleMetadata.clear();
    unawaited(_loadReferences());
  }

  void _resetProjectionState() {
    _traceFocusProjection('reset projection');
    _projectionGeneration++;
    _referenceLoadGeneration++;
    _authorizationInvalidated = false;
    _authorizedConditionRecordValues = const {};
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _booleans.clear();
    _selections.clear();
    _references.clear();
    _referenceTitleMetadata.clear();
    _childRows.clear();
    _childRowKeys.clear();
    _replaceProtected.clear();
    _changedConditionInputs.clear();
    _initialControlValues = {};
    _loadingReferences = false;
    _saving = false;
    _activeDataMappingGeneration++;
    _activeDataMappings = const [];
    _loadingActiveDataMappings = false;
    _activeDataMappingsUnavailable = false;
    _selectedMappingReferenceField = null;
    _formKey = GlobalKey<FormState>();
    _initializeProjectionState();

    final generation = _projectionGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _projectionGeneration) return;
      _loadNumberPreview();
      _loadReferences();
      _loadActiveDataMappings();
    });
  }

  void _clearAuthorizationProjection() {
    _traceFocusProjection('clear authorization projection');
    _projectionGeneration++;
    _referenceLoadGeneration++;
    _authorizationInvalidated = true;
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _booleans.clear();
    _selections.clear();
    _references.clear();
    _referenceTitleMetadata.clear();
    _childRows.clear();
    _childRowKeys.clear();
    _replaceProtected.clear();
    _changedConditionInputs.clear();
    _initialControlValues = {};
    _loadingReferences = false;
    _saving = false;
    _activeDataMappingGeneration++;
    _activeDataMappings = const [];
    _loadingActiveDataMappings = false;
    _activeDataMappingsUnavailable = false;
    _selectedMappingReferenceField = null;
    _formKey = GlobalKey<FormState>();
  }

  List<DataMappingDefinition> _mappingsForReferenceField(
    FieldDefinition field,
  ) {
    if (field.type != 'reference' || field.referenceTo == null) {
      return const [];
    }
    final sourceModule = field.referenceModuleId ?? widget.moduleId;
    return List.unmodifiable(
      _activeDataMappings.where((mapping) {
        return mapping.rules.every((rule) {
          final reference = rule.reference;
          final target = rule.target;
          return reference.fieldName == field.name &&
              reference.moduleId == widget.moduleId &&
              reference.docTypeName == widget.definition.name &&
              reference.moduleId == target.moduleId &&
              reference.docTypeName == target.docTypeName &&
              reference.moduleId == widget.moduleId &&
              target.moduleId == widget.moduleId &&
              target.docTypeName == widget.definition.name &&
              rule.source.moduleId == sourceModule &&
              rule.source.docTypeName == field.referenceTo;
        });
      }),
    );
  }

  bool _hasUnrelatedFormChanges(String referenceField) {
    try {
      final current = _values(
        changedOnly: false,
        includeReadOnlySources: true,
        includeHidden: true,
      );
      final fields = <String>{...current.keys, ..._initialControlValues.keys};
      for (final name in fields) {
        if (name == referenceField) continue;
        if (canonicalJson(current[name]) !=
            canonicalJson(_initialControlValues[name])) {
          return true;
        }
      }
      return false;
    } on Object {
      return true;
    }
  }

  Widget _mappingActionForField(FieldDefinition field) {
    final selectedReference = _selections[field.name];
    final mappings = _mappingsForReferenceField(field);
    if (!_canUseLocalMappingAction ||
        !_isEditable(field) ||
        selectedReference == null) {
      return const SizedBox.shrink();
    }
    if (_loadingActiveDataMappings) return const SizedBox.shrink();
    if (_activeDataMappingsUnavailable || mappings.length != 1) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Text(context.ventioText('native.ui.s074_mapping_unavailable')),
      );
    }
    final mapping = mappings.single;
    final hasManualRefresh =
        mapping.rules.isNotEmpty &&
        mapping.rules.every(
          (rule) =>
              rule.semantics == DataMappingSemantics.live &&
              rule.refresh == DataMappingRefresh.manual,
        );
    final selectionAction = _selectedMappingReferenceField == field.name
        ? _mappingButton(
            field: field,
            keyName: 's074-apply-mapping-${field.name}',
            labelKey: 'native.ui.s074_apply_mapping',
            icon: Icons.input_outlined,
            onPressed: () => _applyLocalMapping(field, mapping),
          )
        : const SizedBox.shrink();
    final persistedReference = _initialControlValues[field.name];
    final referenceIsCurrent =
        canonicalJson(persistedReference) == canonicalJson(selectedReference);
    final refreshAction = hasManualRefresh && referenceIsCurrent
        ? _mappingButton(
            field: field,
            keyName: 's074-refresh-mapping-${field.name}',
            labelKey: 'native.ui.s074_refresh_mapping',
            icon: Icons.refresh,
            onPressed: () => _refreshLocalMapping(field, mapping),
          )
        : const SizedBox.shrink();
    if (selectionAction is SizedBox && refreshAction is SizedBox) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Wrap(spacing: 8, children: [selectionAction, refreshAction]),
    );
  }

  Widget _mappingButton({
    required FieldDefinition field,
    required String keyName,
    required String labelKey,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    final hasUnrelatedChanges = _hasUnrelatedFormChanges(field.name);
    return TextButton.icon(
      key: ValueKey(keyName),
      onPressed:
          _loadingActiveDataMappings ||
              _activeDataMappingsUnavailable ||
              hasUnrelatedChanges ||
              _saving
          ? null
          : onPressed,
      icon: Icon(icon),
      label: Text(context.ventioText(labelKey)),
    );
  }

  Future<void> _applyLocalMapping(
    FieldDefinition field,
    DataMappingDefinition mapping,
  ) async {
    final record = widget.record;
    final selectedReferenceId = _selections[field.name];
    final sourceOptions = _references[field.name]
        ?.where((candidate) => candidate.recordId == selectedReferenceId)
        .toList(growable: false);
    if (!_canUseLocalMappingAction ||
        record == null ||
        selectedReferenceId == null ||
        sourceOptions == null ||
        sourceOptions.length != 1 ||
        _hasUnrelatedFormChanges(field.name)) {
      _message('native.ui.s074_mapping_unavailable');
      return;
    }
    final listedSource = sourceOptions.single;
    if (listedSource.isDeleted ||
        listedSource.authorityState != 'LOCAL_ONLY' ||
        listedSource.moduleId != (field.referenceModuleId ?? widget.moduleId) ||
        listedSource.docTypeName != field.referenceTo ||
        !_sameScope(listedSource.scope, widget.scope)) {
      _message('native.ui.s074_mapping_unavailable');
      return;
    }
    final generation = _projectionGeneration;
    setState(() => _saving = true);
    try {
      final currentTarget = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: record.recordId,
        scope: widget.scope,
      );
      if (!mounted || generation != _projectionGeneration) return;
      if (currentTarget == null ||
          currentTarget.isDeleted ||
          currentTarget.authorityState != 'LOCAL_ONLY' ||
          currentTarget.recordId != record.recordId ||
          !identical(
            currentTarget.localFormPermissionSession,
            widget.store.authenticatedLocalSession,
          ) ||
          !(currentTarget.localFormPermissions?.writableFields.contains(
                field.name,
              ) ??
              false) ||
          !_sameScope(currentTarget.scope, widget.scope) ||
          currentTarget.revision != record.revision) {
        _message('native.ui.s074_mapping_unavailable');
        return;
      }
      final selectedSource = await _applications.getRecord(
        moduleId: field.referenceModuleId ?? widget.moduleId,
        docTypeName: field.referenceTo!,
        recordId: selectedReferenceId,
        scope: widget.scope,
      );
      if (!mounted || generation != _projectionGeneration) return;
      final currentSession = widget.store.authenticatedLocalSession;
      if (currentSession == null ||
          !identical(
            currentTarget.localFormPermissionSession,
            currentSession,
          ) ||
          selectedSource == null ||
          selectedSource.recordId != selectedReferenceId ||
          selectedSource.isDeleted ||
          selectedSource.authorityState != 'LOCAL_ONLY' ||
          !identical(
            selectedSource.localFormPermissionSession,
            currentSession,
          ) ||
          selectedSource.moduleId !=
              (field.referenceModuleId ?? widget.moduleId) ||
          selectedSource.docTypeName != field.referenceTo ||
          !_sameScope(selectedSource.scope, widget.scope)) {
        _message('native.ui.s074_mapping_unavailable');
        return;
      }
      await _applications.selectLocalDataMappingReference(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        mappingId: mapping.id,
        mappingVersion: 1,
        targetRecordId: record.recordId,
        scope: widget.scope,
        expectedTargetRevision: currentTarget.revision,
        expectedSourceRevision: selectedSource.revision,
        selectedReferenceRecordId: selectedReferenceId,
      );
      if (!mounted || generation != _projectionGeneration) return;
      Navigator.pop(context, true);
    } on Object catch (error) {
      if (!mounted || generation != _projectionGeneration) return;
      if (_isLocalAuthorizationFailure(error)) {
        _clearAuthorizationProjection();
        Navigator.pop(context, false);
        return;
      }
      _message('native.ui.s074_mapping_unavailable');
    } finally {
      if (mounted && generation == _projectionGeneration) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _refreshLocalMapping(
    FieldDefinition field,
    DataMappingDefinition mapping,
  ) async {
    final record = widget.record;
    final selectedReferenceId = _selections[field.name];
    final source = _references[field.name]
        ?.where((candidate) => candidate.recordId == selectedReferenceId)
        .toList(growable: false);
    if (!_canUseLocalMappingAction ||
        record == null ||
        selectedReferenceId == null ||
        canonicalJson(_initialControlValues[field.name]) !=
            canonicalJson(selectedReferenceId) ||
        source == null ||
        source.length != 1 ||
        _hasUnrelatedFormChanges(field.name)) {
      _message('native.ui.s074_mapping_unavailable');
      return;
    }
    final listedSource = source.single;
    if (listedSource.isDeleted ||
        listedSource.authorityState != 'LOCAL_ONLY' ||
        listedSource.moduleId != (field.referenceModuleId ?? widget.moduleId) ||
        listedSource.docTypeName != field.referenceTo ||
        !_sameScope(listedSource.scope, widget.scope)) {
      _message('native.ui.s074_mapping_unavailable');
      return;
    }
    final generation = _projectionGeneration;
    setState(() => _saving = true);
    try {
      final currentTarget = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: record.recordId,
        scope: widget.scope,
      );
      if (!mounted || generation != _projectionGeneration) return;
      if (currentTarget == null ||
          currentTarget.isDeleted ||
          currentTarget.authorityState != 'LOCAL_ONLY' ||
          currentTarget.recordId != record.recordId ||
          !identical(
            currentTarget.localFormPermissionSession,
            widget.store.authenticatedLocalSession,
          ) ||
          !mapping.rules.every(
            (rule) =>
                currentTarget.localFormPermissions?.writableFields.contains(
                  rule.target.fieldName,
                ) ??
                false,
          ) ||
          !_sameScope(currentTarget.scope, widget.scope) ||
          currentTarget.revision != record.revision ||
          currentTarget.values[field.name] != selectedReferenceId) {
        _message('native.ui.s074_mapping_unavailable');
        return;
      }
      // Reference list rows are presentation projections, not current
      // form-permission tokens. Reauthorize the exact source at action time.
      final selectedSource = await _applications.getRecord(
        moduleId: field.referenceModuleId ?? widget.moduleId,
        docTypeName: field.referenceTo!,
        recordId: selectedReferenceId,
        scope: widget.scope,
      );
      if (!mounted || generation != _projectionGeneration) return;
      final currentSession = widget.store.authenticatedLocalSession;
      if (currentSession == null ||
          !identical(
            currentTarget.localFormPermissionSession,
            currentSession,
          ) ||
          selectedSource == null ||
          selectedSource.recordId != selectedReferenceId ||
          selectedSource.isDeleted ||
          selectedSource.authorityState != 'LOCAL_ONLY' ||
          !identical(
            selectedSource.localFormPermissionSession,
            currentSession,
          ) ||
          selectedSource.moduleId !=
              (field.referenceModuleId ?? widget.moduleId) ||
          selectedSource.docTypeName != field.referenceTo ||
          !_sameScope(selectedSource.scope, widget.scope) ||
          !mapping.rules.every(
            (rule) =>
                selectedSource.localFormPermissions?.readableFields.contains(
                  rule.source.fieldName,
                ) ??
                false,
          )) {
        _message('native.ui.s074_mapping_unavailable');
        return;
      }
      await _applications.refreshLocalDataMapping(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        mappingId: mapping.id,
        mappingVersion: 1,
        targetRecordId: record.recordId,
        scope: widget.scope,
        expectedTargetRevision: currentTarget.revision,
        expectedSourceRevision: selectedSource.revision,
        selectedReferenceRecordId: selectedReferenceId,
      );
      if (!mounted || generation != _projectionGeneration) return;
      Navigator.pop(context, true);
    } on Object catch (error) {
      if (!mounted || generation != _projectionGeneration) return;
      if (_isLocalAuthorizationFailure(error)) {
        _clearAuthorizationProjection();
        Navigator.pop(context, false);
        return;
      }
      _message('native.ui.s074_mapping_unavailable');
    } finally {
      if (mounted && generation == _projectionGeneration) {
        setState(() => _saving = false);
      }
    }
  }

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;

  bool _isLocalAuthorizationFailure(Object error) =>
      error is ExtensionStoreException &&
      const {
        'LOCAL_AUTH_REQUIRED',
        'LOCAL_PERMISSION_DENIED',
        'LOCAL_OWNER_REQUIRED',
        'LOCAL_FIELD_PERMISSION_DENIED',
      }.contains(error.code);

  bool _sameAuthorizedProjectionInputs(
    DynamicRecordFormPage previous,
    DynamicRecordFormPage next,
  ) {
    if (previous.moduleId != next.moduleId ||
        previous.previewOnly != next.previewOnly ||
        previous.initialRecordId != next.initialRecordId ||
        previous.scope.organizationId != next.scope.organizationId ||
        previous.scope.companyId != next.scope.companyId ||
        previous.scope.branchId != next.scope.branchId ||
        !identical(previous.store, next.store) ||
        !identical(previous.applicationService, next.applicationService) ||
        !identical(previous.referenceLoader, next.referenceLoader) ||
        !identical(previous.hostProfile, next.hostProfile) ||
        canonicalJson(_definitionProjectionData(previous.definition)) !=
            canonicalJson(_definitionProjectionData(next.definition)) ||
        canonicalJson(previous.initialValues) !=
            canonicalJson(next.initialValues) ||
        _fieldSetKey(previous.initialChangedFields) !=
            _fieldSetKey(next.initialChangedFields) ||
        _fieldSetKey(previous.readableFields) !=
            _fieldSetKey(next.readableFields) ||
        _fieldSetKey(previous.writableFields) !=
            _fieldSetKey(next.writableFields) ||
        _fieldSetKey(previous.creatableFields) !=
            _fieldSetKey(next.creatableFields)) {
      return false;
    }

    final oldRecord = previous.record;
    final newRecord = next.record;
    if (oldRecord == null || newRecord == null) {
      return oldRecord == null && newRecord == null;
    }
    return oldRecord.recordId == newRecord.recordId &&
        oldRecord.moduleId == newRecord.moduleId &&
        oldRecord.docTypeName == newRecord.docTypeName &&
        oldRecord.scope.organizationId == newRecord.scope.organizationId &&
        oldRecord.scope.companyId == newRecord.scope.companyId &&
        oldRecord.scope.branchId == newRecord.scope.branchId &&
        oldRecord.schemaVersion == newRecord.schemaVersion &&
        oldRecord.revision == newRecord.revision &&
        oldRecord.updatedAtUtc == newRecord.updatedAtUtc &&
        oldRecord.hostRevision == newRecord.hostRevision &&
        oldRecord.pendingCommandId == newRecord.pendingCommandId &&
        oldRecord.authorityState == newRecord.authorityState &&
        oldRecord.documentStatus == newRecord.documentStatus &&
        oldRecord.isDeleted == newRecord.isDeleted &&
        oldRecord.conflictRevision == newRecord.conflictRevision &&
        canonicalJson(oldRecord.values) == canonicalJson(newRecord.values) &&
        canonicalJson(oldRecord.conflictValues) ==
            canonicalJson(newRecord.conflictValues) &&
        _fieldSetKey(oldRecord.readableFields) ==
            _fieldSetKey(newRecord.readableFields) &&
        _fieldSetKey(oldRecord.writableFields) ==
            _fieldSetKey(newRecord.writableFields) &&
        _fieldSetKey(oldRecord.creatableFields) ==
            _fieldSetKey(newRecord.creatableFields) &&
        identical(
          oldRecord.localFormPermissionSession,
          newRecord.localFormPermissionSession,
        ) &&
        _fieldSetKey(oldRecord.localFormPermissions?.readableFields) ==
            _fieldSetKey(newRecord.localFormPermissions?.readableFields) &&
        _fieldSetKey(oldRecord.localFormPermissions?.writableFields) ==
            _fieldSetKey(newRecord.localFormPermissions?.writableFields) &&
        _fieldSetKey(oldRecord.localFormPermissions?.creatableFields) ==
            _fieldSetKey(newRecord.localFormPermissions?.creatableFields);
  }

  String? _fieldSetKey(Iterable<String>? fields) {
    if (fields == null) return null;
    final sorted = fields.toList()..sort();
    return canonicalJson(sorted);
  }

  Map<String, dynamic> _definitionProjectionData(
    DocTypeDefinition definition,
  ) => {
    'name': definition.name,
    'moduleId': definition.moduleId,
    'schemaVersion': definition.schemaVersion,
    'titleField': definition.titleField,
    'operations': definition.operations,
    'formFields': definition.formFields,
    'formFieldConditions': [
      for (final condition in definition.formFieldConditions)
        condition.toJson(),
    ],
    'hierarchyParentField': definition.hierarchy?.parentField,
    'fields': [
      for (final field in definition.fields)
        {
          'name': field.name,
          'type': field.type,
          'readOnly': field.readOnly,
          'required': field.required,
          'readPermission': field.readPermission,
          'writePermission': field.writePermission,
          'referenceTo': field.referenceTo,
          'enumValues': field.enumValues,
          'calculation': field.calculation?.toJson(),
          'childFields': field.childDocType == null
              ? null
              : [
                  for (final child in field.childDocType!.fields)
                    {
                      'name': child.name,
                      'type': child.type,
                      'readOnly': child.readOnly,
                      'readPermission': child.readPermission,
                      'writePermission': child.writePermission,
                      'referenceTo': child.referenceTo,
                      'calculation': child.calculation?.toJson(),
                    },
                ],
        },
    ],
  };

  Future<void> _loadNumberPreview() async {
    final generation = _projectionGeneration;
    final series = widget.definition.namingSeries;
    if (widget.previewOnly ||
        widget.record != null ||
        widget.hostProfile != null ||
        series == null) {
      return;
    }
    try {
      final preview = await _applications.previewDocumentNumber(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
      );
      if (!mounted || generation != _projectionGeneration || preview == null) {
        return;
      }
      _controllers[series.field]?.text = preview;
      _initialControlValues[series.field] = preview;
      setState(() {});
    } on Object {
      // The display remains empty if metadata is not active yet; allocation
      // still happens only in the record-create transaction.
    }
  }

  @override
  void dispose() {
    if (_leaveRoute != null) WorkspaceRouteLeaveGuard.unregister(_leaveRoute!);
    WidgetsBinding.instance.removeObserver(this);
    _conditionAuthorizationGeneration++;
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadReferences() async {
    final generation = _projectionGeneration;
    final referenceGeneration = ++_referenceLoadGeneration;
    bool isCurrent() =>
        mounted &&
        generation == _projectionGeneration &&
        referenceGeneration == _referenceLoadGeneration;
    final references = <({String key, String moduleId, String docType})>[];
    for (final field in _formFields) {
      if (field.type == 'reference') {
        references.add((
          key: field.name,
          moduleId: field.referenceModuleId ?? widget.moduleId,
          docType: field.referenceTo!,
        ));
      }
      if (field.type == 'table') {
        for (final childField
            in field.childDocType?.fields ?? const <FieldDefinition>[]) {
          if (childField.type == 'reference') {
            references.add((
              key: '${field.name}.${childField.name}',
              moduleId: childField.referenceModuleId ?? widget.moduleId,
              docType: childField.referenceTo!,
            ));
          }
        }
      }
    }
    if (references.isEmpty) return;
    setState(() => _loadingReferences = true);
    try {
      for (final reference in references) {
        if (!widget.previewOnly) {
          await _loadReferenceTitleMetadata(
            reference,
            generation,
            referenceGeneration,
          );
          if (!isCurrent()) return;
        }
        if (widget.previewOnly) {
          final loader = widget.referenceLoader;
          final records = loader == null
              ? const <LocalExtensionRecord>[]
              : await loader(reference.docType);
          if (!isCurrent()) return;
          _references[reference.key] = records;
        } else if (widget.referenceLoader != null) {
          final records = await widget.referenceLoader!(reference.docType);
          if (!isCurrent()) return;
          _references[reference.key] = records;
        } else if (widget.definition.hierarchy?.parentField == reference.key &&
            reference.moduleId == widget.moduleId) {
          final records = await _applications.listHierarchyParentCandidates(
            moduleId: widget.moduleId,
            docTypeName: widget.definition.name,
            scope: widget.scope,
            currentRecordId: widget.record?.recordId ?? _newRecordId,
          );
          if (!isCurrent()) return;
          _references[reference.key] = records;
        } else {
          final records = await _applications.listRecords(
            moduleId: reference.moduleId,
            docTypeName: reference.docType,
            scope: widget.scope,
            limit: 500,
          );
          if (!isCurrent()) return;
          final selectedId = _selections[reference.key];
          if (selectedId != null &&
              !records.any((record) => record.recordId == selectedId)) {
            try {
              final selectedRecord = await _applications.getRecord(
                moduleId: reference.moduleId,
                docTypeName: reference.docType,
                recordId: selectedId,
                scope: widget.scope,
              );
              if (!isCurrent()) return;
              _references[reference.key] = [...records, ?selectedRecord];
            } on Object {
              if (!isCurrent()) return;
              _references[reference.key] = records;
            }
          } else {
            _references[reference.key] = records;
          }
        }
      }
    } catch (_) {
      // A reference list can be empty in a preview; saving still validates it.
    } finally {
      if (isCurrent()) {
        setState(() => _loadingReferences = false);
      }
    }
  }

  Future<void> _loadReferenceTitleMetadata(
    ({String key, String moduleId, String docType}) reference,
    int generation,
    int referenceGeneration,
  ) async {
    bool isCurrent() =>
        mounted &&
        generation == _projectionGeneration &&
        referenceGeneration == _referenceLoadGeneration;
    final typeKey = (reference.moduleId, reference.docType);
    if (_referenceTitleMetadata.containsKey(typeKey)) return;
    try {
      final raw = await _applications.getDocType(
        reference.moduleId,
        reference.docType,
      );
      if (!isCurrent()) return;
      if (raw == null) {
        _referenceTitleMetadata[typeKey] =
            const _ReferenceTitleMetadata.unavailable();
        return;
      }
      final rawUi = raw['ui'];
      final explicitTitleField = rawUi is Map && rawUi['titleField'] != null;
      final definition = DocTypeDefinition.fromJson(raw);
      if (definition.moduleId != reference.moduleId ||
          definition.name != reference.docType) {
        _referenceTitleMetadata[typeKey] =
            const _ReferenceTitleMetadata.unavailable();
        return;
      }
      _referenceTitleMetadata[typeKey] = _ReferenceTitleMetadata(
        schemaVersion: definition.schemaVersion,
        titleField: definition.titleField,
        explicitTitleField: explicitTitleField,
      );
    } on Object {
      if (!isCurrent()) return;
      // Without current authorized metadata, do not guess which readable field
      // the target owner selected as its display title.
      _referenceTitleMetadata[typeKey] =
          const _ReferenceTitleMetadata.unavailable();
    }
  }

  String? _referenceTitle(LocalExtensionRecord record) {
    if (widget.previewOnly) return runtimeRecordTitle(record);
    final metadata =
        _referenceTitleMetadata[(record.moduleId, record.docTypeName)];
    if (metadata == null || !metadata.available) return null;
    if (record.schemaVersion != metadata.schemaVersion &&
        metadata.explicitTitleField) {
      return null;
    }
    return runtimeRecordTitle(
      record,
      preferredField: record.schemaVersion == metadata.schemaVersion
          ? metadata.titleField
          : null,
      requirePreferredField: metadata.explicitTitleField,
    );
  }

  Map<String, dynamic> _values({
    bool changedOnly = true,
    bool includeReadOnlySources = false,
    bool includeHidden = false,
  }) {
    final values = <String, dynamic>{};
    for (final field in _formFields) {
      if (!includeHidden && !_conditionState(field).visible) continue;
      if (!includeHidden &&
          !_isEditable(field) &&
          !(includeReadOnlySources &&
              field.calculation == null &&
              _effectiveReadableFields.contains(field.name))) {
        continue;
      }
      if (includeHidden &&
          !widget.previewOnly &&
          !_effectiveReadableFields.contains(field.name) &&
          !_replaceProtected.contains(field.name)) {
        continue;
      }
      if (widget.record != null &&
          !_effectiveReadableFields.contains(field.name) &&
          !_replaceProtected.contains(field.name)) {
        continue;
      }
      if (field.type == 'table' && field.childDocType != null) {
        values[field.name] = [
          for (final row in _childRows[field.name] ?? const [])
            Map<String, dynamic>.of(row),
        ];
        continue;
      }
      if (field.type == 'boolean') {
        values[field.name] = _booleans[field.name];
      } else if (field.type == 'enum' || field.type == 'reference') {
        values[field.name] = _selections[field.name];
      } else {
        final raw = _controllers[field.name]!.text.trim();
        if (raw.isEmpty) {
          values[field.name] = null;
        } else if (field.type == 'table') {
          try {
            values[field.name] = jsonDecode(raw);
          } on FormatException {
            values[field.name] = raw;
          }
        } else if (field.type == 'integer') {
          values[field.name] = int.tryParse(raw);
        } else if (field.type == 'decimal') {
          values[field.name] = num.tryParse(raw);
        } else {
          values[field.name] = raw;
        }
      }
    }
    if (changedOnly && widget.record != null) {
      if (widget.submitGovernedDraft != null) {
        values.removeWhere(
          (name, value) =>
              _effectiveReadableFields.contains(name) &&
              !widget.initialChangedFields.contains(name) &&
              canonicalJson(value) ==
                  canonicalJson(_initialControlValues[name]),
        );
      } else {
        // An absent optional field on a historical record must remain absent
        // when the user edits an unrelated field.
        values.removeWhere(
          (name, value) =>
              !widget.record!.values.containsKey(name) &&
              canonicalJson(value) ==
                  canonicalJson(_initialControlValues[name]),
        );
      }
    }
    return values;
  }

  // Local storage calculates these fields after checking the supplied input
  // permissions. Never send computed values as user-authored writes.
  Map<String, dynamic> _withoutDerivedWrites(Map<String, dynamic> values) {
    final input = Map<String, dynamic>.of(values);
    for (final field in widget.definition.fields) {
      if (field.calculation != null) {
        input.remove(field.name);
      } else if (field.childDocType != null && input[field.name] is List) {
        input[field.name] = [
          for (final row in input[field.name] as List)
            if (row is Map)
              Map<String, dynamic>.from(row)..removeWhere(
                (name, _) => field.childDocType!.fields.any(
                  (child) => child.name == name && child.calculation != null,
                ),
              )
            else
              row,
        ];
      }
    }
    return input;
  }

  Future<void> _save() async {
    if (widget.previewOnly || _saving) return;
    final generation = _projectionGeneration;
    final operation = widget.record == null ? 'create' : 'update';
    if (!widget.definition.operations.contains(operation)) {
      _message('native.ui.form_operation_not_declared');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final localStandaloneWrite =
        widget.submitGovernedDraft == null &&
        widget.hostProfile == null &&
        widget.store.enforceLocalIdentity;
    // A governed patch may omit protected dependencies. Only the Host can
    // calculate against their stored values; the client never guesses them.
    Map<String, dynamic> values;
    try {
      if (widget.submitGovernedDraft != null || localStandaloneWrite) {
        // Local storage merges existing values and applies defaults and
        // calculations authoritatively. CalculateValues on this sparse UI
        // input would reject readable read-only dependencies omitted from
        // the writable payload before that trusted merge can occur.
        values = _values();
      } else {
        values = widget.definition.calculateValues(
          _values(),
          applyDefaults: false,
        );
      }
    } on ContractError {
      _message('native.ui.correct_form_errors_before_saving');
      return;
    }
    if (widget.submitGovernedDraft != null &&
        widget.record != null &&
        values.isEmpty) {
      _message('native.ui.no_record_changes');
      return;
    }
    final issues = localStandaloneWrite
        ? const <String>[]
        : widget.definition.validatePayload(
            values,
            partial:
                widget.record != null || widget.submitGovernedDraft != null,
          );
    final conditionValues = _conditionValues()..addAll(values);
    final missingConditionallyRequired = _formFields.any((field) {
      final state = _conditionState(field);
      if (!state.visible || !state.required) return false;
      final value = conditionValues[field.name];
      return value == null ||
          (value is String && value.trim().isEmpty) ||
          (value is List && value.isEmpty);
    });
    if (!localStandaloneWrite &&
        (issues.isNotEmpty || missingConditionallyRequired)) {
      _message('native.ui.correct_form_errors_before_saving');
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.submitGovernedDraft != null) {
        await widget.submitGovernedDraft!(
          widget.record?.recordId ?? _newRecordId ?? createCommandId(),
          values,
        );
        if (!mounted || generation != _projectionGeneration) return;
        if (mounted) Navigator.pop(context, true);
        return;
      }
      final localInput =
          widget.hostProfile == null && widget.store.enforceLocalIdentity
          ? _withoutDerivedWrites(values)
          : values;
      late final LocalExtensionRecord saved;
      if (widget.record == null) {
        final recordId = localStandaloneWrite
            ? (_newRecordId ??= createCommandId())
            : _newRecordId ?? createCommandId();
        saved = await _applications.createRecord(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          scope: widget.scope,
          values: localInput,
          recordId: recordId,
          readableFields: _effectiveReadableFields,
          writableFields: _effectiveWritableFields,
          creatableFields: _effectiveCreatableFields,
        );
      } else {
        saved = await _applications.updateRecord(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          recordId: widget.record!.recordId,
          scope: widget.scope,
          expectedRevision: widget.record!.revision,
          values: localInput,
          // Local UI rights must never become persisted Host policy masks.
          readableFields: _usesLocalEditProjection
              ? widget.record!.readableFields
              : _effectiveReadableFields,
          writableFields: _usesLocalEditProjection
              ? widget.record!.writableFields
              : _effectiveWritableFields,
          creatableFields: _usesLocalEditProjection
              ? widget.record!.creatableFields
              : _effectiveCreatableFields,
        );
      }
      if (!mounted || generation != _projectionGeneration) return;
      try {
        await queueDynamicRecordCommand(
          queue: widget.queue,
          store: widget.store,
          profile: widget.hostProfile,
          record: saved,
          moduleVersion: widget.moduleVersion,
          definition: widget.definition,
          values: values,
        );
      } catch (_) {
        if (generation != _projectionGeneration) return;
        _message('native.ui.saved_record_needs_queue_recovery');
      }
      if (!mounted || generation != _projectionGeneration) return;
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted || generation != _projectionGeneration) return;
      if (_isLocalAuthorizationFailure(error)) {
        _clearAuthorizationProjection();
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        } else {
          setState(() {});
        }
        return;
      }
      final errorCode = switch (error) {
        ExtensionStoreException(:final code) => code,
        ContractError(:final code) => code,
        _ => null,
      };
      final messageKey = localStandaloneWrite
          ? switch (errorCode) {
              'INVALID_CALCULATION' =>
                'native.ui.record_save_calculation_unavailable',
              'INVALID_RECORD' => 'native.ui.record_save_validation_failed',
              'REVISION_CONFLICT' => 'native.ui.record_save_revision_conflict',
              'UNIQUE_CONSTRAINT_VIOLATION' =>
                'native.ui.record_save_duplicate',
              _ => 'native.ui.form_save_failed',
            }
          : 'native.ui.form_save_failed';
      _message(messageKey);
    } finally {
      if (mounted && generation == _projectionGeneration) {
        setState(() => _saving = false);
      }
    }
  }

  void _message(String key) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: VentioText(key)));
  }

  @override
  Widget build(BuildContext context) {
    if (_authorizationInvalidated) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.ventioText('native.ui.form_save_failed')),
          ),
        ),
      );
    }
    if (_hasLocalFieldConditions &&
        !_conditionAuthorizationLoading &&
        !_conditionAuthorizationFailed &&
        !_conditionEvaluationFailed) {
      for (final condition in widget.definition.formFieldConditions) {
        final field = _fieldsByName[condition.field];
        if (field != null) _conditionState(field);
      }
    }
    if (_conditionAuthorizationFailed || _conditionEvaluationFailed) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.ventioText('native.ui.form_save_failed')),
          ),
        ),
      );
    }
    final editing = widget.record != null;
    final canSave = _canSaveOperation;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            editing
                ? context.ventioText(
                    'native.ui.edit_document',
                    params: {
                      'label': context.extensionMetadataText(
                        widget.definition.labelKey,
                        widget.definition.label,
                      ),
                    },
                  )
                : context.ventioText(
                    'native.ui.new_document',
                    params: {
                      'label': context.extensionMetadataText(
                        widget.definition.labelKey,
                        widget.definition.label,
                      ),
                    },
                  ),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  RuntimeLocalOnlyNotice(
                    title: widget.previewOnly
                        ? context.ventioText('native.ui.preview_form')
                        : widget.record?.authorityState == 'HOST_ACCEPTED'
                        ? context.ventioText(
                            'native.ui.host_record_local_edits',
                          )
                        : context.ventioText(
                            'native.ui.provisional_device_record',
                          ),
                    body: widget.previewOnly
                        ? context.ventioText(
                            'native.ui.form_preview_cannot_save',
                          )
                        : widget.record?.authorityState == 'HOST_ACCEPTED'
                        ? context.ventioText(
                            'native.ui.host_record_revision_notice',
                            params: {
                              'revision':
                                  widget.record!.hostRevision ??
                                  widget.record!.revision,
                            },
                          )
                        : context.ventioText(
                            'native.ui.provisional_record_notice',
                          ),
                    icon: widget.previewOnly
                        ? Icons.preview_outlined
                        : Icons.save_outlined,
                  ),
                  const SizedBox(height: 20),
                  if (widget.definition.formSections.isEmpty)
                    for (final field in _formFields.where(
                      _isConditionFieldVisible,
                    )) ...[
                      _protectedFieldInput(field),
                      _mappingActionForField(field),
                      const SizedBox(height: 14),
                    ]
                  else
                    for (final section in widget.definition.formSections)
                      if (_formFields.any(
                        (field) =>
                            section.fields.contains(field.name) &&
                            _isConditionFieldVisible(field),
                      )) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: Text(
                            context.extensionMetadataText(
                              section.labelKey,
                              section.label,
                            ),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        for (final field in _formFields.where(
                          (field) =>
                              section.fields.contains(field.name) &&
                              _isConditionFieldVisible(field),
                        )) ...[
                          _protectedFieldInput(field),
                          _mappingActionForField(field),
                          const SizedBox(height: 14),
                        ],
                      ],
                  if (_loadingReferences) const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const ValueKey('dynamic-record-form-save'),
                      onPressed: _saving || widget.previewOnly || !canSave
                          ? null
                          : _save,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(
                        widget.previewOnly
                            ? context.ventioText('native.ui.preview_only')
                            : !canSave
                            ? context.ventioText(
                                'native.ui.operation_not_declared',
                              )
                            : _saving
                            ? context.ventioText('native.ui.saving')
                            : editing
                            ? context.ventioText('native.ui.save_changes')
                            : context.ventioText('native.ui.save_on_device'),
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

  String _childReferenceKey(
    FieldDefinition tableField,
    FieldDefinition field,
  ) => '${tableField.name}.${field.name}';

  Widget _protectedFieldInput(FieldDefinition field) {
    if (widget.record == null ||
        _effectiveReadableFields.contains(field.name) ||
        widget.previewOnly) {
      return _fieldInput(field, editable: _isEditable(field));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          title: VentioText(
            'native.wave2.replace_protected_c247301c',
            params: {
              'v0': (context.extensionMetadataText(
                field.labelKey,
                field.label,
              )),
            },
          ),
          subtitle: const VentioText(
            'native.wave2.the_current_value_is_hidden_leave_unchecked_to_p_7a471b1e',
          ),
          value: _replaceProtected.contains(field.name),
          onChanged: _isEditable(field) && !_saving
              ? (value) => setState(() {
                  if (value == true) {
                    _replaceProtected.add(field.name);
                  } else {
                    _replaceProtected.remove(field.name);
                  }
                })
              : null,
        ),
        if (_replaceProtected.contains(field.name))
          _fieldInput(field, editable: true),
      ],
    );
  }

  void _addChildRow(FieldDefinition tableField) {
    final child = tableField.childDocType!;
    final rows = _childRows[tableField.name] ??= [];
    if (rows.length >= 500) return;
    setState(() {
      rows.add(widget.store.defaultValuesForNewChildRow(child));
      (_childRowKeys[tableField.name] ??= []).add(Object());
      _refreshCalculatedValues();
    });
  }

  void _moveChildRow(FieldDefinition tableField, int index, int delta) {
    final rows = _childRows[tableField.name]!;
    final destination = index + delta;
    if (destination < 0 || destination >= rows.length) return;
    setState(() {
      final row = rows.removeAt(index);
      rows.insert(destination, row);
      final keys = _childRowKeys[tableField.name]!;
      keys.insert(destination, keys.removeAt(index));
      _refreshCalculatedValues();
    });
  }

  void _removeChildRow(FieldDefinition tableField, int index) {
    setState(() {
      _childRows[tableField.name]!.removeAt(index);
      _childRowKeys[tableField.name]!.removeAt(index);
      _refreshCalculatedValues();
    });
  }

  void _setChildValue(
    FieldDefinition tableField,
    int rowIndex,
    FieldDefinition childField,
    dynamic value,
  ) {
    _childRows[tableField.name]![rowIndex][childField.name] = value;
    _refreshCalculatedValues();
  }

  void _refreshCalculatedValues() {
    _refreshConditionAuthorization();
    if (widget.submitGovernedDraft != null) return;
    try {
      final values = _values(
        changedOnly: false,
        includeReadOnlySources: true,
        includeHidden: true,
      );
      final childTables = widget.definition.fields
          .where((field) => field.childDocType != null)
          .toList(growable: false);
      for (final tableField in childTables) {
        values[tableField.name] = [
          for (final row in _childRows[tableField.name] ?? const [])
            Map<String, dynamic>.of(row),
        ];
      }
      final calculated = widget.definition.calculateValues(
        values,
        applyDefaults: false,
      );
      for (final tableField in childTables) {
        final rows = calculated[tableField.name];
        if (rows is! List) continue;
        _childRows[tableField.name] = rows
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
      }
      for (final field in widget.definition.fields.where(
        (item) => item.calculation != null,
      )) {
        final controller = _controllers[field.name];
        final value = calculated[field.name];
        if (controller != null &&
            value != null &&
            controller.text != '$value') {
          controller.text = '$value';
        }
      }
    } on ContractError {
      for (final tableField in widget.definition.fields.where(
        (field) => field.childDocType != null,
      )) {
        final calculatedFields = tableField.childDocType!.fields.where(
          (field) => field.calculation != null,
        );
        for (final row in _childRows[tableField.name] ?? const []) {
          for (final field in calculatedFields) {
            row.remove(field.name);
          }
        }
      }
      for (final field in widget.definition.fields.where(
        (item) => item.calculation != null,
      )) {
        _controllers[field.name]?.clear();
      }
    }
  }

  dynamic _parseChildValue(FieldDefinition field, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (field.type) {
      'integer' => int.tryParse(value) ?? value,
      'decimal' => num.tryParse(value) ?? value,
      _ => value,
    };
  }

  String? _validateChildValue(FieldDefinition field, dynamic value) {
    if (field.calculation != null) return null;
    if (value == null || (value is String && value.trim().isEmpty)) {
      if (!field.required) return null;
      return context.ventioText(
        'native.ui.enter_field',
        params: {
          'label': context
              .extensionMetadataText(field.labelKey, field.label)
              .toLowerCase(),
        },
      );
    }
    if (field.validate(value) != null) {
      return context.ventioText(
        'native.ui.child_row_field_invalid',
        params: {
          'label': context.extensionMetadataText(field.labelKey, field.label),
        },
      );
    }
    return null;
  }

  Widget _childRowsGrid(FieldDefinition tableField, {required bool editable}) {
    final child = tableField.childDocType!;
    final rows = _childRows[tableField.name] ?? const [];
    final tableLabel = context.extensionMetadataText(
      tableField.labelKey,
      tableField.label,
    );
    final childLabel = context.extensionMetadataText(
      child.labelKey,
      child.label,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tableLabel != childLabel)
          Text(tableLabel, style: Theme.of(context).textTheme.titleMedium),
        Row(
          children: [
            Expanded(
              child: Text(
                childLabel,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Text(
              context.ventioText(
                'native.ui.child_row_count',
                params: {'count': rows.length},
              ),
            ),
            if (editable)
              IconButton(
                tooltip: context.ventioText('native.ui.add_child_row'),
                onPressed: rows.length >= 500
                    ? null
                    : () => _addChildRow(tableField),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(context.ventioText('native.ui.no_child_rows')),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                DataColumn(
                  label: Text(context.ventioText('native.ui.row_number')),
                ),
                for (final field in child.fields)
                  DataColumn(
                    label: Text(
                      context.extensionMetadataText(
                        field.labelKey,
                        field.label,
                      ),
                    ),
                  ),
                if (editable)
                  DataColumn(
                    label: Text(context.ventioText('native.ui.row_actions')),
                  ),
              ],
              rows: [
                for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
                  DataRow(
                    key: ValueKey<Object>(
                      _childRowKeys[tableField.name]![rowIndex],
                    ),
                    cells: [
                      DataCell(Text('${rowIndex + 1}')),
                      for (final childField in child.fields)
                        DataCell(
                          SizedBox(
                            width: 176,
                            child: _childCell(
                              tableField,
                              childField,
                              rowIndex,
                              editable: editable,
                            ),
                          ),
                        ),
                      if (editable)
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_row_up',
                                ),
                                onPressed: rowIndex == 0
                                    ? null
                                    : () => _moveChildRow(
                                        tableField,
                                        rowIndex,
                                        -1,
                                      ),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_row_down',
                                ),
                                onPressed: rowIndex == rows.length - 1
                                    ? null
                                    : () => _moveChildRow(
                                        tableField,
                                        rowIndex,
                                        1,
                                      ),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.remove_child_row',
                                ),
                                onPressed: () =>
                                    _removeChildRow(tableField, rowIndex),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _childCell(
    FieldDefinition tableField,
    FieldDefinition field,
    int rowIndex, {
    required bool editable,
  }) {
    final value = _childRows[tableField.name]![rowIndex][field.name];
    final rowKey = _childRowKeys[tableField.name]![rowIndex];
    if (field.calculation != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(value?.toString() ?? '—'),
        ),
      );
    }
    if (field.type == 'boolean') {
      return Checkbox(
        tristate: true,
        value: value as bool?,
        onChanged: editable
            ? (next) => setState(
                () => _setChildValue(tableField, rowIndex, field, next),
              )
            : null,
      );
    }
    if (field.type == 'enum' || field.type == 'reference') {
      final records = field.type == 'reference'
          ? _references[_childReferenceKey(tableField, field)] ??
                const <LocalExtensionRecord>[]
          : const <LocalExtensionRecord>[];
      final options = field.type == 'enum'
          ? field.enumValues
          : records.map((record) => record.recordId).toList();
      return DropdownButtonFormField<String?>(
        key: ValueKey<String>(
          '${rowKey.hashCode}:${field.name}:${field.enumValues.join(',')}',
        ),
        initialValue: value as String?,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!field.required)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          for (final option in options)
            DropdownMenuItem<String?>(
              value: option,
              child: Text(
                field.type == 'enum'
                    ? runtimeEnumLabel(context, field, option)
                    : _referenceTitle(
                            records.firstWhere(
                              (record) => record.recordId == option,
                            ),
                          ) ??
                          context.ventioText(
                            'native.ui.report_value_unavailable',
                          ),
              ),
            ),
          if (value is String && !options.contains(value))
            DropdownMenuItem<String?>(
              value: value,
              child: Text(
                context.ventioText('native.ui.report_value_unavailable'),
              ),
            ),
        ],
        onChanged: editable
            ? (next) => setState(
                () => _setChildValue(tableField, rowIndex, field, next),
              )
            : null,
        validator: (next) => _validateChildValue(field, next),
      );
    }
    final raw = value?.toString() ?? '';
    return TextFormField(
      key: ValueKey<String>('${rowKey.hashCode}:${field.name}:text'),
      initialValue: raw,
      readOnly: !editable,
      keyboardType: switch (field.type) {
        'integer' => TextInputType.number,
        'decimal' => const TextInputType.numberWithOptions(decimal: true),
        _ => TextInputType.text,
      },
      decoration: InputDecoration(
        labelText: context.extensionMetadataText(field.labelKey, field.label),
        border: const OutlineInputBorder(),
      ),
      onChanged: editable
          ? (next) => setState(
              () => _setChildValue(
                tableField,
                rowIndex,
                field,
                _parseChildValue(field, next),
              ),
            )
          : null,
      validator: (next) =>
          _validateChildValue(field, _parseChildValue(field, next ?? '')),
    );
  }

  Map<String, dynamic> _visibleValidationValues() {
    final values = <String, dynamic>{};
    for (final field in _formFields) {
      if (widget.record != null &&
          !_effectiveReadableFields.contains(field.name)) {
        continue;
      }
      if (field.type == 'boolean') {
        values[field.name] = _booleans[field.name];
      } else if (field.type == 'enum' || field.type == 'reference') {
        values[field.name] = _selections[field.name];
      } else if (field.type == 'table') {
        continue;
      } else {
        final raw = _controllers[field.name]?.text.trim() ?? '';
        if (raw.isEmpty) {
          values[field.name] = null;
        } else if (field.type == 'integer') {
          values[field.name] = int.tryParse(raw);
        } else if (field.type == 'decimal') {
          values[field.name] = num.tryParse(raw);
        } else {
          values[field.name] = raw;
        }
      }
    }
    return values;
  }

  String? _crossFieldValidationMessage(FieldDefinition field) {
    final values = _visibleValidationValues();
    for (final rule in widget.definition.crossFieldValidations.where(
      (rule) => rule.field == field.name,
    )) {
      final other = widget.definition.fields
          .where((candidate) => candidate.name == rule.otherField)
          .firstOrNull;
      if (other == null ||
          !values.containsKey(rule.otherField) ||
          !rule.fails(values, field, other)) {
        continue;
      }
      final messageKey = switch (rule.operator) {
        'equals' => 'native.ui.cross_field_equals',
        'notEquals' => 'native.ui.cross_field_not_equal',
        'greaterThan' => 'native.ui.cross_field_greater_than',
        'greaterThanOrEqual' => 'native.ui.cross_field_greater_than_or_equal',
        'lessThan' => 'native.ui.cross_field_less_than',
        'lessThanOrEqual' => 'native.ui.cross_field_less_than_or_equal',
        _ => null,
      };
      if (messageKey == null) continue;
      return context.ventioText(
        messageKey,
        params: {
          'otherField': context.extensionMetadataText(
            other.labelKey,
            other.label,
          ),
        },
      );
    }
    return null;
  }

  Widget _fieldInput(FieldDefinition field, {required bool editable}) {
    final requiredNow = _conditionState(field).required;
    if (field.type == 'table' && field.childDocType != null) {
      return _childRowsGrid(field, editable: editable);
    }
    if (field.type == 'boolean') {
      return FormField<bool?>(
        initialValue: _booleans[field.name],
        validator: (value) {
          if (requiredNow && value == null) {
            return context.ventioText('native.ui.select_boolean_value');
          }
          return _crossFieldValidationMessage(field);
        },
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              tristate: true,
              title: Text(
                context.extensionMetadataText(field.labelKey, field.label),
              ),
              subtitle: VentioText(
                requiredNow ? 'native.ui.required' : 'native.ui.optional',
              ),
              value: state.value,
              onChanged: !editable
                  ? null
                  : (value) {
                      state.didChange(value);
                      setState(() {
                        _booleans[field.name] = value;
                        _changedConditionInputs.add(field.name);
                        _refreshCalculatedValues();
                      });
                    },
            ),
            if (state.errorText != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
                child: Text(
                  state.errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    }
    if (field.type == 'enum') {
      return DropdownButtonFormField<String?>(
        initialValue: _selections[field.name],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!requiredNow)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          for (final value in field.enumValues)
            DropdownMenuItem<String?>(
              value: value,
              child: Text(runtimeEnumLabel(context, field, value)),
            ),
        ],
        onChanged: !editable
            ? null
            : (value) => setState(() {
                _selections[field.name] = value;
                _changedConditionInputs.add(field.name);
                _refreshCalculatedValues();
              }),
        validator: (value) {
          if (requiredNow && value == null) {
            return context.ventioText(
              'native.ui.select_field',
              params: {
                'label': context
                    .extensionMetadataText(field.labelKey, field.label)
                    .toLowerCase(),
              },
            );
          }
          return _crossFieldValidationMessage(field);
        },
      );
    }
    if (field.type == 'reference') {
      final records = _references[field.name] ?? const <LocalExtensionRecord>[];
      return DropdownButtonFormField<String?>(
        initialValue: _selections[field.name],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          helperText: context.ventioText(
            'native.ui.related_reference_scope',
            params: {'doctype': field.referenceTo!},
          ),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!requiredNow)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          if (_selections[field.name] != null &&
              !records.any(
                (record) => record.recordId == _selections[field.name],
              ))
            DropdownMenuItem<String?>(
              value: _selections[field.name],
              // Exactly one placeholder for an existing selection. Do not
              // display its raw identifier while authorized labels load.
              child: _loadingReferences
                  ? const SizedBox.shrink()
                  : Text(
                      context.ventioText('native.ui.report_value_unavailable'),
                    ),
            ),
          for (final record in records)
            DropdownMenuItem<String?>(
              value: record.recordId,
              child: Text(
                _referenceTitle(record) ??
                    context.ventioText('native.ui.report_value_unavailable'),
              ),
            ),
        ],
        onChanged: !editable || _loadingReferences
            ? null
            : (value) => setState(() {
                _selections[field.name] = value;
                if (value != null && _canUseLocalMappingAction) {
                  _selectedMappingReferenceField = field.name;
                } else if (_selectedMappingReferenceField == field.name) {
                  _selectedMappingReferenceField = null;
                }
                _changedConditionInputs.add(field.name);
                _refreshCalculatedValues();
              }),
        validator: (value) {
          if (requiredNow && value == null) {
            return context.ventioText(
              'native.ui.select_related_record',
              params: {'doctype': field.referenceTo!},
            );
          }
          return _crossFieldValidationMessage(field);
        },
      );
    }
    final numericBounds = <String>[
      if (field.minValue != null)
        context.ventioText(
          'native.ui.minimum_value_summary',
          params: {'minimum': field.minValue!},
        ),
      if (field.maxValue != null)
        context.ventioText(
          'native.ui.maximum_value_summary',
          params: {'maximum': field.maxValue!},
        ),
    ];
    final lengthConstraints = <String>[
      if (field.minLength != null)
        context.ventioText(
          'native.ui.minimum_length_summary',
          params: {'minimum': field.minLength!},
        ),
      if (field.maxLength != null)
        context.ventioText(
          'native.ui.maximum_length_summary',
          params: {'maximum': field.maxLength!},
        ),
    ];
    if (field.precision != null) {
      numericBounds.add(
        context.ventioText(
          'native.ui.decimal_precision_summary',
          params: {'precision': field.precision!},
        ),
      );
    }
    return TextFormField(
      controller: _controllers[field.name],
      readOnly: !editable,
      onChanged: editable
          ? (_) {
              _changedConditionInputs.add(field.name);
              _refreshCalculatedValues();
              setState(() {});
            }
          : null,
      keyboardType: field.type == 'long_text' || field.type == 'table'
          ? TextInputType.multiline
          : switch (field.type) {
              'integer' => TextInputType.number,
              'decimal' => const TextInputType.numberWithOptions(decimal: true),
              _ => TextInputType.text,
            },
      maxLength: field.type == 'text' || field.type == 'long_text'
          ? field.maxLength
          : null,
      maxLines: switch (field.type) {
        'long_text' => 4,
        'table' => 8,
        'text' when (field.maxLength ?? 0) > 500 => 4,
        _ => 1,
      },
      decoration: InputDecoration(
        labelText: context.extensionMetadataText(field.labelKey, field.label),
        helperText: [
          context.ventioText(switch (field.type) {
            'text' => 'native.ui.field_type_text',
            'long_text' => 'native.ui.field_type_long_text',
            'integer' => 'native.ui.field_type_integer',
            'decimal' => 'native.ui.field_type_decimal',
            'date' => 'native.ui.field_type_date',
            'datetime' => 'native.ui.field_type_datetime',
            'boolean' => 'native.ui.field_type_boolean',
            'enum' => 'native.ui.field_type_enum',
            'reference' => 'native.ui.field_type_reference',
            'table' => 'native.ui.field_type_table',
            _ => 'native.ui.field_type_text',
          }),
          context
              .ventioText(
                requiredNow ? 'native.ui.required' : 'native.ui.optional',
              )
              .toLowerCase(),
          ...lengthConstraints,
          ...numericBounds,
          if (field.description != null)
            context.extensionMetadataText(
              field.descriptionKey!,
              field.description!,
            ),
          if (field.type == 'table')
            context.ventioText('native.ui.table_json_help'),
        ].join(' · '),
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        final raw = value?.trim() ?? '';
        if (editable && requiredNow && raw.isEmpty) {
          return context.ventioText(
            'native.ui.enter_field',
            params: {
              'label': context
                  .extensionMetadataText(field.labelKey, field.label)
                  .toLowerCase(),
            },
          );
        }
        if (raw.isEmpty) return _crossFieldValidationMessage(field);
        if (field.type == 'text') {
          final issue = field.validate(raw);
          if (issue == 'TOO_SHORT') {
            return context.ventioText(
              'native.ui.too_short',
              params: {'minLength': field.minLength!},
            );
          }
          if (issue == 'TOO_LONG') {
            return context.ventioText(
              'native.ui.too_long',
              params: {'maxLength': field.maxLength!},
            );
          }
          if (issue == 'PATTERN_MISMATCH') {
            return context.ventioText('native.ui.pattern_mismatch');
          }
          if (issue == 'PATTERN_INPUT_TOO_LONG') {
            return context.ventioText('native.ui.pattern_input_too_long');
          }
        }
        if (field.type == 'long_text') {
          final issue = field.validate(raw);
          if (issue == 'TOO_SHORT') {
            return context.ventioText(
              'native.ui.too_short',
              params: {'minLength': field.minLength!},
            );
          }
          if (issue == 'TOO_LONG') {
            return context.ventioText(
              'native.ui.too_long',
              params: {'maxLength': field.maxLength!},
            );
          }
          if (issue == 'PATTERN_MISMATCH') {
            return context.ventioText('native.ui.pattern_mismatch');
          }
          if (issue == 'PATTERN_INPUT_TOO_LONG') {
            return context.ventioText('native.ui.pattern_input_too_long');
          }
        }
        if (field.type == 'table') {
          try {
            final decoded = jsonDecode(raw);
            if (field.validate(decoded) != null) {
              return context.ventioText('native.ui.table_json_error');
            }
          } on FormatException {
            return context.ventioText('native.ui.table_json_error');
          }
        }
        if (field.type == 'integer') {
          final parsed = int.tryParse(raw);
          if (parsed == null) {
            return context.ventioText('native.ui.enter_whole_number');
          }
          final message = _numericValidationMessage(field, parsed);
          return message ?? _crossFieldValidationMessage(field);
        }
        if (field.type == 'decimal') {
          final parsed = num.tryParse(raw);
          if (parsed == null) {
            return context.ventioText('native.ui.enter_number');
          }
          final issue = field.validate(parsed);
          if (issue == 'INVALID_DECIMAL') {
            return context.ventioText('native.ui.enter_finite_number');
          }
          if (issue == 'INVALID_PRECISION') {
            return context.ventioText(
              'native.ui.decimal_precision',
              params: {'precision': field.precision!},
            );
          }
          final message = _numericValidationMessage(field, parsed);
          return message ?? _crossFieldValidationMessage(field);
        }
        if (field.type == 'date' && field.validate(raw) != null) {
          return context.ventioText('native.ui.enter_valid_date');
        }
        if (field.type == 'datetime' && field.validate(raw) != null) {
          return context.ventioText('native.ui.enter_valid_datetime');
        }
        return _crossFieldValidationMessage(field);
      },
    );
  }

  String? _numericValidationMessage(FieldDefinition field, num value) {
    final issue = field.validate(value);
    if (issue == 'BELOW_MINIMUM') {
      return context.ventioText(
        'native.ui.value_at_least',
        params: {'minimum': field.minValue!},
      );
    }
    if (issue == 'ABOVE_MAXIMUM') {
      return context.ventioText(
        'native.ui.value_at_most',
        params: {'maximum': field.maxValue!},
      );
    }
    return null;
  }
}

class _ReferenceTitleMetadata {
  const _ReferenceTitleMetadata({
    required this.schemaVersion,
    required this.titleField,
    required this.explicitTitleField,
  }) : available = true;

  const _ReferenceTitleMetadata.unavailable()
    : schemaVersion = null,
      titleField = null,
      explicitTitleField = true,
      available = false;

  final int? schemaVersion;
  final String? titleField;
  final bool explicitTitleField;
  final bool available;
}
