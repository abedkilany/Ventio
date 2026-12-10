import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_page.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

void main() {
  test(
    'rejects refresh completion after actor, scope, layout or generation changes',
    () {
      final actor = Object();
      const scope = RecordScope(
        organizationId: 'org-a',
        companyId: 'company-a',
        branchId: 'branch-a',
      );
      const changedScope = RecordScope(
        organizationId: 'org-a',
        companyId: 'company-a',
        branchId: 'branch-b',
      );
      final ticket = Stage088DashboardRefreshTicket(
        session: actor,
        moduleId: 'sales',
        scope: scope,
        layoutSnapshot: '{"version":1}',
        generation: 4,
      );

      bool matches({
        bool replaceSession = false,
        RecordScope currentScope = scope,
        String layout = '{"version":1}',
        int generation = 4,
      }) => ticket.matches(
        currentSession: replaceSession ? Object() : actor,
        currentModuleId: 'sales',
        currentScope: currentScope,
        currentLayoutSnapshot: layout,
        currentGeneration: generation,
      );

      expect(matches(), isTrue);
      expect(matches(replaceSession: true), isFalse);
      expect(matches(currentScope: changedScope), isFalse);
      expect(matches(layout: '{"version":2}'), isFalse);
      expect(matches(generation: 5), isFalse);
    },
  );
}
