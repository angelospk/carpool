import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;
import 'package:timezone/timezone.dart' as tz;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../platform/drive_tracker.dart';
import 'app_scope.dart';
import 'glyphs.dart';
import 'messages.dart';
import 'scenes.dart';
import 'search_screen.dart';
import 'theme.dart';
import 'trip_screen.dart';

/// The receipt for a seat somebody asked for, kept alive while drivers are
/// asked one at a time.
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, required this.api, required this.requestId});

  final Api api;
  final String requestId;

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  Timer? _poll;

  /// The pulse while the request waits: a few rings after every read, then
  /// quiet until the next one.
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  RequestStatus? _status;

  bool _failed = false;
  bool _reading = false;
  bool _opened = false;
  String? _failure;

  /// The app is in the foreground.
  bool _resumed = true;

  /// This screen is the one on top: no other route covers it.
  bool _onTop = true;

  /// Only a screen the person can see reads, and opens another one.
  bool get _live => _resumed && _onTop;

  /// Nothing more to read, and nothing left to open.
  bool get _done {
    final status = _status;
    return status != null && status.isFinal && (!status.isMatched || _opened);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startPolling();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again when a route is pushed over this one, and when it is popped.
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    final returned = onTop && !_onTop;
    _onTop = onTop;
    // The answer may have come while another screen was on top.
    if (returned && _resumed && !_done) {
      _refresh();
      if (_poll == null) _startPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasResumed = _resumed;
    _resumed = state == AppLifecycleState.resumed;
    switch (state) {
      case AppLifecycleState.resumed:
        // Read at once: the answer may have come while the phone was away.
        if (!wasResumed && !_done) _refresh();
        if (_poll == null && !_done) _startPolling();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _stopPolling();
      case AppLifecycleState.inactive:
        break;
    }
  }

  // Every fifteen seconds: the count of drivers asked climbs while somebody
  // sits here, and a driver accepting is what closes the request.
  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Asks the server for the exact state of this request. Nothing is guessed
  /// from other lists: a matched request names its own trip.
  ///
  /// It does not read while the screen is covered or the app is away, and an
  /// answer that arrives then is kept but opens nothing: coming back reads
  /// again and opens the trip the server names.
  Future<void> _refresh() async {
    if (_reading || !_live) return;
    _reading = true;
    try {
      final status = await widget.api.requestStatus(widget.requestId);
      if (!mounted) return;
      setState(() {
        _status = status;
        _failed = false;
      });
      if (!status.isFinal) {
        _pulse.value = 0;
        if (MediaQuery.maybeDisableAnimationsOf(context) != true) {
          _pulse.repeat(count: 3);
        } else {
          _pulse.stop();
        }
      } else {
        _pulse.stop();
      }
      // A match seen while covered is not done until its trip opens.
      if (_done) _stopPolling();
      final trip = status.occurrenceId;
      if (status.isMatched && trip != null && !_opened && _live) {
        _opened = true;
        _openTrip(trip);
      }
    } catch (_) {
      if (!mounted) return;
      // A failed poll keeps whatever the screen already shows. Only a first
      // read that fails says the request could not be read.
      if (_status == null) setState(() => _failed = true);
    } finally {
      _reading = false;
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ακύρωση αιτήματος'),
        content: const Text('Σταματάμε να ψάχνουμε οδηγό για αυτή τη διαδρομή.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Κράτα το'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Ink.red),
            child: const Text('Ακύρωση'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.cancelRequest(widget.requestId);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      // A driver accepting mid-press is ordinary rather than rare, and then the
      // seat is held in their name: the button must not offer to cancel again.
      setState(() => _failure = failureText(error));
      _refresh();
    }
  }

  Future<void> _openTrip(String id) async {
    final scope = AppScope.maybeOf(context);
    if (scope != null) {
      scope.openRoute('/trip/$id');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TripScreen(
        api: widget.api,
        tripId: id,
        onStartDrive: (trip) => DriveTracker.start(widget.api, trip.id),
      ),
    ));
  }

  /// A new search, starting from this one's day and window: the same
  /// ([later] 0), another time the same day (null), or the next day (1).
  void _searchAgain({int? later = 0}) {
    final status = _status;
    if (status == null) return;
    final start = tz.TZDateTime.from(status.windowStart, tz.getLocation('Europe/Athens'));
    final end = tz.TZDateTime.from(status.windowEnd, tz.getLocation('Europe/Athens'));
    final day = DateTime(start.year, start.month, start.day + (later ?? 0));
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => SearchScreen(
        api: widget.api,
        initialOrigin: status.originPlace,
        initialDestination: status.destinationPlace,
        initialDay: day,
        initialWindow: later == null
            ? null
            : (TimeOfDay(hour: start.hour, minute: start.minute), TimeOfDay(hour: end.hour, minute: end.minute)),
      ),
    ));
  }

  String _when(RequestStatus status) {
    final day = relativeDay(status.windowStart)?.toLowerCase() ?? athensDay(status.windowStart);
    return '$day ${athensHm(status.windowStart)}–${athensHm(status.windowEnd)}';
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Το αίτημά σου')),
      body: SafeArea(
        child: status == null
            ? Center(
                child: _failed
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Δεν φόρτωσε το αίτημά σου.', style: TextStyle(color: Ink.red)),
                            const SizedBox(height: 12),
                            OutlinedButton(onPressed: _refresh, child: const Text('Δοκίμασε ξανά')),
                          ],
                        ),
                      )
                    : const CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                children: switch (status.status) {
                  'expired' => _expired(status),
                  'cancelled' => _cancelled(status),
                  'matched' || 'completed' => _matched(status),
                  _ => _waiting(status),
                },
              ),
      ),
    );
  }

  Widget _route(RequestStatus status) => Text(
        '${status.originLabel} → ${status.destinationLabel}',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Ink.ink, fontSize: 13.5, fontWeight: FontWeight.w700),
      );

  Widget _center(String title, String text) => Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
          ),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Ink.muted, fontSize: 13, height: 1.45)),
        ],
      );

  List<Widget> _failureRows() {
    final outcome = _failure;
    if (outcome == null) return const [];
    return [
      const SizedBox(height: 12),
      Text(outcome, textAlign: TextAlign.center, style: const TextStyle(color: Ink.red)),
    ];
  }

  List<Widget> _waiting(RequestStatus status) {
    final asking = status.status == 'asking';
    final expires = status.askExpiresAt;
    final driver = status.driverName?.trim();
    final hasDriver = asking && driver != null && driver.isNotEmpty;
    final depart = status.departEarliest;
    final title = hasDriver
        ? 'Ρωτήσαμε τον/την $driver'
        : (asking ? 'Ρωτήσαμε έναν οδηγό' : 'Ψάχνουμε θέση');
    final subtitle = asking && depart != null
        ? 'Αναχώρηση ${athensHm(depart)} για ${status.destinationLabel}.\n'
            'Θα σου στείλουμε ειδοποίηση μόλις απαντήσει.'
        : 'Για ${status.destinationLabel}, ${_when(status)}.\n'
            '${asking ? 'Θα σου στείλουμε ειδοποίηση μόλις απαντήσει.' : 'Θα σου στείλουμε ειδοποίηση μόλις δεχτεί ένας οδηγός.'}';
    return [
      SizedBox(height: 210, child: _Radar(pulse: _pulse)),
      _center(title, subtitle),
      const SizedBox(height: 8),
      _route(status),
      const SizedBox(height: 18),
      const _Progress(),
      if (asking && expires != null) ...[
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.schedule_rounded, size: 16, color: Ink.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Απάντηση έως ${athensHm(expires)}',
                style: const TextStyle(color: Ink.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ],
      ..._failureRows(),
      const SizedBox(height: 24),
      FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Εντάξει')),
      const SizedBox(height: 4),
      TextButton(
        onPressed: _cancel,
        style: TextButton.styleFrom(foregroundColor: Ink.red),
        child: const Text('Ακύρωσε το αίτημα'),
      ),
    ];
  }

  List<Widget> _matched(RequestStatus status) {
    final trip = status.occurrenceId;
    return [
      const SizedBox(height: 40),
      const Center(child: _Check()),
      const SizedBox(height: 18),
      _center('Έχεις θέση!', 'Για ${status.destinationLabel}, ${_when(status)}.'),
      const SizedBox(height: 8),
      _route(status),
      const SizedBox(height: 24),
      if (trip != null)
        FilledButton(
          onPressed: () => _openTrip(trip),
          child: const IconLabel(icon: Icon(Icons.confirmation_number_outlined, color: Ink.amber, size: 20), label: 'Δες τη θέση σου'),
        ),
    ];
  }

  List<Widget> _expired(RequestStatus status) {
    return [
      const SizedBox(height: 8),
      const ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        child: RoadScene(mood: SceneMood.dawn),
      ),
      const SizedBox(height: 16),
      _center(
        'Δεν βρέθηκε θέση',
        'Κανένας οδηγός για ${status.destinationLabel}\n${_when(status)}.',
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _searchAgain,
        style: FilledButton.styleFrom(backgroundColor: Ink.amber, foregroundColor: Ink.night),
        child: const IconLabel(icon: Icon(Icons.repeat_rounded, size: 20), label: 'Ψάξε ξανά'),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _searchAgain(later: null),
              child: const IconLabel(icon: Icon(Icons.schedule_rounded, size: 17), label: 'Άλλη ώρα'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              onPressed: () => _searchAgain(later: 1),
              child: const IconLabel(icon: Icon(Icons.calendar_today_outlined, size: 17), label: 'Άλλη μέρα'),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _cancelled(RequestStatus status) {
    return [
      const SizedBox(height: 40),
      _center('Το αίτημα ακυρώθηκε.', 'Για ${status.destinationLabel}, ${_when(status)}.'),
      const SizedBox(height: 8),
      _route(status),
      ..._failureRows(),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _searchAgain,
        style: FilledButton.styleFrom(backgroundColor: Ink.amber, foregroundColor: Ink.night),
        child: const IconLabel(icon: Icon(Icons.repeat_rounded, size: 20), label: 'Ψάξε ξανά'),
      ),
    ];
  }
}

/// The car at the centre of a radar, sweeping for drivers while it waits.
class _Radar extends StatelessWidget {
  const _Radar({required this.pulse});

  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ExcludeSemantics(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: pulse,
                builder: (context, _) => CustomPaint(
                  painter: _RadarPainter(t: pulse.value, running: pulse.isAnimating, still: still),
                ),
              ),
            ),
          ),
          Container(
            width: 84,
            height: 84,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Ink.night,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x4DF5A524), width: 1.5),
            ),
            child: const CarGlyph(size: 34, lit: true),
          ),
        ],
      ),
    );
  }
}

