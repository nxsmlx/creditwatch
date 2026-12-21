import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/config/usage_thresholds.dart';
import '../data/models/api_profile_model.dart';
import '../data/storage/profile_database.dart';

class NotificationService {
  NotificationService._();

  static final instance = NotificationService._();
  static const channelId = 'quota_alerts';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _plugin.initialize(settings: settings);
      const channel = AndroidNotificationChannel(
        channelId,
        'Quota alerts',
        description: '80% / 95% usage warnings and quota reset availability.',
        importance: Importance.high,
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
      _initialized = true;
    }
    if (requestPermission && Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
  }

  Future<void> evaluateThresholds(
    ApiProviderProfile before,
    ApiProviderProfile after,
  ) async {
    final snapshot = after.lastSnapshot;
    if (snapshot.status == SnapshotStatus.error) return;
    final ratio = snapshot.usageRatio;
    var warn80 = after.threshold80Notified;
    var warn95 = after.threshold95Notified;

    if (ratio != null) {
      if (ratio < UsageThresholds.alertRearm && (warn80 || warn95)) {
        // Rearm only after usage genuinely falls below the threshold band.
        warn80 = false;
        warn95 = false;
      } else if (ratio >= UsageThresholds.alertCritical && !warn95) {
        await _showQuota(
          after,
          'Quota almost exhausted',
          '${after.name}: ${(ratio * 100).toStringAsFixed(1)}% used '
              '(${UsageThresholds.alertCriticalLabel} threshold).',
        );
        warn80 = true;
        warn95 = true;
      } else if (ratio >= UsageThresholds.alertHigh && !warn80) {
        await _showQuota(
          after,
          'High quota usage',
          '${after.name}: ${(ratio * 100).toStringAsFixed(1)}% used '
              '(${UsageThresholds.alertHighLabel} threshold).',
        );
        warn80 = true;
      }
    }

    final wasExhausted = before.lastSnapshot.status == SnapshotStatus.exhausted;
    final nowAvailable =
        snapshot.status != SnapshotStatus.exhausted &&
        (snapshot.status == SnapshotStatus.healthy ||
            snapshot.status == SnapshotStatus.warning) &&
        (snapshot.balanceValue == null || snapshot.balanceValue! > 0);
    if (wasExhausted && nowAvailable) {
      await _showQuota(
        after,
        'Quota available again',
        '${after.name} has reset and is available again.',
      );
      warn80 = false;
      warn95 = false;
    }

    if (warn80 != after.threshold80Notified ||
        warn95 != after.threshold95Notified) {
      await ProfileDatabase.instance.saveProfile(
        after.copyWith(
          threshold80Notified: warn80,
          threshold95Notified: warn95,
        ),
      );
    }
  }

  Future<void> _showQuota(
    ApiProviderProfile profile,
    String title,
    String body,
  ) async {
    await initialize();
    await _plugin.show(
      id: profile.id.hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          'Quota alerts',
          channelDescription: 'Usage thresholds and quota reset alerts.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
      ),
      payload: profile.id,
    );
  }
}
