import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import 'dynamic_record_calendar_page.dart'
    show calendarCivilDate, calendarCivilDay;
import 'dynamic_record_form_page.dart';
import 'runtime_presentation_support.dart';

@visibleForTesting
const ganttRecordLimit = 1000;

@visibleForTesting
const ganttOverflowNotice =
    'Showing the first 1,000 authorized tasks. Additional tasks are not shown.';

/// Bounded, metadata-driven task timeline for an installed local DocType.
/// All rows and field values originate from authorized application projections.
class DynamicRecordGanttPage extends StatefulWidget {
  const DynamicRecordGanttPage({
    required this.store,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;

  @override
  State<DynamicRecordGanttPage> createState() => _DynamicRecordGanttPageState();
}

class _DynamicRecordGanttPageState extends State<DynamicRecordGanttPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  List<LocalExtensionRecord> _records = const [];
  Set<String> _readableFields = const {};
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  List<FieldDefinition> _dateFields = const [];
  List<FieldDefinition> _progressFields = const [];
  List<FieldDefinition> _dependencyFields = const [];
  String? _startField;
  String? _endField;
  String? _progressField;
  String? _dependencyField;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _loading = true;
  bool _hasOverflow = false;
  bool _canUpdate = false;
  String? _error;
  int _generation = 0;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _onAuthenticatedSessionChanged;

  void _onAuthenticatedSessionChanged(LocalWorkspaceSession? _) {
    if (mounted) _load();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void didUpdateWidget(covariant DynamicRecordGanttPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        !identical(oldWidget.applicationService, widget.applicationService) ||
        !identical(oldWidget.definition, widget.definition) ||
        oldWidget.scope != widget.scope) {
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _records = const [];
      _readableFields = const {};
      _referenceLabels = const {};
      _dateFields = const [];
      _progressFields = const [];
      _dependencyFields = const [];
      _hasOverflow = false;
      _canUpdate = false;
    });
    try {
      await widget.store.requireLocalPermission('platform.records.read');
      if (!widget.definition.operations.contains('read')) {
        throw StateError('Record read is unavailable.');
      }
      final readable = await _applications.listReadableLocalFields(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      final dateFields = widget.definition.fields
          .where(
            (field) =>
                readable.contains(field.name) &&
                (field.type == 'date' || field.type == 'datetime'),
          )
          .toList(growable: false);
      if (dateFields.isEmpty) throw StateError('No readable task dates.');
      final progressFields = widget.definition.fields
          .where(
            (field) =>
                readable.contains(field.name) &&
                (field.type == 'integer' || field.type == 'decimal'),
          )
          .toList(growable: false);
      final dependencyFields = widget.definition.fields
          .where(
            (field) =>
                readable.contains(field.name) &&
                field.type == 'reference' &&
                field.referenceTo == widget.definition.name &&
                (field.referenceModuleId == null ||
                    field.referenceModuleId == widget.moduleId),
          )
          .toList(growable: false);
      final records = await _applications.listRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        sortField: dateFields.first.name,
        limit: ganttRecordLimit,
        readableFields: readable,
      );
      final referenceLabels = await loadRuntimeReferenceLabels(
        applications: _applications,
        moduleId: widget.moduleId,
        scope: widget.scope,
        fields: widget.definition.fields.where(
          (field) => readable.contains(field.name),
        ),
        records: records,
        isCurrent: () => mounted && generation == _generation,
      );
      final overflowProbe = records.length == ganttRecordLimit
          ? await _applications.listRecords(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
              scope: widget.scope,
              sortField: dateFields.first.name,
              offset: ganttRecordLimit,
              limit: 1,
              readableFields: readable,
            )
          : const <LocalExtensionRecord>[];
      var canUpdate = false;
      if (widget.definition.operations.contains('update')) {
        try {
          await widget.store.requireLocalPermission('platform.records.update');
          canUpdate = true;
        } on Object {
          // Keep the timeline readable while withholding edit actions.
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = records;
        _readableFields = readable;
        _referenceLabels = referenceLabels;
        _dateFields = dateFields;
        _progressFields = progressFields;
        _dependencyFields = dependencyFields;
        _startField =
            _pickExisting(_startField, dateFields)?.name ??
            dateFields.first.name;
        _endField =
            _pickExisting(_endField, dateFields)?.name ??
            (dateFields.length > 1
                ? dateFields[1].name
                : dateFields.first.name);
        _progressField =
            _pickExisting(_progressField, progressFields)?.name ??
            (progressFields.isEmpty ? null : progressFields.first.name);
        _dependencyField =
            _pickExisting(_dependencyField, dependencyFields)?.name ??
            (dependencyFields.isEmpty ? null : dependencyFields.first.name);
        _hasOverflow = ganttHasOverflow(
          firstPageCount: records.length,
          overflowProbeHasRecord: overflowProbe.isNotEmpty,
        );
        _canUpdate = canUpdate;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = const [];
        _readableFields = const {};
        _referenceLabels = const {};
        _dateFields = const [];
        _progressFields = const [];
        _dependencyFields = const [];
        _startField = null;
        _endField = null;
        _progressField = null;
        _dependencyField = null;
        _hasOverflow = false;
        _canUpdate = false;
        _loading = false;
        _error = 'Task timelines are unavailable for the current session.';
      });
    }
  }

