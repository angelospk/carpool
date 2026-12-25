import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/voice_commands.dart';
import '../road/widgets.dart';
import 'voice_screen.dart';
import 'voice_service.dart';

/// The microphone and the two phrases of a screen, or null on a phone with no
/// Greek recognition. Tapping a phrase does what saying it would; [local] is
/// what only this screen can do.
Widget? voiceBar(
  BuildContext context,
  Api api, {
  required String left,
  String? right,
  Map<VoiceKind, VoidCallback> local = const {},
}) {
  if (VoiceScope.of(context) == null) return null;
  VoidCallback tap(String phrase) =>
      local[parseCommand(phrase)?.kind] ??
      () => openVoice(context, api, local: local, words: phrase);
  return SayBar(
    left: left,
    right: right,
    onLeft: tap(left),
    onRight: right == null ? null : tap(right),
    onMic: () => openVoice(context, api, local: local, listen: true),
  );
}

/// The one sheet every microphone opens.
void openVoice(
  BuildContext context,
  Api api, {
  Map<VoiceKind, VoidCallback> local = const {},
  bool listen = false,
  String? words,
}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) =>
          VoiceScreen(api: api, local: local, listen: listen, words: words),
    ),
  );
}
