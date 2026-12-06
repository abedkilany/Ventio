import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_editor.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';

Stage088DashboardLayout _initialLayout({String componentId = 'monthly_report'}) =>
    Stage088DashboardLayout(
      id: 'operations',
      title: 'Operations',
      cards: [
        Stage088DashboardCardLayout(
          id: 'dashboard_card_1',
          kind: Stage088DashboardCardKind.report,
          componentId: componentId,
          column: 0,
          row: 0,
          columnSpan: 6,
          rowSpan: 2,
        ),
      ],
    );

void main() {
  testWidgets('composes bounded report and KPI cards and saves layout',
      (tester) async {
    Stage088DashboardLayout? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stage088DashboardEditor(
          initial: _initialLayout(),
          components: const [
            Stage088DashboardEditorComponent(
              id: 'monthly_report_option',
              title: 'Monthly report',
              kind: Stage088DashboardCardKind.report,
              componentId: 'monthly_report',
            ),
            Stage088DashboardEditorComponent(
              id: 'open_orders_option',
              title: 'Open orders',
              kind: Stage088DashboardCardKind.kpi,
              componentId: 'open_orders',
            ),
          ],
          onSave: (layout) async => saved = layout,
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Add card'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save dashboard'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.isValid, isTrue);
    expect(saved!.cards.map((card) => card.componentId),
        ['monthly_report', 'open_orders']);
    expect(saved!.cards.map((card) => card.kind), [
      Stage088DashboardCardKind.report,
      Stage088DashboardCardKind.kpi,
    ]);
  });

  testWidgets('does not retain or save a card removed by current access',
      (tester) async {
    var saveCalled = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stage088DashboardEditor(
          initial: _initialLayout(componentId: 'restricted_report'),
          components: const [],
          onSave: (_) async => saveCalled = true,
        ),
      ),
    ));

    expect(
      find.text('A saved card is no longer available under current access.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    expect(saveCalled, isFalse);
  });
}
