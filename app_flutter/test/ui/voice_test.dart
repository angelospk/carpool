import 'package:carpool/core/athens_time.dart';
import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/ui/circle/notify_screen.dart';
import 'package:carpool/ui/circle/prefs_screen.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/drive_screen.dart';
import 'package:carpool/ui/guide/guide_screen.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/my_routes_screen.dart';
import 'package:carpool/ui/options_screen.dart';
import 'package:carpool/ui/radar/radar_screen.dart';
import 'package:carpool/ui/trip/board_screen.dart';
import 'package:carpool/ui/profile_screen.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/voice/voice_screen.dart';
import 'package:carpool/ui/voice/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';
import 'harness.dart';
import 'voice_fakes.dart';

final _now = DateTime.utc(2026, 12, 28, 10); // Monday, 12:00 in Athens.

Widget app(VoiceService voice, Widget home, {double scale = 1}) => VoiceScope(
  voice: voice,
  child: scaledApp(home, scale: scale),
);

Map<String, Object> _home({
  String status = 'matched',
  String role = 'driver',
}) => {
  'server_time': _now.toIso8601String(),
  'user': {'id': 'u', 'name': 'Μαρία'},
  'next_trip': {
    'id': 't1',
    'role': role,
    'status': status,
    'depart_earliest': '2026-12-29T06:10:00Z',
    'depart_latest': '2026-12-29T06:20:00Z',
    'destination_label': 'Κομοτηνή',
  },
};

Map<String, Object> _upcoming(List<String> roles) => {
  'trips': [
    for (final (i, role) in roles.indexed)
      {
        'id': 't$i',
        'role': role,
        'status': 'matched',
        'depart_earliest': '2026-12-29T06:10:00Z',
        'depart_latest': '2026-12-29T06:20:00Z',
        'destination_label': 'Κομοτηνή',
        'route_km': 65,
      },
  ],
};

const Map<String, Object> _pending = {
  'asks': [
    {
      'id': 'a',
      'occurrence_id': 't1',
      'passenger_name': 'Ελένη',
      'detour_min': 4,
      'expires_at': '2026-12-28T11:00:00Z',
      'window_start': '2026-12-28T10:30:00Z',
      'window_end': '2026-12-28T11:30:00Z',
      'depart_earliest': '2026-12-28T10:45:00Z',
    },
  ],
};

