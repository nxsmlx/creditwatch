import 'package:flutter/foundation.dart';

/// Parses provider rate-limit headers and rolling/daily reset configurations.
class HeaderParser {
  const HeaderParser();

  static const resetHeaderNames = <String>[
    'x-ratelimit-reset-requests',
    'x-ratelimit-reset-tokens',
    'anthropic-ratelimit-requests-reset',
    'anthropic-ratelimit-tokens-reset',
    'x-ratelimit-reset',
    'retry-after',
  ];

  /// Reads reset headers case-insensitively. The earliest known reset wins.
  static DateTime? resetFromHeaders(
    Map<String, List<String>> headers, {
    DateTime? now,
  }) {
    final normalized = headers.map(
      (key, value) => MapEntry(key.toLowerCase(), value),
    );
    for (final name in resetHeaderNames) {
      final values = normalized[name];
      if (values == null || values.isEmpty) continue;
      final parsed = _parseHeaderValue(values.first, now ?? DateTime.now());
      if (parsed != null) return parsed;
    }
    return null;
  }

  @visibleForTesting
  static DateTime? parseHeaderValue(String value, {DateTime? now}) =>
      _parseHeaderValue(value, now ?? DateTime.now());

  static DateTime? _parseHeaderValue(String raw, DateTime now) {
    final value = raw.trim();
    if (value.isEmpty) return null;

    // RFC 1123 date, used by Anthropic.
    final asDate = _parseHttpDate(value);
    if (asDate != null) return asDate.toUtc();

    // Go-style durations used by OpenAI/Groq: "20ms", "1.5s", "6m0s", "1h2m3s".
    if (RegExp(r'^(?:[0-9]+(?:\.[0-9]+)?(?:ms|s|m|h|d))+$').hasMatch(value)) {
      var milliseconds = 0.0;
      final parts = RegExp(r'([0-9]+(?:\.[0-9]+)?)(ms|s|m|h|d)');
      for (final part in parts.allMatches(value)) {
        final amount = double.parse(part.group(1)!);
        milliseconds += switch (part.group(2)!) {
          'ms' => amount,
          's' => amount * 1000,
          'm' => amount * 60000,
          'h' => amount * 3600000,
          _ => amount * 86400000,
        };
      }
      return now.add(Duration(milliseconds: milliseconds.round())).toUtc();
    }

    final number = double.tryParse(value);
    if (number != null) {
      if (number < 0) return null;
      // retry-after and x-ratelimit-reset are usually seconds. Large numbers
      // are interpreted as an absolute Unix epoch (seconds or milliseconds).
      if (number > 1e12) {
        return DateTime.fromMillisecondsSinceEpoch(number.round(), isUtc: true);
      }
      if (number > 1e9) {
        return DateTime.fromMillisecondsSinceEpoch(
          (number * 1000).round(),
          isUtc: true,
        );
      }
      return now.add(Duration(milliseconds: (number * 1000).round())).toUtc();
    }
    return DateTime.tryParse(value)?.toUtc();
  }

  static DateTime? _parseHttpDate(String value) {
    final match = RegExp(
      r'^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), (\d{2}) '
      r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d{4}) '
      r'(\d{2}):(\d{2}):(\d{2}) GMT$',
    ).firstMatch(value);
    if (match == null) return null;
    const months = {
      'Jan': 1,
      'Feb': 2,
      'Mar': 3,
      'Apr': 4,
      'May': 5,
      'Jun': 6,
      'Jul': 7,
      'Aug': 8,
      'Sep': 9,
      'Oct': 10,
      'Nov': 11,
      'Dec': 12,
    };
    return DateTime.utc(
      int.parse(match.group(3)!),
      months[match.group(2)!]!,
      int.parse(match.group(1)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.parse(match.group(6)!),
    );
  }

  /// Next occurrence of HH:mm in UTC, used by fixed-daily free-tier quotas.
  static DateTime? nextDailyReset(String time, {DateTime? now}) {
    final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch(time);
    if (match == null) return null;
    final current = (now ?? DateTime.now()).toUtc();
    var reset = DateTime.utc(
      current.year,
      current.month,
      current.day,
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
    );
    if (!reset.isAfter(current)) reset = reset.add(const Duration(days: 1));
    return reset;
  }

  static DateTime? rollingReset({
    required int rollingHours,
    DateTime? windowStartedAt,
    DateTime? now,
  }) {
    if (rollingHours <= 0) return null;
    final start = (windowStartedAt ?? now ?? DateTime.now()).toUtc();
    return start.add(Duration(hours: rollingHours));
  }

  /// Best-known reset from an explicit JSON timestamp or response headers.
  static DateTime? resolveReset({
    required String mode,
    required String dailyResetTimeUtc,
    required int rollingHours,
    DateTime? windowStartedAt,
    DateTime? mappedTimestamp,
    required Map<String, List<String>> headers,
    DateTime? now,
  }) {
    switch (mode) {
      case 'fixedDaily':
        return nextDailyReset(dailyResetTimeUtc, now: now);
      case 'rollingWindow':
        return rollingReset(
          rollingHours: rollingHours,
          windowStartedAt: windowStartedAt,
          now: now,
        );
      default:
        return mappedTimestamp ?? resetFromHeaders(headers, now: now);
    }
  }
}
