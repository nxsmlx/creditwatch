import 'package:ai_pulse/app/providers.dart';
import 'package:ai_pulse/core/currency/currency_service.dart';
import 'package:ai_pulse/data/models/api_profile_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Small amounts', () {
    const usd = CurrencySettings(code: 'USD', usdToMyr: 4.0);
    const myr = CurrencySettings(code: 'MYR', usdToMyr: 4.0);

    test('non-zero values below 0.01 show up to 6 decimals', () {
      expect(usd.format(0.004), r'$0.004');
      expect(usd.format(0.000123), r'$0.000123');
      expect(usd.format(0.0095), r'$0.0095');
    });

    test('normal values keep two decimals and zero stays 0.00', () {
      expect(usd.format(0), r'$0.00');
      expect(usd.format(0.01), r'$0.01');
      expect(usd.format(13), r'$13.00');
      expect(myr.format(1.0864), 'RM4.35');
    });
  });

  group('Audit log metric units', () {
    test('formats each snapshot unit', () {
      expect(
        Profiles.formatSnapshotMetric(
          const UsageSnapshot(balanceValue: 2.5, unit: UsageUnit.usd),
        ),
        r'balance $2.50',
      );
      expect(
        Profiles.formatSnapshotMetric(
          const UsageSnapshot(usedValue: 12.5, unit: UsageUnit.credits),
        ),
        'used 12.5 credits',
      );
      expect(
        Profiles.formatSnapshotMetric(
          const UsageSnapshot(usedValue: 1500, unit: UsageUnit.tokens),
        ),
        'used 1,500 tokens',
      );
      expect(
        Profiles.formatSnapshotMetric(
          const UsageSnapshot(usedValue: 3, unit: UsageUnit.messages),
        ),
        'used 3 messages',
      );
      expect(
        Profiles.formatSnapshotMetric(
          const UsageSnapshot(balanceValue: 40, unit: UsageUnit.requests),
        ),
        'balance 40 requests',
      );
      expect(
        Profiles.formatSnapshotMetric(const UsageSnapshot()),
        'no usage metric',
      );
    });
  });

  group('Usage status bands', () {
    test('match UsageThresholds', () {
      const snap = UsageSnapshot();
      expect(snap.statusForRatio(ratio: 0.59), SnapshotStatus.healthy);
      expect(snap.statusForRatio(ratio: 0.60), SnapshotStatus.warning);
      expect(snap.statusForRatio(ratio: 0.94), SnapshotStatus.warning);
      expect(snap.statusForRatio(ratio: 0.95), SnapshotStatus.exhausted);
    });
  });

  test('balance-first rule lives on the profile', () {
    final deepSeek = ApiProviderProfile(
      id: 'a',
      name: 'DeepSeek',
      providerType: ProviderType.deepSeek,
    );
    final openAi = ApiProviderProfile(
      id: 'b',
      name: 'OpenAI',
      providerType: ProviderType.openaiOfficial,
    );
    final anchor = BalanceAnchor(usd: 10, at: DateTime.utc(2026));
    final estimated = ApiProviderProfile(
      id: 'c',
      name: 'OpenAI est',
      providerType: ProviderType.openaiOfficial,
      balanceAnchor: anchor,
    );
    expect(deepSeek.isBalanceFirst, isTrue);
    expect(openAi.isBalanceFirst, isFalse);
    expect(estimated.isBalanceFirst, isTrue);
  });
}
