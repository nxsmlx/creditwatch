import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../services/update_service.dart';

/// Settings tile: current version, update status and a Check/Update button.
class UpdateSettingsTile extends StatelessWidget {
  const UpdateSettingsTile({
    super.key,
    required this.state,
    required this.onCheck,
    required this.onUpdate,
  });

  final UpdateState? state;
  final VoidCallback onCheck;
  final VoidCallback onUpdate;

  static String checkedLabel(DateTime utc) =>
      DateFormat('d MMM, HH:mm').format(utc.toLocal());

  @override
  Widget build(BuildContext context) {
    final s = state;
    final current = s?.currentVersion;
    final checking = s?.checking ?? true;
    final title = current == null
        ? 'CREDITWATCH'
        : 'CREDITWATCH v${current.versionText}'
              '${current.build == null ? '' : ' (${current.build})'}';
    final String subtitle;
    if (checking) {
      subtitle = 'Checking…';
    } else if (s!.error != null) {
      subtitle = "Couldn't check: ${s.error}";
    } else if (s.hasUpdate) {
      subtitle = '${s.latest!.displayTag} available';
    } else if (s.lastCheck != null) {
      subtitle = 'Up to date · checked ${checkedLabel(s.lastCheck!)}';
    } else {
      subtitle = 'Up to date';
    }
    final hasUpdate = s?.hasUpdate ?? false;
    return ListTile(
      leading: const Icon(
        Icons.system_update_outlined,
        color: AppTheme.accent,
      ),
      title: Text(title),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: TextButton(
        onPressed: checking ? null : (hasUpdate ? onUpdate : onCheck),
        child: Text(checking ? 'Checking…' : hasUpdate ? 'Update' : 'Check'),
      ),
    );
  }
}
