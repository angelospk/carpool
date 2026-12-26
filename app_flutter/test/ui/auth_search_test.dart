import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/ui/app_scope.dart';
import 'package:carpool/ui/auth/phone_screen.dart';
import 'package:carpool/ui/place_search.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _fere = {'id': 'pl-fere', 'name': 'Φέρες', 'area': 'Έβρος', 'lat': 40.9, 'lon': 26.2, 'kind': 'town'};
const _alex = {'id': 'pl-alex', 'name': 'Αλεξανδρούπολη', 'area': 'Έβρος', 'lat': 40.85, 'lon': 25.87, 'kind': 'city'};

const _tokens = {'access_token': 'new-access', 'refresh_token': 'new-refresh', 'expires_at': '2030-01-01T00:00:00Z'};

/// The scope sits above the MaterialApp, so routes the screens push still see it.
Widget _app(FakeSession session, Widget home) => AppScope(
      api: session.api,
      signedIn: false,
      onSignedIn: () => session.signedIn++,
      onSignedOut: () async {},
      openRoute: (_) {},
      child: MaterialApp(theme: carpoolTheme(), home: home),
    );

class FakeSession {
  FakeSession(this.api, {this.bodies = const {}});
  final Api api;
  final Map<String, Object?> bodies;
  int signedIn = 0;
}

Future<void> _tapButton(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enterPhone(WidgetTester tester, String digits) async {
  await tester.enterText(find.byType(TextField), digits);
  await tester.pump();
  await _tapButton(tester, find.widgetWithText(FilledButton, 'Στείλε κωδικό'));
}

/// From the search, through the options, to the request.
Future<void> _askForASeat(WidgetTester tester) async {
  await _tapButton(tester, find.widgetWithText(FilledButton, 'Δες επιλογές'));
  await _tapButton(tester, find.widgetWithText(FilledButton, 'Πες μου όταν βγει'));
}

/// The test font is far wider than the real one, so the phone is made wide
/// enough that two buttons in a row do not overflow because of the font alone.
Future<void> widePhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(2000, 2340);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
}

