import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/storage/profile_database.dart';

enum AuditLevel { info, ok, warn, error }

/// One real app event. Never invented: only sync results, user actions and
/// threshold alerts are recorded.
class AuditEvent {
  const AuditEvent({
    required this.at,
    required this.message,
    this.level = AuditLevel.info,
  });

  final DateTime at;
  final String message;
  final AuditLevel level;

  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'm': message,
    'l': level.name,
  };

  static AuditEvent fromJson(Map<String, dynamic> json) => AuditEvent(
    at: DateTime.parse(json['at'] as String).toUtc(),
    message: json['m'] as String? ?? '',
    level: AuditLevel.values.asNameMap()[json['l']] ?? AuditLevel.info,
  );
}

/// Ring buffer of the last 200 real events, persisted in the local DB.
/// The "Live audit log" tab reads only this — no synthetic traffic.
class AuditLogService {
  AuditLogService._();

  static final instance = AuditLogService._();
  static const _key = 'audit_log';
  static const maxEvents = 200;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  List<AuditEvent> _cache = const [];

  Future<List<AuditEvent>> events() async {
    if (_cache.isNotEmpty) return _cache;
    final raw = await ProfileDatabase.instance.getSetting(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      _cache = (jsonDecode(raw) as List)
          .map((e) => AuditEvent.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {
      _cache = const [];
    }
    return _cache;
  }

  Future<void> add(
    String message, {
    AuditLevel level = AuditLevel.info,
    DateTime? at,
  }) async {
    final list = [...await events()];
    list.insert(
      0,
      AuditEvent(
        at: at ?? DateTime.now().toUtc(),
        message: message,
        level: level,
      ),
    );
    _cache = list.take(maxEvents).toList();
    revision.value++;
    await ProfileDatabase.instance.setSetting(
      _key,
      jsonEncode(_cache.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clear() async {
    _cache = const [];
    revision.value++;
    await ProfileDatabase.instance.setSetting(_key, '[]');
  }
}
