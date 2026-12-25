import 'dart:async';
import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A map that draws nothing and says what it was asked to draw.
Widget fakeMap(BuildContext context, MapSpec spec) => Text(
      'pins:${spec.pins.map((p) => p.kind.name).join(',')} '
      'lines:${spec.lines.map((l) => l.style.name).join(',')}',
      key: const Key('map'),
    );

/// A server answer that is an error with this status and code.
class Fail {
  const Fail(this.status, this.code);
  final int status;
  final String code;
}

/// A server answer with no body (204).
class NoContent {
  const NoContent();
}

/// What a screen reads on the way that most tests say nothing about.
const Map<String, Object> _quiet = {
  'POST /v1/options': {'options': <Object>[]},
  'GET /v1/me/pet': {'pet': null},
};

/// An Api whose server is a table of "METHOD /path" → JSON, recording calls.
///
/// A key in [holds] answers only once its completer completes, to catch what
/// the screen does while a request is still out.
({Api api, List<String> calls, Map<String, Object?> bodies, Map<String, String> queries}) fakeApi(
  Map<String, Object> routes, {
  Map<String, Completer<void>> holds = const {},
  // What to do instead of answering: an exception is thrown (the answer was
  // lost), a [Fail] is sent; null answers as [routes] or [answers] say.
  Object? Function(String key, Object? body)? fail,
  Map<String, Object> answers = const {},
}) {
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final queries = <String, String>{};
  final api = Api(
    baseUrl: 'http://api',
    tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
    client: MockClient((req) async {
      final key = '${req.method} ${req.url.path}';
      calls.add(key);
      queries[key] = req.url.query;
      bodies[key] = req.body.isEmpty ? null : jsonDecode(req.body);
      await holds[key]?.future;
      final instead = fail?.call(key, bodies[key]);
      if (instead is Exception && instead is! Fail) throw instead;
      final body = instead ?? routes[key] ?? answers[key] ?? _quiet[key];
      if (body == null) return http.Response('{"error":{"code":"not_found","message":"x"}}', 404);
      if (body is Fail) {
        return http.Response('{"error":{"code":"${body.code}","message":"x"}}', body.status,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      if (body is NoContent) return http.Response('', 204);
      return http.Response(jsonEncode(body), key.startsWith('POST /v1/routes') && key == 'POST /v1/routes' ? 201 : 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }),
  );
  return (api: api, calls: calls, bodies: bodies, queries: queries);
}

Future<void> bigPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
}

/// A phone [width] logical pixels wide.
Future<void> phoneOf(WidgetTester tester, double width, {double height = 844}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The app's theme around [home], with the text scaled by [scale].
Widget scaledApp(
  Widget home, {
  double scale = 1,
  GlobalKey<NavigatorState>? navigatorKey,
  List<NavigatorObserver> observers = const [],
}) => MaterialApp(
      theme: carpoolTheme(),
      navigatorKey: navigatorKey,
      navigatorObservers: observers,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    );

/// Holds the app's clock at [now] for one test.
void holdClock(DateTime now) {
  clock = () => now;
  addTearDown(() => clock = DateTime.now);
}
