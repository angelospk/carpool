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

  /// Only the answer to the latest read counts.
  int _reads = 0;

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
    _timer = Timer.periodic(widget.poll, (_) => _read());
    _read();
  }

  Future<void> _read() async {
    final read = ++_reads;
    try {
      final asks = await widget.api.pendingAsks();
      if (!mounted || read != _reads) return;
      setState(() {
        _asks = asks.where((a) => a.occurrenceId == widget.tripId).toList();
        _failed = false;
      });
    } catch (_) {
      if (mounted && read == _reads) setState(() => _failed = true);
    }
  }

  PendingAsk? get _current {
    final now = clock().toUtc();
    for (final a in _asks) {
      if (!_later.contains(a.id) && a.expiresAt.isAfter(now)) return a;
    }
    return null;
  }

  Future<void> _answer(PendingAsk ask, {required bool yes}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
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
    final question = ask == null
        ? (_note ?? 'Κανένα αίτημα τώρα')
        : '${ask.passengerName}: στον δρόμο σου, ${detourMinutes(ask.detourMin)}. Παίρνεις μαζί σου;';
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
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _later.add(ask.id)),
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
                    child: const Text('Αργότερα', style: TextStyle(fontSize: 19)),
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
