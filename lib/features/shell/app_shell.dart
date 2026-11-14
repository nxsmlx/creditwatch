import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pulse_panel.dart';
import '../add_endpoint/add_endpoint_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../logs/audit_log_screen.dart';
import '../settings/backup_restore_screen.dart';

/// CREDITWATCH shell: terminal top bar + 4-tab bottom nav
/// (Overview / Logs / Add / Settings).
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  Timer? _clock;
  String _time = '';

  @override
  void initState() {
    super.initState();
    void tick() {
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      if (mounted) {
        setState(() => _time = '${two(now.hour)}:${two(now.minute)}');
      }
    }

    tick();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => tick());
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 62,
      titleSpacing: 18,
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F1D16), Color(0xFF0A120E)],
              ),
              border: Border.all(color: AppTheme.borderHot),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.shield_outlined,
              size: 18,
              color: AppTheme.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RichText(
                  text: const TextSpan(
                    style: TextStyle(
                      fontFamily: AppTheme.display,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .14,
                      color: AppTheme.text,
                    ),
                    children: [
                      TextSpan(text: 'CREDIT'),
                      TextSpan(
                        text: 'WATCH',
                        style: TextStyle(color: AppTheme.accent),
                      ),
                    ],
                  ),
                ),
                const Text(
                  'SPEND SENTINEL',
                  style: TextStyle(
                    fontSize: 8,
                    letterSpacing: .12,
                    color: AppTheme.dim,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Row(
            children: [
              const TerminalChip('Live', color: AppTheme.accent, dot: true),
              const SizedBox(width: 8),
              Text(
                _time,
                style: const TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      ],
    ),
    body: EngineeringGrid(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: switch (_tab) {
          1 => const SingleChildScrollView(child: AuditLogScreen()),
          3 => const BackupRestoreScreen(embedded: true),
          _ => const DashboardScreen(),
        },
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (index) {
        if (index == 2) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AddEndpointScreen()),
          );
          return;
        }
        setState(() => _tab = index);
      },
      backgroundColor: AppTheme.surface,
      indicatorColor: AppTheme.accent.withValues(alpha: .14),
      height: 62,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.grid_view_outlined, size: 20),
          selectedIcon: Icon(Icons.grid_view, color: AppTheme.accent),
          label: 'Overview',
        ),
        NavigationDestination(
          icon: Icon(Icons.terminal, size: 20),
          selectedIcon: Icon(Icons.terminal, color: AppTheme.accent),
          label: 'Logs',
        ),
        NavigationDestination(
          icon: Icon(Icons.add_circle_outline, size: 20),
          selectedIcon: Icon(Icons.add_circle, color: AppTheme.accent),
          label: 'Add',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined, size: 20),
          selectedIcon: Icon(Icons.settings, color: AppTheme.accent),
          label: 'Settings',
        ),
      ],
    ),
  );
}
