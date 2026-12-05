// S074 editor and draft-store source cases. Authored only; all NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/data_mapping_editor_page.dart';
import 'package:ventio_native_client/src/application_builder/local_data_mapping_draft_store.dart';

const _module = 'com.example.s074_editor';
const _targetAlias = 'target_invoice';
const _sourceAlias = 'source_customer';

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
      fieldLabels: const {'name': 'Customer name', 'internalNote': 'Internal note'},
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

Future<void> _open(
  WidgetTester tester,
  LocalDataMappingDraftStore drafts, {
  Future<DataMappingEditorCatalog> Function()? loadCatalog,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DataMappingEditorPage(
        moduleId: _module,
        docTypeName: 'Invoice',
        loadCatalog: loadCatalog ?? () async => _catalog(),
        drafts: drafts,
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

Future<void> _select(
  WidgetTester tester,
  String key,
  String label,
) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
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
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });

      await _open(tester, drafts);
      expect(find.text('Internal note'), findsNothing);
      expect(find.text('Protected summary'), findsNothing);
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await tester.ensureVisible(find.byKey(const ValueKey('s074-add-mapping-rule')));
      await tester.tap(find.byKey(const ValueKey('s074-add-mapping-rule')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.tap(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.pumpAndSettle();

      final saved = await tester.runAsync(
        () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
      );
      expect(saved, isNotNull);
      expect(saved!.rules.single.cardinality, DataMappingCardinality.one);
      expect(saved.rules.single.semantics, DataMappingSemantics.snapshot);
      expect(
        saved.rules.single.refresh,
        DataMappingRefresh.onReferenceSelection,
      );
      expect(find.byKey(const ValueKey('s074-save-mapping-draft')), findsOneWidget);
      expect(find.text('Activate'), findsNothing);
      expect(find.text('Execute'), findsNothing);
    },
  );

  testWidgets(
    'S074-EDITOR02 live mappings require an explicit manual or source-change refresh policy',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s074_mapping_live_'),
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
      await tester.ensureVisible(find.byKey(const ValueKey('s074-add-mapping-rule')));
      await tester.tap(find.byKey(const ValueKey('s074-add-mapping-rule')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.tap(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.pumpAndSettle();
      final saved = await tester.runAsync(
        () => drafts.load(moduleId: _module, docTypeName: 'Invoice'),
      );
      expect(saved!.rules.single.semantics, DataMappingSemantics.live);
      expect(saved.rules.single.refresh, DataMappingRefresh.onSourceChange);
      expect(find.textContaining('automatic refresh remains pending'), findsOneWidget);
    },
  );

  testWidgets(
    'S074-EDITOR03 save rechecks the current readable and writable field catalog',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s074_mapping_reauthorize_'),
      ))!;
      final drafts = _draftStore(directory);
      var changed = false;
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await _open(
        tester,
        drafts,
        loadCatalog: () async => changed
            ? _catalog(nameReadable: false)
            : _catalog(),
      );
      await _select(tester, 's074-source-field', 'Customer name');
      await _select(tester, 's074-target-field', 'Summary');
      await tester.tap(find.byKey(const ValueKey('s074-add-mapping-rule')));
      await tester.pumpAndSettle();
      changed = true;
      await tester.ensureVisible(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.tap(find.byKey(const ValueKey('s074-save-mapping-draft')));
      await tester.pumpAndSettle();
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
      final draftFile = directory
          .listSync()
          .whereType<File>()
          .single;
      await draftFile.writeAsString('{malformed');
      await expectLater(
        owner.load(moduleId: _module, docTypeName: 'Invoice'),
        throwsA(isA<ContractError>()),
      );
      await draftFile.writeAsString('x' * (LocalDataMappingDraftStore.maxDraftBytes + 1));
      await expectLater(
        owner.load(moduleId: _module, docTypeName: 'Invoice'),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S074-EDITOR05 failed draft replacement recovers the last good mapping',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's074_mapping_draft_recovery_',
      );
      addTearDown(() => directory.delete(recursive: true));
      var failTempInstall = false;
      final drafts = _draftStore(
        directory,
        renameFile: (source, destination) async {
          if (failTempInstall && source.path.endsWith('.tmp')) {
            failTempInstall = false;
            throw FileSystemException('Injected draft install failure');
          }
          return source.rename(destination);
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
        throwsA(isA<FileSystemException>()),
      );
      expect(
        (await drafts.load(moduleId: _module, docTypeName: 'Invoice'))!.id,
        'first_mapping',
      );
    },
  );
}
