import 'dart:io';

import 'package:ai_pulse/app/providers.dart';
import 'package:ai_pulse/core/theme/app_theme.dart';
import 'package:ai_pulse/features/update/update_banner.dart';
import 'package:ai_pulse/features/update/update_settings_tile.dart';
import 'package:ai_pulse/features/update/update_sheet.dart';
import 'package:ai_pulse/services/update_service.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Same harness as redesign_widgets_test.dart: Flutter 3.47.9 overflows the
// stack with MaterialApp/Navigator in widget tests, so pump under
// Directionality + MediaQuery instead.
Widget _wrap(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(390, 844)),
        child: Localizations(
          locale: const Locale('en', 'US'),
          delegates: const [
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Theme(
              data: ThemeData.dark(),
              child: Material(child: SingleChildScrollView(child: child)),
            ),
          ),
        ),
      ),
    );

ReleaseInfo _release() => ReleaseInfo.fromGitHub({
  'tag_name': 'v1.2.1',
  'name': 'CREDITWATCH 1.2.1',
  'body': '## Fixes\n- **Widget** refresh\n- Small amounts',
  'html_url': 'https://github.com/nxsmlx/creditwatch/releases/tag/v1.2.1',
  'published_at': '2026-12-20T10:00:00Z',
  'assets': [
    {
      'name': 'creditwatch-1.2.1.apk',
      'browser_download_url': 'https://example.com/creditwatch-1.2.1.apk',
      'size': 12 * 1024 * 1024,
    },
  ],
})!;

UpdateState _state({
  bool checking = false,
  String? error,
  DateTime? lastCheck,
  String? dismissedTag,
  AppVersion? current,
}) => UpdateState(
  currentVersion: current ?? AppVersion.parse('1.2.0+7'),
  latest: _release(),
  dismissedTag: dismissedTag,
  lastCheck: lastCheck,
  checking: checking,
  error: error,
);

class _FakeAppUpdate extends AppUpdate {
  _FakeAppUpdate(this.initial);

  final UpdateState initial;

  @override
  Future<UpdateState> build() async => initial;
}

class _FakeUpdateService extends UpdateService {
  _FakeUpdateService({this.status = InstallStatus.started});

  final InstallStatus status;

  @override
  Future<File> download(
    ReleaseInfo release, {
    void Function(double progress, int received, int total)? onProgress,
    CancelToken? cancelToken,
    void Function()? onVerifying,
  }) async {
    onProgress?.call(1, 12 * 1024 * 1024, 12 * 1024 * 1024);
    onVerifying?.call();
    return File('${Directory.systemTemp.path}/creditwatch-fake.apk');
  }

  @override
  Future<InstallStatus> install(File file) async => status;
}