/// Types into the open place dialog and taps the result with this name.
Future<void> _pickPlace(WidgetTester tester, {required String typed, required String name}) async {
  await tester.enterText(
      find.descendant(of: find.byType(PlaceSearchDialog), matching: find.byType(TextField)), typed);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

/// Phone → OTP → the signup screen, for a number the server does not know.
Future<FakeSession> _toSignup(WidgetTester tester, Map<String, Object> extra) async {
  final f = fakeApi({
    'POST /v1/auth/otp/request': const {'dev_code': '123456'},
    'POST /v1/auth/otp/verify': const {'signup_token': 'ticket-1', 'expires_at': '2030-01-01T00:00:00Z'},
    'GET /v1/places': {'places': [_fere]},
    ...extra,
  });
  final session = FakeSession(f.api, bodies: f.bodies);
  await tester.pumpWidget(_app(session, PhoneScreen(api: f.api)));
  await _enterPhone(tester, '6900000000');
  await _tapButton(tester, find.widgetWithText(FilledButton, 'Συνέχεια'));
  expect(find.text('Πώς σε λένε;'), findsOneWidget);
  return session;
}

Future<void> _fillSignup(WidgetTester tester, {String invite = ''}) async {
  await tester.enterText(find.byType(TextField).first, 'Ελένη Τεστ');
  await tester.pump();
  await _tapButton(tester, find.text('Πόλη ή χωριό'));
  await _pickPlace(tester, typed: 'Φερ', name: 'Φέρες');
  await _tapButton(tester, find.text('Ημερομηνία γέννησης, δεν φαίνεται πουθενά'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  if (invite.isNotEmpty) {
    await tester.enterText(find.byType(TextField).last, invite);
    await tester.pump();
  }
}

void main() {
  setUpAll(initAthensTime);

  group('sign in', () {
    testWidgets('phone, then the code, then signed in with the tokens stored', (tester) async {
      await widePhone(tester);
      final f = fakeApi({
        'POST /v1/auth/otp/request': const {'dev_code': '123456'},
        'POST /v1/auth/otp/verify': _tokens,
      });
      final session = FakeSession(f.api);
      await tester.pumpWidget(_app(session, PhoneScreen(api: f.api)));
      await _enterPhone(tester, '6900000000');

      expect(f.bodies['POST /v1/auth/otp/request'], {'phone': '+306900000000'});
      expect(find.text('Γράψε τον κωδικό'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '123456');
      expect(session.signedIn, 0);

      await _tapButton(tester, find.widgetWithText(FilledButton, 'Συνέχεια'));

      expect(f.bodies['POST /v1/auth/otp/verify'], {'phone': '+306900000000', 'code': '123456'});
      expect(session.signedIn, 1);
      final stored = await f.api.tokens.read();
      expect(stored?.access, 'new-access');
      expect(stored?.refresh, 'new-refresh');
    });

    testWidgets('a code is not prefilled when the server texts it', (tester) async {
      await widePhone(tester);
      final f = fakeApi({'POST /v1/auth/otp/request': const <String, Object>{}});
      final session = FakeSession(f.api);
      await tester.pumpWidget(_app(session, PhoneScreen(api: f.api)));
      await _enterPhone(tester, '6900000000');

      expect(find.text('Γράψε τον κωδικό'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Συνέχεια')).onPressed, isNull);
    });

    testWidgets('a wrong code says so and does not sign in', (tester) async {
      await widePhone(tester);
      final f = fakeApi({
        'POST /v1/auth/otp/request': const {'dev_code': '123456'},
        'POST /v1/auth/otp/verify': Fail(401, 'invalid_code'),
      });
      final session = FakeSession(f.api);
      await tester.pumpWidget(_app(session, PhoneScreen(api: f.api)));
      await _enterPhone(tester, '6900000000');
      await _tapButton(tester, find.widgetWithText(FilledButton, 'Συνέχεια'));

      expect(find.text('Λάθος ή ληγμένος κωδικός'), findsOneWidget);
      expect(find.text('Γράψε τον κωδικό'), findsOneWidget);
      expect(session.signedIn, 0);
      final stored = await f.api.tokens.read();
      expect(stored?.access, 'a');
    });

    testWidgets('asking for too many codes says to wait, and stays on the phone screen', (tester) async {
      await widePhone(tester);
      final f = fakeApi({'POST /v1/auth/otp/request': Fail(429, 'rate_limited')});
      final session = FakeSession(f.api);
      await tester.pumpWidget(_app(session, PhoneScreen(api: f.api)));
      await _enterPhone(tester, '6900000000');

      expect(find.text('Πολλές προσπάθειες. Δοκίμασε σε λίγο.'), findsOneWidget);
      expect(find.text('Ποιο είναι το κινητό σου;'), findsOneWidget);
      expect(session.signedIn, 0);
    });
  });

  group('signing up', () {
    testWidgets('a new number finishes joining with the invite code and signs in', (tester) async {
      await widePhone(tester);
      final session = await _toSignup(tester, {'POST /v1/auth/signup/complete': _tokens});
      await _fillSignup(tester, invite: 'ab12cd');

      final born = DateTime.now();
      final expectedBirth = '${born.year - 25}-${born.month.toString().padLeft(2, '0')}-${born.day.toString().padLeft(2, '0')}';
      await _tapButton(tester, find.widgetWithText(FilledButton, 'Έτοιμο'));

      expect(session.bodies['POST /v1/auth/signup/complete'], {
        'signup_token': 'ticket-1',
        'name': 'Ελένη Τεστ',
        'home_place_id': 'pl-fere',
        'date_of_birth': expectedBirth,
        'invite_code': 'AB12CD',
      });
      expect(session.signedIn, 1);
      final stored = await session.api.tokens.read();
      expect(stored?.access, 'new-access');
    });

    testWidgets('without an invite code the field is left out of the body', (tester) async {
      await widePhone(tester);
      final session = await _toSignup(tester, {'POST /v1/auth/signup/complete': _tokens});
      await _fillSignup(tester);
      await _tapButton(tester, find.widgetWithText(FilledButton, 'Έτοιμο'));

      final body = session.bodies['POST /v1/auth/signup/complete'] as Map<String, dynamic>;
      expect(body.containsKey('invite_code'), isFalse);
      expect(session.signedIn, 1);
    });

    const refused = {
      'invite_required':
          'Χρειάζεται κωδικός πρόσκλησης. Θα τον βρεις στη σελίδα της διαδρομής που σου έστειλαν.',
      'invite_invalid': 'Αυτός ο κωδικός πρόσκλησης δεν ισχύει ή τελείωσε.',
    };
    for (final entry in refused.entries) {
      testWidgets('${entry.key} shows its text and stays on signup', (tester) async {
        await widePhone(tester);
        final session = await _toSignup(tester, {'POST /v1/auth/signup/complete': Fail(403, entry.key)});
        await _fillSignup(tester, invite: 'WRONG1');
        await _tapButton(tester, find.widgetWithText(FilledButton, 'Έτοιμο'));

        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('Πώς σε λένε;'), findsOneWidget);
        expect(session.signedIn, 0);
        final stored = await session.api.tokens.read();
        expect(stored?.access, 'a');
      });
    }
  });

  group('search', () {
    final routes = <String, Object>{'GET /v1/places': {'places': [_fere, _alex]}};

    Future<void> pickBoth(WidgetTester tester) async {
      await _tapButton(tester, find.text('Γράψε μια πόλη ή χωριό').first);
      await _pickPlace(tester, typed: 'Αλεξ', name: 'Αλεξανδρούπολη');
      await _tapButton(tester, find.text('Γράψε μια πόλη ή χωριό').first);
      await _pickPlace(tester, typed: 'Φερ', name: 'Φέρες');
    }

    testWidgets('two places, the default window and one seat make a request', (tester) async {
      await widePhone(tester);
      final f = fakeApi({
        ...routes,
        'POST /v1/requests': const {'request_id': 'req-1', 'asking': true, 'ask_id': 'ask-1'},
      });
      String? requested;
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(api: f.api, onRequested: (id) {
          requested = id;
          calls++;
        }),
      ));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Δες επιλογές')).onPressed, isNull);

      await pickBoth(tester);
      expect(find.text('Αλεξανδρούπολη · Έβρος'), findsOneWidget);
      expect(find.text('Φέρες · Έβρος'), findsOneWidget);

      await _askForASeat(tester);

      final body = f.bodies['POST /v1/requests'] as Map<String, dynamic>;
      expect(body['origin_lon'], 25.87);
      expect(body['origin_lat'], 40.85);
      expect(body['destination_lon'], 26.2);
      expect(body['destination_lat'], 40.9);
      expect(body['origin_label'], 'Αλεξανδρούπολη');
      expect(body['destination_label'], 'Φέρες');
      expect(body['seats'], 1);
      final start = DateTime.parse(body['window_start'] as String);
      final end = DateTime.parse(body['window_end'] as String);
      expect(body['window_start'], endsWith('Z'));
      expect(body['window_end'], endsWith('Z'));
      expect(start.isBefore(end), isTrue);
      expect(end.difference(start), const Duration(minutes: 60));
      expect(requested, 'req-1');
      expect(calls, 1);
    });

    testWidgets('more seats go into the body', (tester) async {
      await widePhone(tester);
      final f = fakeApi({...routes, 'POST /v1/requests': const {'request_id': 'req-2', 'asking': false}});
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(api: f.api, onRequested: (_) {}),
      ));
      await pickBoth(tester);
      await _tapButton(tester, find.byTooltip('Μία περισσότερη'));
      await _askForASeat(tester);

      expect((f.bodies['POST /v1/requests'] as Map<String, dynamic>)['seats'], 2);
    });

    testWidgets('a place outside Greece is refused with its text and no request id comes back', (tester) async {
      await widePhone(tester);
      final f = fakeApi({...routes, 'POST /v1/requests': Fail(400, 'outside_country')});
      var requested = 0;
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(api: f.api, onRequested: (_) => requested++),
      ));
      await pickBoth(tester);
      await _askForASeat(tester);

      expect(f.calls, contains('POST /v1/requests'));
      expect(find.text('Το σημείο είναι εκτός Ελλάδας.'), findsOneWidget);
      expect(requested, 0);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Πες μου όταν βγει')).onPressed, isNotNull);
    });

    testWidgets('invalid_request says to check the details', (tester) async {
      await widePhone(tester);
      final f = fakeApi({...routes, 'POST /v1/requests': Fail(400, 'invalid_request')});
      var requested = 0;
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(api: f.api, onRequested: (_) => requested++),
      ));
      await pickBoth(tester);
      await _askForASeat(tester);

      expect(find.text('Έλεγξε τα στοιχεία και δοκίμασε ξανά.'), findsOneWidget);
      expect(requested, 0);
    });
  });
}
