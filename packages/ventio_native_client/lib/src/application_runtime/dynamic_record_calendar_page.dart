import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_calendar_preferences_service.dart';
import '../platform/localization/app_localization.dart';
import 'dynamic_record_form_page.dart';
import 'runtime_presentation_support.dart';

@visibleForTesting
const calendarRecordPageLimit = 1000;

@visibleForTesting
const calendarOverflowNotice =
    'Showing the first 1,000 events. Some events are not shown.';

/// Calendar for a standalone local DocType. Dates are derived only from the
/// currently authorized record projection returned by [LocalApplicationService].
class DynamicRecordCalendarPage extends StatefulWidget {
  const DynamicRecordCalendarPage({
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
  State<DynamicRecordCalendarPage> createState() =>
      _DynamicRecordCalendarPageState();
}

class _DynamicRecordCalendarPageState extends State<DynamicRecordCalendarPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);
  LocalCalendarPreferencesService get _preferences =>
      LocalCalendarPreferencesService(widget.store);

  DateTime _focusDate = DateTime.now();
  LocalCalendarViewMode _mode = LocalCalendarViewMode.month;
  List<LocalExtensionRecord> _records = const [];
  Set<String> _readableFields = const {};
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  List<FieldDefinition> _dateFields = const [];
  bool _hasOverflow = false;
  String? _startField;
  String? _endField;
  bool _loading = true;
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
  void didUpdateWidget(covariant DynamicRecordCalendarPage oldWidget) {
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
      _hasOverflow = false;
    });
    try {
      final preferences = await _preferences.read(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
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
      if (dateFields.isEmpty) throw StateError('No readable date fields.');
      final records = await _applications.listRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        limit: calendarRecordPageLimit,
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
      final overflowProbe = records.length == calendarRecordPageLimit
          ? await _applications.listRecords(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
              scope: widget.scope,
              offset: calendarRecordPageLimit,
              limit: 1,
              readableFields: readable,
            )
          : const <LocalExtensionRecord>[];
      if (!mounted || generation != _generation) return;
      final focusDate = calendarCivilDate(preferences.anchorDate, 'date');
      if (focusDate == null ||
          !dateFields.any(
            (field) => field.name == preferences.startDateField,
          ) ||
          (preferences.endDateField != null &&
              !dateFields.any(
                (field) => field.name == preferences.endDateField,
              ))) {
        throw StateError('Calendar preferences are unavailable.');
      }
      setState(() {
        _records = records;
        _readableFields = readable;
        _referenceLabels = referenceLabels;
        _dateFields = dateFields;
        _hasOverflow = calendarHasOverflow(
          firstPageCount: records.length,
          overflowProbeHasRecord: overflowProbe.isNotEmpty,
        );
        _mode = preferences.mode;
        _focusDate = focusDate;
        _startField = preferences.startDateField;
        _endField = preferences.endDateField;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = const [];
        _hasOverflow = false;
        _readableFields = const {};
        _referenceLabels = const {};
        _dateFields = const [];
        _startField = null;
        _endField = null;
        _loading = false;
        _error = 'Calendar events are unavailable for the current session.';
      });
    }
  }

  DateTime? _civilDate(Object? value, FieldDefinition field) =>
      calendarCivilDate(value, field.type);

  DateTime? _start(LocalExtensionRecord record) {
    final field = _field(_startField);
    return field == null ? null : _civilDate(record.values[field.name], field);
  }

  DateTime? _end(LocalExtensionRecord record) {
    final field = _field(_endField);
    return field == null
        ? _start(record)
        : _civilDate(record.values[field.name], field);
  }

  FieldDefinition? _field(String? name) {
    if (name == null || !_readableFields.contains(name)) return null;
    for (final field in _dateFields) {
      if (field.name == name) return field;
    }
    return null;
  }

  DateTime _periodStart() {
    final date = _focusDate;
    return switch (_mode) {
      LocalCalendarViewMode.day => _calendarDay(date),
      LocalCalendarViewMode.week => DateTime.utc(
        date.year,
        date.month,
        date.day - (date.weekday - DateTime.monday),
      ),
      LocalCalendarViewMode.month => DateTime.utc(date.year, date.month),
    };
  }

  int get _periodLength => switch (_mode) {
    LocalCalendarViewMode.day => 1,
    LocalCalendarViewMode.week => 7,
    LocalCalendarViewMode.month => DateTime.utc(
      _focusDate.year,
      _focusDate.month + 1,
      0,
    ).day,
  };

  DateTime _dayAt(int index) => _mode == LocalCalendarViewMode.month
      ? DateTime.utc(_periodStart().year, _periodStart().month, index + 1)
      : DateTime.utc(
          _periodStart().year,
          _periodStart().month,
          _periodStart().day + index,
        );

  List<LocalExtensionRecord> _eventsOn(DateTime date) => [
    for (final record in _records)
      if (_start(record) case final start?)
        if (_end(record) case final end?)
          if (calendarEventCoversDay(start, end, date)) record,
  ];

  Future<void> _savePreferences({
    LocalCalendarViewMode? mode,
    DateTime? date,
    String? startField,
    String? endField,
    bool replaceEndField = false,
  }) async {
    final nextMode = mode ?? _mode;
    final nextDate = date ?? _focusDate;
    final nextStartField = startField ?? _startField;
    final nextEndField = replaceEndField ? endField : _endField;
    if (nextStartField == null) return;
    setState(() {
      _loading = true;
      _records = const [];
    });
    try {
      final saved = await _preferences.save(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        mode: nextMode,
        startDateField: nextStartField,
        endDateField: nextEndField,
        anchorDate: _label(nextDate),
      );
      if (!mounted) return;
      setState(() {
        _mode = saved.mode;
        _focusDate = calendarCivilDate(saved.anchorDate, 'date')!;
        _startField = saved.startDateField;
        _endField = saved.endDateField;
        _loading = false;
      });
      await _load();
    } on Object {
      if (!mounted) return;
      setState(() {
        _records = const [];
        _hasOverflow = false;
        _readableFields = const {};
        _dateFields = const [];
        _startField = null;
        _endField = null;
        _loading = false;
        _error = 'Calendar events are unavailable for the current session.';
      });
    }
  }

  Future<void> _move(int delta) async {
    final next = switch (_mode) {
      LocalCalendarViewMode.day => DateTime.utc(
        _focusDate.year,
        _focusDate.month,
        _focusDate.day + delta,
      ),
      LocalCalendarViewMode.week => DateTime.utc(
        _focusDate.year,
        _focusDate.month,
        _focusDate.day + 7 * delta,
      ),
      LocalCalendarViewMode.month => DateTime.utc(
        _focusDate.year,
        _focusDate.month + delta,
        1,
      ),
    };
    await _savePreferences(date: next);
  }

  Future<void> _selectDay(DateTime date) =>
      _savePreferences(mode: LocalCalendarViewMode.day, date: date);

  Future<void> _selectStartField(String? name) async {
    if (name == null) return;
    await _savePreferences(
      startField: name,
      endField: name == _endField ? null : _endField,
      replaceEndField: name == _endField,
    );
  }

  Future<void> _selectEndField(String? name) =>
      _savePreferences(endField: name, replaceEndField: true);

  Future<void> _selectMode(LocalCalendarViewMode? mode) async {
    if (mode == null) return;
    await _savePreferences(mode: mode);
  }

  String _label(DateTime date) =>
      '${date.year}-${_two(date.month)}-${_two(date.day)}';
  String _two(int value) => value.toString().padLeft(2, '0');

  String _recordTitle(BuildContext context, LocalExtensionRecord record) {
    final readable = widget.definition.fields.where(
      (field) => _readableFields.contains(field.name),
    );
    for (final field in readable.where(
      (field) => field.type != 'date' && field.type != 'datetime',
    )) {
      final value = record.values[field.name];
      if (field.type == 'reference') {
        if (value is String && field.referenceTo != null) {
          final label = _referenceLabels[(
            field.referenceModuleId ?? widget.moduleId,
            field.referenceTo!,
            value,
          )];
          if (label != null) return label;
        }
        continue;
      }
      if (value is String && value.isNotEmpty) return value;
    }
    return context.ventioText('native.ui.report_value_unavailable');
  }

  Future<void> _edit(LocalExtensionRecord record) async {
    try {
      await widget.store.requireLocalPermission('platform.records.read');
      final current = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: record.recordId,
        scope: widget.scope,
      );
      if (!mounted) return;
      if (current == null) {
        await _load();
        return;
      }
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (context) => DynamicRecordFormPage(
            store: widget.store,
            applicationService: _applications,
            moduleId: widget.moduleId,
            definition: widget.definition,
            scope: widget.scope,
            record: current,
          ),
        ),
      );
      // Returning from any nested route is an authorization boundary.
      if (mounted) await _load();
    } on Object {
      if (mounted) await _load();
    }
  }

  Future<void> _create() async {
    if (!widget.definition.operations.contains('create')) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          initialValues: {
            if (_field(_startField) case final field?)
              field.name: field.type == 'date'
                  ? _label(_focusDate)
                  : DateTime(
                      _focusDate.year,
                      _focusDate.month,
                      _focusDate.day,
                    ).toIso8601String(),
          },
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final first = _periodStart();
    final days = List.generate(_periodLength, _dayAt);
    final canCreate = widget.definition.operations.contains('create');
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.definition.pageTitle} calendar'),
        actions: [
          IconButton(
            tooltip: 'Previous period',
            onPressed: _loading ? null : () => _move(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next period',
            onPressed: _loading ? null : () => _move(1),
            icon: const Icon(Icons.chevron_right),
          ),
          if (canCreate && !_loading && _error == null)
            IconButton(
              tooltip: 'Create event',
              onPressed: _loading ? null : _create,
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Expanded(child: Text(_label(first))),
                        DropdownButton<LocalCalendarViewMode>(
                          value: _mode,
                          onChanged: (mode) => unawaited(_selectMode(mode)),
                          items: const [
                            DropdownMenuItem(
                              value: LocalCalendarViewMode.day,
                              child: Text('Day'),
                            ),
                            DropdownMenuItem(
                              value: LocalCalendarViewMode.week,
                              child: Text('Week'),
                            ),
                            DropdownMenuItem(
                              value: LocalCalendarViewMode.month,
                              child: Text('Month'),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: _startField,
                          onChanged: (field) =>
                              unawaited(_selectStartField(field)),
                          items: [
                            for (final field in _dateFields)
                              DropdownMenuItem(
                                value: field.name,
                                child: Text(field.label),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_dateFields.length > 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          const Text('Ends'),
                          const SizedBox(width: 8),
                          DropdownButton<String?>(
                            value: _endField,
                            onChanged: (field) =>
                                unawaited(_selectEndField(field)),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Same day'),
                              ),
                              for (final field in _dateFields.where(
                                (field) => field.name != _startField,
                              ))
                                DropdownMenuItem(
                                  value: field.name,
                                  child: Text(field.label),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (_hasOverflow)
                    Padding(
                      key: const ValueKey('s064-calendar-overflow-notice'),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(calendarOverflowNotice),
                      ),
                    ),
                  Expanded(
                    child: _mode == LocalCalendarViewMode.month
                        ? _monthGrid(days)
                        : ListView(
                            children: [
                              for (final date in days) _daySection(date),
                            ],
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _monthGrid(List<DateTime> days) {
    final offset = days.first.weekday - DateTime.monday;
    final cells = <DateTime?>[...List<DateTime?>.filled(offset, null), ...days];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        childAspectRatio: .8,
      ),
      itemCount: cells.length,
      itemBuilder: (context, index) {
        final date = cells[index];
        if (date == null) return const SizedBox.shrink();
        final events = _eventsOn(date);
        return InkWell(
          onTap: () => unawaited(_selectDay(date)),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${date.day}'),
                  for (final event in events.take(2))
                    Text(
                      _recordTitle(context, event),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (events.length > 2) Text('+${events.length - 2}'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _daySection(DateTime date) => ExpansionTile(
    initiallyExpanded: _mode == LocalCalendarViewMode.day,
    title: Text(_label(date)),
    children: [
      for (final record in _eventsOn(date))
        ListTile(
          title: Text(_recordTitle(context, record)),
          subtitle: Text(_permittedDetails(context, record)),
          trailing: widget.definition.operations.contains('update')
              ? const Icon(Icons.edit_outlined)
              : null,
          onTap: widget.definition.operations.contains('update')
              ? () => _edit(record)
              : null,
        ),
      if (_eventsOn(date).isEmpty) const ListTile(title: Text('No events')),
    ],
  );

  String _permittedDetails(BuildContext context, LocalExtensionRecord record) {
    final values = <String>[];
    for (final field in widget.definition.fields) {
      if (!_readableFields.contains(field.name) ||
          field.name == _startField ||
          field.name == _endField) {
        continue;
      }
      final value = record.values[field.name];
      if (value != null && value.toString().isNotEmpty) {
        values.add(
          '${field.label}: ${runtimeReferenceDisplayValue(
            context,
            field,
            value,
            moduleId: widget.moduleId,
            labels: _referenceLabels,
          )}',
        );
      }
      if (values.length == 3) break;
    }
    return values.join(' · ');
  }
}

/// Converts a date field as a timezone-free civil date and a datetime field
/// as an instant in device-local time. Calendar-day arithmetic uses civil
/// components instead of elapsed 24-hour durations across DST changes.
DateTime? calendarCivilDate(Object? value, String fieldType) {
  if (value is! String || value.isEmpty) return null;
  if (fieldType == 'date') {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final civilDate = DateTime.utc(year, month, day);
    if (civilDate.year != year ||
        civilDate.month != month ||
        civilDate.day != day) {
      return null;
    }
    return civilDate;
  }
  if (fieldType != 'datetime') return null;
  final instant = DateTime.tryParse(value);
  return instant?.toLocal();
}

DateTime _calendarDay(DateTime value) => calendarCivilDay(value);

DateTime calendarCivilDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

@visibleForTesting
bool calendarEventCoversDay(DateTime start, DateTime end, DateTime day) =>
    _compareCalendarDays(start, day) <= 0 &&
    _compareCalendarDays(end, day) >= 0;

@visibleForTesting
bool calendarHasOverflow({
  required int firstPageCount,
  required bool overflowProbeHasRecord,
}) => firstPageCount >= calendarRecordPageLimit && overflowProbeHasRecord;

int _compareCalendarDays(DateTime left, DateTime right) {
  final year = left.year.compareTo(right.year);
  if (year != 0) return year;
  final month = left.month.compareTo(right.month);
  return month != 0 ? month : left.day.compareTo(right.day);
}
