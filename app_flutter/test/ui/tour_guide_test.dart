import 'package:carpool/data/api.dart';
import 'package:carpool/main.dart';
import 'package:carpool/ui/circle/groups_screen.dart';
import 'package:carpool/ui/guide/guide_screen.dart';
import 'package:carpool/ui/tour/tour_screen.dart';
import 'package:carpool/ui/tour/tour_store.dart';
import 'package:carpool/ui/trunk_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fonts.dart';
import 'harness.dart';

class FakePermissions implements TourPermissions {
  FakePermissions({this.grant = true});
  final bool grant;
  final asked = <String>[];

  @override
  Future<bool> notifications() async {
    asked.add('notifications');
    return grant;
  }

  @override
  Future<bool> location() async {
    asked.add('location');
    return grant;
  }
}

Future<void> next(WidgetTester t, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await t.tap(find.text('Επόμενο'));
    await t.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the tour walks four steps and asks nothing by itself', (t) async {
    await phoneOf(t, 390);
    final permissions = FakePermissions();
    var done = 0;
    await t.pumpWidget(scaledApp(TourScreen(permissions: permissions, onDone: () => done++)));
    await t.pumpAndSettle();
    expect(find.text('Πες πού πας'), findsOneWidget);
    expect(find.textContaining('ΚΤΕΛ'), findsNothing);
    await next(t);
    expect(find.text('Εσύ ορίζεις ποιος σε βρίσκει'), findsOneWidget);
    await next(t);
    expect(find.text('Ξέρεις ότι μπήκες στο σωστό αμάξι'), findsOneWidget);
    await next(t);
    expect(find.text('Τι μας επιτρέπεις;'), findsOneWidget);
    await t.tap(find.text('Πίσω'));
    await t.pumpAndSettle();
    expect(find.text('Ξέρεις ότι μπήκες στο σωστό αμάξι'), findsOneWidget);
    await next(t);
    await t.tap(find.text('Πάμε'));
    expect(done, 1);
    expect(permissions.asked, isEmpty);
  });

  testWidgets('a permission is asked only when the person says yes', (t) async {
    await phoneOf(t, 390);
    final permissions = FakePermissions();
    await t.pumpWidget(scaledApp(TourScreen(permissions: permissions, onDone: () {})));
    await next(t, 3);
    Switch toggle(String key) => t.widget<Switch>(find.byKey(Key(key)));
    expect(toggle('tour-notifications').value, isFalse);
    await t.tap(find.byKey(const Key('tour-notifications')));
    await t.pumpAndSettle();
    expect(permissions.asked, ['notifications']);
    expect(toggle('tour-notifications').value, isTrue);
    expect(toggle('tour-location').value, isFalse);
  });

  testWidgets('a refused permission stays off, and skip ends the tour', (t) async {
    await phoneOf(t, 390);
    final permissions = FakePermissions(grant: false);
    var done = 0;
    await t.pumpWidget(scaledApp(TourScreen(permissions: permissions, onDone: () => done++)));
    await next(t, 3);
    await t.tap(find.byKey(const Key('tour-location')));
    await t.pumpAndSettle();
    expect(t.widget<Switch>(find.byKey(const Key('tour-location'))).value, isFalse);
    await t.tap(find.text('Παράλειψη'));
    expect(done, 1);
  });

  testWidgets('the guide lists chapters and a chapter shows the real screen', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({});
    await t.pumpWidget(scaledApp(GuideScreen(api: f.api)));
    await t.pumpAndSettle();
    expect(find.text('Τι μπορώ να κάνω'), findsOneWidget);
    await t.tap(find.text('Με συναδέλφους'));
    await t.pumpAndSettle();
    expect(find.byType(GroupsScreen), findsOneWidget);
    expect(find.text('Νοσοκομείο Κομοτηνής'), findsOneWidget);
    expect(find.text('Πήγαινέ με εκεί'), findsOneWidget);
    await t.tap(find.text('Μετά: Τι χωράει'));
    await t.pumpAndSettle();
    expect(find.byType(TrunkScreen), findsOneWidget);
    expect(f.calls, isEmpty, reason: 'the small screens show sample data only');
  });

  testWidgets('«?» on the trunk opens its chapter, and back returns', (t) async {
    await phoneOf(t, 390);
    await t.pumpWidget(scaledApp(const TrunkScreen()));
    await t.tap(find.byTooltip('Πώς δουλεύει'));
    await t.pumpAndSettle();
    expect(find.textContaining('Βάλε μία φορά τι παίρνει το αμάξι'), findsOneWidget);
    await t.tap(find.text('Πήγαινέ με εκεί'));
    await t.pumpAndSettle();
    expect(find.byType(ChapterScreen), findsNothing);
  });

  testWidgets('groups has a «?»', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({'GET /v1/groups/mine': {'groups': <Object>[]}});
    await t.pumpWidget(scaledApp(GroupsScreen(api: f.api)));
    await t.pumpAndSettle();
    expect(find.byTooltip('Πώς δουλεύει'), findsOneWidget);
  });

  testWidgets('the tour shows over home on the first run only', (t) async {
    await phoneOf(t, 390);
    final store = MemoryTourStore();
    Widget app() => CarpoolApp(
          key: UniqueKey(),
          baseUrl: 'http://api',
          client: MockClient((_) async => http.Response('{}', 200)),
          tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
          pushTokens: MemoryPushTokenStore(),
          mapBuilder: fakeMap,
          listenLinks: (_) async {},
          tourStore: store,
          tourPermissions: FakePermissions(),
        );
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    expect(find.byType(TourScreen), findsOneWidget);
    await t.tap(find.text('Παράλειψη'));
    await t.pumpAndSettle();
    expect(find.byType(TourScreen), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    expect(find.byType(TourScreen), findsNothing);
  });

  for (final width in [320.0, 430.0]) {
    testWidgets('tour and guide fit $width px at text ×1.5', (t) async {
      await phoneOf(t, width, height: 640);
      await t.pumpWidget(scaledApp(TourScreen(permissions: FakePermissions(), onDone: () {}), scale: 1.5));
      for (var i = 0; i < 4; i++) {
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        if (i < 3) await next(t);
      }
      await t.pumpWidget(scaledApp(const ChapterScreen(chapter: GuideChapter.trunk), scale: 1.5));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
