import 'dart:io';

import 'package:ai_pulse/features/update/update_sheet.dart';
import 'package:ai_pulse/services/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppVersion', () {
    test('parses versions with and without a v prefix', () {
      final plain = AppVersion.parse('1.2.3');
      expect([plain.major, plain.minor, plain.patch], [1, 2, 3]);
      expect(plain.build, isNull);
      expect(plain.preRelease, isEmpty);

      final tagged = AppVersion.parse('v1.2.0+7');
      expect([tagged.major, tagged.minor, tagged.patch], [1, 2, 0]);
      expect(tagged.build, 7);
      expect(tagged.versionText, '1.2.0');
      expect(tagged.displayTag, 'v1.2.0');
    });

    test('parses pre-releases and build numbers together', () {
      final v = AppVersion.parse('v1.3.0-rc.2+14');
      expect([v.major, v.minor, v.patch], [1, 3, 0]);
      expect(v.preRelease, 'rc.2');
      expect(v.build, 14);
      expect(v.displayTag, 'v1.3.0-rc.2');
    });

    test('rejects non-versions', () {
      expect(AppVersion.tryParse('latest'), isNull);
      expect(AppVersion.tryParse(''), isNull);
      expect(() => AppVersion.parse('abc'), throwsFormatException);
    });

    test('compares major, minor and patch', () {
      expect(AppVersion.parse('1.2.10') > AppVersion.parse('1.2.9'), isTrue);
      expect(AppVersion.parse('v1.3.0') > AppVersion.parse('1.2.99'), isTrue);
      expect(AppVersion.parse('2.0.0') > AppVersion.parse('1.9.9'), isTrue);
      expect(AppVersion.parse('1.2.0') == AppVersion.parse('v1.2.0'), isTrue);
    });

    test('compares build numbers when the triple is equal', () {
      expect(AppVersion.parse('1.2.0+8') > AppVersion.parse('1.2.0+7'), isTrue);
      expect(
        AppVersion.parse('1.2.0+7').compareTo(AppVersion.parse('1.2.0')),
        0,
      );
      expect(AppVersion.parse('1.2.0+7') == AppVersion.parse('1.2.0'), isFalse);
    });

    test('a pre-release sorts before its release', () {
      final pre = AppVersion.parse('1.2.0-beta.1');
      final release = AppVersion.parse('1.2.0');
      expect(pre < release, isTrue);
      expect(release > pre, isTrue);
      expect(AppVersion.parse('1.2.0-beta.2') > pre, isTrue);
      expect(AppVersion.parse('1.2.0-alpha') < pre, isTrue);
      expect(AppVersion.parse('1.2.0-1') < AppVersion.parse('1.2.0-alpha'), isTrue);
    });
  });

  group('ReleaseInfo', () {
    Map<String, dynamic> releaseJson({bool withApk = true, String? digest}) => {
      'tag_name': 'v1.2.1',
      'name': 'CREDITWATCH 1.2.1',
      'body': '## Fixes\n- **Widget** refresh',
      'html_url': 'https://github.com/nxsmlx/creditwatch/releases/tag/v1.2.1',
      'published_at': '2026-12-20T10:00:00Z',
      'assets': [
        if (withApk)
          {
            'name': 'creditwatch-1.2.1.apk',
            'browser_download_url':
                'https://github.com/nxsmlx/creditwatch/releases/download/v1.2.1/creditwatch-1.2.1.apk',
            'size': 12345678,
            'digest': ?digest,
          },
        {
          'name': 'checksums.txt',
          'browser_download_url': 'https://example.com/checksums.txt',
          'size': 42,
        },
      ],
    };

    test('picks the APK asset and reads the sha256 digest', () {
      final digest = 'sha256:${'a' * 64}';
      final info = ReleaseInfo.fromGitHub(releaseJson(digest: digest))!;
      expect(info.tag, 'v1.2.1');
      expect(info.version, AppVersion.parse('1.2.1'));
      expect(info.title, 'CREDITWATCH 1.2.1');
      expect(info.notes, contains('Fixes'));
      expect(info.htmlUrl, contains('/releases/tag/v1.2.1'));
      expect(info.publishedAt, DateTime.utc(2026, 12, 20, 10));
      expect(info.apkName, 'creditwatch-1.2.1.apk');
      expect(info.apkUrl, endsWith('/creditwatch-1.2.1.apk'));
      expect(info.apkSize, 12345678);
      expect(info.apkSha256, 'a' * 64);
    });

    test('digest is null when the asset has none', () {
      final info = ReleaseInfo.fromGitHub(releaseJson())!;
      expect(info.apkSha256, isNull);
    });

    test('no APK asset gives null', () {
      expect(ReleaseInfo.fromGitHub(releaseJson(withApk: false)), isNull);
    });

    test('an invalid tag gives null', () {
      final json = releaseJson()..['tag_name'] = 'draft';
      expect(ReleaseInfo.fromGitHub(json), isNull);
    });
  });

  group('Update throttle', () {
    final now = DateTime.utc(2026, 12, 21, 12);

    test('due when never checked or interval elapsed', () {
      const throttle = UpdateThrottle();
      expect(throttle.isDue(null, now), isTrue);
      expect(throttle.isDue(now.subtract(const Duration(hours: 5, minutes: 59)), now), isFalse);
      expect(throttle.isDue(now.subtract(const Duration(hours: 6)), now), isTrue);
      expect(throttle.isDue(now.add(const Duration(minutes: 1)), now), isFalse);
    });

    test('service uses the injected clock', () {
      final service = UpdateService(clock: () => DateTime.utc(2026, 12, 21, 12));
      expect(service.isCheckDue(null), isTrue);
      expect(service.isCheckDue(DateTime.utc(2026, 12, 21, 9)), isFalse);
      expect(service.isCheckDue(DateTime.utc(2026, 12, 21, 5)), isTrue);
    });
  });

  group('UpdateState', () {
    final current = AppVersion.parse('1.2.0+7');
    final release = ReleaseInfo.fromGitHub({
      'tag_name': 'v1.2.1',
      'assets': [
        {
          'name': 'creditwatch-1.2.1.apk',
          'browser_download_url': 'https://example.com/a.apk',
          'size': 10,
        },
      ],
    });

    test('banner shows for a newer release unless dismissed', () {
      final state = UpdateState(currentVersion: current, latest: release);
      expect(state.hasUpdate, isTrue);
      expect(state.showBanner, isTrue);
      final dismissed = state.copyWith(dismissedTag: 'v1.2.1');
      expect(dismissed.hasUpdate, isTrue);
      expect(dismissed.isDismissed, isTrue);
      expect(dismissed.showBanner, isFalse);
    });

    test('same or older release is not an update', () {
      final same = UpdateState(
        currentVersion: AppVersion.parse('1.2.1'),
        latest: release,
      );
      expect(same.hasUpdate, isFalse);
      expect(same.showBanner, isFalse);
    });
  });

  group('Download verification', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('creditwatch_upd_test');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<File> writeFile(List<int> bytes) {
      final file = File('${dir.path}/update.apk.part');
      return file.writeAsBytes(bytes, flush: true);
    }

    test('accepts matching size and SHA-256', () async {
      final bytes = List<int>.generate(256, (i) => i % 251);
      final file = await writeFile(bytes);
      await UpdateService.verifyDownloadedFile(
        file,
        expectedSize: bytes.length,
        expectedSha256: sha256.convert(bytes).toString(),
      );
      expect(await file.exists(), isTrue);
    });

    test('rejects and deletes a SHA-256 mismatch', () async {
      final file = await writeFile([1, 2, 3, 4]);
      await expectLater(
        UpdateService.verifyDownloadedFile(
          file,
          expectedSize: 4,
          expectedSha256: '0' * 64,
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(await file.exists(), isFalse);
    });

    test('rejects and deletes a size mismatch', () async {
      final file = await writeFile([1, 2, 3, 4]);
      await expectLater(
        UpdateService.verifyDownloadedFile(file, expectedSize: 10),
        throwsA(isA<UpdateException>()),
      );
      expect(await file.exists(), isFalse);
    });

    test('missing file is an error', () async {
      await expectLater(
        UpdateService.verifyDownloadedFile(File('${dir.path}/missing.part')),
        throwsA(isA<UpdateException>()),
      );
    });
  });

  group('Sheet formatting', () {
    test('strips simple markdown from release notes', () {
      const input = '## Fixes\n- **Widget** shows __balance__\n### Notes\nDone';
      expect(
        stripReleaseNotes(input),
        'Fixes\n- Widget shows balance\nNotes\nDone',
      );
    });

    test('formats byte sizes', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '2 KB');
      expect(formatBytes(12 * 1024 * 1024), '12.0 MB');
    });
  });
}
