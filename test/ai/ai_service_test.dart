import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_service.dart';
import 'package:my_garage_hero_iq/ai/ai_models.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';

/// Contract test: the JSON below has the exact shape returned by
/// backend/ai_proxy (see backend/ai_proxy/README.md).
const proxyAnswer = {
  'summary': 'A cylinder 1 misfire is the main concern.',
  'possibleCauses': [
    {
      'cause': 'Worn spark plug',
      'likelihood': 'common',
      'reasoning': 'Frequent.',
    },
  ],
  'nextChecks': [
    {'step': 'Check coil', 'who': 'workshop', 'why': 'Swap test'},
  ],
  'safetyLevel': 'avoidDriving',
  'safetyNotes': ['Flashing light means severe misfire.'],
  'costOutlook': 'Usually modest.',
  'unknowns': ['Mileage'],
  'disclaimer': 'AI-generated guidance … not a confirmed mechanical diagnosis.',
  'generatedAt': '2026-10-12T00:00:00.000Z',
  'model': 'claude-opus-5-5',
};

AiMechanicRequest request() => const AiMechanicRequest(
  question: 'Is it safe?',
  context: DiagnosticContext(
    dataOrigin: 'live',
    vehicle: {
      'make': 'Toyota',
      'model': 'Corolla',
      'year': 2015,
      'engine': '1.8L',
    },
    faultCodes: [
      {'code': 'P0301', 'status': 'stored'},
    ],
  ),
);

void main() {
  test('posts to /v1/mechanic and parses the proxy answer', () async {
    late http.Request sent;
    final svc = BackendAiMechanicService(
      baseUrl: 'https://ai.example.com',
      client: MockClient((req) async {
        sent = req;
        return http.Response(
          jsonEncode(proxyAnswer),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final a = await svc.ask(request());
    expect(sent.url.toString(), 'https://ai.example.com/v1/mechanic');
    expect(sent.headers['content-type'], startsWith('application/json'));
    final body = jsonDecode(sent.body) as Map<String, dynamic>;
    expect(body['question'], 'Is it safe?');
    expect(body['context']['faultCodes'][0]['code'], 'P0301');
    expect(body.toString().contains('vin'), isFalse);
    expect(a.safetyLevel, SafetyLevel.avoidDriving);
    expect(a.possibleCauses.single.likelihood, 'common');
    expect(a.nextChecks.single.who, 'workshop');
    expect(a.model, 'claude-opus-5-5');
  });

  test('maps 429 and bad payloads to typed errors', () async {
    final limited = BackendAiMechanicService(
      baseUrl: 'https://ai.example.com',
      client: MockClient((_) async => http.Response('{}', 429)),
    );
    await expectLater(
      limited.ask(request()),
      throwsA(
        isA<AiException>().having(
          (e) => e.failure,
          'failure',
          AiFailure.rateLimited,
        ),
      ),
    );
    final garbage = BackendAiMechanicService(
      baseUrl: 'https://ai.example.com',
      client: MockClient((_) async => http.Response('not json', 200)),
    );
    await expectLater(
      garbage.ask(request()),
      throwsA(
        isA<AiException>().having(
          (e) => e.failure,
          'failure',
          AiFailure.invalidResponse,
        ),
      ),
    );
  });

  test('unconfigured service refuses with a clear message', () async {
    const svc = UnconfiguredAiMechanicService();
    expect(svc.isConfigured, isFalse);
    await expectLater(svc.ask(request()), throwsA(isA<AiException>()));
  });

  test('error messages make no promises and keep build details for '
      'developers', () async {
    const svc = UnconfiguredAiMechanicService();
    final AiException e = await svc
        .ask(request())
        .then<AiException>((_) => fail('should throw'))
        .catchError((Object e) => e as AiException);
    expect(e.failure, AiFailure.notConfigured);
    expect(e.userMessage, isNot(matches(RegExp('coming soon|yet|--dart'))));
    expect(e.detail, contains('AI_PROXY_URL'));

    final down = BackendAiMechanicService(
      baseUrl: 'https://ai.example.com',
      client: MockClient((_) async => http.Response('{}', 503)),
    );
    await expectLater(
      down.ask(request()),
      throwsA(
        isA<AiException>()
            .having((e) => e.failure, 'failure', AiFailure.server)
            .having(
              (e) => e.userMessage,
              'userMessage',
              isNot(contains('unavailable')),
            ),
      ),
    );
  });

  test('answer JSON round-trips for saved reports', () {
    final a = AiMechanicAnswer.fromJson(proxyAnswer);
    final b = AiMechanicAnswer.fromJson(a.toJson());
    expect(b.summary, a.summary);
    expect(b.safetyLevel, a.safetyLevel);
  });

  group('Scan state in the request (additive to the proxy contract)', () {
    test('an unscanned context says so and keeps every existing field', () {
      const ctx = DiagnosticContext(
        dataOrigin: 'live',
        faultScan: 'notScanned',
        unsupported: [
          'Fault codes (not read – an empty list does not mean no faults)',
        ],
      );
      final j = ctx.toJson();
      expect(j['faultScan'], 'notScanned');
      expect(j['faultCodes'], isEmpty);
      expect(j['reportedDtcCount'], isNull); // not 0
      expect(j['scanTime'], isNull); // not "now"
      // Fields the proxy already reads are all still present.
      for (final k in [
        'dataOrigin',
        'vehicle',
        'faultCodes',
        'readings',
        'unsupported',
        'milOn',
        'reportedDtcCount',
        'protocol',
      ]) {
        expect(j.containsKey(k), isTrue, reason: k);
      }
    });

    test('contexts without a scan state (older callers) stay valid', () {
      final j = request().context.toJson();
      expect(j['faultScan'], isNull);
      final back = DiagnosticContext.fromJson(j);
      expect(back.faultScan, isNull);
      expect(back.faultCodes.single['code'], 'P0301');
    });

    test('the state travels in the POST body', () async {
      late Map<String, dynamic> body;
      final svc = BackendAiMechanicService(
        baseUrl: 'https://ai.example.com',
        client: MockClient((req) async {
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(proxyAnswer),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await svc.ask(
        const AiMechanicRequest(
          question: 'Is it safe?',
          context: DiagnosticContext(
            dataOrigin: 'live',
            faultScan: 'unreadable',
            reportedDtcCount: 3,
          ),
        ),
      );
      expect(body['context']['faultScan'], 'unreadable');
      expect(body['context']['reportedDtcCount'], 3);
      expect(body['context']['faultCodes'], isEmpty);
    });
  });
}
