import 'dart:convert';

import '../../core/config/usage_thresholds.dart';
import '../../core/units/value_scale.dart';

enum ProviderType {
  openaiOfficial,
  anthropic,
  gemini,
  openRouter,
  deepSeek,
  xai,
  customBaseUrl,
  webSession,
}

enum UsageUnit { usd, credits, tokens, messages, requests }

enum ProfileCategory { api, free, web }

enum SnapshotStatus { healthy, warning, exhausted, error }

enum ResetMode { headerAuto, fixedDaily, rollingWindow }

enum HttpVerb { get, post }

class JsonMapping {
  const JsonMapping({
    this.usedPath = '',
    this.limitPath = '',
    this.balancePath = '',
    this.resetTimestampPath = '',
    this.decimals = 0,
    this.decimalsPath = '',
  });

  final String usedPath;
  final String limitPath;
  final String balancePath;
  final String resetTimestampPath;

  /// Amounts read through JSONPath are divided by 10^[decimals]:
  /// 0 = as returned, 2 = cents, 6 = micro-units (e.g. `spent_micro_usdc`).
  /// Fixed budgets typed into Total Limit (`50`, `RM200`) are never scaled.
  final int decimals;

  /// Optional JSONPath to a decimals field in the response (e.g.
  /// `$.decimals`). When it resolves to a whole number 0–18 it overrides
  /// [decimals], so the scale follows the provider automatically.
  final String decimalsPath;

  bool get isEmpty =>
      usedPath.isEmpty &&
      limitPath.isEmpty &&
      balancePath.isEmpty &&
      resetTimestampPath.isEmpty;

  bool get isScaled => decimals != 0 || decimalsPath.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'usedPath': usedPath,
    'limitPath': limitPath,
    'balancePath': balancePath,
    'resetTimestampPath': resetTimestampPath,
    'decimals': decimals,
    'decimalsPath': decimalsPath,
  };

  factory JsonMapping.fromJson(Map<String, dynamic> json) {
    final decimals = (json['decimals'] as num?)?.toInt() ?? 0;
    return JsonMapping(
      usedPath: json['usedPath'] as String? ?? '',
      limitPath: json['limitPath'] as String? ?? '',
      balancePath: json['balancePath'] as String? ?? '',
      resetTimestampPath: json['resetTimestampPath'] as String? ?? '',
      decimals: ValueScale.isValid(decimals) ? decimals : 0,
      decimalsPath: json['decimalsPath'] as String? ?? '',
    );
  }

  JsonMapping copyWith({
    String? usedPath,
    String? limitPath,
    String? balancePath,
    String? resetTimestampPath,
    int? decimals,
    String? decimalsPath,
  }) => JsonMapping(
    usedPath: usedPath ?? this.usedPath,
    limitPath: limitPath ?? this.limitPath,
    balancePath: balancePath ?? this.balancePath,
    resetTimestampPath: resetTimestampPath ?? this.resetTimestampPath,
    decimals: decimals ?? this.decimals,
    decimalsPath: decimalsPath ?? this.decimalsPath,
  );
}

class ResetConfig {
  const ResetConfig({
    this.mode = ResetMode.headerAuto,
    this.dailyResetTimeUtc = '00:00',
    this.rollingHours = 5,
    this.lastResetTime,
  });

  final ResetMode mode;
  final String dailyResetTimeUtc;
  final int rollingHours;
  final DateTime? lastResetTime;

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'dailyResetTimeUtc': dailyResetTimeUtc,
    'rollingHours': rollingHours,
    'lastResetTime': lastResetTime?.toUtc().toIso8601String(),
  };

  factory ResetConfig.fromJson(Map<String, dynamic> json) => ResetConfig(
    mode: ResetMode.values.asNameMap()[json['mode']] ?? ResetMode.headerAuto,
    dailyResetTimeUtc: json['dailyResetTimeUtc'] as String? ?? '00:00',
    rollingHours: (json['rollingHours'] as num?)?.toInt() ?? 5,
    lastResetTime: json['lastResetTime'] == null
        ? null
        : DateTime.tryParse(json['lastResetTime'] as String)?.toUtc(),
  );
}

