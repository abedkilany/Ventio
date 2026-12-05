import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/condition_action_graph_editor_page.dart';
import 'package:ventio_native_client/src/application_builder/local_condition_action_graph_draft_store.dart';

const _module = 'com.example.s072_authoring';

LocalConditionActionGraphDraftStore _draftStore(
  Directory directory, {
  String workspaceId = 'workspace_s072',
  String userId = 'user_s072_owner',
  Future<File> Function(File source, String destination)? renameFile,
}) => LocalConditionActionGraphDraftStore(
  directory: directory,
  workspaceId: workspaceId,
  userId: userId,
  renameFile: renameFile,
);

ConditionActionEditorResource _resource() => ConditionActionEditorResource(
  definition: BusinessRuleResourceDefinition(
    recordAlias: 'record_invoice',
    moduleId: _module,
    docTypeName: 'Invoice',
    fields: [
      BusinessRuleFieldDefinition(
        name: 'amount',
        type: 'integer',
        writable: true,
      ),
      BusinessRuleFieldDefinition(
        name: 'title',
        type: 'text',
        writable: true,
      ),
      BusinessRuleFieldDefinition(
        name: 'protectedNote',
        type: 'text',
        writable: false,
      ),
    ],
  ),
  label: 'Invoice',
  createPermission: 'extension.example.s072_authoring.invoice.create',
  updatePermission: 'extension.example.s072_authoring.invoice.update',
);

ConditionActionGraph _graph({
  String messageKey = 'rules.invoice.changed',
}) => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'branch_1',
  'nodes': [
    {
      'id': 'branch_1',
      'kind': 'branch',
      'condition': const BusinessRuleLiteralExpression(
        BusinessRuleValueType.boolean,
        true,
      ).toJson(),
      'whenTrue': 'action_1',
      'whenFalse': 'end_1',
      'whenNull': 'end_1',
    },
    {
      'id': 'action_1',
      'kind': 'action',
      'action': {'kind': 'showMessage', 'messageKey': messageKey},
      'next': 'end_1',
    },
    {'id': 'end_1', 'kind': 'end'},
  ],
});

Future<ConditionActionGraph?> _waitForDraft(
  WidgetTester tester,
  LocalConditionActionGraphDraftStore drafts,
) async {
  final deadline = Stopwatch()..start();
  while (deadline.elapsed < const Duration(seconds: 3)) {
    final graph = await tester.runAsync(
      () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
    );
    if (graph != null) return graph;
    await tester.pump(const Duration(milliseconds: 20));
  }
  return null;
}

