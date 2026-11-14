import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/repositories/usage_repository.dart';

/// Raw JSON preview plus interactive RFC 9535 JSONPath mapping.
class JsonMapperPreview extends StatelessWidget {
  const JsonMapperPreview({
    super.key,
    required this.response,
    required this.usedController,
    required this.limitController,
    required this.balanceController,
    required this.resetController,
    required this.onChanged,
  });

  final Object? response;
  final TextEditingController usedController;
  final TextEditingController limitController;
  final TextEditingController balanceController;
  final TextEditingController resetController;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    if (response == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Text(
          'The response is not valid JSON. Raw text is shown above; JSONPath mapping requires a JSON response.',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      );
    }
    final entries = flattenJson(response);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'JSONPath mapping',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Type a path or choose a value from the response. Paths matching several numbers (e.g. [*]) are summed.',
          style: TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 10),
        _MappingField(
          label: 'Current Usage',
          hint: r'$.data.total_usage',
          controller: usedController,
          preview: _numericPreview(usedController.text),
          onPick: () => _pickValue(context, usedController),
          onChanged: onChanged,
        ),
        _MappingField(
          label: 'Total Limit',
          hint: r'$.data.hard_limit  or a budget: 50 / RM200',
          controller: limitController,
          preview: _numericPreview(limitController.text),
          onPick: () => _pickValue(context, limitController),
          onChanged: onChanged,
        ),
        _MappingField(
          label: 'Remaining Balance',
          hint: r'$.data.remaining_balance',
          controller: balanceController,
          preview: _numericPreview(balanceController.text),
          onPick: () => _pickValue(context, balanceController),
          onChanged: onChanged,
        ),
        _MappingField(
          label: 'Reset Timestamp',
          hint: r'$.rate_limit.reset_at',
          controller: resetController,
          preview: UsageRepository.readValue(response, resetController.text),
          onPick: () => _pickValue(context, resetController),
          onChanged: onChanged,
        ),
        if (entries.isEmpty)
          const Text('No scalar values found in this response.'),
      ],
    );
  }

  /// Shows the summed value when a path matches several numbers.
  Object? _numericPreview(String path) {
    if (path.trim().isEmpty) return null;
    final constant = double.tryParse(path.trim());
    if (constant != null) return '$constant USD (fixed budget)';
    final myr = RegExp(
      r'^(?:RM|MYR)\s*([0-9][0-9,]*(?:\.[0-9]+)?)$|^([0-9][0-9,]*(?:\.[0-9]+)?)\s*(?:RM|MYR)$',
      caseSensitive: false,
    ).firstMatch(path.trim());
    if (myr != null) {
      return 'RM${myr.group(1) ?? myr.group(2)} (fixed budget, converted to USD at current rate)';
    }
    final matches = UsageRepository.readValues(response, path);
    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;
    final total = UsageRepository.readNumber(response, path);
    return total == null
        ? '${matches.length} matches, none numeric'
        : '${total.toStringAsFixed(4)} (sum of ${matches.length} matches)';
  }

  Future<void> _pickValue(
    BuildContext context,
    TextEditingController controller,
  ) async {
    final entries = flattenJson(response);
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
                      entry.value.toString(),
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
    if (selected != null) {
      controller.text = selected.path;
      onChanged();
    }
  }

  static List<JsonEntry> flattenJson(Object? root) {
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

    visit(root, r'$');
    return entries;
  }
}

class _MappingField extends StatelessWidget {
  const _MappingField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.preview,
    required this.onPick,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final Object? preview;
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
          helperText: !hasPath
              ? 'Optional'
              : matched
              ? 'Preview: $preview'
              : 'No match in response',
          helperStyle: TextStyle(
            color: !hasPath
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
