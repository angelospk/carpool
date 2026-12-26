import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../platform/drive_tracker.dart';
import 'app_scope.dart';
import 'deal_screen.dart' show walkMinutes;
import 'messages.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'search_screen.dart';
import 'trip/net_view.dart';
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

class _RequestScreenState extends State<RequestScreen> with WidgetsBindingObserver {
  Timer? _poll;

  RequestStatus? _status;

  bool _failed = false;
  bool _reading = false;

  /// The trip of a matched request, for the two halves of the ticket.
  TripDetail? _trip;
  String? _failure;
  bool _answering = false;

  /// The app is in the foreground.
  bool _resumed = true;

  /// This screen is the one on top: no other route covers it.
  bool _onTop = true;

  /// Only a screen the person can see reads, and opens another one.
  bool get _live => _resumed && _onTop;

  /// Nothing more to read.
  bool get _done {
    final status = _status;
    return status != null && status.isFinal && (!status.isMatched || _trip != null);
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
  /// It does not read while the screen is covered or the app is away.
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
      final trip = status.occurrenceId;
      if (status.isMatched && trip != null && _trip == null) {
        try {
          final detail = await widget.api.trip(trip);
          if (!mounted) return;
          if (_status?.isMatched ?? false) HapticFeedback.mediumImpact();
          setState(() => _trip = detail);
        } catch (_) {
          // The seat is theirs without the ticket; the next poll asks again.
        }
      }
      if (_done) _stopPolling();
    } catch (_) {
      if (!mounted) return;
      // A failed poll keeps whatever the screen already shows. Only a first
      // read that fails says the request could not be read.
      if (_status == null) setState(() => _failed = true);
    } finally {
      _reading = false;
    }
  }

  /// «Βρήκα άλλον τρόπο»: ends the request without asking again.
  Future<void> _drop() async {
    try {
      await widget.api.cancelRequest(widget.requestId);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(error))));
      _refresh();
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
            style: FilledButton.styleFrom(backgroundColor: Road.of(context).bad),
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

  /// Yes or no to the meeting point a driver proposed.
  Future<void> _answerPoint(Proposal proposal, {required bool yes}) async {
    if (_answering) return;
    setState(() {
      _answering = true;
      _failure = null;
    });
    try {
      yes
          ? await widget.api.acceptPoint(widget.requestId, proposal.id)
          : await widget.api.rejectPoint(widget.requestId);
    } catch (error) {
      if (mounted) setState(() => _failure = failureText(error));
    }
    if (!mounted) return;
    await _refresh();
    if (mounted) setState(() => _answering = false);
  }

  Widget _proposal(Proposal proposal) => Builder(builder: (context) {
        final r = Road.of(context);
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: r.fill, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ο οδηγός προτείνει: ${proposal.label}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Text('Περπάτημα ${walkMinutes(proposal.walkM)}′',
                  style: TextStyle(color: r.text2, fontSize: 16)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: RoadButton('Ναι',
                        busy: _answering, onPressed: () => _answerPoint(proposal, yes: true)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RoadButton('Όχι',
                        kind: RoadButtonKind.quiet,
                        busy: _answering,
                        onPressed: () => _answerPoint(proposal, yes: false)),
                  ),
                ],
              ),
            ],
          ),
        );
      });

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
    if (status == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              const RoadHead('Το αίτημά σου'),
              Expanded(
                child: Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Δεν φόρτωσε το αίτημά σου.',
                                style: TextStyle(color: Road.of(context).bad)),
                            const SizedBox(height: 12),
                            RoadButton('Δοκίμασε ξανά',
                                kind: RoadButtonKind.quiet, onPressed: _refresh),
                          ],
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return switch (status.status) {
      'matched' || 'completed' => _seat(status),
      'expired' => _over(status, 'Δεν βρέθηκε θέση',
          'Κανένας οδηγός για ${status.destinationLabel}\n${_when(status)}.', [
          RoadButton('Ψάξε ξανά', onPressed: _searchAgain),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: RoadButton('Άλλη ώρα',
                    kind: RoadButtonKind.quiet, onPressed: () => _searchAgain(later: null)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RoadButton('Άλλη μέρα',
                    kind: RoadButtonKind.quiet, onPressed: () => _searchAgain(later: 1)),
              ),
            ],
          ),
        ]),
      'cancelled' => _over(status, 'Το αίτημα ακυρώθηκε.',
          'Για ${status.destinationLabel}, ${_when(status)}.',
          [RoadButton('Ψάξε ξανά', onPressed: _searchAgain)]),
      _ when lostASeat(status) => NetView(api: widget.api, status: status, onOtherWay: _drop),
      _ => _waiting(status),
    };
  }

  List<Widget> _failureRows(Color color) {
    final outcome = _failure;
    if (outcome == null) return const [];
    return [
      Text(outcome, textAlign: TextAlign.center, style: TextStyle(color: color)),
      const SizedBox(height: 8),
    ];
  }

  Widget _page({required List<Widget> body, required List<Widget> footer}) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  children: body,
                ),
              ),
              RoadFooter(children: footer),
            ],
          ),
        ),
      );

  /// The dark screen: every light on the rings is a driver who was asked.
  Widget _waiting(RequestStatus status) {
    final pending = status.asked.where((a) => a.status == 'pending').length;
    final asking = status.status == 'asking';
    final title = !asking
        ? 'Ψάχνουμε θέση'
        : pending > 1
            ? 'Ρωτάμε ${_count(pending)} οδηγούς'
            : 'Ρωτήσαμε έναν οδηγό';
    final expires = status.askExpiresAt;
    return Theme(
      data: roadTheme(Brightness.dark),
      child: Builder(builder: (context) {
        final r = Road.of(context);
        return _page(
          body: [
            RoadHead(title),
            const SizedBox(height: 4),
            Text(
              '${status.originLabel} → ${status.destinationLabel}',
              style: TextStyle(color: r.text2, fontSize: 16),
            ),
            const SizedBox(height: 12),
            if (status.proposal != null) _proposal(status.proposal!),
            _Rings(asked: status.asked),
            const SizedBox(height: 12),
            if (asking && expires != null)
              Text(
                'Απαντούν έως ${athensHm(expires)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 4),
            Text(
              'Κλείσε την εφαρμογή αν θες, θα σε ειδοποιήσουμε.',
              textAlign: TextAlign.center,
              style: TextStyle(color: r.text2, fontSize: 17),
            ),
          ],
          footer: [
            ..._failureRows(r.bad),
            RoadButton('Εντάξει',
                kind: RoadButtonKind.white, onPressed: () => Navigator.of(context).maybePop()),
            TextButton(
              onPressed: _cancel,
              style: TextButton.styleFrom(foregroundColor: r.ink, minimumSize: const Size(64, 48)),
              child: const Text('Ακύρωσε το αίτημα'),
            ),
          ],
        );
      }),
    );
  }

  /// The blue screen: the two halves of the ticket.
  Widget _seat(RequestStatus status) {
    final trip = _trip;
    final occurrence = status.occurrenceId;
    final driver = (trip?.driver.name ?? status.driverName ?? '').trim();
    final pickup = trip?.pickupAt ?? trip?.summary.departEarliest ?? status.departEarliest;
    final price = trip?.summary.priceEur ?? 0;
    const blue = Color(0xFF0B4FB3);
    const onBlue = Colors.white;
    return Theme(
      data: roadTheme(Brightness.light).copyWith(scaffoldBackgroundColor: blue),
      child: Builder(builder: (context) {
        return DefaultTextStyle.merge(
          style: const TextStyle(color: onBlue),
          child: _page(
            body: [
              const SizedBox(height: 36),
              const Text(
                'Έχεις θέση',
                textAlign: TextAlign.center,
                style: TextStyle(color: onBlue, fontSize: 34, fontWeight: FontWeight.w800),
              ),
              if (driver.isNotEmpty)
                Text('Οδηγός: $driver',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: onBlue, fontSize: 19)),
              const SizedBox(height: 32),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _half(
                      left: true,
                      label: 'Παραλαβή',
                      time: pickup == null ? null : athensHm(pickup),
                      place: status.originLabel,
                      sub: _day(status.windowStart),
                    ),
                    const SizedBox(width: 2),
                    _half(
                      left: false,
                      label: 'Προορισμός',
                      place: status.destinationLabel,
                      sub: price > 0 ? 'Έως ${_euro(price)}, λιγότερο αν μπουν κι άλλοι' : null,
                    ),
                  ],
                ),
              ),
            ],
            footer: [
              if (occurrence != null)
                RoadButton('Δες το ταξίδι',
                    kind: RoadButtonKind.white, onPressed: () => _openTrip(occurrence)),
            ],
          ),
        );
      }),
    );
  }

  Widget _half({
    required bool left,
    required String label,
    String? time,
    required String place,
    String? sub,
  }) {
    const ink = Color(0xFF0E1726);
    const soft = Color(0xFF4A5670);
    const round = Radius.circular(16);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: left
              ? const BorderRadius.horizontal(left: round)
              : const BorderRadius.horizontal(right: round),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: soft, fontSize: 15)),
            if (time != null)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(time,
                    style: const TextStyle(color: ink, fontSize: 44, fontWeight: FontWeight.w800)),
              ),
            const SizedBox(height: 16),
            Text(place,
                style: const TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w700)),
            if (sub != null) Text(sub, style: const TextStyle(color: soft, fontSize: 15)),
          ],
        ),
      ),
    );
  }

  Widget _over(RequestStatus status, String title, String text, List<Widget> footer) {
    final r = Road.of(context);
    return _page(
      body: [
        const RoadHead('Το αίτημά σου'),
        const SizedBox(height: 40),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: r.text2, fontSize: 17)),
      ],
      footer: [..._failureRows(r.bad), ...footer],
    );
  }
}

