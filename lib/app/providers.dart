import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/currency/currency_service.dart';
import '../data/models/api_profile_model.dart';
import '../data/repositories/usage_repository.dart';
import '../data/storage/profile_database.dart';
import '../services/audit_log_service.dart';
import '../services/background_sync_service.dart';
import '../services/home_widget_service.dart';
import '../services/notification_service.dart';
import '../services/update_service.dart';

final usageRepositoryProvider = Provider<UsageRepository>(
  (ref) => UsageRepository(),
);

final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return 'v${info.version}+${info.buildNumber}';
});

final profilesProvider =
    AsyncNotifierProvider<Profiles, List<ApiProviderProfile>>(Profiles.new);

class Profiles extends AsyncNotifier<List<ApiProviderProfile>> {
  @override
  Future<List<ApiProviderProfile>> build() async {
    final profiles = await ref.read(usageRepositoryProvider).getProfiles();
    await const HomeWidgetService().update(profiles);
    return profiles;
  }

  /// Fills the Logs tab from the latest snapshots after every sync
  /// (foreground refresh and WorkManager), including errors.
  static Future<void> recordSnapshots(
    Iterable<ApiProviderProfile> profiles,
  ) async {
    for (final p in profiles) {
      final s = p.lastSnapshot;
      if (s.updatedAt == null) continue;
      final latency = s.latencyMs == null ? '' : ' · ${s.latencyMs}ms';
      if (s.status == SnapshotStatus.error) {
        await AuditLogService.instance.add(
          '${p.name} · sync failed$latency · '
          '${(s.errorMessage ?? 'unknown error').split('\n').first}',
          level: AuditLevel.error,
          at: s.updatedAt,
        );
      } else {
        final metric = formatSnapshotMetric(s);
        await AuditLogService.instance.add(
          '${p.name} · $metric$latency · ${s.status.name}',
          level: s.status == SnapshotStatus.exhausted
              ? AuditLevel.warn
              : AuditLevel.ok,
          at: s.updatedAt,
        );
      }
    }
  }

  /// Formats a snapshot metric in its own unit for the audit log.
  static String formatSnapshotMetric(UsageSnapshot s) {
    final value = s.balanceValue ?? s.usedValue;
    if (value == null) return 'no usage metric';
    final label = s.balanceValue != null ? 'balance' : 'used';
    return switch (s.unit) {
      UsageUnit.usd => '$label \$${value.toStringAsFixed(2)}',
      UsageUnit.credits => '$label ${NumberFormat('#,##0.##').format(value)} credits',
      UsageUnit.tokens => '$label ${NumberFormat('#,##0.##').format(value)} tokens',
      UsageUnit.messages =>
        '$label ${NumberFormat('#,##0.##').format(value)} messages',
      UsageUnit.requests =>
        '$label ${NumberFormat('#,##0.##').format(value)} requests',
    };
  }

  Future<void> refreshAll() async {
    final previous = state.value ?? await future;
    // Keep the current profiles visible while refreshing (pull-to-refresh
    // shows its own progress indicator).
    try {
      final refreshed = await ref
          .read(usageRepositoryProvider)
          .refreshAll(previous);
      final before = {for (final profile in previous) profile.id: profile};
      for (final profile in refreshed) {
        await NotificationService.instance.evaluateThresholds(
          before[profile.id] ?? profile,
          profile,
        );
      }
      await recordSnapshots(refreshed);
      final latest = await ref.read(usageRepositoryProvider).getProfiles();
      await const HomeWidgetService().update(latest);
      state = AsyncData(latest);
    } catch (error, stackTrace) {
      if (previous.isEmpty) {
        state = AsyncError(error, stackTrace);
      } else {
        await AuditLogService.instance.add(
          'Refresh failed · ${error.toString().split('\n').first}',
          level: AuditLevel.error,
        );
      }
    }
  }

  Future<void> save(ApiProviderProfile profile, {String? apiKey}) async {
    await ref
        .read(usageRepositoryProvider)
        .saveProfile(profile, apiKey: apiKey);
    final profiles = await ref.read(usageRepositoryProvider).getProfiles();
    await const HomeWidgetService().update(profiles);
    state = AsyncData(profiles);
  }

  Future<void> remove(ApiProviderProfile profile) async {
    await ref.read(usageRepositoryProvider).deleteProfile(profile);
    final profiles = await ref.read(usageRepositoryProvider).getProfiles();
    await const HomeWidgetService().update(profiles);
    state = AsyncData(profiles);
  }