  FieldDefinition? _pickExisting(
    String? current,
    List<FieldDefinition> fields,
  ) {
    for (final field in fields) {
      if (field.name == current) return field;
    }
    return null;
  }

  FieldDefinition? _field(String? name) {
    if (name == null || !_readableFields.contains(name)) return null;
    for (final field in widget.definition.fields) {
      if (field.name == name) return field;
    }
    return null;
  }

  DateTime? _date(LocalExtensionRecord record, String? fieldName) {
    final field = _field(fieldName);
    return field == null
        ? null
        : calendarCivilDate(record.values[field.name], field.type);
  }

  DateTime? _start(LocalExtensionRecord record) => _date(record, _startField);

  DateTime? _end(LocalExtensionRecord record) => _date(record, _endField);

  Map<String, String> get _dependencies {
    final dependencyName = _field(_dependencyField)?.name;
    if (dependencyName == null) return const {};
    return {
      for (final record in _records)
        if (record.values[dependencyName] case final String dependencyId)
          if (dependencyId.isNotEmpty) record.recordId: dependencyId,
    };
  }

  Set<String> get _cycleIds => ganttCycleRecordIds(
    visibleRecordIds: _records.map((record) => record.recordId).toSet(),
    dependencies: _dependencies,
  );

  bool get _hasDependencyCycle => _cycleIds.isNotEmpty;

  Set<String> get _scheduleFields => {
    for (final field in _dateFields) field.name,
    for (final field in _dependencyFields) field.name,
  };

  List<_GanttTask> get _tasks {
    final visibleById = {
      for (final record in _records) record.recordId: record,
    };
    final dependencies = _dependencies;
    final cycleIds = _cycleIds;
    final firstDay = DateTime.utc(_month.year, _month.month, 1);
    final lastDay = DateTime.utc(_month.year, _month.month + 1, 0);
    return [
      for (final record in _records)
        if (_start(record) case final start?)
          if (_end(record) case final end?)
            if (_ganttRangeOverlapsMonth(start, end, firstDay, lastDay))
              _GanttTask(
                record: record,
                start: calendarCivilDay(start),
                end: calendarCivilDay(end),
                invalidRange: !_ganttValidDateRange(start, end),
                dependencyTitle: _dependencyTitle(
                  visibleById[dependencies[record.recordId]],
                ),
                hasCycle: cycleIds.contains(record.recordId),
                progress: _progress(record),
              ),
    ];
  }

  double? _progress(LocalExtensionRecord record) {
    final field = _field(_progressField);
    return field == null
        ? null
        : ganttProgressFraction(record.values[field.name]);
  }

