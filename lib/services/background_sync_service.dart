import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../app/providers.dart';
import '../data/repositories/usage_repository.dart';
import '../data/storage/profile_database.dart';
import 'home_widget_service.dart';
import 'notification_service.dart';

const backgroundSyncTask = 'aiPulsePeriodicSync';

/// Entry point must stay top-level and annotated so it survives release-tree
/// shaking. WorkManager runs it in a separate Flutter background isolate.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await NotificationService.instance.initialize();
      final repository = UsageRepository();
      final profiles = await repository.getProfiles();
      final refreshed = await repository.refreshAll(profiles);
      final byId = {for (final profile in profiles) profile.id: profile};
      for (final profile in refreshed) {
        await NotificationService.instance.evaluateThresholds(
          byId[profile.id] ?? profile,
          profile,
        );
      }
      await Profiles.recordSnapshots(refreshed);
      final latest = await ProfileDatabase.instance.getProfiles();
      await const HomeWidgetService().update(latest);
      return true;
    } catch (_) {
      // WorkManager will run the next periodic pass; avoid retry storms.
      return false;
    }
  });
}

class BackgroundSyncService {
  const BackgroundSyncService();

  Future<void> initialize() => Workmanager().initialize(callbackDispatcher);

  Future<void> schedule(int minutes) {
    final normalized = minutes == 60 ? 60 : 30;
    return Workmanager().registerPeriodicTask(
      backgroundSyncTask,
      backgroundSyncTask,
      frequency: Duration(minutes: normalized),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 15),
    );
  }

  Future<void> cancel() => Workmanager().cancelByUniqueName(backgroundSyncTask);
}
