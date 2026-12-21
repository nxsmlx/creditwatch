import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:json_path/json_path.dart';

import '../../core/currency/currency_service.dart';
import '../../core/network/dio_client.dart';
import '../../core/network/header_parser.dart';
import '../../core/storage/secure_storage_service.dart';
import '../../core/units/value_scale.dart';
import '../models/api_profile_model.dart';
import '../storage/profile_database.dart';

class ConnectionTestResult {
  const ConnectionTestResult({
    required this.statusCode,
    required this.latencyMs,
    required this.rawBody,
    required this.json,
    required this.headers,
    this.detectedResetAt,
  });

  final int statusCode;
  final int latencyMs;
  final String rawBody;
  final Object? json;
  final Map<String, List<String>> headers;
  final DateTime? detectedResetAt;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  Map<String, String> get flattenedHeaders =>
      headers.map((key, values) => MapEntry(key, values.join(', ')));
}

class UsageRepository {
  UsageRepository({
    ProfileDatabase? database,
    SecureStorageService? secureStorage,
    DioClient? dioClient,
  }) : _database = database ?? ProfileDatabase.instance,
       _secureStorage = secureStorage ?? SecureStorageService(),
       _dioClient = dioClient ?? const DioClient();

  final ProfileDatabase _database;
  final SecureStorageService _secureStorage;
  final DioClient _dioClient;

  Future<List<ApiProviderProfile>> getProfiles() => _database.getProfiles();

