import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/currency/currency_service.dart';
import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/api_profile_model.dart';
import '../../data/presets/provider_presets.dart';
import '../../data/repositories/usage_repository.dart';
import 'widgets/json_mapper_preview.dart';

class AddEndpointScreen extends ConsumerStatefulWidget {
  const AddEndpointScreen({super.key, this.profile});

  final ApiProviderProfile? profile;

  @override
  ConsumerState<AddEndpointScreen> createState() => _AddEndpointScreenState();
}

class _AddEndpointScreenState extends ConsumerState<AddEndpointScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _baseUrl = TextEditingController();
  final _teamId = TextEditingController();
  final _endpoint = TextEditingController();
  final _apiKey = TextEditingController();
  final _headers = TextEditingController();
  final _body = TextEditingController();
  final _usedPath = TextEditingController();
  final _limitPath = TextEditingController();
  final _balancePath = TextEditingController();
  final _resetPath = TextEditingController();
  final _decimalsPath = TextEditingController();
  int _decimals = 0;
  final _dailyReset = TextEditingController();
  final _rollingHours = TextEditingController();
  final _balance = TextEditingController();
  BalanceAnchor? _anchor;

  late ProviderType _type;
  late HttpVerb _method;
  late ResetMode _resetMode;
  late ProfileCategory _category;
  late UsageUnit _unit;
  String _presetNote = '';
  ConnectionTestResult? _testResult;
  bool _testing = false;
  bool _saving = false;
  bool _obscureKey = true;

  bool get _isWeb => _type == ProviderType.webSession;

  bool get _isOpenAiCosts =>
      _type == ProviderType.openaiOfficial &&
      _endpoint.text.contains('/organization/costs');

  bool get _needsTeamId =>
      _endpoint.text.contains('{team_id}') ||
      _baseUrl.text.contains('{team_id}');

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    if (profile != null) {
      _load(profile);
    } else {
      _type = ProviderType.customBaseUrl;
      _method = HttpVerb.get;
      _resetMode = ResetMode.headerAuto;
      _category = ProfileCategory.api;
      _unit = UsageUnit.usd;
      _name.text = 'My Custom API';
      _dailyReset.text = '00:00';
      _rollingHours.text = '5';
    }
  }

  void _load(ApiProviderProfile profile) {
    _type = profile.providerType;
    _method = profile.method;
    _resetMode = profile.resetConfig.mode;
    _category = profile.category;
    _unit = profile.lastSnapshot.unit;
    _presetNote = ProviderPresets.descriptionFor(profile);
    _name.text = profile.name;
    _baseUrl.text = profile.baseUrl;
    _endpoint.text = profile.usageEndpoint;
    _teamId.text = profile.teamId;
    _headers.text = profile.customHeaders.entries
        .where((entry) => entry.key != ApiProviderProfile.teamIdHeader)
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
    _body.text = profile.requestBody;
    _usedPath.text = profile.jsonMapping.usedPath;
    _limitPath.text = profile.jsonMapping.limitPath;
    _balancePath.text = profile.jsonMapping.balancePath;
    _resetPath.text = profile.jsonMapping.resetTimestampPath;
    _decimals = profile.jsonMapping.decimals;
    _decimalsPath.text = profile.jsonMapping.decimalsPath;
    _dailyReset.text = profile.resetConfig.dailyResetTimeUtc;
    _rollingHours.text = profile.resetConfig.rollingHours.toString();
    _anchor = profile.balanceAnchor;
    _balance.text = _anchor == null ? '' : _anchor!.usd.toStringAsFixed(2);
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _baseUrl,
      _teamId,
      _endpoint,
      _apiKey,
      _headers,
      _body,
      _usedPath,
      _limitPath,
      _balancePath,
      _resetPath,
      _decimalsPath,
      _dailyReset,
      _rollingHours,
      _balance,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.profile == null ? 'Add Endpoint' : 'Edit Endpoint'),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(
              widget.profile == null ? 'Save Endpoint' : 'Save Changes',
            ),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (widget.profile == null) ...[
              FilledButton.tonalIcon(
                onPressed: _showPresets,
                icon: const Icon(Icons.bolt_rounded),
                label: const Text('Choose a provider preset'),
              ),
              const SizedBox(height: 18),
            ],
            if (_presetNote.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _InfoBanner(text: _presetNote),
              ),
            _sectionTitle('Profile'),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Profile name'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a profile name'
                  : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<ProfileCategory>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: ProfileCategory.values
                        .map(
                          (category) => DropdownMenuItem(
                            value: category,
                            child: Text(category.name.toUpperCase()),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _category = value!),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<UsageUnit>(
                    initialValue: _unit,
                    decoration: const InputDecoration(labelText: 'Unit'),
                    items: UsageUnit.values
                        .map(
                          (unit) => DropdownMenuItem(
                            value: unit,
                            child: Text(unit.name.toUpperCase()),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _unit = value!),
                  ),
                ),
              ],
            ),
            if (!_isWeb) ...[
              const SizedBox(height: 24),
              _sectionTitle('Connection'),
              TextFormField(
                controller: _baseUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'https://api.example.com/v1',
                ),
                validator: _validateUrl,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _endpoint,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Usage endpoint path',
                  hintText: '/dashboard/billing/usage',
                  helperText:
                      'Placeholders: {team_id} {month_start} {day_start} {now} (Unix s), {month_start_date} {today} (YYYY-MM-DD), UTC',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<HttpVerb>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'HTTP method'),
                items: const [
                  DropdownMenuItem(value: HttpVerb.get, child: Text('GET')),
                  DropdownMenuItem(value: HttpVerb.post, child: Text('POST')),
                ],
                onChanged: (value) => setState(() => _method = value!),
              ),
              if (_needsTeamId) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _teamId,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: _type == ProviderType.xai
                        ? 'Team ID (optional \u2014 auto-detected)'
                        : 'Team ID',
                    hintText: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
                    helperText: _type == ProviderType.xai
                        ? 'Leave empty: detected from your Management key.'
                        : 'Replaces {team_id} in the path.',
                    helperMaxLines: 2,
                  ),
                  validator: (value) =>
                      _type != ProviderType.xai &&
                          _needsTeamId &&
                          (value == null || value.trim().isEmpty)
                      ? 'Team ID is required for this endpoint'
                      : null,
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _apiKey,
                obscureText: _obscureKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: _type == ProviderType.xai && _needsTeamId
                      ? 'xAI Management key'
                      : 'Bearer API key',
                  hintText: widget.profile == null
                      ? null
                      : 'Leave blank to keep stored key',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    icon: Icon(
                      _obscureKey ? Icons.visibility : Icons.visibility_off,
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Stored encrypted with Android Keystore. Never included in backups.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _headers,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Custom headers (optional)',
                  hintText: 'X-Custom-Header: value\nAnother-Header: value',
                  alignLabelWithHint: true,
                ),
                validator: _validateHeaders,
              ),
              if (_method == HttpVerb.post) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _body,
                  maxLines: 4,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'POST JSON body (optional)',
                    hintText: '{"model":"..."}',
                    alignLabelWithHint: true,
                  ),
                  validator: _validateBody,
                ),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(64, 48),
                  foregroundColor: AppTheme.accent,
                  side: const BorderSide(color: AppTheme.accent),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _testing ? null : _testConnection,
                icon: _testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check_rounded),
                label: Text(_testing ? 'Testing…' : 'Test Connection'),
              ),
              if (_testResult != null) ..._buildTestResult(),
              const SizedBox(height: 18),
              JsonMapperPreview(
                response: _testResult?.json,
                tested: _testResult != null,
                usedController: _usedPath,
                limitController: _limitPath,
                balanceController: _balancePath,
                resetController: _resetPath,
                decimalsPathController: _decimalsPath,
                decimals: _decimals,
                onDecimalsChanged: (value) => setState(() => _decimals = value),
                onChanged: () => setState(() {}),
              ),
              if (_testResult != null) ..._buildResponseHeaders(),
            ],
            if (_isOpenAiCosts) ..._buildBalanceSection(),
            const SizedBox(height: 24),
            _sectionTitle('Reset Time'),
            DropdownButtonFormField<ResetMode>(
              initialValue: _resetMode,
              decoration: const InputDecoration(
                labelText: 'Reset detection mode',
              ),
              items: const [
                DropdownMenuItem(
                  value: ResetMode.headerAuto,
                  child: Text('Auto — headers / mapped timestamp'),
                ),
                DropdownMenuItem(
                  value: ResetMode.fixedDaily,
                  child: Text('Fixed daily'),
                ),
                DropdownMenuItem(
                  value: ResetMode.rollingWindow,
                  child: Text('Rolling window'),
                ),
              ],
              onChanged: (value) => setState(() => _resetMode = value!),
            ),
            if (_resetMode == ResetMode.fixedDaily) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _dailyReset,
                decoration: const InputDecoration(
                  labelText: 'Daily reset time (UTC)',
                  hintText: '00:00',
                  helperText:
                      'Use 00:00 for 08:00 Malaysia Time (MYT / UTC+8).',
                ),
                validator: (value) =>
                    RegExp(r'^([01]?\d|2[0-3]):[0-5]\d$').hasMatch(value ?? '')
                    ? null
                    : 'Use 24-hour HH:mm format',
              ),
            ],
            if (_resetMode == ResetMode.rollingWindow) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _rollingHours,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Rolling window (hours)',
                  helperText:
                      'Common examples: Claude Pro 5h, ChatGPT Plus 3h.',
                ),
                validator: (value) {
                  final hours = int.tryParse(value ?? '');
                  return hours == null || hours < 1 || hours > 168
                      ? 'Enter 1–168 hours'
                      : null;
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTestResult() {
    final result = _testResult!;
    return [
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Chip(
            avatar: Icon(
              result.isSuccess ? Icons.check_circle : Icons.error,
              size: 16,
              color: result.isSuccess ? AppTheme.accent : AppTheme.danger,
            ),
            label: Text('HTTP ${result.statusCode}'),
          ),
          Chip(label: Text('${result.latencyMs} ms')),
          if (result.detectedResetAt != null)
            Chip(
              label: Text(
                'Reset header: ${result.detectedResetAt!.toLocal().toIso8601String()}',
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      const Text(
        'Raw JSON Response',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      RawJsonPreview(raw: result.rawBody),
    ];
  }

  List<Widget> _buildResponseHeaders() {
    final result = _testResult!;
    return [
      if (result.flattenedHeaders.isNotEmpty) ...[
        const SizedBox(height: 18),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Response headers'),
          subtitle: const Text('Rate-limit headers are detected automatically'),
          children: result.flattenedHeaders.entries
              .map(
                (entry) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.key, style: const TextStyle(fontSize: 12)),
                  subtitle: Text(
                    entry.value,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    ];
  }

  List<Widget> _buildBalanceSection() {
    final fx = ref.watch(currencyProvider).value ?? const CurrencySettings();
    final anchor = _anchor;
    return [
      const SizedBox(height: 24),
      _sectionTitle('Current balance (estimated)'),
      const _InfoBanner(
        text:
            'OpenAI has no balance API. Copy the credit balance from '
            'platform.openai.com \u2192 Settings \u2192 Billing. CREDITWATCH '
            'subtracts costs reported since then. Update it after each top-up.',
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _balance,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Balance shown on OpenAI Billing (USD)',
          hintText: 'e.g. 10.00',
          prefixText: r'$ ',
          helperText: anchor == null
              ? 'Empty = show monthly spend instead of balance.'
              : 'Recorded ${anchor.at.toLocal().toString().substring(0, 16)}'
                    ' \u00b7 \u2248 ${fx.format(anchor.usd)}',
        ),
        validator: (value) {
          final text = (value ?? '').trim();
          if (text.isEmpty) return null;
          final v = double.tryParse(text.replaceAll(',', '.'));
          return v == null || v < 0 ? 'Enter a positive USD amount' : null;
        },
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('I just checked \u2014 set now'),
              onPressed: () {
                final v = double.tryParse(
                  _balance.text.trim().replaceAll(',', '.'),
                );
                if (v == null || v < 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter the balance first')),
                  );
                  return;
                }
                setState(
                  () => _anchor = BalanceAnchor(
                    usd: v,
                    at: DateTime.now().toUtc(),
                  ),
                );
              },
            ),
          ),
          if (anchor != null) ...[
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Stop tracking balance',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() {
                _anchor = null;
                _balance.clear();
              }),
            ),
          ],
        ],
      ),
    ];
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      title,
      style: const TextStyle(
        color: AppTheme.accent,
        fontWeight: FontWeight.w800,
        fontSize: 13,
        letterSpacing: .5,
      ),
    ),
  );

  Future<void> _showPresets() async {
    final selected = await showModalBottomSheet<ApiProviderProfile>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        maxChildSize: .95,
        builder: (context, scrollController) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Provider presets',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: ProviderPresets.all.length,
                itemBuilder: (context, index) {
                  final preset = ProviderPresets.all[index];
                  return ListTile(
                    leading: Icon(
                      preset.providerType == ProviderType.webSession
                          ? Icons.language_rounded
                          : Icons.api_rounded,
                      color: AppTheme.accent,
                    ),
                    title: Text(preset.name),
                    subtitle: Text(
                      ProviderPresets.descriptionFor(preset),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(context, preset),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (selected != null) {
      setState(() {
        _load(ProviderPresets.clean(selected));
        _presetNote = ProviderPresets.descriptionFor(selected);
        _testResult = null;
      });
    }
  }

  ApiProviderProfile _buildProfile() {
    final existing = widget.profile;
    final profile = ApiProviderProfile(
      id: existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      providerType: _type,
      baseUrl: _baseUrl.text.trim(),
      usageEndpoint: _endpoint.text.trim(),
      method: _method,
      customHeaders: _parseHeaders(),
      requestBody: _body.text.trim(),
      category: _category,
      resetConfig: ResetConfig(
        mode: _resetMode,
        dailyResetTimeUtc: _dailyReset.text.trim(),
        rollingHours: int.tryParse(_rollingHours.text) ?? 5,
        lastResetTime: existing?.resetConfig.lastResetTime,
      ),
      jsonMapping: JsonMapping(
        usedPath: _usedPath.text.trim(),
        limitPath: _limitPath.text.trim(),
        balancePath: _balancePath.text.trim(),
        resetTimestampPath: _resetPath.text.trim(),
        decimals: _decimals,
        decimalsPath: _decimalsPath.text.trim(),
      ),
      lastSnapshot: (existing?.lastSnapshot ?? const UsageSnapshot()).copyWith(
        unit: _unit,
      ),
      enabled: existing?.enabled ?? true,
      refreshEnabled: existing?.refreshEnabled ?? true,
      balanceAnchor: _isOpenAiCosts ? _anchor : null,
    );
    return profile;
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final result = await ref
          .read(usageRepositoryProvider)
          .testConnection(_buildProfile(), apiKey: _apiKey.text);
      if (mounted) setState(() => _testResult = result);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(DioClient.readableError(error)),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isOpenAiCosts) {
      final v = double.tryParse(_balance.text.trim().replaceAll(',', '.'));
      if (_balance.text.trim().isEmpty) {
        _anchor = null;
      } else if (v != null && (_anchor == null || _anchor!.usd != v)) {
        _anchor = BalanceAnchor(usd: v, at: DateTime.now().toUtc());
      }
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(profilesProvider.notifier)
          .save(
            _buildProfile(),
            apiKey: _isWeb || _apiKey.text.trim().isEmpty ? null : _apiKey.text,
          );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile saved. Pull down to refresh.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Map<String, String> _parseHeaders() {
    final result = <String, String>{
      if (_teamId.text.trim().isNotEmpty)
        ApiProviderProfile.teamIdHeader: _teamId.text.trim(),
    };
    for (final line in _headers.text.split('\n')) {
      if (line.trim().isEmpty) continue;
      final index = line.indexOf(':');
      if (index > 0) {
        result[line.substring(0, index).trim()] = line
            .substring(index + 1)
            .trim();
      }
    }
    return result;
  }

  String? _validateHeaders(String? value) {
    for (final line in (value ?? '').split('\n')) {
      if (line.trim().isNotEmpty && !line.contains(':')) {
        return 'Each header must be formatted as Name: Value';
      }
    }
    return null;
  }

  String? _validateBody(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      jsonDecode(value);
      return null;
    } catch (_) {
      return 'Enter valid JSON for the POST request body';
    }
  }

  String? _validateUrl(String? value) {
    if (_isWeb) return null;
    final uri = Uri.tryParse(value?.trim() ?? '');
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        !['http', 'https'].contains(uri.scheme)) {
      return 'Enter a valid absolute http(s) Base URL';
    }
    return null;
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppTheme.secondary.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppTheme.secondary.withValues(alpha: .25)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 18, color: AppTheme.secondary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: AppTheme.muted),
          ),
        ),
      ],
    ),
  );
}
