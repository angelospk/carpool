import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/data/signin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a new identity gets a ticket, finishes joining and is signed in', () async {
    final seen = <String>[];
    final tokens = MemoryTokenStore();
    final api = Api(
      baseUrl: 'http://api',
      tokens: tokens,
      client: MockClient((req) async {
        seen.add('${req.method} ${req.url.path} ${req.body}');
        final body = req.url.path.endsWith('/google')
            ? {'signup_token': 't1', 'display_name': 'Niki'}
            : {'access_token': 'a', 'refresh_token': 'r'};
        return http.Response(jsonEncode(body), 200);
      }),
    );
    final client = SignInClient(api);

    final first = await client.signIn(SignInProvider.google, FakeIdentityProvider('mock:n'));
    expect(first.hasSession, isFalse);
    expect(first.displayName, 'Niki');
    expect(await tokens.read(), isNull);

    await client.completeSignup(
      signupToken: first.signupToken!,
      name: 'Νίκη',
      homePlaceId: 'p1',
      dateOfBirth: '1990-01-01',
    );
    expect(await tokens.read(), (access: 'a', refresh: 'r'));
    expect(seen, [
      'POST /v1/auth/identity/google {"identity_token":"mock:n"}',
      'POST /v1/auth/identity/signup/complete '
          '{"signup_token":"t1","name":"Νίκη","home_place_id":"p1","date_of_birth":"1990-01-01"}',
    ]);
  });
}
