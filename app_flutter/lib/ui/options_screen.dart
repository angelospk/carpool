import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'request_screen.dart';
import 'road/drawings.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// The cars that could take the journey, on one time axis, and the question
/// put to the one picked. Looking asks nobody.
class OptionsScreen extends StatefulWidget {
  const OptionsScreen({
    super.key,
    required this.api,
    required this.journey,
    this.onRequested,
  });

  final Api api;
  final JourneyQuery journey;
  final void Function(String requestId)? onRequested;

  @override
  State<OptionsScreen> createState() => _OptionsScreenState();
}

/// «4,9», the way a Greek reads it.
String greekNumber(double value) => value.toStringAsFixed(1).replaceAll('.', ',');

/// «7 €» or «7,50 €».
String euro(double value) =>
    '${value.toStringAsFixed(2).replaceAll('.', ',').replaceAll(',00', '')} €';

String _ratingLine(CarOption o) {
  final rating = o.ratingAverage;
  if (rating == null || o.ratingCount == 0) return '';
  final count = o.ratingCount == 1 ? '1 κριτική' : '${o.ratingCount} κριτικές';
  return '${greekNumber(rating)} από $count. ';
}

class _OptionsScreenState extends State<OptionsScreen> {
  List<CarOption>? _cars;
  int _picked = 0;
  bool _busy = false;
  String? _error;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final cars = await widget.api.options(widget.journey);
      if (mounted) setState(() => _cars = cars);
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _error = failureText(error);
        });
      }
    }
  }

  Future<void> _ask(CarOption? car) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // A car that cannot take the luggage is asked without it.
      final journey = car != null && !car.fits
          ? JourneyQuery(
              origin: widget.journey.origin,
              destination: widget.journey.destination,
              windowStart: widget.journey.windowStart,
              windowEnd: widget.journey.windowEnd,
              seats: widget.journey.seats,
              latestArrival: widget.journey.latestArrival,
              things: Things(
                pet: widget.journey.things.pet,
                wheelchair: widget.journey.things.wheelchair,
              ),
            )
          : widget.journey;
      final result = await widget.api
          .createRequest(journey, preferOccurrenceId: car?.occurrenceId);
      if (!mounted) return;
      final onRequested = widget.onRequested;
      if (onRequested != null) {
        onRequested(result.requestId);
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              RequestScreen(api: widget.api, requestId: result.requestId),
        ));
      }
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _when {
    final start = widget.journey.windowStart;
    final day = relativeDay(start) ?? athensDay(start);
    final hour = int.parse(athensHm(start).split(':').first);
    final part = hour < 12
        ? 'το πρωί'
        : hour < 17
            ? 'το μεσημέρι'
            : 'το βράδυ';
    return '$day $part';
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final cars = _cars;
    final car = cars == null || cars.isEmpty
        ? null
        : cars[_picked.clamp(0, cars.length - 1)];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: RoadSign(
                place: widget.journey.destination.name,
                flat: true,
                right: _when,
                leading: IconButton(
                  tooltip: 'Πίσω',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const RoadIcon('ArrowLeft', color: Colors.white, size: 24),
                ),
              ),
            ),
            Expanded(
              child: _failed
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error ?? '', textAlign: TextAlign.center),
                          TextButton(onPressed: _load, child: const Text('Δοκίμασε ξανά')),
                        ],
                      ),
                    )
                  : cars == null
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                          children: [
                            if (cars.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 24),
                                child: Text(
                                  'Κανείς δεν φεύγει ακόμα. Ζήτα θέση και θα σε ειδοποιήσουμε όταν βρεθεί.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: r.text2, fontSize: 17),
                                ),
                              )
                            else ...[
                              _Axis(start: _axisStart(cars), end: _axisEnd(cars)),
                              for (var i = 0; i < cars.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _Card(
                                    car: cars[i],
                                    on: i == _picked,
                                    first: i == 0 && cars[i].fits,
                                    start: _axisStart(cars),
                                    end: _axisEnd(cars),
                                    onTap: () => setState(() => _picked = i),
                                  ),
                                ),
                            ],
                            if (_error != null && !_failed)
                              Text(_error!, style: TextStyle(color: r.bad)),
                          ],
                        ),
            ),
            if (cars != null && !_failed)
              RoadFooter(children: [
                RoadButton(
                  car == null
                      ? 'Ζήτησε θέση'
                      : car.fits
                          ? 'Ζήτησε θέση για ${athensHm(car.departAt)}'
                          : 'Ζήτησε, χωρίς τη βαλίτσα',
                  onPressed: () => _ask(car),
                  busy: _busy,
                ),
              ]),
          ],
        ),
      ),
    );
  }

  /// The half hour the axis starts at: before the window and every car.
  DateTime _axisStart(List<CarOption> cars) {
    var first = widget.journey.windowStart;
    for (final c in cars) {
      if (c.departAt.isBefore(first)) first = c.departAt;
    }
    return first.subtract(Duration(minutes: first.minute % 30));
  }

  DateTime _axisEnd(List<CarOption> cars) {
    var last = widget.journey.windowEnd;
    for (final c in cars) {
      if (c.arriveAt.isAfter(last)) last = c.arriveAt;
    }
    return last.add(Duration(minutes: (30 - last.minute % 30) % 30));
  }
}

