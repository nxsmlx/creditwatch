import 'package:ai_pulse/app/providers.dart';
import 'package:ai_pulse/core/currency/currency_service.dart';
import 'package:ai_pulse/core/theme/app_theme.dart';
import 'package:ai_pulse/core/theme/pulse_panel.dart';
import 'package:ai_pulse/data/models/api_profile_model.dart';
import 'package:ai_pulse/features/dashboard/widgets/credit_hero.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// NOTE: this Flutter SDK (3.47.9) has a ThemeData.localize recursion bug that
// overflows the stack whenever a Navigator/MaterialApp is pumped in tests.
// Test widgets under Directionality instead; the real APK is unaffected.
Widget _wrap(Widget child) => ProviderScope(
  overrides: [currencyProvider.overrideWith(() => _FixedCurrency())],
  child: Localizations(
    locale: const Locale('en', 'US'),
    delegates: const [
      DefaultMaterialLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Theme(
        data: ThemeData.dark(),
        child: Material(child: SingleChildScrollView(child: child)),
      ),
    ),
  ),
);

class _FixedCurrency extends CurrencyNotifier {
  @override
  Future<CurrencySettings> build() async =>
      const CurrencySettings(code: 'MYR', usdToMyr: 4.0);
}

void main() {
  const currency = CurrencySettings(code: 'MYR', usdToMyr: 4.0);

  testWidgets('Hero sums remaining credit in MYR', (tester) async {
    final profiles = [
      ApiProviderProfile(
        id: 'a',
        name: 'DeepSeek',
        providerType: ProviderType.deepSeek,
        lastSnapshot: UsageSnapshot(
          balanceValue: 5,
          unit: UsageUnit.usd,
          updatedAt: DateTime.utc(2026),
        ),
      ),
      ApiProviderProfile(
        id: 'b',
        name: 'OpenAI',
        providerType: ProviderType.openaiOfficial,
        balanceAnchor: BalanceAnchor(usd: 10, at: DateTime.utc(2026)),
        lastSnapshot: UsageSnapshot(
          usedValue: 2,
          balanceValue: 8,
          limitValue: 10,
          unit: UsageUnit.usd,
          updatedAt: DateTime.utc(2026),
        ),
      ),
    ];
    await tester.pumpWidget(
      _wrap(CreditHero(profiles: profiles, currency: currency)),
    );
    // 5 + 8 = 13 USD → RM52.00
    expect(find.text('52.00'), findsOneWidget);
    expect(find.text('MYR'), findsOneWidget);
    expect(find.textContaining('left'), findsWidgets);
    expect(find.text('2'), findsWidgets); // 2 providers / 2 healthy
  });

  testWidgets('Hero shows no fake numbers when empty', (tester) async {
    await tester.pumpWidget(
      _wrap(const CreditHero(profiles: [], currency: currency)),
    );
    expect(find.text('—'), findsWidgets);
    expect(
      find.text('Add a provider to see remaining credit.'),
      findsOneWidget,
    );
  });

  testWidgets('TickedMeter with null value renders empty, not indeterminate', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const TickedMeter(value: null, color: AppTheme.accent)),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(TickedMeter), findsOneWidget);
  });
}
