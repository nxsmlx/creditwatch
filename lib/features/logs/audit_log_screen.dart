import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pulse_panel.dart';
import '../../services/audit_log_service.dart';

/// Real sync events only. Empty until the first refresh happens.
class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  List<AuditEvent> _events = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    AuditLogService.instance.revision.addListener(_load);
  }

  @override
  void dispose() {
    AuditLogService.instance.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final events = await AuditLogService.instance.events();
    if (mounted) {
      setState(() {
        _events = events;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PulsePanel(
    margin: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: PanelHeading('Sync log', trailing: 'real events'),
            ),
            if (_events.isNotEmpty)
              IconButton(
                tooltip: 'Clear log',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () => AuditLogService.instance.clear(),
              ),
          ],
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_events.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No sync events yet. Pull down on Overview to refresh, or wait '
              'for the next background check (30–60 min).',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.7,
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 520),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _events.length,
              itemBuilder: (context, index) {
                final event = _events[index];
                final time = event.at.toLocal();
                final color = switch (event.level) {
                  AuditLevel.ok => AppTheme.accent,
                  AuditLevel.warn => AppTheme.warning,
                  AuditLevel.error => AppTheme.danger,
                  AuditLevel.info => AppTheme.muted,
                };
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${time.hour.toString().padLeft(2, '0')}:'
                        '${time.minute.toString().padLeft(2, '0')}:'
                        '${time.second.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.dim,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '›',
                        style: TextStyle(color: AppTheme.accent, fontSize: 11),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          event.message,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.5,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    ),
  );
}
