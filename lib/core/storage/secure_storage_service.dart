import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// API keys are kept in Android Keystore-backed EncryptedSharedPreferences.
/// Backups and the sqflite database contain no plaintext keys.
class SecureStorageService {
  SecureStorageService()
    : _storage = const FlutterSecureStorage(aOptions: AndroidOptions());

  final FlutterSecureStorage _storage;

  static String keyFor(String profileId) => 'api_key_$profileId';

  Future<void> saveApiKey(String profileId, String key) =>
      _storage.write(key: keyFor(profileId), value: key.trim());

  Future<String?> readApiKey(String profileId) =>
      _storage.read(key: keyFor(profileId));

  Future<void> deleteApiKey(String profileId) =>
      _storage.delete(key: keyFor(profileId));

  Future<void> clearAllKeys() => _storage.deleteAll();
}
