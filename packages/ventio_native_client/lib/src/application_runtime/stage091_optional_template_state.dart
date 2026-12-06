import '../application_manager/stage091_print_template_state_repository.dart';

enum Stage091OptionalTemplateLoadStatus {
  available,
  unavailable,
  staleContext,
}

class Stage091OptionalTemplateLoadResult {
  const Stage091OptionalTemplateLoadResult._({
    required this.status,
    this.state,
  });

  const Stage091OptionalTemplateLoadResult.available(
    Stage091PrintTemplateState state,
  ) : this._(
        status: Stage091OptionalTemplateLoadStatus.available,
        state: state,
      );

  const Stage091OptionalTemplateLoadResult.unavailable()
    : this._(status: Stage091OptionalTemplateLoadStatus.unavailable);

  const Stage091OptionalTemplateLoadResult.staleContext()
    : this._(status: Stage091OptionalTemplateLoadStatus.staleContext);

  final Stage091OptionalTemplateLoadStatus status;
  final Stage091PrintTemplateState? state;
}

/// Reads optional print-template state after the record's own authorization
/// has succeeded. Template failures are isolated so they cannot hide an
/// otherwise authorized record. A changed request context is returned
/// separately; callers must discard the record snapshot in that case.
Future<Stage091OptionalTemplateLoadResult> loadOptionalStage091TemplateState({
  required Future<Stage091PrintTemplateState> Function() load,
  required bool Function() isRequestContextCurrent,
}) async {
  if (!isRequestContextCurrent()) {
    return const Stage091OptionalTemplateLoadResult.staleContext();
  }
  try {
    final state = await load();
    if (!isRequestContextCurrent()) {
      return const Stage091OptionalTemplateLoadResult.staleContext();
    }
    return Stage091OptionalTemplateLoadResult.available(state);
  } on Object {
    if (!isRequestContextCurrent()) {
      return const Stage091OptionalTemplateLoadResult.staleContext();
    }
    return const Stage091OptionalTemplateLoadResult.unavailable();
  }
}
