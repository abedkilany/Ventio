import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';

const _maxRuleCatalogResources = 32;
const _maxRuleRunBindings = 100;

enum _ManualRuleMode { validate, update }

class _RuleResourceChoice {
  const _RuleResourceChoice({
    required this.definition,
    required this.readableFields,
    required this.writableFields,
    required this.records,
  });

  final DocTypeDefinition definition;
  final Set<String> readableFields;
  final Set<String> writableFields;
  final List<LocalExtensionRecord> records;

  List<FieldDefinition> get readableRuleFields => definition.fields
      .where(
        (field) =>
            readableFields.contains(field.name) &&
            BusinessRuleValueType.fromFieldType(field.type) != null &&
            field.childDocType == null,
      )
      .toList(growable: false);

  List<FieldDefinition> get writableRuleFields => definition.fields
      .where(
        (field) =>
            writableFields.contains(field.name) &&
            !field.readOnly &&
            field.calculation == null &&
            field.childDocType == null &&
            BusinessRuleValueType.fromFieldType(field.type) != null,
      )
      .toList(growable: false);
}

class _InvocationDraft {
  const _InvocationDraft({
    required this.id,
    this.leftRecordId,
    this.rightRecordId,
  });

  final int id;
  final String? leftRecordId;
  final String? rightRecordId;

  _InvocationDraft copyWith({
    String? leftRecordId,
    String? rightRecordId,
    bool clearLeft = false,
    bool clearRight = false,
  }) => _InvocationDraft(
    id: id,
    leftRecordId: clearLeft ? null : leftRecordId ?? this.leftRecordId,
    rightRecordId: clearRight ? null : rightRecordId ?? this.rightRecordId,
  );
}

