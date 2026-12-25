import 'dart:async';
import 'dart:convert';

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/core/geo.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/data/trip_cache.dart';
import 'package:carpool/ui/channels/channels_screen.dart';
import 'package:carpool/ui/drive_screen.dart';
import 'package:carpool/ui/guest/guest_req_screen.dart';
import 'package:carpool/ui/money/after_screen.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:carpool/ui/rules/rules_screen.dart';
import 'package:carpool/ui/trip/car_add_screen.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../data/fixtures.dart';
import 'harness.dart';

/// Ten minutes before the pick-up of the fixtures.
final _near = DateTime.utc(2026, 7, 30, 4, 28);

/// A store whose reads wait for [gate], after they have read.
class _SlowStore extends MemoryCacheStore {
  Completer<void>? gate;

  @override
  Future<String?> read() async {
    final now = value;
    await gate?.future;
    return now;
  }
}

Widget _trips(Api api, TripCache cache, {Duration poll = Duration.zero}) =>
    TripScreen(
      api: api,
      tripId: 'occ1',
      cache: cache,
      mapBuilder: fakeMap,
      locate: () async => const LatLon(40.853, 25.848),
      livePoll: poll,
      chatPoll: const Duration(minutes: 5),
    );

Future<void> _show(WidgetTester tester, Widget screen) async {
  await bigPhone(tester);
  await tester.pumpWidget(scaledApp(screen));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.tap(finder);
  await tester.pump();
}

const _noRules = {'rules': <Object>[], 'last_week': {'yes': 0, 'no': 0}};

