import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/ui/messages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

http.Response refusal(int status, String code) =>
    json({'error': {'code': code, 'message': 'x'}}, status);

void main() {
  group('sign-out', () {
    test('forgets the tokens here and ends the session at the server', () async {
      final seen = <String>[];
      Object? logoutBody;
      final tokens = MemoryTokenStore(access: 'a1', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          if (req.url.path == '/v1/auth/logout') {
            logoutBody = jsonDecode(req.body);
            // The local session is already gone when the server hears of it.
            expect(await tokens.read(), isNull);
          }
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(await tokens.read(), isNull);
      expect(seen, ['POST /v1/auth/logout']);
      expect(logoutBody, {'refresh_token': 'r1'});
    });

    test('still signs out here when the server cannot be told', () async {
      for (final answer in <Future<http.Response> Function()>[
        () async => refusal(500, 'internal'),
        () async => throw http.ClientException('offline'),
      ]) {
        final tokens = MemoryTokenStore(access: 'a1', refresh: 'r1');
        final api = Api(
          baseUrl: 'http://api',
          tokens: tokens,
          client: MockClient((req) => answer()),
        );
        await api.signOut();
        expect(await tokens.read(), isNull);
      }
    });

    test('with no session, nothing is sent', () async {
      final seen = <String>[];
      final api = Api(
        baseUrl: 'http://api',
        tokens: MemoryTokenStore(),
        client: MockClient((req) async {
          seen.add(req.url.path);
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(seen, isEmpty);
    });
  });

  group('a refresh the server could not answer', () {
    Api build(MemoryTokenStore tokens, http.Response Function() refresh, void Function() ended) => Api(
          baseUrl: 'http://api',
          tokens: tokens,
          onSessionEnded: ended,
          client: MockClient((req) async {
            if (req.url.path == '/v1/auth/refresh') return refresh();
            return json({}, 401);
          }),
        );

    test('a 503 keeps the session and says what happened, not that it ended', () async {
      var ended = false;
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = build(tokens, () => refusal(503, 'unavailable'), () => ended = true);
      await expectLater(
        api.me(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.code, 'code', 'unavailable')),
      );
      expect(ended, isFalse);
      expect(await tokens.read(), (access: 'old', refresh: 'r1'));
    });

    test('a 429 keeps the session and reads as too many tries', () async {
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = build(tokens, () => refusal(429, 'rate_limited'), () {});
      Object? error;
      try {
        await api.me();
      } catch (e) {
        error = e;
      }
      expect(error, isA<ApiException>().having((e) => e.status, 'status', 429));
      expect(failureText(error!), 'Πολλές προσπάθειες. Δοκίμασε σε λίγο.');
      expect(await tokens.read(), isNotNull);
    });

    test('a 5xx with no envelope still keeps the session', () async {
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = build(tokens, () => http.Response('bad gateway', 502), () {});
      await expectLater(
        api.me(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)),
      );
      expect(await tokens.read(), isNotNull);
    });

    test('no network reads as no network, with the session kept', () async {
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          if (req.url.path == '/v1/auth/refresh') throw http.ClientException('offline');
          return json({}, 401);
        }),
      );
      await expectLater(api.me(), throwsA(isA<http.ClientException>()));
      expect(await tokens.read(), isNotNull);
    });

    test('every call waiting on the same refresh gets the same answer', () async {
      var refreshes = 0;
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          if (req.url.path == '/v1/auth/refresh') {
            refreshes++;
            await Future<void>.delayed(const Duration(milliseconds: 5));
            return refusal(503, 'unavailable');
          }
          return json({}, 401);
        }),
      );
      final results = await Future.wait([
        api.me().then<Object?>((_) => null, onError: (Object e) => e),
        api.me().then<Object?>((_) => null, onError: (Object e) => e),
      ]);
      expect(refreshes, 1);
      for (final e in results) {
        expect(e, isA<ApiException>().having((e) => e.status, 'status', 503));
      }
    });
  });
}
