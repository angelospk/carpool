import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'next_day.dart';

/// How many days ahead are looked at for a car.
const int _daysAhead = 6;

const String _emptyRoad =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 350 210">'
    '<rect width="350" height="210" fill="#cfe0f5"/>'
    '<path d="M0 128q90-34 180-12t170-14v108H0z" fill="#8fa5c6"/>'
    '<path d="M168 120h14l110 90H58z" fill="#25344f"/>'
    '<path d="M175 128v10M175 150v16M175 180v24" stroke="#fff" stroke-width="5"/>'
    '<path d="M262 90v74" stroke="#8a97ab" stroke-width="7"/></svg>';

/// «Δεν πάει κανείς»: an empty road, the nearest day that has a car, and the
/// ways on.
class NoneScreen extends StatefulWidget {
  const NoneScreen({
    super.key,
    required this.api,
    required this.journey,
    required this.onTellMe,
    required this.onAskGroups,
    required this.onDay,
    this.budgetRow,
    this.busy = false,
    this.error,
  });

  final Api api;
  final JourneyQuery journey;

  /// Asks for the seat: the person hears when a car shows up.
  final VoidCallback onTellMe;

  /// The same, then «Ποιοι να το μάθουν;».
  final VoidCallback onAskGroups;
  final ValueChanged<JourneyQuery> onDay;
  final Widget? budgetRow;
  final bool busy;
  final String? error;

  @override
  State<NoneScreen> createState() => _NoneScreenState();
}

class _NoneScreenState extends State<NoneScreen> {
  ({JourneyQuery journey, int cars})? _nearest;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    for (var day = 1; day <= _daysAhead; day++) {
      final journey = daysLater(widget.journey, day);
      try {
        final found = await widget.api.options(journey);
        if (!mounted) return;
        if (found.cars.isNotEmpty) {
          setState(() => _nearest = (journey: journey, cars: found.cars.length));
          return;
        }
      } catch (_) {
        return; // The screen stands without the row.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final start = widget.journey.windowStart;
    final to = widget.journey.destination.name;
    final day = relativeDay(start)?.toLowerCase() ?? athensDay(start);
    final nearest = _nearest;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            children: [
              RoadHead('Κανείς για $to $day'),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 350 / 210,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ExcludeSemantics(child: SvgPicture.string(_emptyRoad, fit: BoxFit.fill)),
                      ),
                      Positioned(
                        right: 16,
                        top: 24,
                        width: 160,
                        child: RoadSign(place: to),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.budgetRow != null) widget.budgetRow!,
              if (nearest != null)
                RoadRow(
                  icon: 'Calendar',
                  title:
                      '${fullWeekdays[athensOf(nearest.journey.windowStart).weekday - 1]}, '
                      '${nearest.cars == 1 ? '1 διαδρομή' : '${nearest.cars} διαδρομές'}',
                  sub: 'Η πιο κοντινή μέρα',
                  onTap: widget.busy ? null : () => widget.onDay(nearest.journey),
                ),
              RoadRow(
                icon: 'Users',
                title: 'Ρώτα τις ομάδες σου',
                onTap: widget.busy ? null : widget.onAskGroups,
              ),
              if (widget.error != null) Text(widget.error!, style: TextStyle(color: r.bad)),
            ],
          ),
        ),
        RoadFooter(children: [
          RoadButton('Πες μου όταν βγει', busy: widget.busy, onPressed: widget.onTellMe),
        ]),
      ],
    );
  }
}
