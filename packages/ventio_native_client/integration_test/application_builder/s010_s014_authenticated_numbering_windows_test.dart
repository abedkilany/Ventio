import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_native_client/main.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

const _moduleId = 'com.example.s010_s014_ui';
const _username = 'office-owner';
const _password = 'Office-S010-S014-Owner-2026!';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);

Map<String, Object?> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.s010_s014_ui.asset.title',
    },
    {
      'name': 'documentNumber',
      'type': 'text',
      'required': false,
      'readOnly': true,
      'maxLength': 80,
      'label': 'Document number',
      'labelKey': 'extension.s010_s014_ui.asset.document_number',
    },
  ],
  'naming': {
    'seriesId': 'asset',
    'field': 'documentNumber',
    'prefix': 'AST-',
    'padding': 4,
    'resetPolicy': 'never',
    'gapPolicy': 'preserve',
    'scope': 'doctype',
  },
  'relationships': [
    {
      'id': 'relatedAssets',
      'name': 'Related assets',
      'targetDocType': 'Asset',
      'cardinality': 'manyToMany',
      'onDelete': 'restrict',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s010_s014_ui.asset.read',
    'create': 'extension.com_example_s010_s014_ui.asset.create',
    'update': 'extension.com_example_s010_s014_ui.asset.update',
    'delete': 'extension.com_example_s010_s014_ui.asset.delete',
  },
  'ui': {
    'listColumns': ['title', 'documentNumber'],
    'formFields': ['title', 'documentNumber'],
    'detailFields': ['title', 'documentNumber'],
  },
  'label': 'Asset',
  'labelKey': 'extension.s010_s014_ui.asset.label',
};

String _visibleText(WidgetTester tester) => find
    .byType(Text)
    .evaluate()
    .map((element) {
      final text = element.widget as Text;
      return text.data ?? text.textSpan?.toPlainText() ?? '';
    })
    .where((value) => value.isNotEmpty)
    .join(' | ');

Future<void> _waitForWidget(
  WidgetTester tester,
  Finder finder, {
  String? timeoutDetails,
}) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  throw TestFailure(
    'Timed out waiting for $finder. $timeoutDetails Visible text: ${_visibleText(tester)}',
  );
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder target, {
  double delta = 240,
}) async {
  final verticalScrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  final targetCount = target.evaluate().length;
  if (targetCount == 1) {
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
    return;
  }
  if (targetCount > 1) {
    throw TestFailure('Expected one matching widget, found $targetCount.');
  }
  final activePage = [
    find.byType(DynamicRecordConflictPage),
    find.byType(DynamicRecordFormPage),
    find.byType(DynamicRecordDetailsPage),
    find.byType(DynamicDocTypePage),
    find.byType(DocTypeBuilderPage),
    find.byType(ExtensionDetailsPage),
    find.byType(ExtensionStudioPage),
  ].firstWhere((page) => page.evaluate().isNotEmpty);
  final pageScrollables = find.descendant(
    of: activePage,
    matching: verticalScrollables,
  );
  if (pageScrollables.evaluate().isEmpty) {
    throw TestFailure('The active Builder page has no vertical scrollable.');
  }
  Finder? scrollable;
  var maxScrollExtent = 0.0;
  final elements = pageScrollables.evaluate().toList();
  for (var index = 0; index < elements.length; index++) {
    final element = elements[index];
    final candidate = find.byElementPredicate((current) => current == element);
    final position = tester.state<ScrollableState>(candidate).position;
    if (position.maxScrollExtent > maxScrollExtent) {
      maxScrollExtent = position.maxScrollExtent;
      scrollable = pageScrollables.at(index);
    }
  }
  if (scrollable == null) {
    throw TestFailure(
      'Could not find the target on the active screen, and it cannot scroll.',
    );
  }
  final position = tester.state<ScrollableState>(scrollable).position;
  position.jumpTo(position.minScrollExtent);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: scrollable,
    maxScrolls: 20,
  );
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 15),
  );
}

