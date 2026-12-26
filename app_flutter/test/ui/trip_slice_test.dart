import 'package:carpool/core/athens_time.dart';
import 'package:carpool/core/geo.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/data/trip_cache.dart';
import 'package:carpool/ui/chat_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/trip/board_screen.dart';
import 'package:carpool/ui/trip/car_add_screen.dart';
import 'package:carpool/ui/trip/car_screen.dart';
import 'package:carpool/ui/trip/fetch.dart';
import 'package:carpool/ui/trip/point_photo.dart';
import 'package:carpool/ui/trip/safety_screen.dart';
import 'package:carpool/ui/trip/trust_screen.dart';
import 'package:carpool/ui/trip/wallet_screen.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../data/fixtures.dart';
import 'harness.dart';

/// Ten minutes before the pick-up of the fixtures.
final _near = DateTime.utc(2026, 7, 30, 4, 28);

const _words = {'say': 'γαλάζιο', 'answer': 'καράβι'};

final Map<String, Object?> _mine = {
  ...tripJson,
  'board': _words,
  'plate_confirmed': false,
  'come_to_you': null,
  'trust_marked': false,
};

TripDetail _detail([Map<String, Object?>? json]) =>
    TripDetail.fromJson(Map<String, dynamic>.from(json ?? _mine));

final _short = Participant.fromJson(const {
  'id': 'p1',
  'name': 'Ελένη',
  'booking_id': 'b1',
  'to_point_m': 350,
  'come_to_you': false,
});

const _trust = {
  'checks': 2,
  'needed': 3,
  'verified': false,
  'checked_by': [
    {'name': 'Άννα', 'at': '2026-12-11T10:00:00Z'},
  ],
  'ratings_count': 14,
  'rides_kept': 19,
  'rides_total': 20,
};

const _car = {
  'id': 'v1',
  'make': 'Toyota',
  'model': 'Yaris',
  'fuel': 'petrol',
  'colour': 'Κόκκινο',
  'plate': 'ΕΒΡ 4521',
  'plate_confirmations': 2,
  'badge': false,
  'ac': true,
  'is_default': true,
};

Widget _trips(
  Api api, {
  TripCache? cache,
  Duration poll = const Duration(minutes: 5),
}) => TripScreen(
  api: api,
  tripId: 'occ1',
  cache: cache ?? TripCache(MemoryCacheStore()),
  mapBuilder: fakeMap,
  locate: () async => const LatLon(40.853, 25.848),
  livePoll: poll,
  chatPoll: const Duration(minutes: 5),
);

