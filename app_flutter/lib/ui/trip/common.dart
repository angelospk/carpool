import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models.dart';
import '../road/tokens.dart';

/// Opens a link outside the app; true when something took it.
typedef Launcher = Future<bool> Function(Uri uri);

/// Launches [uri] and says [failed] when nothing took it.
Future<void> open(
  BuildContext context,
  Launcher? launcher,
  Uri uri,
  String failed,
) async {
  var done = false;
  try {
    done =
        await (launcher ??
            (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
  } catch (_) {}
  if (!done && context.mounted) say(context, failed);
}

void say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

String firstName(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .firstWhere((w) => w.isNotEmpty, orElse: () => name);

/// «Κόκκινο Toyota Yaris», from whatever the driver gave.
String carLine(Participant driver) => [
  driver.carColor,
  driver.carModel,
].whereType<String>().where((s) => s.isNotEmpty).join(' ');

Uri mapsUri(double lat, double lon, String mode) => Uri.parse(
  'https://www.google.com/maps/dir/?api=1&destination=$lat,$lon&travelmode=$mode',
);

/// A quiet paragraph.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.align});

  final String text;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      text,
      textAlign: align,
      style: TextStyle(
        color: Road.of(context).text2,
        fontSize: 16,
        height: 1.35,
      ),
    ),
  );
}

/// A large line, as the screen's one fact.
class Big extends StatelessWidget {
  const Big(this.text, {super.key, this.size = 28});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontFamily: Road.condensed,
      fontSize: size,
      height: 1.15,
      fontWeight: FontWeight.w700,
    ),
  );
}
