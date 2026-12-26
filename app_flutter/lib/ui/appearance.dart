import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/settings_store.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'theme.dart';

/// «Εμφάνιση»: follow the phone, light or dark; kept on the phone.
class Appearance extends ValueNotifier<ThemeMode> {
  Appearance(this.store) : super(ThemeMode.system);

  final SettingsStore store;
  bool _chosen = false;

  Future<void> load() async {
    final saved = await store.read('theme');
    // A tap made while the store was being read wins.
    if (_chosen) return;
    value = ThemeMode.values.asNameMap()[saved] ?? ThemeMode.system;
  }

  Future<void> choose(ThemeMode mode) async {
    _chosen = true;
    value = mode;
    await store.write('theme', mode.name);
  }
}

class AppearanceScope extends InheritedNotifier<Appearance> {
  const AppearanceScope({
    super.key,
    required Appearance look,
    required super.child,
  }) : super(notifier: look);

  static Appearance? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;
}

/// The three choices, on the profile.
class AppearancePicker extends StatelessWidget {
  const AppearancePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    if (look == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Εμφάνιση',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (mode, label) in const [
                (ThemeMode.system, 'Αυτόματα'),
                (ThemeMode.light, 'Φωτεινή'),
                (ThemeMode.dark, 'Σκούρα'),
              ])
                RoadChip(
                  label,
                  on: look.value == mode,
                  onTap: () => look.choose(mode),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The dark theme: the road's night colours, cards included.
ThemeData carpoolDarkTheme() => roadTheme(Brightness.dark).copyWith(
      cardTheme: CardThemeData(
        color: Road.dark.fill,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );

/// Keeps a screen that still draws with `Ink`'s fixed light colours light in
/// the dark theme, so that it stays readable.
class LightOnly extends StatelessWidget {
  const LightOnly({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Theme(
      data: carpoolTheme(),
      child: Builder(builder: builder),
    ),
  );
}
