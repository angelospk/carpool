import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/channels/channels_screen.dart';
import 'package:carpool/ui/contact/contact_screen.dart';
import 'package:carpool/ui/contact/safety_prompt.dart';
import 'package:carpool/ui/music/music_screen.dart';
import 'package:carpool/ui/news/news_screen.dart';
import 'package:carpool/ui/profile_screen.dart';
import 'package:carpool/ui/radar/radar_screen.dart';
import 'package:carpool/ui/rules/rules_screen.dart';
import 'package:carpool/ui/support/support_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

const _contact = {
  'name': 'Ελένη',
  'phone': '6900000000',
  'on_start': true,
  'on_arrive': true,
  'on_late': false,
};

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  Future<void> show(WidgetTester t, Widget screen, {double scale = 1}) async {
    await bigPhone(t);
    await t.pumpWidget(scaledApp(screen, scale: scale));
    await t.pumpAndSettle();
  }

  testWidgets('support with no configured cost writes no number', (t) async {
    final f = fakeApi({
      'GET /v1/support': {'items': <Object>[], 'total_eur': null, 'donate_url': '', 'code_url': ''},
    });
    await show(t, SupportScreen(api: f.api));
    expect(find.text('Τον μήνα'), findsNothing);
    expect(find.text('Κάνε δωρεά'), findsNothing);
    expect(find.textContaining('€'), findsNothing);
  });

  testWidgets('support lists the configured costs and opens the donation page', (t) async {
    final opened = <Uri>[];
    final f = fakeApi({
      'GET /v1/support': {
        'items': [
          {'label': 'Διακομιστής', 'eur': 4.5},
        ],
        'total_eur': 4.5,
        'donate_url': 'https://example.org/give',
        'code_url': '',
      },
    });
    await show(t, SupportScreen(api: f.api, launcher: (u) async {
      opened.add(u);
      return true;
    }));
    expect(find.text('4,50 €'), findsNWidgets(2));
    await t.tap(find.text('Κάνε δωρεά'));
    expect(opened.single.toString(), 'https://example.org/give');
  });

  testWidgets('the contact screen keeps a new person and writes the test message', (t) async {
    final sent = <Uri>[];
    final routes = <String, Object>{
      'GET /v1/me/safety-contact': {'contact': _contact},
      'PUT /v1/me/safety-contact': const NoContent(),
    };
    final f = fakeApi(routes);
    await show(t, ContactScreen(api: f.api, launcher: (u) async {
      sent.add(u);
      return true;
    }));
    await t.tap(find.text('Αν αργήσω πάνω από 30′'));
    await t.pumpAndSettle();
    expect((f.bodies['PUT /v1/me/safety-contact'] as Map)['on_late'], true);
    await t.tap(find.text('Στείλε δοκιμαστικό'));
    expect(sent.single.scheme, 'sms');
    expect(sent.single.path, '6900000000');
  });

  testWidgets('the prompt says nothing without a contact and writes the trip with one', (t) async {
    final departs = DateTime.parse(tripJson['depart_earliest']! as String);
    holdClock(departs.subtract(const Duration(minutes: 10)));
    final sent = <Uri>[];
    final routes = <String, Object>{
      'GET /v1/me/safety-contact': {'contact': _contact},
      'GET /v1/trips/occ1': {...tripJson, 'role': 'driver'},
    };
    final f = fakeApi(routes);
    await show(
      t,
      Scaffold(
        body: SafetyPrompt(
          api: f.api,
          tripId: 'occ1',
          departs: departs,
          myName: 'Νίκος Π',
          launcher: (u) async {
            sent.add(u);
            return true;
          },
        ),
      ),
    );
    await t.tap(find.text('Πες σε Ελένη ότι ξεκινάς'));
    await t.pumpAndSettle();
    expect(Uri.decodeComponent(sent.single.query), contains('Νίκος πάει'));
    // A driver has no link of their own to share.
    expect(f.calls.where((c) => c.contains('share')), isEmpty);
  });

  testWidgets('a days-away trip reads no contact', (t) async {
    final departs = DateTime.utc(2030);
    holdClock(DateTime.utc(2026, 12, 1));
    final f = fakeApi({});
    await show(t, Scaffold(body: SafetyPrompt(api: f.api, tripId: 'x', departs: departs, myName: 'Α')));
    expect(f.calls, isEmpty);
  });

  testWidgets('news: what waits opens, what lapsed does not', (t) async {
    final asks = <String>[];
    holdClock(DateTime.utc(2026, 12, 14, 9));
    final f = fakeApi({
      'GET /v1/me/news': {
        'items': [
          {'kind': 'ask', 'id': 'a1', 'at': '2026-12-14T08:00:00Z', 'name': 'Μαρία', 'depart_at': '2026-12-14T15:00:00Z'},
          {'kind': 'ask_expired', 'id': 'a2', 'at': '2026-12-13T08:00:00Z', 'name': 'Γιώργος'},
        ],
      },
    });
    await show(t, NewsScreen(api: f.api, onOpenAsk: asks.add));
    await t.tap(find.text('Μαρία ζητά θέση'));
    await t.tap(find.text('Αίτημα από Γιώργος'));
    expect(asks, ['a1']);
  });

  testWidgets('radar: a found ride can be turned down and a watch paused', (t) async {
    holdClock(DateTime.utc(2026, 12, 14, 9));
    final f = fakeApi({
      'GET /v1/me/watches': {
        'watches': [
          {
            'id': 'w1',
            'origin': {'lat': 40.8, 'lon': 25.8, 'label': 'Αλεξανδρούπολη'},
            'destination': {'lat': 41.1, 'lon': 25.4, 'label': 'Κομοτηνή'},
            'days': [5],
            'active': true,
            'hits': [
              {
                'occurrence_id': 'o1',
                'destination_label': 'Κομοτηνή',
                'destination_lat': 41.1,
                'destination_lon': 25.4,
                'depart_at': '2026-12-18T15:00:00Z',
                'seats_free': 2,
              },
            ],
          },
        ],
      },
      'POST /v1/me/watches/w1/dismiss': const NoContent(),
      'PATCH /v1/me/watches/w1': const NoContent(),
    });
    await show(t, RadarScreen(api: f.api));
    await t.ensureVisible(find.text('Όχι αυτή'));
    await t.tap(find.text('Όχι αυτή'));
    await t.pumpAndSettle();
    expect(f.bodies['POST /v1/me/watches/w1/dismiss'], {'occurrence_id': 'o1'});
    await t.ensureVisible(find.byType(Switch));
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(f.bodies['PATCH /v1/me/watches/w1'], {'active': false});
  });

  testWidgets('rules: a tap on a word changes it and only what is kept is sent', (t) async {
    const answer = {'rules': <Object>[], 'last_week': {'yes': 0, 'no': 0}};
    final f = fakeApi({'GET /v1/me/rules': answer, 'PUT /v1/me/rules': answer});
    await show(t, RulesScreen(api: f.api));
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    final sent = (f.bodies['PUT /v1/me/rules'] as Map)['rules'] as List;
    expect(sent, hasLength(1));
    expect((sent.single as Map)['kind'], 'who');
    expect((sent.single as Map)['enabled'], true);
  });

  testWidgets('rules: a changed word stays and a second tap keeps the first', (t) async {
    const answer = {'rules': <Object>[], 'last_week': {'yes': 0, 'no': 0}};
    final f = fakeApi({'GET /v1/me/rules': answer, 'PUT /v1/me/rules': answer});
    await show(t, RulesScreen(api: f.api));
    await t.tap(find.text('συνάδελφος'));
    await t.pumpAndSettle();
    expect(find.text('αγαπημένος'), findsNWidgets(2));
    await t.tap(find.byType(Switch).at(1));
    await t.pumpAndSettle();
    final sent = (f.bodies['PUT /v1/me/rules'] as Map)['rules'] as List;
    expect([for (final r in sent) (r as Map)['enabled']], [false, true]);
  });

  testWidgets('channels: a saved handle can be corrected', (t) async {
    final f = fakeApi({
      'GET /v1/me/channels': {'off': <Object>[], 'hidden': false},
      'GET /v1/me': {'phone': '+306900000000', 'instagram_handle': 'nikso'},
      'PATCH /v1/me': const NoContent(),
      'GET /v1/me/safety-contact': {'contact': null},
    });
    await show(t, ChannelsScreen(api: f.api));
    await t.tap(find.byTooltip('Άλλαξε: Instagram'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('handle')), 'nikos');
    await t.tap(find.text('Έτοιμο'));
    await t.pumpAndSettle();
    expect(f.bodies['PATCH /v1/me'], {'instagram_handle': 'nikos'});
  });

  testWidgets('music: a pasted line adds each one', (t) async {
    final answer = {
      'items': ['Ρεμπέτικα'],
      'shared': [
        {'name': 'Μαρία', 'items': ['Ρεμπέτικα']},
      ],
    };
    final f = fakeApi({'GET /v1/me/music': answer, 'PUT /v1/me/music': answer});
    await show(t, MusicScreen(api: f.api));
    expect(find.text('Με Μαρία: Ρεμπέτικα'), findsOneWidget);
    await t.enterText(find.byKey(const Key('music-new')), 'Ροκ, Τζαζ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/music'], {'items': ['Ρεμπέτικα', 'Ροκ', 'Τζαζ']});
  });

  testWidgets('channels: a channel closes and a missing handle is asked for', (t) async {
    final f = fakeApi({
      'GET /v1/me/channels': {'off': <Object>[], 'hidden': false},
      'PUT /v1/me/channels': const NoContent(),
      'GET /v1/me': {'phone': '+306900000000'},
      'PATCH /v1/me': const NoContent(),
      'GET /v1/me/safety-contact': {'contact': null},
    });
    await show(t, ChannelsScreen(api: f.api));
    await t.tap(find.text('Viber'));
    await t.pumpAndSettle();
    expect((f.bodies['PUT /v1/me/channels'] as Map)['off'], ['viber']);
    await t.tap(find.text('Instagram'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('handle')), 'nikos');
    await t.tap(find.text('Έτοιμο'));
    await t.pumpAndSettle();
    expect(f.bodies['PATCH /v1/me'], {'instagram_handle': 'nikos'});
  });

  // Every screen, on a narrow phone with large text, lays out without overflow.
  for (final (name, screen) in <(String, Widget Function())>[
    ('support', () => SupportScreen(api: fakeApi({'GET /v1/support': {
          'items': [{'label': 'Διακομιστής και αποθήκευση αντιγράφων', 'eur': 12.75}],
          'total_eur': 12.75, 'donate_url': 'https://x', 'code_url': 'https://y',
        }}).api)),
    ('contact', () => ContactScreen(api: fakeApi({'GET /v1/me/safety-contact': {'contact': _contact}}).api)),
    ('rules', () => RulesScreen(api: fakeApi({'GET /v1/me/rules': {'rules': <Object>[]}}).api)),
    ('music', () => MusicScreen(api: fakeApi({'GET /v1/me/music': {'items': ['Ρεμπέτικα']}}).api)),
    ('radar', () => RadarScreen(api: fakeApi({'GET /v1/me/watches': {'watches': <Object>[]}}).api)),
    ('channels', () => ChannelsScreen(api: fakeApi({
          'GET /v1/me/channels': {'off': <Object>[]},
          'GET /v1/me': {'phone': '+306900000000'},
          'GET /v1/me/safety-contact': {'contact': _contact},
        }).api)),
    ('profile', () => ProfileScreen(api: fakeApi({}).api)),
  ]) {
    testWidgets('no overflow $name at 320 px, text ×1.5', (t) async {
      await phoneOf(t, 320);
      await t.pumpWidget(scaledApp(screen(), scale: 1.5));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