/// The radar behind the car: a warm halo, three range rings, a sweep and the
/// drivers it finds. The same picture every time for the same moment.
class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.t, required this.running, required this.still});

  /// Where the pulse is, 0 to 1.
  final double t;

  /// The pulse is going: rings spread and the sweep turns.
  final bool running;

  /// Reduced motion: one still frame, rings and blips but nothing moving.
  final bool still;

  static const double _disc = 42;

  /// The drivers on the screen: angle in turns from north, and distance as a
  /// share of the outer ring.
  static const List<(double, double)> _blips = [(0.13, 0.62), (0.47, 0.86), (0.74, 0.5)];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final outer = math.max(math.min(size.width, size.height) / 2 - 6, _disc + 20);
    final moving = running && !still;

    // The halo: warm light round the car, instead of a shadow.
    final halo = Rect.fromCircle(center: c, radius: _disc + 46);
    canvas.drawCircle(
      c,
      _disc + 46,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x55F5A524), Color(0x1FF5A524), Color(0x00F5A524)],
          stops: [0.45, 0.7, 1],
        ).createShader(halo),
    );

    // The range rings, the outer one dashed.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x40F5A524);
    final step = (outer - _disc) / 3;
    canvas.drawCircle(c, _disc + step, ring);
    canvas.drawCircle(c, _disc + step * 2, ring);
    final dashes = (2 * math.pi * outer / 9).floor();
    for (var i = 0; i < dashes; i++) {
      final a = 2 * math.pi * i / dashes;
      canvas.drawArc(Rect.fromCircle(center: c, radius: outer), a, 2 * math.pi / dashes * 0.5, false, ring);
    }

    // The sweep: 70 degrees of amber fading behind its leading edge.
    const sweep = 70 * math.pi / 180;
    final lead = -math.pi / 2 + 2 * math.pi * (still ? 0.3 : t);
    if (moving || still) {
      final rect = Rect.fromCircle(center: c, radius: outer);
      canvas.drawArc(
        rect,
        lead - sweep,
        sweep,
        true,
        Paint()
          ..shader = SweepGradient(
            startAngle: 0,
            endAngle: sweep,
            colors: const [Color(0x00F5A524), Color(0x4DF5A524)],
            transform: GradientRotation(lead - sweep),
          ).createShader(rect),
      );
      canvas.drawLine(
        c,
        c + Offset(math.cos(lead), math.sin(lead)) * outer,
        Paint()
          ..color = const Color(0x99F5A524)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // The pulse: rings going out from the car after every read.
    if (moving) {
      for (var i = 0; i < 3; i++) {
        final p = (t + i / 3) % 1;
        canvas.drawCircle(
          c,
          _disc + (outer - _disc) * p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Ink.amber.withValues(alpha: 0.7 * (1 - p)),
        );
      }
    }

    // The drivers: brighter just after the sweep passes them.
    for (final (turn, share) in _blips) {
      final a = -math.pi / 2 + 2 * math.pi * turn;
      final at = c + Offset(math.cos(a), math.sin(a)) * (_disc + (outer - _disc) * share);
      var glow = 0.35;
      if (moving) {
        final behind = ((lead - a) / (2 * math.pi)) % 1;
        glow = 0.35 + 0.65 * math.max(0, 1 - behind * 3);
      } else if (still) {
        glow = 0.6;
      }
      canvas.drawCircle(at, 7, Paint()..color = Ink.amber.withValues(alpha: 0.18 * glow));
      canvas.drawCircle(at, 3.2, Paint()..color = Ink.amber.withValues(alpha: glow));
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.t != t || old.running != running || old.still != still;
}

/// Sent, waiting for an answer, a seat: where the request is, without words
/// like ask or booking.
class _Progress extends StatelessWidget {
  const _Progress();

  @override
  Widget build(BuildContext context) {
    Widget step(Widget dot, String label, bool on) => Expanded(
          child: Column(
            children: [
              dot,
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: on ? Ink.ink : Ink.muted),
              ),
            ],
          ),
        );
    BoxDecoration ring(Color fill, Color border) =>
        BoxDecoration(shape: BoxShape.circle, color: fill, border: Border.all(color: border, width: 2));
    return Stack(
      children: [
        Positioned(
          top: 13,
          left: 0,
          right: 0,
          child: FractionallySizedBox(
            widthFactor: 2 / 3,
            child: Row(
              children: [
                Expanded(child: Container(height: 2, color: Ink.green)),
                Expanded(child: Container(height: 2, color: Ink.line)),
              ],
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            step(
              Container(
                width: 28,
                height: 28,
                decoration: ring(Ink.green, Ink.green),
                child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
              ),
              'Στάλθηκε',
              true,
            ),
            step(
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: ring(Ink.amberSoft, Ink.amber),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Ink.amber),
                ),
              ),
              'Περιμένει απάντηση',
              true,
            ),
            step(
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: ring(Ink.paper, Ink.line),
                child: const SeatGlyph(size: 16),
              ),
              'Έχεις θέση',
              false,
            ),
          ],
        ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: const BoxDecoration(
        color: Ink.green,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Ink.greenSoft, spreadRadius: 10)],
      ),
      child: const Icon(Icons.check_rounded, color: Colors.white, size: 40),
    );
  }
}
