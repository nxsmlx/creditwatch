import 'package:flutter/material.dart';

import '../../../core/currency/currency_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pulse_panel.dart';
import '../../../data/models/api_profile_model.dart';

/// Headline: total remaining credit across balance-type providers, plus a
/// stat strip. All numbers come from real snapshots; nothing is fabricated.
class CreditHero extends StatelessWidget {
  const CreditHero({super.key, required this.profiles, required this.currency});

  final List<ApiProviderProfile> profiles;
  final CurrencySettings currency;

  @override
  Widget build(BuildContext context) {
    final tracked = profiles.where((p) {
      final s = p.lastSnapshot;
      return p.enabled &&
          s.status != SnapshotStatus.error &&
          s.unit == UsageUnit.usd &&
          (s.balanceValue != null || s.limitValue != null);
    }).toList();

    // Remaining = balance if reported, otherwise limit - used (budget mode).
    double? remainingOf(ApiProviderProfile p) {
      final s = p.lastSnapshot;
      if (s.balanceValue != null) return s.balanceValue;
      if (s.limitValue != null && s.usedValue != null) {
        return (s.limitValue! - s.usedValue!).clamp(0, s.limitValue!);
      }
      return null;
    }

    var remaining = 0.0;
    var capacity = 0.0;
    var hasCapacity = false;
    for (final p in tracked) {
      final left = remainingOf(p);
      if (left == null) continue;
      remaining += left;
      final s = p.lastSnapshot;
      final cap =
          s.limitValue ??
          (s.balanceValue != null && s.usedValue != null
              ? s.balanceValue! + s.usedValue!
              : null);
      if (cap != null && cap > 0) {
        capacity += cap;
        hasCapacity = true;
      }
    }
    final usedFraction = hasCapacity && capacity > 0
        ? ((capacity - remaining) / capacity).clamp(0.0, 1.0)
        : null;
    final color = AppTheme.remainingColor(
      usedFraction == null ? null : 1 - usedFraction,
    );
    final errors = profiles
        .where((p) => p.lastSnapshot.status == SnapshotStatus.error)
        .length;
    final nearestReset = profiles
        .map((p) => p.lastSnapshot.nextResetAt)
        .whereType<DateTime>()
        .where((d) => d.isAfter(DateTime.now().toUtc()))
        .fold<DateTime?>(
          null,
          (best, d) => best == null || d.isBefore(best) ? d : best,
        );

    return PulsePanel(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelHeading(
            'Credit balance',
            trailing: '${tracked.length} of ${profiles.length} tracked',
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  tracked.isEmpty
                      ? '—'
                      : currency
                            .format(remaining)
                            .replaceAll(RegExp(r'^(RM|\$)'), ''),
                  style: TextStyle(
                    fontSize: 46,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.5,
                    height: 1,
                    color: tracked.isEmpty ? AppTheme.muted : AppTheme.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                currency.isMyr ? 'MYR' : 'USD',
                style: const TextStyle(
                  fontSize: 12,
                  letterSpacing: .18,
                  color: AppTheme.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tracked.isEmpty
                ? 'Add a provider to see remaining credit.'
                : usedFraction == null
                ? 'Set a budget (Total Limit) to track depletion.'
                : '${((usedFraction) * 100).toStringAsFixed(1)}% consumed '
                      '· ${currency.format(remaining)} left',
            style: const TextStyle(fontSize: 10.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 16),
          TickedMeter(value: usedFraction, color: color),
          const SizedBox(height: 7),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _legend(
                'Left ${tracked.isEmpty ? '—' : currency.format(remaining)}',
              ),
              _legend('Cap ${hasCapacity ? currency.format(capacity) : '—'}'),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  label: 'Providers',
                  value: '${profiles.length}',
                  detail: errors == 0 ? 'all ok' : '$errors error',
                  detailColor: errors == 0 ? AppTheme.accent : AppTheme.danger,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Stat(
                  label: 'Healthy',
                  value:
                      '${profiles.where((p) => p.lastSnapshot.status == SnapshotStatus.healthy).length}',
                  detail: errors == 0 ? 'online' : 'degraded',
                  detailColor: AppTheme.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Stat(
                  label: 'Next reset',
                  value: nearestReset == null
                      ? '—'
                      : _shortCountdown(nearestReset),
                  detail: nearestReset == null ? 'not set' : 'soonest',
                  detailColor: AppTheme.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(String text) => Text(
    text,
    style: const TextStyle(fontSize: 9, letterSpacing: .1, color: AppTheme.dim),
  );

  static String _shortCountdown(DateTime reset) {
    final d = reset.difference(DateTime.now().toUtc());
    if (d.isNegative) return 'due';
    if (d.inDays > 0) return '${d.inDays}d';
    if (d.inHours > 0) return '${d.inHours}h';
    return '${d.inMinutes}m';
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.detail,
    required this.detailColor,
  });

  final String label;
  final String value;
  final String detail;
  final Color detailColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 11, 10, 10),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      border: Border.all(color: AppTheme.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 8,
            letterSpacing: .14,
            color: AppTheme.dim,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text(detail, style: TextStyle(fontSize: 9, color: detailColor)),
      ],
    ),
  );
}
