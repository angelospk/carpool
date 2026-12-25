import 'dart:async';
import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/platform/notification_router.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/harness.dart';

const request = '11111111-1111-4111-8111-111111111111';
const booking = '22222222-2222-4222-8222-222222222222';
const occurrence = '33333333-3333-4333-8333-333333333333';
const newerOccurrence = '55555555-5555-4555-8555-555555555555';
const ask = '66666666-6666-4666-8666-666666666666';

/// What the server puts in a device's `data`: every value a string.
Map<String, dynamic> payload(
  String event, {
  String requestId = request,
  String askId = '',
  String bookingId = booking,
  String occurrenceId = occurrence,
  String? key,
}) =>
    {
      'version': '1',
      'event': event,
      'idempotency_key': key ?? '$event:$bookingId',
      'request_id': requestId,
      'ask_id': askId,
      'booking_id': bookingId,
      'occurrence_id': occurrenceId,
      'trace_id': requestId,
    };

Map<String, Object?> status(String state, {String? occurrenceId}) => {
      'id': request,
      'status': state,
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Φέρες',
      'window_start': '2026-07-30T04:30:00Z',
      'window_end': '2026-07-30T05:00:00Z',
      'seats': 1,
      'booking_id': occurrenceId == null ? null : booking,
      'occurrence_id': occurrenceId,
      'server_time': '2026-07-30T04:00:00Z',
    };

const statusKey = 'GET /v1/requests/$request';

class Rig {
  Rig(Map<String, Object> routes, {Map<String, Completer<void>> holds = const {}})
      : fake = fakeApi(routes, holds: holds) {
    router = TapRouter(readRequest: fake.api.requestStatus, open: opened.add);
  }

  final ({Api api, List<String> calls, Map<String, Object?> bodies, Map<String, String> queries}) fake;
  final List<String> opened = [];
  late final TapRouter router;
  List<String> get calls => fake.calls;
}

