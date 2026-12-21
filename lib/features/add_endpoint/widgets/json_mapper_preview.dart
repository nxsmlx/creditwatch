import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/units/value_scale.dart';
import '../../../data/models/api_profile_model.dart';
import '../../../data/repositories/usage_repository.dart';

/// Sentinel dropdown value: read the scale from a field in the response.
const _fromResponse = -1;

final _plain = NumberFormat('#,##0.########');

String _fmt(num value) => _plain.format(value);

/// Interactive RFC 9535 JSONPath mapping with live, scale-aware previews.
/// The fields are always editable; previews appear after Test Connection.
class JsonMapperPreview extends StatefulWidget {
  const JsonMapperPreview({
    super.key,
    required this.response,
    required this.usedController,
    required this.limitController,
    required this.balanceController,
    required this.resetController,
    required this.decimalsPathController,
    required this.decimals,
    required this.onDecimalsChanged,
    required this.onChanged,
    this.tested = true,
  });

  /// Decoded JSON from the last Test Connection, or null.
  final Object? response;

  /// False until Test Connection has run, so empty previews read as
  /// "not tested yet" instead of "no match".
  final bool tested;

  final TextEditingController usedController;
  final TextEditingController limitController;
  final TextEditingController balanceController;
  final TextEditingController resetController;
  final TextEditingController decimalsPathController;
  final int decimals;
  final ValueChanged<int> onDecimalsChanged;
  final VoidCallback onChanged;

  @override
  State<JsonMapperPreview> createState() => _JsonMapperPreviewState();
}

class _JsonMapperPreviewState extends State<JsonMapperPreview> {
  bool _suggestionDismissed = false;

  Object? get _response => widget.response;

  JsonMapping get _mapping => JsonMapping(
    usedPath: widget.usedController.text,
    limitPath: widget.limitController.text,
    balancePath: widget.balanceController.text,
    decimals: widget.decimals,
    decimalsPath: widget.decimalsPathController.text,
  );

  int get _effectiveDecimals =>
      UsageRepository.effectiveDecimals(_mapping, _response);

  double get _divisor => ValueScale.divisor(_effectiveDecimals);

