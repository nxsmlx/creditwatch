import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../services/update_service.dart';

/// Strips simple markdown (`##` headings, `**` / `__` emphasis) from release
/// notes for plain-text display.
String stripReleaseNotes(String markdown) => markdown
    .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
    .replaceAll('**', '')
    .replaceAll('__', '')
    .trim();

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

Future<void> showUpdateSheet(
  BuildContext context,
  WidgetRef ref,
  ReleaseInfo release,
) {
  final service = ref.read(updateServiceProvider);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => UpdateSheet(
      release: release,
      service: service,
      onClose: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

enum UpdatePhase {
  idle,
  downloading,
  verifying,
  installerOpened,
  needsPermission,
  error,
}

class UpdateSheet extends StatefulWidget {
  const UpdateSheet({
    super.key,
    required this.release,
    required this.service,
    required this.onClose,
  });

  final ReleaseInfo release;
  final UpdateService service;
  final VoidCallback onClose;

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  UpdatePhase _phase = UpdatePhase.idle;
  double _progress = 0;
  int _received = 0;
  int _total = 0;
  File? _downloaded;
  CancelToken? _cancelToken;
  String? _error;

  String _metaLine() {
    final parts = <String>[];
    final size = widget.release.apkSize;
    if (size != null && size > 0) parts.add(formatBytes(size));
    final published = widget.release.publishedAt;
    if (published != null) {
      parts.add('Published ${DateFormat('d MMM yyyy').format(published.toLocal())}');
    }
    return parts.isEmpty ? 'GitHub Releases' : parts.join(' · ');
  }

  Future<void> _startDownload() async {
    final token = CancelToken();
    setState(() {
      _phase = UpdatePhase.downloading;
      _progress = 0;
      _received = 0;
      _total = widget.release.apkSize ?? 0;
      _error = null;
      _downloaded = null;
      _cancelToken = token;
    });
    try {
      final file = await widget.service.download(
        widget.release,
        cancelToken: token,
        onVerifying: () {
          if (mounted) setState(() => _phase = UpdatePhase.verifying);
        },
        onProgress: (progress, received, total) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      _downloaded = file;
      await _openInstaller();
    } catch (error) {
      if (!mounted) return;
      if (error is DioException && error.type == DioExceptionType.cancel) {
        setState(() => _phase = UpdatePhase.idle);
        return;
      }
      setState(() {
        _phase = UpdatePhase.error;
        _error = error is UpdateException ? error.message : error.toString();
      });
    } finally {
      if (identical(_cancelToken, token)) _cancelToken = null;
    }
  }

  void _cancel() {
    _cancelToken?.cancel('Canceled');
  }

  Future<void> _openInstaller() async {
    final file = _downloaded;
    if (file == null) return;
    try {
      final status = await widget.service.install(file);
      if (!mounted) return;
      setState(() {
        _phase = status == InstallStatus.started
            ? UpdatePhase.installerOpened
            : UpdatePhase.needsPermission;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = UpdatePhase.error;
        _error = error is UpdateException ? error.message : error.toString();
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel('Disposed');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = stripReleaseNotes(widget.release.notes);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.borderHot,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Update ${widget.release.displayTag}',
              style: const TextStyle(
                fontFamily: AppTheme.display,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _metaLine(),
              style: const TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Text(
                  notes.isEmpty ? 'No release notes.' : notes,
                  style: const TextStyle(
                    color: AppTheme.text,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            _statusSection(),
          ],
        ),
      ),
    );
  }

  Widget _statusSection() {
    switch (_phase) {
      case UpdatePhase.idle:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: _startDownload,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: AppTheme.accent,
                foregroundColor: AppTheme.background,
              ),
              icon: const Icon(Icons.download_rounded),
              label: const Text(
                'Update now',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: widget.onClose,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                foregroundColor: AppTheme.muted,
              ),
              child: const Text('Not now'),
            ),
          ],
        );
      case UpdatePhase.downloading:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(
              value: _progress > 0 ? _progress : null,
              color: AppTheme.accent,
              backgroundColor: AppTheme.border,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Downloading… ${(_progress * 100).round()}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Text(
                  '${formatBytes(_received)} / ${formatBytes(_total)}',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _cancel,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Cancel'),
            ),
          ],
        );
      case UpdatePhase.verifying:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: const [
            LinearProgressIndicator(
              color: AppTheme.accent,
              backgroundColor: AppTheme.border,
            ),
            SizedBox(height: 10),
            Text('Verifying…', style: TextStyle(fontSize: 12)),
          ],
        );
      case UpdatePhase.installerOpened:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Android will ask you to confirm the install. Tap Install in the system dialog.',
              style: TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _openInstaller,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Install again'),
            ),
            TextButton(
              onPressed: widget.onClose,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Done'),
            ),
          ],
        );
      case UpdatePhase.needsPermission:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Allow "Install unknown apps" for CREDITWATCH in the screen that just opened, then tap Install again.',
              style: TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _openInstaller,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Install'),
            ),
          ],
        );
      case UpdatePhase.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _error ?? 'Update failed.',
              style: const TextStyle(color: AppTheme.danger, fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _startDownload,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Retry'),
            ),
            TextButton(
              onPressed: widget.onClose,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Close'),
            ),
          ],
        );
    }
  }
}
