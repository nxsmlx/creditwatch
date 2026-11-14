import 'package:uuid/uuid.dart';

import '../models/api_profile_model.dart';

class ProviderPresets {
  ProviderPresets._();

  static final List<ApiProviderProfile> all = [
    _preset(
      name: 'OpenAI Official (Admin key)',
      type: ProviderType.openaiOfficial,
      baseUrl: 'https://api.openai.com',
      endpoint: '/v1/organization/costs?start_time={month_start}&limit=31',
      note:
          'Requires an Admin key (sk-admin-…). OpenAI has no balance API: enter the balance from Billing once, and CREDITWATCH estimates what remains by subtracting costs since then.',
      mapping: const JsonMapping(
        usedPath: r'$.data[*].results[*].amount.value',
      ),
      unit: UsageUnit.usd,
    ),
    _preset(
      name: 'OpenRouter',
      type: ProviderType.openRouter,
      baseUrl: 'https://openrouter.ai',
      endpoint: '/api/v1/auth/key',
      note: 'Reads key limit and usage. remaining balance = limit - usage.',
      mapping: const JsonMapping(
        usedPath: r'$.data.usage',
        limitPath: r'$.data.limit',
      ),
    ),
    _preset(
      name: 'GripHub Router',
      type: ProviderType.customBaseUrl,
      baseUrl: 'https://griphubrouter.web.id',
      endpoint: '/v1/credits',
      note:
          'Reads the real credit balance and usage reported by GripHub Router. Values are credits, not USD. Top-up expiry dates are shown in the raw response, not treated as a usage reset.',
      mapping: const JsonMapping(
        usedPath: r'$.balance.used',
        limitPath: r'$.balance.limit',
        balancePath: r'$.balance.remaining',
      ),
      unit: UsageUnit.credits,
    ),
    _preset(
      name: 'DeepSeek API',
      type: ProviderType.deepSeek,
      baseUrl: 'https://api.deepseek.com',
      endpoint: '/user/balance',
      note:
          'Sums balances across available currencies. Leave mapping empty to use the built-in parser.',
    ),
    _preset(
      name: 'Grok / xAI — Credit balance',
      type: ProviderType.xai,
      baseUrl: 'https://management-api.x.ai',
      endpoint: '/v1/billing/teams/{team_id}/prepaid/balance',
      note:
          'Shows prepaid credit remaining. Needs a MANAGEMENT key (console.x.ai → Settings → Management Keys), not the normal xai-… key. Team ID is detected automatically.',
      unit: UsageUnit.usd,
    ),
    _preset(
      name: 'Grok / xAI — API key status',
      type: ProviderType.xai,
      baseUrl: 'https://api.x.ai',
      endpoint: '/v1/api-key',
      note:
          'Only checks that a normal xai-… key is active. It CANNOT show balance; use "Credit balance" for that.',
      unit: UsageUnit.usd,
    ),
    _preset(
      name: 'Anthropic',
      type: ProviderType.anthropic,
      baseUrl: 'https://api.anthropic.com',
      endpoint: '/v1/messages/count_tokens',
      method: HttpVerb.post,
      note:
          'Sends a minimal request to inspect Anthropic rate-limit headers. API credit totals are not publicly exposed by this endpoint.',
      requestBody:
          '{"model":"claude-3-5-haiku-latest","messages":[{"role":"user","content":"Hi"}]}',
      mode: ResetMode.headerAuto,
    ),
    _preset(
      name: 'Google Gemini',
      type: ProviderType.gemini,
      baseUrl: 'https://generativelanguage.googleapis.com',
      endpoint: '/v1beta/models',
      note:
          'Checks credentials and reads available rate-limit headers. Gemini billing is managed in Google Cloud.',
      mode: ResetMode.headerAuto,
    ),
    _preset(
      name: 'Codex / Custom',
      type: ProviderType.customBaseUrl,
      baseUrl: 'https://api.openai.com',
      endpoint: '/v1/organization/costs?start_time={month_start}&limit=31',
      note:
          'Codex subscription quotas are not a public billing API. Configure a compatible gateway or use rolling web-session tracking.',
    ),
    _preset(
      name: 'Claude Pro (Web session)',
      type: ProviderType.webSession,
      unit: UsageUnit.messages,
      category: ProfileCategory.web,
      mode: ResetMode.rollingWindow,
      hours: 5,
      note:
          'Manual rolling-window timer. Start a window when a session begins; no credentials or web scraping required.',
    ),
    _preset(
      name: 'ChatGPT Plus (Web session)',
      type: ProviderType.webSession,
      unit: UsageUnit.messages,
      category: ProfileCategory.web,
      mode: ResetMode.rollingWindow,
      hours: 3,
      note: 'Manual rolling-window timer for subscription message limits.',
    ),
    _preset(
      name: 'Custom Base URL',
      type: ProviderType.customBaseUrl,
      note:
          'OneAPI, New API, LiteLLM, proxy, free tier, or any JSON usage endpoint.',
    ),
  ];

  static ApiProviderProfile _preset({
    required String name,
    required ProviderType type,
    String baseUrl = '',
    String endpoint = '',
    HttpVerb method = HttpVerb.get,
    String note = '',
    JsonMapping mapping = const JsonMapping(),
    String requestBody = '',
    ResetMode mode = ResetMode.headerAuto,
    int hours = 5,
    ProfileCategory category = ProfileCategory.api,
    String unitNote = '',
    UsageUnit unit = UsageUnit.usd,
  }) => ApiProviderProfile(
    id: const Uuid().v4(),
    name: name,
    providerType: type,
    baseUrl: baseUrl,
    usageEndpoint: endpoint,
    method: method,
    jsonMapping: mapping,
    requestBody: requestBody,
    resetConfig: ResetConfig(mode: mode, rollingHours: hours),
    category: category,
    lastSnapshot: UsageSnapshot(unit: unit),
    // These strings are looked up by UI via [descriptionFor].
    customHeaders: {
      if (note.isNotEmpty) 'X-AI-Pulse-Note': note,
      if (unitNote.isNotEmpty) 'X-AI-Pulse-Unit-Note': unitNote,
    },
  );

  static bool needsTeamId(ApiProviderProfile profile) =>
      profile.rawRequestUrl.contains('{team_id}');

  static String descriptionFor(ApiProviderProfile preset) =>
      preset.customHeaders['X-AI-Pulse-Note'] ?? '';

  /// Strips internal UI notes before a preset becomes an editable profile.
  static ApiProviderProfile clean(ApiProviderProfile preset) {
    final headers = Map<String, String>.from(preset.customHeaders)
      ..removeWhere(
        (key, _) =>
            key.startsWith('X-AI-Pulse-') &&
            key != ApiProviderProfile.teamIdHeader,
      );
    return preset.copyWith(customHeaders: headers);
  }
}
