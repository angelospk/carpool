// The voice and the look, from the profile: a question asked aloud and
// answered, the dark theme, and the guide's chapter about the voice. The
// recogniser and the voice are fakes: an emulator has no Greek to listen with.
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/platform/voice.dart';
import 'package:carpool/ui/voice/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'backends.dart';
import 'fixtures.dart';
import 'harness.dart';

class _Ear implements Recognizer {
  @override
  Future<bool> hasGreek() async => true;

  @override
  Future<String?> listen() async => 'Πότε φεύγω;';

  @override
  Future<void> stop() async {}
}

class _Mouth implements Speaker {
  final said = <String>[];

  @override
  Future<void> say(String text, {required double rate}) async => said.add(text);

  @override
  Future<void> stop() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureAthensTime();
    initAthensTime();
  });

  testWidgets('ask when I leave, go dark, read about the voice', (t) async {
    final mouth = _Mouth();
    final e = E2E(
      t,
      voice: VoiceService(_Ear(), mouth, store: MemorySettingsStore()),
    );
    await e.startSignedIn('+306900000032', name: 'Μαρία');
    await waitFor(t, find.text('Πού πας;'));
    await openTab(t, 'Εγώ');

    await scrollAndTap(t, find.text('Φωνή'));
    await waitFor(t, find.text('Τι μπορώ να πω'));
    await tapOn(t, find.byKey(const Key('mic')));
    await waitFor(t, find.text('Δεν έχεις διαδρομή.'));
    expect(mouth.said, ['Δεν έχεις διαδρομή.']);
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Σκούρα'));
    await idle(t, const Duration(milliseconds: 500));
    expect(
      Theme.of(t.element(find.text('Σκούρα'))).brightness,
      Brightness.dark,
    );

    await scrollAndTap(t, find.text('Τι μπορώ να κάνω'), delta: -240);
    await scrollAndTap(t, find.text('Μίλα της'));
    await waitFor(t, find.text('Πήγαινέ με εκεί'));

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
