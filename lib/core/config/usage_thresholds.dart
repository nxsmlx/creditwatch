/// Single source of truth for usage bands, colours and alert thresholds.
///
/// `usedRatio` is used / limit (or used / (used + balance)), 0..1.
/// - Healthy:   usedRatio <  0.60  (remaining >  0.40)  green
/// - Warning:   usedRatio >= 0.60  (remaining <= 0.40)  amber, up to 0.85
/// - Red:       usedRatio >  0.85  (remaining <  0.15)  red
/// - Exhausted: usedRatio >= 0.95, status becomes `exhausted`
/// Alerts: 0.80 high usage, 0.95 almost exhausted, re-armed below 0.75.
class UsageThresholds {
  UsageThresholds._();

  static const warning = 0.60;
  static const danger = 0.85;
  static const exhausted = 0.95;

  /// Remaining-credit boundaries: `1 - warning` and `1 - danger`.
  static const remainingWarning = 1 - warning;
  static const remainingDanger = 1 - danger;

  static const alertHigh = 0.80;
  static const alertCritical = 0.95;
  static const alertRearm = 0.75;

  static String get alertHighLabel => '${(alertHigh * 100).round()}%';
  static String get alertCriticalLabel => '${(alertCritical * 100).round()}%';
}
