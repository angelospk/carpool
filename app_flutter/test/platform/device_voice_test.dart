import 'dart:async';

import 'package:carpool/platform/device_voice.dart';
import 'package:carpool/platform/settings_store.dart';
import 'package:carpool/platform/voice.dart';
import 'package:carpool/ui/voice/voice_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/voice_fakes.dart';

/// A speaker that is slow to fall silent.
class _SlowSpeaker extends FakeSpeaker {
  final silent = Completer<void>();

  @override
  Future<void> stop() => silent.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const system = MethodChannel('gr.carpool.app/voice');
  const speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
  const tts = MethodChannel('flutter_tts');

  final calls = <String>[];
  var greek = true;
  Completer<void>? hold;

  setUp(() {
    calls.clear();
    greek = true;
    hold = null;
    messenger.setMockMethodCallHandler(system, (_) async => greek);
    messenger.setMockMethodCallHandler(speech, (call) async {
      calls.add(call.method);
      if (call.method == 'initialize') await hold?.future;
      return true;
    });
  });

  // First: the package initialises once and remembers it.
  test('a sheet closed while starting never opens the microphone', () async {
    hold = Completer<void>();
    final ear = DeviceRecognizer();
    final words = ear.listen();
    await pumpEventQueue();
    await ear.stop();
    hold!.complete();
    expect(await words, isNull);
    await pumpEventQueue();
    expect(calls, isNot(contains('listen')));
  });

  test('without Greek on the device nothing listens', () async {
    greek = false;
    await expectLater(DeviceRecognizer().listen(), throwsA(isA<NoGreek>()));
    expect(calls, isNot(contains('listen')));
  });

  test('stopped before the speaker fell silent, the service does not listen', () async {
    final ear = FakeRecognizer();
    final mouth = _SlowSpeaker();
    final voice = VoiceService(ear, mouth, store: MemorySettingsStore());
    final words = voice.listen();
    await voice.stopListening();
    mouth.silent.complete();
    expect(await words, isNull);
    expect(ear.listens, 0);
  });

  test('a speaker stopped while looking for Greek says nothing', () async {
    final looking = Completer<void>();
    final said = <String>[];
    messenger.setMockMethodCallHandler(tts, (call) async {
      said.add(call.method);
      if (call.method == 'isLanguageAvailable') {
        await looking.future;
        return true;
      }
      return 1;
    });
    final mouth = DeviceSpeaker();
    final saying = mouth.say('γεια', rate: 0.5);
    await pumpEventQueue();
    await mouth.stop();
    looking.complete();
    await saying;
    expect(said, isNot(contains('speak')));
  });
}