Future<void> _openEditor(
  WidgetTester tester,
  LocalConditionActionGraphDraftStore drafts,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ConditionActionGraphEditorPage(
        moduleId: _module,
        docTypeName: 'Invoice',
        resources: [_resource()],
        drafts: drafts,
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  final save = find.byKey(const ValueKey('s072-save-draft'));
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pump();
}

void main() {
  testWidgets(
    'S072-AUTHOR01 composes a nested typed condition with a routed action',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s072_authoring_'),
      ))!;
      final drafts = _draftStore(directory);
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });

      await _openEditor(tester, drafts);
      await _tapVisible(tester, find.byKey(const ValueKey('s072-add-clause-branch_1')));
      await _tapVisible(tester, find.byKey(const ValueKey('s072-nest-condition-branch_1-1')));
      expect(find.byKey(const ValueKey('s072-nested-group-branch_1-1')), findsOneWidget);
      await _tapVisible(tester, find.byKey(const ValueKey('s072-add-action')));

      await _tapSave(tester);
      final saved = await _waitForDraft(tester, drafts);
      expect(saved, isNotNull);
      final branch = saved!.nodes.first as ConditionActionBranchNode;
      expect(branch.whenTrue, 'action_1');
      expect(branch.whenFalse, 'end_1');
      expect(branch.whenNull, 'end_1');
      expect(branch.condition, isA<BusinessRuleCallExpression>());
      expect(
        (branch.condition as BusinessRuleCallExpression).operator,
        BusinessRuleOperator.and,
      );
    },
  );

  testWidgets(
    'S072-AUTHOR02 authors an explicit permitted create-record target',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s072_create_action_'),
      ))!;
      final drafts = _draftStore(directory);
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });

      await _openEditor(tester, drafts);
      await _tapVisible(tester, find.byKey(const ValueKey('s072-add-action')));
      await tester.ensureVisible(find.byKey(const ValueKey('s072-action-kind-action_1')));
      final actionKind = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: find.byKey(const ValueKey('s072-action-kind-action_1')),
          matching: find.byType(DropdownButton<String>),
        ),
      );
      actionKind.onChanged!('createRecord');
      await tester.pumpAndSettle();
      await _tapSave(tester);

      final saved = await _waitForDraft(tester, drafts);
      expect(saved, isNotNull);
      final action = (saved!.nodes[1] as ConditionActionPerformNode).action;
      expect(action, isA<ConditionActionCreateRecord>());
      final create = action as ConditionActionCreateRecord;
      expect(create.target.recordAlias, 'record_invoice');
      expect(create.target.moduleId, _module);
      expect(create.target.docTypeName, 'Invoice');
      expect(create.assignments.single.field.fieldName, 'amount');
      expect(create.permission, _resource().createPermission);
    },
  );

  testWidgets(
    'S072-AUTHOR03 invalid typed clause is not persisted as a draft',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s072_invalid_clause_'),
      ))!;
      final drafts = _draftStore(directory);
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });

      await _openEditor(tester, drafts);
      await _tapVisible(tester, find.byKey(const ValueKey('s072-add-clause-branch_1')));
      final valueFinder = find.byKey(
        const ValueKey('s072-condition-value-branch_1-1-integer'),
      );
      await tester.ensureVisible(valueFinder);
      await tester.enterText(
        valueFinder,
        'not-an-integer',
      );
      await _tapSave(tester);
      final saved = await _waitForDraft(tester, drafts);
      expect(saved, isNull);
    },
  );

  test('S072-DRAFT01 local draft store round-trips and deletes only its graph', () async {
    final directory = await Directory.systemTemp.createTemp('s072_draft_store_');
    addTearDown(() async {
      await directory.delete(recursive: true);
    });
    final drafts = _draftStore(directory);
    await drafts.save(moduleId: _module, docTypeName: 'Invoice', graph: _graph());
    expect(
      (await drafts.load(moduleId: _module, docTypeName: 'Invoice'))?.toJson(),
      _graph().toJson(),
    );
    await drafts.delete(moduleId: _module, docTypeName: 'Invoice');
    expect(await drafts.load(moduleId: _module, docTypeName: 'Invoice'), isNull);
  });

  test(
    'S072-DRAFT02 drafts are isolated by authenticated workspace and user',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's072_draft_users_',
      );
      addTearDown(() async {
        await directory.delete(recursive: true);
      });
      final ownerDrafts = _draftStore(directory, userId: 'immutable_user_a');
      final otherUserDrafts = _draftStore(directory, userId: 'immutable_user_b');
      final otherWorkspaceDrafts = _draftStore(
        directory,
        workspaceId: 'workspace_other',
        userId: 'immutable_user_a',
      );

      await ownerDrafts.save(
        moduleId: _module,
        docTypeName: 'Invoice',
        graph: _graph(),
      );
      expect(
        await otherUserDrafts.load(moduleId: _module, docTypeName: 'Invoice'),
        isNull,
      );
      expect(
        await otherWorkspaceDrafts.load(
          moduleId: _module,
          docTypeName: 'Invoice',
        ),
        isNull,
      );
      await otherUserDrafts.delete(moduleId: _module, docTypeName: 'Invoice');
      expect(
        (await ownerDrafts.load(
          moduleId: _module,
          docTypeName: 'Invoice',
        ))?.toJson(),
        _graph().toJson(),
      );
    },
  );

  test(
    'S072-DRAFT03 rejects symlinked parents and restores a draft after failed replacement',
    () async {
      final root = await Directory.systemTemp.createTemp('s072_draft_paths_');
      final safeDirectory = Directory('${root.path}/safe');
      final linkedDirectory = Directory('${root.path}/linked');
      await safeDirectory.create();
      await linkedDirectory.create();
      addTearDown(() async {
        await root.delete(recursive: true);
      });

      var shouldFailInstallRename = false;
      var installRenameFailed = false;
      final drafts = _draftStore(
        safeDirectory,
        renameFile: (source, destination) async {
          if (shouldFailInstallRename && source.path.endsWith('.tmp')) {
            installRenameFailed = true;
            expect(await source.length(), greaterThan(0));
            throw FileSystemException(
              'Simulated replacement failure after temp write',
              destination,
            );
          }
          return source.rename(destination);
        },
      );
      final originalGraph = _graph();
      final attemptedGraph = _graph(messageKey: 'rules.invoice.updated');
      expect(originalGraph.toJson(), isNot(attemptedGraph.toJson()));
      await drafts.save(
        moduleId: _module,
        docTypeName: 'Invoice',
        graph: originalGraph,
      );
      shouldFailInstallRename = true;
      await expectLater(
        drafts.save(
          moduleId: _module,
          docTypeName: 'Invoice',
          graph: attemptedGraph,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(installRenameFailed, isTrue);
      final recovered = await drafts.load(
        moduleId: _module,
        docTypeName: 'Invoice',
      );
      expect(recovered?.toJson(), originalGraph.toJson());
      expect(recovered?.toJson(), isNot(attemptedGraph.toJson()));

      final symlink = Link('${root.path}/draft-parent-link');
      await symlink.create(linkedDirectory.path);
      final linkedDrafts = _draftStore(Directory(symlink.path));
      await expectLater(
        linkedDrafts.save(
          moduleId: _module,
          docTypeName: 'Invoice',
          graph: _graph(),
        ),
        throwsA(isA<ContractError>()),
      );
      expect(await linkedDirectory.list().isEmpty, isTrue);
    },
  );
}
