import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'map/schematic_map.dart';
import 'messages.dart';
import 'theme.dart';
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
    return Scaffold(
      appBar: AppBar(title: const Text('Νέο αίτημα')),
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Ink.muted)),
            if (!_overOnLoad) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _load, child: const Text('Ξανά')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _panel(PendingAsk ask) {
    final rating = ask.passengerRating;
    final seats = ask.seats == 1 ? '1 θέση' : '${ask.seats} θέσεις';
    final day = relativeDay(ask.departEarliest)?.toLowerCase() ?? athensDay(ask.departEarliest);
    final ratingText = rating == null
        ? null
        : ' ${rating.toStringAsFixed(1).replaceAll('.', ',')} (${ask.passengerRatingCount})';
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      children: [
        Row(
          children: [
            Avatar(initials: TicketParty(name: ask.passengerName).shownInitials, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ask.passengerName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text.rich(
                    TextSpan(
                      text: 'ζητά $seats · $day',
                      children: [
                        if (ratingText != null) ...[
                          const TextSpan(text: ' · '),
                          const WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.only(bottom: 1),
                              child: StarGlyph(size: 12),
                            ),
                          ),
                          TextSpan(text: ratingText),
                        ],
                      ],
                    ),
                    style: const TextStyle(color: Ink.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _Countdown(expiresAt: ask.expiresAt),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(Ink.radiusCard),
          child: SizedBox(
            height: 170,
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Ink.map, child: map)),
                Positioned(
                  left: 12,
                  top: 12,
                  right: 12,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _Tag(
                      icon: Icons.alt_route_rounded,
                      text: '$detour παράκαμψη · +${kmTextNumber(ask.detourKm)} χλμ',
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _Tag(icon: Icons.place_outlined, text: ask.originLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Stat(
                  label: 'Ώρα',
                  value: ask.pickupAt != null
                      ? athensHm(ask.pickupAt!)
                      : '${athensHm(ask.windowStart)}–${athensHm(ask.windowEnd)}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _Stat(label: 'Παράκαμψη', value: detour, highlight: true)),
              const SizedBox(width: 8),
              Expanded(child: _Stat(label: 'Συνεισφορά', value: eur(ask.priceEur))),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${ask.originLabel} → ${ask.destinationLabel}',
          style: const TextStyle(color: Ink.muted, fontSize: 12.5),
        ),
        const SizedBox(height: 20),
        if (_closedText != null)
          Text(
            _closedText!,
            style: const TextStyle(color: Ink.ink, fontSize: 15, fontWeight: FontWeight.w500),
          )
        else ...[
          FilledButton(
            onPressed: _busy ? null : () => _accept(ask),
            style: FilledButton.styleFrom(backgroundColor: Ink.green),
            child: const IconLabel(icon: Icon(Icons.check_rounded, size: 20), label: 'Δέχομαι'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : () => _decline(ask),
            style: TextButton.styleFrom(foregroundColor: Ink.muted),
            child: const Text('Δεν μπορώ'),
          ),
        ],
      ],
    );
  }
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
              Positioned.fill(child: CustomPaint(painter: _RingPainter(share))),
              Text('$minutes′', textScaler: TextScaler.noScaling, style: monoStyle(size: 17)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'για απάντηση',
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          style: TextStyle(fontSize: 10, color: Ink.muted, fontWeight: FontWeight.w600, height: 1.1),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.share);

  final double share;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 3);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = Ink.segment);
    if (share > 0) {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * share, false, paint..color = Ink.amber);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.share != share;
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Ink.paper,
        borderRadius: BorderRadius.circular(9),
        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Ink.amberIcon),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.highlight = false});

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlight ? Ink.amberSoft : Ink.paper,
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        border: Border.all(color: highlight ? const Color(0xFFF5D9A6) : Ink.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Ink.muted, fontSize: 10.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: monoStyle(size: 15)),
          ),
        ],
      ),
    );
  }
}
