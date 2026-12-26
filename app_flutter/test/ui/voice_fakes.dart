import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/platform/voice.dart';
import 'package:carpool/ui/voice/voice_service.dart';

class FakeRecognizer implements Recognizer {
  FakeRecognizer({this.greek = true});

  bool greek;

  /// What the next presses of the microphone hear.
  final heard = <String>[];

  /// The next press finds that the phone has no Greek after all.
  bool loseGreek = false;
  int listens = 0;

  @override
  Future<bool> hasGreek() async => greek;

  @override
  Future<String?> listen() async {
    listens++;
    if (loseGreek) throw const NoGreek();
    return heard.isEmpty ? null : heard.removeAt(0);
  }

  @override
  Future<void> stop() async {}
}

class FakeSpeaker implements Speaker {
  final said = <String>[];
  final rates = <double>[];

  @override
  Future<void> say(String text, {required double rate}) async {
    said.add(text);
    rates.add(rate);
  }

  @override
  Future<void> stop() async {}
}

Future<VoiceService> fakeVoice(
  FakeRecognizer ear, [
  FakeSpeaker? mouth,
  SettingsStore? store,
]) async {
  final voice = VoiceService(
    ear,
    mouth ?? FakeSpeaker(),
    store: store ?? MemorySettingsStore(),
  );
  await voice.start();
  return voice;
}