String _count(int n) => switch (n) { 2 => 'δύο', 3 => 'τρεις', 4 => 'τέσσερις', _ => '$n' };

String _day(DateTime t) => relativeDay(t) ?? athensDay(t);

String _euro(double v) => '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(2).replaceAll('.', ',')} €';

/// You in the middle, and one light per driver asked: yellow while they have
/// not answered, an empty ring once they cannot.
class _Rings extends StatelessWidget {
  const _Rings({required this.asked});

  final List<AskedDriver> asked;

  /// Where each light sits, as a share of the side from the centre.
  static const List<Offset> _spots = [
    Offset(.24, -.15),
    Offset(.14, .36),
    Offset(-.19, -.12),
    Offset(-.30, .22),
    Offset(.02, -.38),
    Offset(.36, .12),
  ];

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return LayoutBuilder(builder: (context, box) {
      final side = box.maxWidth.clamp(0.0, 330.0);
      Widget at(Offset spot, Widget child) => Positioned(
            left: box.maxWidth / 2 + spot.dx * side - 46,
            top: side / 2 + spot.dy * side - 12,
            width: 92,
            child: child,
          );
      return SizedBox(
        height: side,
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _RingPainter(r.text2.withValues(alpha: .4)))),
            Center(
              child: CircleAvatar(radius: 17, backgroundColor: r.ink, child: RoadIcon('UserRound', size: 20, color: r.bg)),
            ),
            for (var i = 0; i < asked.length && i < _spots.length; i++)
              at(
                _spots[i],
                Semantics(
                  label: asked[i].status == 'pending'
                      ? 'Περιμένει, ${athensHm(asked[i].departAt)}'
                      : 'Δεν μπορεί',
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: asked[i].status == 'pending' ? const Color(0xFFFFCF24) : null,
                          border: asked[i].status == 'pending'
                              ? null
                              : Border.all(color: r.text2, width: 3),
                        ),
                      ),
                      Text(
                        asked[i].status == 'pending' ? athensHm(asked[i].departAt) : 'Δεν μπορεί',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: asked[i].status == 'pending' ? r.ink : r.text2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    for (final share in const [.16, .30, .44]) {
      canvas.drawCircle(size.center(Offset.zero), size.height * share, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color;
}
