import 'dart:convert';

import 'package:home_widget/home_widget.dart';

import '../core/currency/currency_service.dart';
import '../data/models/api_profile_model.dart';

class HomeWidgetService {
  const HomeWidgetService();

  static const dataKey = 'ai_pulse_profiles';
  static const updatedKey = 'ai_pulse_updated';

  Future<void> update(List<ApiProviderProfile> profiles) async {
    final currency = await const CurrencyService().load();
    final summary = profiles.where((profile) => profile.enabled).take(4).map((
      profile,
    ) {
      final snapshot = profile.lastSnapshot;
      final ratio = snapshot.usageRatio;
      return {
        'name': profile.name,
        'ratio': ratio,
        'metric': _metric(snapshot, currency),
        'status': snapshot.status.name,
        'resetAt': snapshot.nextResetAt?.toUtc().toIso8601String(),
      };
    }).toList();
    await HomeWidget.saveWidgetData<String>(dataKey, jsonEncode(summary));
    await HomeWidget.saveWidgetData<String>(
      updatedKey,
      DateTime.now().toUtc().toIso8601String(),
    );
    await HomeWidget.updateWidget(
      qualifiedAndroidName: 'com.aipulse.ai_pulse.PulseWidgetProvider',
    );
  }

  String _metric(UsageSnapshot snapshot, CurrencySettings currency) {
    final money = snapshot.unit == UsageUnit.usd;
    String fmt(double v) => money ? currency.format(v) : v.toStringAsFixed(0);
    if (snapshot.usedValue != null) {
      final limit = snapshot.limitValue == null
          ? '—'
          : fmt(snapshot.limitValue!);
      return '${fmt(snapshot.usedValue!)} / $limit';
    }
    if (snapshot.balanceValue != null) {
      return 'Balance ${fmt(snapshot.balanceValue!)}';
    }
    return snapshot.status == SnapshotStatus.error ? 'Sync error' : 'No data';
  }
}
