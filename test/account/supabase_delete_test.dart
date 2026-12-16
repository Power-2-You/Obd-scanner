import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/account/supabase_auth_service.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

void main() {
  group('what the person is told when the server will not delete', () {
    test('a refusal to stop marketing says nothing was deleted', () {
      final e = SupabaseAuthService.deleteFailure(502, {
        'error': 'marketing_withdrawal_failed',
      });
      expect(e.userMessage, contains('has not been deleted'));
      expect(e.userMessage, contains('your data is still here'));
      expect(e.userMessage, contains('try again'));
      expect(e.userMessage.toLowerCase(), isNot(contains('support')));
      expect(e.detail, 'marketing_withdrawal_failed');
    });

    test('a 502 for any other reason is the general message', () {
      final e = SupabaseAuthService.deleteFailure(502, 'Bad gateway');
      expect(e.userMessage, contains('could not delete your account'));
      expect(e.userMessage, isNot(contains('marketing')));
    });

    test('an expired sign-in asks to sign in again', () {
      final e = SupabaseAuthService.deleteFailure(401, 'Unauthorized');
      expect(e.userMessage, contains('sign in again'));
    });

    test('offline and server faults are calm and ask to try again', () {
      expect(
        SupabaseAuthService.deleteFailure(0, null).userMessage,
        contains('Check your connection'),
      );
      expect(
        SupabaseAuthService.deleteFailure(
          500,
          'Could not delete account',
        ).userMessage,
        contains('try again'),
      );
    });

    test('no message sounds like a developer wrote it', () {
      for (final status in [0, 401, 500, 502]) {
        final e = SupabaseAuthService.deleteFailure(status, null);
        expect(e.userMessage.toLowerCase(), isNot(contains('build')));
        expect(e.userMessage.toLowerCase(), isNot(contains('function')));
        expect(e, isA<AccountException>());
      }
    });
  });

  test('a build with no backend refuses deletion with a plain message', () {
    expect(
      () => const OfflineAuthService().deleteAccount(
        marketingPhone: '+61400000000',
      ),
      throwsA(
        isA<AccountException>()
            .having(
              (e) => e.userMessage,
              'userMessage',
              OfflineAuthService.message,
            )
            .having(
              (e) => e.userMessage.toLowerCase(),
              'no promise of a future feature',
              isNot(contains('coming soon')),
            ),
      ),
    );
  });

  group('the request to the delete-account function', () {
    late List<http.Request> sent;
    late http.Response Function(http.Request) answer;

    SupabaseAuthService service() {
      final client = sb.SupabaseClient(
        'http://localhost:54321',
        'publishable-key',
        httpClient: MockClient((r) async {
          sent.add(r);
          final res = answer(r);
          return http.Response(
            res.body,
            res.statusCode,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      return SupabaseAuthService(client);
    }

    setUp(() {
      sent = [];
      answer = (_) => http.Response('{"deleted":true}', 200);
    });

    test('is a POST that carries the number only when it is given', () async {
      await service().deleteAccount(marketingPhone: '+61412345678');
      expect(sent.single.method, 'POST');
      expect(sent.single.url.path, '/functions/v1/delete-account');
      expect(sent.single.headers['Authorization'], startsWith('Bearer '));
      expect(jsonDecode(sent.single.body), {'phone': '+61412345678'});

      sent.clear();
      await service().deleteAccount();
      expect(sent.single.method, 'POST');
      expect(
        sent.single.body.isEmpty ||
            jsonDecode(sent.single.body) is! Map ||
            !(jsonDecode(sent.single.body) as Map).containsKey('phone'),
        isTrue,
        reason: 'no number, no phone field',
      );
    });

    test('200 means it is gone', () async {
      await expectLater(service().deleteAccount(), completes);
    });

    test('502 marketing_withdrawal_failed means nothing was deleted', () async {
      answer = (_) =>
          http.Response('{"error":"marketing_withdrawal_failed"}', 502);
      await expectLater(
        service().deleteAccount(marketingPhone: '+61412345678'),
        throwsA(
          isA<AccountException>()
              .having(
                (e) => e.userMessage,
                'message',
                contains('has not been deleted'),
              )
              .having((e) => e.detail, 'detail', 'marketing_withdrawal_failed'),
        ),
      );
    });

    test('401 and 500 are reported as failures, never as success', () async {
      for (final status in [401, 500]) {
        answer = (_) => http.Response('nope', status);
        await expectLater(
          service().deleteAccount(),
          throwsA(isA<AccountException>()),
          reason: '$status',
        );
      }
    });
  });
}
