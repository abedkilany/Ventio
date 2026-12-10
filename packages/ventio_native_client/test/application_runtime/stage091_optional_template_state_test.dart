// S091 optional template isolation source cases; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_manager/stage091_print_template_state_repository.dart';
import 'package:ventio_native_client/src/application_runtime/stage091_optional_template_state.dart';

void main() {
  test(
    'S091 optional template denial does not fail record projection',
    () async {
      final result = await loadOptionalStage091TemplateState(
        load: () async => throw StateError('template field access denied'),
        isRequestContextCurrent: () => true,
      );

      expect(result.status, Stage091OptionalTemplateLoadStatus.unavailable);
      expect(result.state, isNull);
    },
  );

  test(
    'S091 stale context is distinct from an unavailable optional template',
    () async {
      var current = true;
      final result = await loadOptionalStage091TemplateState(
        load: () async {
          current = false;
          throw StateError('session changed during template read');
        },
        isRequestContextCurrent: () => current,
      );

      expect(result.status, Stage091OptionalTemplateLoadStatus.staleContext);
      expect(result.state, isNull);
    },
  );

  test(
    'S091 successful template read is discarded after context changes',
    () async {
      var current = true;
      final result = await loadOptionalStage091TemplateState(
        load: () async {
          current = false;
          return Stage091PrintTemplateState.empty('Product');
        },
        isRequestContextCurrent: () => current,
      );

      expect(result.status, Stage091OptionalTemplateLoadStatus.staleContext);
      expect(result.state, isNull);
    },
  );
}
