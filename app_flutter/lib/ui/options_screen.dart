import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'circle/notify_screen.dart';
import 'circle/onion.dart';
import 'messages.dart';
import 'money/budget_screen.dart';
import 'request/gone_screen.dart';
import 'request/lost_screen.dart';
import 'request/none_screen.dart';
import 'request_screen.dart';
import 'road/drawings.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import '../data/voice_commands.dart';
import 'voice/voice_bar.dart';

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
  Wider? _wider;

  /// The search as it stands: opening one more circle changes it, for this
  /// search only.
  late JourneyQuery _journey = widget.journey;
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
      final found = await widget.api.options(_journey);
      if (mounted) {
        setState(() {
          _cars = found.cars;
          _wider = found.wider;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _error = failureText(error);
        });
      }
    }
  }

  Future<void> _pickBudget() async {
    final picked = await Navigator.of(context).push<({double? budget})>(MaterialPageRoute(
      builder: (_) =>
          BudgetScreen(api: widget.api, budget: _journey.budget, journey: _journey),
    ));
    if (picked == null || !mounted) return;
    _journey = _journey.withBudget(picked.budget);
    setState(() {
      _cars = null;
      _picked = 0;
    });
    await _load();
  }

  Future<void> _widen(Wider wider) {
    final now = _journey.visibility;
    _journey = _journey.copyWith(
      visibility: RideVisibility(
        layer: wider.layer,
        verifiedOnly: wider.verifiedOnly,
        womenOnly: now.womenOnly,
        alliesOnly: now.alliesOnly,
      ),
    );
    setState(() => _cars = null);
    return _load();
  }

  Future<void> _ask(CarOption? car, {bool tellOwn = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // A car that cannot take the luggage is asked without it.
    final journey = car != null && !car.fits
        ? _journey.copyWith(
            things: Things(
              pet: _journey.things.pet,
              wheelchair: _journey.things.wheelchair,
            ),
          )
        : _journey;
    try {
      final result = await widget.api
          .createRequest(journey, preferOccurrenceId: car?.occurrenceId);
      await _sent(result.requestId, tellOwn: tellOwn);
    } catch (error) {
      if (!mounted) return;
      var failure = error;
      if (answerWasLost(error)) {
        final back = await Navigator.of(context).push<Object>(MaterialPageRoute(
          builder: (_) => LostScreen(
            api: widget.api,
            journey: journey,
            preferOccurrenceId: car?.occurrenceId,
            departAt: car?.departAt,
          ),
        ));
        if (back is String) await _sent(back, tellOwn: tellOwn);
        if (back is! ApiException) return;
        failure = back;
      }
      if (!mounted) return;
      if (car != null && failure is ApiException && failure.code == 'no_seats') {
        final made = await Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => GoneScreen(api: widget.api, journey: journey, gone: car),
        ));
        if (made != null) {
          await _sent(made);
        } else if (mounted) {
          await _reload();
        }
        return;
      }
      setState(() => _error = failureText(failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The request is through: tell who should hear, then show it.
  Future<void> _sent(String requestId, {bool tellOwn = false}) async {
    if (!mounted) return;
    if (tellOwn) {
      await offerNotify(context, widget.api, 'requests/$requestId');
      if (!mounted) return;
    }
    final onRequested = widget.onRequested;
    if (onRequested != null) {
      onRequested(requestId);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => RequestScreen(api: widget.api, requestId: requestId),
      ));
    }
  }

  Future<void> _reload() {
    setState(() {
      _cars = null;
      _picked = 0;
    });
    return _load();
  }

  String get _when {
    final start = _journey.windowStart;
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
    final wider = car == null && cars != null && !_failed ? _wider : null;
    if (cars != null && cars.isEmpty && wider == null && !_failed) {
      return Scaffold(
        body: SafeArea(
          child: NoneScreen(
            key: ValueKey(_journey.windowStart),
            api: widget.api,
            journey: _journey,
            busy: _busy,
            error: _error,
            budgetRow: _journey.budget == null ? null : _budgetRow(),
            onTellMe: () => _ask(null),
            onAskGroups: () => _ask(null, tellOwn: true),
            onDay: (journey) {
              _journey = journey;
              _reload();
            },
          ),
        ),
      );
    }
    return Scaffold(
      bottomNavigationBar: wider == null
          ? null
          : voiceBar(context, widget.api, left: 'Άνοιξέ το', local: {
              VoiceKind.widen: () {
                if (!_busy) _widen(wider);
              },
            }),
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
                            if (wider == null) _budgetRow(),
                            if (wider != null)
                              ..._widening(r, wider)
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
            if (wider != null)
              RoadFooter(children: [
                RoadButton(
                  'Άνοιξέ το για τώρα',
                  onPressed: _busy ? null : () => _widen(wider),
                ),
                const SizedBox(height: 8),
                RoadButton(
                  'Μείνε στους δικούς μου',
                  kind: RoadButtonKind.quiet,
                  onPressed: () => _ask(null, tellOwn: true),
                  busy: _busy,
                ),
              ])
            else if (cars != null && !_failed)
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

  Widget _budgetRow() => RoadRow(
        key: const Key('options-budget'),
        icon: 'Coins',
        title: budgetLine(_journey.budget),
        onTap: _busy ? null : _pickBudget,
      );

  /// Nobody inside the circle, and the next one out has a car.
  List<Widget> _widening(Road r, Wider wider) => [
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: const Text('Στους δικούς σου δεν βρήκα',
              style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 16),
        Center(child: Onion(wider.layer, height: 200)),
        const SizedBox(height: 16),
        Text('Αν ανοίξεις ένα στρώμα ακόμα, υπάρχουν διαδρομές για $_when.',
            style: const TextStyle(fontSize: 19, height: 1.35)),
        const SizedBox(height: 8),
        RoadRow(
          icon: 'Users',
          title: layerNames[wider.layer - 1],
          sub: wider.verifiedOnly ? 'Μόνο με ελεγμένη ταυτότητα' : null,
        ),
        const RoadRow(
          icon: 'Clock',
          title: 'Για αυτή την αναζήτηση',
          sub: 'Μετά κλείνει μόνο του',
        ),
      ];

  /// The half hour the axis starts at: before the window and every car.
  DateTime _axisStart(List<CarOption> cars) {
    var first = _journey.windowStart;
    for (final c in cars) {
      if (c.departAt.isBefore(first)) first = c.departAt;
    }
    return first.subtract(Duration(minutes: first.minute % 30));
  }

  DateTime _axisEnd(List<CarOption> cars) {
    var last = _journey.windowEnd;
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
