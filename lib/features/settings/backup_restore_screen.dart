import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/currency/currency_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/api_profile_model.dart';
import '../../data/storage/profile_database.dart';
import '../../services/notification_service.dart';
import '../update/update_settings_tile.dart';
import '../update/update_sheet.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key, this.embedded = false});

  /// When hosted inside [AppShell], render only the content.
  final bool embedded;

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final interval = ref.watch(syncIntervalProvider);
    final currency = ref.watch(currencyProvider).value;
    final version = ref.watch(appVersionProvider).valueOrNull;
    final update = ref.watch(appUpdateProvider).valueOrNull;
    final content = ListView(
      padding: EdgeInsets.fromLTRB(0, widget.embedded ? 8 : 16, 0, 16),
      children: [
        const _SectionHeader(title: 'Currency'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.payments_outlined,
                  color: AppTheme.accent,
                ),
                title: const Text('Display currency'),
                subtitle: const Text(
                  'Provider amounts are in USD and converted for display.',
                ),
                trailing: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'MYR', label: Text('MYR')),
                    ButtonSegment(value: 'USD', label: Text('USD')),
                  ],
                  selected: {currency?.code ?? 'MYR'},
                  onSelectionChanged: (value) =>
                      ref.read(currencyProvider.notifier).setCode(value.first),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.currency_exchange,
                  color: AppTheme.accent,
                ),
                title: Text(
                  '1 USD = RM${(currency?.usdToMyr ?? 0).toStringAsFixed(4)}',
                ),
                subtitle: Text(
                  currency == null
                      ? 'Loading\u2026'
                      : currency.manualRate
                      ? 'Manual rate \u00b7 tap to edit'
                      : currency.rateUpdatedAt == null
                      ? 'Default rate \u00b7 refreshing automatically'
                      : 'Auto (open.er-api.com) \u00b7 updated '
                            '${currency.rateUpdatedAt!.toLocal().toString().substring(0, 16)}',
                ),
                trailing: IconButton(
                  tooltip: 'Refresh rate',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _run(
                    () => ref.read(currencyProvider.notifier).refreshRate(),
                    'Exchange rate refreshed',
                  ),
                ),
                onTap: () => _editRate(currency),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(title: 'Background & alerts'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.sync_rounded, color: AppTheme.accent),
                title: const Text('Background sync'),
                subtitle: const Text(
                  'Checks all enabled endpoints. Android may defer work to save battery.',
                ),
                trailing: DropdownButton<int>(
                  value: interval.value ?? 30,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 min')),
                    DropdownMenuItem(value: 60, child: Text('60 min')),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => _run(
                          () => ref
                              .read(syncIntervalProvider.notifier)
                              .setMinutes(value ?? 30),
                          'Background sync scheduled',
                        ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.notifications_active_outlined,
                  color: AppTheme.accent,
                ),
                title: const Text('Quota notifications'),
                subtitle: const Text(
                  'Alerts at 80%, 95%, and when exhausted quota becomes available.',
                ),
                trailing: TextButton(
                  onPressed: () => _run(
                    () => NotificationService.instance.initialize(
                      requestPermission: true,
                    ),
                    'Notification permission requested',
                  ),
                  child: const Text('Allow'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(title: 'Local data'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.upload_file_outlined,
                  color: AppTheme.secondary,
                ),
                title: const Text('Export backup'),
                subtitle: const Text(
                  'Profiles, mappings and settings. API keys excluded.',
                ),
                onTap: _busy ? null : _exportBackup,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.restore_rounded,
                  color: AppTheme.secondary,
                ),
                title: const Text('Restore backup'),
                subtitle: const Text(
                  'Replaces current profiles. Re-enter API keys after restoring.',
                ),
                onTap: _busy ? null : _restoreBackup,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(title: 'App'),
        Card(
          child: UpdateSettingsTile(
            state: update,
            onCheck: () => ref.read(appUpdateProvider.notifier).checkNow(),
            onUpdate: () {
              final release = update?.latest;
              if (release != null) showUpdateSheet(context, ref, release);
            },
          ),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(title: 'Privacy'),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.shield_outlined, color: AppTheme.accent),
                    SizedBox(width: 8),
                    Text(
                      'Zero-backend architecture',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                Text(
                  'CREDITWATCH has no server and no analytics. Requests go directly from this device to the provider URL you configure. Profiles and history are stored locally in SQLite; API keys use Android Keystore-backed encrypted storage. The only other requests are a version check to api.github.com and the APK download from GitHub when you update; no profile data or keys are sent.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    height: 1.5,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'CREDITWATCH${version == null ? '' : ' $version'} · Android 8.0+\nWeb subscription presets are manual rolling timers, not official subscription API clients.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 11,
            height: 1.5,
          ),
        ),
      ],
    );
    return widget.embedded
        ? content
        : Scaffold(
            appBar: AppBar(title: const Text('Backup & Settings')),
            body: content,
          );
  }

  Future<void> _exportBackup() => _run(() async {
    final profiles = await ProfileDatabase.instance.getProfiles();
    final interval = await ProfileDatabase.instance.getSetting(
      SyncInterval.settingKey,
    );
    final backup = {
      'format': 'ai-pulse-backup',
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'settings': {'syncIntervalMinutes': int.tryParse(interval ?? '') ?? 30},
      'profiles': profiles.map((profile) => profile.toJson()).toList(),
    };
    final directory = await getTemporaryDirectory();
    final file = File(p.join(directory.path, 'creditwatch-backup.json'));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(backup),
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'CREDITWATCH backup',
        text: 'CREDITWATCH profiles backup (API keys not included).',
      ),
    );
  }, 'Backup ready to share');

  Future<void> _restoreBackup() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose CREDITWATCH backup',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty || !mounted) return;
    try {
      final content = utf8.decode(await files.first.readAsBytes());
      final json = jsonDecode(content) as Map<String, dynamic>;
      if (json['format'] != 'ai-pulse-backup' || json['version'] != 1) {
        throw const FormatException('Unsupported backup format or version.');
      }
      final rawProfiles = json['profiles'] as List<dynamic>?;
      if (rawProfiles == null) {
        throw const FormatException('Backup has no profiles.');
      }
      final profiles = rawProfiles
          .map(
            (item) => ApiProviderProfile.fromJson(
              (item as Map).cast<String, dynamic>(),
            ),
          )
          .toList();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace local profiles?'),
          content: Text(
            'Restore ${profiles.length} profiles and replace the current configuration? Existing API keys are not overwritten; keys missing on this device must be entered again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await _run(() async {
        await ProfileDatabase.instance.replaceAllProfiles(profiles);
        final settings = json['settings'] as Map<String, dynamic>?;
        final minutes = settings?['syncIntervalMinutes'] == 60 ? 60 : 30;
        await ref.read(syncIntervalProvider.notifier).setMinutes(minutes);
        ref.invalidate(profilesProvider);
      }, 'Backup restored');
    } catch (error) {
      if (mounted) _message('Could not restore backup: $error');
    }
  }

  Future<void> _editRate(CurrencySettings? currency) async {
    final controller = TextEditingController(
      text: currency?.manualRate == true
          ? currency!.usdToMyr.toStringAsFixed(4)
          : '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('USD \u2192 MYR rate'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'RM per 1 USD',
            hintText: 'e.g. 4.05',
            helperText: 'Leave empty to use the automatic daily rate.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    final rate = double.tryParse(result.trim().replaceAll(',', '.'));
    if (result.trim().isNotEmpty && (rate == null || rate <= 0)) {
      _message('Enter a positive number, e.g. 4.05');
      return;
    }
    await _run(
      () => ref.read(currencyProvider.notifier).setManualRate(rate),
      rate == null ? 'Using automatic rate' : 'Manual rate saved',
    );
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _message(success);
    } catch (error) {
      if (mounted) _message('Action failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      title.toUpperCase(),
      style: const TextStyle(
        color: AppTheme.muted,
        fontSize: 11,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