Future<void> _open(
  WidgetTester tester,
  Widget home, {
  double width = 390,
  double scale = 1,
}) async {
  await phoneOf(tester, width);
  await tester.pumpWidget(scaledApp(home, scale: scale));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text);
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(finder.last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initAthensTime);

  testWidgets(
    'near the pick-up the passenger is told when to set off and shares the distance',
    (tester) async {
      holdClock(_near);
      final f = fakeApi({
        'GET /v1/trips/occ1': _mine,
        'GET /v1/trips/occ1/live': liveJson,
        'PUT /v1/trips/occ1/position': const NoContent(),
      });
      await phoneOf(tester, 390, height: 1400);
      await tester.pumpWidget(
        scaledApp(_trips(f.api, poll: const Duration(seconds: 10))),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Ξεκίνα σε'), findsOneWidget);
      expect(find.text('Είμαι εκεί'), findsOneWidget);
      expect(find.text('Αργώ 5′'), findsOneWidget);
      expect(find.byTooltip('Ασφάλεια'), findsOneWidget);

      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(f.calls, contains('PUT /v1/trips/occ1/position'));
      expect(find.textContaining('Ο οδηγός βλέπει'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'the car coming to the passenger is said, without who it is for',
    (tester) async {
      holdClock(_near);
      final f = fakeApi({
        'GET /v1/trips/occ1': {
          ..._mine,
          'come_to_you': {'walk_m': 350, 'walk_min': 5},
        },
        'GET /v1/trips/occ1/live': liveJson,
      });
      await phoneOf(tester, 390, height: 1400);
      await tester.pumpWidget(scaledApp(_trips(f.api)));
      await tester.pumpAndSettle();
      expect(find.text('Νίκος έρχεται σε σένα, μείνε εκεί.'), findsOneWidget);
    },
  );

  testWidgets('the two words, then the plate, then in', (tester) async {
    final f = fakeApi({
      'POST /v1/bookings/b1/plate-confirm': const NoContent(),
    });
    await _open(tester, BoardScreen(api: f.api, trip: _detail()));
    expect(find.text('γαλάζιο'), findsOneWidget);
    expect(find.text('καράβι'), findsOneWidget);
    await _tap(tester, 'Το είπε');
    expect(find.text('γαλάζιο καράβι'), findsOneWidget);
    await _tap(tester, 'Ναι, μπήκα');
    expect(f.bodies['POST /v1/bookings/b1/plate-confirm'], {'matches': true});
  });

  testWidgets('another plate is recorded and opens safety', (tester) async {
    final f = fakeApi({
      'POST /v1/bookings/b1/plate-confirm': const NoContent(),
    });
    await _open(tester, BoardScreen(api: f.api, trip: _detail()));
    await _tap(tester, 'Το είπε');
    await _tap(tester, 'Άλλη πινακίδα');
    expect(f.bodies['POST /v1/bookings/b1/plate-confirm'], {'matches': false});
    expect(find.byType(SafetyScreen), findsOneWidget);
  });

  testWidgets('safety: asking to get out shows the nearby stop', (
    tester,
  ) async {
    final launched = <Uri>[];
    final f = fakeApi({
      'GET /v1/me/safety-contact': {
        'contact': {'name': 'Άννα', 'phone': '+306900000001'},
      },
      'POST /v1/bookings/b1/stop-request': {
        'stop': {'label': 'Φέρες', 'lat': 40.89, 'lon': 26.17},
      },
    });
    await _open(
      tester,
      SafetyScreen(
        api: f.api,
        trip: _detail(),
        launcher: (u) async {
          launched.add(u);
          return true;
        },
      ),
    );
    expect(find.text('Σε Άννα, με SMS'), findsOneWidget);
    await tester.tap(find.text('Κάλεσε τώρα'));
    expect(launched.single.toString(), 'tel:112');
    await _tap(tester, 'Θέλω να κατέβω');
    expect(find.textContaining('Φέρες'), findsWidgets);
    expect(f.calls, contains('POST /v1/bookings/b1/stop-request'));
  });

  testWidgets(
    'the driver goes to a passenger short of the point, and can take it back',
    (tester) async {
      final f = fakeApi({
        'POST /v1/bookings/b1/come-to-you': {'walk_m': 350, 'walk_min': 5},
        'DELETE /v1/bookings/b1/come-to-you': const NoContent(),
      });
      await _open(
        tester,
        FetchScreen(api: f.api, tripId: 'occ1', passenger: _short),
      );
      expect(find.text('Ελένη είναι 350 μέτρα από το σημείο'), findsOneWidget);
      await _tap(tester, 'Πάω εγώ');
      expect(find.text('Ελένη σε περιμένει εκεί'), findsOneWidget);
      expect(find.text('350 μέτρα, 5′ με τα πόδια'), findsOneWidget);
      await _tap(tester, 'Άκυρο, πάω στο σημείο');
      expect(f.calls, contains('DELETE /v1/bookings/b1/come-to-you'));
    },
  );

  testWidgets('«Το σκάναρε» marks nobody; the one who looks does', (
    tester,
  ) async {
    final f = fakeApi({'POST /v1/bookings/b1/trust-mark': const NoContent()});
    await _open(
      tester,
      WalletScreen(api: f.api, bookingId: 'b1', otherIsDriver: true),
    );
    await _tap(tester, 'Ελέγχω εγώ');
    expect(f.calls, isEmpty);
    await _tap(tester, 'Ναι, ίδιο πρόσωπο');
    expect(f.bodies['POST /v1/bookings/b1/trust-mark'], {'same': true});
    expect(find.text('Σημείωσες ότι έλεγξες'), findsOneWidget);
  });

  testWidgets('trust shows the count the server gave', (tester) async {
    final f = fakeApi({
      'GET /v1/me/trust': _trust,
      'GET /v1/me': {'id': 'p1', 'phone': '+306900000031', 'name': 'Ελένη'},
    });
    await _open(tester, TrustScreen(api: f.api));
    expect(find.text('Σε έλεγξαν 2 από 3'), findsOneWidget);
    expect(find.text('14 κριτικές, 19 στα 20 ραντεβού'), findsOneWidget);
    expect(find.textContaining('Άννα '), findsOneWidget);
  });

  testWidgets('a car shows only what the server knows', (tester) async {
    final f = fakeApi({
      'GET /v1/me/vehicles': {
        'vehicles': [_car],
      },
    });
    await _open(tester, CarScreen(api: f.api));
    expect(find.text('Το είδαν 2 από 3 επιβάτες'), findsOneWidget);
    expect(find.textContaining('κυβικά'), findsNothing);
    expect(find.textContaining('€'), findsNothing);
  });

  testWidgets('a plate fills the car, and the fuel is asked', (tester) async {
    final f = fakeApi({
      'GET /v1/vehicles/plate/%CE%95%CE%92%CE%9A%204821': {
        'make': 'Toyota',
        'model': 'Yaris',
        'engine_cc': 998,
        'colour': 'Κόκκινο',
        'first_year': 2019,
        'insured': true,
        'kteo_until': '2027-06-15',
      },
      'POST /v1/me/vehicles': _car,
    });
    await _open(tester, CarAddScreen(api: f.api));
    await tester.enterText(find.byKey(const Key('plate')), 'ΕΒΚ 4821');
    await _tap(tester, 'Βρες το');
    expect(find.text('998 κυβικά, από το 2019'), findsOneWidget);
    await _tap(tester, 'Βενζίνη');
    await _tap(tester, 'Αυτό είναι');
    final sent = f.bodies['POST /v1/me/vehicles']! as Map;
    expect(sent['engine_cc'], 998);
    expect(sent['fuel'], 'petrol');
  });

  testWidgets('an unknown plate offers the form by hand', (tester) async {
    final f = fakeApi({
      'GET /v1/vehicles/plate/AAA': const Fail(404, 'plate_not_found'),
    });
    await _open(tester, CarAddScreen(api: f.api));
    await tester.enterText(find.byKey(const Key('plate')), 'AAA');
    await _tap(tester, 'Βρες το');
    expect(find.text('Δεν τη βρήκαμε στο μητρώο.'), findsOneWidget);
    expect(find.text('Γράψε τα στοιχεία'), findsOneWidget);
  });

  testWidgets('a point without a photo takes the first one', (tester) async {
    final f = fakeApi({
      'POST /v1/places/near': {
        'place': {
          'id': 'pl',
          'name': 'Φέρες',
          'area': 'Έβρος',
          'lat': 40.85,
          'lon': 25.85,
        },
      },
      'GET /v1/places/points': {
        'points': [
          {
            'id': 'pt1',
            'name': 'ΚΤΕΛ',
            'lat': 40.85,
            'lon': 25.85,
            'photo_url': null,
          },
        ],
      },
      'PUT /v1/places/points/photo': const NoContent(),
    }, fail: (key, _) => null);
    await _open(
      tester,
      Scaffold(
        body: PointPhoto(
          api: f.api,
          point: const LatLon(40.85, 25.85),
          picker: () async => Uint8List.fromList('{}'.codeUnits),
        ),
      ),
    );
    await _tap(tester, 'Φωτογραφία του σημείου');
    expect(f.queries['PUT /v1/places/points/photo'], 'point=pt1');
  });

  testWidgets('quick replies send at once and keep the draft', (tester) async {
    final f = fakeApi({
      'GET /v1/trips/occ1': {
        ..._mine,
        'driver': {
          ...(tripJson['driver']! as Map),
          'phone_channels': ['call', 'viber'],
        },
      },
      'GET /v1/trips/occ1/messages': {'messages': <Object>[]},
      'POST /v1/trips/occ1/messages': {
        'id': 'm1',
        'sender_id': 'p1',
        'sender_name': 'Ελένη',
        'body': 'Έφτασα',
        'created_at': '2026-07-30T04:30:00Z',
      },
    });
    await _open(
      tester,
      ChatScreen(api: f.api, tripId: 'occ1', myId: 'p1', poll: Duration.zero),
    );
    expect(find.text('Viber'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNothing);
    expect(find.byTooltip('Κλήση'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'μισή λέξη');
    await _tap(tester, 'Έφτασα');
    expect(f.bodies['POST /v1/trips/occ1/messages'], {'body': 'Έφτασα'});
    expect(find.text('μισή λέξη'), findsOneWidget);
  });

  testWidgets('a request whose driver called it off shows the net', (
    tester,
  ) async {
    final f = fakeApi({
      'GET /v1/requests/r1': {
        'id': 'r1',
        'status': 'asking',
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Κομοτηνή',
        'window_start': '2026-07-30T04:30:00Z',
        'window_end': '2026-07-30T05:30:00Z',
        'seats': 1,
        'asked': [
          {'status': 'accepted', 'depart_at': '2026-07-30T04:30:00Z'},
          {'status': 'pending', 'depart_at': '2026-07-30T05:00:00Z'},
          {'status': 'pending', 'depart_at': '2026-07-30T05:10:00Z'},
        ],
      },
    });
    await phoneOf(tester, 390);
    await tester.pumpWidget(
      scaledApp(RequestScreen(api: f.api, requestId: 'r1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Ο οδηγός ακύρωσε'), findsOneWidget);
    expect(find.text('Ρωτάμε ήδη 2 οδηγούς που περνούν'), findsOneWidget);
    expect(find.text('Βρήκα άλλον τρόπο'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'with no signal the trip is read from the phone, and the message goes later',
    (tester) async {
      holdClock(_near);
      final cache = TripCache(MemoryCacheStore());
      await cache.save(_detail());
      var online = false;
      final f = fakeApi({
        'GET /v1/trips/occ1': _mine,
        'GET /v1/trips/occ1/live': liveJson,
        'PUT /v1/trips/occ1/position': const NoContent(),
        'POST /v1/trips/occ1/messages': {
          'id': 'm1',
          'sender_id': 'p1',
          'sender_name': 'Ελένη',
          'body': 'x',
          'created_at': '2026-07-30T04:30:00Z',
        },
      }, fail: (key, _) => online ? null : http.ClientException('offline'));
      await _open(tester, _trips(f.api, cache: cache, poll: Duration.zero));
      expect(find.text('Χωρίς σήμα'), findsOneWidget);
      expect(find.text('Πες «γαλάζιο»'), findsOneWidget);
      expect(find.textContaining('07:38'), findsOneWidget);
      await _tap(tester, '«Έρχομαι, δύο λεπτά»');
      expect((await cache.read('occ1'))!.queued, hasLength(1));

      online = true;
      await _tap(tester, 'Δοκίμασε ξανά');
      expect(find.text('Η θέση σου'), findsOneWidget);
      expect(f.bodies['POST /v1/trips/occ1/messages'], {
        'body': 'Έρχομαι, δύο λεπτά',
      });
      expect((await cache.read('occ1'))!.queued, isEmpty);
    },
  );

  test('the copy is gone a day after the trip, and at sign-out', () async {
    final store = MemoryCacheStore();
    final cache = TripCache(store);
    holdClockNow(_near);
    await cache.save(_detail());
    expect(await cache.read('occ1'), isNotNull);
    holdClockNow(DateTime.utc(2026, 7, 31, 6));
    await cache.purge();
    expect(store.value, isNull);
    holdClockNow(_near);
    await cache.save(_detail());
    await cache.clear();
    expect(store.value, isNull);
    clock = DateTime.now;
  });

  testWidgets('every screen of the trip fits 320 px at text ×1.5', (
    tester,
  ) async {
    holdClock(_near);
    final f = fakeApi({
      'GET /v1/trips/occ1': _mine,
      'GET /v1/trips/occ1/live': liveJson,
      'GET /v1/me/trust': _trust,
      'GET /v1/me/vehicles': {
        'vehicles': [_car],
      },
      'GET /v1/me': {'id': 'p1', 'phone': '+306900000031', 'name': 'Ελένη'},
    });
    for (final screen in <Widget>[
      _trips(f.api),
      BoardScreen(api: f.api, trip: _detail()),
      SafetyScreen(api: f.api, trip: _detail()),
      FetchScreen(api: f.api, tripId: 'occ1', passenger: _short),
      WalletScreen(api: f.api, bookingId: 'b1', otherIsDriver: true),
      TrustScreen(api: f.api),
      CarScreen(api: f.api),
      CarAddScreen(api: f.api),
      ChatScreen(api: f.api, tripId: 'occ1', myId: 'p1', poll: Duration.zero),
    ]) {
      await _open(tester, screen, width: 320, scale: 1.5);
      expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
      await tester.pumpWidget(const SizedBox());
    }
  });
}

/// As [holdClock], for a plain test.
void holdClockNow(DateTime now) => clock = () => now;
