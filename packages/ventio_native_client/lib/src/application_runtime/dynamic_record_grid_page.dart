import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/gestures.dart'
    show kPrimaryMouseButton, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../records/local_record_models.dart';
import '../records/local_record_repository.dart' show localRecordGroupIdentity;
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_csv_export_service.dart';
import '../platform/applications/local_ui_action_dispatcher.dart';
import '../platform/applications/local_grid_preferences_service.dart';
import '../platform/appearance/ventio_field_menu.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import 'dynamic_record_details_page.dart';
import 'dynamic_record_form_page.dart';
import 'runtime_presentation_support.dart';
import '../records/local_csv_import_dialog.dart';

const _gridPageSize = 50;
const _gridMaximumRecords = 1000;

/// Internal standalone-local spreadsheet-like record surface. Authorization is
/// re-evaluated through LocalApplicationService at every read/write boundary.
class DynamicRecordGridPage extends StatefulWidget {
  const DynamicRecordGridPage({
    required this.store,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.attachmentServiceFactory,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final LocalRecordAttachmentServiceFactory? attachmentServiceFactory;

  @override
  State<DynamicRecordGridPage> createState() => _DynamicRecordGridPageState();
}

class _DynamicRecordGridPageState extends State<DynamicRecordGridPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);
  LocalGridPreferencesService get _preferences =>
      LocalGridPreferencesService(widget.store);
  final _searchController = TextEditingController();
  final _filterController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'grid-search');
  final _filterFocus = FocusNode(debugLabel: 'grid-filter');
  Timer? _queryDebounce;
  Timer? _queryProgressDelay;
  Future<void>? _activeTextQuery;
  bool _showQueryProgress = false;
  bool _retainTextTable = false;
  Widget? _lastTable;
  (int, int)? _queryMetadataVersion;
  LocalWorkspaceSession? _queryMetadataSession;
  bool _hasLoadedProjection = false;
  bool _retainProjectionWhileLoading = false;
  String? _loadedGroupBy;
  final _gridVerticalController = ScrollController();
  final _gridHorizontalController = ScrollController();
  List<LocalGridColumnPreference>? _resizeColumns;
  String? _resizingColumn;
  double _resizeWidth = 0;
  bool _columnPreferenceSaving = false;
  final Map<String, FocusNode> _focusNodes = {};
  final _editorFocus = FocusNode(debugLabel: 'local-record-grid-editor');
  final Set<FocusNode> _retiredFocusNodes = {};
  final Set<TextEditingController> _retiredEditors = {};
  int _projectionEpoch = 0;
  bool _sessionInvalidated = false;
  List<LocalExtensionRecord> _records = const [];
  List<LocalGridColumnPreference> _columns = const [];
  Set<String> _readableFields = const {};
  Set<String> _writableFields = const {};
  List<String?> _sortFieldSelections = const [];
  List<bool> _sortAscending = const [];
  String? _groupBy;
  List<LocalRecordGroupCount> _groupCounts = const [];
  final Set<String> _collapsedGroups = {};
  String? _filterField;
  bool _loading = true;
  bool _saving = false;
  bool _hasNextPage = false;
  bool _limitReached = false;
  bool _exporting = false;
  String? _error;
  int _pageIndex = 0;
  int _generation = 0;
  final Map<String, int> _bulkSelectedRevisions = {};
  String? _selectedRecordId;
  String? _selectedField;
  String? _editingRecordId;
  String? _editingField;
  String? _editingInitialText;
  int? _editingRevision;
  String? _editError;
  TextEditingController? _editController;
  Map<String, String> _inlineReferenceChoices = const {};
  bool _inlineReferenceLoading = false;
  bool _inlineReferenceMenuOpen = false;
  Route<dynamic>? _leaveGuardRoute;
  bool _leaveDialogOpen = false;
  Map<String, String> _actionLabels = const {};
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  VoidCallback? _invalidateBulkReferencePreview;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _handleAuthenticatedSessionChanged;

  void _handleAuthenticatedSessionChanged(LocalWorkspaceSession? session) {
    if (!mounted) return;
    assert(() {
      debugPrint('[VENTIO-FOCUS] grid session notification present=${session != null}');
      return true;
    }());
    _sessionInvalidated = session == null;
    _invalidateGridProjection();
    _actionLabels = const {};
    if (session == null) {
      // Sign-out and store shutdown notify listeners before the database is
      // closed. Invalidate in-flight reads, clear the cached projection, and
      // do not start another read without an authenticated session. A pending
      // read will observe the generation change before consulting the store
      // again, so teardown cannot turn into an unhandled closed-store error.
      setState(() {
        _sortFieldSelections = const [];
        _sortAscending = const [];
        _groupBy = null;
        _groupCounts = const [];
        _filterField = null;
        _actionLabels = const {};
        _loading = false;
        _error = context.ventioText('native.ui.records_could_not_be_loaded');
      });
      return;
    }
    _loadActionLabels();
    _loadPage(reset: true);
  }

  void _invalidateGridProjection() {
    _retainTextTable = false;
    _lastTable = null;
    _resizeColumns = null;
    _resizingColumn = null;
    _columnPreferenceSaving = false;
    _queryDebounce?.cancel();
    _queryProgressDelay?.cancel();
    _showQueryProgress = false;
    _queryMetadataVersion = null;
    _queryMetadataSession = null;
    _hasLoadedProjection = false;
    _retainProjectionWhileLoading = false;
    _loadedGroupBy = null;
    _collapsedGroups.clear();
    assert(() {
      debugPrint(
        '[VENTIO-FOCUS] grid projection invalidated '
        'selected=${_bulkSelectedRevisions.length} '
        'editing=${_editingField != null}',
      );
      return true;
    }());
    _invalidateBulkReferencePreview?.call();
    _generation++;
    _projectionEpoch++;
    _saving = false;
    _hasNextPage = false;
    _limitReached = false;
    _records = const [];
    _columns = const [];
    _readableFields = const {};
    _writableFields = const {};
    _groupCounts = const [];
    _referenceLabels = const {};
    _bulkSelectedRevisions.clear();
    _selectedRecordId = null;
    _selectedField = null;
    _clearEditor();
    _pruneFocusNodes();
  }

  List<LocalGridColumnPreference> get _visibleColumns => [
    for (final column in _columns)
      if (_readableFields.contains(column.fieldName) &&
          widget.definition.fields.any(
            (field) => field.name == column.fieldName,
          ))
        column,
  ];

  // Group only the already-authorized records on the current page.
  // The query's canonical identity also handles decimal and date/time values.
  Map<String, (Object?, List<LocalExtensionRecord>)> _pageGroups() {
    final fieldName = _loadedGroupBy;
    if (fieldName == null || !_readableFields.contains(fieldName)) return {};
    final field = _field(fieldName);
    final groups = <String, (Object?, List<LocalExtensionRecord>)>{};
    for (final record in _records) {
      final value = record.values[fieldName];
      final key = localRecordGroupIdentity(field, value);
      groups.putIfAbsent(key, () => (value, <LocalExtensionRecord>[])).$2.add(record);
    }
    return groups;
  }

  List<LocalExtensionRecord> get _displayedRecords {
    if (_loadedGroupBy == null) return _records;
    return [
      for (final entry in _pageGroups().entries)
        if (!_collapsedGroups.contains(entry.key)) ...entry.value.$2,
    ];
  }

  List<(String, String)> get _editableCells => [
    for (final record in _displayedRecords)
      for (final column in _visibleColumns)
        if (_writableFields.contains(column.fieldName) &&
            _field(column.fieldName).calculation == null &&
            !_field(column.fieldName).readOnly)
          (record.recordId, column.fieldName),
  ];

  List<FieldDefinition> get _readableScalarFields => [
    for (final field in widget.definition.fields)
      if (_readableFields.contains(field.name) &&
          field.childDocType == null &&
          const {
            'text',
            'long_text',
            'integer',
            'decimal',
            'boolean',
            'date',
            'datetime',
            'enum',
            'reference',
          }.contains(field.type))
        field,
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleEditorEscape);
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    _loadActionLabels();
    _loadPage(reset: true);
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
  void didUpdateWidget(covariant DynamicRecordGridPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(() {
      debugPrint(
        '[VENTIO-FOCUS] grid widget updated '
        'storeChanged=${oldWidget.store != widget.store} '
        'serviceChanged=${!identical(oldWidget.applicationService, widget.applicationService)} '
        'definitionIdentityChanged=${!identical(oldWidget.definition, widget.definition)} '
        'scopeChanged=${oldWidget.scope != widget.scope}',
      );
      return true;
    }());
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
      _sessionInvalidated = false;
    }
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        !identical(oldWidget.applicationService, widget.applicationService) ||
        !identical(oldWidget.definition, widget.definition) ||
        oldWidget.scope != widget.scope) {
      _invalidateGridProjection();
      _pageIndex = 0;
      _bulkSelectedRevisions.clear();
      _sortFieldSelections = const [];
      _sortAscending = const [];
      _groupBy = null;
      _groupCounts = const [];
      _clearEditor();
      _actionLabels = const {};
      _loadActionLabels();
      _loadPage(reset: true);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleEditorEscape);
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    _queryDebounce?.cancel();
    _queryProgressDelay?.cancel();
    _searchFocus.dispose();
    _filterFocus.dispose();
    _searchController.dispose();
    _filterController.dispose();
    _gridVerticalController.dispose();
    _gridHorizontalController.dispose();
    _editorFocus.dispose();
    _editController?.dispose();
    _editController = null;
    for (final controller in _retiredEditors) {
      controller.dispose();
    }
    _retiredEditors.clear();
    for (final node in [..._focusNodes.values, ..._retiredFocusNodes]) {
      node.dispose();
    }
    _focusNodes.clear();
    _retiredFocusNodes.clear();
    super.dispose();
  }

  FieldDefinition _field(String name) =>
      widget.definition.fields.firstWhere((field) => field.name == name);

  Future<void> _loadActionLabels() async {
    if (_sessionInvalidated || widget.definition.actions.isEmpty) return;
    final epoch = _projectionEpoch;
    final store = widget.store;
    bool isCurrent() =>
        mounted &&
        !_sessionInvalidated &&
        epoch == _projectionEpoch &&
        identical(store, widget.store);
    try {
      final bundle = await store.readInstalledBundle(widget.moduleId);
      if (!isCurrent()) return;
      setState(() => _actionLabels = Map.unmodifiable(bundle.englishCatalog));
    } on Object {
      if (isCurrent()) setState(() => _actionLabels = const {});
    }
  }

  Future<void> _invokeLocalAction(
    LocalUiActionDefinition action,
    String placement, {
    LocalExtensionRecord? record,
  }) async {
    if (_editingField != null || _saving || _loading) return;
    final dispatcher = LocalUiActionDispatcher(widget.store, widget.scope);
    try {
      await dispatcher.run<void>(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        placement: placement,
        action: action,
        record: record,
        perform: (invocation) async {
          if (!mounted) throw LocalUiActionDispatcher.unavailable;
          switch (action.kind) {
            case 'openList':
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicRecordGridPage(
                    store: widget.store,
                    applicationService: _applications,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                    attachmentServiceFactory: widget.attachmentServiceFactory,
                  ),
                ),
              );
              return;
            case 'createRecord':
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (context) => DynamicRecordFormPage(
                    store: widget.store,
                    applicationService: _applications,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                  ),
                ),
              );
              if (changed == true && mounted) await _loadPage(reset: true);
              return;
            case 'openRecord':
              final targetRecord = invocation.record;
              if (targetRecord == null) {
                throw LocalUiActionDispatcher.unavailable;
              }
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicRecordDetailsPage(
                    store: widget.store,
                    applicationService: _applications,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                    record: targetRecord,
                    attachmentServiceFactory: widget.attachmentServiceFactory,
                  ),
                ),
              );
              if (mounted) await _loadPage();
              return;
            case 'editRecord':
              final targetRecord = invocation.record;
              if (targetRecord == null) {
                throw LocalUiActionDispatcher.unavailable;
              }
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (context) => DynamicRecordFormPage(
                    store: widget.store,
                    applicationService: _applications,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                    record: targetRecord,
                  ),
                ),
              );
              if (changed == true && mounted) await _loadPage();
              return;
            case 'deleteRecord':
              final targetRecord = invocation.record;
              if (targetRecord == null ||
                  targetRecord.authorityState != 'LOCAL_ONLY' ||
                  targetRecord.pendingCommandId != null) {
                throw LocalUiActionDispatcher.unavailable;
              }
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete record'),
                  content: const Text('Delete this local record?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted) return;
              try {
                await dispatcher.deleteConfirmed(
                  moduleId: widget.moduleId,
                  sourceDocType: widget.definition.name,
                  placement: placement,
                  action: action,
                  record: targetRecord,
                );
              } on AttachmentCleanupPendingException {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: VentioText(
                        'native.ui.local_the_record_was_deleted',
                      ),
                    ),
                  );
                }
              }
              if (mounted) await _loadPage();
              return;
          }
        },
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Action unavailable.')));
      }
    }
  }

  void _setSortField(int index, String? fieldName) {
    if (_editingField != null || _saving) return;
    final nextFields = List<String?>.of(_sortFieldSelections);
    final nextDirections = List<bool>.of(_sortAscending);
    if (fieldName == null) {
      if (index < nextFields.length) {
        nextFields.removeAt(index);
        nextDirections.removeAt(index);
      }
    } else {
      if (nextFields.asMap().entries.any(
        (entry) => entry.key != index && entry.value == fieldName,
      )) {
        return;
      }
      if (index < nextFields.length) {
        nextFields[index] = fieldName;
      } else {
        nextFields.add(fieldName);
        nextDirections.add(true);
      }
    }
    setState(() {
      _sortFieldSelections = List.unmodifiable(nextFields);
      _sortAscending = List.unmodifiable(nextDirections);
      _pageIndex = 0;
    });
    _loadPage(reset: true, retainProjection: true);
  }

  void _addSortField() {
    if (_editingField != null || _saving) return;
    if (_sortFieldSelections.length >= 3) return;
    setState(() {
      _sortFieldSelections = List.unmodifiable([..._sortFieldSelections, null]);
      _sortAscending = List.unmodifiable([..._sortAscending, true]);
    });
  }

  void _toggleSortDirection(int index) {
    if (_editingField != null || _saving) return;
    if (index >= _sortFieldSelections.length ||
        _sortFieldSelections[index] == null) {
      return;
    }
    final nextDirections = List<bool>.of(_sortAscending);
    nextDirections[index] = !nextDirections[index];
    setState(() {
      _sortAscending = List.unmodifiable(nextDirections);
      _pageIndex = 0;
    });
    _loadPage(reset: true, retainProjection: true);
  }

  void _toggleHeaderSort(String fieldName) {
    if (_editingField != null || _saving) return;
    if (!_readableScalarFields.any((field) => field.name == fieldName)) return;
    final existing = _sortFieldSelections.indexOf(fieldName);
    if (existing >= 0) {
      _toggleSortDirection(existing);
      return;
    }
    final nextFields = List<String?>.of(_sortFieldSelections);
    final nextDirections = List<bool>.of(_sortAscending);
    final emptySlot = nextFields.indexOf(null);
    if (emptySlot >= 0) {
      nextFields[emptySlot] = fieldName;
      nextDirections[emptySlot] = true;
    } else if (nextFields.length >= 3) {
      nextFields[0] = fieldName;
      nextDirections[0] = true;
    } else {
      nextFields.add(fieldName);
      nextDirections.add(true);
    }
    final uniqueFields = <String?>[];
    final uniqueDirections = <bool>[];
    final seen = <String>{};
    for (var index = 0; index < nextFields.length; index++) {
      final selected = nextFields[index];
      if (selected == null || seen.add(selected)) {
        uniqueFields.add(selected);
        uniqueDirections.add(nextDirections[index]);
      }
    }
    setState(() {
      _sortFieldSelections = List.unmodifiable(uniqueFields);
      _sortAscending = List.unmodifiable(uniqueDirections);
      _pageIndex = 0;
    });
    _loadPage(reset: true, retainProjection: true);
  }

  void _queueQueryRefresh({bool immediate = false}) {
    if (!mounted || _sessionInvalidated || _editingField != null || _saving) {
      return;
    }
    _queryDebounce?.cancel();
    _queryProgressDelay?.cancel();
    // Invalidate older results immediately, but do not queue another database
    // read for every keystroke while a previous text query is still running.
    final requestedGeneration = ++_generation;
    final retainTable = _hasLoadedProjection && _bulkSelectedRevisions.isEmpty;
    if (!_loading || _pageIndex != 0 || _showQueryProgress ||
        _retainProjectionWhileLoading != _hasLoadedProjection ||
        _retainTextTable != retainTable || _error != null) {
      setState(() {
        _pageIndex = 0;
        _loading = true;
        _showQueryProgress = false;
        _retainTextTable = retainTable;
        _retainProjectionWhileLoading = _hasLoadedProjection;
      });
    }
    _queryDebounce = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 100),
      () => unawaited(_runLatestTextQuery(requestedGeneration)),
    );
  }

  Future<void> _runLatestTextQuery(int requestedGeneration) async {
    final previous = _activeTextQuery;
    if (previous != null) await previous;
    if (!mounted || _sessionInvalidated ||
        requestedGeneration != _generation ||
        _editingField != null || _saving) {
      return;
    }
    final running = _loadPage(
      reset: true,
      retainProjection: true,
      retainTextTable: _retainTextTable,
    );
    _activeTextQuery = running;
    try {
      await running;
    } finally {
      if (identical(_activeTextQuery, running)) _activeTextQuery = null;
    }
  }

  Future<void> _loadPage({
    bool reset = false,
    bool retainProjection = false,
    bool retainTextTable = false,
  }) async {
    if (!mounted || _sessionInvalidated || _editingField != null || _saving) {
      return;
    }
    _queryDebounce?.cancel();
    if (!widget.definition.operations.contains('read')) {
      if (mounted) {
        setState(() {
          _invalidateGridProjection();
          _loading = false;
        });
      }
      return;
    }
    final hadBulkSelection = _bulkSelectedRevisions.isNotEmpty;
    final previousPageIndex = _pageIndex;
    if (reset) {
      _pageIndex = 0;
      _bulkSelectedRevisions.clear();
    }
    if (_pageIndex >= _gridMaximumRecords ~/ _gridPageSize) {
      _pageIndex = (_gridMaximumRecords ~/ _gridPageSize) - 1;
    }
    final generation = ++_generation;
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    bool isCurrent() {
      if (!mounted ||
          _sessionInvalidated ||
          generation != _generation ||
          !identical(store, widget.store)) {
        return false;
      }
      return identical(session, store.authenticatedLocalSession) &&
          !_sessionInvalidated &&
          generation == _generation;
    }

    if (!isCurrent()) return;
    _queryProgressDelay?.cancel();
    final retain = retainProjection && _hasLoadedProjection;
    // Text input already put the grid into a guarded loading state. Do not
    // rebuild the entire grid a second time if its visible state is unchanged.
    if (!_loading || _showQueryProgress ||
        _retainTextTable != (retain && retainTextTable) ||
        _retainProjectionWhileLoading != retain || _error != null ||
        _hasNextPage || _limitReached || previousPageIndex != _pageIndex ||
        (reset && hadBulkSelection) || (!retain && _referenceLabels.isNotEmpty)) {
      setState(() {
        _showQueryProgress = false;
        _retainTextTable = retain && retainTextTable;
        _retainProjectionWhileLoading = retain;
        if (!retain) {
          _lastTable = null;
          _referenceLabels = const {};
        }
        _loading = true;
        _error = null;
        _hasNextPage = false;
        _limitReached = false;
      });
    }
    if (_retainProjectionWhileLoading) {
      _queryProgressDelay = Timer(const Duration(milliseconds: 400), () {
        if (isCurrent() && _loading && _retainProjectionWhileLoading) {
          setState(() => _showQueryProgress = true);
        }
      });
    }
    final stopwatch = Stopwatch()..start();
    try {
      // Reuse only presentation metadata from a previously validated,
      // unchanged database and identical live session. Every record query
      // still passes through the trusted read boundary below.
      final versionBefore = store.readWindowsNavigationVersion(initialize: true);
      final reuseMetadata =
          retainProjection &&
          _hasLoadedProjection &&
          session != null &&
          identical(session, _queryMetadataSession) &&
          versionBefore != null &&
          versionBefore == _queryMetadataVersion;
      final versionProbeMs = stopwatch.elapsedMilliseconds;
      final readable = reuseMetadata
          ? _readableFields
          : await _applications.listReadableLocalFields(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
            );
      if (!isCurrent()) return;
      final readableMs = stopwatch.elapsedMilliseconds - versionProbeMs;
      final writable = reuseMetadata
          ? _writableFields
          : await store.writableLocalGridFieldNames(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
            );
      if (!isCurrent()) return;
      final writableMs = stopwatch.elapsedMilliseconds - versionProbeMs - readableMs;
      final columns = reuseMetadata
          ? _columns
          : (await _preferences.read(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
            )).columns;
      if (!isCurrent()) return;
      final metadataMs = stopwatch.elapsedMilliseconds;
      final scalarFieldNames = widget.definition.fields
          .where(
            (field) =>
                readable.contains(field.name) &&
                field.childDocType == null &&
                const {
                  'text',
                  'long_text',
                  'integer',
                  'decimal',
                  'boolean',
                  'date',
                  'datetime',
                  'enum',
                  'reference',
                }.contains(field.type),
          )
          .map((field) => field.name)
          .toSet();
      final effectiveSelections = <String?>[];
      final effectiveDirections = <bool>[];
      final seenSortFields = <String>{};
      for (var index = 0; index < _sortFieldSelections.length; index++) {
        final fieldName = _sortFieldSelections[index];
        if (fieldName != null &&
            scalarFieldNames.contains(fieldName) &&
            seenSortFields.add(fieldName)) {
          effectiveSelections.add(fieldName);
          effectiveDirections.add(
            index < _sortAscending.length ? _sortAscending[index] : true,
          );
        } else if (fieldName == null) {
          effectiveSelections.add(null);
          effectiveDirections.add(
            index < _sortAscending.length ? _sortAscending[index] : true,
          );
        }
      }
      final filter = _filterField != null && readable.contains(_filterField)
          ? _filterField
          : null;
      if (filter == null) _filterField = null;
      final group = _groupBy != null && scalarFieldNames.contains(_groupBy)
          ? _groupBy
          : null;
      final sortTerms = <LocalRecordSortTerm>[
        for (var index = 0; index < effectiveSelections.length; index++)
          if (effectiveSelections[index] case final fieldName?)
            LocalRecordSortTerm(
              fieldName: fieldName,
              ascending: effectiveDirections[index],
            ),
      ];
      final queryTermsChanged =
          !_sameSortSelections(effectiveSelections, _sortFieldSelections) ||
          group != _groupBy;
      final result = await _applications.queryRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        search: _searchController.text,
        filterField: filter,
        filterContains: _filterController.text,
        sortTerms: sortTerms,
        groupBy: group,
        offset: queryTermsChanged ? 0 : _pageIndex * _gridPageSize,
        limit: _gridPageSize + 1,
      );
      final queryMs = stopwatch.elapsedMilliseconds - metadataMs;
      final loaded = result.records;
      if (!isCurrent()) return;
      if (loaded.isEmpty && _pageIndex > 0) {
        _pageIndex--;
        await _loadPage(retainProjection: retainProjection);
        return;
      }
      final hasMore = loaded.length > _gridPageSize;
      final visible = loaded.take(_gridPageSize).toList(growable: false);
      final groupField = group == null ? null : _field(group);
      final groupReferences =
          groupField != null &&
              groupField.type == 'reference' &&
              groupField.referenceTo != null
          ? <RuntimeReferenceKey>[
              for (final groupCount in result.groupCounts)
                if (groupCount.value is String &&
                    (groupCount.value as String).isNotEmpty)
                  (
                    groupField.referenceModuleId ?? widget.moduleId,
                    groupField.referenceTo!,
                    groupCount.value as String,
                  ),
            ]
          : const <RuntimeReferenceKey>[];
      final referenceLabels = await loadRuntimeReferenceLabels(
        applications: _applications,
        moduleId: widget.moduleId,
        scope: widget.scope,
        fields: widget.definition.fields.where(
          (field) => readable.contains(field.name),
        ),
        records: visible,
        isCurrent: isCurrent,
        additionalReferences: groupReferences,
      );
      if (!isCurrent()) return;
      final versionAfter = store.readWindowsNavigationVersion();
      if (reuseMetadata && versionAfter != versionBefore) {
        // A write or failed probe during the query invalidates the metadata.
        // Never publish results using that cached projection.
        _queryMetadataVersion = null;
        _queryMetadataSession = null;
        await _loadPage(retainProjection: false);
        return;
      }
      _queryMetadataVersion =
          versionBefore != null && versionBefore == versionAfter
              ? versionAfter
              : null;
      _queryMetadataSession =
          _queryMetadataVersion == null ? null : session;
      assert(() {
        debugPrint(
          '[VENTIO-GRID] query metadataCached=$reuseMetadata '
          'metadataMs=$metadataMs queryMs=$queryMs '
          'probeMs=$versionProbeMs readableMs=$readableMs writableMs=$writableMs '
          'preferencesMs=${metadataMs - versionProbeMs - readableMs - writableMs} '
          'totalMs=${stopwatch.elapsedMilliseconds} rows=${visible.length}',
        );
        return true;
      }());
      final canLookAhead =
          (_pageIndex + 1) * _gridPageSize < _gridMaximumRecords;
      _queryProgressDelay?.cancel();
      setState(() {
        _showQueryProgress = false;
        _retainTextTable = false;
        _lastTable = null;
        _readableFields = readable;
        _writableFields = writable.intersection(readable);
        _sortFieldSelections = List.unmodifiable(effectiveSelections);
        _sortAscending = List.unmodifiable(effectiveDirections);
        _groupBy = group;
        _groupCounts = result.groupCounts;
        _loadedGroupBy = group;
        _collapsedGroups.clear();
        if (queryTermsChanged) _pageIndex = 0;
        _columns = columns;
        _records = visible;
        _referenceLabels = referenceLabels;
        _hasNextPage = hasMore && canLookAhead;
        _limitReached = hasMore && !canLookAhead;
        _hasLoadedProjection = true;
        _retainProjectionWhileLoading = false;
        _loading = false;
        _error = null;
        if (_editingField != null &&
            (!_readableFields.contains(_editingField) ||
                !_writableFields.contains(_editingField) ||
                !_records.any((row) => row.recordId == _editingRecordId))) {
          _clearEditor();
        }
      });
      _pruneFocusNodes();
      _reconcileSelection();
    } on Object {
      if (!isCurrent()) return;
      _queryProgressDelay?.cancel();
      setState(() {
        _showQueryProgress = false;
        _retainTextTable = false;
        _lastTable = null;
        _records = const [];
        _referenceLabels = const {};
        _columns = const [];
        _readableFields = const {};
        _writableFields = const {};
        _filterField = null;
        _sortFieldSelections = const [];
        _sortAscending = const [];
        _groupBy = null;
        _groupCounts = const [];
        _selectedField = null;
        _selectedRecordId = null;
        _queryMetadataVersion = null;
        _queryMetadataSession = null;
        _hasLoadedProjection = false;
        _retainProjectionWhileLoading = false;
        _loadedGroupBy = null;
        _collapsedGroups.clear();
        _loading = false;
        _error = context.ventioText('native.ui.records_could_not_be_loaded');
      });
      _clearEditor();
      _pruneFocusNodes();
    }
  }

  bool _sameSortSelections(List<String?> left, List<String?> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  void _reconcileSelection() {
    final cells = _editableCells;
    if (cells.isEmpty) {
      _selectedRecordId = null;
      _selectedField = null;
      _clearEditor();
      return;
    }
    if (cells.any(
      (cell) => cell.$1 == _selectedRecordId && cell.$2 == _selectedField,
    )) {
      _focusSelected();
      return;
    }
    _selectedRecordId = cells.first.$1;
    _selectedField = cells.first.$2;
    _focusSelected();
  }

  void _pruneFocusNodes() {
    final columns = _visibleColumns;
    final allowed = <String>{
      for (final record in _records)
        for (final column in columns)
          _cellKey(record.recordId, column.fieldName),
    };
    final stale = _focusNodes.keys
        .where((key) => !allowed.contains(key))
        .toList(growable: false);
    for (final key in stale) {
      final node = _focusNodes.remove(key);
      if (node == null) continue;
      _retiredFocusNodes.add(node);
      // The old cell may remain mounted until this frame has rebuilt.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_retiredFocusNodes.remove(node)) node.dispose();
      });
    }
  }

  String _cellKey(String recordId, String fieldName) => '$recordId:$fieldName';

  FocusNode _focusNode(String recordId, String fieldName) =>
      _focusNodes.putIfAbsent(
        _cellKey(recordId, fieldName),
        () => FocusNode(debugLabel: 'local-record-grid-cell'),
      );

  void _focusSelected() {
    final recordId = _selectedRecordId;
    final fieldName = _selectedField;
    if (recordId == null || fieldName == null) return;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _sessionInvalidated ||
          _loading ||
          _searchFocus.hasFocus ||
          _filterFocus.hasFocus ||
          generation != _generation ||
          _editingField != null ||
          _selectedRecordId != recordId ||
          _selectedField != fieldName) {
        return;
      }
      final node = _focusNodes[_cellKey(recordId, fieldName)];
      if (node != null && node.context != null && node.canRequestFocus) {
        node.requestFocus();
      }
    });
  }

  void _select(String recordId, String fieldName) {
    if (!mounted ||
        _sessionInvalidated ||
        _loading ||
        _saving ||
        _editingField != null ||
        !_readableFields.contains(fieldName) ||
        !_records.any((row) => row.recordId == recordId)) {
      return;
    }
    setState(() {
      _selectedRecordId = recordId;
      _selectedField = fieldName;
    });
    _focusNode(recordId, fieldName).requestFocus();
  }

  void _moveSelection({required bool backwards}) {
    final cells = _editableCells;
    if (cells.isEmpty) return;
    final index = cells.indexWhere(
      (cell) => cell.$1 == _selectedRecordId && cell.$2 == _selectedField,
    );
    final next = backwards
        ? (index <= 0 ? cells.length - 1 : index - 1)
        : (index < 0 || index + 1 == cells.length ? 0 : index + 1);
    _select(cells[next].$1, cells[next].$2);
  }

  bool _handleEditorEscape(KeyEvent event) {
    if (!mounted || _editingField == null || _saving || _leaveDialogOpen ||
        ModalRoute.of(context)?.isCurrent != true || event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) return false;
    _cancelEdit();
    return true;
  }

  KeyEventResult _handleCellKey(
    String recordId,
    String fieldName,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent || _loading) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (_editingField != null) {
      if (key == LogicalKeyboardKey.escape) {
        _cancelEdit();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        unawaited(_commitEdit());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final backwards = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.tab) {
      _moveSelection(backwards: backwards);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f2) {
      if (_writableFields.contains(fieldName)) {
        _beginEdit(recordId, fieldName);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final cells = _editableCells;
      final rows = _displayedRecords;
      final rowIndex = rows.indexWhere((row) => row.recordId == recordId);
      final targetRow =
          rowIndex + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (rowIndex >= 0 && targetRow >= 0 && targetRow < rows.length) {
        final match = cells.where(
          (cell) =>
              cell.$1 == rows[targetRow].recordId && cell.$2 == fieldName,
        );
        if (match.isNotEmpty) _select(match.first.$1, match.first.$2);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final cells = _editableCells;
      final index = cells.indexWhere(
        (cell) => cell.$1 == recordId && cell.$2 == fieldName,
      );
      if (index >= 0 && cells.isNotEmpty) {
        final next = index + (key == LogicalKeyboardKey.arrowRight ? 1 : -1);
        if (next >= 0 && next < cells.length) {
          _select(cells[next].$1, cells[next].$2);
        }
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _beginEdit(String recordId, String fieldName) {
    if (!mounted || _sessionInvalidated) return;
    final record = _records
        .where((row) => row.recordId == recordId)
        .firstOrNull;
    if (record == null ||
        _loading ||
        _saving ||
        _editingField != null ||
        !_readableFields.contains(fieldName) ||
        !_writableFields.contains(fieldName) ||
        record.documentStatus != 0 ||
        record.authorityState != 'LOCAL_ONLY' ||
        _field(fieldName).readOnly ||
        _field(fieldName).calculation != null) {
      return;
    }
    final value = record.values[fieldName];
    setState(() {
      _selectedRecordId = recordId;
      _selectedField = fieldName;
      _editingRecordId = recordId;
      _editingField = fieldName;
      _editingInitialText = value?.toString() ?? '';
      _editingRevision = record.revision;
      _editError = null;
      _editController = TextEditingController(text: _editingInitialText);
      _inlineReferenceChoices = const {};
      _inlineReferenceMenuOpen = false;
      _inlineReferenceLoading = _field(fieldName).type == 'reference';
    });
    if (_field(fieldName).type == 'reference') {
      final controller = _editController!;
      final epoch = _projectionEpoch;
      final session = widget.store.authenticatedLocalSession;
      bool current() => mounted && !_sessionInvalidated &&
          epoch == _projectionEpoch && identical(controller, _editController) &&
          session != null && identical(session, widget.store.authenticatedLocalSession);
      unawaited(() async {
        final choices = await _authorizedReferenceChoices(
          _field(fieldName), controller.text, current);
        if (current()) setState(() {
          _inlineReferenceChoices = choices;
          _inlineReferenceLoading = false;
        });
      }());
    } else {
      _focusEditor();
    }
  }

  Future<Map<String, String>> _authorizedReferenceChoices(
    FieldDefinition field, String currentId, bool Function() isCurrent,
  ) async {
    if (field.referenceTo == null || !isCurrent()) return const {};
    final module = field.referenceModuleId ?? widget.moduleId;
    final scope = widget.scope;
    final applications = _applications;
    try {
      final raw = await applications.getDocType(module, field.referenceTo!);
      if (!isCurrent() || raw == null) return const {};
      final definition = DocTypeDefinition.fromJson(raw);
      if (definition.moduleId != module || definition.name != field.referenceTo) return const {};
      final ui = raw['ui'];
      final explicitTitle = ui is Map && ui['titleField'] != null;
      final records = await applications.listRecords(
        moduleId: module, docTypeName: field.referenceTo!, scope: scope, limit: 500);
      if (!isCurrent()) return const {};
      final choices = <String, String>{};
      for (final record in records) {
        if (record.moduleId != module || record.docTypeName != field.referenceTo) continue;
        final matches = record.schemaVersion == definition.schemaVersion;
        if (explicitTitle && !matches) continue;
        final label = runtimeRecordTitle(record,
          preferredField: matches ? definition.titleField : null,
          requirePreferredField: explicitTitle);
        if (label != null) choices[record.recordId] = label;
      }
      if (currentId.isNotEmpty && !choices.containsKey(currentId)) {
        final key = (module, field.referenceTo!, currentId);
        final labels = await loadRuntimeReferenceLabels(
          applications: applications, moduleId: widget.moduleId, scope: scope,
          fields: const [], records: const [], isCurrent: isCurrent,
          additionalReferences: [key]);
        if (!isCurrent()) return const {};
        if (labels[key] case final label?) choices[currentId] = label;
      }
      return isCurrent() ? Map.unmodifiable(choices) : const {};
    } on Object {
      return const {};
    }
  }

  void _focusEditor() {
    final controller = _editController;
    if (controller == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !_sessionInvalidated &&
          identical(controller, _editController) &&
          _editorFocus.context != null) {
        _editorFocus.requestFocus();
      }
    });
  }

  void _clearEditor() {
    final controller = _editController;
    _editController = null;
    if (controller != null) {
      _saving = false;
      _retiredEditors.add(controller);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_retiredEditors.remove(controller)) controller.dispose();
      });
    }
    _editingRecordId = null;
    _editingField = null;
    _editingInitialText = null;
    _inlineReferenceChoices = const {};
    _inlineReferenceLoading = false;
    _inlineReferenceMenuOpen = false;
    _editingRevision = null;
    _editError = null;
  }

  Future<bool> _requestLeave() async {
    final controller = _editController;
    final fieldName = _editingField;
    final recordId = _editingRecordId;
    if (_saving || _leaveDialogOpen) return false;
    if (controller == null || fieldName == null || recordId == null) {
      return true;
    }
    if (!_hasMeaningfulInlineEdit(controller, fieldName, recordId)) {
      setState(_clearEditor);
      return true;
    }

    final epoch = _projectionEpoch;
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.grid_leave_dirty_title'),
          content: const VentioText('native.ui.grid_leave_dirty_body'),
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
    if (!mounted ||
        _sessionInvalidated ||
        epoch != _projectionEpoch ||
        !identical(controller, _editController)) {
      return false;
    }
    if (choice == 'discard') {
      setState(_clearEditor);
      return true;
    }
    if (choice == 'save') {
      await _commitEdit();
      return mounted && _editingField == null;
    }
    return false;
  }

  Future<void> _handleSystemBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!navigator.canPop()) return;
    if (!await _requestLeave() || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true && navigator.canPop()) {
      navigator.pop();
    }
  }

  bool _hasMeaningfulInlineEdit(
    TextEditingController controller,
    String fieldName,
    String recordId,
  ) {
    if (controller.text == _editingInitialText) return false;
    final record = _records
        .where((item) => item.recordId == recordId)
        .firstOrNull;
    if (record == null) return true;
    final field = _field(fieldName);
    final parsed = _parseValue(field, controller.text);
    if ((controller.text.trim().isNotEmpty && parsed == null) ||
        field.validate(parsed) != null) {
      return true;
    }
    final current = record.values[fieldName];
    if (field.type == 'decimal' &&
        parsed is num &&
        current is num &&
        field.precision != null) {
      try {
        return ExactDecimal.toScaledInteger(parsed, field.precision!) !=
            ExactDecimal.toScaledInteger(current, field.precision!);
      } on Object {
        return true;
      }
    }
    return canonicalJson(parsed) != canonicalJson(current);
  }

  void _cancelEdit() {
    if (_saving || _sessionInvalidated) return;
    setState(_clearEditor);
    _focusSelected();
  }

  String _bulkPreviewRecordLabel(
    LocalExtensionRecord record,
    String changingFieldName,
    int index,
  ) {
    const preferredNames = {
      'display_name',
      'name',
      'title',
      'label',
      'product_name',
      'code',
      'barcode',
    };
    final titleField = widget.definition.titleField;
    final candidates = [
      ...widget.definition.fields.where(
        (field) => field.name == titleField,
      ),
      ...widget.definition.fields.where(
        (field) =>
            field.name != titleField &&
            field.name != changingFieldName &&
            preferredNames.contains(field.name),
      ),
      ...widget.definition.fields.where(
        (field) =>
            field.name != titleField &&
            field.name != changingFieldName &&
            !preferredNames.contains(field.name),
      ),
      // A single-field record can still be identified by its current value.
      ...widget.definition.fields.where(
        (field) => field.name == changingFieldName && field.name != titleField,
      ),
    ];
    for (final field in candidates) {
      if (!_readableFields.contains(field.name) ||
          (record.authorityState != 'LOCAL_ONLY' &&
              record.readableFields != null &&
              !record.readableFields!.contains(field.name))) {
        continue;
      }
      final rawValue = record.values[field.name];
      if (rawValue == null || rawValue.toString().trim().isEmpty) continue;
      final display = _gridDisplayValue(field, rawValue);
      if (display == '—' ||
          display == record.recordId ||
          display == context.ventioText('native.ui.report_value_unavailable') ||
          RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(display)) {
        continue;
      }
      if (field.name == titleField || field.name == changingFieldName) {
        return display;
      }
      final label = context.extensionMetadataText(field.labelKey, field.label);
      return '$label: $display';
    }
    return context.ventioText(
      'native.ui.selected_record_number',
      params: {'number': index + 1},
    );
  }

  Object? _parseValue(FieldDefinition field, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (field.type) {
      'integer' => int.tryParse(value),
      'decimal' => num.tryParse(value),
      'boolean' =>
        value == 'true'
            ? true
            : value == 'false'
            ? false
            : null,
      _ => raw,
    };
  }

  Future<void> _commitEdit() async {
    final recordId = _editingRecordId;
    final fieldName = _editingField;
    final controller = _editController;
    final expectedRevision = _editingRevision;
    if (!mounted ||
        _sessionInvalidated ||
        recordId == null ||
        fieldName == null ||
        controller == null ||
        expectedRevision == null ||
        _saving) {
      return;
    }
    final record = _records
        .where((row) => row.recordId == recordId)
        .firstOrNull;
    if (record == null ||
        !_readableFields.contains(fieldName) ||
        !_writableFields.contains(fieldName)) {
      _cancelEdit();
      return;
    }
    final field = _field(fieldName);
    final value = _parseValue(field, controller.text);
    if (field.type == 'reference' && (_inlineReferenceLoading ||
        (value != null && !_inlineReferenceChoices.containsKey(value)))) {
      return;
    }
    if ((controller.text.trim().isNotEmpty && value == null) ||
        field.validate(value) != null) {
      setState(() => _editError = 'Enter a valid value.');
      _focusEditor();
      return;
    }
    if (!_hasMeaningfulInlineEdit(controller, fieldName, recordId)) {
      _cancelEdit();
      return;
    }
    final epoch = _projectionEpoch;
    bool isCurrent() =>
        mounted &&
        !_sessionInvalidated &&
        epoch == _projectionEpoch &&
        identical(controller, _editController);
    setState(() {
      _saving = true;
      _editError = null;
    });
    try {
      await _applications.updateRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: recordId,
        scope: widget.scope,
        expectedRevision: expectedRevision,
        values: {fieldName: value},
      );
      if (!isCurrent()) return;
      setState(() {
        _clearEditor();
        _saving = false;
      });
      await _loadPage();
    } on Object {
      if (!isCurrent()) return;
      setState(() {
        _saving = false;
        _editError = 'The value could not be saved.';
      });
      _focusEditor();
    }
  }

  Future<void> _bulkEditSelected() async {
    if (_editingField != null || _saving || _loading) return;
    final selected = [
      for (final record in _records)
        if (_bulkSelectedRevisions[record.recordId] == record.revision &&
            record.documentStatus == 0)
          record,
    ];
    if (selected.isEmpty ||
        selected.length != _bulkSelectedRevisions.length ||
        !_writableFields.isNotEmpty ||
        !widget.definition.operations.contains('update')) {
      return;
    }
    final fields = [
      for (final field in widget.definition.fields)
        if (_writableFields.contains(field.name) &&
            field.childDocType == null &&
            field.calculation == null &&
            !field.readOnly &&
            const {
              'text',
              'long_text',
              'integer',
              'decimal',
              'boolean',
              'date',
              'datetime',
              'enum',
              'reference',
            }.contains(field.type))
          field,
    ];
    if (fields.isEmpty) return;
    var fieldName = fields.first.name;
    final controller = TextEditingController(
      text: selected.first.values[fieldName]?.toString() ?? '',
    );
    final dialogStore = widget.store;
    final dialogSession = widget.store.authenticatedLocalSession;
    final dialogModuleId = widget.moduleId;
    final dialogDefinition = widget.definition;
    final dialogScope = widget.scope;
    final dialogGeneration = _generation;
    StateSetter? updateDialog;
    var dialogOpen = true;
    var dialogInvalidated = false;
    Route<dynamic>? dialogRoute;
    TransitionRoute<dynamic>? closingDialogRoute;
    NavigatorState? dialogNavigator;
    var referencePreviewGeneration = 0;
    Map<String, String> referenceChoices = const {};
    String? choicesField;
    bool choicesLoading = false;

    void clearReferencePreview() {
      referencePreviewGeneration++;
      referenceChoices = const {};
      choicesField = null;
      choicesLoading = false;
    }

    void invalidateReferencePreview() {
      if (!dialogOpen || !mounted) return;
      dialogInvalidated = true;
      referencePreviewGeneration++;
      final route = dialogRoute;
      final navigator = dialogNavigator;
      if (route != null && navigator != null && route.isActive) {
        dialogRoute = null;
        dialogNavigator = null;
        navigator.removeRoute(route);
      }
    }

    final VoidCallback invalidationCallback = invalidateReferencePreview;

    bool dialogContextIsCurrent() =>
        mounted &&
        !dialogInvalidated &&
        dialogGeneration == _generation &&
        identical(widget.store, dialogStore) &&
        identical(widget.definition, dialogDefinition) &&
        widget.moduleId == dialogModuleId &&
        widget.scope == dialogScope &&
        identical(dialogSession, dialogStore.authenticatedLocalSession);

    Future<void> loadReferenceChoices(FieldDefinition field) async {
      if (field.referenceTo == null || !dialogContextIsCurrent()) return;
      final request = ++referencePreviewGeneration;
      bool isCurrent() => dialogOpen && dialogContextIsCurrent() &&
          request == referencePreviewGeneration && fieldName == field.name;
      try {
        final choices = await _authorizedReferenceChoices(
          field, controller.text.trim(), isCurrent);
        if (isCurrent()) referenceChoices = choices;
      } finally {
        if (isCurrent()) {
          choicesLoading = false;
          updateDialog?.call(() {});
        }
      }
    }

    _invalidateBulkReferencePreview = invalidationCallback;
    Map<String, dynamic>? patch;
    try {
      patch = await showDialog<Map<String, dynamic>>(
        context: context,
        useRootNavigator: false,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) {
            updateDialog = setDialogState;
            dialogRoute = ModalRoute.of(context);
            closingDialogRoute ??= ModalRoute.of(context);
            dialogNavigator = Navigator.of(context);
            final currentDialogRoute = dialogRoute;
            final currentDialogNavigator = dialogNavigator;
            if (!dialogContextIsCurrent()) {
              if (currentDialogRoute != null &&
                  currentDialogNavigator != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (currentDialogRoute.isActive &&
                      currentDialogNavigator.mounted) {
                    currentDialogNavigator.removeRoute(currentDialogRoute);
                  }
                });
              }
              return AlertDialog(
                content: const VentioText('native.ui.report_value_unavailable'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const VentioText('native.ui.cancel'),
                  ),
                ],
              );
            }
            final field = fields.firstWhere((item) => item.name == fieldName);
            if (field.type == 'reference' && choicesField != field.name) {
              choicesField = field.name;
              choicesLoading = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (dialogOpen && dialogContextIsCurrent() && fieldName == field.name) {
                  unawaited(loadReferenceChoices(field));
                }
              });
            }
            final parsed = _parseValue(field, controller.text);
            final valid =
                (controller.text.trim().isEmpty || parsed != null) &&
                field.validate(parsed) == null &&
                (field.type != 'reference' || (!choicesLoading &&
                    (parsed == null || referenceChoices.containsKey(parsed))));
            final contextIsCurrent = dialogContextIsCurrent();
            String replacementValue;
            if (field.type == 'reference') {
              replacementValue = parsed == null
                  ? context.ventioText('native.ui.not_set')
                  : contextIsCurrent
                      ? referenceChoices[parsed] ?? context.ventioText('native.ui.report_value_unavailable')
                      : context.ventioText('native.ui.report_value_unavailable');
            } else {
              replacementValue = _gridDisplayValue(field, parsed);
            }
            return AlertDialog(
              key: const ValueKey('s067-bulk-update-preview'),
              title: selected.length == 1
                  ? const VentioText('native.ui.bulk_edit_one_record')
                  : VentioText(
                      'native.ui.bulk_edit_many_records',
                      params: {'count': selected.length},
                    ),
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    VentioFieldMenu<String>(
                      key: const ValueKey('s067-bulk-update-field'),
                      label: context.ventioText('native.ui.grid_bulk_edit_field'),
                      value: fieldName,
                      items: [
                        for (final item in fields)
                          VentioFieldMenuItem(
                            value: item.name,
                            label: context.extensionMetadataText(item.labelKey, item.label),
                          ),
                      ],
                      onChanged: (value) {
                        setDialogState(() {
                          clearReferencePreview();
                          fieldName = value;
                          controller.text = selected.first.values[fieldName]?.toString() ?? '';
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    if (field.type == 'reference') ...[
                      Text(context.ventioText('native.ui.grid_new_field_value', params: {
                        'field': context.extensionMetadataText(field.labelKey, field.label),
                      })),
                      const SizedBox(height: 6),
                      VentioFieldMenu<String>(
                        key: const ValueKey('s067-bulk-update-value'),
                        label: choicesLoading
                            ? context.ventioText('native.ui.grid_loading_references')
                            : context.ventioText('native.ui.grid_select_reference'),
                        value: controller.text,
                        showLabelPrefix: false,
                        items: [
                          if (!field.required)
                            VentioFieldMenuItem(value: '', label: context.ventioText('native.ui.not_set')),
                          for (final entry in referenceChoices.entries)
                            VentioFieldMenuItem(value: entry.key, label: entry.value),
                        ],
                        onChanged: choicesLoading ? null : (value) => setDialogState(() {
                          controller.text = value;
                        }),
                      ),
                      if (choicesLoading) const LinearProgressIndicator(),
                    ] else
                      TextField(
                        key: const ValueKey('s067-bulk-update-value'),
                        controller: controller,
                        decoration: InputDecoration(
                          labelText: context.ventioText('native.ui.grid_new_field_value', params: {
                            'field': context.extensionMetadataText(field.labelKey, field.label),
                          }),
                          errorText: valid ? null : context.ventioText('native.ui.grid_enter_valid_value'),
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                    const SizedBox(height: 16),
                    const Divider(),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (
                              var index = 0;
                              index < selected.length;
                              index++
                            )
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  _bulkPreviewRecordLabel(
                                    selected[index],
                                    field.name,
                                    index,
                                  ),
                                ),
                                subtitle: Text(
                                  '${context.extensionMetadataText(field.labelKey, field.label)}: '
                                  '${_gridDisplayValue(field, selected[index].values[field.name])} → '
                                  '$replacementValue',
                                  softWrap: true,
                                ),
                              ),
                          ],
                        ),
                      ),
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
                  key: const ValueKey('s067-bulk-update-apply'),
                  onPressed: valid && contextIsCurrent
                      ? () => Navigator.pop(context, {fieldName: parsed})
                      : null,
                  child: VentioText(
                    'native.ui.bulk_edit_apply_count',
                    params: {'count': selected.length},
                  ),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      dialogOpen = false;
      clearReferencePreview();
      if (identical(_invalidateBulkReferencePreview, invalidationCallback)) {
        _invalidateBulkReferencePreview = null;
      }
      dialogRoute = null;
      dialogNavigator = null;
      // The dialog result completes before its reverse transition. Its
      // TextField may still be mounted until the route overlay is removed.
      await closingDialogRoute?.completed;
      controller.dispose();
    }
    if (patch == null || !mounted) return;
    if (!dialogContextIsCurrent()) return;
    final epoch = _projectionEpoch;
    bool isCurrent() =>
        mounted && !_sessionInvalidated && epoch == _projectionEpoch;
    setState(() => _saving = true);
    LocalBulkRecordUpdateReport report;
    try {
      report = await _applications.applyBulkRecordUpdate(
        request: LocalBulkRecordUpdateRequest(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          scope: widget.scope,
          records: [
            for (final record in selected)
              LocalBulkRecordUpdate(
                recordId: record.recordId,
                expectedRevision: record.revision,
              ),
          ],
          values: patch,
        ),
      );
    } on Object {
      if (!mounted || !isCurrent()) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey('s067-bulk-update-error'),
          content: Text('No records were changed. Reload and try again.'),
        ),
      );
      return;
    }
    if (!mounted || !isCurrent()) return;
    setState(() {
      _saving = false;
      if (report.committed) _bulkSelectedRevisions.clear();
    });
    if (!report.committed) {
      final failed = report.rows
          .where((row) => row.status == 'FAILED')
          .firstOrNull;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey('s067-bulk-update-failed'),
          content: Text(
            'No records were changed${failed?.errorCode == null ? '.' : ' (${failed!.errorCode}).'}',
          ),
        ),
      );
    }
    await _loadPage();
  }

  void _toggleBulkRow(LocalExtensionRecord record, bool selected) {
    if (_editingField != null || _saving) return;
    setState(() {
      if (selected) {
        _bulkSelectedRevisions[record.recordId] = record.revision;
      } else {
        _bulkSelectedRevisions.remove(record.recordId);
      }
    });
  }

  Future<void> _changePage(int delta) async {
    if (_editingField != null || _saving) return;
    if (_loading) return;
    final next = _pageIndex + delta;
    if (next < 0 || next >= _gridMaximumRecords ~/ _gridPageSize) return;
    if (delta > 0 && !_hasNextPage) return;
    _clearEditor();
    _bulkSelectedRevisions.clear();
    setState(() => _pageIndex = next);
    await _loadPage(retainProjection: true);
    _reconcileSelection();
  }

  Future<void> _saveColumnOrder(List<LocalGridColumnPreference> columns) async {
    if (_sessionInvalidated || _columnPreferenceSaving) return;
    final epoch = _projectionEpoch;
    final session = widget.store.authenticatedLocalSession;
    bool current() => mounted && !_sessionInvalidated &&
        epoch == _projectionEpoch &&
        identical(session, widget.store.authenticatedLocalSession);
    setState(() => _columnPreferenceSaving = true);
    try {
      final saved = await _preferences.save(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        orderedFieldNames: [for (final column in columns) column.fieldName],
        widthsByFieldName: {
          for (final column in columns)
            column.fieldName: column.widthLogicalPixels,
        },
      );
      if (current()) {
        _queryMetadataVersion = null;
        setState(() => _columns = saved.columns);
      }
    } on Object {
      if (current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Grid preferences could not be saved.')),
        );
      }
    } finally {
      if (current()) setState(() {
        _columnPreferenceSaving = false;
        _resizeColumns = null;
        _resizingColumn = null;
      });
    }
  }

  bool get _canResizeColumns => !_loading && !_saving &&
      !_sessionInvalidated && _editingField == null && !_columnPreferenceSaving;

  void _startColumnResize(
    LocalGridColumnPreference column, List<LocalGridColumnPreference> displayed,
  ) {
    if (!_canResizeColumns || _resizingColumn != null) return;
    setState(() {
      _resizingColumn = column.fieldName;
      _resizeWidth = column.widthLogicalPixels.toDouble();
      _resizeColumns = List.of(displayed);
    });
  }

  void _updateColumnResize(String field, double delta) {
    if (_resizingColumn != field || !_canResizeColumns || _resizeColumns == null) return;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    _resizeWidth = (_resizeWidth + delta * direction).clamp(80.0, 600.0).toDouble();
    setState(() {
      _resizeColumns = [
        for (final column in _resizeColumns!)
          if (column.fieldName == field)
            LocalGridColumnPreference(fieldName: field, widthLogicalPixels: _resizeWidth.round())
          else column,
      ];
    });
  }

  void _finishColumnResize(String field, {bool cancel = false}) {
    if (_resizingColumn != field || _resizeColumns == null) return;
    final columns = _resizeColumns!;
    if (cancel || !_canResizeColumns) {
      setState(() {
        _resizeColumns = null;
        _resizingColumn = null;
      });
      return;
    }
    setState(() => _resizingColumn = null);
    unawaited(_saveColumnOrder(columns));
  }

  // Fit uses only the currently authorized page and never saves data values.
  Future<void> _fitColumns() async {
    if (!_canResizeColumns || _resizingColumn != null) return;
    final columns = _visibleColumns;
    if (columns.isEmpty) return;
    final theme = Theme.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }
    final fitted = <LocalGridColumnPreference>[];
    for (final column in columns) {
      final field = _field(column.fieldName);
      final label = context.extensionMetadataText(field.labelKey, field.label);
      var width = measure(label, theme.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600)) + 52;
      for (final record in _records) {
        final display = _gridDisplayValue(field, record.values[field.name]);
        final candidate = measure(display, theme.textTheme.bodyMedium) + 28;
        if (candidate > width) width = candidate;
      }
      // Keep narrow fields usable and unusually long text scroll-friendly.
      fitted.add(LocalGridColumnPreference(
        fieldName: column.fieldName,
        widthLogicalPixels: width.ceil().clamp(100, 600).toInt(),
      ));
    }
    await _saveColumnOrder(fitted);
  }

  Future<void> _adjustColumn(String name, String action, List<LocalGridColumnPreference> displayed) async {
    if (!_canResizeColumns || _resizingColumn != null) return;
    final current = displayed.toList();
    final index = current.indexWhere((column) => column.fieldName == name);
    if (index < 0) return;
    if (action == 'left' && index > 0) {
      final item = current.removeAt(index);
      current.insert(index - 1, item);
    } else if (action == 'right' && index + 1 < current.length) {
      final item = current.removeAt(index);
      current.insert(index + 1, item);
    } else if (action == 'wider' || action == 'narrower') {
      final old = current[index];
      current[index] = LocalGridColumnPreference(
        fieldName: name,
        widthLogicalPixels:
            (old.widthLogicalPixels + (action == 'wider' ? 20 : -20))
                .clamp(80, 600)
                .toInt(),
      );
    }
    await _saveColumnOrder(current);
  }

  Future<void> _openRecord(LocalExtensionRecord record) async {
    if (_editingField != null || _saving) return;
    if (_sessionInvalidated || _loading) return;
    final epoch = _projectionEpoch;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordDetailsPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          record: record,
          attachmentServiceFactory: widget.attachmentServiceFactory,
        ),
      ),
    );
    if (changed == true &&
        mounted &&
        !_sessionInvalidated &&
        epoch == _projectionEpoch) {
      await _loadPage();
    }
  }

  Future<void> _editRecordDirect(LocalExtensionRecord record) async {
    if (_sessionInvalidated || _loading || _saving || _editingField != null) {
      return;
    }
    final epoch = _projectionEpoch;
    final session = widget.store.authenticatedLocalSession;
    final generation = _generation;
    try {
      final current = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: record.recordId,
        scope: widget.scope,
      );
      if (!mounted ||
          _sessionInvalidated ||
          epoch != _projectionEpoch ||
          generation != _generation ||
          !identical(session, widget.store.authenticatedLocalSession)) {
        return;
      }
      if (current == null ||
          current.documentStatus != 0 ||
          !widget.definition.operations.contains('update') ||
          _writableFields.isEmpty ||
          current.authorityState != 'LOCAL_ONLY') {
        throw const FormatException('Record edit unavailable.');
      }
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => DynamicRecordFormPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: widget.definition,
            scope: widget.scope,
            record: current,
            readableFields: _readableFields,
            writableFields: _writableFields,
          ),
        ),
      );
      if (changed == true &&
          mounted &&
          !_sessionInvalidated &&
          epoch == _projectionEpoch &&
          identical(session, widget.store.authenticatedLocalSession)) {
        await _loadPage();
      }
    } on Object {
      if (mounted && !_sessionInvalidated && epoch == _projectionEpoch) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Record edit is unavailable.')),
        );
      }
    }
  }

  Future<void> _createRecord() async {
    if (_editingField != null || _saving || _loading) return;
    if (_sessionInvalidated) return;
    final epoch = _projectionEpoch;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
        ),
      ),
    );
    if (changed == true &&
        mounted &&
        !_sessionInvalidated &&
        epoch == _projectionEpoch) {
      await _loadPage(reset: true);
    }
  }

  Future<void> _importCsv() async {
    if (_editingField != null || _saving || _loading) return;
    if (_sessionInvalidated) return;
    final epoch = _projectionEpoch;
    final committed = await showDialog<bool>(
      context: context,
      builder: (context) => LocalCsvImportDialog(
        store: widget.store,
        moduleId: widget.moduleId,
        definition: widget.definition,
        scope: widget.scope,
        writableFields: Set.unmodifiable(_writableFields),
      ),
    );
    if (committed == true &&
        mounted &&
        !_sessionInvalidated &&
        epoch == _projectionEpoch) {
      await _loadPage(reset: true);
    }
  }

  Future<File?> _chooseCsvDestination() async {
    final directory = await getApplicationDocumentsDirectory();
    if (!mounted) return null;
    final safeName = widget.definition.name.replaceAll(
      RegExp(r'[^A-Za-z0-9._-]'),
      '_',
    );
    final controller = TextEditingController(
      text: p.join(directory.path, '${safeName}_export.csv'),
    );
    final formKey = GlobalKey<FormState>();
    final path = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export CSV'),
        content: Form(
          key: formKey,
          child: TextFormField(
            key: const ValueKey('csv-export-destination'),
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'File path',
              helperText: 'Choose an absolute path in an existing folder.',
            ),
            validator: (value) {
              final candidate = value?.trim() ?? '';
              if (candidate.isEmpty || !p.isAbsolute(candidate)) {
                return 'Enter an absolute file path.';
              }
              if (p.extension(candidate).toLowerCase() != '.csv') {
                return 'Choose a .csv filename.';
              }
              return null;
            },
            onFieldSubmitted: (_) {
              if (formKey.currentState?.validate() == true) {
                Navigator.pop(context, controller.text.trim());
              }
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('csv-export-confirm'),
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Export'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path == null) return null;
    return File(path);
  }

  Future<void> _exportCsv() async {
    if (_editingField != null || _saving) return;
    if (_exporting || _loading) return;
    final exportStore = widget.store;
    final exportService = _applications;
    final exportDefinition = widget.definition;
    final exportScope = widget.scope;
    final exportModule = widget.moduleId;
    final exportGeneration = _generation;
    final exportSession = exportStore.authenticatedLocalSession;
    final exportSearch = _searchController.text;
    final exportFilterField = _filterField;
    final exportFilterContains = _filterController.text;
    final exportSortTerms = [
      for (var index = 0; index < _sortFieldSelections.length; index++)
        if (_sortFieldSelections[index] case final fieldName?)
          LocalRecordSortTerm(
            fieldName: fieldName,
            ascending: index < _sortAscending.length
                ? _sortAscending[index]
                : true,
          ),
    ];
    bool isCurrent() =>
        mounted &&
        identical(exportStore, widget.store) &&
        identical(exportDefinition, widget.definition) &&
        exportScope == widget.scope &&
        exportModule == widget.moduleId &&
        exportGeneration == _generation &&
        identical(exportSession, exportStore.authenticatedLocalSession);
    final selectedFields = _visibleColumns
        .map((column) => column.fieldName)
        .toList(growable: false);
    if (selectedFields.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No readable fields are available.')),
        );
      return;
    }
    File? destination;
    try {
      destination = await _chooseCsvDestination();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('CSV export is unavailable.')),
          );
      }
      return;
    }
    final selectedDestination = destination;
    if (selectedDestination == null || !isCurrent()) return;
    // The existing CSV import contract uses stable reference IDs. Keep that
    // machine-readable format until a separate display-label export is
    // explicitly selected and authorized; never silently substitute titles.
    setState(() => _exporting = true);
    try {
      final result =
          await LocalCsvExportService(
            LocalApplicationCsvExportSource(exportService),
          ).export(
            destination: selectedDestination,
            moduleId: exportModule,
            docTypeName: exportDefinition.name,
            scope: exportScope,
            selectedFields: selectedFields,
            search: exportSearch,
            filterField: exportFilterField,
            filterContains: exportFilterContains,
            sortTerms: exportSortTerms,
            isCancelled: () => !isCurrent(),
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Exported ${result.recordCount} records.')),
          );
      }
    } on LocalCsvExportCancelled {
      // Leaving the page cancels between records and removes the partial file.
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('CSV export failed. No file was published.'),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  double _recordRowHeight(LocalExtensionRecord record) =>
      _editingRecordId == record.recordId ? 68 : 40;

  Widget _cell(LocalExtensionRecord record, LocalGridColumnPreference column, Color rowColor) {
    final fieldName = column.fieldName;
    final field = _field(fieldName);
    final numeric = const {'integer', 'decimal'}.contains(field.type);
    final displayValue = _gridDisplayValue(field, record.values[fieldName]);
    final isEditing =
        _editingRecordId == record.recordId && _editingField == fieldName;
    final selected =
        _selectedRecordId == record.recordId && _selectedField == fieldName;
    final writable = _writableFields.contains(fieldName);
    final generation = _generation;
    final key = ValueKey<String>(
      's050-grid-cell:${record.recordId}:$fieldName',
    );
    return SizedBox(
      width: column.widthLogicalPixels.toDouble(),
      height: _recordRowHeight(record),
      child: Focus(
        key: key,
        focusNode: _focusNode(record.recordId, fieldName),
        canRequestFocus: writable,
        onKeyEvent: (node, event) =>
            _handleCellKey(record.recordId, fieldName, event),
        child: Listener(
          // Mouse selection must not wait for the double-tap gesture arena:
          // the next physical key belongs to the cell the user just clicked.
          // Touch retains normal tap/scroll gesture arbitration.
          onPointerDown: (event) {
            if (event.kind == PointerDeviceKind.mouse &&
                event.buttons == kPrimaryMouseButton &&
                generation == _generation) {
              _select(record.recordId, fieldName);
            }
          },
          child: InkWell(
            canRequestFocus: false,
            // A spreadsheet cell has one explicit selection state. Do not
            // paint separate Material hover/press/focus ink highlights.
            splashFactory: NoSplash.splashFactory,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            // Keep recognizers installed throughout editing. Removing the
            // double-tap recognizer during a rebuild can release a pending
            // single tap into an InkResponse that is still building.
            onTap: () {
              if (generation == _generation) {
                _select(record.recordId, fieldName);
              }
            },
            onDoubleTap: () {
              if (generation == _generation) {
                _beginEdit(record.recordId, fieldName);
              }
            },
            child: Container(
              alignment: numeric ? Alignment.centerRight : Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: selected
                    ? Color.alphaBlend(Theme.of(context).colorScheme.primary.withValues(alpha: 0.10), rowColor)
                    : rowColor,
                border: Border(
                  right: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.75)),
                  bottom: BorderSide(
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.65),
                    width: selected ? 2 : 1,
                  ),
                ),
              ),
              child: isEditing && field.type == 'reference'
                  ? TapRegion(
                      onTapOutside: (event) {
                        if (!_inlineReferenceMenuOpen && !_saving &&
                            !_leaveDialogOpen && ModalRoute.of(context)?.isCurrent == true) {
                          _cancelEdit();
                        }
                      },
                      child: Row(children: [
                      Expanded(
                        child: VentioFieldMenu<String>(
                          key: ValueKey<String>('s050-grid-editor:${record.recordId}:$fieldName'),
                          label: _inlineReferenceLoading
                              ? context.ventioText('native.ui.grid_loading_references')
                              : context.ventioText('native.ui.grid_select_reference'),
                          value: _editController?.text,
                          showLabelPrefix: false,
                          onOpen: () => _inlineReferenceMenuOpen = true,
                          onClose: () {
                            _inlineReferenceMenuOpen = false;
                            final controller = _editController;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && controller != null &&
                                  identical(controller, _editController) &&
                                  !_inlineReferenceMenuOpen && !_saving &&
                                  controller.text == _editingInitialText) {
                                _cancelEdit();
                              }
                            });
                          },
                          items: [
                            if (!field.required)
                              VentioFieldMenuItem(value: '', label: context.ventioText('native.ui.not_set')),
                            for (final entry in _inlineReferenceChoices.entries)
                              VentioFieldMenuItem(value: entry.key, label: entry.value),
                          ],
                          onChanged: _saving || _inlineReferenceLoading ? null : (value) {
                            _editController?.text = value;
                            unawaited(_commitEdit());
                          },
                        ),
                      ),
                      IconButton(
                        constraints: const BoxConstraints.tightFor(width: 28, height: 32),
                        padding: EdgeInsets.zero,
                        tooltip: context.ventioText('native.ui.cancel'),
                        onPressed: _saving ? null : _cancelEdit,
                        icon: const Icon(Icons.close, size: 16),
                      ),
                    ]))
                  : isEditing
                  ? Focus(
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.escape) {
                          _cancelEdit();
                          return KeyEventResult.handled;
                        }
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.enter) {
                          _commitEdit();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        key: ValueKey<String>(
                          's050-grid-editor:${record.recordId}:$fieldName',
                        ),
                        controller: _editController,
                        focusNode: _editorFocus,
                        autofocus: true,
                        readOnly: _saving,
                        onTapOutside: (event) {
                          if (event.kind == PointerDeviceKind.mouse &&
                              event.buttons == kPrimaryMouseButton &&
                              !_leaveDialogOpen &&
                              ModalRoute.of(context)?.isCurrent == true) {
                            unawaited(_commitEdit());
                          }
                        },
                        keyboardType:
                            field.type == 'integer' || field.type == 'decimal'
                            ? const TextInputType.numberWithOptions(
                                decimal: true,
                              )
                            : TextInputType.text,
                        textInputAction: TextInputAction.done,
                        onEditingComplete: () {},
                        onSubmitted: (_) => _commitEdit(),
                        decoration: InputDecoration(
                          isDense: true,
                          errorText: _editError,
                          border: InputBorder.none,
                        ),
                      ),
                    )
                  : Tooltip(
                      message: displayValue,
                      child: Text(
                        displayValue,
                        textAlign: numeric ? TextAlign.right : TextAlign.left,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontFeatures: numeric ? const [FontFeature.tabularFigures()] : null,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  String _gridDisplayValue(FieldDefinition field, Object? value) {
    if (value is List || value is Map) return '—';
    return runtimeReferenceDisplayValue(
      context,
      field,
      value,
      moduleId: widget.moduleId,
      labels: _referenceLabels,
    );
  }

  String _queryFieldLabel(BuildContext context, FieldDefinition field) {
    final label = context.extensionMetadataText(field.labelKey, field.label);
    if (field.type != 'reference') return label;
    return '$label (${context.ventioText('native.ui.grid_reference_id_suffix')})';
  }

  String _displayGroupValue(BuildContext context, Object? value) {
    if (value == null) return context.ventioText('native.ui.none');
    if (value is String && value.isEmpty) {
      return context.ventioText('native.ui.empty_text_value');
    }
    if (_loadedGroupBy case final groupFieldName?) {
      return _gridDisplayValue(_field(groupFieldName), value);
    }
    return value.toString();
  }

  InputDecoration _compactQueryDecoration(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    filled: true,
    fillColor: Theme.of(context).colorScheme.surface,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
  );

  Widget _searchField(BuildContext context) => TextField(
    controller: _searchController,
    focusNode: _searchFocus,
    readOnly: _editingField != null || _saving,
    decoration: _compactQueryDecoration(
      context.ventioText('native.ui.search_records'),
    ).copyWith(
      prefixIcon: Tooltip(
        message: context.ventioText('native.ui.grid_search_stored_values'),
        child: const Icon(Icons.search, size: 19),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      suffixIcon: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _searchController,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: context.ventioText('native.ui.grid_clear_search'),
                onPressed: () {
                  if (_editingField != null || _saving) return;
                  _searchController.clear();
                  _queueQueryRefresh(immediate: true);
                },
                icon: const Icon(Icons.clear),
              ),
      ),
    ),
    onChanged: (_) => _queueQueryRefresh(),
    onSubmitted: (_) => _queueQueryRefresh(immediate: true),
  );

  Widget _filterFieldDropdown(BuildContext context) =>
      VentioFieldMenu<String>(
        label: context.ventioText('native.ui.filter_field'),
        value: _filterField,
        items: [
          for (final field in widget.definition.fields)
            if (_readableFields.contains(field.name))
              VentioFieldMenuItem(
                value: field.name,
                label: context.extensionMetadataText(field.labelKey, field.label),
              ),
        ],
        onChanged: _editingField != null || _saving
            ? null
            : (value) {
                if (!_readableFields.contains(value)) return;
                setState(() {
                  _filterField = value;
                  _pageIndex = 0;
                });
                _loadPage(reset: true, retainProjection: true);
              },
      );

  Widget _filterValueField(BuildContext context) => TextField(
    controller: _filterController,
    focusNode: _filterFocus,
    enabled: _filterField != null,
    readOnly: _editingField != null || _saving,
    decoration: _compactQueryDecoration(
      context.ventioText('native.ui.grid_filter_contains'),
    ).copyWith(
      suffixIcon: _filterField != null && _field(_filterField!).type == 'reference'
          ? Tooltip(
              message: context.ventioText('native.ui.grid_reference_filter_by_id'),
              child: const Icon(Icons.info_outline, size: 18),
            )
          : null,
      suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    ),
    onChanged: (_) => _queueQueryRefresh(),
    onSubmitted: (_) => _queueQueryRefresh(immediate: true),
  );

  void _clearFilter() {
    if (_editingField != null || _saving) return;
    setState(() {
      _filterField = null;
      _filterController.clear();
      _pageIndex = 0;
    });
    _loadPage(reset: true, retainProjection: true);
  }

  List<Widget> _queryControls(BuildContext context) => [
    SizedBox(width: 248, child: _searchField(context)),
    SizedBox(width: 180, child: _filterFieldDropdown(context)),
    SizedBox(width: 195, child: _filterValueField(context)),
    IconButton(
      tooltip: context.ventioText('native.ui.grid_clear_filter'),
      onPressed: _filterField == null && _filterController.text.isEmpty ? null : _clearFilter,
      icon: const Icon(Icons.clear, size: 18),
    ),
  ];

  void _clearBulkSelection() {
    if (_editingField != null || _saving) return;
    if (_bulkSelectedRevisions.isEmpty) return;
    setState(_bulkSelectedRevisions.clear);
  }

  bool get _hasActiveQuery =>
      _searchController.text.trim().isNotEmpty ||
      (_filterField != null && _filterController.text.trim().isNotEmpty);

  // A text query keeps the previous authorized projection visible, but
  // non-interactive, until a fresh result arrives. Reuse that widget tree
  // rather than rebuilding all cells for the temporary loading state.
  Widget _tableForBuild(Widget Function() create) {
    if (_loading && _retainTextTable && _retainProjectionWhileLoading &&
        _lastTable != null) {
      return _lastTable!;
    }
    final table = create();
    _lastTable = _loading ? null : table;
    return table;
  }

  @override
  Widget build(BuildContext context) {
    Stopwatch? clock;
    assert(() {
      clock = Stopwatch()..start();
      return true;
    }());
    try {
      return _buildGrid(context);
    } finally {
      assert(() {
        if (clock!.elapsedMicroseconds >= 8000) {
          debugPrint('[VENTIO-PERF] gridWidgetBuildMs=${clock!.elapsedMilliseconds} '
              'rows=${_records.length} loading=$_loading');
        }
        return true;
      }());
    }
  }

  Widget _buildGrid(BuildContext context) {
    final columns = _visibleColumns;
    final canCreate = widget.definition.operations.contains('create');
    final canBulkEdit =
        widget.definition.operations.contains('update') &&
        _writableFields.isNotEmpty;
    final selectableRows = _displayedRecords.where((record) => record.documentStatus == 0).toList(growable: false);
    final selectedVisibleCount = selectableRows.where((record) => _bulkSelectedRevisions[record.recordId] == record.revision).length;
    final allVisibleSelected = selectableRows.isNotEmpty && selectedVisibleCount == selectableRows.length;
    final canApplyBulkSelection =
        _bulkSelectedRevisions.isNotEmpty &&
        _bulkSelectedRevisions.entries.every((entry) {
          final record = _records
              .where((item) => item.recordId == entry.key)
              .firstOrNull;
          return record != null &&
              record.revision == entry.value &&
              record.documentStatus == 0;
        });
    final canImport =
        _writableFields.isNotEmpty &&
        (widget.definition.operations.contains('create') ||
            widget.definition.operations.contains('update'));
    final canEditRows =
        widget.definition.operations.contains('update') &&
        _writableFields.isNotEmpty;
    final hasListRowActions = widget.definition.actions.any(
      (item) => item.placement == 'listRow',
    );
    final rowActionsWidth =
        (canBulkEdit ? 36.0 : 0.0) +
        36.0 +
        (canEditRows ? 36.0 : 0.0) +
        (hasListRowActions ? 36.0 : 0.0) + 1;
    final compactAppBar = MediaQuery.sizeOf(context).width < 900;
    final listToolbarActions = widget.definition.actions.where(
      (item) => item.placement == 'listToolbar',
    );
    final canExport = !_loading && !_exporting && _visibleColumns.isNotEmpty;
    final groups = _pageGroups();
    final groupField = _loadedGroupBy == null ? null : _field(_loadedGroupBy!);
    final groupTotals = <String, int>{
      if (groupField != null)
        for (final count in _groupCounts)
          localRecordGroupIdentity(groupField, count.value): count.count,
    };
    final colors = Theme.of(context).colorScheme;
    final rowOrdinals = <String, int>{
      for (var index = 0; index < _records.length; index++)
        _records[index].recordId: index,
    };
    Color recordColor(LocalExtensionRecord record) {
      if (_bulkSelectedRevisions.containsKey(record.recordId)) {
        return Color.alphaBlend(colors.primary.withValues(alpha: 0.055), colors.surface);
      }
      return (rowOrdinals[record.recordId] ?? 0).isOdd
          ? Color.alphaBlend(colors.onSurface.withValues(alpha: 0.025), colors.surface)
          : colors.surface;
    }
    // Older grids start at 180px for every field. Adapt this untouched
    // default; explicit saved widths remain exact, including after resize.
    List<LocalGridColumnPreference> viewportColumns(double width) {
      final resizing = _resizeColumns;
      if (resizing != null && resizing.length == columns.length &&
          resizing.every((item) => columns.any((column) => column.fieldName == item.fieldName))) {
        return resizing;
      }
      if (columns.isEmpty || columns.any((column) => column.widthLogicalPixels != 180)) return columns;
      final result = <LocalGridColumnPreference>[];
      for (final column in columns) {
        final field = _field(column.fieldName);
        final label = context.extensionMetadataText(field.labelKey, field.label);
        var maxChars = 0;
        for (final record in _records) {
          final length = _gridDisplayValue(field, record.values[field.name]).length;
          if (length > maxChars) maxChars = length;
        }
        final numeric = const {'integer', 'decimal', 'boolean'}.contains(field.type);
        final minimum = numeric ? 110 : field.type == 'date' || field.type == 'datetime' ? 150 : 125;
        final maximum = numeric ? 190 : 440;
        final headerWidth = label.length * 8 + 46;
        final valueWidth = maxChars * 8 + 24;
        final natural = (headerWidth > valueWidth ? headerWidth : valueWidth)
            .clamp(minimum, maximum).toInt();
        result.add(LocalGridColumnPreference(fieldName: field.name, widthLogicalPixels: natural));
      }
      // Give only the most descriptive text field additional room. Avoid
      // turning short IDs, categories and numeric values into oversized cells.
      final textColumns = result.where((column) =>
        const {'text', 'long_text'}.contains(_field(column.fieldName).type)).toList()
        ..sort((a, b) => b.widthLogicalPixels.compareTo(a.widthLogicalPixels));
      final total = result.fold<double>(rowActionsWidth, (sum, column) => sum + column.widthLogicalPixels);
      if (textColumns.isNotEmpty && width > total) {
        final candidate = textColumns.first;
        final index = result.indexWhere((column) => column.fieldName == candidate.fieldName);
        result[index] = LocalGridColumnPreference(
          fieldName: candidate.fieldName,
          widthLogicalPixels: (candidate.widthLogicalPixels + (width - total).floor())
              .clamp(candidate.widthLogicalPixels, 440).toInt(),
        );
      }
      return result;
    }
    Widget buildColumnHeader(LocalGridColumnPreference column, List<LocalGridColumnPreference> displayed) {
      final field = _field(column.fieldName);
      final colors = Theme.of(context).colorScheme;
      final label = context.extensionMetadataText(field.labelKey, field.label);
      final sortIndex = _sortFieldSelections.indexOf(column.fieldName);
      return Container(
        width: column.widthLogicalPixels.toDouble(),
        height: 40,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          border: Border(
            bottom: BorderSide(color: colors.outlineVariant),
          ),
        ),
        child: Row(children: [
          Expanded(
            child: Tooltip(
              message: label,
              child: InkWell(
                onTap: () => _toggleHeaderSort(column.fieldName),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
                  child: Row(children: [
                    Expanded(child: Text(label,
                      textAlign: TextAlign.start,
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600, color: colors.onSurface))),
                    if (sortIndex >= 0) ...[
                      Icon(_sortAscending[sortIndex] ? Icons.arrow_upward : Icons.arrow_downward,
                        size: 14, color: colors.primary),
                      if (_sortFieldSelections.length > 1)
                        Text('${sortIndex + 1}', style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ]),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 24,
            child: PopupMenuButton<String>(
              tooltip: context.ventioText('native.ui.grid_column_options'),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.keyboard_arrow_down, size: 16, color: colors.onSurfaceVariant),
              enabled: _canResizeColumns && _resizingColumn == null,
              onSelected: (action) => _adjustColumn(column.fieldName, action, displayed),
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'left', child: VentioText('native.ui.grid_column_move_left')),
                PopupMenuItem(value: 'right', child: VentioText('native.ui.grid_column_move_right')),
                PopupMenuItem(value: 'wider', child: VentioText('native.ui.grid_column_widen')),
                PopupMenuItem(value: 'narrower', child: VentioText('native.ui.grid_column_narrow')),
              ],
            ),
          ),
          MouseRegion(
            cursor: _canResizeColumns ? SystemMouseCursors.resizeColumn : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: _canResizeColumns
                  ? (_) => _startColumnResize(column, displayed) : null,
              onHorizontalDragUpdate: _canResizeColumns
                  ? (event) => _updateColumnResize(column.fieldName, event.delta.dx) : null,
              onHorizontalDragEnd: _canResizeColumns
                  ? (_) => _finishColumnResize(column.fieldName) : null,
              onHorizontalDragCancel: _canResizeColumns
                  ? () => _finishColumnResize(column.fieldName, cancel: true) : null,
              child: Tooltip(
                message: context.ventioText('native.ui.grid_resize_column'),
                child: SizedBox(
                  width: 8, height: 40,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Container(width: _resizingColumn == column.fieldName ? 2 : 1,
                      color: _resizingColumn == column.fieldName ? colors.primary : colors.outlineVariant),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
    }
    Widget buildGroupHeader(String key, Object? value, List<LocalExtensionRecord> rows, double tableWidth) {
      final collapsed = _collapsedGroups.contains(key);
      final hasSelection = rows.any((row) => _bulkSelectedRevisions.containsKey(row.recordId));
      final canToggle = !_loading && !_saving && _editingField == null &&
          (collapsed || !hasSelection);
      final colors = Theme.of(context).colorScheme;
      final count = groupTotals[key] ?? rows.length;
      final countLabel = count == rows.length
          ? (count == 1
              ? context.ventioText('native.ui.grid_group_single_record')
              : context.ventioText('native.ui.local_record_group_count', params: {'count': count}))
          : context.ventioText('native.ui.grid_group_page_count', params: {'shown': rows.length, 'count': count});
      final label = _displayGroupValue(context, value);
      return SizedBox(
        key: ValueKey('grid-group:$key'),
        width: tableWidth,
        child: Material(
          color: Color.alphaBlend(colors.primary.withValues(alpha: 0.07), colors.surface),
          child: InkWell(
            onTap: canToggle ? () {
              if (_loading || _saving || _editingField != null) return;
              if (!_collapsedGroups.contains(key) &&
                  rows.any((row) => _bulkSelectedRevisions.containsKey(row.recordId))) return;
              setState(() {
                if (!_collapsedGroups.remove(key)) {
                  _collapsedGroups.add(key);
                  if (rows.any((row) => row.recordId == _selectedRecordId)) {
                    _selectedRecordId = null;
                    _selectedField = null;
                  }
                }
                _lastTable = null;
              });
            } : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colors.primary, width: 3),
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Tooltip(
                    message: context.ventioText(hasSelection && !collapsed
                        ? 'native.ui.grid_group_selection_hint'
                        : collapsed ? 'native.ui.grid_expand_group' : 'native.ui.grid_collapse_group'),
                    child: Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 18, color: colors.primary),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(label, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600, color: colors.onSurface)),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text(countLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    Widget buildRecordRow(LocalExtensionRecord record, List<LocalGridColumnPreference> displayColumns) => ColoredBox(
    key: ValueKey('grid-row:${record.recordId}'),
    color: recordColor(record),
    child: Row(
    children: [
      Container(
        width: rowActionsWidth,
        height: _recordRowHeight(record),
        decoration: BoxDecoration(
          color: recordColor(record),
          border: Border(
            right: BorderSide(color: colors.outlineVariant),
            bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
          ),
        ),
        child: Row(
          children: [
            if (canBulkEdit)
              SizedBox(
                width: 36,
                child: Checkbox(
                  key: ValueKey(
                    's067-bulk-select:${record.recordId}',
                  ),
                  value:
                      _bulkSelectedRevisions
                          .containsKey(
                            record.recordId,
                          ),
                  onChanged:
                      record.documentStatus ==
                          0
                      ? (value) =>
                            _toggleBulkRow(
                              record,
                              value ??
                                  false,
                            )
                      : null,
                ),
              ),
            IconButton(
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              padding: EdgeInsets.zero,
              iconSize: 18,
              key: ValueKey<String>(
                's050-grid-open-record:${record.recordId}',
              ),
              tooltip: context.ventioText(
                'native.ui.grid_open_record',
              ),
              onPressed: () =>
                  _openRecord(record),
              icon: const Icon(
                Icons.open_in_new,
              ),
            ),
            if (widget.definition.operations
                    .contains('update') &&
                _writableFields
                    .isNotEmpty &&
                record.documentStatus ==
                    0 &&
                record.authorityState ==
                    'LOCAL_ONLY')
              IconButton(
                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                padding: EdgeInsets.zero,
                iconSize: 18,
                key: ValueKey(
                  'grid-edit-record:${record.recordId}',
                ),
                tooltip: context.ventioText(
                  'native.ui.edit_record',
                ),
                onPressed:
                    _saving ||
                        _editingField !=
                            null
                    ? null
                    : () =>
                          _editRecordDirect(
                            record,
                          ),
                icon: const Icon(
                  Icons.edit_outlined,
                ),
              ),
            if (widget.definition.actions
                .any(
                  (item) =>
                      item.placement ==
                      'listRow',
                ))
              SizedBox(width: 36, child: PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                iconSize: 18,
                key: ValueKey(
                  's055-action-menu:${record.recordId}',
                ),
                tooltip: context.ventioText(
                  'native.ui.grid_record_actions',
                ),
                onSelected: (id) {
                  final action = widget
                      .definition
                      .actions
                      .where(
                        (item) =>
                            item.id == id,
                      )
                      .firstOrNull;
                  if (action != null) {
                    _invokeLocalAction(
                      action,
                      'listRow',
                      record: record,
                    );
                  }
                },
                itemBuilder: (context) => [
                  for (final action
                      in widget.definition.actions.where(
                        (item) =>
                            item.placement ==
                                'listRow' &&
                            _actionLabels
                                .containsKey(
                                  item.labelKey,
                                ),
                      ))
                    PopupMenuItem<String>(
                      value: action.id,
                      child: Text(
                        _actionLabels[action
                            .labelKey]!,
                      ),
                    ),
                ],
              )),
          ],
        ),
      ),
      for (final column in displayColumns)
        _cell(record, column, recordColor(record)),
      Expanded(child: Container(height: _recordRowHeight(record),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)))))),
    ],
  ));
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleSystemBack());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: Navigator.of(context).canPop()
              ? BackButton(onPressed: () => unawaited(_handleSystemBack()))
              : null,
          title: Text(
            context.extensionMetadataText(
              widget.definition.pageTitleKey,
              widget.definition.pageTitle,
            ),
          ),
          actions: [
            if (canCreate && compactAppBar)
              IconButton(
                key: const ValueKey('s050-grid-new-record'),
                tooltip: context.ventioText('native.ui.new_record'),
                onPressed: _loading || _saving ? null : _createRecord,
                icon: const Icon(Icons.add),
              )
            else if (canCreate)
              TextButton.icon(
                key: const ValueKey('s050-grid-new-record'),
                onPressed: _loading || _saving ? null : _createRecord,
                icon: const Icon(Icons.add),
                label: const VentioText('native.ui.new_record'),
              ),
            if (compactAppBar)
              PopupMenuButton<String>(
                key: const ValueKey('s055-actions-menu'),
                tooltip: context.ventioText('native.ui.grid_more_actions'),
                onSelected: (value) {
                  if (value == 'import') {
                    _importCsv();
                  } else if (value == 'export') {
                    _exportCsv();
                  } else if (value == 'refresh') {
                    _loadPage();
                  } else if (value.startsWith('action:')) {
                    final actionId = value.substring('action:'.length);
                    final action = listToolbarActions
                        .where((item) => item.id == actionId)
                        .firstOrNull;
                    if (action != null) {
                      _invokeLocalAction(action, 'listToolbar');
                    }
                  }
                },
                itemBuilder: (context) => [
                  for (final action in listToolbarActions)
                    if (_actionLabels[action.labelKey] case final label?)
                      PopupMenuItem<String>(
                        key: ValueKey('s055-action:${action.id}'),
                        value: 'action:${action.id}',
                        enabled: !_loading,
                        child: Text(
                          context.extensionMetadataText(action.labelKey, label),
                        ),
                      ),
                  if (listToolbarActions.any(
                    (action) => _actionLabels.containsKey(action.labelKey),
                  ))
                    const PopupMenuDivider(),
                  if (canImport)
                    PopupMenuItem<String>(
                      key: const ValueKey('s068-local-csv-import'),
                      value: 'import',
                      enabled: !_loading && !_saving,
                      child: Text(
                        context.ventioText('native.ui.grid_import_csv'),
                      ),
                    ),
                  PopupMenuItem<String>(
                    key: const ValueKey('s069-local-csv-export'),
                    value: 'export',
                    enabled: canExport,
                    child: Text(
                      context.ventioText('native.ui.grid_export_csv'),
                    ),
                  ),
                  PopupMenuItem<String>(
                    key: const ValueKey('s050-grid-refresh'),
                    value: 'refresh',
                    enabled: !_loading,
                    child: Text(
                      context.ventioText('native.ui.refresh_records'),
                    ),
                  ),
                ],
              )
            else ...[
              for (final action in listToolbarActions)
                if (_actionLabels[action.labelKey] case final label?)
                  TextButton.icon(
                    key: ValueKey('s055-action:${action.id}'),
                    onPressed: _loading
                        ? null
                        : () => _invokeLocalAction(action, 'listToolbar'),
                    icon: Icon(switch (action.kind) {
                      'openList' => Icons.list_alt,
                      _ => Icons.add,
                    }),
                    label: Text(label),
                  ),
              IconButton(
                key: const ValueKey('s068-local-csv-import'),
                tooltip: context.ventioText('native.ui.grid_import_csv'),
                onPressed: _loading || !canImport ? null : _importCsv,
                icon: const Icon(Icons.file_upload_outlined),
              ),
              IconButton(
                key: const ValueKey('s069-local-csv-export'),
                tooltip: context.ventioText('native.ui.grid_export_csv'),
                onPressed: canExport ? _exportCsv : null,
                icon: const Icon(Icons.file_download_outlined),
              ),
              IconButton(
                key: const ValueKey('s050-grid-refresh'),
                tooltip: context.ventioText('native.ui.refresh_records'),
                onPressed: _loading ? null : _loadPage,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_exporting)
                  const LinearProgressIndicator(
                    key: ValueKey('s069-local-csv-export-progress'),
                  ),
                Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ..._queryControls(context),
                      if (_readableScalarFields.isNotEmpty) ...[
                      for (
                        var index = 0;
                        index <
                            (_sortFieldSelections.isEmpty
                                ? 1
                                : _sortFieldSelections.length);
                        index++
                      ) ...[
                        SizedBox(
                          width: 175,
                          child: VentioFieldMenu<String>(
                            key: ValueKey('s053-sort-field:$index'),
                            label: context.ventioText('native.ui.sort_by'),
                            value: index < _sortFieldSelections.length
                                ? _sortFieldSelections[index]
                                : null,
                            items: [
                              for (final field in _readableScalarFields)
                                if (!_sortFieldSelections
                                    .asMap()
                                    .entries
                                    .any(
                                      (entry) =>
                                          entry.key != index &&
                                          entry.value == field.name,
                                    ))
                                  VentioFieldMenuItem(
                                    key: ValueKey('s053-sort-option:$index:${field.name}'),
                                    labelKey: ValueKey('s053-sort-option-label:$index:${field.name}'),
                                    value: field.name,
                                    label: _queryFieldLabel(context, field),
                                  ),
                            ],
                            onChanged: _editingField != null || _saving
                                ? null
                                : (value) {
                                    if (_readableScalarFields.any((field) => field.name == value)) {
                                      _setSortField(index, value);
                                    }
                                  },
                          ),
                        ),
                        if (index < _sortFieldSelections.length &&
                            _sortFieldSelections[index] != null)
                          IconButton(
                            key: ValueKey('s053-sort-direction:$index'),
                            tooltip: context.ventioText(
                              _sortAscending[index]
                                  ? 'native.ui.ascending'
                                  : 'native.ui.descending',
                            ),
                            onPressed: () => _toggleSortDirection(index),
                            icon: Icon(
                              _sortAscending[index]
                                  ? Icons.arrow_upward
                                  : Icons.arrow_downward,
                            ),
                          ),
                        if (index < _sortFieldSelections.length)
                          IconButton(
                            key: ValueKey('s053-sort-remove:$index'),
                            tooltip: context.ventioText(
                              'native.ui.grid_remove_sort',
                            ),
                            onPressed: () => _setSortField(index, null),
                            icon: const Icon(Icons.close),
                          ),
                      ],
                      if (_sortFieldSelections.length < 3)
                        IconButton(
                          key: const ValueKey('s053-sort-add'),
                          tooltip: context.ventioText('native.ui.sort_by'),
                          onPressed: _addSortField,
                          icon: const Icon(Icons.add),
                        ),
                      SizedBox(
                        width: 175,
                        child: VentioFieldMenu<String>(
                          key: const ValueKey('s053-group-field'),
                          label: context.ventioText('native.ui.group_by_field'),
                          value: _groupBy,
                          items: [
                            for (final field in _readableScalarFields)
                              VentioFieldMenuItem(
                                key: ValueKey('s053-group-option:${field.name}'),
                                labelKey: ValueKey('s053-group-option-label:${field.name}'),
                                value: field.name,
                                label: context.extensionMetadataText(
                                  field.labelKey,
                                  field.label,
                                ),
                              ),
                          ],
                          onChanged: _editingField != null || _saving
                              ? null
                              : (value) {
                                  if (!_readableScalarFields.any((field) => field.name == value)) return;
                                  setState(() {
                                    _groupBy = value;
                                    _pageIndex = 0;
                                  });
                                  _loadPage(reset: true, retainProjection: true);
                                },
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('grid-fit-columns'),
                        onPressed: !_canResizeColumns || _resizingColumn != null || columns.isEmpty
                            ? null : _fitColumns,
                        icon: const Icon(Icons.view_column_outlined, size: 18),
                        label: const VentioText('native.ui.grid_fit_columns'),
                      ),
                      if (_groupBy != null)
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.grid_clear_grouping',
                          ),
                          onPressed: () {
                            if (_editingField != null || _saving) return;
                            setState(() {
                              _groupBy = null;
                              _pageIndex = 0;
                            });
                            _loadPage(reset: true, retainProjection: true);
                          },
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ],
                  ),
                const SizedBox(height: 6),
                if (_bulkSelectedRevisions.isNotEmpty && canBulkEdit)
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.checklist),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              context.ventioText(
                                'native.ui.grid_selected_count',
                                params: {
                                  'count': _bulkSelectedRevisions.length,
                                },
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: context.ventioText(
                              'native.ui.grid_clear_selection',
                            ),
                            onPressed: _clearBulkSelection,
                            icon: const Icon(Icons.close),
                          ),
                          FilledButton.icon(
                            key: const ValueKey('s067-bulk-update-open'),
                            onPressed:
                                _loading || _saving || !canApplyBulkSelection
                                ? null
                                : _bulkEditSelected,
                            icon: const Icon(Icons.edit_note),
                            label: const VentioText('native.ui.bulk_edit'),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 3,
                  child: _loading && _retainProjectionWhileLoading &&
                          _showQueryProgress
                      ? const LinearProgressIndicator()
                      : null,
                ),
                const SizedBox(height: 4),
                if (_error != null)
                  Text(_error!, key: const ValueKey('s050-grid-error')),
                Expanded(
                  child: _loading && !_retainProjectionWhileLoading
                      ? const Center(
                          key: ValueKey('s050-grid-loading'),
                          child: CircularProgressIndicator(),
                        )
                      : _error != null
                      ? const SizedBox.shrink()
                      : _records.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _hasActiveQuery
                                    ? Icons.search_off
                                    : Icons.inbox_outlined,
                                size: 36,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                              const SizedBox(height: 8),
                              VentioText(
                                _hasActiveQuery
                                    ? 'native.ui.no_matching_records'
                                    : 'native.ui.grid_no_records',
                              ),
                              if (canCreate && !_hasActiveQuery) ...[
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _loading ? null : _createRecord,
                                  icon: const Icon(Icons.add),
                                  label: const VentioText(
                                    'native.ui.new_record',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      : IgnorePointer(
                          ignoring: _loading,
                          child: _tableForBuild(() => DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(1),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final displayColumns = viewportColumns(constraints.maxWidth);
                                    final contentWidth = displayColumns.fold<double>(
                                      rowActionsWidth, (total, column) => total + column.widthLogicalPixels);
                                    final tableWidth = contentWidth < constraints.maxWidth
                                        ? constraints.maxWidth : contentWidth;
                                    return Scrollbar(
                                      controller: _gridHorizontalController,
                                      thumbVisibility: true,
                                      notificationPredicate: (notification) =>
                                          notification.metrics.axis == Axis.horizontal,
                                      child: SingleChildScrollView(
                                        controller: _gridHorizontalController,
                                        scrollDirection: Axis.horizontal,
                                        primary: false,
                                        child: SizedBox(
                                          width: tableWidth,
                                          height: constraints.maxHeight,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                    ColoredBox(
                                      color: colors.surfaceContainerHigh,
                                      child: Row(
                                      children: [
                                        Container(
                                          width: rowActionsWidth,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHigh,
                                            border: Border(
                                              bottom: BorderSide(
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.outlineVariant,
                                              ),
                                            ),
                                          ),
                                          child: canBulkEdit
                                              ? Row(children: [
                                                  SizedBox(
                                                    width: 36,
                                                    child: Tooltip(
                                                      message: context.ventioText('native.ui.grid_select_all_visible'),
                                                      child: Checkbox(
                                                        key: const ValueKey('grid-select-all-visible'),
                                                        tristate: true,
                                                        value: allVisibleSelected ? true : selectedVisibleCount == 0 ? false : null,
                                                        onChanged: _loading || _saving || _editingField != null || selectableRows.isEmpty
                                                            ? null
                                                            : (_) => setState(() {
                                                                for (final record in selectableRows) {
                                                                  if (allVisibleSelected) {
                                                                    _bulkSelectedRevisions.remove(record.recordId);
                                                                  } else {
                                                                    _bulkSelectedRevisions[record.recordId] = record.revision;
                                                                  }
                                                                }
                                                              }),
                                                      ),
                                                    ),
                                                  ),
                                                ])
                                              : null,
                                        ),
                                        for (final column in displayColumns)
                                          buildColumnHeader(column, displayColumns),
                                        Expanded(child: Container(height: 40,
                                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.outlineVariant))))),
                                      ],
                                    )),
                                              Expanded(
                                                child: Scrollbar(
                                                  key: const ValueKey('s050-grid-vertical-scrollbar'),
                                                  controller: _gridVerticalController,
                                                  thumbVisibility: true,
                                                  child: SingleChildScrollView(
                                                    controller: _gridVerticalController,
                                                    primary: false,
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        if (_loadedGroupBy == null)
                                                          for (final record in _records)
                                                            buildRecordRow(record, displayColumns)
                                                        else
                                                          for (final entry in groups.entries) ...[
                                                            buildGroupHeader(entry.key, entry.value.$1, entry.value.$2, tableWidth),
                                                            if (!_collapsedGroups.contains(entry.key))
                                                              for (final record in entry.value.$2)
                                                                buildRecordRow(record, displayColumns),
                                                          ],
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          )),
                        ),
                ),
                if (_limitReached)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: VentioText(
                      'native.ui.grid_limit_notice',
                      key: ValueKey('s050-grid-limit-reached'),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const ValueKey('s050-grid-page-previous'),
                      tooltip: context.ventioText(
                        'native.wave2.previous_page_s049',
                      ),
                      onPressed: _pageIndex > 0 && !_loading
                          ? () => _changePage(-1)
                          : null,
                      icon: Icon(
                        Icons.chevron_left,
                        semanticLabel: context.ventioText(
                          'native.wave2.previous_page_s049',
                        ),
                      ),
                    ),
                    Text(
                      context.ventioText(
                        'native.ui.grid_page_number',
                        params: {'page': _pageIndex + 1},
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('s050-grid-page-next'),
                      tooltip: context.ventioText(
                        'native.wave2.next_page_c08ac736',
                      ),
                      onPressed: _hasNextPage && !_loading
                          ? () => _changePage(1)
                          : null,
                      icon: Icon(
                        Icons.chevron_right,
                        semanticLabel: context.ventioText(
                          'native.wave2.next_page_c08ac736',
                        ),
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
