import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_workspace_service.dart';
import 'package:ventio_native_client/src/platform/onboarding/local_workspace_gate_page.dart';

const _ownerPassword = 'Legacy-owner-password-2026!';

void main() {
  late Directory temporary;
  late String databasePath;
  LocalExtensionStore? store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s040_legacy_gate_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
  });

  tearDown(() async {
    await store?.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'migrated owner sees one recovery code once, then later sign-in does not issue another',
    (tester) async {
      await tester.runAsync(() async {
        store = await _openStore(databasePath);
        await store!.createLocalWorkspace(
          workspaceName: 'Legacy workspace',
          ownerDisplayName: 'Legacy Owner',
          username: 'legacy-owner',
          password: _ownerPassword,
        );
        await store!.close();
        store = null;

        final legacyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          await legacyDatabase.execute('DROP TABLE local_auth_attempts');
          await legacyDatabase.execute('DROP TABLE local_owner_recovery');
          await legacyDatabase.execute('PRAGMA user_version = 27');
        } finally {
          await legacyDatabase.close();
        }

        store = await _openStore(databasePath);
        final migratedStore = store!;
        try {
          final authenticatedSessions = <LocalWorkspaceSession>[];
          await tester.pumpWidget(
            MaterialApp(
              home: LocalWorkspaceGatePage(
                service: LocalWorkspaceService(migratedStore),
                onAuthenticated: authenticatedSessions.add,
              ),
            ),
          );
          await _pumpUntilVisible(tester, find.text('Sign in to Ventio'));
          expect(find.text('Sign in to Ventio'), findsOneWidget);

          final passwordField = find.byType(TextFormField).at(1);
          await tester.enterText(passwordField, _ownerPassword);
          final signIn = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Sign in'),
          );
          final firstSignIn = Function.apply(signIn.onPressed!, const []);
          expect(firstSignIn, isA<Future<void>>());
          final recoveryDialogTitle = find.text(
            'Save your owner recovery code',
          );
          await _pumpUntilVisible(tester, recoveryDialogTitle);
          expect(authenticatedSessions, isEmpty);
          final shownCodeWidgets = tester.widgetList<SelectableText>(
            find.byType(SelectableText),
          );
          expect(shownCodeWidgets, hasLength(1));
          final shownCode = shownCodeWidgets.single.data!;
          expect(shownCode.length, 43);

          final database = await databaseFactoryFfiNoIsolate.openDatabase(
            databasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          late String persistedVerifier;
          try {
            final recoveryRows = await database.query('local_owner_recovery');
            expect(recoveryRows, hasLength(1));
            persistedVerifier =
                recoveryRows.single['recovery_verifier']! as String;
            expect(persistedVerifier == shownCode, isFalse);
          } finally {
            await database.close();
          }

          await tester.tap(find.text('I saved it'));
          await tester.pumpAndSettle();
          await (firstSignIn as Future<void>).timeout(
            const Duration(seconds: 10),
          );
          expect(authenticatedSessions, hasLength(1));
          expect(find.text('Save your owner recovery code'), findsNothing);

          migratedStore.signOutLocalOwner();
          await tester.enterText(passwordField, _ownerPassword);
          final secondSignIn = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Sign in'),
          );
          final secondSignInTask = Function.apply(
            secondSignIn.onPressed!,
            const [],
          );
          expect(secondSignInTask, isA<Future<void>>());
          await (secondSignInTask as Future<void>).timeout(
            const Duration(seconds: 15),
          );
          await tester.pumpAndSettle();

          expect(authenticatedSessions, hasLength(2));
          expect(find.text('Save your owner recovery code'), findsNothing);
          expect(find.byType(SelectableText), findsNothing);
          final finalDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
            databasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          try {
            final recoveryRows = await finalDatabase.query(
              'local_owner_recovery',
            );
            expect(recoveryRows, hasLength(1));
            expect(recoveryRows.single['recovery_verifier'], persistedVerifier);
          } finally {
            await finalDatabase.close();
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await migratedStore.close();
          store = null;
        }
      });
    },
  );
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  const pollInterval = Duration(milliseconds: 50);
  const maxPolls = 300;
  for (var poll = 0; poll < maxPolls; poll++) {
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(pollInterval);
    await tester.pump(pollInterval);
  }
  expect(finder, findsOneWidget);
}

Future<LocalExtensionStore> _openStore(String path) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  enforceLocalIdentity: true,
  singleInstance: false,
);
