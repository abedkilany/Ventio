import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';

/// No-code workflow graph authoring surface. Publication is delegated to the
/// caller so the workspace can apply its current local administrator session.
final class LocalWorkflowBuilderPage extends StatefulWidget {
  const LocalWorkflowBuilderPage({
    required this.workflowId,
    required this.version,
    required this.onPublish,
    super.key,
  });

  final String workflowId;
  final int version;
  final Future<void> Function(WorkflowDefinition definition) onPublish;

  @override
  State<LocalWorkflowBuilderPage> createState() =>
      _LocalWorkflowBuilderPageState();
}

final class _WorkflowDraftState {
  _WorkflowDraftState(this.id, this.label, {this.terminal = false});
  final String id;
  final String label;
  bool terminal;
}

final class _WorkflowDraftTransition {
  _WorkflowDraftTransition({
    required this.id,
    required this.from,
    required this.to,
    required this.roles,
    this.conditionGraphId,
    this.conditionGraphVersion,
    this.actionGraphId,
    this.actionGraphVersion,
  });
  final String id;
  String from;
  String to;
  String roles;
  String? conditionGraphId;
  String? conditionGraphVersion;
  String? actionGraphId;
  String? actionGraphVersion;
}

final class _LocalWorkflowBuilderPageState
    extends State<LocalWorkflowBuilderPage> {
  final _stateIdController = TextEditingController();
  final _stateLabelController = TextEditingController();
  bool _stateIdCustomized = false;
  final _transitionRoleController = TextEditingController(
    text: 'workflow_approver',
  );
  final _conditionGraphController = TextEditingController();
  final _conditionVersionController = TextEditingController();
  final _actionGraphController = TextEditingController();
  final _actionVersionController = TextEditingController();
  final List<_WorkflowDraftState> _states = [
    _WorkflowDraftState('draft', 'Draft'),
    _WorkflowDraftState('approved', 'Approved', terminal: true),
  ];
  final List<_WorkflowDraftTransition> _transitions = [
    _WorkflowDraftTransition(
      id: 'submit',
      from: 'draft',
      to: 'approved',
      roles: 'workflow_approver',
    ),
  ];
  String _initialStateId = 'draft';
  String? _error;
  bool _publishing = false;
  bool _leaveConfirmed = false;
  bool _leaveDialogOpen = false;
  Route<dynamic>? _leaveGuardRoute;
  late String _initialDraftFingerprint;

  @override
  void initState() {
    super.initState();
    _initialDraftFingerprint = _draftFingerprint();
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _stateIdController.dispose();
    _stateLabelController.dispose();
    _transitionRoleController.dispose();
    _conditionGraphController.dispose();
    _conditionVersionController.dispose();
    _actionGraphController.dispose();
    _actionVersionController.dispose();
    super.dispose();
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

  String _draftFingerprint() => jsonEncode({
    'initialStateId': _initialStateId,
    'states': _states
        .map(
          (state) => {
            'id': state.id,
            'label': state.label,
            'terminal': state.terminal,
          },
        )
        .toList(growable: false),
    'transitions': _transitions
        .map(
          (transition) => {
            'id': transition.id,
            'from': transition.from,
            'to': transition.to,
            'roles': transition.roles,
            'conditionGraphId': transition.conditionGraphId,
            'conditionGraphVersion': transition.conditionGraphVersion,
            'actionGraphId': transition.actionGraphId,
            'actionGraphVersion': transition.actionGraphVersion,
          },
        )
        .toList(growable: false),
    'pendingStateId': _stateIdController.text,
    'pendingStateLabel': _stateLabelController.text,
    'pendingTransitionRoles': _transitionRoleController.text,
    'pendingConditionGraphId': _conditionGraphController.text,
    'pendingConditionVersion': _conditionVersionController.text,
    'pendingActionGraphId': _actionGraphController.text,
    'pendingActionVersion': _actionVersionController.text,
  });

  bool get _hasUnsavedChanges =>
      _draftFingerprint() != _initialDraftFingerprint;

  Future<bool> _requestLeave() async {
    if (!mounted || _publishing || _leaveDialogOpen) return false;
    if (_leaveConfirmed) return true;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return false;
    if (!_hasUnsavedChanges) {
      setState(() => _leaveConfirmed = true);
      return true;
    }
    _leaveDialogOpen = true;
    try {
      final leave = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const VentioText('native.ui.navigation_leave_page_title'),
          content: const VentioText('native.ui.navigation_leave_page_warning'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.ui.navigation_stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.ui.discard_changes'),
            ),
          ],
        ),
      );
      if (leave == true && mounted) {
        setState(() => _leaveConfirmed = true);
        return route?.isCurrent == true;
      }
      return false;
    } finally {
      _leaveDialogOpen = false;
    }
  }

  Future<void> _handleBlockedPop() async {
    if (_leaveDialogOpen || _publishing || _leaveConfirmed) return;
    if (await _requestLeave() && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _addState() {
    final id = _stateIdController.text.trim();
    final label = _stateLabelController.text.trim();
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) ||
        _states.any((state) => state.id == id)) {
      setState(() {
        _error = context.ventioText('native.ui.invalid_workflow_state_id');
      });
      return;
    }
    if (label.isEmpty) {
      setState(
        () => _error = context.ventioText(
          'native.ui.workflow_state_label_required',
        ),
      );
      return;
    }
    setState(() {
      _states.add(_WorkflowDraftState(id, label));
      _stateIdController.clear();
      _stateLabelController.clear();
      _stateIdCustomized = false;
      _error = null;
    });
  }

  String _suggestStateId(String label) {
    final words = RegExp(r'[a-z0-9]+')
        .allMatches(label.toLowerCase())
        .map((match) => match.group(0)!)
        .toList(growable: false);
    var base = words.isEmpty ? 'state' : words.join('_');
    if (!RegExp(r'^[a-z]').hasMatch(base)) base = 'state_$base';
    if (base.length > 64) {
      base = base.substring(0, 64).replaceFirst(RegExp(r'[_-]+$'), '');
    }
    var candidate = base;
    var suffix = 2;
    while (_states.any((state) => state.id == candidate)) {
      final tail = '_$suffix';
      final head = base
          .substring(0, base.length.clamp(1, 64 - tail.length).toInt())
          .replaceFirst(RegExp(r'[_-]+$'), '');
      final validHead = head.isEmpty ? 'state' : head;
      candidate = '$validHead$tail';
      suffix++;
    }
    return candidate;
  }

  void _addTransition() {
    if (_states.length < 2) return;
    final next = _transitions.length + 1;
    setState(() {
      _transitions.add(
        _WorkflowDraftTransition(
          id: 'transition_$next',
          from: _states.first.id,
          to: _states.last.id,
          roles: _transitionRoleController.text.trim(),
          conditionGraphId: _conditionGraphController.text.trim().isEmpty
              ? null
              : _conditionGraphController.text.trim(),
          conditionGraphVersion: _conditionVersionController.text.trim().isEmpty
              ? null
              : _conditionVersionController.text.trim(),
          actionGraphId: _actionGraphController.text.trim().isEmpty
              ? null
              : _actionGraphController.text.trim(),
          actionGraphVersion: _actionVersionController.text.trim().isEmpty
              ? null
              : _actionVersionController.text.trim(),
        ),
      );
      _error = null;
    });
  }

  Future<void> _publish() async {
    setState(() {
      _error = null;
      _publishing = true;
    });
    try {
      final definition = WorkflowDefinition.fromJson({
        'id': widget.workflowId,
        'version': widget.version,
        'initialState': _initialStateId,
        'states': _states
            .map(
              (state) => {
                'id': state.id,
                'label': state.label,
                'terminal': state.terminal,
              },
            )
            .toList(growable: false),
        'transitions': _transitions
            .map((transition) {
              final roles = transition.roles
                  .split(',')
                  .map((role) => role.trim())
                  .where((role) => role.isNotEmpty)
                  .toList(growable: false);
              return {
                'id': transition.id,
                'from': transition.from,
                'to': transition.to,
                'roles': roles,
                if (transition.conditionGraphId != null &&
                    transition.conditionGraphId!.isNotEmpty)
                  'conditionGraphId': transition.conditionGraphId,
                if (transition.conditionGraphVersion != null &&
                    transition.conditionGraphVersion!.isNotEmpty)
                  'conditionGraphVersion':
                      int.tryParse(transition.conditionGraphVersion!) ?? -1,
                if (transition.actionGraphId != null &&
                    transition.actionGraphId!.isNotEmpty)
                  'actionGraphId': transition.actionGraphId,
                if (transition.actionGraphVersion != null &&
                    transition.actionGraphVersion!.isNotEmpty)
                  'actionGraphVersion':
                      int.tryParse(transition.actionGraphVersion!) ?? -1,
              };
            })
            .toList(growable: false),
      });
      await widget.onPublish(definition);
      if (mounted) {
        setState(() => _initialDraftFingerprint = _draftFingerprint());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.ventioText('native.ui.workflow_version_published'),
            ),
          ),
        );
      }
    } on ContractError catch (error) {
      if (mounted) {
        setState(() {
          _error =
              const {
                'WORKFLOW_VERSION_IMMUTABLE',
                'WORKFLOW_VERSION_STALE',
              }.contains(error.code)
              ? context.ventioText('native.ui.workflow_version_conflict')
              : error.details;
        });
      }
    } on Object {
      if (mounted) {
        setState(
          () =>
              _error = context.ventioText('native.ui.workflow_publish_failed'),
        );
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _leaveConfirmed && !_publishing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBlockedPop());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Workflow builder')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Version ${widget.version}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _initialStateId,
              decoration: const InputDecoration(labelText: 'Initial state'),
              items: _states
                  .map(
                    (state) => DropdownMenuItem(
                      value: state.id,
                      child: Text(state.label),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) =>
                  setState(() => _initialStateId = value ?? _initialStateId),
            ),
            const SizedBox(height: 16),
            Text('States', style: Theme.of(context).textTheme.titleLarge),
            for (final state in _states)
              Card(
                child: ListTile(
                  leading: Icon(
                    state.terminal
                        ? Icons.flag_outlined
                        : Icons.circle_outlined,
                  ),
                  title: Text(state.label),
                  subtitle: Text(state.id),
                  trailing: Checkbox(
                    value: state.terminal,
                    onChanged: (value) =>
                        setState(() => state.terminal = value ?? false),
                  ),
                ),
              ),
            TextField(
              controller: _stateIdController,
              onChanged: (_) => _stateIdCustomized = true,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.ui.new_workflow_state_id',
                ),
              ),
            ),
            TextField(
              controller: _stateLabelController,
              onChanged: (label) {
                if (_stateIdCustomized) return;
                _stateIdController.text = _suggestStateId(label);
              },
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.ui.new_workflow_state_name',
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addState,
                icon: const Icon(Icons.add),
                label: const Text('Add state'),
              ),
            ),
            const Divider(height: 32),
            Text('Transitions', style: Theme.of(context).textTheme.titleLarge),
            for (final transition in _transitions)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        transition.id,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: transition.from,
                        decoration: const InputDecoration(
                          labelText: 'From state',
                        ),
                        items: _states
                            .map(
                              (state) => DropdownMenuItem(
                                value: state.id,
                                child: Text(state.label),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) => setState(() {
                          if (value != null) transition.from = value;
                        }),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: transition.to,
                        decoration: const InputDecoration(
                          labelText: 'To state',
                        ),
                        items: _states
                            .map(
                              (state) => DropdownMenuItem(
                                value: state.id,
                                child: Text(state.label),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) => setState(() {
                          if (value != null) transition.to = value;
                        }),
                      ),
                      TextFormField(
                        initialValue: transition.roles,
                        decoration: const InputDecoration(
                          labelText: 'Allowed roles (comma separated)',
                        ),
                        onChanged: (value) => transition.roles = value,
                      ),
                      if (transition.conditionGraphId != null)
                        Text('Condition graph: ${transition.conditionGraphId}'),
                    ],
                  ),
                ),
              ),
            TextField(
              controller: _transitionRoleController,
              decoration: const InputDecoration(
                labelText: 'Transition roles (comma separated)',
              ),
            ),
            TextField(
              controller: _conditionGraphController,
              decoration: const InputDecoration(
                labelText: 'Optional condition graph ID',
              ),
            ),
            TextField(
              controller: _conditionVersionController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Optional condition graph version',
              ),
            ),
            TextField(
              controller: _actionGraphController,
              decoration: const InputDecoration(
                labelText: 'Optional action graph ID',
              ),
            ),
            TextField(
              controller: _actionVersionController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Optional action graph version',
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addTransition,
                icon: const Icon(Icons.add_link),
                label: const Text('Add transition'),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _publishing ? null : _publish,
              icon: const Icon(Icons.publish),
              label: Text(_publishing ? 'Publishing…' : 'Validate and publish'),
            ),
          ],
        ),
      ),
    );
  }
}