void main() {
  test('coldStartConfirmationLoadsCurrentRequest', () async {
    final rig = Rig({statusKey: status('matched', occurrenceId: newerOccurrence)});

    // The tap that launched the app arrives before the session is read.
    rig.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(rig.opened, isEmpty);
    expect(rig.calls, isEmpty);

    rig.router.sessionReady();
    await pumpEventQueue();
    // The server is the truth: the trip it names, not the payload's.
    expect(rig.calls, [statusKey]);
    expect(rig.opened, ['/trip/$newerOccurrence']);
  });

  test('confirmationFallsBackToPayloadWhenStatusFails', () async {
    final failing = Rig({statusKey: const Fail(500, 'internal')});
    failing.router.sessionReady();
    failing.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(failing.calls, [statusKey]);
    // The request screen reads again itself; the payload's trip may be stale.
    expect(failing.opened, ['/request/$request']);

    final noRequest = Rig({});
    noRequest.router.sessionReady();
    noRequest.router.handle(payload('booking_confirmed', requestId: ''));
    await pumpEventQueue();
    expect(noRequest.calls, isEmpty);
    expect(noRequest.opened, ['/trip/$occurrence']);

  });

  test('unmatchedRequestOpensRequestScreenNotStalePayloadTrip', () async {
    // The server is the truth: a request that is not matched has no trip to
    // show, whatever the payload's occurrence says.
    for (final state in ['open', 'asking', 'cancelled', 'expired']) {
      final rig = Rig({statusKey: status(state)});
      rig.router.sessionReady();
      rig.router.handle(payload('booking_confirmed'));
      rig.router.handle(payload('booking_cancelled_for_passenger', key: 'c:$state'));
      await pumpEventQueue();
      expect(rig.opened, ['/request/$request', '/request/$request'], reason: state);
    }

    // Completed names its trip like matched does.
    final done = Rig({statusKey: status('completed', occurrenceId: newerOccurrence)});
    done.router.sessionReady();
    done.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(done.opened, ['/trip/$newerOccurrence']);
  });

  test('failedStatusReadIsRetriedByALaterTap', () async {
    final routes = <String, Object>{statusKey: const Fail(500, 'internal')};
    final rig = Rig(routes);
    rig.router.sessionReady();

    // Offline: the request's own screen, which reads again by itself.
    rig.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(rig.opened, ['/request/$request']);

    // The network is back, and the same notification is tapped again.
    routes[statusKey] = status('matched', occurrenceId: newerOccurrence);
    rig.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(rig.opened, ['/request/$request', '/trip/$newerOccurrence']);

    // That one settled it: a third tap opens nothing.
    rig.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(rig.opened.length, 2);
  });

  test('askCreatedOpensAsk', () async {
    final rig = Rig({});
    rig.router.sessionReady();
    rig.router.handle(payload('ask_created', askId: ask, bookingId: '', key: 'ask:$ask'));
    await pumpEventQueue();
    expect(rig.opened, ['/ask/$ask']);
    expect(rig.calls, isEmpty);
  });

  test('aGuestNoticeOpensItsScreen', () async {
    final rig = Rig({});
    rig.router.sessionReady();
    rig.router.handle(payload('guest_waiting', requestId: '', bookingId: '', key: 'gw'));
    rig.router.handle(payload('guest_cancelled', requestId: '', bookingId: '', key: 'gc'));
    await pumpEventQueue();
    expect(rig.opened, ['/guest', '/trip/$occurrence']);
  });

  test('legacyPayloadStillRoutes', () async {
    final rig = Rig({});
    rig.router.sessionReady();
    rig.router.handle({'ask_id': ask});
    rig.router.handle({'occurrence_id': occurrence});
    rig.router.handle({'ask_id': ask, 'occurrence_id': occurrence});
    rig.router.handle({'title': 'nothing to open'});
    // Other events keep their old data and their old routing.
    rig.router.handle({'event': 'ask_accepted', 'occurrence_id': occurrence});
    await pumpEventQueue();
    expect(rig.opened, ['/ask/$ask', '/trip/$occurrence', '/ask/$ask', '', '/trip/$occurrence']);
    expect(rig.calls, isEmpty);
  });

  test('expoBodyStringIsParsed', () async {
    final rig = Rig({statusKey: status('matched', occurrenceId: newerOccurrence)});
    rig.router.sessionReady();
    rig.router.handle({
      'title': 'Ο οδηγός είπε ναι',
      'body': jsonEncode(payload('booking_confirmed')),
    });
    rig.router.handle({
      'body': jsonEncode(payload('ask_created', askId: ask, key: 'ask:$ask')),
    });
    // A body that is only somebody's text carries no ids.
    rig.router.handle({'body': 'Ο οδηγός απάντησε'});
    await pumpEventQueue();
    expect(rig.opened.length, 3);
    expect(rig.opened.toSet(), {'/trip/$newerOccurrence', '/ask/$ask', ''});
  });

  test('duplicateTapNavigatesOnce', () async {
    final gate = Completer<void>();
    final rig = Rig(
      {statusKey: status('matched', occurrenceId: newerOccurrence)},
      holds: {statusKey: gate},
    );
    rig.router.sessionReady();

    rig.router.handle(payload('booking_confirmed'));
    rig.router.handle(payload('booking_confirmed')); // second tap while the read is out
    gate.complete();
    await pumpEventQueue();
    rig.router.handle(payload('booking_confirmed')); // and again afterwards
    await pumpEventQueue();

    expect(rig.opened, ['/trip/$newerOccurrence']);
    expect(rig.calls, [statusKey]);

    // The same twice before the session is ready also counts once.
    final cold = Rig({statusKey: status('matched', occurrenceId: newerOccurrence)});
    cold.router.handle(payload('booking_confirmed'));
    cold.router.handle(payload('booking_confirmed'));
    cold.router.sessionReady();
    await pumpEventQueue();
    expect(cold.opened, ['/trip/$newerOccurrence']);
  });

  test('staleCancellationFollowsCurrentStatus', () async {
    // The old booking was cancelled, a newer one was confirmed for the same
    // request, and the cancellation arrives late.
    final rig = Rig({statusKey: status('matched', occurrenceId: newerOccurrence)});
    rig.router.sessionReady();
    rig.router.handle(payload('booking_cancelled_for_passenger'));
    await pumpEventQueue();
    expect(rig.calls, [statusKey]);
    expect(rig.opened, ['/trip/$newerOccurrence']);

    // Nothing newer: the request is open again, and the request screen says so.
    final plain = Rig({statusKey: status('open')});
    plain.router.sessionReady();
    plain.router.handle(payload('booking_cancelled_for_passenger'));
    await pumpEventQueue();
    expect(plain.opened, ['/request/$request']);

    // A driver reads no passenger's request: the trip itself opens.
    final driver = Rig({});
    driver.router.sessionReady();
    driver.router.handle(payload('booking_cancelled_for_driver'));
    await pumpEventQueue();
    expect(driver.calls, isEmpty);
    expect(driver.opened, ['/trip/$occurrence']);

    // An empty trip goes home.
    final empty = Rig({});
    empty.router.sessionReady();
    empty.router.handle(payload('booking_cancelled_for_driver', occurrenceId: ''));
    await pumpEventQueue();
    expect(empty.opened, ['']);
  });

  test('signedOutDropsQueuedTap', () async {
    final rig = Rig({statusKey: status('matched', occurrenceId: newerOccurrence)});
    rig.router.handle(payload('booking_confirmed'));
    rig.router.sessionEnded(); // the stored session turned out to be none
    rig.router.sessionReady(); // a later sign-in must not resurrect it
    await pumpEventQueue();
    expect(rig.opened, isEmpty);
    expect(rig.calls, isEmpty);

    // A tap while nobody is signed in is dropped too.
    final out = Rig({});
    out.router.sessionReady();
    out.router.sessionEnded();
    out.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    expect(out.opened, isEmpty);
    expect(out.calls, isEmpty);

    // A read still out when the account leaves opens nothing for the next one.
    final gate = Completer<void>();
    final leaving = Rig(
      {statusKey: status('matched', occurrenceId: newerOccurrence)},
      holds: {statusKey: gate},
    );
    leaving.router.sessionReady();
    leaving.router.handle(payload('booking_confirmed'));
    await pumpEventQueue();
    leaving.router.sessionEnded();
    gate.complete();
    await pumpEventQueue();
    expect(leaving.opened, isEmpty);
  });

  test('invalidIdIsIgnored', () async {
    final rig = Rig({});
    rig.router.sessionReady();
    rig.router.handle(payload('ask_created', askId: '../../etc/passwd', key: 'k1'));
    rig.router.handle(payload('booking_cancelled_for_driver', occurrenceId: 'a/b', key: 'k2'));
    rig.router.handle({'occurrence_id': 'x' * 100});
    rig.router.handle({'ask_id': 'not an id'});
    // A bad request id is not read; the payload's own trip is used.
    rig.router.handle(payload('booking_confirmed', requestId: '1/../2', key: 'k3'));
    await pumpEventQueue();
    expect(rig.calls, isEmpty);
    expect(rig.opened, ['', '', '', '', '/trip/$occurrence']);
  });
}
