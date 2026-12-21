import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../../data/storage/profile_database.dart';

/// Display-currency settings. Provider values are always stored in USD; only
/// presentation is converted, so switching currency never corrupts history.
class CurrencySettings {
  const CurrencySettings({
    this.code = 'MYR',
    this.usdToMyr = CurrencyService.fallbackUsdToMyr,
    this.rateUpdatedAt,
    this.manualRate = false,
    this.usdToCny = CurrencyService.fallbackUsdToCny,
  });

  /// Used to convert CNY balances (DeepSeek) to USD.
  final double usdToCny;

  final String code; // 'USD' or 'MYR'
  final double usdToMyr;
  final DateTime? rateUpdatedAt;
  final bool manualRate;

  bool get isMyr => code == 'MYR';
  String get symbol => isMyr ? 'RM' : r'$';
  double convert(double usd) => isMyr ? usd * usdToMyr : usd;

  /// Formats a USD amount in the display currency, e.g. `RM4.41`.
  /// Non-zero values below 0.01 show up to 6 decimals instead of `0.00`.
  String format(double usd) {
    final value = convert(usd);
    final abs = value.abs();
    if (abs > 0 && abs < 0.01) {
      return '$symbol${NumberFormat('0.######').format(value)}';
    }
    return '$symbol${NumberFormat('#,##0.00').format(value)}';
  }
}

class CurrencyService {
  const CurrencyService();

  /// Used only until the first successful rate fetch.
  static const fallbackUsdToMyr = 4.06;
  static const fallbackUsdToCny = 7.1;
  static const _cnyKey = 'fx_usd_cny';
  static const _codeKey = 'display_currency';
  static const _rateKey = 'fx_usd_myr';
  static const _rateTimeKey = 'fx_usd_myr_updated';
  static const _manualKey = 'fx_usd_myr_manual';
  static const _staleAfter = Duration(hours: 12);

  Future<CurrencySettings> load() async {
    final db = ProfileDatabase.instance;
    final code = await db.getSetting(_codeKey);
    final rate = double.tryParse(await db.getSetting(_rateKey) ?? '');
    final time = DateTime.tryParse(await db.getSetting(_rateTimeKey) ?? '');
    final manual = await db.getSetting(_manualKey) == 'true';
    final cny = double.tryParse(await db.getSetting(_cnyKey) ?? '');
    return CurrencySettings(
      usdToCny: cny != null && cny > 0 ? cny : fallbackUsdToCny,
      code: code == 'USD' ? 'USD' : 'MYR',
      usdToMyr: rate != null && rate > 0 ? rate : fallbackUsdToMyr,
      rateUpdatedAt: time?.toUtc(),
      manualRate: manual,
    );
  }

  Future<void> setCode(String code) => ProfileDatabase.instance.setSetting(
    _codeKey,
    code == 'USD' ? 'USD' : 'MYR',
  );

  Future<void> setManualRate(double? rate) async {
    final db = ProfileDatabase.instance;
    if (rate == null) {
      await db.setSetting(_manualKey, 'false');
      return;
    }
    await db.setSetting(_manualKey, 'true');
    await db.setSetting(_rateKey, rate.toString());
    await db.setSetting(_rateTimeKey, DateTime.now().toUtc().toIso8601String());
  }

  /// Fetches USD→MYR from a free, keyless public endpoint when the cached rate
  /// is older than 12 hours. Failures keep the last known rate.
  Future<CurrencySettings> refreshIfStale({bool force = false}) async {
    final current = await load();
    final updated = current.rateUpdatedAt;
    if (!force &&
        updated != null &&
        DateTime.now().toUtc().difference(updated) < _staleAfter) {
      return current;
    }
    try {
      final response = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      ).get<Map<String, dynamic>>('https://open.er-api.com/v6/latest/USD');
      final rate = (response.data?['rates']?['MYR'] as num?)?.toDouble();
      final cny = (response.data?['rates']?['CNY'] as num?)?.toDouble();
      if (cny != null && cny > 0) {
        await ProfileDatabase.instance.setSetting(_cnyKey, cny.toString());
      }
      if (rate != null && rate > 0 && !current.manualRate) {
        final db = ProfileDatabase.instance;
        await db.setSetting(_rateKey, rate.toString());
        await db.setSetting(
          _rateTimeKey,
          DateTime.now().toUtc().toIso8601String(),
        );
      }
    } catch (_) {
      // Offline or service unavailable: keep the cached / fallback rate.
    }
    return load();
  }

  /// Parses a fixed budget typed into "Total Limit" and returns it in USD.
  /// `50` / `$50` / `50 USD` → USD; `RM200` / `200 MYR` → converted to USD.
  static double? parseBudgetUsd(String input, double usdToMyr) {
    final text = input.trim();
    if (text.isEmpty || text.startsWith(r'$.') || text.startsWith(r'$[')) {
      return null;
    }
    final myr = RegExp(
      r'^(?:RM|MYR)\s*([0-9][0-9,]*(?:\.[0-9]+)?)$|^([0-9][0-9,]*(?:\.[0-9]+)?)\s*(?:RM|MYR)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (myr != null) {
      final value = double.tryParse(
        (myr.group(1) ?? myr.group(2))!.replaceAll(',', ''),
      );
      return value == null || usdToMyr <= 0 ? null : value / usdToMyr;
    }
    final usd = RegExp(
      r'^\$?\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(?:USD)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (usd != null) return double.tryParse(usd.group(1)!.replaceAll(',', ''));
    return null;
  }
}
