import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice.dart';

/// The phone's own recogniser, in Greek and on the device only.
class DeviceRecognizer implements Recognizer {
  static const MethodChannel _channel = MethodChannel('gr.carpool.app/voice');

  final SpeechToText _speech = SpeechToText();
  Completer<String?>? _turn;
  String _words = '';

  /// Asked of the system itself (MainActivity, AppDelegate): the package's
  /// locale list always holds the phone's own language, supported or not.
  @override
  Future<bool> hasGreek() async {
    try {
      return await _channel
              .invokeMethod<bool>('greek')
              .timeout(const Duration(seconds: 3)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  void _end([Object? error]) {
    final turn = _turn;
    if (turn == null || turn.isCompleted) return;
    _turn = null;
    if (error != null) {
      turn.completeError(error);
    } else {
      turn.complete(_words.isEmpty ? null : _words);
    }
  }

  void _failed(SpeechRecognitionError error) => _end(
    error.errorMsg.startsWith('error_language') ? const NoGreek() : null,
  );

  @override
  Future<String?> listen() async {
    _end();
    _words = '';
    final turn = _turn = Completer<String?>();
    // Asked again here: without its own Greek the package would fall back to
    // a recogniser that sends the speech to a server.
    final greek = await hasGreek();
    // Stopped while asking: nothing more starts, here or below.
    if (turn.isCompleted) return turn.future;
    if (!greek) {
      _turn = null;
      throw const NoGreek();
    }
    try {
      if (!await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
      )) {
        _end();
        return await turn.future;
      }
      if (turn.isCompleted) return await turn.future;
      _speech.errorListener = _failed;
      _speech.statusListener = (status) {
        if (status == SpeechToText.doneStatus) _end();
      };
      await _speech.listen(
        onResult: (result) {
          _words = result.recognizedWords;
          if (result.finalResult) _end();
        },
        listenOptions: SpeechListenOptions(
          onDevice: true,
          localeId: 'el_GR',
          cancelOnError: true,
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 3),
        ),
      );
    } catch (_) {
      _end();
    }
    // A recogniser that never answers must not leave the sheet listening.
    return turn.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => null,
    );
  }

  @override
  Future<void> stop() async {
    _end();
    try {
      await _speech.cancel();
    } catch (_) {}
  }
}

/// The phone's own Greek voice. Without one it stays silent: what it would say
/// is on the screen.
class DeviceSpeaker implements Speaker {
  late final FlutterTts _tts = FlutterTts();
  int _turn = 0;

  @override
  Future<void> say(String text, {required double rate}) async {
    final turn = ++_turn;
    try {
      if (await _tts.isLanguageAvailable('el-GR') != true) return;
      await _tts.setLanguage('el-GR');
      await _tts.setSpeechRate(rate);
      if (turn != _turn) return;
      await _tts.speak(text);
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    _turn++;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
