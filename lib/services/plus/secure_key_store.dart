import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Thin wrapper over `flutter_secure_storage` for AI-coach provider API
/// keys (Streak+ phase 4, docs/plus/phase-coach.md §1).
///
/// Keys live under `plus_coach_key_<providerId>` in platform secure
/// storage (Android Keystore-backed EncryptedSharedPreferences). They are
/// NEVER written to Hive, logs, backups, prompts or error messages — this
/// class is the only reader/writer.
///
/// Test seam: pass a [FlutterSecureStorage] subclass that overrides
/// read/write/delete, or subclass [SecureKeyStore] and override
/// [readKey]/[writeKey]/[deleteKey] — the constructor never touches the
/// platform channel.
class SecureKeyStore {
  const SecureKeyStore({FlutterSecureStorage? storage}) : _storage = storage;

  final FlutterSecureStorage? _storage;

  static final FlutterSecureStorage _shared = FlutterSecureStorage();

  static const _prefix = 'plus_coach_key_';

  /// The storage key for [providerId] — exposed so tests can assert the
  /// prefix without reaching into the store.
  static String keyFor(String providerId) => '$_prefix$providerId';

  FlutterSecureStorage get _resolved => _storage ?? _shared;

  Future<String?> readKey(String providerId) =>
      _resolved.read(key: keyFor(providerId));

  Future<void> writeKey(String providerId, String key) =>
      _resolved.write(key: keyFor(providerId), value: key);

  Future<void> deleteKey(String providerId) =>
      _resolved.delete(key: keyFor(providerId));
}
