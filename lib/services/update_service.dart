import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/network/dio_client.dart';
import '../data/storage/profile_database.dart';

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum InstallStatus { started, needsPermission }

/// A version like `1.2.3`, `1.2.3+7` or `1.2.3-beta`.
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(
    this.major,
    this.minor,
    this.patch, {
    this.build,
    this.preRelease = '',
  });

  final int major;
  final int minor;
  final int patch;
  final int? build;
  final String preRelease;

  static final _pattern = RegExp(
    r'^[vV]?(\d+)(?:\.(\d+))?(?:\.(\d+))?'
    r'(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$',
  );

  static AppVersion? tryParse(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    final buildMeta = match.group(5);
    final buildDigits = buildMeta == null
        ? null
        : RegExp(r'^\d+').firstMatch(buildMeta)?.group(0);
    return AppVersion(
      int.parse(match.group(1)!),
      int.tryParse(match.group(2) ?? '') ?? 0,
      int.tryParse(match.group(3) ?? '') ?? 0,
      build: buildDigits == null ? null : int.tryParse(buildDigits),
      preRelease: match.group(4) ?? '',
    );
  }

  static AppVersion parse(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Not a version: $raw');
    }
    return parsed;
  }

  /// `major.minor.patch` without pre-release or build metadata.
  String get versionText => '$major.$minor.$patch';

  /// Tag-style label, e.g. `v1.2.3`.
  String get displayTag =>
      'v$versionText${preRelease.isEmpty ? '' : '-$preRelease'}';

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    // A pre-release sorts before the release with the same triple.
    if (preRelease.isEmpty && other.preRelease.isNotEmpty) return 1;
    if (preRelease.isNotEmpty && other.preRelease.isEmpty) return -1;
    if (preRelease.isNotEmpty && other.preRelease.isNotEmpty) {
      final pre = _comparePreRelease(preRelease, other.preRelease);
      if (pre != 0) return pre;
    }
    if (build != null && other.build != null) {
      return build!.compareTo(other.build!);
    }
    return 0;
  }

  static int _comparePreRelease(String a, String b) {
    final left = a.split('.');
    final right = b.split('.');
    final length = left.length < right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final x = left[i];
      final y = right[i];
      final xn = int.tryParse(x);
      final yn = int.tryParse(y);
      if (xn != null && yn != null) {
        if (xn != yn) return xn.compareTo(yn);
      } else if (xn != null) {
        return -1; // Numeric identifiers sort before alphanumeric ones.
      } else if (yn != null) {
        return 1;
      } else if (x != y) {
        return x.compareTo(y);
      }
    }
    return left.length.compareTo(right.length);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;
  bool operator <(AppVersion other) => compareTo(other) < 0;
  bool operator >=(AppVersion other) => compareTo(other) >= 0;
  bool operator <=(AppVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.build == build &&
      other.preRelease == preRelease;

  @override
  int get hashCode => Object.hash(major, minor, patch, build, preRelease);

  @override
  String toString() =>
      '$versionText${preRelease.isEmpty ? '' : '-$preRelease'}'
      '${build == null ? '' : '+$build'}';
}

/// A GitHub release that has an installable APK asset. Releases without an
/// `.apk` asset are treated as no update and parse to null.
class ReleaseInfo {
  const ReleaseInfo({
    required this.tag,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.apkUrl,
    this.publishedAt,
    this.apkName,
    this.apkSize,
    this.apkSha256,
    this.raw = const {},
  });

  final String tag;
  final AppVersion version;
  final String title;
  final String notes;
  final String htmlUrl;
  final DateTime? publishedAt;
  final String apkUrl;
  final String? apkName;
  final int? apkSize;
  final String? apkSha256;

  /// The original GitHub JSON, persisted for offline display.
  final Map<String, dynamic> raw;

  String get displayTag => tag.startsWith('v') ? tag : 'v$tag';

