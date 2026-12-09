import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/platform/appearance/appearance_preferences.dart';
import 'package:ventio_native_client/src/platform/appearance/appearance_tokens.dart';
import 'package:ventio_native_client/src/platform/appearance/ventio_theme.dart';

void main() {
  test(
    'S061-THEME01 finite accent tokens meet both theme contrast boundaries',
    () {
      expect(AppearanceTokens.accents, {'blue', 'teal', 'violet', 'orange'});
      for (final token in AppearanceTokens.accents) {
        expect(VentioTheme.hasAccessibleAccentContrast(token), isTrue);
      }
      expect(VentioTheme.hasAccessibleAccentContrast('unsafe-hex'), isFalse);
      expect(
        () => VentioTheme.fromPreferences(
          const AppearancePreferences(accent: 'unsafe-hex'),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'S061-THEME02 typography density and component tokens remain bounded',
    () {
      const preferences = AppearancePreferences(
        typographyScale: 'large',
        density: 'compact',
        componentStyle: 'soft',
      );
      final theme = VentioTheme.fromPreferences(preferences);
      expect(preferences.textScale, 1.1);
      expect(AppearancePreferences.defaults.textScale, 1);
      expect(
        theme.textTheme.bodyMedium!.fontSize,
        greaterThan(VentioTheme.light().textTheme.bodyMedium!.fontSize!),
      );
      expect(theme.visualDensity, VisualDensity.compact);
      // Compact visual density subtracts eight pixels, so the style minimum
      // is padded to keep the actual button target at 48 logical pixels.
      expect(
        theme.filledButtonTheme.style?.minimumSize?.resolve({})?.height,
        56,
      );
      expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
      expect(
        () => VentioTheme.fromPreferences(
          const AppearancePreferences(typographyScale: 'huge'),
        ),
        throwsArgumentError,
      );
      expect(
        AppearancePreferences.fromSettings({'typographyScale': 'huge'}),
        AppearancePreferences.defaults,
      );
    },
  );

  testWidgets(
    'S061-THEME03 applying a token updates theme without resetting page state',
    (tester) async {
      final controller = VentioAppearanceController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        AnimatedBuilder(
          animation: controller,
          builder: (context, child) => MaterialApp(
            theme: VentioTheme.fromPreferences(controller.preferences),
            home: const _CounterPage(),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('counter-increment')));
      await tester.pump();
      expect(find.text('Count 1'), findsOneWidget);
      final originalPrimary = Theme.of(
        tester.element(find.byType(_CounterPage)),
      ).colorScheme.primary;

      controller.apply(const AppearancePreferences(accent: 'teal'));
      await tester.pumpAndSettle();

      expect(find.text('Count 1'), findsOneWidget);
      final updatedPrimary = Theme.of(
        tester.element(find.byType(_CounterPage)),
      ).colorScheme.primary;
      expect(updatedPrimary, isNot(originalPrimary));
    },
  );

  testWidgets(
    'S061-THEME04 bounded text and density tokens fit narrow and wide layouts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [320.0, 760.0]) {
        tester.view.physicalSize = Size(width, 720);
        for (final scale in ['standard', 'large', 'extraLarge']) {
          await tester.pumpWidget(
            MaterialApp(
              theme: VentioTheme.fromPreferences(
                AppearancePreferences(
                  typographyScale: scale,
                  density: 'compact',
                ),
              ),
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Card(
                      child: ListTile(
                        title: Text(
                          'Appearance settings remain readable at supported text sizes',
                        ),
                        subtitle: Text(
                          'The operating system text scale remains active.',
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {},
                      child: const Text('Save appearance'),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester.getSize(find.byType(FilledButton)).height,
            greaterThanOrEqualTo(48),
          );
        }
      }
    },
  );
}

class _CounterPage extends StatefulWidget {
  const _CounterPage();

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  int count = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text('Count $count'),
        FilledButton(
          key: const ValueKey('counter-increment'),
          onPressed: () => setState(() => count++),
          child: const Text('Increment'),
        ),
      ],
    ),
  );
}
