// Slice 3: who finds whom. The onion, the next circle out, telling one's own,
// how somebody travels, the groups.

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/platform/deep_links.dart';
import 'package:carpool/ui/circle/groups_screen.dart';
import 'package:carpool/ui/circle/notify_screen.dart';
import 'package:carpool/ui/circle/onion_screen.dart';
import 'package:carpool/ui/circle/prefs_screen.dart';
import 'package:carpool/ui/options_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';
import 'harness.dart';

const privacyKey = 'GET /v1/me/privacy';

Map<String, Object> privacy({int seen = 2, int find = 2, bool ally = false}) => {
      'seen_layer': seen,
      'find_layer': find,
      'verified_only': false,
      'ally': ally,
      'allies_only': false,
    };

Map<String, Object?> me(String? gender) => {'id': 'me', 'name': 'Μ', 'gender': gender};

JourneyQuery journey() => JourneyQuery(
      origin: const Place(id: 'a', name: 'Αλεξανδρούπολη', area: '', lat: 40.8, lon: 25.8),
      destination: const Place(id: 'b', name: 'Κομοτηνή', area: '', lat: 41.1, lon: 25.4),
      windowStart: DateTime.utc(2026, 7, 30, 4, 30),
      windowEnd: DateTime.utc(2026, 7, 30, 5),
      seats: 1,
    );

