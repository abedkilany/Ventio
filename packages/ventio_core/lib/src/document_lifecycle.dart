import 'contracts.dart';

final _lifecycleIdPattern = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _lifecycleFieldPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');
final _lifecyclePermissionPattern = RegExp(
  r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$',
);

/// One metadata-declared state and its write/delete policy.
class DocumentLifecycleState {
  const DocumentLifecycleState({
    required this.id,
    required this.mutable,
    required this.deletable,
  });

  final String id;
  final bool mutable;
  final bool deletable;

  factory DocumentLifecycleState.fromJson(Map<String, dynamic> json) {
    if (json.keys.toSet().difference(const {
      'id',
      'mutable',
      'deletable',
    }).isNotEmpty) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Unknown document lifecycle state property.',
      );
    }
    final id = requireString(json, 'id');
    final mutable = json['mutable'];
    final deletable = json['deletable'];
    if (!_lifecycleIdPattern.hasMatch(id) ||
        mutable is! bool ||
        deletable is! bool) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Document lifecycle state is invalid.',
      );
    }
    return DocumentLifecycleState(
      id: id,
      mutable: mutable,
      deletable: deletable,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'mutable': mutable,
        'deletable': deletable,
      };
}

/// One permitted state edge, guarded by a local permission key.
class DocumentLifecycleTransition {
  const DocumentLifecycleTransition({
    required this.id,
    required this.from,
    required this.to,
    required this.permission,
  });

  final String id;
  final String from;
  final String to;
  final String permission;

  factory DocumentLifecycleTransition.fromJson(Map<String, dynamic> json) {
    if (json.keys.toSet().difference(const {
      'id',
      'from',
      'to',
      'permission',
    }).isNotEmpty) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Unknown document lifecycle transition property.',
      );
    }
    final id = requireString(json, 'id');
    final from = requireString(json, 'from');
    final to = requireString(json, 'to');
    final permission = requireString(json, 'permission');
    if (!_lifecycleIdPattern.hasMatch(id) ||
        !_lifecycleIdPattern.hasMatch(from) ||
        !_lifecycleIdPattern.hasMatch(to) ||
        from == to ||
        !_lifecyclePermissionPattern.hasMatch(permission)) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Document lifecycle transition is invalid.',
      );
    }
    return DocumentLifecycleTransition(
      id: id,
      from: from,
      to: to,
      permission: permission,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'permission': permission,
      };
}

/// Finite state-machine metadata for local records of one DocType.
///
/// The only transition effect in v1 is the atomic update of [stateField],
/// record revision, audit event and revision history. Arbitrary scripts and
/// side effects are intentionally outside this contract.
class DocumentLifecycleDefinition {
  DocumentLifecycleDefinition({
    required this.stateField,
    required this.initialState,
    required Iterable<DocumentLifecycleState> states,
    required Iterable<DocumentLifecycleTransition> transitions,
  })  : states = List.unmodifiable(states),
        transitions = List.unmodifiable(transitions);

  final String stateField;
  final String initialState;
  final List<DocumentLifecycleState> states;
  final List<DocumentLifecycleTransition> transitions;

  DocumentLifecycleState? state(String? id) {
    for (final item in states) {
      if (item.id == id) return item;
    }
    return null;
  }

  DocumentLifecycleTransition? transition(String id) {
    for (final item in transitions) {
      if (item.id == id) return item;
    }
    return null;
  }

  factory DocumentLifecycleDefinition.fromJson(Map<String, dynamic> json) {
    if (json.keys.toSet().difference(const {
      'stateField',
      'initialState',
      'states',
      'transitions',
    }).isNotEmpty) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Unknown document lifecycle property.',
      );
    }
    final stateField = requireString(json, 'stateField');
    final initialState = requireString(json, 'initialState');
    final rawStates = requireList(json, 'states');
    final rawTransitions = requireList(json, 'transitions');
    if (!_lifecycleFieldPattern.hasMatch(stateField) ||
        rawStates.isEmpty ||
        rawStates.length > 32 ||
        rawTransitions.isEmpty ||
        rawTransitions.length > 64) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Document lifecycle declaration exceeds its bounds or is empty.',
      );
    }
    final states = rawStates
        .map(
          (item) =>
              DocumentLifecycleState.fromJson(requireMap(item, 'states[]')),
        )
        .toList(growable: false);
    final transitions = rawTransitions
        .map(
          (item) => DocumentLifecycleTransition.fromJson(
            requireMap(item, 'transitions[]'),
          ),
        )
        .toList(growable: false);
    final stateIds = states.map((item) => item.id).toSet();
    if (stateIds.length != states.length ||
        !stateIds.contains(initialState) ||
        transitions.map((item) => item.id).toSet().length !=
            transitions.length ||
        transitions.any(
          (item) =>
              !stateIds.contains(item.from) || !stateIds.contains(item.to),
        ) ||
        transitions
                .map((item) => '${item.from}\u0000${item.to}')
                .toSet()
                .length !=
            transitions.length) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Lifecycle states and transition edges must be unique and declared.',
      );
    }
    return DocumentLifecycleDefinition(
      stateField: stateField,
      initialState: initialState,
      states: states,
      transitions: transitions,
    );
  }

  void validateAgainst({
    required String permissionPrefix,
    required String fieldType,
    required bool fieldRequired,
    required bool fieldReadOnly,
    required Object? fieldDefaultValue,
    required bool hasCalculation,
    required Iterable<String> enumValues,
  }) {
    final stateIds = states.map((item) => item.id).toSet();
    final declaredValues = enumValues.toList();
    if (transitions.any(
      (transition) => !transition.permission.startsWith(permissionPrefix),
    )) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'Transition permissions must belong to the owning extension.',
      );
    }
    if (fieldType != 'enum' ||
        !fieldRequired ||
        !fieldReadOnly ||
        fieldDefaultValue != initialState ||
        hasCalculation ||
        declaredValues.toSet().length != declaredValues.length ||
        !stateIds.containsAll(declaredValues) ||
        !declaredValues.toSet().containsAll(stateIds)) {
      throw const ContractError(
        'INVALID_DOCUMENT_LIFECYCLE',
        'The lifecycle state field must be a required, read-only enum with '
            'the declared initial state as its default.',
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'stateField': stateField,
        'initialState': initialState,
        'states': states.map((item) => item.toJson()).toList(growable: false),
        'transitions':
            transitions.map((item) => item.toJson()).toList(growable: false),
      };
}
