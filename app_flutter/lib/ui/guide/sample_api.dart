import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../data/api.dart';

/// A server that answers from here, so a chapter can show the real screen with
/// sample data and nothing leaves the phone.
Api sampleApi() => Api(
      baseUrl: 'http://sample.invalid',
      tokens: MemoryTokenStore(access: 'sample', refresh: 'sample'),
      client: MockClient((request) async {
        final body = _answers[request.url.path];
        return http.Response(jsonEncode(body ?? const {}), body == null ? 404 : 200,
            headers: const {'content-type': 'application/json; charset=utf-8'});
      }),
    );

const Map<String, Object> _answers = {
  '/v1/me': {'id': 'sample', 'name': 'Μαρία'},
  '/v1/me/privacy': {'seen_layer': 2, 'find_layer': 2},
  '/v1/groups/mine': {
    'groups': [
      {
        'id': 'g',
        'name': 'Νοσοκομείο Κομοτηνής',
        'members': 18,
        'routes_this_week': 6,
        'code': 'ABC123',
      },
    ],
  },
};
