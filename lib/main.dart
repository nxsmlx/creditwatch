import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'data/storage/profile_database.dart';
import 'features/shell/app_shell.dart';
import 'services/background_sync_service.dart';
import 'services/notification_service.dart';
import 'services/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: AppTheme.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  await NotificationService.instance.initialize();
  await const BackgroundSyncService().initialize();
  final configured = await ProfileDatabase.instance.getSetting(
    'sync_interval_minutes',
  );
  await const BackgroundSyncService().schedule(
    int.tryParse(configured ?? '') == 60 ? 60 : 30,
  );
  await UpdateService.instance.cleanup();
  runApp(const ProviderScope(child: AiPulseApp()));
}

class AiPulseApp extends StatelessWidget {
  const AiPulseApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CREDITWATCH',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark,
    darkTheme: AppTheme.dark,
    themeMode: ThemeMode.dark,
    home: const AppShell(),
  );
}
