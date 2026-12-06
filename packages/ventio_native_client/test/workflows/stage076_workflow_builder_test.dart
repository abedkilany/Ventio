// S076 native workflow authoring source cases. NOT_RUN under D-W02-010.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/workflows/local_workflow_builder_page.dart';

void main() {
  testWidgets('builder publishes a versioned graph with pinned condition and action graphs',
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

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(3), 'condition_graph');
    await tester.enterText(fields.at(4), '3');
    await tester.enterText(fields.at(5), 'action_graph');
    await tester.enterText(fields.at(6), '4');
    await tester.tap(find.text('Add transition'));
    await tester.pump();
    await tester.tap(find.text('Validate and publish'));
    await tester.pumpAndSettle();

    final definition = await published.future;
    expect(definition.id, 'invoice_approval');
    expect(definition.version, 2);
    expect(definition.transitions, hasLength(2));
    expect(definition.transitions.last.conditionGraphId, 'condition_graph');
    expect(definition.transitions.last.conditionGraphVersion, 3);
    expect(definition.transitions.last.actionGraphId, 'action_graph');
    expect(definition.transitions.last.actionGraphVersion, 4);
  });
}
