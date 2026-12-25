import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/voice_commands.dart';
import '../app_scope.dart';
import '../drive_screen.dart';
import '../messages.dart';
import '../publish_screen.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../search_screen.dart';
import 'voice_service.dart';

/// «Τι μπορώ να πω»: what can be said, the microphone, and how it speaks.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({
    super.key,
    required this.api,
    this.local = const {},
    this.listen = false,
    this.words,
  });

  final Api api;

  /// What the screen underneath does itself; the sheet closes and runs it.
  final Map<VoiceKind, VoidCallback> local;

  /// Opened by a microphone: listen at once.
  final bool listen;

  /// A phrase tapped instead of said.
  final String? words;

  static const List<String> examples = [
    'Θέλω να πάω Κομοτηνή αύριο στις οκτώ',
    'Φεύγω τώρα με δύο θέσεις',
    'Πες του ότι αργώ πέντε λεπτά',
    'Πότε φεύγω;',
    'Σώπα για μισή ώρα',
  ];

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  bool _listening = false;
  bool _busy = false;
  String? _heard;
  String? _reply;
  VoiceService? _voice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final words = widget.words;
      if (words != null) {
        _hear(words);
      } else if (widget.listen) {
        _listen();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _voice = context.dependOnInheritedWidgetOfExactType<VoiceScope>()?.notifier;
  }

  @override
  void dispose() {
    if (_listening) _voice?.recognizer.stop();
    super.dispose();
  }

  Future<void> _listen() async {
    final voice = _voice;
    if (voice == null || !voice.available || _listening || _busy) return;
    setState(() {
      _listening = true;
      _heard = null;
      _reply = null;
    });
    final words = await voice.listen();
    if (!mounted) return;
    setState(() => _listening = false);
    if (words != null) await _hear(words);
  }

  Future<void> _answer(String text) async {
    if (!mounted) return;
    setState(() => _reply = text);
    await _voice?.say(text);
  }

  Future<void> _hear(String words) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _heard = words;
      _reply = null;
    });
    try {
      await _run(parseCommand(words));
    } catch (error) {
      await _answer(failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(VoiceCommand? command) async {
    final voice = _voice;
    final local = widget.local[command?.kind];
    if (local != null) {
      Navigator.of(context).pop();
      local();
      return;
    }
    switch (command?.kind) {
      case VoiceKind.go:
        await _go(command!);
      case VoiceKind.leaveNow:
        await _leave(command!.seats);
      case VoiceKind.late:
        await _late(command!.minutes);
      case VoiceKind.when:
        await _when();
      case VoiceKind.notTomorrow:
        await _notTomorrow();
      case VoiceKind.hush:
        await voice?.hush();
        if (voice?.hushedUntil case final until?) {
          await _answer('Σωπαίνω έως ${athensHm(until)}.');
        }
      case VoiceKind.slower:
        await voice?.setRate(voice.rate - 1);
        await _answer('Μιλάω πιο αργά.');
      case VoiceKind.repeat:
        final last = voice?.lastSaid;
        await _answer(last ?? 'Δεν έχω πει κάτι ακόμα.');
      // These belong to the screen that draws them.
      case VoiceKind.widen ||
          VoiceKind.favoritesOnly ||
          VoiceKind.allGroups ||
          VoiceKind.noSmoking ||
          VoiceKind.quietMornings ||
          VoiceKind.yes ||
          VoiceKind.no ||
          VoiceKind.later ||
          null:
        await _answer('Δεν κατάλαβα');
    }
  }

  void _replace(Widget screen) => Navigator.of(context)
      .pushReplacement<void, void>(
        MaterialPageRoute<void>(builder: (_) => screen),
      );

  /// Fills the search; where from, and asking anybody, stay a tap.
  Future<void> _go(VoiceCommand command) async {
    final places = await widget.api.places(command.place!);
    if (!mounted) return;
    if (places.isEmpty) {
      return _answer('Δεν βρήκα το μέρος «${command.place}».');
    }
    final now = athensNow();
    final hour = command.hour;
    (TimeOfDay, TimeOfDay)? window;
    if (hour != null) {
      TimeOfDay at(int minutes) {
        final m = minutes.clamp(0, 24 * 60 - 1);
        return TimeOfDay(hour: m ~/ 60, minute: m % 60);
      }

      final time = hour * 60 + command.minute;
      window = (at(time - 30), at(time + 30));
    }
    _replace(
      SearchScreen(
        api: widget.api,
        initialDestination: places.first,
        initialDay: DateTime(now.year, now.month, now.day + command.day),
        initialWindow: window,
      ),
    );
  }

  /// To the drive already published for today, else to a filled offer.
  Future<void> _leave(int? seats) async {
    final trip = (await widget.api.home()).nextTrip;
    if (!mounted) return;
    if (trip != null &&
        trip.role == TripRole.driver &&
        relativeDay(trip.departEarliest) == 'Σήμερα') {
      _replace(
        DriveScreen(
          api: widget.api,
          tripId: trip.id,
          destination: trip.destinationLabel ?? 'Προορισμός',
          departs: trip.departEarliest,
        ),
      );
      return;
    }
    final now = athensNow();
    String two(int n) => n.toString().padLeft(2, '0');
    String hm(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
    final soon = now.add(const Duration(minutes: 15));
    // Held now: this sheet is gone by the time the offer is published.
    final navigator = Navigator.of(context);
    final open = AppScope.maybeOf(context)?.openRoute;
    _replace(
      PublishScreen(
        api: widget.api,
        initialSeats: seats,
        initialOneoffDate: '${now.year}-${two(now.month)}-${two(now.day)}',
        initialDepartEarliest: hm(now),
        initialDepartLatest: soon.day == now.day ? hm(soon) : '23:59',
        onPublished: (result) {
          navigator.pop();
          final id = result.firstOccurrenceId;
          if (id != null) open?.call('/trip/$id');
        },
      ),
    );
  }

  Future<bool> _confirm(String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Άκυρο'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _late(int? minutes) async {
    final trip = (await widget.api.home()).nextTrip;
    if (!mounted) return;
    if (trip == null || trip.status != 'matched') {
      return _answer('Δεν έχεις διαδρομή με παρέα.');
    }
    final text = switch (minutes) {
      null => 'Αργώ λίγο',
      1 => 'Αργώ 1 λεπτό',
      _ => 'Αργώ $minutes λεπτά',
    };
    if (!await _confirm('Να στείλω «$text»;', 'Στείλε') || !mounted) return;
    await widget.api.sendMessage(trip.id, text);
    await _answer('Στάλθηκε.');
  }

  Future<void> _when() async {
    final trip = (await widget.api.home()).nextTrip;
    if (!mounted) return;
    if (trip == null) return _answer('Δεν έχεις διαδρομή.');
    final at = trip.pickupAt ?? trip.departEarliest;
    final day = relativeDay(at)?.toLowerCase() ?? athensDay(at);
    final what = trip.role == TripRole.passenger && trip.pickupAt != null
        ? 'Σε παίρνουν'
        : 'Φεύγεις';
    await _answer('$what $day στις ${athensHm(at)}.');
  }

  Future<void> _notTomorrow() async {
    final trips = await widget.api.upcomingTrips();
    if (!mounted) return;
    final mine = trips
        .where(
          (t) =>
              t.role == TripRole.driver &&
              t.status != 'cancelled' &&
              relativeDay(t.departEarliest) == 'Αύριο',
        )
        .firstOrNull;
    if (mine == null) return _answer('Δεν οδηγείς αύριο.');
    final yes = await _confirm(
      'Η διαδρομή για ${mine.destinationLabel}, αύριο ${athensHm(mine.departEarliest)}, δεν θα γίνει.',
      'Ακύρωση διαδρομής',
    );
    if (!yes || !mounted) return;
    await widget.api.cancelTrip(mine.id);
    await _answer('Η διαδρομή ακυρώθηκε.');
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final voice = VoiceScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          children: [
            const RoadHead('Τι μπορώ να πω'),
            if (voice == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Το κινητό δεν αναγνωρίζει ελληνικά.'),
              )
            else ...[
              if (_listening || _heard != null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: r.fill,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _listening ? 'Ακούω…' : '«$_heard»',
                          style: TextStyle(color: r.text2, fontSize: 16),
                        ),
                        if (_reply != null)
                          Text(
                            _reply!,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              for (final phrase in VoiceScreen.examples)
                RoadRow(
                  icon: 'Volume2',
                  title: '«$phrase»',
                  onTap: () => _hear(phrase),
                ),
              const SizedBox(height: 24),
              const Text(
                'Πόσο γρήγορα μιλάει',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, label) in const [
                    'Αργά',
                    'Κανονικά',
                    'Γρήγορα',
                  ].indexed)
                    RoadChip(
                      label,
                      on: voice.rate == i,
                      onTap: () => voice.setRate(i),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Μιλάει μόνη της όταν οδηγώ'),
                value: voice.speakWhenDriving,
                onChanged: voice.setSpeakWhenDriving,
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: voice == null
          ? null
          : SayBar(
              left: 'Μίλα πιο αργά',
              right: 'Επανάλαβε',
              onLeft: () => _hear('Μίλα πιο αργά'),
              onRight: () => _hear('Επανάλαβε'),
              onMic: _listen,
            ),
    );
  }
}
