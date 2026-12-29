import 'package:flutter/material.dart' hide Ink;
import 'package:flutter/services.dart';

/// The colours and type the app draws with: a night drive.
///
/// Navy is what is settled (a booked seat, a driver), amber is what still
/// waits for somebody to act, green is confirmed. Everything sits on cream.
class Ink {
  const Ink._();

  // The palette.

  /// Settled things: the ticket, the driver, primary buttons.
  static const Color night = Color(0xFF0F1B2D);

  /// The lighter end of the night gradient, and avatars.
  static const Color night2 = Color(0xFF1D3152);

  /// Waiting, and the passenger's action.
  static const Color amber = Color(0xFFF5A524);
  static const Color amberSoft = Color(0xFFFFF2D9);

  /// Amber dark enough to read as text on [amberSoft].
  static const Color amberInk = Color(0xFF9A5B00);

  /// Icons on [amberSoft].
  static const Color amberIcon = Color(0xFFB26B00);

  /// The app background.
  static const Color cream = Color(0xFFF7F4EE);

  /// Cards.
  static const Color paper = Color(0xFFFFFFFF);

  /// The track behind segmented choices.
  static const Color segment = Color(0xFFECE7DD);

  /// An empty seat.
  static const Color seatOff = Color(0xFFCFC8BA);

  /// Confirmed.
  static const Color green = Color(0xFF14A06A);
  static const Color greenSoft = Color(0xFFE2F5EB);

  /// Green that reads on [night].
  static const Color greenOnNight = Color(0xFF5BE0A8);

  static const Color red = Color(0xFFD92D20);
  static const Color redSoft = Color(0xFFFDECEA);

  /// The blue strip of a Greek number plate.
  static const Color plate = Color(0xFF1747B5);

  /// A map that has not drawn yet.
  static const Color map = Color(0xFFE8EDF3);

  // The roles the screens draw with. Older screens use these names.

  /// Text and the marks that are not the accent.
  static const Color ink = Color(0xFF121826);

  /// Secondary text.
  static const Color muted = Color(0xFF667085);

  /// Hairline dividers and control borders.
  static const Color line = Color(0xFFE8E2D6);

  /// The app background.
  static const Color surface = cream;

  /// Primary buttons, selected items, the route line.
  static const Color accent = night;

  /// Text on the accent.
  static const Color onAccent = Color(0xFFFFFFFF);

  /// Refusals and destructive action.
  static const Color danger = red;

  /// A road that is not the one picked.
  static const Color alternative = Color(0xFF9AA5A0);

  /// The walker's own position.
  static const Color me = Color(0xFF2F6FDE);

  // Type.

  /// The UI face. Bundled, with Greek.
  static const String sans = 'Commissioner';

  /// Times, prices and plates.
  static const String mono = 'JetBrainsMono';

  // Shape.

  static const double radiusTile = 20;
  static const double radiusCard = 16;
  static const double radiusButton = 12;
  static const double radiusControl = 12;
}

/// The one theme of the app.
ThemeData carpoolTheme() {
  const scheme = ColorScheme.light(
    primary: Ink.night,
    onPrimary: Ink.onAccent,
    secondary: Ink.amber,
    onSecondary: Ink.night,
    surface: Ink.cream,
    onSurface: Ink.ink,
    error: Ink.red,
    onError: Colors.white,
    outline: Ink.line,
    outlineVariant: Ink.line,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: Ink.sans);
  final text = base.textTheme.apply(bodyColor: Ink.ink, displayColor: Ink.ink);

  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(Ink.radiusButton)),
  );
  const controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(Ink.radiusControl)),
  );
  const buttonText = TextStyle(fontFamily: Ink.sans, fontSize: 15, fontWeight: FontWeight.w600);

  return base.copyWith(
    scaffoldBackgroundColor: Ink.cream,
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: Ink.cream,
      foregroundColor: Ink.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: Ink.sans,
        color: Ink.ink,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    dividerTheme: const DividerThemeData(color: Ink.line, thickness: 1, space: 1),
    cardTheme: const CardThemeData(
      color: Ink.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Ink.radiusCard)),
        side: BorderSide(color: Ink.line),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Ink.night,
      contentTextStyle: TextStyle(fontFamily: Ink.sans, color: Colors.white, fontSize: 15),
      behavior: SnackBarBehavior.floating,
      shape: controlShape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Ink.night,
        foregroundColor: Ink.onAccent,
        disabledBackgroundColor: Ink.segment,
        disabledForegroundColor: Ink.muted,
        minimumSize: const Size(0, 52),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Ink.night,
        backgroundColor: Ink.paper,
        disabledForegroundColor: Ink.muted,
        minimumSize: const Size(0, 46),
        side: const BorderSide(color: Ink.line),
        shape: controlShape,
        textStyle: buttonText.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Ink.night,
        textStyle: buttonText.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: Ink.night),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(controlShape),
        side: const WidgetStatePropertyAll(BorderSide(color: Ink.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Ink.night : Ink.paper,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Ink.onAccent : Ink.ink,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: Ink.sans, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Ink.paper,
      selectedColor: Ink.night,
      side: const BorderSide(color: Ink.line),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      labelStyle: const TextStyle(fontFamily: Ink.sans, color: Ink.ink, fontSize: 14),
      secondaryLabelStyle:
          const TextStyle(fontFamily: Ink.sans, color: Ink.onAccent, fontSize: 14),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Ink.paper,
      hintStyle: const TextStyle(color: Ink.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        borderSide: const BorderSide(color: Ink.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        borderSide: const BorderSide(color: Ink.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        borderSide: const BorderSide(color: Ink.night, width: 1.5),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Ink.amber),
    dialogTheme: const DialogThemeData(
      backgroundColor: Ink.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Ink.radiusTile))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Ink.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ink.radiusTile)),
      ),
    ),
  );
}

/// The widest a column of content gets. A phone is narrower than this; on a
/// tablet or a wide window the column stays readable, in the middle.
const double _maxContentWidth = 640;

/// The space beside the content column.
double pageGutter(BuildContext context) {
  final side = (MediaQuery.sizeOf(context).width - _maxContentWidth) / 2;
  return side > 16 ? side : 16;
}

/// The title over a group of rows or cards.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(color: Ink.muted, fontSize: 13, fontWeight: FontWeight.w500),
  );
}

/// Text in the mono face: times, prices, plates.
TextStyle monoStyle({
  double size = 14,
  Color color = Ink.ink,
  FontWeight weight = FontWeight.w500,
  double? letterSpacing,
}) =>
    TextStyle(
      fontFamily: Ink.mono,
      fontSize: size,
      color: color,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: 1,
    );

/// An icon and a label for a button, that wraps instead of overflowing.
class IconLabel extends StatelessWidget {
  const IconLabel({super.key, required this.icon, required this.label});

  /// An [Icon] or a glyph, about 20 px.
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
  }
}