String _numberInForm(WidgetTester tester) => tester
    .widget<TextFormField>(find.byType(TextFormField).at(1))
    .controller!
    .text;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'authenticated standalone UI previews without consuming and persists number and relationship',
    (tester) async {
      if (!Platform.isWindows) {
        throw UnsupportedError('This acceptance test requires Windows.');
      }
      // The verification runner redirects TEMP/TMP to a unique run-scoped
      // directory. Keep all fixture data beneath that disposable root.
      final testRoot = Directory.systemTemp;
      final normalizedTestRoot = p.normalize(p.absolute(testRoot.path));
      final supportPath =
          Platform.environment['VENTIO_APP_SUPPORT_DIRECTORY']?.trim() ?? '';
      final supportDirectory = Directory(supportPath);
      final normalizedSupportPath = p.normalize(p.absolute(supportPath));
      if (supportPath.isEmpty ||
          !p.isAbsolute(supportPath) ||
          !p.isWithin(normalizedTestRoot, normalizedSupportPath) ||
          !p
              .basename(normalizedSupportPath)
              .startsWith('ventio-s010-s014-ui-')) {
        throw StateError(
          'VENTIO_APP_SUPPORT_DIRECTORY must be a unique directory under the isolated system temp root.',
        );
      }
      if (await supportDirectory.exists()) {
        throw StateError(
          'The isolated app support directory already exists; refusing to reuse it.',
        );
      }
      final temporary = await testRoot.createTemp('s010-s014-auth-ui-');

      late LocalExtensionStore store;
      var storeOpen = false;
      LocalCommandQueue? queue;
      Future<LocalExtensionStore> openStore() => LocalExtensionStore.open(
        factory: databaseFactoryForCurrentPlatform(),
        path: p.join(temporary.path, 'extensions.sqlite3'),
        enforceLocalIdentity: true,
        singleInstance: false,
      );

      try {
        store = await openStore();
        storeOpen = true;
        await store.createLocalWorkspace(
          workspaceName: 'Office integration workspace',
          ownerDisplayName: 'Office owner',
          username: _username,
          password: _password,
        );
        await store.createExtension(
          moduleId: _moduleId,
          displayName: 'S010 S014 UI integration',
          description: 'Disposable authenticated standalone UI acceptance.',
        );
        await store.saveDocType(_assetDefinition());
        await store.activate(_moduleId);
        final seedSource = await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'seed-source',
          values: const {'title': 'Seed source'},
        );
        final seedTarget = await store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'seed-target',
          values: const {'title': 'Seed target'},
        );
        expect(seedSource.values['documentNumber'], 'AST-0001');
        expect(seedTarget.values['documentNumber'], 'AST-0002');
        await store.addRelationshipLink(
          moduleId: _moduleId,
          sourceDocType: 'Asset',
          relationshipId: 'relatedAssets',
          sourceRecordId: seedSource.recordId,
          targetRecordId: seedTarget.recordId,
          scope: _scope,
        );
        await store.close();
        storeOpen = false;
        store = await openStore();
        storeOpen = true;
        expect(store.authenticatedLocalSession, isNull);
        queue = await openStandaloneCommandQueue();

        await tester.pumpWidget(
          VentioClientApp(
            queue: queue,
            extensionStore: store,
            standaloneMode: true,
          ),
        );
        await _waitForWidget(tester, find.text('Sign in to Ventio'));
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), _username);
        await tester.enterText(fields.at(1), _password);
        await tester.tap(find.text('Sign in'));
        await tester.pump();
        await _waitForWidget(
          tester,
          find.byType(ExtensionStudioPage),
          timeoutDetails:
              'authenticated=${store.authenticatedLocalSession != null}; '
              'gateWidgets=${find.byWidgetPredicate((widget) => widget.runtimeType.toString() == 'LocalWorkspaceGatePage').evaluate().length}',
        );
        expect(store.authenticatedLocalSession, isNotNull);
        debugPrint('UI_CHECKPOINT: authenticated');

        await _tap(
          tester,
          find.byKey(const ValueKey('workspace-open-navigation')),
        );
        final applicationsGroup = find.byKey(
          const ValueKey('workspace-group-applications'),
        );
        await _waitForWidget(tester, applicationsGroup);
        if (tester
                .widget<IconButton>(applicationsGroup)
                .tooltip
                ?.startsWith('Expand ') ==
            true) {
          await _tap(tester, applicationsGroup);
        }
        await _tap(
          tester,
          find.byKey(const ValueKey('workspace-nav-studio')),
        );
        await _waitForWidget(tester, find.text('S010 S014 UI integration'));
        await _tap(tester, find.text('S010 S014 UI integration'));
        await _waitForWidget(tester, find.byType(ExtensionDetailsPage));
        await _scrollTo(tester, find.text('Open records'));
        await _tap(tester, find.text('Open records'));
        await _waitForWidget(tester, find.byType(DynamicDocTypePage));
        debugPrint('UI_CHECKPOINT: records-list-open');

        await _tap(tester, find.text('New record'));
        await _waitForWidget(tester, find.byType(DynamicRecordFormPage));
        await _waitForWidget(
          tester,
          find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField &&
                widget.controller?.text == 'AST-0003',
          ),
        );
        expect(_numberInForm(tester), 'AST-0003');
        debugPrint('UI_CHECKPOINT: first-preview-AST-0003');
        await _tap(tester, find.byTooltip('Back'));

        await _tap(tester, find.text('New record'));
        await _waitForWidget(
          tester,
          find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField &&
                widget.controller?.text == 'AST-0003',
          ),
        );
        expect(_numberInForm(tester), 'AST-0003');
        debugPrint('UI_CHECKPOINT: repeated-preview-AST-0003');
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'Office-created asset',
        );
        await _tap(tester, find.text('Save on device'));
        await _waitForWidget(tester, find.text('Office-created asset'));
        final created =
            (await store.listRecords(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              scope: _scope,
            )).singleWhere(
              (record) => record.values['title'] == 'Office-created asset',
            );
        expect(created.values['documentNumber'], 'AST-0003');
        debugPrint('UI_CHECKPOINT: record-saved-AST-0003');

        // Target the full, keyed record card so the desktop click lands on
        // the ListTile hit region even when the title text is small or
        // positioned near the card edge at the Windows test viewport size.
        await _tap(
          tester,
          find.byKey(ValueKey('s050-grid-open-record:${created.recordId}')),
        );
        await _waitForWidget(tester, find.byType(DynamicRecordDetailsPage));
        await _tap(tester, find.text('Add related record'));
        await _waitForWidget(tester, find.text('Select Asset'));
        await _tap(tester, find.text('Seed target'));
        await _waitForWidget(tester, find.text('Seed target'));
        expect(
          (await store.getRelationshipTargets(
            moduleId: _moduleId,
            sourceDocType: 'Asset',
            relationshipId: 'relatedAssets',
            sourceRecordId: created.recordId,
            scope: _scope,
          )).map((record) => record.recordId),
          ['seed-target'],
        );
        debugPrint('UI_CHECKPOINT: relationship-saved');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await queue.close();
        queue = null;
        await store.close();
        storeOpen = false;
        store = await openStore();
        storeOpen = true;
        expect(store.authenticatedLocalSession, isNull);
        expect(
          await store.authenticateLocalOwner(
            username: _username,
            password: _password,
          ),
          isNotNull,
        );
        final reopenedRecords = await store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
        );
        final reopened = reopenedRecords.singleWhere(
          (record) => record.values['title'] == 'Office-created asset',
        );
        expect(reopened.values['documentNumber'], 'AST-0003');
        expect(
          (await store.getRelationshipTargets(
            moduleId: _moduleId,
            sourceDocType: 'Asset',
            relationshipId: 'relatedAssets',
            sourceRecordId: reopened.recordId,
            scope: _scope,
          )).map((record) => record.recordId),
          ['seed-target'],
        );
        debugPrint('UI_CHECKPOINT: reopened-record-and-relationship-verified');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await queue?.close();
        if (storeOpen) await store.close();
        final normalizedTemporary = p.normalize(p.absolute(temporary.path));
        if (!p.isWithin(normalizedTestRoot, normalizedTemporary)) {
          throw StateError(
            'Refusing to remove test data outside the isolated system temp root.',
          );
        }
        await temporary.delete(recursive: true);
        if (await supportDirectory.exists()) {
          if (!p.isWithin(normalizedTestRoot, normalizedSupportPath) ||
              !p
                  .basename(normalizedSupportPath)
                  .startsWith('ventio-s010-s014-ui-')) {
            throw StateError(
              'Refusing to remove app support data outside its isolated test directory.',
            );
          }
          await supportDirectory.delete(recursive: true);
        }
      }
    },
  );
}
