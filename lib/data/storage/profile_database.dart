import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/api_profile_model.dart';

/// Local-only sqflite store. No profile data ever leaves the device except
/// when the user explicitly exports a keyless backup.
class ProfileDatabase {
  ProfileDatabase._();

  static final instance = ProfileDatabase._();

  Database? _database;

  Future<Database> get database async => _database ??= await openDatabase(
    p.join(await getDatabasesPath(), 'ai_pulse.db'),
    version: 1,
    onCreate: (db, version) async {
      await db.execute('''
            CREATE TABLE profiles (
              id TEXT PRIMARY KEY,
              payload TEXT NOT NULL,
              enabled INTEGER NOT NULL DEFAULT 1,
              updated_at TEXT
            )
          ''');
      await db.execute('''
            CREATE TABLE usage_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              profile_id TEXT NOT NULL,
              payload TEXT NOT NULL,
              recorded_at TEXT NOT NULL,
              FOREIGN KEY(profile_id) REFERENCES profiles(id) ON DELETE CASCADE
            )
          ''');
      await db.execute(
        'CREATE INDEX idx_history_profile_time ON usage_history(profile_id, recorded_at)',
      );
      await db.execute('''
            CREATE TABLE settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
    },
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
  );

  Future<List<ApiProviderProfile>> getProfiles() async {
    final rows = await database.then(
      (db) => db.query('profiles', orderBy: 'rowid ASC'),
    );
    return rows
        .map((row) => ApiProviderProfile.decode(row['payload']! as String))
        .toList();
  }

  Future<void> saveProfile(ApiProviderProfile profile) async {
    final db = await database;
    await db.insert('profiles', {
      'id': profile.id,
      'payload': profile.encode(),
      'enabled': profile.enabled ? 1 : 0,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteProfile(String id) async {
    final db = await database;
    await db.delete('profiles', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> saveHistory(String profileId, UsageSnapshot snapshot) async {
    final db = await database;
    final recordedAt = (snapshot.updatedAt ?? DateTime.now())
        .toUtc()
        .toIso8601String();
    await db.insert('usage_history', {
      'profile_id': profileId,
      'payload': jsonEncode({'snapshot': snapshot.toJson()}),
      'recorded_at': recordedAt,
    });
    // Keep storage bounded: latest 500 samples per profile.
    await db.delete(
      'usage_history',
      where:
          'profile_id = ? AND id NOT IN (SELECT id FROM usage_history WHERE profile_id = ? ORDER BY recorded_at DESC LIMIT 500)',
      whereArgs: [profileId, profileId],
    );
  }

  Future<List<UsageSnapshot>> getHistory(
    String profileId, {
    int limit = 100,
  }) async {
    final rows = await database.then(
      (db) => db.query(
        'usage_history',
        columns: ['payload'],
        where: 'profile_id = ?',
        whereArgs: [profileId],
        orderBy: 'recorded_at DESC',
        limit: limit,
      ),
    );
    return rows.map((row) {
      final json =
          jsonDecode(row['payload']! as String) as Map<String, dynamic>;
      return UsageSnapshot.fromJson(json['snapshot'] as Map<String, dynamic>);
    }).toList();
  }

  Future<void> replaceAllProfiles(List<ApiProviderProfile> profiles) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('profiles');
      for (final profile in profiles) {
        await txn.insert('profiles', {
          'id': profile.id,
          'payload': profile.encode(),
          'enabled': profile.enabled ? 1 : 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    });
  }

  Future<String?> getSetting(String key) async {
    final rows = await database.then(
      (db) => db.query('settings', where: 'key = ?', whereArgs: [key]),
    );
    return rows.isEmpty ? null : rows.first['value']! as String;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> removeSetting(String key) async {
    final db = await database;
    await db.delete('settings', where: 'key = ?', whereArgs: [key]);
  }
}
