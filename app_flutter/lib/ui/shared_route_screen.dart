import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'search_screen.dart';

/// A public route link. It shows the same facts as the server's share page and
/// resolves the two labels through the public place search before opening a
/// request form.
class SharedRouteScreen extends StatefulWidget {
  const SharedRouteScreen({super.key, required this.api, required this.token});

  final Api api;
  final String token;

  @override
  State<SharedRouteScreen> createState() => _SharedRouteScreenState();
}

class _SharedRouteScreenState extends State<SharedRouteScreen> {
  SharedRoute? _route;
  ApiException? _error;
  bool _loading = true;
  bool _searching = false;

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
      final route = await widget.api.sharedRoute(widget.token);
      if (!mounted) return;
      setState(() {
        _route = route;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = const ApiException(500, 'internal', '');
        _loading = false;
      });
    }
  }

  /// «κάθε καθημερινή», «κάθε Δευ · Τετ», or the one day.
  String _schedule(SharedRoute route) {
    if (route.kind == 'oneoff') {
      final date = DateTime.tryParse('${route.oneoffDate}T12:00:00Z');
      return date == null ? 'μία φορά' : athensDay(date);
    }
    final days = route.weekdays.toSet();
    if (days.length == 5 && days.containsAll([1, 2, 3, 4, 5])) return 'κάθε καθημερινή';
    if (days.length == 7) return 'κάθε μέρα';
    return 'κάθε ${[for (final d in route.weekdays) if (d >= 1 && d <= 7) _weekdays[d - 1]].join(' · ')}';
  }

  Future<Place?> _find(String label) async {
    final places = await widget.api.places(label);
    final exact = places
        .where((place) => place.name.toLowerCase() == label.toLowerCase())
        .toList();
    return exact.length == 1 ? exact.single : null;
  }

  Future<void> _requestSeat(SharedRoute route) async {
    if (_searching) return;
    setState(() => _searching = true);
    try {
      final places = await Future.wait([
        _find(route.originLabel),
        _find(route.destinationLabel),
      ]);
      if (!mounted) return;
      final origin = places[0];
      final destination = places[1];
      if (origin == null || destination == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Διάλεξε αφετηρία και προορισμό στην αναζήτηση'),
          ),
        );
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SearchScreen(
            api: widget.api,
            initialOrigin: origin,
            initialDestination: destination,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Κάτι πήγε στραβά')));
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final route = _route;
    final error = _error;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                children: [
                  const Align(alignment: Alignment.centerLeft, child: BackButton()),
                  if (_loading) const Center(child: CircularProgressIndicator()),
                  if (!_loading && error != null) ...[
                    Text(
                      error.code == 'route_retired'
                          ? 'Αυτή η διαδρομή δεν προσφέρεται πια.'
                          : error.code == 'not_found'
                              ? 'Αυτός ο σύνδεσμος δεν οδηγεί σε κάποια διαδρομή.'
                              : 'Η διαδρομή δεν φόρτωσε.',
                      style: const TextStyle(fontSize: 19),
                    ),
                    if (error.code != 'route_retired' && error.code != 'not_found') ...[
                      const SizedBox(height: 12),
                      RoadButton('Δοκίμασε ξανά', kind: RoadButtonKind.quiet, onPressed: _load),
                    ],
                  ],
                  if (route != null) ..._facts(r, route),
                ],
              ),
            ),
            if (route != null)
              RoadFooter(children: [
                RoadButton('Ζήτησε θέση', busy: _searching, onPressed: () => _requestSeat(route)),
              ]),
          ],
        ),
      ),
    );
  }

  List<Widget> _facts(Road r, SharedRoute route) => [
        RoadSign(
          place: route.destinationLabel,
          right: route.departEarliest,
          rightSub: route.departLatest == route.departEarliest ? null : 'έως ${route.departLatest}',
          flat: true,
        ),
        const SizedBox(height: 12),
        const _Road(),
        const SizedBox(height: 20),
        Text(
          'Από ${route.originLabel}, ${_schedule(route)}',
          style: const TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w700),
        ),
        if (route.kind != 'oneoff') ...[
          const SizedBox(height: 16),
          Row(
            children: [
              for (var d = 1; d <= 7; d++) ...[
                if (d > 1) const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    selected: route.weekdays.contains(d),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: route.weekdays.contains(d) ? r.fill : null,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _weekdays[d - 1],
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: route.weekdays.contains(d) ? r.link : r.text2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 12),
        RoadRow(icon: 'Users', title: route.seats == 1 ? '1 θέση' : '${route.seats} θέσεις'),
        if (route.forGroup)
          const RoadRow(icon: 'Lock', title: 'Προσφέρεται μόνο στα μέλη μιας ομάδας.'),
        const RoadRow(icon: 'Coins', title: 'Ο οδηγός μοιράζεται τα έξοδα, δεν πουλάει διαδρομή.'),
      ];
}

const List<String> _weekdays = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];

/// The road from one end to the other, drawn once. A picture, not a map: the
/// link says no coordinates.
class _Road extends StatelessWidget {
  const _Road();

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: Container(
        height: 160,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: r.fill, borderRadius: BorderRadius.circular(16)),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 1100),
          curve: const Cubic(.2, .8, .2, 1),
          builder: (context, drawn, _) =>
              CustomPaint(size: Size.infinite, painter: _RoadPainter(drawn, r.blue, r.ink, r.bg)),
        ),
      ),
    );
  }
}

class _RoadPainter extends CustomPainter {
  const _RoadPainter(this.drawn, this.road, this.ink, this.paper);

  final double drawn;
  final Color road;
  final Color ink;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final from = Offset(size.width * .1, size.height * .78);
    final to = Offset(size.width * .9, size.height * .22);
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(size.width * .35, size.height * .65, size.width * .3, size.height * .45,
          size.width * .55, size.height * .5)
      ..cubicTo(size.width * .75, size.height * .55, size.width * .75, size.height * .25, to.dx, to.dy);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = road;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * drawn), line);
    }
    for (final (at, fill) in [(from, paper), (to, ink)]) {
      canvas.drawCircle(at, 9, Paint()..color = ink);
      canvas.drawCircle(at, 5, Paint()..color = fill);
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.drawn != drawn || old.road != road;
}