  Future<void> saveProfile(
    ApiProviderProfile profile, {
    String? apiKey,
    bool clearStoredKey = false,
  }) async {
    await _database.saveProfile(profile);
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      await _secureStorage.saveApiKey(profile.id, apiKey);
    } else if (clearStoredKey) {
      await _secureStorage.deleteApiKey(profile.id);
    }
  }

  Future<void> deleteProfile(ApiProviderProfile profile) async {
    await _database.deleteProfile(profile.id);
    await _secureStorage.deleteApiKey(profile.id);
  }

  Future<ConnectionTestResult> testConnection(
    ApiProviderProfile profile, {
    String? apiKey,
  }) async {
    final key = apiKey?.trim().isNotEmpty == true
        ? apiKey
        : await _secureStorage.readApiKey(profile.id);
    profile = await resolveXaiTeamId(profile, key);
    final stopwatch = Stopwatch()..start();
    final dio = _dioClient.forProfile(profile, apiKey: key);
    final anchored = openAiAnchoredCosts(profile);
    if (anchored != null) {
      return _fetchOpenAiCostsSince(dio, anchored, stopwatch);
    }
    try {
      final response = await dio.request<dynamic>(
        profile.requestUrl,
        data: profile.method == HttpVerb.post
            ? _requestBody(profile.requestBody)
            : null,
        options: Options(method: profile.method.name.toUpperCase()),
      );
      stopwatch.stop();
      final json = _decodeResponse(response.data);
      final statusCode = response.statusCode ?? 0;
      final headers = response.headers.map;
      return ConnectionTestResult(
        statusCode: statusCode,
        latencyMs: stopwatch.elapsedMilliseconds,
        rawBody: _prettyBody(json, response.data),
        json: json,
        headers: headers,
        detectedResetAt: HeaderParser.resetFromHeaders(headers),
      );
    } on DioException catch (error) {
      stopwatch.stop();
      final response = error.response;
      if (response != null) {
        final json = _decodeResponse(response.data);
        return ConnectionTestResult(
          statusCode: response.statusCode ?? 0,
          latencyMs: stopwatch.elapsedMilliseconds,
          rawBody: _prettyBody(json, response.data),
          json: json,
          headers: response.headers.map,
          detectedResetAt: HeaderParser.resetFromHeaders(response.headers.map),
        );
      }
      throw Exception(DioClient.readableError(error));
    }
  }

  Future<ApiProviderProfile> refreshProfile(
    ApiProviderProfile profile, {
    bool recordHistory = true,
  }) async {
    if (profile.providerType == ProviderType.webSession) {
      return refreshWebSession(profile);
    }
    try {
      profile = await resolveXaiTeamId(
        profile,
        await _secureStorage.readApiKey(profile.id),
      );
      final result = await testConnection(profile);
      final exhausted = _isCreditExhausted(result);
      if (exhausted) {
        return await _saveSnapshot(
          profile,
          profile.lastSnapshot.copyWith(
            unit: _effectiveUnit(profile),
            balanceValue: 0,
            updatedAt: DateTime.now().toUtc(),
            latencyMs: result.latencyMs,
            status: SnapshotStatus.exhausted,
            errorMessage:
                'Provider reports credit exhausted. Top up, then '
                'update "Current balance".',
          ),
          recordHistory: recordHistory,
        );
      }
      if (!result.isSuccess) {
        return await _saveSnapshot(
          profile,
          UsageSnapshot(
            unit: profile.lastSnapshot.unit,
            updatedAt: DateTime.now().toUtc(),
            latencyMs: result.latencyMs,
            status: SnapshotStatus.error,
            errorMessage:
                'HTTP ${result.statusCode}. ${result.rawBody.length > 180 ? '${result.rawBody.substring(0, 180)}…' : result.rawBody}',
          ),
          recordHistory: recordHistory,
        );
      }
      if (profile.providerType == ProviderType.xai &&
          profile.usageEndpoint.contains('/v1/api-key')) {
        final json = result.json;
        final blocked =
            json is Map &&
            (json['api_key_blocked'] == true ||
                json['api_key_disabled'] == true ||
                json['team_blocked'] == true);
        return await _saveSnapshot(
          profile,
          UsageSnapshot(
            unit: profile.lastSnapshot.unit,
            updatedAt: DateTime.now().toUtc(),
            latencyMs: result.latencyMs,
            nextResetAt: result.detectedResetAt,
            status: blocked ? SnapshotStatus.error : SnapshotStatus.healthy,
            errorMessage: blocked
                ? 'xAI reports this key or team as blocked/disabled.'
                : 'Key active (${json is Map ? json['redacted_api_key'] ?? 'xai-…' : 'xai-…'}). '
                      'xAI does not expose balance to normal API keys \u2014 '
                      'add preset "Grok / xAI \u2014 Credit balance" '
                      '(Management key + Team ID) to see remaining credit.',
          ),
          recordHistory: recordHistory,
        );
      }
      final fx = await const CurrencyService().load();
      final snapshot = snapshotFromResponse(
        profile,
        result,
        usdToMyr: fx.usdToMyr,
        usdToCny: fx.usdToCny,
      );
      return await _saveSnapshot(
        profile,
        snapshot,
        recordHistory: recordHistory,
      );
    } catch (error) {
      return _saveSnapshot(
        profile,
        UsageSnapshot(
          unit: profile.lastSnapshot.unit,
          updatedAt: DateTime.now().toUtc(),
          status: SnapshotStatus.error,
          errorMessage: DioClient.readableError(error),
        ),
        recordHistory: recordHistory,
      );
    }
  }

  UsageSnapshot snapshotFromResponse(
    ApiProviderProfile profile,
    ConnectionTestResult result, {
    double usdToMyr = CurrencyService.fallbackUsdToMyr,
    double usdToCny = CurrencyService.fallbackUsdToCny,
  }) {
    final json = result.json;
    final mapping = profile.jsonMapping;
    // Minor units (cents, micro-USDC, …) → whole units. See [JsonMapping.decimals].
    final divisor = ValueScale.divisor(effectiveDecimals(mapping, json));
    final used = readScaledNumber(json, mapping.usedPath, divisor);
    // A fixed budget may be typed as `50`, `$50` or `RM200` (stored as USD).
    final limit = _effectiveUnit(profile) == UsageUnit.usd
        ? CurrencyService.parseBudgetUsd(mapping.limitPath, usdToMyr) ??
              readScaledNumber(json, mapping.limitPath, divisor)
        : readScaledNumber(json, mapping.limitPath, divisor);
    var balance = readScaledNumber(json, mapping.balancePath, divisor);
    final mappedReset = readDate(json, mapping.resetTimestampPath);

    // DeepSeek: {"is_available":true,"balance_infos":[{"currency":"CNY",
    // "total_balance":"110.00",...}]}. Balances are converted to USD.
    var deepSeekUnavailable = false;
    if (profile.providerType == ProviderType.deepSeek &&
        mapping.balancePath.isEmpty &&
        json is Map) {
      deepSeekUnavailable = json['is_available'] == false;
      final infos = json['balance_infos'] ?? json['data']?['balance_infos'];
      if (infos is List) {
        double? totalUsd;
        for (final item in infos) {
          if (item is! Map) continue;
          final value = double.tryParse('${item['total_balance']}');
          if (value == null) continue;
          final currency = '${item['currency']}'.toUpperCase();
          final usd = currency == 'CNY'
              ? (usdToCny > 0 ? value / usdToCny : null)
              : value;
          if (usd != null) totalUsd = (totalUsd ?? 0) + usd;
        }
        balance = totalUsd ?? balance;
      }
    }

    var adjustedUsed = used;
    var adjustedLimit = limit;

    // OpenAI estimated balance = anchor balance - costs since the anchor.
    final anchor = openAiAnchoredCosts(profile);
    if (anchor != null) {
      final spent = openAiCostSince(json, anchor.at);
      balance = anchor.usd - spent;
      adjustedUsed = spent;
      adjustedLimit = anchor.usd;
    }

    // xAI prepaid/balance: all values are USD cents as strings.
    // total.val is NEGATIVE when credit remains (-1000 = $10.00 left).
    // SPEND changes are positive cents; PURCHASE/REFUND are negative.
    if (profile.providerType == ProviderType.xai &&
        profile.usageEndpoint.contains('/prepaid/balance')) {
      final totalCents = readNumber(json, r'$.total.val');
      final spentCents = readNumber(
        json,
        r"$.changes[?@.changeOrigin=='SPEND'].amount.val",
      );
      balance = totalCents == null ? balance : -totalCents / 100;
      adjustedUsed = spentCents == null ? 0 : spentCents / 100;
      // Prefer the user's own budget when one was typed into Total Limit;
      // otherwise the limit is everything purchased (spent + remaining).
      adjustedLimit =
          limit ??
          (balance == null ? null : (adjustedUsed + balance).clamp(0, 1e12));
    }
    // Only the legacy /dashboard/billing/usage endpoint reports cents.
    // /v1/organization/costs already returns USD.
    if (profile.providerType == ProviderType.openaiOfficial &&
        profile.usageEndpoint.contains('/dashboard/billing/usage')) {
      adjustedUsed = used == null ? null : used / 100;
      adjustedLimit = limit == null ? null : limit / 100;
    }
    balance ??= adjustedLimit != null && adjustedUsed != null
        ? adjustedLimit - adjustedUsed
        : null;

    final nextReset = switch (profile.resetConfig.mode) {
      ResetMode.fixedDaily => HeaderParser.nextDailyReset(
        profile.resetConfig.dailyResetTimeUtc,
      ),
      ResetMode.rollingWindow => HeaderParser.rollingReset(
        rollingHours: profile.resetConfig.rollingHours,
        windowStartedAt: profile.resetConfig.lastResetTime,
      ),
      ResetMode.headerAuto => mappedReset ?? result.detectedResetAt,
    };

    final unit = _effectiveUnit(profile);
    final preliminary = UsageSnapshot(
      usedValue: adjustedUsed,
      limitValue: adjustedLimit,
      balanceValue: balance,
      unit: unit,
      nextResetAt: nextReset,
      updatedAt: DateTime.now().toUtc(),
      latencyMs: result.latencyMs,
    );
    return UsageSnapshot(
      usedValue: preliminary.usedValue,
      limitValue: preliminary.limitValue,
      balanceValue: preliminary.balanceValue,
      unit: preliminary.unit,
      nextResetAt: preliminary.nextResetAt,
      updatedAt: preliminary.updatedAt,
      latencyMs: preliminary.latencyMs,
      status: deepSeekUnavailable
          ? SnapshotStatus.exhausted
          : preliminary.statusForRatio(),
      errorMessage: deepSeekUnavailable
          ? 'DeepSeek reports insufficient balance for API calls.'
          : anchor != null
          ? 'Estimated: balance entered ${_ago(anchor.at)} minus costs since. '
                'OpenAI cost data can lag a few hours.'
          : profile.providerType == ProviderType.openaiOfficial &&
                balance == null
          ? 'Showing spend. Edit profile \u2192 "Current balance" to track '
                'your remaining credit.'
          : adjustedUsed == null && balance == null
          ? 'Connected, but no usage values matched. Test & map JSON paths to display usage.'
          : adjustedLimit == null && balance == null
          ? 'Set Total Limit (e.g. RM50) to show a usage percentage.'
          : null,
    );
  }

  /// xAI management keys are bound to one team, and the validation endpoint
  /// returns it. So the user only needs to paste the Management key; the
  /// Team ID is filled in automatically when left empty.
  Future<ApiProviderProfile> resolveXaiTeamId(
    ApiProviderProfile profile,
    String? key,
  ) async {
    if (profile.providerType != ProviderType.xai ||
        !profile.rawRequestUrl.contains('{team_id}') ||
        profile.teamId.isNotEmpty ||
        key == null ||
        key.trim().isEmpty) {
      return profile;
    }
    try {
      final response =
          await Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 15),
              headers: {'Authorization': 'Bearer ${key.trim()}'},
              validateStatus: (_) => true,
            ),
          ).get<dynamic>(
            'https://management-api.x.ai/auth/management-keys/validation',
          );
      final json = _decodeResponse(response.data);
      if (json is! Map) return profile;
      final scope = '${json['scope'] ?? ''}';
      final team = scope == 'SCOPE_TEAM'
          ? '${json['scopeId'] ?? json['teamId'] ?? ''}'
          : '${json['teamId'] ?? ''}';
      if (team.isEmpty || team == 'null') return profile;
      final resolved = profile.copyWith(
        customHeaders: {
          ...profile.customHeaders,
          ApiProviderProfile.teamIdHeader: team,
        },
      );
      await _database.saveProfile(resolved);
      return resolved;
    } catch (_) {
      return profile;
    }
  }

  /// For an OpenAI profile with a [BalanceAnchor], returns the anchor; the
  /// request then becomes "costs since the anchor day" instead of the URL.
  static BalanceAnchor? openAiAnchoredCosts(ApiProviderProfile profile) =>
      profile.providerType == ProviderType.openaiOfficial &&
          profile.usageEndpoint.contains('/organization/costs')
      ? profile.balanceAnchor
      : null;

  /// Fetches daily cost buckets from the anchor's UTC day up to now
  /// (follows `next_page`, max 180 days), and merges them into one response.
  Future<ConnectionTestResult> _fetchOpenAiCostsSince(
    Dio dio,
    BalanceAnchor anchor,
    Stopwatch stopwatch,
  ) async {
    final at = anchor.at.toUtc();
    final dayStart = DateTime.utc(at.year, at.month, at.day);
    final buckets = <Object?>[];
    Map<String, List<String>> headers = const {};
    String? page;
    var status = 200;
    Object? lastJson;
    for (var i = 0; i < 6; i++) {
      final response = await dio.get<dynamic>(
        'https://api.openai.com/v1/organization/costs',
        queryParameters: {
          'start_time': dayStart.millisecondsSinceEpoch ~/ 1000,
          'limit': 180,
          'page': ?page,
        },
      );
      status = response.statusCode ?? 0;
      headers = response.headers.map;
      lastJson = _decodeResponse(response.data);
      if (status < 200 || status >= 300 || lastJson is! Map) break;
      final data = lastJson['data'];
      if (data is List) buckets.addAll(data);
      page = lastJson['has_more'] == true ? '${lastJson['next_page']}' : null;
      if (page == null || page.isEmpty || page == 'null') break;
    }
    stopwatch.stop();
    final merged = status >= 200 && status < 300
        ? {'object': 'page', 'data': buckets, 'anchor': anchor.toJson()}
        : lastJson;
    return ConnectionTestResult(
      statusCode: status,
      latencyMs: stopwatch.elapsedMilliseconds,
      rawBody: _prettyBody(merged, merged),
      json: merged,
      headers: headers,
      detectedResetAt: null,
    );
  }

  /// Sums OpenAI cost buckets that overlap the time after the anchor.
  /// The bucket containing the anchor is pro-rated by the elapsed fraction,
  /// because costs are only reported per whole UTC day.
  static double openAiCostSince(Object? json, DateTime anchorAt) {
    if (json is! Map || json['data'] is! List) return 0;
    final anchor = anchorAt.toUtc().millisecondsSinceEpoch / 1000;
    var total = 0.0;
    for (final bucket in json['data'] as List) {
      if (bucket is! Map) continue;
      final start = (bucket['start_time'] as num?)?.toDouble();
      final end = (bucket['end_time'] as num?)?.toDouble();
      if (start == null || end == null || end <= anchor) continue;
      var bucketCost = 0.0;
      final results = bucket['results'];
      if (results is List) {
        for (final r in results) {
          if (r is Map) {
            bucketCost += _toNumber(r['amount']?['value']) ?? 0;
          }
        }
      }
      final share = start >= anchor
          ? 1.0
          : ((end - anchor) / (end - start)).clamp(0.0, 1.0);
      total += bucketCost * share;
    }
    return total;
  }

  static bool _isCreditExhausted(ConnectionTestResult result) {
    final body = result.rawBody;
    return (result.statusCode == 429 || result.statusCode == 402) &&
        (body.contains('insufficient_quota') ||
            body.contains('credit_balance_exhausted') ||
            body.contains('Insufficient Balance'));
  }

  static String _ago(DateTime at) {
    final d = DateTime.now().toUtc().difference(at.toUtc());
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 48) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  /// Billing endpoints always report money, regardless of the unit picked.
  static UsageUnit _effectiveUnit(ApiProviderProfile profile) =>
      switch (profile.providerType) {
        ProviderType.openaiOfficial ||
        ProviderType.deepSeek ||
        ProviderType.openRouter ||
        ProviderType.xai => UsageUnit.usd,
        _ => profile.lastSnapshot.unit,
      };

  Future<ApiProviderProfile> refreshWebSession(
    ApiProviderProfile profile, {
    bool recordHistory = true,
  }) async {
    final resetAt = HeaderParser.rollingReset(
      rollingHours: profile.resetConfig.rollingHours,
      windowStartedAt: profile.resetConfig.lastResetTime,
    );
    final now = DateTime.now().toUtc();
    final available = resetAt != null && !now.isBefore(resetAt);
    final snapshot = UsageSnapshot(
      unit: UsageUnit.messages,
      nextResetAt: available ? null : resetAt,
      updatedAt: now,
      status: available ? SnapshotStatus.healthy : SnapshotStatus.warning,
      errorMessage: resetAt == null
          ? 'Tap Start Window when a new subscription session begins.'
          : null,
    );
    return _saveSnapshot(profile, snapshot, recordHistory: recordHistory);
  }

  Future<ApiProviderProfile> startWindow(ApiProviderProfile profile) async {
    final started = DateTime.now().toUtc();
    final updated = profile.copyWith(
      resetConfig: ResetConfig(
        mode: ResetMode.rollingWindow,
        dailyResetTimeUtc: profile.resetConfig.dailyResetTimeUtc,
        rollingHours: profile.resetConfig.rollingHours,
        lastResetTime: started,
      ),
      threshold80Notified: false,
      threshold95Notified: false,
    );
    await _database.saveProfile(updated);
    return refreshWebSession(updated);
  }

  Future<List<ApiProviderProfile>> refreshAll(
    List<ApiProviderProfile> profiles,
  ) => Future.wait(
    profiles.map(
      (profile) => profile.enabled && profile.refreshEnabled
          ? refreshProfile(profile)
          : Future.value(profile),
    ),
  );

  Future<ApiProviderProfile> _saveSnapshot(
    ApiProviderProfile profile,
    UsageSnapshot snapshot, {
    required bool recordHistory,
  }) async {
    final updated = profile.copyWith(lastSnapshot: snapshot);
    await _database.saveProfile(updated);
    if (recordHistory && snapshot.status != SnapshotStatus.error) {
      await _database.saveHistory(profile.id, snapshot);
    }
    return updated;
  }

  /// Reads a number. If the path matches several nodes (e.g. `[*]` or `..`),
  /// all numeric matches are summed — needed for time-bucketed endpoints such
  /// as OpenAI `/v1/organization/costs` (`$.data[*].results[*].amount.value`).
  static double? readNumber(Object? json, String path) {
    // A plain number is a constant, e.g. a self-set monthly budget of `50`.
    final constant = double.tryParse(path.trim());
    if (constant != null) return constant;
    final values = readValues(json, path);
    double? total;
    for (final value in values) {
      final number = _toNumber(value);
      if (number != null) total = (total ?? 0) + number;
    }
    return total;
  }

  /// Decimals in effect for [json]: the whole number at
  /// [JsonMapping.decimalsPath] when it resolves, else [JsonMapping.decimals].
  static int effectiveDecimals(JsonMapping mapping, Object? json) {
    final path = mapping.decimalsPath.trim();
    if (path.isNotEmpty) {
      final reported = ValueScale.parseDecimals(readValue(json, path));
      if (reported != null) return reported;
    }
    return ValueScale.isValid(mapping.decimals) ? mapping.decimals : 0;
  }

  /// [readNumber] for amounts: values read through JSONPath are divided by
  /// [divisor]; a plain number (a self-set budget like `50`) is not scaled.
  static double? readScaledNumber(Object? json, String path, double divisor) {
    final raw = readNumber(json, path);
    if (raw == null || divisor == 1 || double.tryParse(path.trim()) != null) {
      return raw;
    }
    return raw / divisor;
  }

  static double? _toNumber(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.replaceAll(RegExp(r'[$,\s]'), ''));
    }
    return null;
  }

  static List<Object?> readValues(Object? json, String path) {
    if (json == null || path.trim().isEmpty) return const [];
    try {
      return JsonPath(path.trim()).read(json).map((m) => m.value).toList();
    } catch (_) {
      return const [];
    }
  }

  static DateTime? readDate(Object? json, String path) {
    final value = readValue(json, path);
    if (value is num) {
      final milliseconds = value.abs() > 1e12
          ? value.round()
          : (value * 1000).round();
      return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
    }
    if (value is String) {
      final asNumber = double.tryParse(value);
      if (asNumber != null) return readDate({'v': asNumber}, r'$.v');
      return DateTime.tryParse(value)?.toUtc();
    }
    return null;
  }

  static Object? readValue(Object? json, String path) {
    if (json == null || path.trim().isEmpty) return null;
    try {
      final matches = JsonPath(path.trim()).read(json);
      return matches.isEmpty ? null : matches.first.value;
    } on FormatException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Object? _requestBody(String source) {
    if (source.trim().isEmpty) return <String, dynamic>{};
    try {
      return jsonDecode(source);
    } catch (_) {
      return source;
    }
  }

  Object? _decodeResponse(dynamic data) {
    if (data is String) {
      try {
        return jsonDecode(data);
      } catch (_) {
        return null;
      }
    }
    if (data is Map || data is List) return data;
    return null;
  }

  String _prettyBody(Object? json, dynamic original) {
    if (json != null) {
      try {
        return const JsonEncoder.withIndent('  ').convert(json);
      } catch (_) {
        // Fall through for unusual response values.
      }
    }
    return original?.toString() ?? 'Empty response';
  }
}
