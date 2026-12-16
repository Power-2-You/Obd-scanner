import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/secure_session_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show LocalStorage;

class _FakeSecrets implements SecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Stands in for supabase_flutter's SharedPreferences storage (UserDefaults).
class _FakeLegacy extends LocalStorage {
  _FakeLegacy([this.value]);
  String? value;
  bool initialized = false;
  @override
  Future<void> initialize() async => initialized = true;
  @override
  Future<bool> hasAccessToken() async => value != null;
  @override
  Future<String?> accessToken() async => value;
  @override
  Future<void> removePersistedSession() async => value = null;
  @override
  Future<void> persistSession(String s) async => value = s;
}

void main() {
  const key = 'sb-abc-auth-token';

  test('a session is kept in the secure store and nowhere else', () async {
    final secrets = _FakeSecrets();
    final legacy = _FakeLegacy();
    final s = SecureSessionStorage(key: key, secrets: secrets, legacy: legacy);
    await s.initialize();
    expect(await s.hasAccessToken(), isFalse);

    await s.persistSession('{"access_token":"t"}');
    expect(secrets.values[key], '{"access_token":"t"}');
    expect(legacy.value, isNull);
    expect(await s.hasAccessToken(), isTrue);
    expect(await s.accessToken(), '{"access_token":"t"}');

    await s.removePersistedSession();
    expect(secrets.values, isEmpty);
    expect(await s.hasAccessToken(), isFalse);
  });

  test('an existing UserDefaults session moves to the secure store once, so nobody is signed out', () async {
    final secrets = _FakeSecrets();
    final legacy = _FakeLegacy('{"access_token":"old"}');
    final s = SecureSessionStorage(key: key, secrets: secrets, legacy: legacy);
    await s.initialize();
    expect(await s.accessToken(), '{"access_token":"old"}');
    expect(secrets.values[key], '{"access_token":"old"}');
    expect(legacy.value, isNull, reason: 'the plain-text copy is removed');
  });

  test(
    'a secure session wins over a stale legacy one, which is removed',
    () async {
      final secrets = _FakeSecrets()..values[key] = 'new';
      final legacy = _FakeLegacy('old');
      final s = SecureSessionStorage(
        key: key,
        secrets: secrets,
        legacy: legacy,
      );
      await s.initialize();
      expect(await s.accessToken(), 'new');
      expect(legacy.value, isNull);
    },
  );

  test('signing out also clears a legacy copy', () async {
    final secrets = _FakeSecrets()..values[key] = 'new';
    final legacy = _FakeLegacy();
    final s = SecureSessionStorage(key: key, secrets: secrets, legacy: legacy);
    await s.initialize();
    legacy.value = 'resurrected';
    await s.removePersistedSession();
    expect(legacy.value, isNull);
  });
}
