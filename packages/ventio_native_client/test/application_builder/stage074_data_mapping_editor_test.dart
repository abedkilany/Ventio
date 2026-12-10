// S074 editor and draft-store source cases. Authored only; all NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/application_builder/data_mapping_editor_page.dart';
import 'package:ventio_native_client/src/application_builder/local_data_mapping_draft_store.dart';

const _module = 'com.example.s074_editor';
const _targetAlias = 'target_invoice';
const _sourceAlias = 'source_customer';
const _scope = RecordScope(
  organizationId: 's074-editor-org',
  companyId: 's074-editor-company',
  branchId: 's074-editor-branch',
);

DataMappingEditorResource _target({bool summaryWritable = true}) =>
    DataMappingEditorResource(
      definition: DataMappingResourceDefinition(
        recordAlias: _targetAlias,
        moduleId: _module,
        docTypeName: 'Invoice',
        fields: [
          DataMappingFieldDefinition(
            name: 'customer',
            type: 'reference',
            readable: true,
            writable: true,
            relatedModuleId: _module,
            relatedDocTypeName: 'Customer',
          ),
          DataMappingFieldDefinition(
            name: 'summary',
            type: 'text',
            readable: true,
            writable: summaryWritable,
          ),
          DataMappingFieldDefinition(
            name: 'protectedSummary',
            type: 'text',
            readable: true,
            writable: false,
          ),
        ],
      ),
      label: 'Invoice',
      fieldLabels: const {
        'customer': 'Customer',
        'summary': 'Summary',
        'protectedSummary': 'Protected summary',
      },
    );

DataMappingEditorResource _source({bool nameReadable = true}) =>
    DataMappingEditorResource(
      definition: DataMappingResourceDefinition(
        recordAlias: _sourceAlias,
        moduleId: _module,
        docTypeName: 'Customer',
        fields: [
          DataMappingFieldDefinition(
            name: 'name',
            type: 'text',
            readable: nameReadable,
            writable: false,
          ),
          DataMappingFieldDefinition(
            name: 'internalNote',
            type: 'text',
            readable: false,
            writable: false,
          ),
        ],
      ),
      label: 'Customer',
      fieldLabels: const {
        'name': 'Customer name',
        'internalNote': 'Internal note',
      },
    );

DataMappingEditorCatalog _catalog({
  bool nameReadable = true,
  bool summaryWritable = true,
}) => DataMappingEditorCatalog(
  target: _target(summaryWritable: summaryWritable),
  references: [
    DataMappingEditorReferenceChoice(
      reference: const BusinessRuleFieldReference(
        recordAlias: _targetAlias,
        moduleId: _module,
        docTypeName: 'Invoice',
        fieldName: 'customer',
      ),
      label: 'Invoice · Customer → Customer',
      source: _source(nameReadable: nameReadable),
    ),
  ],
);

Future<Directory> _canonicalFixtureDirectory(String prefix) async {
  final allocated = await Directory.systemTemp.createTemp(prefix);
  return Directory(await allocated.resolveSymbolicLinks());
}

LocalDataMappingDraftStore _draftStore(
  Directory directory, {
  String workspaceId = 'workspace_s074',
  String userId = 'user_s074_owner',
  Future<File> Function(File source, String destination)? renameFile,
}) => LocalDataMappingDraftStore(
  directory: directory,
  workspaceId: workspaceId,
  userId: userId,
  renameFile: renameFile,
);

DataMappingDefinition _mapping({
  String id = 'copy_customer',
  DataMappingSemantics semantics = DataMappingSemantics.snapshot,
  DataMappingRefresh refresh = DataMappingRefresh.onReferenceSelection,
}) => DataMappingDefinition.fromJson({
  'id': id,
  'version': 1,
  'rules': [
    {
      'id': 'copy_name',
      'reference': {
        'record': _targetAlias,
        'moduleId': _module,
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': _sourceAlias,
        'moduleId': _module,
        'docType': 'Customer',
        'field': 'name',
      },
      'target': {
        'record': _targetAlias,
        'moduleId': _module,
        'docType': 'Invoice',
        'field': 'summary',
      },
      'cardinality': 'one',
      'semantics': semantics.wireName,
      'refresh': refresh.wireName,
    },
  ],
});

