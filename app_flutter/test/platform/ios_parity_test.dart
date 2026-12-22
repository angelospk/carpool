import 'package:carpool/core/athens_time.dart';
import 'package:carpool/platform/deep_links.dart';
import 'package:carpool/platform/push.dart';
import 'package:carpool/ui/auth_screens.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import '../ui/fonts.dart';
import '../ui/harness.dart';

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  group('push platform helpers', () {
    test('pushPlatformName maps iOS and Android explicitly', () {
      expect(pushPlatformName(isIos: true), 'ios');
      expect(pushPlatformName(isIos: false), 'android');
    });

    test('expoPushTokenRequestBody builds APNs payload for iOS', () {
      expect(
        expoPushTokenRequestBody(
          isIos: true,
          deviceId: 'dev-1',
          deviceToken: 'apns-token',
          projectId: 'proj-1',
          isDebug: true,
        ),
        {
          'type': 'apns',
          'deviceId': 'dev-1',
          'development': true,
          'appId': 'gr.carpool.app.flutter',
          'deviceToken': 'apns-token',
          'projectId': 'proj-1',
        },
      );
      expect(
        expoPushTokenRequestBody(
          isIos: true,
          deviceId: 'dev-1',
          deviceToken: 'apns-token',
          projectId: 'proj-1',
          isDebug: false,
        )['development'],
        isFalse,
      );
    });

    test('expoPushTokenRequestBody builds FCM payload for Android', () {
      for (final isDebug in [true, false]) {
        expect(
          expoPushTokenRequestBody(
            isIos: false,
            deviceId: 'dev-2',
            deviceToken: 'fcm-token',
            projectId: 'proj-2',
            isDebug: isDebug,
          ),
          {
            'type': 'fcm',
            'deviceId': 'dev-2',
            'development': false,
            'appId': 'gr.carpool.app.flutter',
            'deviceToken': 'fcm-token',
            'projectId': 'proj-2',
          },
        );
      }
    });
  });

  group('parseSharedRouteToken', () {
    test('accepts custom scheme and universal link forms', () {
      expect(parseSharedRouteToken(Uri.parse('carpool://r/abc123')), 'abc123');
      expect(
        parseSharedRouteToken(
          Uri.parse('https://carpool.haroldpoi.dev/r/abc123'),
        ),
        'abc123',
      );
      expect(
        parseSharedRouteToken(
          Uri.parse('https://carpool.haroldpoi.dev/app/r/abc123'),
        ),
        'abc123',
      );
    });

    test('rejects invalid links', () {
      for (final raw in [
        'carpool://other/abc123',
        'carpool://r/',
        'carpool://r/a/b',
        'https://carpool.haroldpoi.dev/other/abc123',
        'https://carpool.haroldpoi.dev/r/a/b',
        'https://carpool.haroldpoi.dev/app/r/',
        'ftp://carpool.haroldpoi.dev/r/abc123',
      ]) {
        expect(parseSharedRouteToken(Uri.parse(raw)), isNull, reason: raw);
      }
    });
  });

  group('iOS theme and keyboard UX', () {
    test('uses dark status bar icons on cream app bar', () {
      expect(
        carpoolTheme().appBarTheme.systemOverlayStyle,
        SystemUiOverlayStyle.dark,
      );
    });

    for (final (label, size) in [
      ('iPhone SE (375x667)', const Size(375, 667)),
      ('iPhone 15 Pro (393x852)', const Size(393, 852)),
    ]) {
      testWidgets('renders key screens without overflow on $label', (
        tester,
      ) async {
        holdClock(fixtureNow);
        await phoneOf(tester, size.width, height: size.height);
        final iosTheme = carpoolTheme().copyWith(platform: TargetPlatform.iOS);
        final fake = fakeApi({'GET /v1/home': homeBookedJson});

        Widget app(Widget home) => MaterialApp(
          theme: iosTheme,
          debugShowCheckedModeBanner: false,
          home: home,
        );

        await tester.pumpWidget(
          app(
            HomeScreen(
              api: fake.api,
              mapBuilder: fakeMap,
              onOpenTrip: (_) {},
              onOpenAsk: (_) {},
              onOpenRequest: (_) {},
              onSearch: () {},
              onPublish: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(app(PhoneScreen(api: fake.api)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .keyboardDismissBehavior,
          ScrollViewKeyboardDismissBehavior.onDrag,
        );

        await tester.pumpWidget(
          app(SearchScreen(api: fake.api, now: fixtureNow)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .keyboardDismissBehavior,
          ScrollViewKeyboardDismissBehavior.onDrag,
        );

        await tester.pumpWidget(
          app(
            PublishScreen(
              api: fake.api,
              mapBuilder: fakeMap,
              today: DateTime(2026, 12, 13),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<ListView>(find.byType(ListView)).keyboardDismissBehavior,
          ScrollViewKeyboardDismissBehavior.onDrag,
        );
      });
    }
  });
}
