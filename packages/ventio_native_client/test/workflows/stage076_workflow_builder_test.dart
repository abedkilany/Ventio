// S076 native workflow authoring source cases. NOT_RUN under D-W02-010.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/workflows/local_workflow_builder_page.dart';

void main() {
  testWidgets(
    'builder publishes a versioned graph with pinned condition and action graphs',
    (tester) async {
      final published = Completer<WorkflowDefinition>();
      await tester.pumpWidget(
        MaterialApp(
          home: LocalWorkflowBuilderPage(
            workflowId: 'invoice_approval',
            version: 2,
            onPublish: (definition) async => published.complete(definition),
          ),
        ),
      );

      Future<void> enterField(String label, String value) async {
        final field = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );
        await tester.scrollUntilVisible(
          field,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(field, value);
      }

      await enterField('Optional condition graph ID', 'condition_graph');
      await enterField('Optional condition graph version', '3');
      await enterField('Optional action graph ID', 'action_graph');
      await enterField('Optional action graph version', '4');
      final addTransition = find.text('Add transition');
      await tester.scrollUntilVisible(
        addTransition,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(addTransition);
      await tester.pump();
      final publish = find.text('Validate and publish');
      await tester.scrollUntilVisible(
        publish,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(publish);
      await tester.pumpAndSettle();

      final definition = await published.future;
      expect(definition.id, 'invoice_approval');
      expect(definition.version, 2);
      expect(definition.transitions, hasLength(2));
      expect(definition.transitions.last.conditionGraphId, 'condition_graph');
      expect(definition.transitions.last.conditionGraphVersion, 3);
      expect(definition.transitions.last.actionGraphId, 'action_graph');
      expect(definition.transitions.last.actionGraphVersion, 4);
    },
  );
}