class _ActivationHarness {
  final List<DataMappingDefinition> active = [];
  final List<(DataMappingDefinition, RecordScope)> activated = [];
  final List<(String, RecordScope)> deactivated = [];

  Future<void> activate(
    DataMappingDefinition mapping,
    RecordScope scope,
  ) async {
    activated.add((mapping, scope));
    active.removeWhere((item) => item.id == mapping.id);
    active.add(mapping);
  }

  Future<void> deactivate(String mappingId, RecordScope scope) async {
    deactivated.add((mappingId, scope));
    active.removeWhere((item) => item.id == mappingId);
  }
}

Future<void> _open(
  WidgetTester tester,
  LocalDataMappingDraftStore drafts, {
  Future<DataMappingEditorCatalog> Function()? loadCatalog,
  _ActivationHarness? activation,
}) async {
  final harness = activation ?? _ActivationHarness();
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.runAsync(
    () => tester.pumpWidget(
      MaterialApp(
        home: DataMappingEditorPage(
          moduleId: _module,
          docTypeName: 'Invoice',
          loadCatalog: loadCatalog ?? () async => _catalog(),
          scope: _scope,
          loadActiveMappings: (_) async => List.unmodifiable(harness.active),
          activateMapping: harness.activate,
          deactivateMapping: harness.deactivate,
          drafts: drafts,
        ),
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
  final sourceField = find.byKey(const ValueKey('s074-source-field'));
  final deadline = Stopwatch()..start();
  while (sourceField.evaluate().isEmpty &&
      deadline.elapsed < const Duration(seconds: 3)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(sourceField, findsOneWidget);
}

Future<void> _tapMappingAction(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
      maxScrolls: 40,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.runAsync(() => tester.tap(finder.hitTestable()));
  // Wait for real filesystem/callback work before checking its effects.
  for (var attempt = 0; attempt < 200; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        !tester.binding.hasScheduledFrame) {
      return;
    }
  }
  expect(find.byType(CircularProgressIndicator), findsNothing);
}

Future<void> _select(WidgetTester tester, String key, String label) async {
  final selector = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(
    selector,
    250,
    scrollable: find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(selector);
  await tester.pump();
  await tester.tap(selector);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'S074-EDITOR01 selects only authorized scalar fields and saves a snapshot draft without activation',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s074_mapping_editor_'),
      ))!;
      final drafts = _draftStore(directory);
      final activation = _ActivationHarness();
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });

      await _open(tester, drafts, activation: activation);
      expect(find.text('Internal note'), findsNothing);
      expect(find.text('Protected summary'), findsNothing);
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-add-mapping-rule')),
      );
      await _tapMappingAction(tester, 's074-add-mapping-rule');
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-save-mapping-draft')),
      );
      await _tapMappingAction(tester, 's074-save-mapping-draft');

      DataMappingDefinition? saved;
      final deadline = Stopwatch()..start();
      while (saved == null && deadline.elapsed < const Duration(seconds: 3)) {
        saved = await tester.runAsync<DataMappingDefinition?>(
          () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
        );
        if (saved == null) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      expect(saved, isNotNull);
      expect(saved!.rules.single.cardinality, DataMappingCardinality.one);
      expect(saved.rules.single.semantics, DataMappingSemantics.snapshot);
      expect(
        saved.rules.single.refresh,
        DataMappingRefresh.onReferenceSelection,
      );
      expect(
        find.byKey(const ValueKey('s074-save-mapping-draft')),
        findsOneWidget,
      );
      expect(activation.activated, isEmpty);
    },
  );

  testWidgets(
    'S074-EDITOR02 live mappings require an explicit manual or source-change refresh policy',
    (tester) async {
      final directory = (await tester.runAsync(
        () => _canonicalFixtureDirectory('s074_mapping_live_'),
      ))!;
      final drafts = _draftStore(directory);
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await _open(tester, drafts);
      await _select(tester, 's074-semantics', 'Live value');
      await _select(tester, 's074-refresh-policy', 'On source change');
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-add-mapping-rule')),
      );
      await _tapMappingAction(tester, 's074-add-mapping-rule');
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-save-mapping-draft')),
      );
      await _tapMappingAction(tester, 's074-save-mapping-draft');
      final saved = await tester.runAsync(
        () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
      );
      expect(saved!.rules.single.semantics, DataMappingSemantics.live);
      expect(saved.rules.single.refresh, DataMappingRefresh.onSourceChange);
      expect(
        find.textContaining('automatic refresh remains pending'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S074-EDITOR03 save rechecks the current readable and writable field catalog',
    (tester) async {
      final directory = (await tester.runAsync(
        () => _canonicalFixtureDirectory('s074_mapping_reauthorize_'),
      ))!;
      final drafts = _draftStore(directory);
      var changed = false;
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await _open(
        tester,
        drafts,
        loadCatalog: () async =>
            changed ? _catalog(nameReadable: false) : _catalog(),
      );
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await _tapMappingAction(tester, 's074-add-mapping-rule');
      changed = true;
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-save-mapping-draft')),
      );
      await _tapMappingAction(tester, 's074-save-mapping-draft');
      expect(
        await tester.runAsync(
          () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
        ),
        isNull,
      );
    },
  );

  test(
    'S074-EDITOR04 draft identity isolates workspaces and users and rejects malformed or oversized files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's074_mapping_draft_identity_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final owner = _draftStore(directory);
      await owner.save(
        moduleId: _module,
        docTypeName: 'Invoice',
        mapping: _mapping(),
      );
      final otherUser = _draftStore(directory, userId: 'user_s074_other');
      final otherWorkspace = _draftStore(
        directory,
        workspaceId: 'workspace_s074_other',
      );
      expect(
        await otherUser.load(moduleId: _module, docTypeName: 'Invoice'),
        isNull,
      );
      expect(
        await otherWorkspace.load(moduleId: _module, docTypeName: 'Invoice'),
        isNull,
      );
      final draftFile = directory.listSync().whereType<File>().single;
      await draftFile.writeAsString('{malformed');
      await expectLater(
        owner.load(moduleId: _module, docTypeName: 'Invoice'),
        throwsA(isA<ContractError>()),
      );
      await draftFile.writeAsString(
        'x' * (LocalDataMappingDraftStore.maxDraftBytes + 1),
      );
      await expectLater(
        owner.load(moduleId: _module, docTypeName: 'Invoice'),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S074-EDITOR05 failed draft replacement recovers the last good mapping',
    () async {
      final directory = await _canonicalFixtureDirectory(
        's074_mapping_draft_recovery_',
      );
      addTearDown(() => directory.delete(recursive: true));
      var failTempInstall = false;
      var injectedFailures = 0;
      var backupRestored = false;
      final drafts = _draftStore(
        directory,
        renameFile: (source, destination) async {
          // The shared staging helper now publishes report.partial from a
          // private staging directory rather than a sibling .tmp file.
          if (failTempInstall &&
              source.parent.parent.path == directory.path &&
              source.path.endsWith('${Platform.pathSeparator}report.partial') &&
              File(destination).parent.path == directory.path) {
            // The old draft must already have been moved to its backup.
            expect(await File('$destination.previous').exists(), isTrue);
            expect(await File(destination).exists(), isFalse);
            failTempInstall = false;
            injectedFailures++;
            throw FileSystemException('Injected draft install failure');
          }
          final renamed = await source.rename(destination);
          if (injectedFailures == 1 && source.path == '$destination.previous') {
            backupRestored = true;
          }
          return renamed;
        },
      );
      await drafts.save(
        moduleId: _module,
        docTypeName: 'Invoice',
        mapping: _mapping(id: 'first_mapping'),
      );
      failTempInstall = true;
      await expectLater(
        drafts.save(
          moduleId: _module,
          docTypeName: 'Invoice',
          mapping: _mapping(id: 'second_mapping'),
        ),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.message,
            'message',
            'Injected draft install failure',
          ),
        ),
      );
      expect(injectedFailures, 1);
      expect(backupRestored, isTrue);
      expect(failTempInstall, isFalse);
      final recovered = await drafts.load(
        moduleId: _module,
        docTypeName: 'Invoice',
      );
      expect(recovered?.toJson(), _mapping(id: 'first_mapping').toJson());
      expect(directory.listSync(), hasLength(1));
      expect(directory.listSync().single, isA<File>());
      await drafts.save(
        moduleId: _module,
        docTypeName: 'Invoice',
        mapping: _mapping(id: 'second_mapping'),
      );
      expect(
        (await drafts.load(
          moduleId: _module,
          docTypeName: 'Invoice',
        ))?.toJson(),
        _mapping(id: 'second_mapping').toJson(),
      );
      expect(directory.listSync(), hasLength(1));
    },
  );

  testWidgets('S074-EDITOR06 saving an explicit draft never activates it', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => _canonicalFixtureDirectory('s074_mapping_no_activation_'),
    ))!;
    final drafts = _draftStore(directory);
    final activation = _ActivationHarness();
    addTearDown(() async {
      await tester.runAsync(() => directory.delete(recursive: true));
    });
    await _open(tester, drafts, activation: activation);
    await _select(tester, 's074-source-field', 'Customer name');
    await _select(tester, 's074-target-field', 'Summary');
    await _tapMappingAction(tester, 's074-add-mapping-rule');
    await _tapMappingAction(tester, 's074-save-mapping-draft');
    final saved = await tester.runAsync(
      () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
    );
    expect(saved, isNotNull);
    expect(saved!.rules, hasLength(1));
    expect(activation.activated, isEmpty);
    expect(activation.active, isEmpty);
  });

  testWidgets(
    'S074-EDITOR07 an explicit activate tap validates the current draft and passes the exact tenant scope',
    (tester) async {
      final directory = (await tester.runAsync(
        () => _canonicalFixtureDirectory('s074_mapping_activate_'),
      ))!;
      final drafts = _draftStore(directory);
      final activation = _ActivationHarness();
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await _open(tester, drafts, activation: activation);
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await _tapMappingAction(tester, 's074-add-mapping-rule');
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-activate-mapping')),
      );
      await _tapMappingAction(tester, 's074-activate-mapping');
      expect(activation.activated, hasLength(1));
      expect(activation.activated.single.$1.id, 'mapping_invoice');
      expect(activation.activated.single.$1.rules, hasLength(1));
      expect(activation.activated.single.$2, _scope);
      expect(
        activation.active.map((item) => item.id),
        contains('mapping_invoice'),
      );
    },
  );

  testWidgets(
    'S074-EDITOR08 deactivate tap targets only the active mapping in this scope',
    (tester) async {
      final directory = (await tester.runAsync(
        () => _canonicalFixtureDirectory('s074_mapping_deactivate_'),
      ))!;
      final drafts = _draftStore(directory);
      final activation = _ActivationHarness()
        ..active.add(_mapping(id: 'mapping_invoice'));
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await _open(tester, drafts, activation: activation);
      await tester.ensureVisible(
        find.byKey(const ValueKey('s074-deactivate-mapping')),
      );
      await _tapMappingAction(tester, 's074-deactivate-mapping');
      expect(activation.deactivated, [('mapping_invoice', _scope)]);
      expect(activation.active, isEmpty);
      expect(find.text('Mapping is not active.'), findsOneWidget);
    },
  );
}
