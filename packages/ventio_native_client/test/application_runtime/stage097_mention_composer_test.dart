import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage097_mention_composer.dart';

void main() {
  testWidgets(
    'typed usernames do not create recipients; picker returns stable IDs',
    (tester) async {
      var text = '';
      Set<String> recipientIds = const {};
      const candidate = Stage097MentionRecipient(
        userId: 'local-user-42',
        displayName: 'Morgan',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stage097MentionComposer(
              eligibleRecipients: const [candidate],
              onChanged: (nextText, nextIds) {
                text = nextText;
                recipientIds = nextIds;
              },
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey('stage097-mention-plain-text')),
        'Please ask @{arbitrary-user-id}.',
      );
      expect(recipientIds, isEmpty);
      expect(text, 'Please ask @{arbitrary-user-id}.');

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Morgan').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stage097-add-recipient')));
      await tester.pumpAndSettle();

      expect(recipientIds, {'local-user-42'});
      expect(text, 'Please ask @{arbitrary-user-id}.');
      expect(
        find.byKey(const ValueKey('stage097-recipient-local-user-42')),
        findsOneWidget,
      );
    },
  );

  testWidgets('revoked recipients are removed when eligible set changes', (
    tester,
  ) async {
    var changedIds = <String>{'local-user-42'};
    const candidate = Stage097MentionRecipient(
      userId: 'local-user-42',
      displayName: 'Morgan',
    );
    Widget buildComposer(List<Stage097MentionRecipient> recipients) =>
        MaterialApp(
          home: Scaffold(
            body: Stage097MentionComposer(
              key: const ValueKey('stage097-composer'),
              eligibleRecipients: recipients,
              initialRecipientUserIds: const {'local-user-42'},
              onChanged: (_, ids) => changedIds = ids,
            ),
          ),
        );

    await tester.pumpWidget(buildComposer(const [candidate]));
    expect(
      find.byKey(const ValueKey('stage097-recipient-local-user-42')),
      findsOneWidget,
    );

    await tester.pumpWidget(buildComposer(const []));
    expect(changedIds, isEmpty);
    expect(
      find.byKey(const ValueKey('stage097-recipient-local-user-42')),
      findsNothing,
    );
  });

  testWidgets('recipient labels are rendered as literal plain text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage097MentionComposer(
            eligibleRecipients: const [
              Stage097MentionRecipient(
                userId: 'user-1',
                displayName: '<b>Morgan</b>',
              ),
            ],
            onChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('<b>Morgan</b>'), findsOneWidget);
  });
}
