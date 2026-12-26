// The end-to-end harness: the whole Carpool app on a device or emulator
// (`tool/e2e.sh`), with its HTTP answered by `FakeNet`. The tests are the same
// shape as the athens-transit-app ones: answers are built around the current
// Athens time, a scenario stages failures with `net.on`, `net.offline`, and
// `net.missing` says what nothing answered.
import 'dart:async';
import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/main.dart';
import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/ui/voice/voice_service.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:carpool/ui/map/schematic_map.dart';
import 'package:carpool/ui/place_search.dart';
import 'package:carpool/ui/tour/tour_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

typedef Answer = FutureOr<http.Response?> Function(http.BaseRequest r);

const Map<String, String> _jsonHeaders = {
  'content-type': 'application/json; charset=utf-8',
};

/// A JSON answer. A null body is an empty 204.
http.Response json(Object? body, [int status = 200]) => body == null
    ? http.Response('', 204, headers: _jsonHeaders)
    : http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: _jsonHeaders,
      );

http.Response noContent() => json(null);

/// The server's error envelope, for a scenario that stages a refusal.
http.Response errorResponse(int status, String code, [String message = 'x']) =>
    json({
      'error': {'code': code, 'message': message},
    }, status);

/// Seconds since the epoch, now.
int nowS() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

class FakeNet extends http.BaseClient {
  FakeNet();

  final _rules = <(RegExp, Answer)>[];

  /// Every URL the app asked, in order.
  final asked = <String>[];

  /// URLs no rule answered (they got 404), for expecting nothing was missed.
  final missing = <String>[];

  /// The raw requests, when a scenario wants the body the app sent.
  final requests = <http.BaseRequest>[];

  /// No network for URLs that match: the request fails as with the phone
  /// offline. Same shape as athens-transit-app's `net.offline`.
  bool Function(Uri u) offline = (_) => false;

  /// Answer the URLs that match. A rule added later wins over an earlier one.
  /// Returning null from the answer falls through to the next rule, which is
  /// how the backend counts an unknown URL as `missing`.
  void on(String pattern, Answer a) => _rules.insert(0, (RegExp(pattern), a));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    final url = r.url.toString();
    asked.add(url);
    requests.add(r);
    if (offline(r.url)) {
      throw http.ClientException('Failed host lookup (e2e offline)', r.url);
    }
    for (final (re, a) in _rules) {
      if (!re.hasMatch(url)) continue;
      final res = await a(r);
      if (res == null) continue;
      return http.StreamedResponse(
        Stream.value(res.bodyBytes),
        res.statusCode,
        headers: res.headers,
        request: r,
      );
    }
    missing.add(url);
    return http.StreamedResponse(
      Stream.value(
        utf8.encode('{"error":{"code":"not_found","message":"not faked"}}'),
      ),
      404,
      headers: _jsonHeaders,
      request: r,
    );
  }
}

/// The map draws a schematic and records the spec, so a scenario can assert
/// the pin and line the screen asked for without MapLibre's tiles.
class MapRecorder {
  final specs = <MapSpec>[];

  Widget build(BuildContext context, MapSpec spec) {
    specs.add(spec);
    return KeyedSubtree(
      key: const Key('map'),
      child: schematicMap(context, spec),
    );
  }

  MapSpec get last => specs.last;
}

/// A deep-link source a test can fire at the app.
class LinkController {
  void Function(Uri)? _onLink;
  Uri? initial;

  Future<void> listen(void Function(Uri) onLink) async {
    _onLink = onLink;
    final first = initial;
    if (first != null) {
      initial = null;
      onLink(first);
    }
  }

  void open(Uri uri) => _onLink?.call(uri);
}

/// Filmed (`E2E_VIDEO=1 tool/e2e.sh`): each step holds a moment, so a person
/// can follow the film.
const filmed = bool.fromEnvironment('E2E_VIDEO');

Future<void> beat(WidgetTester t) =>
    filmed ? idle(t, const Duration(milliseconds: 900)) : Future.value();

/// Holds the last screen for a moment when the scenario is being filmed.
Future<void> endFilm(WidgetTester t) =>
    filmed ? idle(t, const Duration(seconds: 3)) : Future.value();

/// Pumps for [d] of real time.
Future<void> idle(WidgetTester t, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

/// Pumps until [finder] shows, or fails with what is on the screen.
Future<void> waitFor(
  WidgetTester t,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return beat(t);
  }
  throw TestFailure(
    'not shown after ${timeout.inSeconds}s: $finder\non screen: ${screenText()}',
  );
}

/// Pumps until [finder] shows nothing, or fails.
Future<void> waitGone(
  WidgetTester t,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isEmpty) return;
  }
  throw TestFailure(
    'still shown after ${timeout.inSeconds}s: $finder\n'
    'on screen: ${screenText()}',
  );
}

Future<void> waitUntil(
  WidgetTester t,
  bool Function() ready,
  String description, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
    if (ready()) return;
  }
  throw TestFailure(
    'Timed out waiting for $description\non screen: ${screenText()}',
  );
}

/// The texts on screen, for a failure message.
String screenText() => find
    .byType(Text)
    .evaluate()
    .map(
      (e) =>
          (e.widget as Text).data ??
          (e.widget as Text).textSpan?.toPlainText() ??
          '',
    )
    .where((s) => s.isNotEmpty)
    .join(' | ');

/// Taps a visible control after waiting for it.
Future<void> tapOn(WidgetTester t, Finder finder) async {
  await waitFor(t, finder.hitTestable());
  await t.tap(finder.hitTestable());
  await t.pump(const Duration(milliseconds: 150));
  await beat(t);
}

