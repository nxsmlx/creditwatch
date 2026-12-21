import 'package:ai_pulse/core/currency/currency_service.dart';
import 'package:ai_pulse/core/network/header_parser.dart';
import 'package:ai_pulse/core/units/value_scale.dart';
import 'package:ai_pulse/data/models/api_profile_model.dart';
import 'package:ai_pulse/data/repositories/usage_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 3, 31, 10, 0, 0);

  group('HeaderParser', () {
    test('parses OpenAI duration style', () {
      expect(
        HeaderParser.parseHeaderValue('6m0s', now: now),
        now.add(const Duration(minutes: 6)),
      );
      expect(
        HeaderParser.parseHeaderValue('1.5s', now: now),
        now.add(const Duration(milliseconds: 1500)),
      );
      expect(
        HeaderParser.parseHeaderValue('250ms', now: now),
        now.add(const Duration(milliseconds: 250)),
      );
    });

    test('parses compound durations such as 1h2m3s', () {
      expect(
        HeaderParser.parseHeaderValue('1h2m3s', now: now),
        now.add(const Duration(hours: 1, minutes: 2, seconds: 3)),
      );
    });

    test('parses retry-after seconds and RFC3339 timestamps', () {
      expect(
        HeaderParser.parseHeaderValue('30', now: now),
        now.add(const Duration(seconds: 30)),
      );
      expect(
        HeaderParser.parseHeaderValue('2026-03-31T13:00:00Z', now: now),
        DateTime.utc(2026, 3, 31, 13),
      );
    });

    test('parses HTTP date and epoch seconds', () {
      expect(
        HeaderParser.parseHeaderValue('Tue, 31 Mar 2026 13:00:00 GMT'),
        DateTime.utc(2026, 3, 31, 13),
      );
      expect(
        HeaderParser.parseHeaderValue('1774962000'),
        DateTime.fromMillisecondsSinceEpoch(1774962000000, isUtc: true),
      );
    });

    test('reads headers case-insensitively by priority', () {
      final reset = HeaderParser.resetFromHeaders({
        'Retry-After': ['120'],
        'X-RateLimit-Reset-Requests': ['10s'],
      }, now: now);
      expect(reset, now.add(const Duration(seconds: 10)));
    });

    test('computes next fixed daily reset', () {
      expect(
        HeaderParser.nextDailyReset('00:00', now: now),
        DateTime.utc(2026, 4, 1),
      );
      expect(
        HeaderParser.nextDailyReset('12:30', now: now),
        DateTime.utc(2026, 3, 31, 12, 30),
      );
      expect(HeaderParser.nextDailyReset('25:00', now: now), isNull);
    });

    test('computes rolling window reset', () {
      expect(
        HeaderParser.rollingReset(rollingHours: 5, windowStartedAt: now),
        DateTime.utc(2026, 3, 31, 15),
      );
    });
  });

  group('JSONPath mapping', () {
    final json = {
      'data': {
        'total_usage': '4.25',
        'hard_limit': 10,
        'items': [
          {'reset_at': 1774962000},
        ],
      },
    };

    test('reads numbers and numeric strings', () {
      expect(UsageRepository.readNumber(json, r'$.data.total_usage'), 4.25);
      expect(UsageRepository.readNumber(json, r'$.data.hard_limit'), 10);
      expect(UsageRepository.readNumber(json, r'$.missing'), isNull);
      expect(UsageRepository.readNumber(json, 'not a path'), isNull);
    });

    test('sums multi-match paths (OpenAI organization/costs shape)', () {
      final costs = {
        'object': 'page',
        'data': [
          {
            'results': [
              {
                'amount': {'value': 1.25, 'currency': 'usd'},
              },
              {
                'amount': {'value': 0.75, 'currency': 'usd'},
              },
            ],
          },
          {'results': <Object>[]},
          {
            'results': [
              {
                'amount': {'value': '2.5', 'currency': 'usd'},
              },
            ],
          },
        ],
      };
      expect(
        UsageRepository.readNumber(costs, r'$.data[*].results[*].amount.value'),
        4.5,
      );
    });

    test('plain number path is a fixed value (self-set budget)', () {
      expect(UsageRepository.readNumber(json, '50'), 50);
    });

    test('reads epoch reset timestamps', () {
      expect(
        UsageRepository.readDate(json, r'$.data.items[0].reset_at'),
        DateTime.fromMillisecondsSinceEpoch(1774962000000, isUtc: true),
      );
    });
  });

  group('URL placeholders', () {
    test('expands month/day/date placeholders in UTC', () {
      final at = DateTime.utc(2026, 11, 15, 8, 30);
      expect(
        ApiProviderProfile.expandPlaceholders(
          '/v1/organization/costs?start_time={month_start}&limit=31',
          now: at,
        ),
        '/v1/organization/costs?start_time=1793491200&limit=31',
      );
      expect(
        ApiProviderProfile.expandPlaceholders(
          '?from={month_start_date}&to={today}',
          now: at,
        ),
        '?from=2026-11-01&to=2026-11-15',
      );
      expect(ApiProviderProfile.expandPlaceholders('/plain'), '/plain');
    });
  });

  group('Model', () {
    test('usage ratio and status thresholds', () {
      expect(
        const UsageSnapshot(usedValue: 3.4, limitValue: 10).statusForRatio(),
        SnapshotStatus.healthy,
      );
      expect(
        const UsageSnapshot(usedValue: 7, limitValue: 10).statusForRatio(),
        SnapshotStatus.warning,
      );
      expect(
        const UsageSnapshot(usedValue: 9.6, limitValue: 10).statusForRatio(),
        SnapshotStatus.exhausted,
      );
    });

    test('round-trips JSON without API keys', () {
      const profile = ApiProviderProfile(
        id: 'abc',
        name: 'Router',
        providerType: ProviderType.customBaseUrl,
        baseUrl: 'https://api.example.com/v1/',
        usageEndpoint: 'usage',
        customHeaders: {'X-Test': '1'},
        jsonMapping: JsonMapping(usedPath: r'$.used'),
      );
      final decoded = ApiProviderProfile.decode(profile.encode());
      expect(decoded.requestUrl, 'https://api.example.com/v1/usage');
      expect(decoded.customHeaders['X-Test'], '1');
      expect(decoded.jsonMapping.usedPath, r'$.used');
      expect(profile.encode().contains('apiKey'), isFalse);
    });
  });

  group('Currency (MYR)', () {
    test('parses budgets in USD and MYR to USD', () {
      expect(CurrencyService.parseBudgetUsd('50', 4.0), 50);
      expect(CurrencyService.parseBudgetUsd(r'$50', 4.0), 50);
      expect(CurrencyService.parseBudgetUsd('RM200', 4.0), 50);
      expect(CurrencyService.parseBudgetUsd('200 MYR', 4.0), 50);
      expect(CurrencyService.parseBudgetUsd('rm 1,000', 4.0), 250);
      expect(CurrencyService.parseBudgetUsd(r'$.data.limit', 4.0), isNull);
    });

    test('formats USD values as RM', () {
      const myr = CurrencySettings(code: 'MYR', usdToMyr: 4.0571);
      expect(myr.format(1.0864), 'RM4.41');
      const usd = CurrencySettings(code: 'USD', usdToMyr: 4.0571);
      expect(usd.format(1.0864), r'$1.09');
    });
  });

  group('xAI / Grok', () {
    const profile = ApiProviderProfile(
      id: 'x',
      name: 'Grok',
      providerType: ProviderType.xai,
      baseUrl: 'https://management-api.x.ai',
      usageEndpoint: '/v1/billing/teams/{team_id}/prepaid/balance',
      customHeaders: {ApiProviderProfile.teamIdHeader: 'team-123'},
    );

    test('team id is substituted and never sent as a header', () {
      expect(
        profile.requestUrl,
        'https://management-api.x.ai/v1/billing/teams/team-123/prepaid/balance',
      );
    });

    test('negative cents total = credit remaining; SPEND = used', () {
      final result = ConnectionTestResult(
        statusCode: 200,
        latencyMs: 10,
        rawBody: '',
        headers: const {},
        json: {
          'changes': [
            {
              'changeOrigin': 'PURCHASE',
              'amount': {'val': '-2500'},
            },
            {
              'changeOrigin': 'SPEND',
              'amount': {'val': '600'},
            },
            {
              'changeOrigin': 'SPEND',
              'amount': {'val': '150'},
            },
          ],
          'total': {'val': '-1750'},
        },
      );
      final snap = UsageRepository().snapshotFromResponse(profile, result);
      expect(snap.balanceValue, 17.5);
      expect(snap.usedValue, 7.5);
      expect(snap.limitValue, 25);
      expect(snap.status, SnapshotStatus.healthy);
    });
  });

  group('Real-world fixes', () {
    test('DeepSeek CNY balance converted to USD', () {
      const profile = ApiProviderProfile(
        id: 'd',
        name: 'DeepSeek',
        providerType: ProviderType.deepSeek,
      );
      final result = ConnectionTestResult(
        statusCode: 200,
        latencyMs: 1,
        rawBody: '',
        headers: const {},
        json: {
          'is_available': true,
          'balance_infos': [
            {'currency': 'CNY', 'total_balance': '71.00'},
            {'currency': 'USD', 'total_balance': '2.50'},
          ],
        },
      );
      final snap = UsageRepository().snapshotFromResponse(
        profile,
        result,
        usdToCny: 7.1,
      );
      expect(snap.balanceValue, closeTo(12.5, 1e-9));
      expect(snap.unit, UsageUnit.usd);
      expect(snap.status, SnapshotStatus.healthy);
    });

    test('OpenAI costs forced to USD even if TOKENS was selected', () {
      const profile = ApiProviderProfile(
        id: 'o',
        name: 'OpenAI',
        providerType: ProviderType.openaiOfficial,
        usageEndpoint: '/v1/organization/costs',
        jsonMapping: JsonMapping(
          usedPath: r'$.data[*].results[*].amount.value',
        ),
        lastSnapshot: UsageSnapshot(unit: UsageUnit.tokens),
      );
      final result = ConnectionTestResult(
        statusCode: 200,
        latencyMs: 1,
        rawBody: '',
        headers: const {},
        json: {
          'data': [
            {
              'results': [
                {
                  'amount': {'value': 1.0864},
                },
              ],
            },
          ],
        },
      );
      final snap = UsageRepository().snapshotFromResponse(profile, result);
      expect(snap.unit, UsageUnit.usd);
      expect(snap.usedValue, 1.0864);
      expect(snap.errorMessage, contains('Current balance'));
    });
  });

  group('GripHub Router credits', () {
    test(
      'reads actual remaining, used and total without currency conversion',
      () {
        const profile = ApiProviderProfile(
          id: 'g',
          name: 'GripHub Router',
          providerType: ProviderType.customBaseUrl,
          lastSnapshot: UsageSnapshot(unit: UsageUnit.credits),
          jsonMapping: JsonMapping(
            usedPath: r'$.balance.used',
            limitPath: r'$.balance.limit',
            balancePath: r'$.balance.remaining',
          ),
        );
        final snapshot = UsageRepository().snapshotFromResponse(
          profile,
          const ConnectionTestResult(
            statusCode: 200,
            latencyMs: 1,
            rawBody: '',
            headers: {},
            json: {
              'balance': {
                'remaining': 961.207229,
                'used': 1288.792771,
                'limit': 2250,
              },
              'byModel': [
                {'creditsUsed': 500},
              ],
            },
          ),
        );
        expect(snapshot.balanceValue, closeTo(961.207229, 1e-9));
        expect(snapshot.usedValue, closeTo(1288.792771, 1e-9));
        expect(snapshot.limitValue, 2250);
        expect(snapshot.unit, UsageUnit.credits);
        expect(snapshot.nextResetAt, isNull);
        expect(snapshot.status, SnapshotStatus.healthy);
      },
    );
  });

  group('OpenAI estimated balance', () {
    // Day buckets (UTC): Nov 1 and Nov 2, 2026.
    final nov1 = DateTime.utc(2026, 11, 1).millisecondsSinceEpoch ~/ 1000;
    final nov2 = DateTime.utc(2026, 11, 2).millisecondsSinceEpoch ~/ 1000;
    final nov3 = DateTime.utc(2026, 11, 3).millisecondsSinceEpoch ~/ 1000;
    Map<String, dynamic> bucket(int start, int end, double cost) => {
      'start_time': start,
      'end_time': end,
      'results': [
        {
          'amount': {'value': cost},
        },
      ],
    };
    final costs = {
      'data': [bucket(nov1, nov2, 2.0), bucket(nov2, nov3, 1.0)],
    };

    test('pro-rates the anchor day and counts later days fully', () {
      // Anchored at Nov 1 12:00 UTC -> half of Nov 1 + all of Nov 2.
      final spent = UsageRepository.openAiCostSince(
        costs,
        DateTime.utc(2026, 11, 1, 12),
      );
      expect(spent, closeTo(2.0, 1e-9));
    });

    test('balance = anchor - spent; card shows balance', () {
      final profile = ApiProviderProfile(
        id: 'o',
        name: 'OpenAI',
        providerType: ProviderType.openaiOfficial,
        usageEndpoint: '/v1/organization/costs',
        balanceAnchor: BalanceAnchor(
          usd: 10,
          at: DateTime.utc(2026, 11, 1, 12),
        ),
      );
      final snap = UsageRepository().snapshotFromResponse(
        profile,
        ConnectionTestResult(
          statusCode: 200,
          latencyMs: 1,
          rawBody: '',
          headers: const {},
          json: costs,
        ),
      );
      expect(snap.balanceValue, closeTo(8.0, 1e-9));
      expect(snap.usedValue, closeTo(2.0, 1e-9));
      expect(snap.limitValue, 10);
      expect(snap.status, SnapshotStatus.healthy);
      expect(snap.errorMessage, startsWith('Estimated'));
    });

    test('anchor survives JSON round-trip', () {
      final profile = ApiProviderProfile(
        id: 'o',
        name: 'OpenAI',
        providerType: ProviderType.openaiOfficial,
        balanceAnchor: BalanceAnchor(usd: 12.5, at: DateTime.utc(2026, 11)),
      );
      final back = ApiProviderProfile.decode(profile.encode());
      expect(back.balanceAnchor?.usd, 12.5);
      expect(back.balanceAnchor?.at, DateTime.utc(2026, 11));
      expect(back.copyWith(clearBalanceAnchor: true).balanceAnchor, isNull);
    });
  });

  group('Amount scale (micro-units, cents)', () {
    // Real response from a USDC-billed router (amounts in micro-USDC).
    const microUsdc = {
      'currency': 'USDC',
      'network': 'solana-mainnet-beta',
      'decimals': 6,
      'deposited_micro_usdc': 0,
      'spent_micro_usdc': 2497369,
      'reserved_micro_usdc': 0,
      'refunded_micro_usdc': 0,
      'stripe_credit_micro': 2497369,
      'promotional_credit_micro': 0,
      'available_micro_usdc': 0,
    };
    const result = ConnectionTestResult(
      statusCode: 200,
      latencyMs: 597,
      rawBody: '',
      headers: {},
      json: microUsdc,
    );
    ApiProviderProfile profileWith(JsonMapping mapping) => ApiProviderProfile(
      id: 'u',
      name: 'USDC router',
      providerType: ProviderType.customBaseUrl,
      jsonMapping: mapping,
    );
    const paths = JsonMapping(
      usedPath: r'$.spent_micro_usdc',
      limitPath:
          r"$['deposited_micro_usdc','stripe_credit_micro','promotional_credit_micro']",
      balancePath: r'$.available_micro_usdc',
    );

    test('decimals read from the response turn micro-USDC into USD', () {
      final snap = UsageRepository().snapshotFromResponse(
        profileWith(paths.copyWith(decimalsPath: r'$.decimals')),
        result,
      );
      expect(snap.usedValue, closeTo(2.497369, 1e-12));
      expect(snap.limitValue, closeTo(2.497369, 1e-12)); // summed union
      expect(snap.balanceValue, 0);
      expect(snap.unit, UsageUnit.usd);
      expect(snap.status, SnapshotStatus.exhausted);
    });

    test('a fixed scale works without a decimals field', () {
      final snap = UsageRepository().snapshotFromResponse(
        profileWith(
          const JsonMapping(usedPath: r'$.spent_micro_usdc', decimals: 6),
        ),
        result,
      );
      expect(snap.usedValue, closeTo(2.497369, 1e-12));
    });

    test(
      'a missing or invalid decimals field falls back to the fixed scale',
      () {
        const mapping = JsonMapping(decimals: 2, decimalsPath: r'$.missing');
        expect(UsageRepository.effectiveDecimals(mapping, microUsdc), 2);
        expect(
          UsageRepository.effectiveDecimals(
            const JsonMapping(decimalsPath: r'$.currency'),
            microUsdc,
          ),
          0,
        );
        expect(
          UsageRepository.effectiveDecimals(
            const JsonMapping(decimalsPath: r'$.d'),
            {'d': 6.5},
          ),
          0,
        );
      },
    );

    test('unscaled mapping keeps raw values (backward compatible)', () {
      final snap = UsageRepository().snapshotFromResponse(
        profileWith(const JsonMapping(usedPath: r'$.spent_micro_usdc')),
        result,
      );
      expect(snap.usedValue, 2497369);
    });

    test('a typed budget is never scaled', () {
      final snap = UsageRepository().snapshotFromResponse(
        profileWith(
          const JsonMapping(
            usedPath: r'$.spent_micro_usdc',
            limitPath: '50',
            decimals: 6,
          ),
        ),
        result,
      );
      expect(snap.limitValue, 50);
      expect(snap.usedValue, closeTo(2.497369, 1e-12));
      expect(snap.usageRatio, closeTo(2.497369 / 50, 1e-12));
    });

    test(
      'mapping scale survives JSON round-trip; old backups default to 0',
      () {
        final profile = profileWith(
          paths.copyWith(decimals: 6, decimalsPath: r'$.decimals'),
        );
        final back = ApiProviderProfile.decode(profile.encode());
        expect(back.jsonMapping.decimals, 6);
        expect(back.jsonMapping.decimalsPath, r'$.decimals');
        final legacy = JsonMapping.fromJson({'usedPath': r'$.used'});
        expect(legacy.decimals, 0);
        expect(legacy.decimalsPath, '');
        expect(legacy.isScaled, isFalse);
        expect(JsonMapping.fromJson({'decimals': 99}).decimals, 0);
      },
    );

    test('suggests the decimals field when the response reports one', () {
      final suggestion = ValueScale.suggest(microUsdc);
      expect(suggestion?.decimals, 6);
      expect(suggestion?.path, r"$['decimals']");
      expect(
        UsageRepository.effectiveDecimals(
          JsonMapping(decimalsPath: suggestion!.path!),
          microUsdc,
        ),
        6,
      );
    });

    test('suggests a scale from field names, whole words only', () {
      expect(ValueScale.decimalsFromName('costMicros'), 6);
      expect(ValueScale.decimalsFromName(r'$.spent_micro_usdc'), 6);
      expect(ValueScale.decimalsFromName('amount_cents'), 2);
      expect(ValueScale.decimalsFromName('percent_used'), isNull);
      expect(ValueScale.decimalsFromName('microphone'), isNull);
      expect(
        ValueScale.suggest({
          'usage': {'total_cents': 1250},
          'percent': 40,
        })?.decimals,
        2,
      );
      expect(
        ValueScale.suggest(
          {'cost_cents': 1, 'spent_micros': 2},
          mappedPaths: [r'$.spent_micros'],
        )?.decimals,
        6,
      );
      expect(ValueScale.suggest({'used': 4.2, 'limit': 10}), isNull);
    });
  });
}
