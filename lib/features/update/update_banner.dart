import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pulse_panel.dart';
import '../../services/update_service.dart';
import 'update_sheet.dart';

/// Overview banner shown above CreditHero when a newer release is available
/// and the user has not dismissed it.
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appUpdateProvider).valueOrNull;
    final release = state?.latest;
    if (state == null || release == null || !state.showBanner) {
      return const SizedBox.shrink();
    }
    return UpdateBannerView(
      release: release,
      onLater: () => ref.read(appUpdateProvider.notifier).dismiss(),
      onUpdate: () => showUpdateSheet(context, ref, release),
    );
  }
}

class UpdateBannerView extends StatelessWidget {
  const UpdateBannerView({
    super.key,
    required this.release,
    required this.onLater,
    required this.onUpdate,
  });

  final ReleaseInfo release;
  final VoidCallback onLater;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) => PulsePanel(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.system_update_alt_rounded,
              color: AppTheme.accent,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Update available · ${release.displayTag}',
                style: const TextStyle(
                  fontFamily: AppTheme.mono,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: AppTheme.text,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: onLater,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: AppTheme.muted,
              ),
              child: const Text('Later'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: onUpdate,
              style: FilledButton.styleFrom(
                minimumSize: const Size(44, 44),
                backgroundColor: AppTheme.accent,
                foregroundColor: AppTheme.background,
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              child: const Text('Update'),
            ),
          ],
        ),
      ],
    ),
  );
}
