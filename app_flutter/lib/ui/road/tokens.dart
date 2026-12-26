import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The colours of the road: the names in `design/styles.css`, light and dark.
///
/// Yellow means three things only: a place name on a sign, the voice, and on a
/// dark ground what concerns you now.
@immutable
class Road extends ThemeExtension<Road> {
  const Road({
    required this.blue,
    required this.link,
    required this.bg,
    required this.raise,
    required this.fill,
    required this.fill2,
    required this.line,
    required this.edge,
    required this.ink,
    required this.text2,
    required this.blueSoft,
    required this.sky,
    required this.bad,
  });

  static const Color yellow = Color(0xFFFFCF24);
  static const Color night = Color(0xFF0A1222);
  static const Color night2 = Color(0xFF1F2D47);
  static const Color inkLight = Color(0xFF0E1726);
  static const Color car = Color(0xFFDC4238);

  static const String sans = 'SofiaSans';
  static const String condensed = 'SofiaSansCondensed';

  /// Motion, as the prototype names it.
  static const Duration tap = Duration(milliseconds: 160);
  static const Duration change = Duration(milliseconds: 400);
  static const Duration scene = Duration(milliseconds: 1100);
  static const Curve ease = Cubic(.2, .8, .2, 1);

  static const Road light = Road(
    blue: Color(0xFF0B4FB3),
    link: Color(0xFF0B4FB3),
    bg: Color(0xFFFFFFFF),
    raise: Color(0xFFFFFFFF),
    fill: Color(0xFFEEF2F7),
    fill2: Color(0xFFE3E9F1),
    line: Color(0xFFE1E7EF),
    edge: Color(0xFFD5DFEC),
    ink: inkLight,
    text2: Color(0xFF4B5668),
    blueSoft: Color(0xFFE7EFFB),
    sky: Color(0xFFDFE8F4),
    bad: Color(0xFFB42318),
  );

  static const Road dark = Road(
    blue: Color(0xFF2467D1),
    link: Color(0xFF9CC0FF),
    bg: Color(0xFF0F1828),
    raise: Color(0xFF33456A),
    fill: Color(0xFF1D2A42),
    fill2: Color(0xFF263654),
    line: Color(0xFF2A3854),
    edge: Color(0xFF3A4A68),
    ink: Color(0xFFEEF3FA),
    text2: Color(0xFFA9B7CC),
    blueSoft: Color(0xFF1F3A69),
    sky: Color(0xFF2B3D5E),
    bad: Color(0xFFFFA296),
  );

  final Color blue;

  /// Blue text. Never [blue] itself: it does not read on the dark ground.
  final Color link;
  final Color bg;
  final Color raise;
  final Color fill;
  final Color fill2;
  final Color line;
  final Color edge;
  final Color ink;
  final Color text2;
  final Color blueSoft;
  final Color sky;
  final Color bad;

  static Road of(BuildContext context) =>
      Theme.of(context).extension<Road>() ?? light;

  @override
  Road copyWith() => this;

  @override
  Road lerp(Road? other, double t) => t < .5 || other == null ? this : other;
}

/// The theme of the redesigned screens.
ThemeData roadTheme(Brightness brightness) {
  final r = brightness == Brightness.dark ? Road.dark : Road.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: r.blue,
    brightness: brightness,
  ).copyWith(
    primary: r.blue,
    onPrimary: Colors.white,
    surface: r.bg,
    onSurface: r.ink,
    error: r.bad,
    outline: r.line,
    outlineVariant: r.line,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: Road.sans,
    // The Sofia faces have no prime (′), which every minute count uses.
    fontFamilyFallback: const ['Commissioner'],
  );
  return base.copyWith(
    extensions: [r],
    scaffoldBackgroundColor: r.bg,
    textTheme: base.textTheme.apply(bodyColor: r.ink, displayColor: r.ink),
    appBarTheme: AppBarTheme(
      backgroundColor: r.bg,
      foregroundColor: r.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    dividerTheme: DividerThemeData(color: r.line, thickness: 1, space: 1),
  );
}