  String? _dependencyTitle(LocalExtensionRecord? dependency) =>
      dependency == null ? null : _recordTitle(dependency);

  String _recordTitle(LocalExtensionRecord record) {
    final excluded = <String>{
      ?_startField,
      ?_endField,
      ?_dependencyField,
      ?_progressField,
    };
    for (final field in widget.definition.fields) {
      if (!_readableFields.contains(field.name) ||
          excluded.contains(field.name)) {
        continue;
      }
      final value = record.values[field.name];
      if (field.type == 'reference') {
        if (value is String && field.referenceTo != null) {
          final label =
              _referenceLabels[(
                field.referenceModuleId ?? widget.moduleId,
                field.referenceTo!,
                value,
              )];
          if (label != null) return label;
        }
        continue;
      }
      if (value is String && value.trim().isNotEmpty) return value;
      if (value is num || value is bool) return value.toString();
    }
    return 'Task';
  }

  Future<void> _edit(_GanttTask task) async {
    if (!_canUpdate) return;
    try {
      await widget.store.requireLocalPermission('platform.records.read');
      final current = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: task.record.recordId,
        scope: widget.scope,
      );
      if (!mounted || current == null) {
        await _load();
        return;
      }
      final declaredWritable =
          current.writableFields ??
          widget.definition.fields
              .where((field) => field.writePermission == null)
              .map((field) => field.name)
              .toSet();
      // The shared form has no transaction-level range or graph validator.
      final safeWritable = declaredWritable.difference(_scheduleFields);
      if (safeWritable.isEmpty) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (context) => DynamicRecordFormPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: widget.definition,
            scope: widget.scope,
            record: current,
            readableFields: current.readableFields,
            writableFields: safeWritable,
            creatableFields: current.creatableFields,
          ),
        ),
      );
      if (mounted) await _load();
    } on Object {
      if (mounted) {
        setState(() => _error = 'The selected task is unavailable.');
      }
    }
  }

  void _moveMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  String _monthLabel() =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: Text('${widget.definition.pageTitle} Gantt')),
        body: Center(child: Text(_error!, key: const Key('s065-gantt-error'))),
      );
    }
    final tasks = _tasks;
    final daysInMonth = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final monthStart = DateTime.utc(_month.year, _month.month, 1);
    final cellWidth = MediaQuery.sizeOf(context).width < 700 ? 30.0 : 38.0;
    final timelineWidth = daysInMonth * cellWidth;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.definition.pageTitle} Gantt')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                IconButton(
                  key: const Key('s065-gantt-previous-month'),
                  onPressed: () => _moveMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(_monthLabel(), key: const Key('s065-gantt-month-label')),
                IconButton(
                  key: const Key('s065-gantt-next-month'),
                  onPressed: () => _moveMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                _selector(
                  key: const Key('s065-gantt-start-field'),
                  label: 'Start date',
                  fields: _dateFields,
                  value: _startField,
                  onChanged: (value) => setState(() => _startField = value),
                ),
                _selector(
                  key: const Key('s065-gantt-end-field'),
                  label: 'End date',
                  fields: _dateFields,
                  value: _endField,
                  onChanged: (value) => setState(() => _endField = value),
                ),
                _selector(
                  key: const Key('s065-gantt-progress-field'),
                  label: 'Progress (0–100)',
                  fields: _progressFields,
                  value: _progressField,
                  allowNone: true,
                  onChanged: (value) => setState(() => _progressField = value),
                ),
                _selector(
                  key: const Key('s065-gantt-dependency-field'),
                  label: 'Dependency',
                  fields: _dependencyFields,
                  value: _dependencyField,
                  allowNone: true,
                  onChanged: (value) =>
                      setState(() => _dependencyField = value),
                ),
              ],
            ),
          ),
          if (_hasOverflow)
            MaterialBanner(
              key: const Key('s065-gantt-overflow-notice'),
              content: const Text(ganttOverflowNotice),
              actions: const [SizedBox.shrink()],
            ),
          if (_hasDependencyCycle)
            const MaterialBanner(
              key: Key('s065-gantt-cycle-notice'),
              content: Text(
                'A dependency cycle exists among the visible tasks. Affected bars are suppressed.',
              ),
              actions: [SizedBox.shrink()],
            ),
          Expanded(
            child: tasks.isEmpty
                ? const Center(
                    child: Text(
                      'No authorized tasks overlap this month.',
                      key: Key('s065-gantt-empty'),
                    ),
                  )
                : ListView(
                    key: const Key('s065-gantt-task-list'),
                    children: [
                      _axis(
                        daysInMonth: daysInMonth,
                        timelineWidth: timelineWidth,
                        cellWidth: cellWidth,
                      ),
                      for (final task in tasks)
                        _taskRow(
                          task,
                          monthStart: monthStart,
                          daysInMonth: daysInMonth,
                          timelineWidth: timelineWidth,
                          cellWidth: cellWidth,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _selector({
    required Key key,
    required String label,
    required List<FieldDefinition> fields,
    required String? value,
    required ValueChanged<String?> onChanged,
    bool allowNone = false,
  }) {
    final selected = fields.any((field) => field.name == value)
        ? value
        : allowNone
        ? ''
        : null;
    return SizedBox(
      width: 190,
      child: DropdownButtonFormField<String>(
        key: key,
        initialValue: selected,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          if (allowNone)
            const DropdownMenuItem<String>(value: '', child: Text('None')),
          for (final field in fields)
            DropdownMenuItem<String>(
              value: field.name,
              child: Text(field.label),
            ),
        ],
        onChanged: fields.isEmpty && !allowNone
            ? null
            : (value) => onChanged(value == '' ? null : value),
      ),
    );
  }

  Widget _axis({
    required int daysInMonth,
    required double timelineWidth,
    required double cellWidth,
  }) => SizedBox(
    height: 42,
    child: Row(
      children: [
        const SizedBox(width: 220, child: Text('Task')),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: timelineWidth,
              child: Row(
                children: [
                  for (var day = 1; day <= daysInMonth; day++)
                    SizedBox(
                      width: cellWidth,
                      child: Center(
                        child: Text(
                          day.toString(),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _taskRow(
    _GanttTask task, {
    required DateTime monthStart,
    required int daysInMonth,
    required double timelineWidth,
    required double cellWidth,
  }) {
    final offset = calendarCivilDay(task.start).difference(monthStart).inDays;
    final endOffset = calendarCivilDay(task.end).difference(monthStart).inDays;
    final clippedStart = offset.clamp(0, daysInMonth - 1).toInt();
    final clippedEnd = endOffset.clamp(0, daysInMonth - 1).toInt();
    final barWidth = (clippedEnd - clippedStart + 1) * cellWidth;
    final canEdit = _canUpdate && _editableFields(task.record).isNotEmpty;
    return Container(
      key: ValueKey('s065-gantt-task-${task.record.recordId}'),
      height: 74,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 220,
            child: ListTile(
              dense: true,
              title: Text(
                _recordTitle(task.record),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: task.invalidRange
                  ? const Text(
                      'Invalid date range',
                      key: Key('s065-invalid-range'),
                    )
                  : task.hasCycle
                  ? const Text('Dependency cycle', key: Key('s065-cycle-task'))
                  : task.dependencyTitle == null
                  ? null
                  : Text('Depends on ${task.dependencyTitle}'),
              trailing: canEdit
                  ? IconButton(
                      key: ValueKey('s065-gantt-edit-${task.record.recordId}'),
                      tooltip: 'Edit task',
                      onPressed: () => _edit(task),
                      icon: const Icon(Icons.edit_outlined),
                    )
                  : null,
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: timelineWidth,
                height: 74,
                child: Stack(
                  children: [
                    for (var day = 0; day < daysInMonth; day++)
                      Positioned(
                        left: day * cellWidth,
                        top: 0,
                        bottom: 0,
                        child: Container(
                          width: cellWidth,
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: Theme.of(context).dividerColor,
                                width: 0.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (ganttTaskBarAllowed(
                      validDateRange: !task.invalidRange,
                      dependencyCycle: task.hasCycle,
                    ))
                      Positioned(
                        left: clippedStart * cellWidth + 2,
                        top: 21,
                        width: barWidth - 4 < 1 ? 1 : barWidth - 4,
                        height: 30,
                        child: Tooltip(
                          message:
                              '${_recordTitle(task.record)} · ${_civilLabel(task.start)} – ${_civilLabel(task.end)}',
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              key: ValueKey(
                                's065-gantt-bar-${task.record.recordId}',
                              ),
                              value: task.progress ?? 0,
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              minHeight: 30,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Set<String> _editableFields(LocalExtensionRecord record) {
    final declared =
        record.writableFields ??
        widget.definition.fields
            .where((field) => field.writePermission == null)
            .map((field) => field.name)
            .toSet();
    return declared.difference(_scheduleFields);
  }

  String _civilLabel(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

class _GanttTask {
  const _GanttTask({
    required this.record,
    required this.start,
    required this.end,
    required this.invalidRange,
    required this.dependencyTitle,
    required this.hasCycle,
    required this.progress,
  });

  final LocalExtensionRecord record;
  final DateTime start;
  final DateTime end;
  final bool invalidRange;
  final String? dependencyTitle;
  final bool hasCycle;
  final double? progress;
}

@visibleForTesting
bool ganttValidDateRange(DateTime start, DateTime end) =>
    !_calendarDayAfter(start, end);

@visibleForTesting
bool ganttTaskBarAllowed({
  required bool validDateRange,
  required bool dependencyCycle,
}) => validDateRange && !dependencyCycle;

@visibleForTesting
bool ganttHasOverflow({
  required int firstPageCount,
  required bool overflowProbeHasRecord,
}) => firstPageCount >= ganttRecordLimit && overflowProbeHasRecord;

@visibleForTesting
bool ganttRangeOverlapsMonth(
  DateTime start,
  DateTime end,
  DateTime monthStart,
  DateTime monthEnd,
) =>
    !_calendarDayAfter(calendarCivilDay(start), calendarCivilDay(monthEnd)) &&
    !_calendarDayAfter(calendarCivilDay(monthStart), calendarCivilDay(end));

bool _ganttValidDateRange(DateTime start, DateTime end) =>
    ganttValidDateRange(start, end);

bool _ganttRangeOverlapsMonth(
  DateTime start,
  DateTime end,
  DateTime monthStart,
  DateTime monthEnd,
) => ganttRangeOverlapsMonth(start, end, monthStart, monthEnd);

bool _calendarDayAfter(DateTime left, DateTime right) {
  final first = calendarCivilDay(left);
  final second = calendarCivilDay(right);
  return first.isAfter(second);
}

@visibleForTesting
double? ganttProgressFraction(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 100) {
    return null;
  }
  return value.toDouble() / 100;
}

/// Detects cycles using only dependency edges between currently authorized
/// visible records. References to absent records remain opaque and are ignored.
@visibleForTesting
Set<String> ganttCycleRecordIds({
  required Set<String> visibleRecordIds,
  required Map<String, String> dependencies,
}) {
  final states = <String, int>{};
  final stack = <String>[];
  final cycles = <String>{};

  void visit(String recordId) {
    states[recordId] = 1;
    stack.add(recordId);
    final target = dependencies[recordId];
    if (target != null && visibleRecordIds.contains(target)) {
      final state = states[target] ?? 0;
      if (state == 0) {
        visit(target);
      } else if (state == 1) {
        final cycleStart = stack.lastIndexOf(target);
        if (cycleStart >= 0) cycles.addAll(stack.skip(cycleStart));
      }
    }
    stack.removeLast();
    states[recordId] = 2;
  }

  for (final recordId in visibleRecordIds) {
    if ((states[recordId] ?? 0) == 0) visit(recordId);
  }
  return cycles;
}
