import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/account/supabase_auth_service.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

void main() {
  // A server that never answers (poor hotel Wi-Fi) must not leave the
  // sign-in or delete button spinning: the call gives up with a plain message.
  SupabaseAuthService silentServer() => SupabaseAuthService(
    sb.SupabaseClient(
      'http://localhost:54321',
      'publishable-key',
      httpClient: MockClient((_) => Completer<http.Response>().future),
    ),
    timeout: const Duration(milliseconds: 50),
  );

  final tooLong = throwsA(
    isA<AccountException>().having(
      (e) => e.userMessage,
      'userMessage',
      contains('took too long'),
    ),
  );

  test('sign-in gives up when the server never answers', () async {
    await expectLater(silentServer().signIn('a@b.co', 'password1'), tooLong);
  });

  test('account deletion gives up when the server never answers', () async {
    await expectLater(silentServer().deleteAccount(), tooLong);
  });

  test('the default limit is 20 seconds', () {
    expect(SupabaseAuthService.defaultTimeout, const Duration(seconds: 20));
  });
}
