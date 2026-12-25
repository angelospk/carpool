/// The simple phrases the app understands by itself. Whole phrases only: a
/// sentence with anything more in it is not a command.
enum VoiceKind {
  go,
  leaveNow,
  late,
  when,
  hush,
  slower,
  repeat,
  notTomorrow,
  widen,
  favoritesOnly,
  allGroups,
  noSmoking,
  quietMornings,
  yes,
  no,
  later,
}

class VoiceCommand {
  const VoiceCommand(
    this.kind, {
    this.place,
    this.day = 0,
    this.hour,
    this.minute = 0,
    this.seats,
    this.minutes,
  });

  final VoiceKind kind;

  /// [VoiceKind.go]: where, as heard; [day] is 0 today, 1 tomorrow.
  final String? place;
  final int day;
  final int? hour;
  final int minute;
  final int? seats;
  final int? minutes;
}

const Map<String, String> _plain = {
  'ά': 'α', 'έ': 'ε', 'ή': 'η', 'ί': 'ι', 'ό': 'ο', 'ύ': 'υ', 'ώ': 'ω', //
  'ϊ': 'ι', 'ΐ': 'ι', 'ϋ': 'υ', 'ΰ': 'υ', 'ς': 'σ',
};

String _fold(String word) =>
    word.toLowerCase().split('').map((c) => _plain[c] ?? c).join();

const Map<String, int> _numbers = {
  'ενα': 1, 'εναν': 1, 'μια': 1, 'δυο': 2, 'τρεισ': 3, 'τρια': 3, //
  'τεσσερισ': 4, 'τεσσερα': 4, 'πεντε': 5, 'εξι': 6, 'επτα': 7, 'εφτα': 7,
  'οκτω': 8, 'οχτω': 8, 'εννια': 9, 'εννεα': 9, 'δεκα': 10, 'εντεκα': 11,
  'δωδεκα': 12, 'δεκαπεντε': 15, 'εικοσι': 20, 'τριαντα': 30,
};

int? _number(String word) => _numbers[word] ?? int.tryParse(word);

const Map<VoiceKind, String> _fixed = {
  VoiceKind.when: r'ποτε φευγω',
  VoiceKind.hush: r'σωπα( για μιση ωρα)?',
  VoiceKind.slower: r'μιλα πιο αργα',
  VoiceKind.repeat: r'επαναλαβε',
  VoiceKind.notTomorrow: r'αυριο δεν παω',
  VoiceKind.widen: r'ανοιξε το',
  VoiceKind.favoritesOnly: r'μονο στουσ αγαπημενουσ',
  VoiceKind.allGroups: r'σε ολεσ τισ ομαδεσ',
  VoiceKind.noSmoking: r'δεν καπνιζω',
  VoiceKind.quietMornings: r'ησυχια το πρωι',
  VoiceKind.yes: r'ναι',
  VoiceKind.no: r'οχι',
  VoiceKind.later: r'αργοτερα',
};

VoiceCommand? parseCommand(String words) {
  final said = words
      .split(RegExp(r'[\s.,;·!?«»"’\u037E]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final heard = [for (final w in said) _fold(w)];
  final line = heard.join(' ');

  for (final entry in _fixed.entries) {
    if (RegExp('^(?:${entry.value})\$').hasMatch(line)) {
      return VoiceCommand(entry.key);
    }
  }

  final leave = RegExp(r'^φευγω τωρα(?: με (\S+) θεσ(?:η|εισ))?$')
      .firstMatch(line);
  if (leave != null) {
    final seats = leave[1] == null ? null : _number(leave[1]!);
    if (leave[1] != null && (seats == null || seats < 1 || seats > 8)) {
      return null;
    }
    return VoiceCommand(VoiceKind.leaveNow, seats: seats);
  }

  final late = RegExp(
    r'^πεσ (?:του|τησ|τουσ) (?:οτι |πωσ )?(?:θα )?(?:αργω|αργησω)(?: (\S+) λεπτ(?:ο|α))?$',
  ).firstMatch(line);
  if (late != null) {
    final minutes = late[1] == null ? null : _number(late[1]!);
    if (late[1] != null && minutes == null) return null;
    return VoiceCommand(VoiceKind.late, minutes: minutes);
  }

  return _journey(said, heard);
}

/// «(Θέλω να) πάω <μέρος> [αύριο] [στις οκτώ [και μισή] [το βράδυ]]».
VoiceCommand? _journey(List<String> said, List<String> heard) {
  final start = RegExp(r'^(?:θελω να )?(?:παω|παμε) ')
      .firstMatch('${heard.join(' ')} ');
  if (start == null) return null;
  var i = start[0]!.trim().split(' ').length;

  const days = {'σημερα': 0, 'αυριο': 1, 'μεθαυριο': 2};
  final place = <String>[];
  var day = 0;
  int? hour;
  var minute = 0;
  while (i < heard.length) {
    final word = heard[i];
    final next = i + 1 < heard.length ? heard[i + 1] : '';
    if (days.containsKey(word)) {
      day = days[word]!;
      i++;
      continue;
    }
    final clockTime = RegExp(r'^(\d{1,2}):(\d\d)$').firstMatch(next);
    if ((word == 'στισ' || word == 'στη') &&
        (_number(next) != null || clockTime != null)) {
      hour = clockTime == null ? _number(next) : int.parse(clockTime[1]!);
      minute = clockTime == null ? 0 : int.parse(clockTime[2]!);
      i += 2;
      final rest = heard.skip(i).join(' ');
      if (rest.startsWith('και μιση')) {
        minute = 30;
        i += 2;
      } else if (rest.startsWith('και τεταρτο')) {
        minute = 15;
        i += 2;
      }
      continue;
    }
    if (word == 'το' &&
        const ['πρωι', 'μεσημερι', 'απογευμα', 'βραδυ'].contains(next)) {
      if (next != 'πρωι' && hour != null && hour < 12) hour += 12;
      i += 2;
      continue;
    }
    // «στην», «στη», «στο» before the place say nothing about it.
    if (!(place.isEmpty &&
        const ['στην', 'στη', 'στον', 'στο', 'σε'].contains(word))) {
      place.add(said[i]);
    }
    i++;
  }
  if (place.isEmpty || (hour != null && hour > 23) || minute > 59) return null;
  return VoiceCommand(
    VoiceKind.go,
    place: place.join(' '),
    day: day,
    hour: hour,
    minute: minute,
  );
}
