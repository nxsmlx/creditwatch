import 'dart:math' as math;

/// Billing APIs often return integer amounts in a minor unit instead of whole
/// dollars/credits: cents (`amount_cents`), micro-units (`spent_micro_usdc`,
/// `costMicros`), etc. A scale of `n` decimals means: real value = raw / 10^n.
class ValueScale {
  ValueScale._();

  /// Largest accepted scale. 18 covers on-chain tokens (wei-style amounts).
  static const maxDecimals = 18;

  /// Scales offered in the editor, in display order.
  static const presets = <int>[0, 2, 3, 6, 9];

  static double divisor(int decimals) =>
      math.pow(10, decimals.clamp(0, maxDecimals)).toDouble();

  static bool isValid(int decimals) => decimals >= 0 && decimals <= maxDecimals;

  /// Short human label, e.g. `Micro · ÷ 1,000,000`.
  static String label(int decimals) => switch (decimals) {
    0 => 'As returned · × 1',
    2 => 'Cents · ÷ 100',
    3 => 'Milli · ÷ 1,000',
    6 => 'Micro · ÷ 1,000,000',
    9 => 'Nano · ÷ 1,000,000,000',
    _ => '$decimals decimals · ÷ 10^$decimals',
  };

  /// Reads a whole-number decimals value (e.g. `"decimals": 6`). Returns null
  /// when the value is missing, fractional or outside 0–[maxDecimals].
  static int? parseDecimals(Object? value) {
    final number = value is num
        ? value
        : value is String
        ? num.tryParse(value.trim())
        : null;
    if (number == null || number != number.roundToDouble()) return null;
    final decimals = number.toInt();
    return isValid(decimals) ? decimals : null;
  }

  /// Splits a JSON key or JSONPath into lowercase words, handling snake_case,
  /// kebab-case and camelCase: `costMicros` → [cost, micros].
  static List<String> _words(String key) => key
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toList();

  /// Scale implied by a field name, or null when the name says nothing.
  /// Whole words only, so `percent` is not mistaken for `cent`.
  static int? decimalsFromName(String key) {
    final words = _words(key);
    if (words.any((w) => w == 'micro' || w == 'micros')) return 6;
    if (words.any((w) => w == 'nano' || w == 'nanos')) return 9;
    if (words.any((w) => w == 'cent' || w == 'cents')) return 2;
    return null;
  }

  /// Suggests a scale for a response. A numeric `decimals` field wins (and is
  /// returned as [ScaleSuggestion.path] so it can be followed live); otherwise
  /// the field names in [mappedPaths] are checked, or every key of the
  /// response when nothing is mapped yet.
  static ScaleSuggestion? suggest(
    Object? json, {
    Iterable<String> mappedPaths = const [],
  }) {
    if (json is! Map && json is! List) return null;
    String? decimalsPath;
    int? reported;
    final keys = <String>[];

    void visit(Object? value, String path, int depth) {
      if (depth > 6 || keys.length > 500) return;
      if (value is Map) {
        value.forEach((key, child) {
          final name = '$key';
          final childPath =
              "$path['${name.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}']";
          if (child is Map || child is List) {
            visit(child, childPath, depth + 1);
            return;
          }
          keys.add(name);
          if (reported == null && name.toLowerCase() == 'decimals') {
            final parsed = parseDecimals(child);
            if (parsed != null && parsed > 0) {
              reported = parsed;
              decimalsPath = childPath;
            }
          }
        });
      } else if (value is List) {
        for (var i = 0; i < value.length && i < 50; i++) {
          visit(value[i], '$path[$i]', depth + 1);
        }
      }
    }

    visit(json, r'$', 0);
    if (reported != null) {
      return ScaleSuggestion(
        decimals: reported!,
        path: decimalsPath,
        reason: 'The response reports "decimals": $reported.',
      );
    }
    final names = mappedPaths.where((p) => p.trim().isNotEmpty).toList();
    for (final name in names.isEmpty ? keys : names) {
      final decimals = decimalsFromName(name);
      if (decimals != null) {
        return ScaleSuggestion(
          decimals: decimals,
          reason:
              'Field names such as "${_lastSegment(name)}" suggest '
              '${label(decimals).split(' · ').first.toLowerCase()}-units.',
        );
      }
    }
    return null;
  }

  static String _lastSegment(String path) {
    final match = RegExp(r"[\w-]+(?=[^\w-]*$)").firstMatch(path);
    return match?.group(0) ?? path;
  }
}

class ScaleSuggestion {
  const ScaleSuggestion({
    required this.decimals,
    required this.reason,
    this.path,
  });

  final int decimals;

  /// JSONPath of a `decimals` field in the response, when one was found.
  final String? path;
  final String reason;
}
