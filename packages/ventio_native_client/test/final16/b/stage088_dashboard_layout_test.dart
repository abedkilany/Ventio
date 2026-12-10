import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';

void main() {
  group('Stage088DashboardLayout', () {
    test('round trips ordered report, chart and KPI references', () {
      final layout = Stage088DashboardLayout(
        id: 'operations',
        title: 'Operations',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'revenue',
            kind: Stage088DashboardCardKind.report,
            componentId: 'monthly_revenue',
            column: 0,
            row: 0,
            columnSpan: 6,
            rowSpan: 3,
          ),
          Stage088DashboardCardLayout(
            id: 'trend',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'revenue_trend',
            column: 6,
            row: 0,
            columnSpan: 6,
            rowSpan: 3,
          ),
          Stage088DashboardCardLayout(
            id: 'orders',
            kind: Stage088DashboardCardKind.kpi,
            componentId: 'open_orders',
            column: 0,
            row: 3,
            columnSpan: 4,
            rowSpan: 2,
          ),
        ],
      );

      expect(layout.isValid, isTrue);
      expect(
        Stage088DashboardLayout.fromJson(layout.toJson()).toJson(),
        layout.toJson(),
      );
      expect(
        Stage088DashboardLayout.decode(layout.encode()).toJson(),
        layout.toJson(),
      );
    });

    test('rejects unknown properties and unsupported versions', () {
      expect(
        () => Stage088DashboardLayout.fromJson({
          'version': stage088DashboardLayoutVersion,
          'id': 'sales',
          'title': 'Sales',
          'cards': [
            {
              'id': 'chart',
              'kind': 'chart',
              'componentId': 'sales_chart',
              'column': 0,
              'row': 0,
              'columnSpan': 12,
              'rowSpan': 2,
              'script': 'unsafe',
            },
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => Stage088DashboardLayout.fromJson({
          ..._minimalLayout(),
          'version': stage088DashboardLayoutVersion + 1,
        }),
        throwsFormatException,
      );
    });

    test('rejects duplicate IDs, overlap and out of grid placements', () {
      final duplicate = Stage088DashboardLayout(
        id: 'sales',
        title: 'Sales',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'same',
            kind: Stage088DashboardCardKind.report,
            componentId: 'sales_report',
            column: 0,
            row: 0,
            columnSpan: 12,
            rowSpan: 1,
          ),
          Stage088DashboardCardLayout(
            id: 'same',
            kind: Stage088DashboardCardKind.kpi,
            componentId: 'sales_total',
            column: 0,
            row: 1,
            columnSpan: 12,
            rowSpan: 1,
          ),
        ],
      );
      final overflow = Stage088DashboardCardLayout(
        id: 'chart',
        kind: Stage088DashboardCardKind.chart,
        componentId: 'sales_chart',
        column: 10,
        row: 0,
        columnSpan: 3,
        rowSpan: 1,
      );
      final overlap = Stage088DashboardLayout(
        id: 'overlap',
        title: 'Overlap',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'first',
            kind: Stage088DashboardCardKind.report,
            componentId: 'first_report',
            column: 0,
            row: 0,
            columnSpan: 8,
            rowSpan: 2,
          ),
          Stage088DashboardCardLayout(
            id: 'second',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'second_chart',
            column: 6,
            row: 1,
            columnSpan: 6,
            rowSpan: 1,
          ),
        ],
      );

      expect(duplicate.isValid, isFalse);
      expect(overflow.isValid, isFalse);
      expect(overlap.isValid, isFalse);
    });

    test('round trips typed shared filters, defaults and card bindings', () {
      final layout = Stage088DashboardLayout(
        id: 'sales',
        title: 'Sales',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'summary',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'sales_trend',
            column: 0,
            row: 0,
            columnSpan: 12,
            rowSpan: 2,
          ),
        ],
        filters: const [
          {
            'id': 'period',
            'label': 'Period',
            'valueType': 'text',
            'initialValue': 'Q1',
            'allowedValues': ['Q1', 'Q2'],
          },
        ],
        filterBindings: const [
          {
            'filterId': 'period',
            'cardId': 'summary',
            'parameterId': 'period_key',
          },
        ],
      );
      expect(layout.isValid, isTrue);
      expect(
        Stage088DashboardLayout.decode(layout.encode()).toJson(),
        layout.toJson(),
      );

      final wrongDefaultType = Stage088DashboardLayout(
        id: layout.id,
        title: layout.title,
        cards: layout.cards,
        filters: const [
          {
            'id': 'period',
            'label': 'Period',
            'valueType': 'integer',
            'initialValue': 'Q1',
            'allowedValues': ['Q1', 'Q2'],
          },
        ],
        filterBindings: layout.filterBindings,
      );
      expect(wrongDefaultType.isValid, isFalse);
    });
  });
}

Map<String, Object?> _minimalLayout() => {
  'version': stage088DashboardLayoutVersion,
  'id': 'sales',
  'title': 'Sales',
  'cards': [
    {
      'id': 'chart',
      'kind': 'chart',
      'componentId': 'sales_chart',
      'column': 0,
      'row': 0,
      'columnSpan': 12,
      'rowSpan': 2,
    },
  ],
};