class UsageSnapshot {
  const UsageSnapshot({
    this.usedValue,
    this.limitValue,
    this.balanceValue,
    this.unit = UsageUnit.usd,
    this.nextResetAt,
    this.updatedAt,
    this.latencyMs,
    this.status = SnapshotStatus.healthy,
    this.errorMessage,
  });

  final double? usedValue;
  final double? limitValue;
  final double? balanceValue;
  final UsageUnit unit;
  final DateTime? nextResetAt;
  final DateTime? updatedAt;
  final int? latencyMs;
  final SnapshotStatus status;
  final String? errorMessage;

  double? get usageRatio {
    if (limitValue != null && usedValue != null && limitValue! > 0) {
      return usedValue! / limitValue!;
    }
    if (balanceValue != null && usedValue != null) {
      final total = balanceValue! + usedValue!;
      return total > 0 ? usedValue! / total : null;
    }
    return null;
  }

  UsageSnapshot copyWith({
    double? usedValue,
    double? limitValue,
    double? balanceValue,
    UsageUnit? unit,
    DateTime? nextResetAt,
    DateTime? updatedAt,
    int? latencyMs,
    SnapshotStatus? status,
    String? errorMessage,
  }) => UsageSnapshot(
    usedValue: usedValue ?? this.usedValue,
    limitValue: limitValue ?? this.limitValue,
    balanceValue: balanceValue ?? this.balanceValue,
    unit: unit ?? this.unit,
    nextResetAt: nextResetAt ?? this.nextResetAt,
    updatedAt: updatedAt ?? this.updatedAt,
    latencyMs: latencyMs ?? this.latencyMs,
    status: status ?? this.status,
    errorMessage: errorMessage ?? this.errorMessage,
  );

  SnapshotStatus statusForRatio({double? ratio}) {
    final value = ratio ?? usageRatio;
    if (status == SnapshotStatus.error) return status;
    if (value != null && value >= UsageThresholds.exhausted) {
      return SnapshotStatus.exhausted;
    }
    if (value != null && value >= UsageThresholds.warning) {
      return SnapshotStatus.warning;
    }
    if (balanceValue != null && balanceValue! <= 0) {
      return SnapshotStatus.exhausted;
    }
    return SnapshotStatus.healthy;
  }

  Map<String, dynamic> toJson() => {
    'usedValue': usedValue,
    'limitValue': limitValue,
    'balanceValue': balanceValue,
    'unit': unit.name,
    'nextResetAt': nextResetAt?.toUtc().toIso8601String(),
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
    'latencyMs': latencyMs,
    'status': status.name,
    'errorMessage': errorMessage,
  };

  factory UsageSnapshot.fromJson(Map<String, dynamic> json) => UsageSnapshot(
    usedValue: (json['usedValue'] as num?)?.toDouble(),
    limitValue: (json['limitValue'] as num?)?.toDouble(),
    balanceValue: (json['balanceValue'] as num?)?.toDouble(),
    unit: UsageUnit.values.asNameMap()[json['unit']] ?? UsageUnit.usd,
    nextResetAt: json['nextResetAt'] == null
        ? null
        : DateTime.tryParse(json['nextResetAt'] as String)?.toUtc(),
    updatedAt: json['updatedAt'] == null
        ? null
        : DateTime.tryParse(json['updatedAt'] as String)?.toUtc(),
    latencyMs: (json['latencyMs'] as num?)?.toInt(),
    status:
        SnapshotStatus.values.asNameMap()[json['status']] ??
        SnapshotStatus.healthy,
    errorMessage: json['errorMessage'] as String?,
  );
}

/// A balance the user read from the provider's billing page at [at].
/// Used for providers with no balance API (OpenAI): estimated balance =
/// [usd] − costs reported since [at].
class BalanceAnchor {
  const BalanceAnchor({required this.usd, required this.at});