/// The screen as a pushed route, so that popping it gives its answer.
Future<List<Object?>> pushed(WidgetTester tester, Widget screen) async {
  final popped = <Object?>[];
  final key = GlobalKey<NavigatorState>();
  await tester.pumpWidget(scaledApp(const SizedBox(), navigatorKey: key));
  key.currentState!
      .push<Object?>(MaterialPageRoute(builder: (_) => screen))
      .then(popped.add);
  await tester.pumpAndSettle();
  return popped;
}

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('the onion saves one layer for both ways, and splits when asked', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final f = fakeApi({
      privacyKey: privacy(),
      'PUT /v1/me/privacy': privacy(),
      'GET /v1/me': me('male'),
    });
    await pushed(tester, OnionScreen(api: f.api));
    expect(find.text('Με ποιους ταξιδεύω;'), findsOneWidget);
    expect(find.text('Όποιος έχει επαληθευμένο λογαριασμό'), findsOneWidget);
    expect(find.text('Γυναίκες'), findsNothing);

    await tester.tap(find.text('Όλοι στην εφαρμογή'));
    await tester.tap(find.text('Άλλο για όσους βρίσκω εγώ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Βρίσκω'));
    await tester.pumpAndSettle();
    expect(find.text('Οδηγοί επισκέπτες, χωρίς έλεγχο'), findsOneWidget);
    await tester.tap(find.text('Αγαπημένοι'));
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/privacy'], {
      'seen_layer': 3,
      'find_layer': 1,
      'verified_only': false,
      'allies_only': false,
    });
    expect(f.calls, isNot(contains('PATCH /v1/me')));
    expect(find.byType(OnionScreen), findsNothing);
  });

  testWidgets('for one search the onion answers only what differs', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final f = fakeApi({privacyKey: privacy(), 'GET /v1/me': me('female')});
    final popped =
        await pushed(tester, OnionScreen(api: f.api, ride: const RideVisibility()));
    expect(find.text('Άλλο για όσους βρίσκω εγώ'), findsNothing);
    await tester.tap(find.text('Όλοι στην εφαρμογή'));
    await tester.tap(find.text('Γυναίκες'));
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();
    expect((popped.single! as RideVisibility).toJson(), {'layer': 3, 'women_only': true});
    expect(f.calls.where((c) => c.startsWith('PUT') || c.startsWith('PATCH')), isEmpty);
  });

  testWidgets('allies only waits for somebody to say they are one', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final f = fakeApi({privacyKey: privacy(), 'GET /v1/me': me('male')});
    await pushed(tester, OnionScreen(api: f.api));
    await tester.tap(find.text('Συμμάχους ΛΟΑΤΚΙ+'));
    await tester.pumpAndSettle();
    expect(find.text('Πρώτα πες ότι είσαι σύμμαχος, στο «Ταξιδεύω έτσι».'), findsOneWidget);
    expect(tester.widgetList<Switch>(find.byType(Switch)).any((s) => s.value), isFalse);
  });

  testWidgets('an empty circle offers the next one, for this search only', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final routes = <String, Object>{
      'POST /v1/options': {
        'options': <Object>[],
        'wider': {'layer': 3, 'verified_only': true},
      },
    };
    final f = fakeApi(routes);
    await tester.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey())));
    await tester.pumpAndSettle();
    expect(find.text('Στους δικούς σου δεν βρήκα'), findsOneWidget);
    expect(find.text('Μόνο με ελεγμένη ταυτότητα'), findsOneWidget);

    routes['POST /v1/options'] = {'options': <Object>[]};
    await tester.tap(find.text('Άνοιξέ το για τώρα'));
    await tester.pumpAndSettle();
    expect((f.bodies['POST /v1/options']! as Map)['visibility'],
        {'layer': 3, 'verified_only': true});
    expect(find.text('Στους δικούς σου δεν βρήκα'), findsNothing);
  });

  testWidgets('staying with one\'s own asks, then asks who should know', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final requested = <String>[];
    final f = fakeApi({
      'POST /v1/options': {
        'options': <Object>[],
        'wider': {'layer': 3, 'verified_only': false},
      },
      'POST /v1/requests': {'request_id': 'r1', 'status': 'open'},
      'GET /v1/requests/r1/announce': {
        'message': 'Η Μαρία ψάχνει θέση για Κομοτηνή αύριο στις 08:00. Μήπως πας;',
        'favorites': 2,
        'groups': [
          {'id': 'g1', 'name': 'Νοσοκομείο', 'members': 17},
        ],
      },
      'POST /v1/requests/r1/announce': const NoContent(),
    });
    await tester.pumpWidget(scaledApp(
        OptionsScreen(api: f.api, journey: journey(), onRequested: requested.add)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Μείνε στους δικούς μου'));
    await tester.pumpAndSettle();
    expect(find.text('Ποιοι να το μάθουν;'), findsOneWidget);
    expect(find.text('2 άτομα'), findsOneWidget);
    expect((f.bodies['POST /v1/requests']! as Map).containsKey('visibility'), isFalse);

    await tester.tap(find.text('Νοσοκομείο'));
    await tester.tap(find.text('Πες το τους'));
    await tester.pumpAndSettle();
    expect(f.bodies['POST /v1/requests/r1/announce'],
        {'favorites': true, 'group_ids': <Object>[]});
    expect(requested, ['r1']);
  });

  testWidgets('with nobody to tell, nothing is asked', (tester) async {
    final f = fakeApi({
      'GET /v1/routes/t1/announce': {'message': 'x', 'favorites': 0, 'groups': <Object>[]},
    });
    late BuildContext context;
    await tester.pumpWidget(scaledApp(Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    await offerNotify(context, f.api, 'routes/t1');
    await tester.pumpAndSettle();
    expect(find.byType(NotifyScreen), findsNothing);
  });

  testWidgets('how I travel shows no answer until one is given, and saves each tap', (tester) async {
    await phoneOf(tester, 390, height: 1300);
    final f = fakeApi({
      privacyKey: privacy(),
      'GET /v1/me/travel-prefs': {
        'prefs': [
          {'topic': 'smoking', 'value': 0, 'must': true},
        ],
      },
      'PUT /v1/me/travel-prefs': const NoContent(),
      'PUT /v1/me/privacy': privacy(ally: true),
    });
    await tester.pumpWidget(scaledApp(PrefsScreen(api: f.api)));
    await tester.pumpAndSettle();
    expect(find.text('Απαραίτητο'), findsOneWidget);
    expect(find.text('Καλύτερα'), findsNothing);

    await tester.tap(find.text('Ησυχία'));
    await tester.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/travel-prefs'], {
      'prefs': [
        {'topic': 'smoking', 'value': 0, 'must': true},
        {'topic': 'talk', 'value': 0, 'must': false},
      ],
    });
    await tester.tap(find.text('Είμαι σύμμαχος ΛΟΑΤΚΙ+'));
    await tester.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/privacy'], {'ally': true});
  });

  testWidgets('a group link fills in the code, and joining is a tap', (tester) async {
    await phoneOf(tester, 390, height: 1100);
    final routes = <String, Object>{
      'GET /v1/groups/mine': {'groups': <Object>[]},
      'POST /v1/groups/join': {'id': 'g1', 'name': 'Νοσοκομείο', 'members': 18},
    };
    final f = fakeApi(routes);
    final code = parseGroupCode(Uri.parse('https://example.org/j/ABCD2345'))!;
    await tester.pumpWidget(scaledApp(GroupsScreen(api: f.api, joinCode: code)));
    await tester.pumpAndSettle();
    expect(f.calls, isNot(contains('POST /v1/groups/join')));

    routes['GET /v1/groups/mine'] = {
      'groups': [
        {'id': 'g1', 'name': 'Νοσοκομείο', 'members': 18, 'routes_this_week': 1, 'code': 'ABCD2345'},
      ],
    };
    await tester.tap(find.byTooltip('Μπες στην ομάδα'));
    await tester.pumpAndSettle();
    expect(f.bodies['POST /v1/groups/join'], {'code': 'ABCD2345'});
    expect(find.text('18 άτομα, 1 διαδρομή αυτή την εβδομάδα'), findsOneWidget);
    await tester.tap(find.text('Δείξε QR'));
    await tester.pumpAndSettle();
    expect(find.text('ABCD2345'), findsOneWidget);
  });
}
