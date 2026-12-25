import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'deal_screen.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'map/schematic_map.dart';
import 'messages.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'trip_ticket.dart';

/// One passenger asking for a seat: the detour first, then yes or no.
class AskScreen extends StatefulWidget {
  const AskScreen({
    super.key,
    required this.api,
    required this.askId,
    this.mapBuilder = carpoolMap,
    this.onAccepted,
  });

  final Api api;
  final String askId;
  final MapBuilder mapBuilder;

  /// Called with the trip's id after a yes, so the caller can open the trip.
  /// Without it the screen thanks the driver and closes.
  final void Function(String occurrenceId)? onAccepted;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  PendingAsk? _ask;
  TripDetail? _trip;
  bool _loading = true;
  String? _error;
  bool _busy = false;

  /// Why the ask is over, once a refusal closed it.
  String? _closedText;

  /// The ask was over before it could be shown (a stale notification): a
  /// retry would only say so again.
  bool _overOnLoad = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ask = await widget.api.ask(widget.askId);
      TripDetail? trip;
      if (ask.occurrenceId.isNotEmpty) {
        try {
          trip = await widget.api.trip(ask.occurrenceId);
        } on ApiException {
          trip = null;
        }
      }
      if (!mounted) return;
      setState(() {
        _ask = ask;
        _trip = trip;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = failureText(e);
        _overOnLoad = _closing.contains(e.code);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Κάτι πήγε στραβά';
        _loading = false;
      });
    }
  }

  /// The driver's road and the asking passenger's pickup point, when present.
  MapSpec _spec(TripDetail? trip, PendingAsk ask) {
    final lines = <MapLine>[];
    final pins = <MapPin>[];
    if (trip != null && trip.route.length >= 2) {
      lines.add(MapLine(trip.route, LineStyle.route));
    }
    final pickup = ask.pickupPoint;
    if (pickup != null) {
      pins.add(MapPin(pickup, PinKind.pickup, label: ask.originLabel));
    }
    return MapSpec(lines: lines, pins: pins);
  }

  /// Refusals that mean the ask is over: another yes or no cannot change them,
  /// so the buttons go and the reason stays on the panel.
  static const _closing = {
    'ask_expired',
    'ask_closed',
    'no_seats',
    'party_cap',
    'itinerary_changed',
    'no_luggage_room',
    'trip_departed',
    'not_yours',
    'not_found',
  };

  void _failed(Object e) {
    if (!mounted) return;
    final text = failureText(e);
    if (e is ApiException && _closing.contains(e.code)) {
      setState(() {
        _busy = false;
        _closedText = text;
      });
    } else {
      setState(() => _busy = false);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _decline(PendingAsk ask) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.declineAsk(ask.id);
      if (!mounted) return;
      Navigator.maybePop(context);
    } catch (e) {
      _failed(e);
    }
  }

  Future<void> _propose(PendingAsk ask) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DealScreen(api: widget.api, ask: ask),
    ));
    if (sent == true && mounted) await _load();
  }

  Future<void> _accept(PendingAsk ask) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.acceptAsk(ask.id);
      if (!mounted) return;
      final onAccepted = widget.onAccepted;
      if (onAccepted != null) {
        onAccepted(ask.occurrenceId);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Κλείστηκε')));
      Navigator.maybePop(context);
    } catch (e) {
      _failed(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ask = _ask;
    final r = Road.of(context);
    return Scaffold(
      backgroundColor: r.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ask == null
                ? _errorPanel(_error ?? 'Δεν βρέθηκε η ερώτηση')
                : _panel(ask),
      ),
    );
  }

  Widget _errorPanel(String message) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const RoadHead('Αίτημα'),
          const Spacer(),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
          const Spacer(),
          if (!_overOnLoad)
            RoadButton('Ξανά', kind: RoadButtonKind.quiet, onPressed: _load),
        ],
      ),
    );
  }

  Widget _panel(PendingAsk ask) {
    final r = Road.of(context);
    final rating = ask.passengerRating;
    final seats = ask.seats == 1 ? '1 θέση' : '${ask.seats} θέσεις';
    final day = relativeDay(ask.departEarliest)?.toLowerCase() ?? athensDay(ask.departEarliest);
    final detour = detourMinutes(ask.detourMin);
    final spec = _spec(_trip, ask);
    // The real map draws nothing until its tiles come; the drawn one shows
    // the road meanwhile. Any other map (a test's) is shown as it is.
    final map = identical(widget.mapBuilder, carpoolMap)
        ? Stack(
            fit: StackFit.expand,
            children: [schematicMap(context, spec), widget.mapBuilder(context, spec)],
          )
        : widget.mapBuilder(context, spec);
    final time = ask.pickupAt != null
        ? athensHm(ask.pickupAt!)
        : '${athensHm(ask.windowStart)}–${athensHm(ask.windowEnd)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              RoadHead(
                'Παίρνεις μαζί σου;',
                trailing: Text('έως ${athensHm(ask.expiresAt)}',
                    style: TextStyle(color: r.text2, fontSize: 15)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: r.blueSoft,
                    child: Text(TicketParty(name: ask.passengerName).shownInitials,
                        style: TextStyle(color: r.link, fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ask.passengerName,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                        Text(
                          [
                            'ζητά $seats · $day',
                            if (rating != null)
                              '${rating.toStringAsFixed(1).replaceAll('.', ',')} από ${ask.passengerRatingCount} κριτικές',
                          ].join('\n'),
                          style: TextStyle(color: r.text2, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Countdown(expiresAt: ask.expiresAt),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 160,
                  child: Stack(
                    children: [
                      Positioned.fill(child: ColoredBox(color: r.fill, child: map)),
                      Positioned(
                        left: 12,
                        top: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: r.raise, borderRadius: BorderRadius.circular(10)),
                          child: Text(detour,
                              style: const TextStyle(fontFamily: Road.condensed, fontSize: 22, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              RoadRow(icon: 'Route', title: 'Παράκαμψη', trailing: _value('+${kmTextNumber(ask.detourKm)} χλμ')),
              RoadRow(icon: 'MapPin', title: ask.originLabel, sub: 'Προς ${ask.destinationLabel}',
                  trailing: _value(time)),
              RoadRow(icon: 'Coins', title: 'Συνεισφορά', trailing: _value('έως ${eur(ask.priceEur)}'), divider: false),
              if (ask.proposedLabel.isNotEmpty && _closedText == null) ...[
                const SizedBox(height: 12),
                Text('Πρότεινες: ${ask.proposedLabel}. Κλείνει μόλις πει ναι στο σημείο.',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ],
              if (_closedText != null) ...[
                const SizedBox(height: 12),
                Text(_closedText!,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
        if (_closedText == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RoadButton('Δέχομαι', onPressed: () => _accept(ask), busy: _busy),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: RoadButton('Ναι, αλλά…',
                          kind: RoadButtonKind.quiet, busy: _busy, onPressed: () => _propose(ask)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RoadButton('Δεν μπορώ',
                          kind: RoadButtonKind.quiet, busy: _busy, onPressed: () => _decline(ask)),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _value(String text) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: const TextStyle(fontFamily: Road.condensed, fontSize: 24, fontWeight: FontWeight.w700)),
        ),
      );
}

/// How long the driver has to answer, as a ring that empties.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.expiresAt});

  final DateTime expiresAt;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _tick;

  /// How long an ask is open for, on the server (asks.DefaultTTL).
  static const Duration _ttl = Duration(minutes: 30);

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(_Countdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _tick?.cancel();
      _startTimer();
    }
  }

  void _startTimer() {
    if (widget.expiresAt.difference(clock().toUtc()) <= Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      if (widget.expiresAt.difference(clock().toUtc()) <= Duration.zero) {
        _tick?.cancel();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expiresAt.difference(clock().toUtc());
    final minutes = left.isNegative ? 0 : (left.inSeconds / 60).ceil();
    final share = (left.inSeconds / _ttl.inSeconds).clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 64,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(child: CustomPaint(painter: _RingPainter(share, Road.of(context).fill2, Road.of(context).blue))),
              Text('$minutes′', textScaler: TextScaler.noScaling, style: const TextStyle(fontFamily: Road.condensed, fontSize: 22, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'για απάντηση',
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.1),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.share, this.track, this.arc);

  final double share;
  final Color track;
  final Color arc;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 3);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    if (share > 0) {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * share, false, paint..color = arc);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.share != share || old.track != track;
}