  final double usd;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'usd': usd,
    'at': at.toUtc().toIso8601String(),
  };

  static BalanceAnchor? fromJson(Object? json) {
    if (json is! Map) return null;
    final usd = (json['usd'] as num?)?.toDouble();
    final at = DateTime.tryParse('${json['at']}');
    return usd == null || at == null
        ? null
        : BalanceAnchor(usd: usd, at: at.toUtc());
  }
}

class ApiProviderProfile {
  const ApiProviderProfile({
    required this.id,
    required this.name,
    required this.providerType,
    this.baseUrl = '',
    this.usageEndpoint = '',
    this.method = HttpVerb.get,
    this.customHeaders = const {},
    this.requestBody = '',
    this.jsonMapping = const JsonMapping(),
    this.resetConfig = const ResetConfig(),
    this.lastSnapshot = const UsageSnapshot(),
    this.category = ProfileCategory.api,
    this.enabled = true,
    this.refreshEnabled = true,
    this.threshold80Notified = false,
    this.threshold95Notified = false,
    this.balanceAnchor,
  });

  final String id;
  final String name;
  final ProviderType providerType;
  final String baseUrl;
  final String usageEndpoint;
  final HttpVerb method;
  final Map<String, String> customHeaders;
  final String requestBody;
  final JsonMapping jsonMapping;
  final ResetConfig resetConfig;
  final UsageSnapshot lastSnapshot;
  final ProfileCategory category;
  final bool enabled;
  final bool refreshEnabled;

  /// Persisted notification state, so an 80/95% notification is not repeated
  /// on every background poll while usage stays above the same threshold.
  final bool threshold80Notified;
  final bool threshold95Notified;

  /// Manually entered starting balance (OpenAI estimated-balance mode).
  final BalanceAnchor? balanceAnchor;

  /// True when the provider bills from a prepaid balance, so Balance is the
  /// primary metric to show instead of used/limit.
  bool get isBalanceFirst =>
      balanceAnchor != null ||
      providerType == ProviderType.deepSeek ||
      (providerType == ProviderType.xai &&
          usageEndpoint.contains('/prepaid/balance'));

  /// Final request URL with date placeholders expanded (see [expandPlaceholders]).
  String get requestUrl => expandPlaceholders(
    rawRequestUrl,
  ).replaceAll('{team_id}', Uri.encodeComponent(teamId));

  /// xAI / org-scoped APIs: stored in the internal `X-AI-Pulse-Team-Id`
  /// header slot so it survives backups without a schema change; it is
  /// stripped before the request is sent.
  String get teamId => customHeaders[teamIdHeader]?.trim() ?? '';
  static const teamIdHeader = 'X-AI-Pulse-Team-Id';

  String get rawRequestUrl {
    if (usageEndpoint.startsWith('http://') ||
        usageEndpoint.startsWith('https://')) {
      return usageEndpoint;
    }
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final endpoint = usageEndpoint.startsWith('/')
        ? usageEndpoint
        : usageEndpoint.isEmpty
        ? ''
        : '/$usageEndpoint';
    return '$base$endpoint';
  }