  @override
  Widget build(BuildContext context) {
    final divisor = _divisor;
    final suggestion = _response == null || _mapping.isScaled
        ? null
        : ValueScale.suggest(
            _response,
            mappedPaths: [
              widget.usedController.text,
              widget.limitController.text,
              widget.balanceController.text,
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'JSONPath mapping',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          widget.tested && _response == null
              ? 'The response is not JSON, so values cannot be previewed. '
                    'Paths can still be typed.'
              : 'Type a path or choose a value from the response. Paths '
                    'matching several numbers (e.g. [*] or [\'a\',\'b\']) '
                    'are summed.',
          style: const TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 12),
        if (suggestion != null && !_suggestionDismissed)
          _ScaleSuggestionBanner(
            suggestion: suggestion,
            example: _exampleAmount(),
            onApply: () => _applySuggestion(suggestion),
            onDismiss: () => setState(() => _suggestionDismissed = true),
          ),
        _buildScaleField(),
        _MappingField(
          label: 'Current Usage',
          hint: r'$.data.total_usage',
          controller: widget.usedController,
          preview: _amountPreview(widget.usedController.text, divisor),
          tested: widget.tested,
          onPick: () => _pickValue(widget.usedController),
          onChanged: widget.onChanged,
        ),
        _MappingField(
          label: 'Total Limit',
          hint: r'$.data.hard_limit  or a budget: 50 / RM200',
          controller: widget.limitController,
          preview: _amountPreview(widget.limitController.text, divisor),
          tested: widget.tested,
          onPick: () => _pickValue(widget.limitController),
          onChanged: widget.onChanged,
        ),
        _MappingField(
          label: 'Remaining Balance',
          hint: r'$.data.remaining_balance',
          controller: widget.balanceController,
          preview: _amountPreview(widget.balanceController.text, divisor),
          tested: widget.tested,
          onPick: () => _pickValue(widget.balanceController),
          onChanged: widget.onChanged,
        ),
        _MappingField(
          label: 'Reset Timestamp',
          hint: r'$.rate_limit.reset_at',
          controller: widget.resetController,
          preview: _resetPreview(widget.resetController.text),
          tested: widget.tested,
          onPick: () => _pickValue(widget.resetController),
          onChanged: widget.onChanged,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- scale --

  Widget _buildScaleField() {
    final fromResponse = widget.decimalsPathController.text.trim().isNotEmpty;
    final selected = fromResponse ? _fromResponse : widget.decimals;
    final options = <int>[
      ...ValueScale.presets,
      if (!ValueScale.presets.contains(widget.decimals)) widget.decimals,
    ];
    final effective = _effectiveDecimals;
    final reported = fromResponse
        ? ValueScale.parseDecimals(
            UsageRepository.readValue(
              _response,
              widget.decimalsPathController.text,
            ),
          )
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int>(
            // Keyed so "Apply" on the suggestion updates the shown value.
            key: ValueKey('scale-$selected'),
            initialValue: selected,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Amount scale',
              helperText: effective == 0
                  ? 'Values are used exactly as returned.'
                  : 'Mapped amounts are divided by '
                        '${_fmt(ValueScale.divisor(effective))}.',
              helperMaxLines: 2,
            ),
            items: [
              for (final d in options)
                DropdownMenuItem(value: d, child: Text(ValueScale.label(d))),
              const DropdownMenuItem(
                value: _fromResponse,
                child: Text('Auto · from response field'),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              if (value == _fromResponse) {
                final found = ValueScale.suggest(_response)?.path;
                widget.decimalsPathController.text = found ?? r'$.decimals';
                final resolved = ValueScale.parseDecimals(
                  UsageRepository.readValue(
                    _response,
                    widget.decimalsPathController.text,
                  ),
                );
                widget.onDecimalsChanged(resolved ?? widget.decimals);
              } else {
                widget.decimalsPathController.clear();
                widget.onDecimalsChanged(value);
              }
            },
          ),
          if (fromResponse) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: widget.decimalsPathController,
              autocorrect: false,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              onChanged: (_) {
                final resolved = ValueScale.parseDecimals(
                  UsageRepository.readValue(
                    _response,
                    widget.decimalsPathController.text,
                  ),
                );
                // Remember the last good value as the offline fallback.
                if (resolved != null) {
                  widget.onDecimalsChanged(resolved);
                } else {
                  widget.onChanged();
                }
              },
              decoration: InputDecoration(
                labelText: 'Decimals field',
                hintText: r'$.decimals',
                helperMaxLines: 2,
                helperText: !widget.tested
                    ? 'Run Test Connection to preview. '
                          'Fallback: ${ValueScale.label(widget.decimals)}'
                    : reported != null
                    ? 'Preview: $reported → ÷ ${_fmt(ValueScale.divisor(reported))}'
                    : 'No whole number 0–${ValueScale.maxDecimals} here. '
                          'Using ${ValueScale.label(widget.decimals)}',
                helperStyle: TextStyle(
                  color: !widget.tested
                      ? AppTheme.muted
                      : reported != null
                      ? AppTheme.accent
                      : AppTheme.warning,
                ),
                suffixIcon: IconButton(
                  tooltip: 'Pick from response',
                  icon: const Icon(Icons.account_tree_outlined),
                  onPressed: () => _pickValue(widget.decimalsPathController),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _applySuggestion(ScaleSuggestion suggestion) {
    widget.decimalsPathController.text = suggestion.path ?? '';
    widget.onDecimalsChanged(suggestion.decimals);
  }

  /// A raw amount from the response to illustrate the suggested scale.
  num? _exampleAmount() {
    final entries = flattenJson(_response);
    bool usable(JsonEntry e) =>
        e.value is num &&
        e.value != 0 &&
        !e.path.toLowerCase().contains("'decimals'");
    for (final path in [
      widget.usedController.text,
      widget.balanceController.text,
      widget.limitController.text,
    ]) {
      final value = UsageRepository.readNumber(_response, path);
      if (path.trim().isNotEmpty && value != null && value != 0) return value;
    }
    final named = entries.where(
      (e) => usable(e) && ValueScale.decimalsFromName(e.path) != null,
    );
    if (named.isNotEmpty) return named.first.value as num;
    final any = entries.where(usable);
    return any.isEmpty ? null : any.first.value as num;
  }

  // ------------------------------------------------------------- previews --

  String? _amountPreview(String path, double divisor) {
    final text = path.trim();
    if (text.isEmpty) return null;
    final constant = double.tryParse(text);
    if (constant != null) return '${_fmt(constant)} (fixed budget, not scaled)';
    final myr = RegExp(
      r'^(?:RM|MYR)\s*([0-9][0-9,]*(?:\.[0-9]+)?)$|^([0-9][0-9,]*(?:\.[0-9]+)?)\s*(?:RM|MYR)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (myr != null) {
      return 'RM${myr.group(1) ?? myr.group(2)} (fixed budget, converted to USD at current rate)';
    }
    final matches = UsageRepository.readValues(_response, text);
    if (matches.isEmpty) return null;
    final raw = UsageRepository.readNumber(_response, text);
    if (raw == null) {
      return matches.length == 1
          ? '${matches.first} (not a number)'
          : '${matches.length} matches, none numeric';
    }
    final summed = matches.length > 1 ? ' · sum of ${matches.length}' : '';
    if (divisor == 1 || raw == 0) return '${_fmt(raw)}$summed';
    return '${_fmt(raw / divisor)} · raw ${_fmt(raw)}$summed';
  }

  String? _resetPreview(String path) {
    final raw = UsageRepository.readValue(_response, path);
    if (raw == null) return null;
    final date = UsageRepository.readDate(_response, path);
    if (date == null) return '$raw (not a date)';
    final local = DateFormat('yyyy-MM-dd HH:mm').format(date.toLocal());
    return '$raw → $local';
  }

  // --------------------------------------------------------------- picker --

  Future<void> _pickValue(TextEditingController controller) async {
    final entries = flattenJson(_response);
    if (entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.tested
                ? 'No values to pick: the response has no JSON fields.'
                : 'Run Test Connection first to pick values from the response.',
          ),
        ),
      );
      return;
    }
    final divisor = _divisor;
    final scalesAmounts =
        controller != widget.resetController &&
        controller != widget.decimalsPathController &&
        divisor != 1;
    final selected = await showModalBottomSheet<JsonEntry>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        minChildSize: .35,
        maxChildSize: .95,
        builder: (context, scrollController) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Select response value',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final value = entry.value;
                  return ListTile(
                    dense: true,
                    title: Text(
                      entry.path,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                    subtitle: Text(
                      scalesAmounts && value is num
                          ? '${_fmt(value)}  →  ${_fmt(value / divisor)}'
                          : value.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(context, entry),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    controller.text = selected.path;
    if (controller == widget.decimalsPathController) {
      final resolved = ValueScale.parseDecimals(selected.value);
      if (resolved != null) {
        widget.onDecimalsChanged(resolved);
        return;
      }
    }
    widget.onChanged();
  }
}

List<JsonEntry> flattenJson(Object? root) {
  final entries = <JsonEntry>[];
  void visit(Object? value, String path) {
    if (entries.length >= 250) return;
    if (value is Map) {
      value.forEach((key, child) {
        final escaped = key
            .toString()
            .replaceAll(r'\', r'\\')
            .replaceAll("'", r"\'");
        visit(child, "$path['$escaped']");
      });
    } else if (value is List) {
      for (var index = 0; index < value.length; index++) {
        visit(value[index], '$path[$index]');
      }
    } else {
      entries.add(JsonEntry(path, value));
    }
  }

  if (root != null) visit(root, r'$');
  return entries;
}

class _ScaleSuggestionBanner extends StatelessWidget {
  const _ScaleSuggestionBanner({
    required this.suggestion,
    required this.example,
    required this.onApply,
    required this.onDismiss,
  });

  final ScaleSuggestion suggestion;
  final num? example;
  final VoidCallback onApply;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final divisor = ValueScale.divisor(suggestion.decimals);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withValues(alpha: .35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.straighten, size: 18, color: AppTheme.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Amounts look scaled. ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text:
                            '${suggestion.reason} Divide by ${_fmt(divisor)}?',
                      ),
                      if (example != null)
                        TextSpan(
                          text:
                              '\n${_fmt(example!)}  →  ${_fmt(example! / divisor)}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            color: AppTheme.text,
                          ),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: onDismiss, child: const Text('Keep as is')),
              const SizedBox(width: 4),
              TextButton(
                onPressed: onApply,
                style: TextButton.styleFrom(foregroundColor: AppTheme.accent),
                child: Text('Apply ÷ ${_fmt(divisor)}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MappingField extends StatelessWidget {
  const _MappingField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.preview,
    required this.tested,
    required this.onPick,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final String? preview;
  final bool tested;
  final VoidCallback onPick;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final hasPath = controller.text.trim().isNotEmpty;
    final matched = preview != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        autocorrect: false,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperMaxLines: 2,
          helperText: !hasPath
              ? 'Optional'
              : matched
              ? 'Preview: $preview'
              : tested
              ? 'No match in response'
              : 'Run Test Connection to preview',
          helperStyle: TextStyle(
            color: !hasPath || (!matched && !tested)
                ? AppTheme.muted
                : matched
                ? AppTheme.accent
                : AppTheme.warning,
          ),
          suffixIcon: IconButton(
            tooltip: 'Pick from response',
            icon: const Icon(Icons.account_tree_outlined),
            onPressed: onPick,
          ),
        ),
      ),
    );
  }
}

class JsonEntry {
  const JsonEntry(this.path, this.value);
  final String path;
  final Object? value;
}

/// Full-width raw response viewer, kept separate for reuse in test results.
class RawJsonPreview extends StatelessWidget {
  const RawJsonPreview({super.key, required this.raw});

  final String raw;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxHeight: 280),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF070C13),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppTheme.elevated),
    ),
    child: SingleChildScrollView(
      child: SelectableText(
        raw,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          height: 1.45,
          color: Color(0xFFB7D5CE),
        ),
      ),
    ),
  );
}

String jsonForClipboard(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);