  Future<void> startWindow(ApiProviderProfile profile) async {
    final updated = await ref
        .read(usageRepositoryProvider)
        .startWindow(profile);
    final profiles = await ref.read(usageRepositoryProvider).getProfiles();
    await const HomeWidgetService().update(profiles);
    state = AsyncData(profiles);
    await NotificationService.instance.evaluateThresholds(profile, updated);
  }
}

final syncIntervalProvider =
    AsyncNotifierProvider.autoDispose<SyncInterval, int>(SyncInterval.new);

class SyncInterval extends AutoDisposeAsyncNotifier<int> {
  static const settingKey = 'sync_interval_minutes';

  @override
  Future<int> build() async {
    final value = await ProfileDatabase.instance.getSetting(settingKey);
    return int.tryParse(value ?? '') == 60 ? 60 : 30;
  }

  Future<void> setMinutes(int minutes) async {
    final normalized = minutes == 60 ? 60 : 30;
    await ProfileDatabase.instance.setSetting(
      settingKey,
      normalized.toString(),
    );
    await const BackgroundSyncService().cancel();
    await const BackgroundSyncService().schedule(normalized);
    state = AsyncData(normalized);
  }
}

/// Display currency (MYR by default). Values are stored in USD and converted
/// only for display; the USD→MYR rate auto-refreshes every 12 hours.
final currencyProvider =
    AsyncNotifierProvider<CurrencyNotifier, CurrencySettings>(
      CurrencyNotifier.new,
    );

class CurrencyNotifier extends AsyncNotifier<CurrencySettings> {
  @override
  Future<CurrencySettings> build() async {
    final cached = await const CurrencyService().load();
    // Refresh in the background; don't block the dashboard on the network.
    Future(() async {
      final fresh = await const CurrencyService().refreshIfStale();
      state = AsyncData(fresh);
    });
    return cached;
  }

  Future<void> setCode(String code) async {
    await const CurrencyService().setCode(code);
    state = AsyncData(await const CurrencyService().load());
  }

  Future<void> setManualRate(double? rate) async {
    await const CurrencyService().setManualRate(rate);
    state = AsyncData(
      rate == null
          ? await const CurrencyService().refreshIfStale(force: true)
          : await const CurrencyService().load(),
    );
  }

  Future<void> refreshRate() async {
    state = AsyncData(
      await const CurrencyService().refreshIfStale(force: true),
    );
  }
}

/// In-app update state backed by GitHub Releases.
final updateServiceProvider = Provider<UpdateService>(
  (ref) => UpdateService.instance,
);

final appUpdateProvider = AsyncNotifierProvider<AppUpdate, UpdateState>(
  AppUpdate.new,
);

class AppUpdate extends AsyncNotifier<UpdateState> {
  static String describeError(Object error) {
    if (error is UpdateException) return error.message;
    return error.toString().replaceFirst(RegExp(r'^(Exception|Error): '), '');
  }

  @override
  Future<UpdateState> build() async {
    final service = ref.read(updateServiceProvider);
    final cached = await service.loadState();
    if (service.isCheckDue(cached.lastCheck)) {
      Future.microtask(_backgroundCheck);
    }
    return cached;
  }

  Future<void> _backgroundCheck() async {
    final service = ref.read(updateServiceProvider);
    final before = state.value;
    if (before == null) return;
    state = AsyncData(before.copyWith(checking: true, clearError: true));
    try {
      await service.check();
      state = AsyncData(await service.loadState());
    } catch (error) {
      state = AsyncData(
        before.copyWith(checking: false, error: describeError(error)),
      );
    }
  }

  Future<void> checkNow() async {
    final service = ref.read(updateServiceProvider);
    final previous = state.value ?? await service.loadState();
    state = AsyncData(previous.copyWith(checking: true, clearError: true));
    try {
      await service.check(force: true);
      state = AsyncData(await service.loadState());
    } catch (error) {
      state = AsyncData(
        previous.copyWith(checking: false, error: describeError(error)),
      );
    }
  }

  Future<void> dismiss() async {
    final current = state.value;
    final tag = current?.latest?.tag;
    if (current == null || tag == null) return;
    await ref.read(updateServiceProvider).dismiss(tag);
    state = AsyncData(current.copyWith(dismissedTag: tag));
  }
}
