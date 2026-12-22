import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/journey_fields.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:carpool/ui/meeting_point_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:carpool/ui/trip_ticket.dart';
import 'package:flutter/material.dart' hide Ink;
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'driver_flow_test.dart' show driverTrip;
import 'harness.dart';
import 'fonts.dart';

/// A map that has not drawn: the tiles come from the network, not in a test.
Widget blankMap(BuildContext context, MapSpec spec) => const ColoredBox(color: Ink.map);

/// Pictures of the new pieces at 390×844 for the owner to look at. They run
/// only with --update-goldens or CHECK_GOLDENS: pixels differ between
/// machines, so the default test suite does not compare them.
///
///   flutter test test/ui/ui_goldens_test.dart --update-goldens
///   flutter test --dart-define=CHECK_GOLDENS=true test/ui/ui_goldens_test.dart
void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget page(List<Widget> children) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: carpoolTheme(),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      );

  TripTicket ticket(TicketRole role, TripState state, {String? stale}) => TripTicket(
        role: role,
        state: state,
        dayText: stale == null ? 'Αύριο · Δευ 14 Δεκ' : 'Σήμερα · Δευ 14 Δεκ',
        timeText: '07:35',
        timeCaption: stale == null ? 'παραλαβή · σε 10 ώρες' : 'παραλαβή · σε 45′',
        fromName: 'Λιμάνι',
        fromArea: 'Αλεξανδρούπολη',
        toName: 'Κέντρο',
        toArea: 'Κομοτηνή',
        durationText: '~45′',
        party: role == TicketRole.passenger
            ? const TicketParty(name: 'Μαρία Κ.', initials: 'ΜΚ', car: 'Toyota Yaris · λευκό', plate: 'ΑΒΗ 1234')
            : const TicketParty(name: 'Γιώργος Π.', initials: 'ΓΠ', car: '1 θέση · Λιμάνι'),
        amountText: '2,37 €',
        amountCaption: 'συνεισφορά',
        staleSince: stale,
        onRetry: stale == null ? null : () {},
        onAction: () {},
      );

  const checkGoldens = bool.fromEnvironment('CHECK_GOLDENS');
  final runGoldens = autoUpdateGoldenFiles || checkGoldens;

  testWidgets('trip ticket', (tester) async {
    await phone(tester);
    await tester.pumpWidget(page([
      ticket(TicketRole.passenger, TripState.matched),
      const SizedBox(height: 18),
      ticket(TicketRole.driver, TripState.asking),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/trip_ticket.png'));
  }, skip: !runGoldens);

  testWidgets('trip ticket, stale and other states', (tester) async {
    await phone(tester);
    await tester.pumpWidget(page([
      ticket(TicketRole.passenger, TripState.matched, stale: 'χθες 21:02'),
      const SizedBox(height: 18),
      const TripTicket(
        role: TicketRole.passenger,
        state: TripState.expired,
        dayText: 'Αύριο · Δευ 14 Δεκ',
        timeText: '07:00–08:00',
        fromName: 'Αλεξανδρούπολη',
        toName: 'Κομοτηνή',
      ),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/trip_ticket_stale.png'));
  }, skip: !runGoldens);

  testWidgets('journey fields', (tester) async {
    await phone(tester);
    final api = fakeApi(const {}).api;
    await tester.pumpWidget(page([
      const Text('Πού θες να πας;', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.7)),
      const SizedBox(height: 12),
      JourneyFields(
        api: api,
        from: const Place(id: 'a', name: 'Λιμάνι', area: 'Αλεξ/πολη', lat: 40.84, lon: 25.87),
        to: const Place(id: 'b', name: 'Κομοτηνή', area: '', lat: 41.12, lon: 25.4),
        onPlacesChanged: (_, _) {},
        today: DateTime(2026, 12, 13),
        lastDay: DateTime(2027, 1, 3),
        day: DateTime(2026, 12, 14),
        onDayChanged: (_) {},
        windowStart: const TimeOfDay(hour: 7, minute: 30),
        windowEnd: const TimeOfDay(hour: 7, minute: 40),
        onWindowChanged: (_, _) {},
        seats: 1,
        maxSeats: 4,
        onSeatsChanged: (_) {},
      ),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/journey_fields.png'));
  }, skip: !runGoldens);

  // ------------------------------------------------------------ the screens

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/$name.png'));
  }

  Future<GlobalKey<HomeScreenState>> home(WidgetTester tester, Map<String, Object> routes) async {
    holdClock(fixtureNow);
    await phone(tester);
    final key = GlobalKey<HomeScreenState>();
    await tester.pumpWidget(scaledApp(HomeScreen(key: key, api: fakeApi(routes).api, mapBuilder: blankMap)));
    await tester.pumpAndSettle();
    return key;
  }

  testWidgets('home, empty', (tester) async {
    await home(tester, {'GET /v1/home': homeEmptyJson});
    await shot(tester, 'home_empty');
  }, skip: !runGoldens);

  testWidgets('home, booked', (tester) async {
    await home(tester, {'GET /v1/home': homeBookedJson});
    await shot(tester, 'home_booked');
  }, skip: !runGoldens);

  testWidgets('home, stale', (tester) async {
    final routes = <String, Object>{'GET /v1/home': homeBookedJson};
    final key = await home(tester, routes);
    routes['GET /v1/home'] = const Fail(500, 'internal');
    key.currentState!.refresh();
    await tester.pumpAndSettle();
    await shot(tester, 'home_stale');
  }, skip: !runGoldens);

  testWidgets('ask (Ο2)', (tester) async {
    holdClock(DateTime.utc(2026, 7, 30, 3, 37));
    await phone(tester);
    final api = fakeApi({'GET /v1/asks/a1': askJson, 'GET /v1/trips/occ1': driverTrip}).api;
    await tester.pumpWidget(scaledApp(AskScreen(api: api, askId: 'a1', mapBuilder: blankMap)));
    await tester.pumpAndSettle();
    await shot(tester, 'ask');
  }, skip: !runGoldens);

  testWidgets('driver trip (Ο3)', (tester) async {
    holdClock(DateTime.utc(2026, 7, 29, 18));
    await phone(tester);
    final api = fakeApi({'GET /v1/trips/occ1': driverTrip, 'GET /v1/trips/occ1/live': liveJson}).api;
    await tester.pumpWidget(scaledApp(TripScreen(
      api: api,
      tripId: 'occ1',
      mapBuilder: blankMap,
      locate: () async => null,
      livePoll: Duration.zero,
      onStartDrive: (_) async {},
    )));
    await tester.pumpAndSettle();
    await shot(tester, 'driver_trip');
  }, skip: !runGoldens);

  Map<String, Object?> request(String state) => {
        'id': 'r1', 'status': state, 'origin_label': 'Αλεξανδρούπολη · Λιμάνι',
        'destination_label': 'Κομοτηνή', 'window_start': '2026-12-14T05:00:00Z',
        'window_end': '2026-12-14T06:00:00Z', 'seats': 1,
        'ask_expires_at': '2026-12-13T19:25:00Z', 'booking_id': null, 'occurrence_id': null,
        'server_time': '2026-12-13T19:00:00Z',
      };

  testWidgets('waiting (Ε2)', (tester) async {
    holdClock(fixtureNow);
    await phone(tester);
    final api = fakeApi({'GET /v1/requests/r1': request('asking')}).api;
    await tester.pumpWidget(scaledApp(RequestScreen(api: api, requestId: 'r1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await shot(tester, 'waiting');
    await tester.pumpWidget(const SizedBox());
  }, skip: !runGoldens);

  testWidgets('expired', (tester) async {
    holdClock(fixtureNow);
    await phone(tester);
    final api = fakeApi({'GET /v1/requests/r1': request('expired')}).api;
    await tester.pumpWidget(scaledApp(RequestScreen(api: api, requestId: 'r1')));
    await tester.pumpAndSettle();
    await shot(tester, 'expired');
    await tester.pumpWidget(const SizedBox());
  }, skip: !runGoldens);

  testWidgets('passenger confirmed (Ε3)', (tester) async {
    holdClock(DateTime.utc(2026, 7, 29, 18));
    await phone(tester);
    final api = fakeApi({'GET /v1/trips/occ1': tripJson, 'GET /v1/trips/occ1/live': liveJson}).api;
    await tester.pumpWidget(scaledApp(TripScreen(
      api: api,
      tripId: 'occ1',
      mapBuilder: blankMap,
      locate: () async => null,
      livePoll: Duration.zero,
    )));
    await tester.pumpAndSettle();
    await shot(tester, 'passenger_confirmed');
  }, skip: !runGoldens);

  testWidgets('meeting point', (tester) async {
    holdClock(DateTime.utc(2026, 7, 29, 18));
    await phone(tester);
    final api = fakeApi({'GET /v1/trips/occ1': tripJson}).api;
    await tester.pumpWidget(scaledApp(MeetingPointScreen(api: api, tripId: 'occ1', mapBuilder: blankMap)));
    await tester.pumpAndSettle();
    await shot(tester, 'meeting_point');
  }, skip: !runGoldens);
}