void main() {
  setUpAll(initAthensTime);

  test('a read under way cannot bring back a copy that was erased', () async {
    clock = () => _near;
    addTearDown(() => clock = DateTime.now);
    final store = _SlowStore();
    final cache = TripCache(store);
    await cache.save(TripDetail.fromJson(Map<String, dynamic>.from(tripJson)));
    // One expired entry, so that the read has something to prune and write.
    final all = jsonDecode(store.value!) as Map;
    all['old'] = {...all['occ1'] as Map, 'expires': '2020-01-01T00:00:00Z'};
    store.value = jsonEncode(all);

    store.gate = Completer<void>();
    final reading = cache.read('occ1');
    final clearing = cache.clear();
    await pumpEventQueue();
    store.gate!.complete();
    await reading;
    await clearing;
    expect(store.value, isNull);
  });

  testWidgets('a reveal that answers late dials nobody', (tester) async {
    final hold = Completer<void>();
    Map<String, Object?> guest(String id) => {
      'id': id,
      'name': id,
      'stop': 's',
      'destination': 'd',
      'seats': 1,
      'depart': '2026-12-26T15:40:00Z',
      'expires_at': '2026-12-26T15:35:00Z',
      'revealed': false,
    };
    final routes = <String, Object>{
      'GET /v1/guest/requests': {'requests': [guest('g1')]},
      'POST /v1/guest/requests/g1/reveal': {'phone': '+306900000002'},
    };
    final f = fakeApi(routes, holds: {'POST /v1/guest/requests/g1/reveal': hold});
    final dialled = <Uri>[];
    await _show(tester, GuestReqScreen(api: f.api, dial: (u) async {
      dialled.add(u);
      return true;
    }));
    await _tap(tester, find.text('Μίλα του πρώτα'));
    routes['GET /v1/guest/requests'] = {'requests': [guest('g2')]};
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    hold.complete();
    await tester.pumpAndSettle();
    expect(dialled, isEmpty);
    expect(find.text('+306900000002'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('two seats owe two shares', (tester) async {
    final trip = TripDetail.fromJson({
      ...tripJson,
      'status': 'completed',
      'price_eur': 4,
      'final_price_eur': 3,
      'passengers': [
        {'id': 'p1', 'name': 'Ελένη', 'seats': 2, 'final_price_eur': 3},
      ],
    });
    await _show(tester, AfterScreen(api: fakeApi({}).api, trip: trip));
    expect(find.text('6 €'), findsOneWidget);
    expect(find.text('8 €'), findsOneWidget);
  });

  testWidgets('a server slower than the poll still gets its question shown', (tester) async {
    final api = Api(
      baseUrl: 'http://api',
      tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
      client: MockClient((req) async {
        await Future<void>.delayed(const Duration(seconds: 3));
        return http.Response(
          jsonEncode({
            'asks': [
              {
                'id': 'a1',
                'occurrence_id': 't1',
                'passenger_name': 'Μαρία',
                'detour_min': 3,
                'detour_km': 1.2,
                'price_eur': 4,
                'seats': 1,
                'window_start': '2026-12-26T06:00:00Z',
                'window_end': '2026-12-26T06:30:00Z',
                'depart_earliest': '2026-12-26T06:10:00Z',
                'expires_at': '2099-01-01T00:00:00Z',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await bigPhone(tester);
    await tester.pumpWidget(scaledApp(DriveScreen(
      api: api,
      tripId: 't1',
      destination: 'Κομοτηνή',
      poll: const Duration(seconds: 1),
    )));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('Μαρία: στον δρόμο σου'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('«Κανείς» stays when another switch is tapped while it saves', (tester) async {
    final hold = Completer<void>();
    final f = fakeApi({
      'GET /v1/me/channels': {'off': <Object>[], 'hidden': false},
      'GET /v1/me': {'id': 'u1', 'phone': '+306900000000', 'name': 'x'},
      'GET /v1/me/safety-contact': {'contact': null},
      'PUT /v1/me/channels': const NoContent(),
    }, holds: {'PUT /v1/me/channels': hold});
    await _show(tester, ChannelsScreen(api: f.api));
    await _tap(tester, find.text('Κανείς'));
    await _tap(tester, find.text('Viber'));
    hold.complete();
    await tester.pumpAndSettle();
    expect((f.bodies['PUT /v1/me/channels'] as Map)['hidden'], true);
  });

  testWidgets('a rule changed while a failing save is out is not lost', (tester) async {
    final hold = Completer<void>();
    var puts = 0;
    final f = fakeApi(
      {'GET /v1/me/rules': _noRules, 'PUT /v1/me/rules': _noRules},
      holds: {'PUT /v1/me/rules': hold},
      fail: (key, _) =>
          key == 'PUT /v1/me/rules' && puts++ == 0 ? const Fail(500, 'internal') : null,
    );
    await _show(tester, RulesScreen(api: f.api));
    await _tap(tester, find.byType(Switch).first);
    await _tap(tester, find.text('συνάδελφος'));
    hold.complete();
    await tester.pumpAndSettle();
    final sent = (f.bodies['PUT /v1/me/rules'] as Map)['rules'] as List;
    expect(sent.single, containsPair('enabled', true));
    expect(sent.single, containsPair('who', 'favorite'));
  });

  for (final signOut in [false, true]) {
    testWidgets(
      signOut
          ? 'a rule still waiting is not saved to the next account'
          : 'a rule still waiting is saved after the screen is left',
      (tester) async {
        final hold = Completer<void>();
        final f = fakeApi(
          {'GET /v1/me/rules': _noRules, 'PUT /v1/me/rules': _noRules},
          holds: {'PUT /v1/me/rules': hold},
        );
        await _show(tester, RulesScreen(api: f.api));
        await _tap(tester, find.byType(Switch).first);
        await _tap(tester, find.text('συνάδελφος'));
        await tester.pumpWidget(const SizedBox());
        if (signOut) {
          unawaited(f.api.signOut());
          await tester.pumpAndSettle();
        }
        hold.complete();
        await tester.pumpAndSettle();
        expect(
          f.calls.where((c) => c == 'PUT /v1/me/rules'),
          hasLength(signOut ? 1 : 2),
        );
      },
    );
  }

  testWidgets('a car found for a plate that was retyped is dropped', (tester) async {
    final hold = Completer<void>();
    final f = fakeApi(
      {'GET /v1/vehicles/plate/ABC1234': {'make': 'Toyota', 'model': 'Yaris'}},
      holds: {'GET /v1/vehicles/plate/ABC1234': hold},
    );
    await _show(tester, CarAddScreen(api: f.api));
    await tester.enterText(find.byKey(const Key('plate')), 'ABC1234');
    await _tap(tester, find.text('Βρες το'));
    await tester.enterText(find.byKey(const Key('plate')), 'XYZ9999');
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Αυτό είναι'), findsNothing);
  });

  testWidgets('an open trip goes to the phone copy when the signal goes', (tester) async {
    holdClock(_near);
    var online = true;
    final f = fakeApi({
      'GET /v1/trips/occ1': tripJson,
      'GET /v1/trips/occ1/live': liveJson,
      'PUT /v1/trips/occ1/position': const NoContent(),
    }, fail: (key, _) => online ? null : http.ClientException('offline'));
    await _show(tester, _trips(f.api, TripCache(MemoryCacheStore()),
        poll: const Duration(seconds: 10)));
    online = false;
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    await tester.pump();
    expect(find.text('Χωρίς σήμα'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('messages waiting for one account are not sent as the next', (tester) async {
    holdClock(_near);
    final cache = TripCache(MemoryCacheStore());
    await cache.save(TripDetail.fromJson(Map<String, dynamic>.from(tripJson)));
    await cache.queue('occ1', 'one');
    await cache.queue('occ1', 'two');
    final hold = Completer<void>();
    final f = fakeApi({
      'GET /v1/trips/occ1': tripJson,
      'GET /v1/trips/occ1/live': liveJson,
      'POST /v1/trips/occ1/messages': {
        'id': 'm1',
        'sender_id': 'p1',
        'sender_name': 'Ελένη',
        'body': 'x',
        'created_at': '2026-07-30T04:30:00Z',
      },
    }, holds: {'POST /v1/trips/occ1/messages': hold});
    await _show(tester, _trips(f.api, cache));
    unawaited(f.api.signOut());
    await tester.pumpAndSettle();
    hold.complete();
    await tester.pumpAndSettle();
    expect(f.calls.where((c) => c == 'POST /v1/trips/occ1/messages'), hasLength(1));
  });

  testWidgets('a late pick-up still has its boarding buttons for the driver', (tester) async {
    // Three hours after the car set off: ten minutes before this pick-up.
    holdClock(DateTime.utc(2026, 7, 30, 7, 20));
    final trip = {
      ...tripJson,
      'role': 'driver',
      'pickup_at': null,
      'passengers': [
        {
          'id': 'p1',
          'name': 'Ελένη',
          'booking_id': 'b1',
          'board': {'say': 'γαλάζιο', 'answer': 'καράβι'},
        },
      ],
      'stops': [
        {
          'kind': 'pickup',
          'mine': false,
          'passenger_id': 'p1',
          'name': 'Ελένη',
          'at': '2026-07-30T07:30:00Z',
        },
      ],
    };
    final f = fakeApi({
      'GET /v1/trips/occ1': trip,
      'GET /v1/trips/occ1/live': liveJson,
    });
    await _show(tester, _trips(f.api, TripCache(MemoryCacheStore())));
    await tester.scrollUntilVisible(find.text('Επιβίβαση'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Επιβίβαση'), findsOneWidget);
  });

  testWidgets('with the seats down only one seat can be offered', (tester) async {
    final f = fakeApi({'POST /v1/routes/preview': {'routes': <Object>[]}});
    await _show(tester, PublishScreen(api: f.api, mapBuilder: fakeMap));
    Future<void> tapShown(Finder finder) async {
      await _tap(tester, finder);
      await tester.pumpAndSettle();
    }

    await tapShown(find.text('Τι χωράει;'));
    await tapShown(find.byType(Switch));
    await tapShown(find.text('Τόσα χωράνε'));
    final button = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'Μία περισσότερη',
    );
    await tester.scrollUntilVisible(button, 150,
        scrollable: find.byType(Scrollable).last);
    expect(tester.widget<IconButton>(button).onPressed, isNull);
  });
}
