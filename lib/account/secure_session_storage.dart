import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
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

/// Remembers that this copy of the app has run before. It must live in
/// storage that iOS deletes together with the app (unlike the Keychain).
abstract class InstallMarker {
  Future<bool> exists();
  Future<void> create();
}

/// [InstallMarker] as an empty file in the app's support directory.
class FileInstallMarker implements InstallMarker {
  FileInstallMarker({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> get _file async =>
      File('${(await _directory()).path}/.session_store_v1');

  @override
  Future<bool> exists() async => (await _file).exists();

  @override
  Future<void> create() async {
    final f = await _file;
    await f.parent.create(recursive: true);
    await f.writeAsString('1', flush: true);
  }
}

/// Keeps the Supabase sign-in session (access and refresh token) in the
/// Keychain instead of supabase_flutter's default, plain-text UserDefaults,
/// which ends up in unencrypted device backups.
///
/// * [legacy] is that default storage. A session already saved there by an
///   earlier version of the app is moved across once, so updating the app
///   does not sign anybody out, and the plain-text copy is then removed.
/// * iOS keeps Keychain items after an app is deleted. On the first launch
///   of a fresh install ([marker] missing and nothing to move across) any
///   session left behind is removed, so reinstalling signs you out, as it
///   did before.
/// * A Keychain error never escapes: reading counts as "no session" and a
///   failed write is logged. Supabase would otherwise fail to start and the
///   whole app would fall back to offline for that launch.
class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({
    required this.key,
    required this.secrets,
    required this.marker,
    this.legacy,
  });

  final String key;
  final SecretStore secrets;
  final InstallMarker marker;

  /// supabase_flutter's default (UserDefaults) storage, read once to move an
  /// old session across.
  final LocalStorage? legacy;

  @override
  Future<void> initialize() async {
    try {
      final firstLaunch = !await marker.exists();
      final moved = await _moveLegacySession();
      if (firstLaunch && !moved) await secrets.delete(key);
      if (firstLaunch) await marker.create();
    } catch (e) {
      // Best effort: at worst the person signs in again. It must never stop
      // the app from starting.
      debugPrint('session storage setup failed: ${e.runtimeType}');
    }
  }

  /// True when an old UserDefaults session was found and moved.
  Future<bool> _moveLegacySession() async {
    final legacy = this.legacy;
    if (legacy == null) return false;
    try {
      await legacy.initialize();
      final old = await legacy.accessToken();
      if (old == null) return false;
      if (await _read() == null) await secrets.write(key, old);
      await legacy.removePersistedSession();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _read() async {
    try {
      return await secrets.read(key);
    } catch (e) {
      debugPrint('session read failed: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<bool> hasAccessToken() async => await _read() != null;

  @override
  Future<String?> accessToken() => _read();

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await secrets.write(key, persistSessionString);
    } catch (e) {
      debugPrint('session not saved: ${e.runtimeType}');
    }
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await secrets.delete(key);
    } catch (e) {
      debugPrint('session not removed: ${e.runtimeType}');
    }
    try {
      await legacy?.removePersistedSession();
    } catch (_) {}
  }
}
