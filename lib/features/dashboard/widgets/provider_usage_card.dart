import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../core/currency/currency_service.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pulse_panel.dart';
import '../../../data/models/api_profile_model.dart';

class ProviderUsageCard extends ConsumerStatefulWidget {
  const ProviderUsageCard({
    super.key,
    required this.profile,
    required this.onEdit,
    required this.onDelete,
    required this.onStartWindow,
  });

  final ApiProviderProfile profile;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onStartWindow;

  @override
  ConsumerState<ProviderUsageCard> createState() => _ProviderUsageCardState();
}

class _ProviderUsageCardState extends ConsumerState<ProviderUsageCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  static bool _balanceFirst(ApiProviderProfile p) =>
      p.balanceAnchor != null ||
      p.providerType == ProviderType.deepSeek ||
      (p.providerType == ProviderType.xai &&
          p.usageEndpoint.contains('/prepaid/balance'));

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final snapshot = profile.lastSnapshot;
    final ratio = snapshot.usageRatio;
    final error = snapshot.status == SnapshotStatus.error;
    final color = AppTheme.statusColor(ratio, error: error);
    return PulsePanel(
      onTap: widget.onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: .35),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              TerminalChip(profile.category.name, color: color),
              if (snapshot.latencyMs != null) ...[
                const SizedBox(width: 8),
                Text(
                  '${snapshot.latencyMs} ms',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
              // Plain InkWell+Icon instead of IconButton/PopupMenuButton:
              // this Flutter SDK overflows in Tooltip/PopupMenu theme lookup.
              Semantics(
                button: true,
                label: 'Profile actions',
                child: InkWell(
                  onTap: () => _showActions(context),
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.more_vert, size: 20),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _MetricText(
                  snapshot: snapshot,
                  estimated: profile.balanceAnchor != null,
                  balanceFirst: _balanceFirst(profile),
                  currency:
                      ref.watch(currencyProvider).value ??
                      const CurrencySettings(),
                ),
              ),
              Text(
                ratio == null
                    ? _statusLabel(snapshot.status)
                    : '${(ratio * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TickedMeter(
            // 0 instead of null: an indeterminate bar looks like usage.
            value: ratio?.clamp(0.0, 1.0) ?? 0,
            color: color,
            height: 9,
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 16,
                color: AppTheme.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _resetText(snapshot.nextResetAt),
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ),
              if (profile.providerType == ProviderType.webSession)
                TextButton.icon(
                  onPressed: widget.onStartWindow,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Start Window'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppTheme.accent,
                  ),
                ),
            ],
          ),
          if (snapshot.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              snapshot.errorMessage!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: error ? AppTheme.danger : AppTheme.muted,
                fontSize: 11,
              ),
            ),
          ],
          if (snapshot.updatedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                'Updated ${DateFormat.yMMMd().add_Hm().format(snapshot.updatedAt!.toLocal())}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final origin = box == null || overlay == null
        ? const Rect.fromLTWH(0, 0, 100, 100)
        : Rect.fromPoints(
            box.localToGlobal(
              box.size.topRight(Offset.zero),
              ancestor: overlay,
            ),
            box.localToGlobal(
              box.size.bottomRight(Offset.zero),
              ancestor: overlay,
            ),
          );
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        origin,
        Offset.zero & (overlay?.size ?? const Size(400, 800)),
      ),
      items: [
        const PopupMenuItem(value: 'edit', child: Text('Edit profile')),
        if (widget.profile.providerType == ProviderType.webSession)
          const PopupMenuItem(value: 'start', child: Text('Start new window')),
        const PopupMenuItem(
          value: 'delete',
          child: Text('Delete', style: TextStyle(color: AppTheme.danger)),
        ),
      ],
    );
    if (value == 'edit') widget.onEdit();
    if (value == 'delete') widget.onDelete();
    if (value == 'start') widget.onStartWindow();
  }

  String _resetText(DateTime? reset) {
    if (reset == null) {
      return widget.profile.resetConfig.mode == ResetMode.rollingWindow
          ? 'No active rolling window'
          : 'Reset time not available';
    }
    final remaining = reset.difference(DateTime.now().toUtc());
    if (remaining.isNegative) return 'Reset due — refresh to confirm';
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;
    final seconds = remaining.inSeconds % 60;
    final countdown = days > 0
        ? '${days}d ${hours.toString().padLeft(2, '0')}h ${minutes.toString().padLeft(2, '0')}m'
        : '${remaining.inHours.toString().padLeft(2, '0')}h ${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
    return 'Resets in $countdown';
  }

  String _statusLabel(SnapshotStatus status) => switch (status) {
    SnapshotStatus.healthy => 'HEALTHY',
    SnapshotStatus.warning => 'WARNING',
    SnapshotStatus.exhausted => 'EXHAUSTED',
    SnapshotStatus.error => 'ERROR',
  };
}

class _MetricText extends StatelessWidget {
  const _MetricText({
    required this.snapshot,
    required this.currency,
    this.estimated = false,
    this.balanceFirst = false,
  });

  final UsageSnapshot snapshot;
  final CurrencySettings currency;
  final bool estimated;

  /// Balance-style providers (DeepSeek, xAI credit, OpenAI estimate) show
  /// "Balance RM…" as the headline instead of "used / limit".
  final bool balanceFirst;

  @override
  Widget build(BuildContext context) {
    final isMoney = snapshot.unit == UsageUnit.usd;
    final number = NumberFormat('#,##0.##');
    String fmt(double value) =>
        isMoney ? currency.format(value) : number.format(value);
    final suffix = switch (snapshot.unit) {
      UsageUnit.usd => '',
      UsageUnit.credits => ' credits',
      UsageUnit.tokens => ' tokens',
      UsageUnit.messages => ' messages',
      UsageUnit.requests => ' requests',
    };
    final showBalance =
        snapshot.balanceValue != null &&
        (balanceFirst || snapshot.usedValue == null);
    final text = showBalance
        ? 'Balance ${fmt(snapshot.balanceValue!)}$suffix${estimated ? ' (est.)' : ''}'
        : snapshot.usedValue != null
        ? '${fmt(snapshot.usedValue!)} / '
              '${snapshot.limitValue == null ? '—' : fmt(snapshot.limitValue!)}$suffix'
        : snapshot.balanceValue != null
        ? 'Balance ${fmt(snapshot.balanceValue!)}$suffix'
        : snapshot.status == SnapshotStatus.error
        ? 'Connection failed'
        : 'No usage data yet';
    final showUsdHint =
        isMoney &&
        currency.isMyr &&
        (snapshot.usedValue != null || snapshot.balanceValue != null);
    final usdHint = showBalance
        ? '\$${snapshot.balanceValue!.toStringAsFixed(2)} USD'
              '${snapshot.usedValue != null ? ' \u00b7 spent ${fmt(snapshot.usedValue!)}' : ''}'
        : snapshot.usedValue != null
        ? '\$${snapshot.usedValue!.toStringAsFixed(2)} USD'
        : snapshot.balanceValue != null
        ? '\$${snapshot.balanceValue!.toStringAsFixed(2)} USD'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        if (showUsdHint)
          Text(
            '$usdHint · 1 USD = RM${currency.usdToMyr.toStringAsFixed(4)}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
      ],
    );
  }
}
