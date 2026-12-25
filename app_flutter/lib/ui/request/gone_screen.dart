import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../messages.dart';
import '../options_screen.dart' show euro;
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'lost_screen.dart';

/// «Πρόλαβε άλλος τη θέση»: the car filled just before the request arrived, and
/// this is the one right after it. Pops the id of a request made here.
class GoneScreen extends StatefulWidget {
  const GoneScreen({super.key, required this.api, required this.journey, required this.gone});

  final Api api;
  final JourneyQuery journey;
  final CarOption gone;

  @override
  State<GoneScreen> createState() => _GoneScreenState();
}

class _GoneScreenState extends State<GoneScreen> {
  late CarOption _gone = widget.gone;
  final Set<String> _full = {};
  CarOption? _next;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _full.add(_gone.occurrenceId);
    _load();
  }

  Future<void> _load() async {
    try {
      final found = await widget.api.options(widget.journey);
      final after = found.cars
          .where((c) =>
              c.fits && !_full.contains(c.occurrenceId) && !c.departAt.isBefore(_gone.departAt))
          .toList()
        ..sort((a, b) => a.departAt.compareTo(b.departAt));
      if (mounted) setState(() => _next = after.firstOrNull);
    } catch (_) {
      // «Δες όλες» reads them again.
    }
  }

  Future<void> _ask(CarOption car) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result =
          await widget.api.createRequest(widget.journey, preferOccurrenceId: car.occurrenceId);
      if (mounted) Navigator.of(context).pop(result.requestId);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'no_seats') {
        _full.add(car.occurrenceId);
        setState(() {
          _gone = car;
          _next = null;
          _busy = false;
        });
        await _load();
        return;
      }
      setState(() {
        _busy = false;
        _error = answerWasLost(error) ? 'Δεν απάντησε ο server.' : failureText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final next = _next;
    final price = next?.maxPriceEur;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  const RoadHead('Πρόλαβε άλλος τη θέση'),
                  const SizedBox(height: 4),
                  const Text('Η θέση δόθηκε λίγο πριν φτάσει το αίτημά σου.',
                      style: TextStyle(fontSize: 19, height: 1.35)),
                  const SizedBox(height: 28),
                  const _Seats(),
                  if (next != null) ...[
                    const SizedBox(height: 20),
                    const Text('Η αμέσως επόμενη',
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        border: Border.all(color: r.blue, width: 2.5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            children: [
                              Text(athensHm(next.departAt),
                                  style: const TextStyle(
                                      fontFamily: Road.condensed,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w700)),
                              Text(price == null ? 'Δωρεάν' : 'έως ${euro(price)}',
                                  style: const TextStyle(
                                      fontFamily: Road.condensed,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('Φτάνει ${athensHm(next.arriveAt)}. Χωράνε όλα',
                              style: TextStyle(color: r.text2, fontSize: 15)),
                        ],
                      ),
                    ),
                  ],
                  if (_error != null) Text(_error!, style: TextStyle(color: r.bad)),
                ],
              ),
            ),
            RoadFooter(children: [
              if (next != null) ...[
                RoadButton('Ζήτησε θέση στις ${athensHm(next.departAt)}',
                    busy: _busy, onPressed: () => _ask(next)),
                const SizedBox(height: 8),
              ],
              RoadButton(
                'Δες όλες',
                kind: next == null ? RoadButtonKind.primary : RoadButtonKind.quiet,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Four seats filling one by one.
class _Seats extends StatelessWidget {
  const _Seats();

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 4 : 0, end: 4),
        duration: still ? Duration.zero : const Duration(milliseconds: 900),
        builder: (context, filled, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var i = 0; i < 4; i++)
              Opacity(
                opacity: (filled - i).clamp(0.0, 1.0),
                child: Column(
                  children: [
                    _block(36, 28, 10, i == 0 ? r.text2 : r.link),
                    const SizedBox(height: 6),
                    _block(56, 70, 14, i == 0 ? r.text2 : r.link),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _block(double w, double h, double radius, Color color) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
      );
}
