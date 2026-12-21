import 'package:ai_pulse/features/add_endpoint/widgets/json_mapper_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Same harness as redesign_widgets_test.dart: no MaterialApp/Navigator,
// which overflows in this Flutter SDK's ThemeData.localize.
Widget _wrap(Widget child) => Localizations(
  locale: const Locale('en', 'US'),
  delegates: const [
    DefaultMaterialLocalizations.delegate,
    DefaultWidgetsLocalizations.delegate,
  ],
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Theme(
      data: ThemeData.dark(),
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (_) =>
                Material(child: SingleChildScrollView(child: child)),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  const response = {
    'currency': 'USDC',
    'decimals': 6,
    'spent_micro_usdc': 2497369,
    'available_micro_usdc': 0,
  };

  testWidgets('suggests micro-unit scale and previews scaled amounts', (
    tester,
  ) async {
    final used = TextEditingController(text: r'$.spent_micro_usdc');
    final limit = TextEditingController();
    final balance = TextEditingController();
    final reset = TextEditingController();
    final decimalsPath = TextEditingController();
    var decimals = 0;

    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (context, setState) => JsonMapperPreview(
            response: response,
            usedController: used,
            limitController: limit,
            balanceController: balance,
            resetController: reset,
            decimalsPathController: decimalsPath,
            decimals: decimals,
            onDecimalsChanged: (v) => setState(() => decimals = v),
            onChanged: () => setState(() {}),
          ),
        ),
      ),
    );

    expect(find.textContaining('Amounts look scaled.'), findsOneWidget);
    expect(find.text('Preview: 2,497,369'), findsOneWidget);

    await tester.tap(find.text('Apply ÷ 1,000,000'));
    await tester.pump();

    expect(decimals, 6);
    expect(decimalsPath.text, r"$['decimals']");
    expect(find.textContaining('Amounts look scaled.'), findsNothing);
    expect(find.text('Preview: 2.497369 · raw 2,497,369'), findsOneWidget);
    expect(find.text('Preview: 6 → ÷ 1,000,000'), findsOneWidget);
  });

  testWidgets('fields stay editable before Test Connection', (tester) async {
    final used = TextEditingController(text: r'$.data.used');
    await tester.pumpWidget(
      _wrap(
        JsonMapperPreview(
          response: null,
          tested: false,
          usedController: used,
          limitController: TextEditingController(),
          balanceController: TextEditingController(),
          resetController: TextEditingController(),
          decimalsPathController: TextEditingController(),
          decimals: 6,
          onDecimalsChanged: (_) {},
          onChanged: () {},
        ),
      ),
    );
    expect(find.text('Current Usage'), findsOneWidget);
    expect(find.text('Run Test Connection to preview'), findsOneWidget);
    expect(find.text('Micro · ÷ 1,000,000'), findsOneWidget);
    expect(find.textContaining('Amounts look scaled.'), findsNothing);
  });
}
