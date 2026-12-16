import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/config/app_config.dart';

void main() {
  group('AppConfig.isSecureEndpoint', () {
    test('accepts an https URL with a host', () {
      expect(AppConfig.isSecureEndpoint('https://ai.example.com'), isTrue);
      expect(AppConfig.isSecureEndpoint('https://abc.supabase.co/'), isTrue);
      expect(AppConfig.isSecureEndpoint('HTTPS://Example.com'), isTrue);
    });

    test('rejects cleartext, empty, other schemes and host-less values', () {
      // dart:io and package:http are not covered by App Transport Security,
      // so an http:// build setting would really send data in the clear.
      expect(AppConfig.isSecureEndpoint('http://ai.example.com'), isFalse);
      expect(AppConfig.isSecureEndpoint(''), isFalse);
      expect(AppConfig.isSecureEndpoint('ftp://example.com'), isFalse);
      expect(AppConfig.isSecureEndpoint('https://'), isFalse);
      expect(AppConfig.isSecureEndpoint('example.com'), isFalse);
      expect(AppConfig.isSecureEndpoint('https://user:pw@example.com'), isFalse);
      expect(AppConfig.isSecureEndpoint('not a url %zz'), isFalse);
    });
  });

  test('the store address in use is https', () {
    expect(AppConfig.isSecureEndpoint(AppConfig.storeUrl), isTrue);
  });
}
