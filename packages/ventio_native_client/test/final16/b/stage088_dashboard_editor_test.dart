import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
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
  test('resolves chart references by kind and validates typed filter binding', () {
    const periodField = FieldDefinition(
      name: 'period_key',
      type: 'text',
      required: false,
      label: 'Period',
      labelKey: 'extension.sales.invoice.period_key',
      maxLength: 32,
      enumValues: [],
      referenceTo: null,
    );
    final layout = Stage088DashboardLayout(
      id: 'operations',
      title: 'Operations',
      cards: const [
        Stage088DashboardCardLayout(
          id: 'dashboard_card_1',
          kind: Stage088DashboardCardKind.chart,
          componentId: 'revenue_chart',
          column: 0,
          row: 0,
          columnSpan: 12,
          rowSpan: 2,
        ),
      ],
      filters: const [
        {
          'id': 'dashboard_filter_1',
          'label': 'Period',
          'valueType': 'text',
          'initialValue': 'Q1',
          'allowedValues': ['Q1', 'Q2'],
        },
      ],
      filterBindings: const [
        {
          'filterId': 'dashboard_filter_1',
          'cardId': 'dashboard_card_1',
          'parameterId': 'period',
        },
      ],
    );
    const chart = Stage088DashboardEditorComponent(
      id: 'chart_option',
      title: 'Revenue chart',
      kind: Stage088DashboardCardKind.chart,
      componentId: 'revenue_chart',
      parameters: [
        Stage088DashboardEditorParameter(
          id: 'period',
          label: 'Period',
          field: periodField,
        ),
      ],
    );
    expect(Stage088DashboardEditor.validateLayout(layout, const [chart]), isTrue);
    expect(
      Stage088DashboardEditor.validateLayout(
        layout,
        const [
          chart,
          Stage088DashboardEditorComponent(
            id: 'ambiguous_chart_option',
            title: 'Ambiguous chart',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'revenue_chart',
          ),
        ],
      ),
      isFalse,
    );
    expect(
      Stage088DashboardEditor.validateLayout(
        layout,
        const [Stage088DashboardEditorComponent(
          id: 'wrong_report_option',
          title: 'Wrong kind',
          kind: Stage088DashboardCardKind.report,
          componentId: 'revenue_chart',
        )],
      ),
      isFalse,
    );
    final wrongType = Stage088DashboardLayout(
      id: layout.id,
      title: layout.title,
      cards: layout.cards,
      filters: const [
        {
          'id': 'dashboard_filter_1',
          'label': 'Period',
          'valueType': 'integer',
          'initialValue': 1,
          'allowedValues': [1, 2],
        },
      ],
      filterBindings: layout.filterBindings,
    );
    expect(Stage088DashboardEditor.validateLayout(wrongType, const [chart]), isFalse);
  });

  testWidgets('authors and persists a typed default filter binding',
      (tester) async {
    const periodField = FieldDefinition(
      name: 'period_key',
      type: 'text',
      required: false,
      label: 'Period',
      labelKey: 'extension.sales.invoice.period_key',
      maxLength: 32,
      enumValues: [],
      referenceTo: null,
    );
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
              parameters: [
                Stage088DashboardEditorParameter(
                  id: 'period', label: 'Period', field: periodField,
                ),
              ],
            ),
          ],
          onSave: (layout) async => saved = layout,
        ),
      ),
    ));

    await tester.tap(find.text('Add shared filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Q1, Q2');
    await tester.enterText(find.byType(TextField).at(2), 'Q1');
    await tester.tap(find.text('Add filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save dashboard'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.filters.single['valueType'], 'text');
    expect(saved!.filters.single['initialValue'], 'Q1');
    expect(saved!.filterBindings.single['parameterId'], 'period');
  });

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