/// Four times along the axis.
class _Axis extends StatelessWidget {
  const _Axis({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final span = end.difference(start).inMinutes;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 4; i++)
              Text(
                athensHm(start.add(Duration(minutes: (span * i / 3).round()))),
                style: TextStyle(color: r.text2, fontSize: 16),
              ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.car,
    required this.on,
    required this.first,
    required this.start,
    required this.end,
    required this.onTap,
  });

  final CarOption car;
  final bool on;
  final bool first;
  final DateTime start;
  final DateTime end;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final price = car.maxPriceEur;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: car.fits ? r.bg : r.fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: on ? r.blue : r.line, width: on ? 2.5 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(athensHm(car.departAt),
                        style: const TextStyle(
                            fontFamily: Road.condensed,
                            fontSize: 30,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(first ? 'φτάνει πρώτο' : '',
                          style: TextStyle(color: r.text2, fontSize: 15)),
                    ),
                    Text(price == null ? 'Δωρεάν' : 'έως ${euro(price)}',
                        style: const TextStyle(
                            fontFamily: Road.condensed,
                            fontSize: 26,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 4),
                LayoutBuilder(builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final span = end.difference(start).inSeconds;
                  double at(DateTime t) =>
                      (t.difference(start).inSeconds / span).clamp(0.0, 1.0) * width;
                  final from = at(car.departAt);
                  final to = at(car.arriveAt);
                  return ExcludeSemantics(
                    child: SizedBox(
                      height: 30,
                      child: Stack(
                        children: [
                          Positioned(left: 0, right: 0, top: 20, child: _Bar(color: r.line)),
                          Positioned(
                              left: from,
                              width: (to - from).clamp(4, width),
                              top: 20,
                              child: _Bar(color: car.fits ? r.blue : r.text2)),
                          Positioned(
                              left: (to - 38).clamp(0, width - 38),
                              top: 0,
                              child: CarSide(width: 38, color: car.fits ? '#dc4238' : '#7a889d')),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 6),
                Text('Φεύγει ${athensHm(car.departAt)}, φτάνει ${athensHm(car.arriveAt)}',
                    style: TextStyle(color: r.text2, fontSize: 15)),
                Text(
                  car.fits
                      ? '${_ratingLine(car)}Χωράνε όλα'
                      : 'Δεν χωράει η βαλίτσα',
                  style: TextStyle(
                    fontSize: 15,
                    color: car.fits ? r.text2 : r.bad,
                    fontWeight: car.fits ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        height: 6,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      );
}
