import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show LocalStorage;

/// A minimal key-value secret store, so [SecureSessionStorage] can be tested
/// without the platform Keychain.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// [SecretStore] backed by the iOS Keychain (Android Keystore elsewhere).
///
/// `first_unlock_this_device`: readable once the phone has been unlocked
/// after a restart (so a token refresh in the background still works), and
/// never copied into a backup or onto another phone.
class KeychainSecretStore implements SecretStore {
  KeychainSecretStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Keeps the Supabase sign-in session (access and refresh token) in the
/// Keychain instead of supabase_flutter's default, plain-text UserDefaults,
/// which ends up in unencrypted device backups.
///
/// [legacy] is that default storage. A session already saved there by an
/// earlier version of the app is moved across once, so updating the app
/// does not sign anybody out, and the plain-text copy is then removed.
class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({required this.key, required this.secrets, this.legacy});

  final String key;
  final SecretStore secrets;

  /// supabase_flutter's default (UserDefaults) storage, read once to move an
  /// old session across.
  final LocalStorage? legacy;

  @override
  Future<void> initialize() async {
    final legacy = this.legacy;
    if (legacy == null) return;
    try {
      await legacy.initialize();
      final old = await legacy.accessToken();
      if (old == null) return;
      if (await secrets.read(key) == null) await secrets.write(key, old);
      await legacy.removePersistedSession();
    } catch (_) {
      // Moving an old session is best effort: at worst the person signs in
      // again. It must never stop the app from starting.
    }
  }

  @override
  Future<bool> hasAccessToken() async => await secrets.read(key) != null;

  @override
  Future<String?> accessToken() => secrets.read(key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      secrets.write(key, persistSessionString);

  @override
  Future<void> removePersistedSession() async {
    await secrets.delete(key);
    try {
      await legacy?.removePersistedSession();
    } catch (_) {}
  }
}
