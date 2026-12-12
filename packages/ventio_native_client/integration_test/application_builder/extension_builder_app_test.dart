import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/main.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

Future<void> _scrollTo(
  WidgetTester tester,
  Finder target, {
  double delta = 240,
}) async {
  final verticalScrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  // A page widget may mount before its asynchronous repository load finishes.
  // Wait for either the target or a usable scrolling surface on that page.
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  while (target.evaluate().isEmpty &&
      verticalScrollables.evaluate().isEmpty &&
      DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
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
  while (target.evaluate().isEmpty &&
      pageScrollables.evaluate().isEmpty &&
      DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (target.evaluate().length == 1) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    return;
  }
  if (pageScrollables.evaluate().isEmpty) {
    throw TestFailure(
      'No scrollable for $target. Visible text: ${_visibleText()}',
    );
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
      'Cannot scroll to $target. Visible text: ${_visibleText()}',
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

Future<void> _finishTextEntry(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

const _ownerUsername = 'builder-owner';
const _ownerPassword = 'Builder-Integration-Owner-2026!';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);

String _visibleText() => find
    .byType(Text)
    .evaluate()
    .map((element) {
      final text = element.widget as Text;
      return text.data ?? text.textSpan?.toPlainText() ?? '';
    })
    .where((value) => value.isNotEmpty)
    .join(' | ');

Future<void> _waitForWidget(WidgetTester tester, Finder target) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (target.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  throw TestFailure(
    'Timed out waiting for $target. Visible text: ${_visibleText()}',
  );
}

Future<void> _openAuthenticatedApp(
  WidgetTester tester,
  LocalCommandQueue queue,
  LocalExtensionStore store,
) async {
  await tester.pumpWidget(
    VentioClientApp(queue: queue, extensionStore: store, standaloneMode: true),
  );
  await _waitForWidget(tester, find.text('Sign in to Ventio'));
  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), _ownerUsername);
  await tester.enterText(fields.at(1), _ownerPassword);
  final signIn = find.widgetWithText(FilledButton, 'Sign in');
  await tester.ensureVisible(signIn);
  await tester.tap(signIn);
  await tester.pump();
  await _waitForWidget(tester, find.byType(ExtensionStudioPage));
  expect(store.authenticatedLocalSession, isNotNull);
  await tester.pumpAndSettle();
}

Future<void> _openExtensionStudio(WidgetTester tester) async {
  final studio = find.byKey(const ValueKey('workspace-nav-studio'));
  if (studio.hitTestable().evaluate().isEmpty) {
    final menu = find.byKey(const ValueKey('workspace-open-navigation'));
    await tester.tap(menu);
    await tester.pumpAndSettle();
  }
  final group = find.byKey(const ValueKey('workspace-group-applications'));
  await _waitForWidget(tester, group);
  await tester.ensureVisible(group);
  if (tester.widget<IconButton>(group).tooltip?.startsWith('Expand ') == true) {
    await tester.tap(group);
    await tester.pumpAndSettle();
  }
  await _waitForWidget(tester, studio);
  await tester.ensureVisible(studio);
  await tester.tap(studio.hitTestable());
  await tester.pumpAndSettle();
  await _waitForWidget(
    tester,
    find.byKey(const ValueKey('application-studio-new-application')),
  );
}

Future<void> _scrollToTop(WidgetTester tester) async {
  final verticalScrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  final position = tester
      .state<ScrollableState>(verticalScrollables.first)
      .position;
  if (position.pixels <= position.minScrollExtent) return;
  final animation = position.animateTo(
    position.minScrollExtent,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOut,
  );
  await tester.pumpAndSettle();
  await animation;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDirectory;
  late String testRootPath;
  late LocalCommandQueue queue;
  late LocalExtensionStore store;

  Future<void> openClientData() async {
    final factory = switch (Platform.operatingSystem) {
      'windows' => () {
        sqfliteFfiInit();
        return databaseFactoryFfi;
      }(),
      'android' => sqflite.databaseFactory,
      _ => throw UnsupportedError(
        'The native Builder acceptance test supports Windows and Android.',
      ),
    };
    queue = await LocalCommandQueue.open(
      factory: factory,
      path: p.join(testDirectory.path, 'ventio_native_client.sqlite3'),
    );
    store = await LocalExtensionStore.open(
      factory: factory,
      path: p.join(testDirectory.path, 'ventio_extensions.sqlite3'),
    );
  }

  setUp(() async {
    final tempRoot = Platform.isAndroid
        ? await getTemporaryDirectory()
        : Directory.systemTemp;
    testRootPath = p.normalize(p.absolute(tempRoot.path));
    final support = Platform.environment['VENTIO_APP_SUPPORT_DIRECTORY'] ?? '';
    final supportPath = p.normalize(p.absolute(support));
    if (support.isEmpty ||
        !p.isAbsolute(support) ||
        !p.isWithin(testRootPath, supportPath) ||
        !p.basename(supportPath).startsWith('ventio-builder-ui-') ||
        await Directory(supportPath).exists()) {
      throw StateError(
        'Builder integration requires a fresh isolated app support directory.',
      );
    }
    testDirectory = await tempRoot.createTemp('ventio_extension_builder_');
    await openClientData();
    await store.createLocalWorkspaceWithRecovery(
      workspaceName: 'Builder integration workspace',
      ownerDisplayName: 'Builder Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    store.signOutLocalOwner();
  });

  tearDown(() async {
    await queue.close();
    await store.close();
    final testRoot = p.normalize(testDirectory.path);
    if (!p.isWithin(testRootPath, testRoot)) {
      throw StateError(
        'Refusing to remove a test directory outside the platform temp root.',
      );
    }
    await testDirectory.delete(recursive: true);
  });

  testWidgets(
    'Native Builder creates, configures, activates, runs and persists extensions',
    (tester) async {
      await _openAuthenticatedApp(tester, queue, store);
      expect(find.byType(ExtensionStudioPage), findsOneWidget);
      expect(await store.listExtensions(), isEmpty);

      await _openExtensionStudio(tester);
      final createFirstApplication = find.byKey(
        const ValueKey('application-studio-create-first-application'),
      );
      await _waitForWidget(tester, createFirstApplication);
      await _scrollTo(tester, createFirstApplication);
      final createFirstExtension = createFirstApplication;
      if (createFirstExtension.evaluate().isNotEmpty) {
        await tester.tap(createFirstExtension);
      } else {
        await tester.tap(
          find.byKey(const ValueKey('application-studio-new-application')),
        );
      }
      await tester.pumpAndSettle();

      var fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'com.example.windows_acceptance');
      await tester.enterText(fields.at(1), 'Windows Acceptance');
      await tester.enterText(
        fields.at(2),
        'A native Windows Builder smoke test.',
      );
      await _finishTextEntry(tester);
      await tester.tap(find.text('Create draft'));
      await tester.pumpAndSettle();
      expect(
        await store.getExtension('com.example.windows_acceptance'),
        isNotNull,
      );

      await _waitForWidget(tester, find.byType(ExtensionDetailsPage));
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('extension-add-doctype')),
      );
      await tester.tap(find.byKey(const ValueKey('extension-add-doctype')));
      await tester.pumpAndSettle();
      fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Asset');
      await tester.enterText(fields.at(1), 'Asset');
      await tester.enterText(
        fields.at(2),
        'An asset created through the Builder.',
      );
      await _finishTextEntry(tester);
      await _scrollTo(tester, find.text('Add field'));
      await tester.tap(find.text('Add field'));
      await tester.pumpAndSettle();
      final nameFieldDialog = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(nameFieldDialog.at(0), 'name');
      await tester.enterText(nameFieldDialog.at(1), 'Name');
      await _finishTextEntry(tester);
      await tester.ensureVisible(find.text('Save field'));
      await tester.tap(find.text('Save field'));
      await tester.pumpAndSettle();
      expect(find.text('Save field'), findsNothing);

      await tester.tap(find.text('Add field'));
      await tester.pumpAndSettle();
      Finder fieldInput(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      await tester.enterText(fieldInput('Field ID'), 'quantity');
      await tester.enterText(fieldInput('Label'), 'Quantity');
      final dataType = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == 'Data type',
      );
      await tester.ensureVisible(dataType);
      await tester.tap(dataType);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whole number').last);
      await tester.pumpAndSettle();
      await tester.enterText(fieldInput('Minimum value'), '1');
      await tester.enterText(fieldInput('Maximum value'), '20');
      await _scrollTo(tester, find.text('Save field'));
      await tester.tap(find.text('Save field'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _scrollTo(tester, find.text('Details page fields'));
      final detailsCard = find.ancestor(
        of: find.text('Details page fields'),
        matching: find.byType(Card),
      );
      final hideQuantityFromDetails = find.descendant(
        of: detailsCard,
        matching: find.widgetWithText(CheckboxListTile, 'Quantity'),
      );
      await tester.ensureVisible(hideQuantityFromDetails);
      await tester.tap(hideQuantityFromDetails);
      await tester.pumpAndSettle();
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('s055-action-save')),
        delta: 300,
      );
      await tester.tap(find.byKey(const ValueKey('s055-action-save')));
      await tester.pumpAndSettle();
      final assetDefinition = (await store.listDocTypes(
        'com.example.windows_acceptance',
      )).single;
      final quantityDefinition =
          (assetDefinition['fields'] as List).last as Map;
      expect(quantityDefinition['minValue'], 1);
      expect(quantityDefinition['maxValue'], 20);
      expect((assetDefinition['ui'] as Map)['detailFields'], ['name']);

      await _waitForWidget(
        tester,
        find.text('Asset · operational record type'),
      );
      final previewAction = find.widgetWithText(OutlinedButton, 'Preview');
      expect(previewAction, findsOneWidget);
      await _scrollTo(tester, previewAction);
      await tester.tap(previewAction);
      await tester.pumpAndSettle();
      expect(find.text('Generated list view'), findsOneWidget);
      await tester.tap(find.text('Open generated form'));
      await tester.pumpAndSettle();
      expect(find.text('Name'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('Activate on device'));
      await tester.tap(find.text('Activate on device'));
      await tester.pumpAndSettle();
      expect(
        (await store.getExtension('com.example.windows_acceptance'))?.state,
        ExtensionState.active,
      );
      await _waitForWidget(tester, find.text('Disable on device'));
      await _scrollTo(tester, find.text('Open records'));
      await tester.tap(find.text('Open records'));
      await tester.pumpAndSettle();
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('s050-grid-new-record')),
      );
      await tester.tap(find.byKey(const ValueKey('s050-grid-new-record')));
      await tester.pumpAndSettle();
      final recordFields = find.byType(TextFormField);
      await tester.enterText(recordFields.at(0), 'Windows device');
      await tester.enterText(recordFields.at(1), '0');
      await _finishTextEntry(tester);
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('dynamic-record-form-save')),
      );
      await tester.tap(find.byKey(const ValueKey('dynamic-record-form-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a value of at least 1.'), findsOneWidget);
      final retryQuantity = find.byType(TextFormField).at(1);
      await tester.ensureVisible(retryQuantity);
      await tester.tap(retryQuantity);
      await tester.enterText(retryQuantity, '4');
      await tester.pumpAndSettle();
      await _finishTextEntry(tester);
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('dynamic-record-form-save')),
      );
      await tester.tap(find.byKey(const ValueKey('dynamic-record-form-save')));
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.text('Windows device'));
      expect(find.text('Windows device'), findsOneWidget);
      final scrollbar = find.byKey(
        const ValueKey('s050-grid-vertical-scrollbar'),
      );
      expect(scrollbar, findsOneWidget);
      final controller = tester.widget<Scrollbar>(scrollbar).controller;
      expect(controller, isNotNull);
      expect(controller!.positions, hasLength(1));
      expect(tester.takeException(), isNull);
      // Standalone records now use the S050 grid. The cell selects a value;
      // the row's Open record action opens the actual details route.
      final openRecord = find.byTooltip('Open record');
      await _waitForWidget(tester, openRecord);
      expect(openRecord, findsOneWidget);
      await tester.ensureVisible(openRecord);
      await tester.tap(openRecord);
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.byType(DynamicRecordDetailsPage));
      expect(find.byType(DynamicRecordDetailsPage), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Windows device'), findsOneWidget);
      expect(find.text('Quantity'), findsNothing);

      await Navigator.of(
        tester.element(find.byType(DynamicRecordDetailsPage)),
      ).maybePop();
      await tester.pumpAndSettle();
      await Navigator.of(
        tester.element(find.byType(DynamicDocTypePage)),
      ).maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionDetailsPage), findsOneWidget);
      await _scrollToTop(tester);
      await _waitForWidget(tester, find.text('Edit application details'));
      await _scrollTo(tester, find.text('Disable on device'));
      await tester.tap(find.text('Disable on device'));
      await tester.pumpAndSettle();
      expect(
        (await store.getExtension('com.example.windows_acceptance'))?.state,
        ExtensionState.disabled,
      );
      await _waitForWidget(tester, find.text('Activate on device'));
      await tester.tap(find.text('Activate on device'));
      await tester.pumpAndSettle();
      expect(
        (await store.getExtension('com.example.windows_acceptance'))?.state,
        ExtensionState.active,
      );
      await _waitForWidget(tester, find.text('Disable on device'));

      await _scrollToTop(tester);
      await tester.tap(find.text('Edit application details'));
      await tester.pumpAndSettle();
      fields = find.byType(TextFormField);
      await tester.enterText(fields.at(3), '0.1.1');
      await _finishTextEntry(tester);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(
        (await store.getExtension('com.example.windows_acceptance'))?.version,
        '0.1.1',
      );
      final retainedFirstRecords = await store.listRecords(
        moduleId: 'com.example.windows_acceptance',
        docTypeName: 'Asset',
        scope: _scope,
      );
      expect(retainedFirstRecords.single.values['name'], 'Windows device');
      expect(retainedFirstRecords.single.values['quantity'], 4);

      await tester.pageBack();
      await tester.pumpAndSettle();
      // Authorization/navigation revisions may reset the shell to Home.
      await _openExtensionStudio(tester);
      final newApplication = find.byKey(
        const ValueKey('application-studio-new-application'),
      );
      await _waitForWidget(tester, newApplication);
      await tester.ensureVisible(newApplication);
      await tester.tap(newApplication);
      await tester.pumpAndSettle();
      fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'com.example.location_catalog');
      await tester.enterText(fields.at(1), 'Location Catalog');
      await tester.enterText(
        fields.at(2),
        'An independent location extension.',
      );
      await _finishTextEntry(tester);
      await tester.tap(find.text('Create draft'));
      await tester.pumpAndSettle();
      expect(
        await store.getExtension('com.example.location_catalog'),
        isNotNull,
      );

      await _waitForWidget(tester, find.byType(ExtensionDetailsPage));
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('extension-add-doctype')),
      );
      await tester.tap(find.byKey(const ValueKey('extension-add-doctype')));
      await tester.pumpAndSettle();
      fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Site');
      await tester.enterText(fields.at(1), 'Site');
      await tester.enterText(
        fields.at(2),
        'A location maintained independently.',
      );
      await _finishTextEntry(tester);
      await _scrollTo(tester, find.text('Add field'));
      await tester.tap(find.text('Add field'));
      await tester.pumpAndSettle();
      final codeFieldDialog = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(codeFieldDialog.at(0), 'code');
      await tester.enterText(codeFieldDialog.at(1), 'Site code');
      await _finishTextEntry(tester);
      await tester.ensureVisible(find.text('Save field'));
      await tester.tap(find.text('Save field'));
      await tester.pumpAndSettle();
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('s055-action-save')),
        delta: 300,
      );
      await tester.tap(find.byKey(const ValueKey('s055-action-save')));
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.text('Site · operational record type'));
      await _scrollTo(tester, find.text('Activate on device'));
      await tester.tap(find.text('Activate on device'));
      await tester.pumpAndSettle();
      expect(
        (await store.getExtension('com.example.location_catalog'))?.state,
        ExtensionState.active,
      );
      await _waitForWidget(tester, find.text('Disable on device'));
      await _scrollTo(tester, find.text('Open records'));
      await tester.tap(find.text('Open records'));
      await tester.pumpAndSettle();
      await _waitForWidget(
        tester,
        find.byKey(const ValueKey('s050-grid-new-record')),
      );
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('s050-grid-new-record')),
      );
      await tester.tap(find.byKey(const ValueKey('s050-grid-new-record')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'NORTH-01');
      await _finishTextEntry(tester);
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('dynamic-record-form-save')),
      );
      await tester.tap(find.byKey(const ValueKey('dynamic-record-form-save')));
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.text('NORTH-01'));
      expect(find.text('NORTH-01'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await queue.close();
      await store.close();

      await openClientData();
      expect(store.authenticatedLocalSession, isNull);
      await _openAuthenticatedApp(tester, queue, store);
      final extension = await store.getExtension(
        'com.example.windows_acceptance',
      );
      expect(extension?.state.databaseValue, 'ACTIVE_LOCAL');
      expect(extension?.version, '0.1.1');
      expect(
        await store.listDocTypes('com.example.windows_acceptance'),
        hasLength(1),
      );
      final records = await store.listRecords(
        moduleId: 'com.example.windows_acceptance',
        docTypeName: 'Asset',
        scope: _scope,
      );
      expect(records, hasLength(1));
      expect(records.single.values['name'], 'Windows device');
      expect(records.single.values['quantity'], 4);
      final secondExtension = await store.getExtension(
        'com.example.location_catalog',
      );
      expect(secondExtension?.state, ExtensionState.active);
      expect(
        await store.listDocTypes('com.example.location_catalog'),
        hasLength(1),
      );
      final secondRecords = await store.listRecords(
        moduleId: 'com.example.location_catalog',
        docTypeName: 'Site',
        scope: _scope,
      );
      expect(secondRecords.single.values['code'], 'NORTH-01');

      await _openExtensionStudio(tester);
      await _waitForWidget(tester, find.text('Windows Acceptance'));
      await tester.tap(find.text('Windows Acceptance'));
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.text('Active'));
      await _scrollTo(tester, find.text('Asset · operational record type'));
      expect(find.text('Asset · operational record type'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openExtensionStudio(tester);
      await _waitForWidget(tester, find.text('Location Catalog'));
      await tester.tap(find.text('Location Catalog'));
      await tester.pumpAndSettle();
      await _waitForWidget(tester, find.text('Active'));
      await _scrollTo(tester, find.text('Site · operational record type'));
      expect(find.text('Site · operational record type'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
