import 'package:carpool/data/voice_commands.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the drawn phrases are understood', () {
    final go = parseCommand('Θέλω να πάω Κομοτηνή αύριο στις οκτώ')!;
    expect(
      (go.kind, go.place, go.day, go.hour, go.minute),
      (VoiceKind.go, 'Κομοτηνή', 1, 8, 0),
    );
    final leave = parseCommand('Φεύγω τώρα με δύο θέσεις')!;
    expect((leave.kind, leave.seats), (VoiceKind.leaveNow, 2));
    final late = parseCommand('Πες του ότι αργώ πέντε λεπτά')!;
    expect((late.kind, late.minutes), (VoiceKind.late, 5));
    for (final (words, kind) in [
      ('Πότε φεύγω;', VoiceKind.when),
      ('Σώπα για μισή ώρα', VoiceKind.hush),
      ('Μίλα πιο αργά', VoiceKind.slower),
      ('Επανάλαβε', VoiceKind.repeat),
      ('Αύριο δεν πάω', VoiceKind.notTomorrow),
      ('Φεύγω τώρα', VoiceKind.leaveNow),
      ('Άνοιξέ το', VoiceKind.widen),
      ('Μόνο στους αγαπημένους', VoiceKind.favoritesOnly),
      ('Σε όλες τις ομάδες', VoiceKind.allGroups),
      ('Δεν καπνίζω', VoiceKind.noSmoking),
      ('Ησυχία το πρωί', VoiceKind.quietMornings),
    ]) {
      expect(parseCommand(words)?.kind, kind, reason: words);
    }
  });

  test('the way a recogniser writes them: digits, no accents, no case', () {
    final go = parseCommand(
      'θελω να παω στην Ξάνθη σήμερα στις 6:30 το απόγευμα',
    )!;
    expect((go.place, go.day, go.hour, go.minute), ('Ξάνθη', 0, 18, 30));
    expect(parseCommand('πάω στη Νέα Βύσσα μεθαύριο')!.place, 'Νέα Βύσσα');
    expect(parseCommand('Πες της πως θα αργήσω 10 λεπτά')!.minutes, 10);
    expect(parseCommand('ΦΕΥΓΩ ΤΩΡΑ ΜΕ 3 ΘΕΣΕΙΣ.')!.seats, 3);
    final half = parseCommand('πάω Φέρες στις οκτώ και μισή')!;
    expect((half.hour, half.minute), (8, 30));
  });

  test('anything else is not a command', () {
    for (final words in [
      '',
      'δεν θέλω να πάω Κομοτηνή',
      'μην σωπάσεις',
      'αύριο δεν πάω πουθενά χωρίς καφέ',
      'θέλω να πάω',
      'ακύρωσε τα όλα',
    ]) {
      expect(parseCommand(words), isNull, reason: words);
    }
  });
}
