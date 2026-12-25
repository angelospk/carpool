import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/ui/appearance.dart';
import 'package:carpool/ui/profile_screen.dart';
import 'package:carpool/ui/road/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';
import 'harness.dart';

void main() {
  setUpAll(loadAppFonts);

  test('the choice is kept on the phone', () async {
    final store = MemorySettingsStore();
    final first = Appearance(store);
    await first.load();
    expect(first.value, ThemeMode.system);
    await first.choose(ThemeMode.dark);
    final again = Appearance(store);
    await again.load();
    expect(again.value, ThemeMode.dark);
  });

  for (final width in [320.0, 430.0]) {
    testWidgets('«Εμφάνιση» on the profile, $width px at ×1.5', (t) async {
      await phoneOf(t, width, height: 640);
      final look = Appearance(MemorySettingsStore());
      final f = fakeApi({
        'GET /v1/me': {
          'id': 'u',
          'name': 'Μαρία',
          'phone': '+30690',
          'rating': 4.8,
        },
      });
      await t.pumpWidget(
        AppearanceScope(
          look: look,
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: look,
            builder: (context, mode, _) => MaterialApp(
              theme: roadTheme(Brightness.light),
              darkTheme: roadTheme(Brightness.dark),
              themeMode: mode,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: ProfileScreen(api: f.api),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Σκούρα'), 200);
      await t.ensureVisible(find.text('Σκούρα'));
      await t.pumpAndSettle();
      expect(find.text('Εμφάνιση'), findsOneWidget);
      expect(find.text('Αυτόματα'), findsOneWidget);
      expect(find.text('Φωτεινή'), findsOneWidget);
      await t.tap(find.text('Σκούρα'));
      await t.pumpAndSettle();
      expect(look.value, ThemeMode.dark);
      expect(
        Theme.of(t.element(find.text('Εμφάνιση'))).brightness,
        Brightness.dark,
      );
      expect(t.takeException(), isNull);
    });
  }
}