void main() {
  group('Overview update banner', () {
    testWidgets('shows version, Later and Update actions', (tester) async {
      var later = 0;
      var update = 0;
      await tester.pumpWidget(
        _wrap(
          UpdateBannerView(
            release: _release(),
            onLater: () => later++,
            onUpdate: () => update++,
          ),
        ),
      );
      expect(find.text('Update available · v1.2.1'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.tap(find.text('Update'));
      expect(later, 1);
      expect(update, 1);
    });

    testWidgets('provider banner is visible when an update is pending', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const UpdateBanner(),
          overrides: [appUpdateProvider.overrideWith(() => _FakeAppUpdate(_state()))],
        ),
      );
      await tester.pump();
      expect(find.text('Update available · v1.2.1'), findsOneWidget);
    });

    testWidgets('provider banner hides when dismissed or up to date', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const UpdateBanner(),
          overrides: [
            appUpdateProvider.overrideWith(
              () => _FakeAppUpdate(_state(dismissedTag: 'v1.2.1')),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(find.textContaining('Update available'), findsNothing);

      await tester.pumpWidget(
        _wrap(
          const UpdateBanner(),
          overrides: [
            appUpdateProvider.overrideWith(
              () => _FakeAppUpdate(
                _state(current: AppVersion.parse('1.2.1+8')),
              ),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(find.textContaining('Update available'), findsNothing);
    });
  });

  group('Settings update tile', () {
    testWidgets('shows version and Checking while a check runs', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          UpdateSettingsTile(
            state: _state(checking: true),
            onCheck: () {},
            onUpdate: () {},
          ),
        ),
      );
      expect(find.text('CREDITWATCH v1.2.0 (7)'), findsOneWidget);
      expect(find.text('Checking…'), findsNWidgets(2));
      final button = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Checking…'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('up to date state runs Check on tap', (tester) async {
      var checked = 0;
      await tester.pumpWidget(
        _wrap(
          UpdateSettingsTile(
            state: _state(
              current: AppVersion.parse('1.2.1+8'),
              lastCheck: DateTime.utc(2026, 12, 21, 6, 30),
            ),
            onCheck: () => checked++,
            onUpdate: () {},
          ),
        ),
      );
      expect(find.textContaining('Up to date · checked'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Check'));
      expect(checked, 1);
    });

    testWidgets('error state names the reason and allows retry', (
      tester,
    ) async {
      var checked = 0;
      await tester.pumpWidget(
        _wrap(
          UpdateSettingsTile(
            state: _state(
              error: 'No connection',
              current: AppVersion.parse('1.2.1+8'),
            ),
            onCheck: () => checked++,
            onUpdate: () {},
          ),
        ),
      );
      expect(find.text("Couldn't check: No connection"), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Check'));
      expect(checked, 1);
    });

    testWidgets('update available state shows Update button', (tester) async {
      var updates = 0;
      await tester.pumpWidget(
        _wrap(
          UpdateSettingsTile(
            state: _state(),
            onCheck: () {},
            onUpdate: () => updates++,
          ),
        ),
      );
      expect(find.text('v1.2.1 available'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Update'));
      expect(updates, 1);
    });
  });

  group('Update sheet', () {
    testWidgets('shows stripped notes, size and starts the installer', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          UpdateSheet(
            release: _release(),
            service: _FakeUpdateService(),
            onClose: () {},
          ),
        ),
      );
      expect(find.text('Update v1.2.1'), findsOneWidget);
      expect(find.textContaining('12.0 MB'), findsOneWidget);
      expect(find.textContaining('##'), findsNothing);
      expect(find.textContaining('**'), findsNothing);
      expect(find.text('Update now'), findsOneWidget);

      await tester.tap(find.text('Update now'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.textContaining('Android will ask you to confirm'),
        findsOneWidget,
      );
    });

    testWidgets('asks for install permission when it is missing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          UpdateSheet(
            release: _release(),
            service: _FakeUpdateService(status: InstallStatus.needsPermission),
            onClose: () {},
          ),
        ),
      );
      await tester.tap(find.text('Update now'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.textContaining('Install unknown apps'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Install'), findsOneWidget);
    });

    testWidgets('error state offers Retry', (tester) async {
      await tester.pumpWidget(
        _wrap(
          UpdateSheet(
            release: _release(),
            service: _FailingUpdateService(),
            onClose: () {},
          ),
        ),
      );
      await tester.tap(find.text('Update now'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.textContaining('failed SHA-256 verification'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    });
  });

  test('AppTheme thresholds follow UsageThresholds', () {
    expect(AppTheme.remainingColor(0.5), AppTheme.accent);
    expect(AppTheme.remainingColor(0.3), AppTheme.warning);
    expect(AppTheme.remainingColor(0.1), AppTheme.danger);
  });
}

class _FailingUpdateService extends UpdateService {
  @override
  Future<File> download(
    ReleaseInfo release, {
    void Function(double progress, int received, int total)? onProgress,
    CancelToken? cancelToken,
    void Function()? onVerifying,
  }) async {
    throw const UpdateException(
      'Downloaded file failed SHA-256 verification. Please try again.',
    );
  }
}
