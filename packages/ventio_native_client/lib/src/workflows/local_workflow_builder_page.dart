import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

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

  @override
  void dispose() {
    _stateIdController.dispose();
    _stateLabelController.dispose();
    _transitionRoleController.dispose();
    _conditionGraphController.dispose();
    _conditionVersionController.dispose();
    _actionGraphController.dispose();
    _actionVersionController.dispose();
    super.dispose();
  }

  void _addState() {
    final id = _stateIdController.text.trim();
    final label = _stateLabelController.text.trim();
    if (id.isEmpty || label.isEmpty || _states.any((state) => state.id == id)) {
      setState(() => _error = 'State IDs must be unique and include a label.');
      return;
    }
    setState(() {
      _states.add(_WorkflowDraftState(id, label));
      _stateIdController.clear();
      _stateLabelController.clear();
      _error = null;
    });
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Workflow version published.')),
        );
      }
    } on ContractError catch (error) {
      if (mounted) setState(() => _error = error.details);
    } on Object {
      if (mounted) {
        setState(() => _error = 'The workflow version could not be published.');
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                  state.terminal ? Icons.flag_outlined : Icons.circle_outlined,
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
            decoration: const InputDecoration(labelText: 'New state ID'),
          ),
          TextField(
            controller: _stateLabelController,
            decoration: const InputDecoration(labelText: 'New state label'),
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
                      decoration: const InputDecoration(labelText: 'To state'),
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
    );
  }
}