  /// Supported placeholders (all UTC):
  /// `{month_start}` / `{day_start}` / `{now}` → Unix seconds,
  /// `{month_start_date}` / `{today}` → YYYY-MM-DD.
  static String expandPlaceholders(String input, {DateTime? now}) {
    if (!input.contains('{')) return input;
    final current = (now ?? DateTime.now()).toUtc();
    final monthStart = DateTime.utc(current.year, current.month);
    final dayStart = DateTime.utc(current.year, current.month, current.day);
    String seconds(DateTime d) => (d.millisecondsSinceEpoch ~/ 1000).toString();
    String date(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return input
        .replaceAll('{month_start_date}', date(monthStart))
        .replaceAll('{month_start}', seconds(monthStart))
        .replaceAll('{day_start}', seconds(dayStart))
        .replaceAll('{today}', date(current))
        .replaceAll('{now}', seconds(current));
  }

  ApiProviderProfile copyWith({
    String? name,
    ProviderType? providerType,
    String? baseUrl,
    String? usageEndpoint,
    HttpVerb? method,
    Map<String, String>? customHeaders,
    String? requestBody,
    JsonMapping? jsonMapping,
    ResetConfig? resetConfig,
    UsageSnapshot? lastSnapshot,
    ProfileCategory? category,
    bool? enabled,
    bool? refreshEnabled,
    bool? threshold80Notified,
    bool? threshold95Notified,
    BalanceAnchor? balanceAnchor,
    bool clearBalanceAnchor = false,
  }) => ApiProviderProfile(
    id: id,
    name: name ?? this.name,
    providerType: providerType ?? this.providerType,
    baseUrl: baseUrl ?? this.baseUrl,
    usageEndpoint: usageEndpoint ?? this.usageEndpoint,
    method: method ?? this.method,
    customHeaders: customHeaders ?? this.customHeaders,
    requestBody: requestBody ?? this.requestBody,
    jsonMapping: jsonMapping ?? this.jsonMapping,
    resetConfig: resetConfig ?? this.resetConfig,
    lastSnapshot: lastSnapshot ?? this.lastSnapshot,
    category: category ?? this.category,
    enabled: enabled ?? this.enabled,
    refreshEnabled: refreshEnabled ?? this.refreshEnabled,
    threshold80Notified: threshold80Notified ?? this.threshold80Notified,
    threshold95Notified: threshold95Notified ?? this.threshold95Notified,
    balanceAnchor: clearBalanceAnchor
        ? null
        : balanceAnchor ?? this.balanceAnchor,
  );

  /// No API key is ever included here. Keys live in secure storage and are
  /// referenced by the profile id.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'providerType': providerType.name,
    'baseUrl': baseUrl,
    'usageEndpoint': usageEndpoint,
    'method': method.name,
    'customHeaders': customHeaders,
    'requestBody': requestBody,
    'jsonMapping': jsonMapping.toJson(),
    'resetConfig': resetConfig.toJson(),
    'lastSnapshot': lastSnapshot.toJson(),
    'category': category.name,
    'enabled': enabled,
    'refreshEnabled': refreshEnabled,
    'threshold80Notified': threshold80Notified,
    'threshold95Notified': threshold95Notified,
    if (balanceAnchor != null) 'balanceAnchor': balanceAnchor!.toJson(),
  };

  factory ApiProviderProfile.fromJson(Map<String, dynamic> json) =>
      ApiProviderProfile(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Untitled',
        providerType:
            ProviderType.values.asNameMap()[json['providerType']] ??
            ProviderType.customBaseUrl,
        baseUrl: json['baseUrl'] as String? ?? '',
        usageEndpoint: json['usageEndpoint'] as String? ?? '',
        method: HttpVerb.values.asNameMap()[json['method']] ?? HttpVerb.get,
        customHeaders:
            (json['customHeaders'] as Map<String, dynamic>?)?.map(
              (key, value) => MapEntry(key, value.toString()),
            ) ??
            const {},
        requestBody: json['requestBody'] as String? ?? '',
        jsonMapping: JsonMapping.fromJson(
          (json['jsonMapping'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
        resetConfig: ResetConfig.fromJson(
          (json['resetConfig'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
        lastSnapshot: UsageSnapshot.fromJson(
          (json['lastSnapshot'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
        category:
            ProfileCategory.values.asNameMap()[json['category']] ??
            ProfileCategory.api,
        enabled: json['enabled'] as bool? ?? true,
        refreshEnabled: json['refreshEnabled'] as bool? ?? true,
        threshold80Notified: json['threshold80Notified'] as bool? ?? false,
        threshold95Notified: json['threshold95Notified'] as bool? ?? false,
        balanceAnchor: BalanceAnchor.fromJson(json['balanceAnchor']),
      );

  String encode() => jsonEncode(toJson());

  factory ApiProviderProfile.decode(String source) =>
      ApiProviderProfile.fromJson(jsonDecode(source) as Map<String, dynamic>);
}
