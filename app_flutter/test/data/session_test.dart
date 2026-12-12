import 'dart:async';
import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/ui/messages.dart';
import 'package:fake_async/fake_async.dart';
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
      Object? tokensWhenTold = 'unset';
      final tokens = MemoryTokenStore(access: 'a1', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          if (req.url.path == '/v1/auth/logout') {
            logoutBody = jsonDecode(req.body);
            tokensWhenTold = await tokens.read();
          }
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(await tokens.read(), isNull);
      expect(seen, ['POST /v1/auth/logout']);
      expect(logoutBody, {'refresh_token': 'r1'});
      // The local session is already gone when the server hears of it.
      expect(tokensWhenTold, isNull);
    });

    test('does not wait on a refresh that never answers', () async {
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          if (req.url.path == '/v1/auth/refresh') return Completer<http.Response>().future;
          if (req.url.path == '/v1/auth/logout') return http.Response('', 204);
          return json({}, 401);
        }),
      );
      unawaited(api.me().then((_) {}, onError: (_) {}));
      await Future<void>.delayed(Duration.zero);
      await api.signOut().timeout(const Duration(seconds: 1));
      expect(await tokens.read(), isNull);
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

  group('sign-out and this device\'s push token', () {
    const pushToken = 'ExponentPushToken[synthetic-device-token]';

    test('logoutRevokesTokenBeforeClearingSession', () async {
      final seen = <String>[];
      final bodies = <String, Object?>{};
      final accessAtRevoke = <String?>[];
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final pushTokens = MemoryPushTokenStore();
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: pushTokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
          if (req.body.isNotEmpty) bodies['${req.method} ${req.url.path}'] = jsonDecode(req.body);
          if (req.method == 'DELETE') accessAtRevoke.add((await tokens.read())?.access);
          return http.Response('', 204);
        }),
      );
      await api.registerPushToken(pushToken, 'android');
      await api.signOut();

      expect(seen, [
        'PUT /v1/me/push-token Bearer a-A',
        'DELETE /v1/me/push-token Bearer a-A',
        'POST /v1/auth/logout ',
      ]);
      expect(bodies['DELETE /v1/me/push-token'], {'token': pushToken});
      // The old session was still on the phone when the revoke went out.
      expect(accessAtRevoke, ['a-A']);
      expect(await tokens.read(), isNull);
      expect(await pushTokens.read(), isNull);
      expect(api.lastPushRevokeError, isNull);
    });

    test('revokes with a fresh access token when the old one expired', () async {
      final seen = <String>[];
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: MemoryPushTokenStore(pushToken),
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
          if (req.url.path == '/v1/auth/refresh') {
            return json({'access_token': 'new', 'refresh_token': 'r2'});
          }
          if (req.method == 'DELETE' && req.headers['authorization'] == 'Bearer old') {
            return json({}, 401);
          }
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(seen, [
        'DELETE /v1/me/push-token Bearer old',
        'POST /v1/auth/refresh ',
        'DELETE /v1/me/push-token Bearer new',
        'POST /v1/auth/logout ',
      ]);
      expect(await tokens.read(), isNull);
      expect(api.lastPushRevokeError, isNull);
    });

    test('offlineLogoutClearsLocalState', () async {
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final pushTokens = MemoryPushTokenStore(pushToken);
      var ended = 0;
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: pushTokens,
        onSessionEnded: () => ended++,
        client: MockClient((req) async => throw http.ClientException('offline')),
      );
      final session = api.session;
      await api.signOut();
      expect(await tokens.read(), isNull);
      expect(await pushTokens.read(), isNull);
      expect(api.session, isNot(session));
      // The limit is recorded: the server still holds this phone's token for
      // the account that left, until the next sign-in moves it.
      expect(api.lastPushRevokeError, contains('offline'));
      expect(ended, 0);
    });

    test('a server that refuses the revoke is recorded, and sign-out finishes', () async {
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final pushTokens = MemoryPushTokenStore(pushToken);
      final seen = <String>[];
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: pushTokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          if (req.method == 'DELETE') return refusal(500, 'internal');
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(seen, ['DELETE /v1/me/push-token', 'POST /v1/auth/logout']);
      expect(await tokens.read(), isNull);
      expect(await pushTokens.read(), isNull);
      expect(api.lastPushRevokeError, isNotNull);
    });

    test('with no push token held, nothing is revoked', () async {
      final seen = <String>[];
      final api = Api(
        baseUrl: 'http://api',
        tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      expect(seen, ['POST /v1/auth/logout']);
      expect(api.lastPushRevokeError, isNull);
    });

    test('a registration still on the wire at sign-out is settled, then revoked', () async {
      final seen = <String>[];
      final putAnswer = Completer<http.Response>();
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final pushTokens = MemoryPushTokenStore();
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: pushTokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
          if (req.method == 'PUT') return putAnswer.future;
          if (req.url.path == '/v1/auth/otp/verify') {
            return json({'access_token': 'a-B', 'refresh_token': 'r-B'});
          }
          return http.Response('', 204);
        }),
      );
      final registering = api.registerPushToken(pushToken, 'android');
      await pumpEventQueue();
      expect(seen, ['PUT /v1/me/push-token Bearer a-A']);

      final signingOut = api.signOut();
      await pumpEventQueue();
      // Nothing is revoked while the server may still be taking the token.
      expect(seen, ['PUT /v1/me/push-token Bearer a-A']);

      // A registration that starts during sign-out is refused here.
      await api.registerPushToken('ExponentPushToken[other]', 'android');
      expect(seen, ['PUT /v1/me/push-token Bearer a-A']);

      putAnswer.complete(http.Response('', 204));
      await registering;
      await signingOut;

      // The late PUT landed for account A, so the revoke still goes out, with A's session.
      expect(seen, [
        'PUT /v1/me/push-token Bearer a-A',
        'DELETE /v1/me/push-token Bearer a-A',
        'POST /v1/auth/logout ',
      ]);
      expect(await pushTokens.read(), isNull);
      expect(await tokens.read(), isNull);
      expect(api.lastPushRevokeError, isNull);

      // The next account registers the token again and keeps it.
      await api.verifyOtp('+30690', '123456');
      await api.registerPushToken(pushToken, 'android');
      expect(seen.last, 'PUT /v1/me/push-token Bearer a-B');
      expect(await pushTokens.read(), pushToken);
    });

    test('a registration that never answers is still revoked at sign-out', () {
      fakeAsync((async) {
        final seen = <String>[];
        final pushTokens = MemoryPushTokenStore();
        final api = Api(
          baseUrl: 'http://api',
          tokens: MemoryTokenStore(access: 'a-A', refresh: 'r-A'),
          pushTokens: pushTokens,
          client: MockClient((req) async {
            seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
            if (req.method == 'PUT') return Completer<http.Response>().future;
            return http.Response('', 204);
          }),
        );
        api.registerPushToken(pushToken, 'android').ignore();
        async.flushMicrotasks();
        var done = false;
        api.signOut().then((_) => done = true);
        // Well past the old five-second wait: still waiting for the PUT.
        async.elapse(const Duration(seconds: 10));
        expect(seen, ['PUT /v1/me/push-token Bearer a-A']);
        async.elapse(const Duration(seconds: 25));
        async.flushMicrotasks();
        expect(done, isTrue);
        // The token whose registration never answered is revoked as account A.
        expect(seen, [
          'PUT /v1/me/push-token Bearer a-A',
          'DELETE /v1/me/push-token Bearer a-A',
          'POST /v1/auth/logout ',
        ]);
      });
    });

    test('a registration that fails while sign-out waits is not revoked', () async {
      final seen = <String>[];
      final putAnswer = Completer<http.Response>();
      final pushTokens = MemoryPushTokenStore();
      final api = Api(
        baseUrl: 'http://api',
        tokens: MemoryTokenStore(access: 'a-A', refresh: 'r-A'),
        pushTokens: pushTokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          if (req.method == 'PUT') return putAnswer.future;
          return http.Response('', 204);
        }),
      );
      final registering = api.registerPushToken(pushToken, 'android');
      registering.ignore();
      await pumpEventQueue();
      final signingOut = api.signOut();
      await pumpEventQueue();
      putAnswer.complete(refusal(500, 'internal'));
      await signingOut;
      expect(seen, ['PUT /v1/me/push-token', 'POST /v1/auth/logout']);
      expect(await pushTokens.read(), isNull);
    });

    test('the next sign-in registers the token again, as the new account', () async {
      final seen = <String>[];
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final pushTokens = MemoryPushTokenStore(pushToken);
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        pushTokens: pushTokens,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
          if (req.url.path == '/v1/auth/otp/verify') {
            return json({'access_token': 'a-B', 'refresh_token': 'r-B'});
          }
          return http.Response('', 204);
        }),
      );
      await api.signOut();
      await api.verifyOtp('+30690', '123456');
      await api.registerPushToken(pushToken, 'android');
      expect(seen.last, 'PUT /v1/me/push-token Bearer a-B');
      expect(await pushTokens.read(), pushToken);
    });
  });

  group('one account\'s late answer', () {
    test('a 401 for the account signed out does not refresh, replay on, or end the next one', () async {
      final answer = Completer<http.Response>();
      final seen = <String>[];
      var ended = false;
      final tokens = MemoryTokenStore(access: 'a-A', refresh: 'r-A');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        onSessionEnded: () => ended = true,
        client: MockClient((req) async {
          seen.add('${req.method} ${req.url.path} ${req.headers['authorization'] ?? ''}');
          if (req.url.path == '/v1/trips/occ1/confirm') return answer.future;
          if (req.url.path == '/v1/auth/otp/verify') {
            return json({'access_token': 'a-B', 'refresh_token': 'r-B'});
          }
          return http.Response('', 204);
        }),
      );
      final call = api.confirmTrip('occ1').then<Object?>((_) => null, onError: (Object e) => e);
      await Future<void>.delayed(Duration.zero);
      await api.signOut();
      await api.verifyOtp('+30690', '123456');
      answer.complete(json({}, 401));
      final error = await call;
      expect(error, isA<ApiException>().having((e) => e.status, 'status', 401));
      expect(seen.where((s) => s.startsWith('POST /v1/auth/refresh')), isEmpty);
      expect(seen.where((s) => s.contains('Bearer a-B') && s.contains('confirm')), isEmpty);
      expect(ended, isFalse);
      expect(await tokens.read(), (access: 'a-B', refresh: 'r-B'));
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

    test('an answer with empty tokens is unreadable, and the session is kept', () async {
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = build(tokens, () => json({'access_token': '', 'refresh_token': ''}), () {});
      await expectLater(
        api.me(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)),
      );
      expect(await tokens.read(), (access: 'old', refresh: 'r1'));
    });

    test('an unreadable answer keeps the session, and the retry reuses the attempt id', () async {
      final attempts = <String>[];
      var answer = 0;
      final tokens = MemoryTokenStore(access: 'old', refresh: 'r1');
      final api = Api(
        baseUrl: 'http://api',
        tokens: tokens,
        client: MockClient((req) async {
          if (req.url.path == '/v1/auth/refresh') {
            attempts.add(jsonDecode(req.body)['attempt_id'] as String);
            answer++;
            if (answer == 1) return http.Response('{not json', 200);
            return json({'access_token': 'new', 'refresh_token': 'r2'});
          }
          if (req.headers['authorization'] == 'Bearer old') return json({}, 401);
          return json({'id': 'u1', 'phone': '+30690', 'name': 'Ελένη'});
        }),
      );
      await expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)));
      expect(await tokens.read(), (access: 'old', refresh: 'r1'));
      expect((await api.me()).name, 'Ελένη');
      expect(attempts, hasLength(2));
      expect(attempts[1], attempts[0]);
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
