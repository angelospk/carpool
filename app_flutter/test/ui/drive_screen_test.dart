import 'package:carpool/ui/drive_screen.dart';
import 'package:carpool/ui/road/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, Object?> ask(String id, String name, {String occurrence = 't1'}) => {
      'id': id,
      'occurrence_id': occurrence,
      'passenger_name': name,
      'detour_min': 3,
      'detour_km': 1.2,
      'price_eur': 4,
      'seats': 1,
      'window_start': '2026-12-26T06:00:00Z',
      'window_end': '2026-12-26T06:30:00Z',
      'depart_earliest': '2026-12-26T06:10:00Z',
      'expires_at': '2099-01-01T00:00:00Z',
    };

void main() {
  testWidgets('one question at a time, answered by the two lamps', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/asks/pending': {
        'asks': [ask('a0', 'Αλλού', occurrence: 'other'), ask('a1', 'Μαρία'), ask('a2', 'Γιώργος')],
      },
      'POST /v1/asks/a1/accept': {'booking_id': 'b1'},
      'POST /v1/asks/a2/decline': const NoContent(),
    });
    await tester.pumpWidget(scaledApp(DriveScreen(
      api: fake.api,
      tripId: 't1',
      destination: 'Κομοτηνή',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Κομοτηνή'), findsOneWidget);
    expect(find.textContaining('Μαρία: στον δρόμο σου, +3′'), findsOneWidget);
    expect(find.textContaining('Αλλού'), findsNothing, reason: 'another trip is not asked here');

    await tester.tap(find.text('Ναι'));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('POST /v1/asks/a1/accept'));
    expect(find.textContaining('Γιώργος: στον δρόμο σου'), findsOneWidget);

    await tester.tap(find.text('Όχι'));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('POST /v1/asks/a2/decline'));
    expect(find.text('Ναι'), findsNothing);
  });

  testWidgets('«Αργότερα» answers nothing and hides the question', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/asks/pending': {'asks': [ask('a1', 'Μαρία')]},
    });
    await tester.pumpWidget(scaledApp(DriveScreen(api: fake.api, tripId: 't1', destination: 'Ξάνθη')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Αργότερα'));
    await tester.pumpAndSettle();
    expect(find.text('Κανένα αίτημα τώρα'), findsOneWidget);
    expect(fake.calls.where((c) => c.startsWith('POST')), isEmpty);
  });

  testWidgets('a server failure keeps the question; a refusal drops it', (tester) async {
    await bigPhone(tester);
    final routes = <String, Object>{
      'GET /v1/asks/pending': {'asks': [ask('a1', 'Μαρία')]},
      'POST /v1/asks/a1/accept': const Fail(500, 'internal'),
    };
    final fake = fakeApi(routes);
    await tester.pumpWidget(scaledApp(DriveScreen(api: fake.api, tripId: 't1', destination: 'Ξάνθη')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ναι'));
    await tester.pumpAndSettle();
    expect(find.text('Ναι'), findsOneWidget, reason: 'nothing was answered, so it can be tried again');

    routes['POST /v1/asks/a1/accept'] = const Fail(409, 'no_seats');
    await tester.tap(find.text('Ναι'));
    await tester.pumpAndSettle();
    expect(find.text('Ναι'), findsNothing);
  });

  testWidgets('nothing is read while the app is in the background', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({'GET /v1/asks/pending': {'asks': []}});
    await tester.pumpWidget(scaledApp(DriveScreen(api: fake.api, tripId: 't1', destination: 'Ξάνθη')));
    await tester.pumpAndSettle();
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    final before = fake.calls.length;
    await tester.pump(const Duration(seconds: 35));
    expect(fake.calls.length, before);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(fake.calls.length, before + 1);
  });

  testWidgets('a long right column on a narrow sign does not overflow', (tester) async {
    await phoneOf(tester, 320);
    await tester.pumpWidget(scaledApp(
      const Center(
        child: RoadSign(place: 'Αλεξανδρούπολη', right: '340 χλμ', rightSub: '120 ταξίδια/μήνα'),
      ),
      scale: 2,
    ));
    expect(tester.takeException(), isNull);
  });
}

