import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/currency/currency_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pulse_panel.dart';
import '../../data/models/api_profile_model.dart';
import '../add_endpoint/add_endpoint_screen.dart';
import '../update/update_banner.dart';
import 'widgets/credit_hero.dart';
import 'widgets/provider_usage_card.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final currency =
        ref.watch(currencyProvider).value ?? const CurrencySettings();
    return RefreshIndicator(
      color: AppTheme.accent,
      onRefresh: () => ref.read(profilesProvider.notifier).refreshAll(),
      child: profiles.when(
        loading: () => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 200),
            Center(child: CircularProgressIndicator()),
          ],
        ),
        error: (error, _) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(28),
          children: [
            const SizedBox(height: 120),
            _ErrorState(
              error: error,
              onRetry: () => ref.invalidate(profilesProvider),
            ),
          ],
        ),
        data: (items) {
          final hasValues = items.isNotEmpty;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              const UpdateBanner(),
              if (hasValues)
                CreditHero(profiles: items, currency: currency)
              else
                PulsePanel(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(24),
                  child: const _EmptyState(),
                ),
              if (hasValues)
                const Padding(
                  padding: EdgeInsets.only(top: 20, bottom: 4),
                  child: PanelHeading('Providers', trailing: 'tap to edit'),
                ),
              ...items.map(
                (profile) => ProviderUsageCard(
                  profile: profile,
                  onEdit: () => _openEditor(context, profile),
                  onDelete: () => _confirmDelete(context, ref, profile),
                  onStartWindow: () =>
                      ref.read(profilesProvider.notifier).startWindow(profile),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(64, 44),
                    foregroundColor: AppTheme.accent,
                  ),
                  onPressed: () => _openEditor(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('ADD ENDPOINT'),
                ),
              ),
              const SizedBox(height: 8),
            ],
          );
        },
      ),
    );
  }

  void _openEditor(BuildContext context, [ApiProviderProfile? profile]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddEndpointScreen(profile: profile),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ApiProviderProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete profile?'),
        content: Text(
          '“${profile.name}”, its history, and its securely stored API key will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(profilesProvider.notifier).remove(profile);
    }
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      Icon(Icons.monitor_heart_outlined, size: 64, color: AppTheme.accent),
      SizedBox(height: 16),
      Text(
        'All your quotas. One pulse.',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      SizedBox(height: 8),
      Text(
        'Monitor official APIs, custom gateways, free tiers and web subscription windows.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppTheme.muted),
      ),
    ],
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppTheme.danger, size: 48),
          const SizedBox(height: 16),
          Text('$error', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