/// Presses the microphone on the voice sheet with [words] waiting to be heard.
Future<void> say(WidgetTester t, FakeRecognizer ear, String words) async {
  ear.heard.add(words);
  await t.tap(find.byKey(const Key('mic')));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });
  setUp(() => holdClock(_now));

  testWidgets(
    'the sheet lists the drawn phrases and asks no microphone by itself',
    (t) async {
      await phoneOf(t, 390);
      final ear = FakeRecognizer();
      await t.pumpWidget(
        app(await fakeVoice(ear), VoiceScreen(api: fakeApi({}).api)),
      );
      await t.pumpAndSettle();
      expect(find.text('Τι μπορώ να πω'), findsOneWidget);
      for (final phrase in [
        '«Θέλω να πάω Κομοτηνή αύριο στις οκτώ»',
        '«Φεύγω τώρα με δύο θέσεις»',
        '«Πες του ότι αργώ πέντε λεπτά»',
        '«Πότε φεύγω;»',
        '«Σώπα για μισή ώρα»',
      ]) {
        expect(find.text(phrase), findsOneWidget);
      }
      expect(find.text('Πόσο γρήγορα μιλάει'), findsOneWidget);
      expect(find.text('Μιλάει μόνη της όταν οδηγώ'), findsOneWidget);
      expect(ear.listens, 0);
    },
  );

  testWidgets('«Πότε φεύγω;» answers from the server, aloud', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final mouth = FakeSpeaker();
    final f = fakeApi({'GET /v1/home': _home()});
    await t.pumpWidget(
      app(await fakeVoice(ear, mouth), VoiceScreen(api: f.api)),
    );
    await say(t, ear, 'πότε φεύγω');
    expect(find.text('Φεύγεις αύριο στις 08:10.'), findsOneWidget);
    expect(mouth.said, ['Φεύγεις αύριο στις 08:10.']);
  });

  testWidgets('no trip, no time', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({
      'GET /v1/home': {'server_time': _now.toIso8601String()},
    });
    await t.pumpWidget(app(await fakeVoice(ear), VoiceScreen(api: f.api)));
    await say(t, ear, 'Πότε φεύγω;');
    expect(find.text('Δεν έχεις διαδρομή.'), findsOneWidget);
  });

  testWidgets('a message goes only after the yes on screen', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({
      'GET /v1/home': _home(),
      'POST /v1/trips/t1/messages': {
        'id': 'm',
        'sender_id': 'u',
        'body': 'x',
        'created_at': _now.toIso8601String(),
      },
    });
    await t.pumpWidget(app(await fakeVoice(ear), VoiceScreen(api: f.api)));
    await say(t, ear, 'Πες του ότι αργώ πέντε λεπτά');
    expect(find.text('Να στείλω «Αργώ 5 λεπτά»;'), findsOneWidget);
    expect(f.calls, isNot(contains('POST /v1/trips/t1/messages')));
    await t.tap(find.text('Άκυρο'));
    await t.pumpAndSettle();
    expect(f.calls, isNot(contains('POST /v1/trips/t1/messages')));
    await say(t, ear, 'Πες του ότι αργώ πέντε λεπτά');
    await t.tap(find.text('Στείλε'));
    await t.pumpAndSettle();
    expect(f.bodies['POST /v1/trips/t1/messages'], {'body': 'Αργώ 5 λεπτά'});
    expect(find.text('Στάλθηκε.'), findsOneWidget);
  });

  testWidgets('«Αύριο δεν πάω» cancels only after the yes on screen', (
    t,
  ) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({
      'GET /v1/trips/upcoming': _upcoming(['driver']),
      'DELETE /v1/trips/t0': const NoContent(),
    });
    await t.pumpWidget(app(await fakeVoice(ear), VoiceScreen(api: f.api)));
    await say(t, ear, 'Αύριο δεν πάω');
    expect(find.text('Ακύρωση διαδρομής'), findsOneWidget);
    expect(f.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    await t.tap(find.text('Άκυρο'));
    await t.pumpAndSettle();
    expect(f.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    await say(t, ear, 'Αύριο δεν πάω');
    await t.tap(find.text('Ακύρωση διαδρομής'));
    await t.pumpAndSettle();
    expect(f.calls.where((c) => c.startsWith('DELETE')), hasLength(1));
  });

  testWidgets('a journey fills the search and asks nobody', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({
      'GET /v1/places': {
        'places': [
          {
            'id': 'k',
            'name': 'Κομοτηνή',
            'area': 'Ροδόπη',
            'lat': 41.1,
            'lon': 25.4,
          },
        ],
      },
    });
    await t.pumpWidget(app(await fakeVoice(ear), VoiceScreen(api: f.api)));
    await say(t, ear, 'Θέλω να πάω Κομοτηνή αύριο στις οκτώ');
    final search = t.widget<SearchScreen>(find.byType(SearchScreen));
    expect(search.initialDestination!.name, 'Κομοτηνή');
    expect(search.initialDay!.day, 29);
    expect(search.initialWindow, (
      const TimeOfDay(hour: 7, minute: 30),
      const TimeOfDay(hour: 8, minute: 30),
    ));
    expect(f.calls.where((c) => c.startsWith('POST')), isEmpty);
  });

  testWidgets('what is not understood does nothing', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({});
    await t.pumpWidget(app(await fakeVoice(ear), VoiceScreen(api: f.api)));
    await say(t, ear, 'ακύρωσε τα όλα');
    expect(find.text('Δεν κατάλαβα'), findsOneWidget);
    expect(f.calls, isEmpty);
  });

  testWidgets('quiet for half an hour, slower, and the rate is kept', (
    t,
  ) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final mouth = FakeSpeaker();
    final store = MemorySettingsStore();
    final voice = await fakeVoice(ear, mouth, store);
    await t.pumpWidget(app(voice, VoiceScreen(api: fakeApi({}).api)));
    await say(t, ear, 'Σώπα για μισή ώρα');
    expect(find.text('Σωπαίνω έως 12:30.'), findsOneWidget);
    await voice.say('κάτι');
    expect(mouth.said, isEmpty);
    holdClock(_now.add(const Duration(minutes: 31)));
    await say(t, ear, 'Μίλα πιο αργά');
    expect(voice.rate, 0);
    await voice.say('κάτι');
    expect(mouth.rates.last, lessThan(0.5));
    final again = await fakeVoice(FakeRecognizer(), FakeSpeaker(), store);
    expect(again.rate, 0);
  });

  testWidgets('no Greek recognition, no voice anywhere', (t) async {
    await phoneOf(t, 390);
    final voice = await fakeVoice(FakeRecognizer(greek: false));
    final f = fakeApi({
      'GET /v1/me': {'id': 'u', 'name': 'Μαρία'},
    });
    await t.pumpWidget(app(voice, ProfileScreen(api: f.api)));
    await t.pumpAndSettle();
    expect(find.text('Φωνή'), findsNothing);
    await t.pumpWidget(
      app(
        voice,
        DriveScreen(api: f.api, tripId: 't1', destination: 'Κομοτηνή'),
      ),
    );
    await t.pump();
    expect(find.byKey(const Key('mic')), findsNothing);
    await t.pumpWidget(app(voice, GuideScreen(api: f.api)));
    await t.pumpAndSettle();
    expect(find.text('Μίλα της'), findsNothing);
  });

  testWidgets('the guide shows the four new chapters as real screens', (
    t,
  ) async {
    await phoneOf(t, 390);
    final f = fakeApi({});
    await t.pumpWidget(
      app(await fakeVoice(FakeRecognizer()), GuideScreen(api: f.api)),
    );
    await t.pumpAndSettle();
    for (final (title, screen) in [
      ('Ασφάλεια', BoardScreen),
      ('Πριν φύγεις', HomeScreen),
      ('Ραντάρ', RadarScreen),
      ('Μίλα της', VoiceScreen),
    ]) {
      await t.scrollUntilVisible(find.text(title), 100);
      await t.ensureVisible(find.text(title));
      await t.pumpAndSettle();
      await t.tap(find.text(title));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(find.byType(screen), findsOneWidget, reason: title);
      expect(t.takeException(), isNull, reason: title);
      await t.tap(find.byTooltip('Πίσω').first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }
    expect(f.calls, isEmpty, reason: 'the small screens show sample data only');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a phone that turns out to have no Greek loses the voice', (
    t,
  ) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer()..loseGreek = true;
    final voice = await fakeVoice(ear);
    await t.pumpWidget(app(voice, VoiceScreen(api: fakeApi({}).api)));
    await say(t, ear, 'x');
    expect(voice.available, isFalse);
    expect(find.byKey(const Key('mic')), findsNothing);
    expect(find.text('Το κινητό δεν αναγνωρίζει ελληνικά.'), findsOneWidget);
  });

  testWidgets('the profile opens the voice', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({
      'GET /v1/me': {'id': 'u', 'name': 'Μαρία'},
    });
    await t.pumpWidget(
      app(await fakeVoice(FakeRecognizer()), ProfileScreen(api: f.api)),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Φωνή'), 200);
    await t.tap(find.text('Φωνή'));
    await t.pumpAndSettle();
    expect(find.byType(VoiceScreen), findsOneWidget);
  });

  testWidgets('prefs: a phrase sets the answer it names', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({
      'GET /v1/me/privacy': {'seen_layer': 2, 'find_layer': 2},
      'GET /v1/me/travel-prefs': {'prefs': <Object>[]},
      'PUT /v1/me/travel-prefs': const NoContent(),
    });
    await t.pumpWidget(
      app(await fakeVoice(FakeRecognizer()), PrefsScreen(api: f.api)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('«Δεν καπνίζω»'));
    await t.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/travel-prefs'], {
      'prefs': [
        {'topic': 'smoking', 'value': 0, 'must': false},
      ],
    });
  });

  testWidgets('notify: a phrase picks, and sends nothing', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({});
    await t.pumpWidget(
      app(
        await fakeVoice(ear),
        NotifyScreen(
          api: f.api,
          path: 'routes/r',
          audience: const Audience(
            message: 'Πάω Κομοτηνή.',
            favorites: 4,
            groups: [
              Group(id: 'g', name: 'Νοσοκομείο', members: 18, role: 'member'),
            ],
          ),
        ),
      ),
    );
    final group = find.byType(Switch).last;
    ear.heard.add('Μόνο στους αγαπημένους');
    await t.tap(find.byKey(const Key('mic')));
    await t.pumpAndSettle();
    expect(find.byType(VoiceScreen), findsNothing);
    expect(t.widget<Switch>(group).value, isFalse);
    await t.tap(find.text('«Σε όλες τις ομάδες»'));
    await t.pumpAndSettle();
    expect(t.widget<Switch>(group).value, isTrue);
    expect(f.calls, isEmpty);
  });

  testWidgets('driving: a new question is read aloud', (t) async {
    await phoneOf(t, 390);
    final mouth = FakeSpeaker();
    final f = fakeApi({'GET /v1/asks/pending': _pending});
    await t.pumpWidget(
      app(
        await fakeVoice(FakeRecognizer(), mouth),
        DriveScreen(api: f.api, tripId: 't1', destination: 'Κομοτηνή'),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('mic')), findsOneWidget);
    expect(mouth.said, hasLength(1));
    expect(mouth.said.single, contains('Ελένη'));
    await t.pump(const Duration(seconds: 11));
    expect(mouth.said, hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('driving: a yes heard still takes the lamp', (t) async {
    await phoneOf(t, 390);
    final ear = FakeRecognizer();
    final f = fakeApi({
      'GET /v1/asks/pending': _pending,
      'POST /v1/asks/a/accept': {'occurrence_id': 't1'},
    });
    await t.pumpWidget(
      app(
        await fakeVoice(ear),
        DriveScreen(api: f.api, tripId: 't1', destination: 'Κομοτηνή'),
      ),
    );
    await t.pump();
    await t.pump();
    Future<void> hear(String words) async {
      ear.heard.add(words);
      await t.tap(find.byKey(const Key('mic')));
      await t.pump();
      await t.pump();
    }

    await hear('ναι');
    expect(find.text('Είπες «ναι». Πάτα «Ναι».'), findsOneWidget);
    await hear('όχι');
    expect(find.text('Είπες «όχι». Πάτα «Όχι».'), findsOneWidget);
    expect(f.calls.where((c) => c.startsWith('POST')), isEmpty);
    await hear('αργότερα');
    expect(find.textContaining('Ελένη'), findsNothing);
    expect(f.calls.where((c) => c.startsWith('POST')), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('my offers have the two phrases', (t) async {
    await phoneOf(t, 320, height: 640);
    final f = fakeApi({
      'GET /v1/routes/mine': {'routes': <Object>[]},
    });
    await t.pumpWidget(
      app(
        await fakeVoice(FakeRecognizer()),
        MyRoutesScreen(api: f.api),
        scale: 1.5,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('«Αύριο δεν πάω»'), findsOneWidget);
    expect(find.text('«Φεύγω τώρα»'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final width in [320.0, 430.0]) {
    testWidgets('the voice fits $width px at text ×1.5', (t) async {
      await phoneOf(t, width, height: 640);
      final voice = await fakeVoice(FakeRecognizer());
      final f = fakeApi({
        'GET /v1/me/privacy': {'seen_layer': 2, 'find_layer': 2},
        'GET /v1/me/travel-prefs': {'prefs': <Object>[]},
        'POST /v1/options': {
          'options': <Object>[],
          'wider': {'layer': 3, 'verified_only': true},
        },
        'GET /v1/home': _home(),
        'GET /v1/asks/pending': _pending,
      });
      const town = Place(
        id: 'k',
        name: 'Κομοτηνή',
        area: 'Ροδόπη',
        lat: 41.1,
        lon: 25.4,
      );
      for (final screen in [
        OptionsScreen(
          api: f.api,
          journey: JourneyQuery(
            origin: town,
            destination: town,
            windowStart: _now,
            windowEnd: _now.add(const Duration(hours: 2)),
            seats: 1,
          ),
        ),
        HomeScreen(api: f.api, locate: () async => null),
        VoiceScreen(api: f.api),
        PrefsScreen(api: f.api),
        DriveScreen(api: f.api, tripId: 't1', destination: 'Αλεξανδρούπολη'),
        NotifyScreen(
          api: f.api,
          path: 'routes/r',
          audience: const Audience(
            message: 'Πάω Κομοτηνή.',
            favorites: 4,
            groups: [],
          ),
        ),
      ]) {
        await t.pumpWidget(app(voice, screen, scale: 1.5));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), isNull, reason: '${screen.runtimeType}');
        await t.pumpWidget(const SizedBox());
      }
    });
  }
}