  static ReleaseInfo? fromGitHub(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String?)?.trim() ?? '';
    final version = tag.isEmpty ? null : AppVersion.tryParse(tag);
    if (version == null) return null;

    Map<String, dynamic>? apk;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is! Map) continue;
        final name = '${item['name'] ?? ''}';
        if (name.toLowerCase().endsWith('.apk')) {
          apk = item.cast<String, dynamic>();
          break;
        }
      }
    }
    final apkUrl = apk?['browser_download_url'] as String?;
    if (apk == null || apkUrl == null || apkUrl.isEmpty) return null;

    String? sha256;
    final digest = apk['digest'];
    if (digest is String && digest.toLowerCase().startsWith('sha256:')) {
      final value = digest.substring(7).trim().toLowerCase();
      if (value.isNotEmpty) sha256 = value;
    }
    final title = (json['name'] as String?)?.trim();
    return ReleaseInfo(
      tag: tag,
      version: version,
      title: title == null || title.isEmpty ? tag : title,
      notes: json['body'] as String? ?? '',
      htmlUrl: json['html_url'] as String? ?? '',
      publishedAt: DateTime.tryParse('${json['published_at'] ?? ''}')?.toUtc(),
      apkUrl: apkUrl,
      apkName: apk['name'] as String?,
      apkSize: (apk['size'] as num?)?.toInt(),
      apkSha256: sha256,
      raw: json,
    );
  }
}

class UpdateState {
  const UpdateState({
    required this.currentVersion,
    this.latest,
    this.dismissedTag,
    this.lastCheck,
    this.checking = false,
    this.error,
  });

  final AppVersion currentVersion;
  final ReleaseInfo? latest;
  final String? dismissedTag;
  final DateTime? lastCheck;
  final bool checking;
  final String? error;

  bool get hasUpdate =>
      latest != null && latest!.version.compareTo(currentVersion) > 0;
  bool get isDismissed => latest != null && dismissedTag == latest!.tag;
  bool get showBanner => hasUpdate && !isDismissed;

