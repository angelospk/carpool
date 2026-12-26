import 'package:flutter/widgets.dart';

import '../../core/athens_time.dart';
import '../../platform/settings_store.dart';
import '../../platform/voice.dart';

/// The voice of this phone: whether it has one, how it speaks, when it is quiet.
class VoiceService extends ChangeNotifier {
  VoiceService(this.recognizer, this.speaker, {SettingsStore? store})
    : store = store ?? SecureSettingsStore();

  final Recognizer recognizer;
  final Speaker speaker;
  final SettingsStore store;

  /// Slow, normal, fast.
  static const List<double> rates = [0.38, 0.5, 0.65];

  /// False shows no voice at all.
  bool available = false;
  int rate = 1;
  bool speakWhenDriving = true;
  DateTime? hushedUntil;
  String? lastSaid;

  Future<void> start() async {
    final saved = int.tryParse(await store.read('voice_rate') ?? '');
    if (saved != null && saved >= 0 && saved < rates.length) rate = saved;
    speakWhenDriving = await store.read('voice_driving') != '0';
    available = await recognizer.hasGreek();
    notifyListeners();
  }

  int _turn = 0;

  Future<String?> listen() async {
    final turn = ++_turn;
    await speaker.stop();
    if (turn != _turn) return null;
    try {
      return await recognizer.listen();
    } on NoGreek {
      available = false;
      notifyListeners();
      return null;
    }
  }

  /// Also calls off a [listen] that has not reached the microphone yet.
  Future<void> stopListening() {
    _turn++;
    return recognizer.stop();
  }

  bool get hushed => hushedUntil != null && clock().isBefore(hushedUntil!);

  Future<void> say(String text) async {
    lastSaid = text;
    if (!hushed) await speaker.say(text, rate: rates[rate]);
  }

  Future<void> hush() async {
    hushedUntil = clock().add(const Duration(minutes: 30));
    await speaker.stop();
  }

  Future<void> setRate(int value) async {
    rate = value.clamp(0, rates.length - 1);
    notifyListeners();
    await store.write('voice_rate', '$rate');
  }

  Future<void> setSpeakWhenDriving(bool on) async {
    speakWhenDriving = on;
    notifyListeners();
    await store.write('voice_driving', on ? '1' : '0');
  }
}

class VoiceScope extends InheritedNotifier<VoiceService> {
  const VoiceScope({
    super.key,
    required VoiceService voice,
    required super.child,
  }) : super(notifier: voice);

  /// The voice when this phone has one, else null: then nothing of it shows.
  static VoiceService? of(BuildContext context) {
    final voice = context
        .dependOnInheritedWidgetOfExactType<VoiceScope>()
        ?.notifier;
    return voice?.available == true ? voice : null;
  }

  /// [of] without rebuilding when it changes, for use outside `build`.
  static VoiceService? read(BuildContext context) {
    final voice = context.getInheritedWidgetOfExactType<VoiceScope>()?.notifier;
    return voice?.available == true ? voice : null;
  }
}
