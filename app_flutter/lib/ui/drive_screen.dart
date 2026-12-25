import 'dart:async';

import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'guest/guest_req_screen.dart';
import 'trip/fetch_prompt.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import '../data/voice_commands.dart';
import 'voice/voice_bar.dart';
import 'voice/voice_service.dart';

/// «Οδηγώ»: the road ahead and one question at a time, big enough for a
/// glance. Only the two lamps answer.
class DriveScreen extends StatefulWidget {
  const DriveScreen({
    super.key,
    required this.api,
    required this.tripId,
    required this.destination,
    this.departs,
    this.poll = const Duration(seconds: 10),
  });

  final Api api;
  final String tripId;
  final String destination;
  final DateTime? departs;

  /// How often the waiting asks are read again.
  final Duration poll;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> with WidgetsBindingObserver {
  List<PendingAsk> _asks = const [];
  final Set<String> _later = {};
  Timer? _timer;
  bool _busy = false;
  bool _failed = false;
  String? _note;

  /// The question already read aloud.
  String? _spoken;

  /// What the voice says about itself: listening, or what it heard.
  String? _voiceNote;
  bool _listening = false;

  /// Only the answer to the latest read counts.
  int _reads = 0;

  /// A tick waits for the read under way, or a slow server is never heard.
  int _pending = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
    }
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.poll, (_) {
      if (_pending == 0) _read();
    });
    _read();
  }

  Future<void> _read() async {
    final read = ++_reads;
    _pending++;
    try {
      final asks = await widget.api.pendingAsks();
      if (!mounted || read != _reads) return;
      setState(() {
        _asks = asks.where((a) => a.occurrenceId == widget.tripId).toList();
        _failed = false;
      });
      _speak();
    } catch (_) {
      if (mounted && read == _reads) setState(() => _failed = true);
    } finally {
      _pending--;
    }
  }

  PendingAsk? get _current {
    final now = clock().toUtc();
    for (final a in _asks) {
      if (!_later.contains(a.id) && a.expiresAt.isAfter(now)) return a;
    }
    return null;
  }

  /// A new question is read out, once, if the person wants that.
  void _speak() {
    final ask = _current;
    final voice = VoiceScope.read(context);
    if (ask == null || ask.id == _spoken || voice == null || !voice.speakWhenDriving) return;
    // Not over the voice sheet: the microphone would hear it.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _spoken = ask.id;
    // Read as words, not as the mark for minutes.
    voice.say(_question(ask).replaceAll('′', ' λεπτά'));
  }

  String _question(PendingAsk ask) =>
      '${ask.passengerName}: στον δρόμο σου, ${detourMinutes(ask.detourMin)}. Παίρνεις μαζί σου;';

  /// The microphone. With a question waiting it listens here for «ναι»,
  /// «όχι» or «αργότερα»; a yes or a no still takes the lamp, on the screen.
  Future<void> _mic() async {
    final voice = VoiceScope.read(context);
    final ask = _current;
    if (voice == null || _listening) return;
    if (ask == null) {
      openVoice(context, widget.api, listen: true);
      return;
    }
    setState(() {
      _listening = true;
      _voiceNote = 'Σε ακούω';
    });
    final words = await voice.listen();
    if (!mounted) return;
    final kind = words == null ? null : parseCommand(words)?.kind;
    final note = switch (kind) {
      VoiceKind.yes => 'Είπες «ναι». Πάτα «Ναι».',
      VoiceKind.no => 'Είπες «όχι». Πάτα «Όχι».',
      VoiceKind.later => null,
      _ => 'Πες «ναι», «όχι» ή «αργότερα»',
    };
    setState(() {
      _listening = false;
      _voiceNote = note;
      if (kind == VoiceKind.later) _later.add(ask.id);
    });
    if (note != null) await voice.say(note);
  }

  Future<void> _answer(PendingAsk ask, {required bool yes}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
      _voiceNote = null;
    });
    try {
      if (yes) {
        await widget.api.acceptAsk(ask.id);
      } else {
        await widget.api.declineAsk(ask.id);
      }
      _later.add(ask.id);
      _note = yes ? 'Κλείστηκε: ${ask.passengerName}' : null;
    } catch (e) {
      // A refusal is final; a failure to reach the server is not.
      if (e is ApiException && const [403, 404, 409, 410].contains(e.status)) {
        _later.add(ask.id);
      }
      _note = failureText(e);
    }
    if (mounted) setState(() => _busy = false);
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final ask = _current;
    final voice = VoiceScope.of(context);
    final question = ask == null
        ? (_note ?? 'Κανένα αίτημα τώρα')
        : _question(ask);
    return Theme(
      data: roadTheme(Brightness.dark),
      child: Scaffold(
        backgroundColor: Road.night,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Πίσω',
                      color: Colors.white,
                      onPressed: () => Navigator.maybePop(context),
                      icon: const RoadIcon('ArrowLeft', size: 26, color: Colors.white),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Επισκέπτες από QR',
                      color: Colors.white,
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => GuestReqScreen(api: widget.api),
                      )),
                      icon: const RoadIcon('QrCode', size: 24, color: Colors.white),
                    ),
                  ],
                ),
                RoadSign(
                  place: widget.destination,
                  right: widget.departs == null ? null : athensHm(widget.departs!),
                ),
                // Every third read is often enough for how far somebody is.
                FetchPrompt(api: widget.api, tripId: widget.tripId, version: _reads ~/ 3),
                if (_failed)
                  TextButton(
                    onPressed: _read,
                    style: TextButton.styleFrom(foregroundColor: Road.yellow),
                    child: const Text('Δεν ενημερώθηκε. Δοκίμασε ξανά'),
                  ),
                if (_voiceNote != null && voice != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _voiceNote!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Road.yellow, fontSize: 19),
                    ),
                  ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          question,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 30, height: 1.2, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
                if (ask != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _Lamp(
                          icon: 'Check',
                          label: 'Ναι',
                          color: const Color(0xFF2FB673),
                          onPressed: _busy ? null : () => _answer(ask, yes: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Lamp(
                          icon: 'X',
                          label: 'Όχι',
                          color: Road.car,
                          onPressed: _busy ? null : () => _answer(ask, yes: false),
                        ),
                      ),
                    ],
                  ),
                ],
                if (ask != null || voice != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (voice != null)
                        MicButton(onPressed: _listening ? null : _mic),
                      if (ask != null)
                        Expanded(
                          child: TextButton(
                            onPressed: () => setState(() {
                              _later.add(ask.id);
                              _voiceNote = null;
                            }),
                            style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(52)),
                            child: const Text('Αργότερα', style: TextStyle(fontSize: 19)),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Lamp extends StatelessWidget {
  const _Lamp({required this.icon, required this.label, required this.color, required this.onPressed});

  final String icon;
  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Road.night,
          minimumSize: const Size(0, 132),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: const TextStyle(fontFamily: Road.sans, fontSize: 24, fontWeight: FontWeight.w700),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoadIcon(icon, size: 46, color: Road.night),
            Text(label),
          ],
        ),
      );
}