/// A temporary, no-code editor for applying one bounded local rule batch.
///
/// This page persists no rule or activation state. Resource, field and record
/// choices are rebuilt from the current installed bundle and current local
/// authorization projections each time the page is opened.
class LocalBusinessRuleRunPage extends StatefulWidget {
  const LocalBusinessRuleRunPage({
    required this.store,
    required this.applicationService,
    required this.moduleId,
    required this.scope,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final String moduleId;
  final RecordScope scope;

  @override
  State<LocalBusinessRuleRunPage> createState() =>
      _LocalBusinessRuleRunPageState();
}

class _LocalBusinessRuleRunPageState extends State<LocalBusinessRuleRunPage> {
  final _valueController = TextEditingController();
  final List<_InvocationDraft> _invocations = [];
  List<_RuleResourceChoice> _catalog = const [];
  String? _leftDocType;
  String? _rightDocType;
  String? _leftField;
  String? _rightField;
  String? _targetField;
  String? _enumValue;
  bool? _booleanValue;
  String _targetAlias = 'left';
  BusinessRuleOperator _operator = BusinessRuleOperator.equal;
  _ManualRuleMode _mode = _ManualRuleMode.validate;
  LocalBusinessRuleBatchReport? _report;
  String? _message;
  bool _loading = true;
  bool _running = false;
  bool _catalogTruncated = false;
  int _nextInvocationId = 1;

  _RuleResourceChoice? get _leftResource => _resourceFor(_leftDocType);
  _RuleResourceChoice? get _rightResource => _resourceFor(_rightDocType);
  _RuleResourceChoice? get _targetResource =>
      _resourceFor(_targetAlias == 'left' ? _leftDocType : _rightDocType);

  @override
  void initState() {
    super.initState();
    _loadTrustedCatalog();
  }

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  _RuleResourceChoice? _resourceFor(String? name) {
    if (name == null) return null;
    return _catalog
        .where((resource) => resource.definition.name == name)
        .firstOrNull;
  }

  Future<void> _loadTrustedCatalog() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final extension = await widget.applicationService.getExtension(
        widget.moduleId,
      );
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw const FormatException('The active application is unavailable.');
      }
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (bundle.moduleId != widget.moduleId ||
          bundle.version != extension.version) {
        throw const FormatException('The active application is unavailable.');
      }

      final choices = <_RuleResourceChoice>[];
      final catalogTruncated =
          bundle.manifest.entryPoints.length > _maxRuleCatalogResources;
      for (final entryPoint in bundle.manifest.entryPoints.take(
        _maxRuleCatalogResources,
      )) {
        final metadata = await widget.applicationService.getDocType(
          widget.moduleId,
          entryPoint,
        );
        if (metadata == null) continue;
        final definition = DocTypeDefinition.fromJson(metadata);
        if (definition.moduleId != widget.moduleId ||
            definition.name != entryPoint ||
            !definition.operations.contains('read') ||
            definition.fields.isEmpty ||
            definition.fields.length > maxBusinessRuleFieldsPerResource ||
            definition.fields.any(
              (field) =>
                  BusinessRuleValueType.fromFieldType(field.type) == null,
            )) {
          continue;
        }
        final readableFields = await widget.applicationService
            .listReadableLocalFields(
              moduleId: widget.moduleId,
              docTypeName: definition.name,
            );
        final writableFields = await widget.store.writableLocalGridFieldNames(
          moduleId: widget.moduleId,
          docTypeName: definition.name,
        );
        final records = await widget.applicationService.listRecords(
          moduleId: widget.moduleId,
          docTypeName: definition.name,
          scope: widget.scope,
          limit: _maxRuleRunBindings,
          readableFields: readableFields,
        );
        choices.add(
          _RuleResourceChoice(
            definition: definition,
            readableFields: readableFields,
            writableFields: writableFields,
            records: records,
          ),
        );
      }
      if (!mounted) return;
      if (choices.isEmpty) {
        setState(() {
          _catalog = const [];
          _loading = false;
          _message = 'No readable active record types are available.';
        });
        return;
      }
      setState(() {
        _catalog = List.unmodifiable(choices);
        _catalogTruncated = catalogTruncated;
        _leftDocType = choices.first.definition.name;
        _rightDocType = choices.length > 1
            ? choices[1].definition.name
            : choices.first.definition.name;
        _leftField = choices.first.readableRuleFields.firstOrNull?.name;
        _rightField = _firstCompatibleRightField(
          choices.length > 1 ? choices[1] : choices.first,
          choices.first.readableRuleFields.firstOrNull,
        );
        _targetAlias = 'left';
        _targetField = choices.first.writableRuleFields.firstOrNull?.name;
        _operator = BusinessRuleOperator.equal;
        _invocations.clear();
        _loading = false;
        _message = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _catalog = const [];
        _loading = false;
        _message = 'Rules are unavailable under the current local policy.';
      });
    }
  }

  String? _firstCompatibleRightField(
    _RuleResourceChoice resource,
    FieldDefinition? left,
  ) {
    if (left == null) return resource.readableRuleFields.firstOrNull?.name;
    final type = BusinessRuleValueType.fromFieldType(left.type);
    return resource.readableRuleFields
        .where(
          (field) => BusinessRuleValueType.fromFieldType(field.type) == type,
        )
        .firstOrNull
        ?.name;
  }

  List<BusinessRuleOperator> _operatorsFor(FieldDefinition? field) {
    if (field == null) return const [BusinessRuleOperator.equal];
    final type = BusinessRuleValueType.fromFieldType(field.type);
    final result = <BusinessRuleOperator>[
      BusinessRuleOperator.equal,
      BusinessRuleOperator.notEqual,
    ];
    if (const {
      BusinessRuleValueType.integer,
      BusinessRuleValueType.decimal,
      BusinessRuleValueType.date,
      BusinessRuleValueType.datetime,
    }.contains(type)) {
      result.addAll([
        BusinessRuleOperator.greaterThan,
        BusinessRuleOperator.greaterThanOrEqual,
        BusinessRuleOperator.lessThan,
        BusinessRuleOperator.lessThanOrEqual,
      ]);
    }
    if (type == BusinessRuleValueType.text) {
      result.add(BusinessRuleOperator.contains);
    }
    return result;
  }

  FieldDefinition? _fieldFor(_RuleResourceChoice? resource, String? name) {
    if (resource == null || name == null) return null;
    return resource.definition.fields
        .where((field) => field.name == name)
        .firstOrNull;
  }

  BusinessRuleFieldReference _reference(
    _RuleResourceChoice resource,
    String alias,
    String fieldName,
  ) => BusinessRuleFieldReference(
    recordAlias: alias,
    moduleId: widget.moduleId,
    docTypeName: resource.definition.name,
    fieldName: fieldName,
  );

  BusinessRuleExpression _comparisonExpression() {
    final left = _leftResource;
    final right = _rightResource;
    final leftField = _leftField;
    final rightField = _rightField;
    if (left == null ||
        right == null ||
        leftField == null ||
        rightField == null) {
      throw const FormatException('Select two readable fields.');
    }
    return BusinessRuleCallExpression(_operator, [
      BusinessRuleFieldExpression(_reference(left, 'left', leftField)),
      BusinessRuleFieldExpression(_reference(right, 'right', rightField)),
    ]);
  }

  BusinessRuleDefinition _buildDefinition() {
    final comparison = _comparisonExpression();
    if (_mode == _ManualRuleMode.validate) {
      return BusinessRuleDefinition(
        id: 'manual_cross_record_check',
        version: 1,
        condition: const BusinessRuleLiteralExpression(
          BusinessRuleValueType.boolean,
          true,
        ),
        operations: [
          BusinessRuleAssertOperation(
            comparison,
            'cross_record_validation_failed',
          ),
        ],
      );
    }

    final target = _targetResource;
    final targetFieldName = _targetField;
    final field = _fieldFor(target, targetFieldName);
    if (target == null || targetFieldName == null || field == null) {
      throw const FormatException('Select a writable target field.');
    }
    final type = BusinessRuleValueType.fromFieldType(field.type);
    if (type == null) {
      throw const FormatException('The field type is unsupported.');
    }
    final literal = _targetLiteral(field, type);
    final permission = target.definition.permissions['update'];
    if (permission == null || permission.isEmpty) {
      throw const FormatException(
        'The declared update permission is unavailable.',
      );
    }
    return BusinessRuleDefinition(
      id: 'manual_conditional_update',
      version: 1,
      condition: comparison,
      operations: [
        BusinessRuleSetFieldOperation(
          target: _reference(target, _targetAlias, targetFieldName),
          value: BusinessRuleLiteralExpression(type, literal),
          permission: permission,
        ),
      ],
    );
  }

  Object _targetLiteral(FieldDefinition field, BusinessRuleValueType type) {
    if (type == BusinessRuleValueType.boolean) {
      final value = _booleanValue;
      if (value == null) throw const FormatException('Choose true or false.');
      return value;
    }
    if (type == BusinessRuleValueType.enumeration) {
      final value = _enumValue;
      if (value == null || !field.enumValues.contains(value)) {
        throw const FormatException('Choose an allowed value.');
      }
      return value;
    }
    final raw = _valueController.text;
    final value = switch (type) {
      BusinessRuleValueType.integer => int.tryParse(raw),
      BusinessRuleValueType.decimal => double.tryParse(raw),
      BusinessRuleValueType.text ||
      BusinessRuleValueType.longText ||
      BusinessRuleValueType.date ||
      BusinessRuleValueType.datetime ||
      BusinessRuleValueType.reference => raw,
      BusinessRuleValueType.boolean ||
      BusinessRuleValueType.enumeration => null,
    };
    if (value == null) {
      throw const FormatException('Enter a value for the selected type.');
    }
    return value;
  }

  void _selectResource({required bool left, required String? name}) {
    setState(() {
      if (left) {
        _leftDocType = name;
        _leftField = _resourceFor(name)?.readableRuleFields.firstOrNull?.name;
      } else {
        _rightDocType = name;
        _rightField = _firstCompatibleRightField(
          _resourceFor(name) ?? _catalog.first,
          _fieldFor(_leftResource, _leftField),
        );
      }
      final right = _rightResource;
      _rightField = _firstCompatibleRightField(
        right ?? _catalog.first,
        _fieldFor(_leftResource, _leftField),
      );
      if (!_operatorsFor(
        _fieldFor(_leftResource, _leftField),
      ).contains(_operator)) {
        _operator = BusinessRuleOperator.equal;
      }
      _targetField = _targetResource?.writableRuleFields.firstOrNull?.name;
      _invocations.clear();
      _report = null;
    });
  }

  void _addInvocation() {
    if (_invocations.length >= _maxRuleRunBindings) {
      setState(() => _message = 'A rule batch is limited to 100 bindings.');
      return;
    }
    final leftRecord = _leftResource?.records.firstOrNull;
    final rightRecords =
        _rightResource?.records ?? const <LocalExtensionRecord>[];
    final rightRecord = rightRecords
        .where((record) => record.recordId != leftRecord?.recordId)
        .firstOrNull;
    setState(() {
      _invocations.add(
        _InvocationDraft(
          id: _nextInvocationId++,
          leftRecordId: leftRecord?.recordId,
          rightRecordId: rightRecord?.recordId,
        ),
      );
      _report = null;
      _message = null;
    });
  }

  void _updateInvocation(
    int id, {
    String? leftRecordId,
    String? rightRecordId,
    bool clearLeft = false,
    bool clearRight = false,
  }) {
    setState(() {
      final index = _invocations.indexWhere((item) => item.id == id);
      if (index < 0) return;
      _invocations[index] = _invocations[index].copyWith(
        leftRecordId: leftRecordId,
        rightRecordId: rightRecordId,
        clearLeft: clearLeft,
        clearRight: clearRight,
      );
      _report = null;
    });
  }

  LocalExtensionRecord? _recordFor(_RuleResourceChoice? resource, String? id) {
    if (resource == null || id == null) return null;
    return resource.records
        .where((record) => record.recordId == id)
        .firstOrNull;
  }

  Future<void> _runRule() async {
    setState(() {
      _running = true;
      _message = null;
      _report = null;
    });
    try {
      if (_invocations.isEmpty) {
        throw const FormatException('Add at least one record binding.');
      }
      final left = _leftResource;
      final right = _rightResource;
      if (left == null || right == null) {
        throw const FormatException('Choose active record types.');
      }
      final definition = _buildDefinition();
      final resources = [
        BusinessRuleResourceDefinition.fromDocType(
          recordAlias: 'left',
          moduleId: widget.moduleId,
          definition: left.definition,
        ),
        BusinessRuleResourceDefinition.fromDocType(
          recordAlias: 'right',
          moduleId: widget.moduleId,
          definition: right.definition,
        ),
      ];
      BusinessRuleValidator(resources).validate(definition);

      final targetRecords = <String>{};
      final operations = definition.operations
          .whereType<BusinessRuleSetFieldOperation>()
          .toList(growable: false);
      final targetAlias = operations.firstOrNull?.target.recordAlias;
      final invocations = <LocalBusinessRuleInvocation>[];
      for (final draft in _invocations) {
        final leftRecord = _recordFor(left, draft.leftRecordId);
        final rightRecord = _recordFor(right, draft.rightRecordId);
        if (leftRecord == null || rightRecord == null) {
          throw const FormatException('Choose both current record bindings.');
        }
        if (leftRecord.moduleId == rightRecord.moduleId &&
            leftRecord.docTypeName == rightRecord.docTypeName &&
            leftRecord.recordId == rightRecord.recordId) {
          throw const FormatException(
            'Each alias must bind a different record.',
          );
        }
        final targetRecord = targetAlias == 'right' ? rightRecord : leftRecord;
        if (targetAlias != null &&
            !targetRecords.add(
              '${targetRecord.moduleId}/${targetRecord.docTypeName}/${targetRecord.recordId}',
            )) {
          throw const FormatException(
            'Update batches can target each record only once.',
          );
        }
        invocations.add(
          LocalBusinessRuleInvocation(
            recordsByAlias: {
              'left': LocalBusinessRuleRecordBinding(
                moduleId: leftRecord.moduleId,
                docTypeName: leftRecord.docTypeName,
                recordId: leftRecord.recordId,
                expectedRevision: leftRecord.revision,
              ),
              'right': LocalBusinessRuleRecordBinding(
                moduleId: rightRecord.moduleId,
                docTypeName: rightRecord.docTypeName,
                recordId: rightRecord.recordId,
                expectedRevision: rightRecord.revision,
              ),
            },
          ),
        );
      }

      final report = await widget.applicationService.applyBusinessRuleBatch(
        request: LocalBusinessRuleBatchRequest(
          definition: definition,
          scope: widget.scope,
          invocations: invocations,
        ),
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _running = false;
        _message = report.committed
            ? 'The rule batch completed.'
            : 'The rule batch was rejected; no changes were committed.';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _running = false;
        _message = 'Check the selected fields and bindings, then try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manual business rule run')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _catalog.isEmpty
          ? Center(child: Text(_message ?? 'Rules are unavailable.'))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Create a temporary rule and apply it to selected local records. The definition is not saved or scheduled.',
                ),
                const SizedBox(height: 16),
                _resourceSelectors(),
                if (_catalogTruncated)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Showing the first 32 active record types.'),
                  ),
                const SizedBox(height: 16),
                _comparisonEditor(),
                const SizedBox(height: 16),
                _modeSelector(),
                if (_mode == _ManualRuleMode.update) ...[
                  const SizedBox(height: 12),
                  _updateEditor(),
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Record bindings (maximum 100)'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('s071_rule_add_binding'),
                      onPressed: _invocations.length >= _maxRuleRunBindings
                          ? null
                          : _addInvocation,
                      icon: const Icon(Icons.add),
                      label: const Text('Add pair'),
                    ),
                  ],
                ),
                if (_catalog.any(
                  (resource) => resource.records.length >= _maxRuleRunBindings,
                ))
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Showing at most 100 authorized rows per type.',
                    ),
                  ),
                for (final invocation in _invocations)
                  _invocationCard(invocation),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('s071_rule_run_submit'),
                  onPressed: _running || _invocations.isEmpty ? null : _runRule,
                  icon: _running
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow),
                  label: Text(_running ? 'Applying…' : 'Validate and apply'),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _message!,
                      key: const ValueKey('s071_rule_status'),
                    ),
                  ),
                ],
                if (_report != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Committed: ${_report!.committed ? 'yes' : 'no'} · ${_report!.succeeded} succeeded · ${_report!.skipped} skipped · ${_report!.failed} failed',
                    key: const ValueKey('s071_rule_report_summary'),
                  ),
                  for (final row in _report!.rows)
                    Card(
                      child: ListTile(
                        key: ValueKey('s071_rule_result_${row.index}'),
                        title: Text(
                          'Invocation ${row.index + 1}: ${row.status}',
                        ),
                        subtitle: Text(
                          [
                            if (row.errorCode != null) 'Code: ${row.errorCode}',
                            'Changed records: ${row.changedRecords}',
                          ].join(' · '),
                        ),
                      ),
                    ),
                ],
              ],
            ),
    );
  }

  Widget _resourceSelectors() => Column(
    children: [
      DropdownButtonFormField<String>(
        key: const ValueKey('s071_rule_left_resource'),
        initialValue: _leftDocType,
        decoration: const InputDecoration(labelText: 'First record type'),
        items: [
          for (final resource in _catalog)
            DropdownMenuItem(
              value: resource.definition.name,
              child: Text(resource.definition.label),
            ),
        ],
        onChanged: (value) => _selectResource(left: true, name: value),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: const ValueKey('s071_rule_right_resource'),
        initialValue: _rightDocType,
        decoration: const InputDecoration(labelText: 'Second record type'),
        items: [
          for (final resource in _catalog)
            DropdownMenuItem(
              value: resource.definition.name,
              child: Text(resource.definition.label),
            ),
        ],
        onChanged: (value) => _selectResource(left: false, name: value),
      ),
    ],
  );

  Widget _comparisonEditor() {
    final left = _leftResource;
    final right = _rightResource;
    final leftFields = left?.readableRuleFields ?? const <FieldDefinition>[];
    final rightFields = right?.readableRuleFields ?? const <FieldDefinition>[];
    final leftField = _fieldFor(left, _leftField);
    final compatibleRightFields = rightFields
        .where(
          (field) =>
              BusinessRuleValueType.fromFieldType(field.type) ==
              BusinessRuleValueType.fromFieldType(leftField?.type ?? ''),
        )
        .toList(growable: false);
    final operators = _operatorsFor(leftField);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Cross-record condition'),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('s071_rule_left_field'),
          initialValue: _leftField,
          decoration: const InputDecoration(labelText: 'First readable field'),
          items: [
            for (final field in leftFields)
              DropdownMenuItem(value: field.name, child: Text(field.name)),
          ],
          onChanged: (value) {
            setState(() {
              _leftField = value;
              _rightField = _firstCompatibleRightField(
                right ?? _catalog.first,
                _fieldFor(left, value),
              );
              _operator = BusinessRuleOperator.equal;
              _report = null;
            });
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<BusinessRuleOperator>(
          key: const ValueKey('s071_rule_operator'),
          initialValue: operators.contains(_operator)
              ? _operator
              : BusinessRuleOperator.equal,
          decoration: const InputDecoration(labelText: 'Comparison'),
          items: [
            for (final operator in operators)
              DropdownMenuItem(
                value: operator,
                child: Text(_operatorLabel(operator)),
              ),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() {
                _operator = value;
                _report = null;
              });
            }
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('s071_rule_right_field'),
          initialValue:
              compatibleRightFields.any((field) => field.name == _rightField)
              ? _rightField
              : compatibleRightFields.firstOrNull?.name,
          decoration: const InputDecoration(labelText: 'Second readable field'),
          items: [
            for (final field in compatibleRightFields)
              DropdownMenuItem(value: field.name, child: Text(field.name)),
          ],
          onChanged: (value) => setState(() {
            _rightField = value;
            _report = null;
          }),
        ),
      ],
    );
  }

  String _operatorLabel(BusinessRuleOperator operator) => switch (operator) {
    BusinessRuleOperator.equal => 'equals',
    BusinessRuleOperator.notEqual => 'does not equal',
    BusinessRuleOperator.greaterThan => 'is greater than',
    BusinessRuleOperator.greaterThanOrEqual => 'is at least',
    BusinessRuleOperator.lessThan => 'is less than',
    BusinessRuleOperator.lessThanOrEqual => 'is at most',
    BusinessRuleOperator.contains => 'contains',
    BusinessRuleOperator.and => 'and',
    BusinessRuleOperator.or => 'or',
    BusinessRuleOperator.not => 'not',
    BusinessRuleOperator.isNull => 'is null',
  };

  Widget _modeSelector() => IgnorePointer(
    ignoring: _running,
    child: RadioGroup<_ManualRuleMode>(
      groupValue: _mode,
      onChanged: (value) {
        if (_running || value == null) return;
        setState(() {
          _mode = value;
          _report = null;
        });
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Rule action'),
          const RadioListTile<_ManualRuleMode>(
            key: ValueKey('s071_rule_mode_validate'),
            value: _ManualRuleMode.validate,
            title: Text('Validate the cross-record condition'),
          ),
          const RadioListTile<_ManualRuleMode>(
            key: ValueKey('s071_rule_mode_update'),
            value: _ManualRuleMode.update,
            title: Text('Update one field when the condition matches'),
          ),
        ],
      ),
    ),
  );

  Widget _updateEditor() {
    final target = _targetResource;
    final fields = target?.writableRuleFields ?? const <FieldDefinition>[];
    final targetField = _fieldFor(target, _targetField);
    final type = targetField == null
        ? null
        : BusinessRuleValueType.fromFieldType(targetField.type);
    return Column(
      children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('s071_rule_target_alias'),
          initialValue: _targetAlias,
          decoration: const InputDecoration(labelText: 'Record to update'),
          items: const [
            DropdownMenuItem(value: 'left', child: Text('First record')),
            DropdownMenuItem(value: 'right', child: Text('Second record')),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _targetAlias = value;
              _targetField =
                  _targetResource?.writableRuleFields.firstOrNull?.name;
              _enumValue = null;
              _booleanValue = null;
              _valueController.clear();
            });
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('s071_rule_target_field'),
          initialValue: fields.any((field) => field.name == _targetField)
              ? _targetField
              : fields.firstOrNull?.name,
          decoration: const InputDecoration(labelText: 'Writable field'),
          items: [
            for (final field in fields)
              DropdownMenuItem(value: field.name, child: Text(field.name)),
          ],
          onChanged: (value) {
            setState(() {
              _targetField = value;
              _enumValue = null;
              _booleanValue = null;
              _valueController.clear();
            });
          },
        ),
        const SizedBox(height: 8),
        if (type == BusinessRuleValueType.boolean)
          DropdownButtonFormField<bool>(
            key: const ValueKey('s071_rule_boolean_value'),
            initialValue: _booleanValue,
            decoration: const InputDecoration(labelText: 'Value'),
            items: const [
              DropdownMenuItem(value: true, child: Text('True')),
              DropdownMenuItem(value: false, child: Text('False')),
            ],
            onChanged: (value) => setState(() {
              _booleanValue = value;
              _report = null;
            }),
          )
        else if (type == BusinessRuleValueType.enumeration)
          DropdownButtonFormField<String>(
            key: const ValueKey('s071_rule_enum_value'),
            initialValue: targetField!.enumValues.contains(_enumValue)
                ? _enumValue
                : null,
            decoration: const InputDecoration(labelText: 'Value'),
            items: [
              for (final value in targetField.enumValues)
                DropdownMenuItem(value: value, child: Text(value)),
            ],
            onChanged: (value) => setState(() {
              _enumValue = value;
              _report = null;
            }),
          )
        else
          TextFormField(
            key: const ValueKey('s071_rule_literal_value'),
            controller: _valueController,
            maxLength:
                type == BusinessRuleValueType.text ||
                    type == BusinessRuleValueType.longText
                ? 4096
                : 128,
            keyboardType:
                type == BusinessRuleValueType.integer ||
                    type == BusinessRuleValueType.decimal
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: 'Value (${targetField?.type ?? 'unsupported'})',
              hintText: switch (type) {
                BusinessRuleValueType.date => 'YYYY-MM-DD',
                BusinessRuleValueType.datetime => 'ISO 8601',
                _ => null,
              },
            ),
            onChanged: (_) => setState(() => _report = null),
          ),
      ],
    );
  }

  Widget _invocationCard(_InvocationDraft invocation) {
    final leftRecords =
        _leftResource?.records ?? const <LocalExtensionRecord>[];
    final rightRecords =
        _rightResource?.records ?? const <LocalExtensionRecord>[];
    String label(LocalExtensionRecord record) =>
        '${record.recordId} · revision ${record.revision}';
    return Card(
      key: ValueKey('s071_rule_binding_${invocation.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Invocation ${_invocations.indexOf(invocation) + 1}',
                  ),
                ),
                IconButton(
                  tooltip: 'Remove binding pair',
                  key: ValueKey('s071_rule_remove_${invocation.id}'),
                  onPressed: () => setState(() {
                    _invocations.removeWhere(
                      (item) => item.id == invocation.id,
                    );
                    _report = null;
                  }),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('s071_rule_left_record_${invocation.id}'),
              initialValue:
                  leftRecords.any(
                    (record) => record.recordId == invocation.leftRecordId,
                  )
                  ? invocation.leftRecordId
                  : null,
              decoration: const InputDecoration(
                labelText: 'First record binding',
              ),
              items: [
                for (final record in leftRecords)
                  DropdownMenuItem(
                    value: record.recordId,
                    child: Text(label(record)),
                  ),
              ],
              onChanged: (value) => _updateInvocation(
                invocation.id,
                leftRecordId: value,
                clearLeft: value == null,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey('s071_rule_right_record_${invocation.id}'),
              initialValue:
                  rightRecords.any(
                    (record) => record.recordId == invocation.rightRecordId,
                  )
                  ? invocation.rightRecordId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Second record binding',
              ),
              items: [
                for (final record in rightRecords)
                  DropdownMenuItem(
                    value: record.recordId,
                    child: Text(label(record)),
                  ),
              ],
              onChanged: (value) => _updateInvocation(
                invocation.id,
                rightRecordId: value,
                clearRight: value == null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
