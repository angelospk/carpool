/// Speech on the phone itself. No audio and no words leave it.
abstract class Recognizer {
  /// Whether this phone recognises Greek by itself. Never asks for anything.
  Future<bool> hasGreek();

  /// Listens once; the first time it asks for the microphone. Null when
  /// nothing was heard or the microphone was refused.
  Future<String?> listen();

  Future<void> stop();
}

abstract class Speaker {
  /// Says [text] in Greek; 0.5 is the normal [rate].
  Future<void> say(String text, {required double rate});

  Future<void> stop();
}

/// Listening showed that this phone has no Greek of its own.
class NoGreek implements Exception {
  const NoGreek();
}