/// Brings [finder] into the visible part of its scrollable, dragging first if
/// a lazy list has not built it yet.
Future<void> bringIntoView(
  WidgetTester t,
  Finder finder, {
  Finder? scrollable,
  double delta = 240,
}) async {
  final scroll = scrollable ?? find.byType(Scrollable).last;
  for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
    await t.drag(scroll, Offset(0, -delta));
    await t.pump(const Duration(milliseconds: 100));
  }
  if (finder.evaluate().isNotEmpty) {
    // No animation: awaiting an animated ensureVisible outside pump() would
    // wait for frames nobody schedules on the live binding.
    await Scrollable.ensureVisible(t.element(finder.first), alignment: 0.35);
    await t.pump(const Duration(milliseconds: 160));
  }
}

/// Scrolls [finder] into view and taps it.
Future<void> scrollAndTap(
  WidgetTester t,
  Finder finder, {
  Finder? scrollable,
  double delta = 240,
}) async {
  await bringIntoView(t, finder, scrollable: scrollable, delta: delta);
  await tapOn(t, finder);
}

Future<void> typeInto(WidgetTester t, Finder field, String text) async {
  await waitFor(t, field);
  final visible = field.hitTestable();
  if (visible.evaluate().isNotEmpty) {
    await t.tap(visible);
    await t.pump(const Duration(milliseconds: 200));
  }
  await t.enterText(field, text);
  await t.pump(const Duration(milliseconds: 260));
}

Finder fieldWithLabel(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

Finder buttonWithText(String text) => find.widgetWithText(FilledButton, text);

Future<void> dismissKeyboard(WidgetTester t) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pump(const Duration(milliseconds: 180));
}

/// Types into the open place dialog and taps the result with this name.
Future<void> pickPlace(
  WidgetTester t, {
  required String typed,
  required String name,
}) async {
  await waitFor(t, find.byType(PlaceSearchDialog));
  final field = find.descendant(
    of: find.byType(PlaceSearchDialog),
    matching: find.byType(TextField),
  );
  await t.enterText(field, typed);
  await t.pump(const Duration(milliseconds: 300));
  final result = find
      .descendant(of: find.byType(PlaceSearchDialog), matching: find.text(name))
      .hitTestable();
  await waitFor(t, result);
  await dismissKeyboard(t);
  await waitFor(t, result);
  await t.tap(result);
  await t.pump(const Duration(milliseconds: 250));
  await beat(t);
}

/// Picks both ends through the journey fields, waiting for the dialog each time.
Future<void> pickBothPlaces(
  WidgetTester t, {
  String origin = 'Αλεξανδρούπολη',
  String originTyped = 'Αλεξ',
  String destination = 'Φέρες',
  String destinationTyped = 'Φερ',
}) async {
  await scrollAndTap(t, find.text('Γράψε μια πόλη ή χωριό').first);
  await pickPlace(t, typed: originTyped, name: origin);
  await scrollAndTap(t, find.text('Γράψε μια πόλη ή χωριό').first);
  await pickPlace(t, typed: destinationTyped, name: destination);
}

/// Replaces the app widget, starting a fresh app process-like session with the
/// same memory stores, closely enough for a relaunch scenario.
Future<void> pumpCarpoolApp(
  WidgetTester t, {
  required FakeNet net,
  required TokenStore tokens,
  required PushTokenStore pushTokens,
  required MapBuilder mapBuilder,
  required LinkController links,
  Future<void> Function(String text)? shareText,
  TourStore? tourStore,
  VoiceService? voice,
  SettingsStore? settings,
}) async {
  await t.pumpWidget(
    CarpoolApp(
      key: UniqueKey(),
      baseUrl: 'http://api.test',
      client: net,
      tokens: tokens,
      pushTokens: pushTokens,
      mapBuilder: mapBuilder,
      listenLinks: links.listen,
      shareText: shareText,
      // Seen already, unless a scenario is about the first run.
      tourStore: tourStore ?? MemoryTourStore(wasSeen: true),
      voice: voice,
      settings: settings ?? MemorySettingsStore(),
    ),
  );
  await t.pump(const Duration(milliseconds: 200));
}

/// Replaces the current widget with an empty one first, so the next mount is a
/// real new app state rather than a rebuild of the old one.
Future<void> relaunchCarpoolApp(
  WidgetTester t, {
  required FakeNet net,
  required TokenStore tokens,
  required PushTokenStore pushTokens,
  required MapBuilder mapBuilder,
  required LinkController links,
  Future<void> Function(String text)? shareText,
}) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 100));
  await pumpCarpoolApp(
    t,
    net: net,
    tokens: tokens,
    pushTokens: pushTokens,
    mapBuilder: mapBuilder,
    links: links,
    shareText: shareText,
  );
}

/// Pops the current route with the system back button.
Future<void> pressBack(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pump(const Duration(milliseconds: 250));
  await beat(t);
}

/// Switches to a home tab by its Greek label.
Future<void> openTab(WidgetTester t, String label) async {
  await tapOn(t, find.text(label).last);
}

/// On a screen with the bottom navigation, leaves and returns to Αρχική so
/// the home screen reads again from the server.
Future<void> refreshHome(WidgetTester t) async {
  await openTab(t, 'Διαδρομές');
  await idle(t, const Duration(seconds: 1));
  await openTab(t, 'Αρχική');
  await idle(t, const Duration(milliseconds: 500));
}

/// Asserts no request went unanswered by a scenario rule.
void expectNoMissing(FakeNet net) {
  expect(
    net.missing,
    isEmpty,
    reason: 'the app asked URLs nothing faked: ${net.missing.join(', ')}',
  );
}