  UpdateState copyWith({
    ReleaseInfo? latest,
    bool clearLatest = false,
    String? dismissedTag,
    DateTime? lastCheck,
    bool? checking,
    String? error,
    bool clearError = false,
  }) => UpdateState(
    currentVersion: currentVersion,
    latest: clearLatest ? null : (latest ?? this.latest),
    dismissedTag: dismissedTag ?? this.dismissedTag,
    lastCheck: lastCheck ?? this.lastCheck,
    checking: checking ?? this.checking,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Whether the GitHub release check is due, based on the last check time.
class UpdateThrottle {
  const UpdateThrottle({this.interval = UpdateService.checkInterval});

  final Duration interval;

  bool isDue(DateTime? lastCheck, DateTime now) =>
      lastCheck == null || now.difference(lastCheck) >= interval;
}

abstract class UpdateSettingsStore {
  Future<String?> getSetting(String key);
  Future<void> setSetting(String key, String value);
  Future<void> removeSetting(String key);
}

class _DatabaseUpdateStore implements UpdateSettingsStore {
  const _DatabaseUpdateStore();

  @override
  Future<String?> getSetting(String key) =>
      ProfileDatabase.instance.getSetting(key);

  @override
  Future<void> setSetting(String key, String value) =>
      ProfileDatabase.instance.setSetting(key, value);

  @override
  Future<void> removeSetting(String key) =>
      ProfileDatabase.instance.removeSetting(key);
}

class UpdateService {
  UpdateService({
    Dio? dio,
    UpdateSettingsStore? store,
    Future<PackageInfo> Function()? packageInfo,
    Future<Directory> Function()? tempDirectory,
    DateTime Function()? clock,
    MethodChannel? channel,
    this.releaseUrl = releaseApiUrl,
    this.throttle = const UpdateThrottle(),
  }) : _dio = dio ?? Dio(),
       _store = store ?? const _DatabaseUpdateStore(),
       _packageInfo = packageInfo ?? PackageInfo.fromPlatform,
       _tempDirectory = tempDirectory ?? getTemporaryDirectory,
       _clock = clock ?? DateTime.now,
       _channel = channel ?? const MethodChannel(channelName);

  static final UpdateService instance = UpdateService();

  static const repo = 'nxsmlx/creditwatch';
  static const releaseApiUrl =
      'https://api.github.com/repos/$repo/releases/latest';
  static const userAgent = 'CREDITWATCH-Android';
  static const channelName = 'creditwatch/updater';

  static const lastCheckKey = 'update_last_check';
  static const latestJsonKey = 'update_latest_json';
  static const dismissedTagKey = 'update_dismissed_tag';
  static const checkInterval = Duration(hours: 6);

  final String releaseUrl;
  final UpdateThrottle throttle;
  final Dio _dio;
  final UpdateSettingsStore _store;
  final Future<PackageInfo> Function() _packageInfo;
  final Future<Directory> Function() _tempDirectory;
  final DateTime Function() _clock;
  final MethodChannel _channel;

  bool isCheckDue(DateTime? lastCheck) =>
      throttle.isDue(lastCheck, _clock().toUtc());

  Future<AppVersion> currentVersion() async {
    final info = await _packageInfo();
    final raw = info.buildNumber.trim().isEmpty
        ? info.version
        : '${info.version}+${info.buildNumber}';
    return AppVersion.parse(raw);
  }

  Future<ReleaseInfo?> fetchLatestRelease() async {
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        releaseUrl,
        options: Options(
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'User-Agent': userAgent,
          },
          responseType: ResponseType.json,
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
          validateStatus: (status) => status == 200 || status == 404,
        ),
      );
    } on DioException catch (error) {
      throw UpdateException(DioClient.readableError(error));
    }
    // 404 means no release has been published yet; that is not an error.
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw UpdateException('GitHub returned HTTP ${response.statusCode}.');
    }
    final data = response.data;
    final Map<String, dynamic> json;
    if (data is Map) {
      json = data.cast<String, dynamic>();
    } else if (data is String) {
      final decoded = jsonDecode(data);
      if (decoded is! Map) {
        throw const UpdateException('Unexpected release response from GitHub.');
      }
      json = decoded.cast<String, dynamic>();
    } else {
      throw const UpdateException('Unexpected release response from GitHub.');
    }
    return ReleaseInfo.fromGitHub(json);
  }

  Future<ReleaseInfo?> _cachedRelease() async {
    final raw = await _store.getSetting(latestJsonKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return ReleaseInfo.fromGitHub(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  Future<UpdateState> loadState() async {
    final current = await currentVersion();
    final lastRaw = await _store.getSetting(lastCheckKey);
    final dismissed = await _store.getSetting(dismissedTagKey);
    final latest = await _cachedRelease();
    return UpdateState(
      currentVersion: current,
      latest: latest,
      dismissedTag: dismissed == null || dismissed.isEmpty ? null : dismissed,
      lastCheck: lastRaw == null ? null : DateTime.tryParse(lastRaw)?.toUtc(),
    );
  }

  /// Checks GitHub Releases unless the 6 hour throttle applies (or [force]).
  /// Returns the latest release (null when no release is published yet).
  Future<ReleaseInfo?> check({bool force = false}) async {
    final now = _clock().toUtc();
    final lastRaw = await _store.getSetting(lastCheckKey);
    final lastCheck = lastRaw == null
        ? null
        : DateTime.tryParse(lastRaw)?.toUtc();
    if (!force && !throttle.isDue(lastCheck, now)) {
      return _cachedRelease();
    }
    final release = await fetchLatestRelease();
    await _store.setSetting(lastCheckKey, now.toIso8601String());
    if (release == null) {
      await _store.removeSetting(latestJsonKey);
    } else {
      await _store.setSetting(latestJsonKey, jsonEncode(release.raw));
    }
    return release;
  }

  Future<void> dismiss(String tag) => _store.setSetting(dismissedTagKey, tag);

  Directory _updatesDir(Directory temp) => Directory(p.join(temp.path, 'updates'));

  /// Deletes leftover downloads from an earlier run (called on app start and
  /// before each download).
  Future<void> cleanup() async {
    try {
      final dir = _updatesDir(await _tempDirectory());
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Downloads and verifies the release APK. [onVerifying] fires once the
  /// bytes are on disk and verification has started.
  Future<File> download(
    ReleaseInfo release, {
    void Function(double progress, int received, int total)? onProgress,
    CancelToken? cancelToken,
    void Function()? onVerifying,
  }) async {
    await cleanup();
    final dir = _updatesDir(await _tempDirectory());
    await dir.create(recursive: true);
    final finalFile = File(
      p.join(dir.path, 'creditwatch-${release.version}.apk'),
    );
    final partFile = File('${finalFile.path}.part');
    if (await partFile.exists()) await partFile.delete();

    try {
      await _dio.download(
        release.apkUrl,
        partFile.path,
        cancelToken: cancelToken,
        options: Options(
          headers: const {
            'User-Agent': userAgent,
            'Accept': 'application/octet-stream',
          },
        ),
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          final expected = total > 0 ? total : (release.apkSize ?? 0);
          if (expected > 0 && onProgress != null) {
            onProgress(
              (received / expected).clamp(0.0, 1.0).toDouble(),
              received,
              expected,
            );
          }
        },
      );
    } on DioException catch (error) {
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      if (error.type == DioExceptionType.cancel) rethrow;
      throw UpdateException(DioClient.readableError(error));
    }

    onVerifying?.call();
    await verifyDownloadedFile(
      partFile,
      expectedSize: release.apkSize,
      expectedSha256: release.apkSha256,
    );
    if (await finalFile.exists()) await finalFile.delete();
    return partFile.rename(finalFile.path);
  }

  /// Verifies size and SHA-256; deletes [file] and throws [UpdateException]
  /// on a mismatch.
  static Future<void> verifyDownloadedFile(
    File file, {
    int? expectedSize,
    String? expectedSha256,
  }) async {
    if (!await file.exists()) {
      throw const UpdateException('The downloaded update file is missing.');
    }
    final actualSize = await file.length();
    if (expectedSize != null && expectedSize > 0 && actualSize != expectedSize) {
      await file.delete();
      throw UpdateException(
        'Download incomplete: expected $expectedSize bytes, got $actualSize.',
      );
    }
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final digest = await sha256.bind(file.openRead()).first;
      if (digest.toString().toLowerCase() != expectedSha256.toLowerCase()) {
        await file.delete();
        throw const UpdateException(
          'Downloaded file failed SHA-256 verification. Please try again.',
        );
      }
    }
  }

  /// Asks Android to open the system installer for [file]. Returns
  /// [InstallStatus.needsPermission] when "Install unknown apps" is not
  /// granted yet (the native side opens the settings page).
  Future<InstallStatus> install(File file) async {
    if (!await file.exists()) {
      throw const UpdateException(
        'The downloaded update file is missing. Download it again.',
      );
    }
    try {
      final result = await _channel.invokeMethod<String>('install', {
        'path': file.path,
      });
      return switch (result) {
        'started' => InstallStatus.started,
        'needs_permission' => InstallStatus.needsPermission,
        _ => throw UpdateException('Unexpected installer response: $result'),
      };
    } on PlatformException catch (error) {
      throw UpdateException(
        error.message ?? 'Could not open the installer (${error.code}).',
      );
    } on MissingPluginException {
      throw const UpdateException(
        'The installer is not available on this device.',
      );
    }
  }
}
