import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/platform/localization/app_localization.dart';

void main() {
  test(
    'S072 route labels register and resolve from the native English catalog',
    () {
      final controller = VentioLocalizationController();
      addTearDown(controller.dispose);
      expect(
        controller.text('native.ui.s072_route_when_true'),
        'When true, continue to',
      );
      expect(
        controller.text('native.ui.s072_route_when_false'),
        'When false, continue to',
      );
      expect(
        controller.text('native.ui.s072_route_when_null'),
        'When null, continue to',
      );
      expect(controller.text('native.ui.s072_route_next'), 'Then continue to');
    },
  );

  testWidgets('pseudo locale rebuilds UI and removal restores English', (
    tester,
  ) async {
    final controller = VentioLocalizationController()
      ..registerEnglishFallbacks({'native.sample.greeting': 'Hello {name}'});

    Widget app() => MaterialApp(
      home: VentioLocalizationScope(
        controller: controller,
        child: const VentioText(
          'native.sample.greeting',
          params: {'name': 'Ventio'},
        ),
      ),
    );

    await tester.pumpWidget(app());
    expect(find.text('Hello Ventio'), findsOneWidget);

    controller.installTestCatalog('en-XA', {
      'native.sample.greeting': '[Hëllö {name}]',
    });
    controller.setDisplayLocale(const Locale('en', 'XA'));
    await tester.pump();
    expect(find.text('[Hëllö Ventio]'), findsOneWidget);

    controller.removeCatalog('en-XA');
    await tester.pump();
    expect(find.text('Hello Ventio'), findsOneWidget);
    expect(
      tester.widget<Directionality>(find.byType(Directionality)).textDirection,
      TextDirection.ltr,
    );
  });

  testWidgets('test RTL locale changes layout direction only', (tester) async {
    final controller = VentioLocalizationController()
      ..registerEnglishFallbacks({'native.sample.title': 'Inventory'});
    await tester.pumpWidget(
      MaterialApp(
        home: VentioLocalizationScope(
          controller: controller,
          child: Builder(
            builder: (context) => Directionality(
              textDirection: controller.textDirection,
              child: Text(context.ventioText('native.sample.title')),
            ),
          ),
        ),
      ),
    );
    controller.setDisplayLocale(
      const Locale('ar', 'XB'),
      direction: TextDirection.rtl,
    );
    await tester.pump();
    expect(find.text('Inventory'), findsOneWidget);
    expect(
      tester
          .widget<Directionality>(find.byType(Directionality).last)
          .textDirection,
      TextDirection.rtl,
    );
  });
}
