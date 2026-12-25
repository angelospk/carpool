import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// «Ναι, αλλά…»: everything is agreed but the place, which the driver picks
/// from the stops of the passenger's town. Pops true once proposed.
class DealScreen extends StatefulWidget {
  const DealScreen({super.key, required this.api, required this.ask});

  final Api api;
  final PendingAsk ask;

  @override
  State<DealScreen> createState() => _DealScreenState();
}

/// Furthest a passenger is asked to walk (asks.MaxProposalWalkM).
const double _furthestM = 3000;

double _metres(double lat1, double lon1, double lat2, double lon2) {
  const degree = 111320.0;
  final x = (lon2 - lon1) * math.cos((lat1 + lat2) * math.pi / 360);
  final y = lat2 - lat1;
  return math.sqrt(x * x + y * y) * degree;
}

/// Minutes on foot, at 80 metres a minute.
int walkMinutes(num metres) => (metres / 80).ceil();

class _DealScreenState extends State<DealScreen> {
  List<(MeetingSpot, double)>? _spots;
  int _picked = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final lat = widget.ask.pickupLat, lon = widget.ask.pickupLon;
    var found = <(MeetingSpot, double)>[];
    String? error;
    if (lat != null && lon != null) {
      try {
        final spots = await widget.api.meetingSpotsNear(lon: lon, lat: lat);
        found = [
          for (final s in spots)
            if (_metres(lat, lon, s.lat, s.lon) <= _furthestM) (s, _metres(lat, lon, s.lat, s.lon)),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
      } on ApiException catch (e) {
        if (e.code != 'not_found') error = failureText(e);
      } catch (e) {
        error = failureText(e);
      }
    }
    if (mounted) {
      setState(() {
        _spots = found.take(3).toList();
        _error = error;
      });
    }
  }

  Future<void> _propose() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.proposePoint(widget.ask.id, _spots![_picked].$1);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failureText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final ask = widget.ask;
    final spots = _spots;
    final time = ask.pickupAt ?? ask.departEarliest;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                children: [
                  const RoadHead('Μένει το σημείο'),
                  const SizedBox(height: 12),
                  RoadRow(icon: 'Clock', title: 'Ώρα', trailing: Text(athensHm(time))),
                  RoadRow(icon: 'Coins', title: 'Συνεισφορά', trailing: Text('Έως ${eur(ask.priceEur)}')),
                  const SizedBox(height: 16),
                  const Text('Πού συναντιέστε;',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (spots == null)
                    const Center(child: CircularProgressIndicator())
                  else if (spots.isEmpty && _error == null)
                    Text('Δεν ξέρουμε άλλο σημείο εκεί κοντά.',
                        style: TextStyle(color: r.text2, fontSize: 16))
                  else
                    for (var i = 0; i < spots.length; i++)
                      RoadRow(
                        title: spots[i].$1.name,
                        sub: 'Περπάτημα ${walkMinutes(spots[i].$2)}′',
                        onTap: () => setState(() => _picked = i),
                        chevron: false,
                        trailing: Icon(
                          i == _picked ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: i == _picked ? r.blue : r.text2,
                        ),
                      ),
                  if (_error != null) Text(_error!, style: TextStyle(color: r.bad)),
                ],
              ),
            ),
            if (spots != null && spots.isNotEmpty)
              RoadFooter(children: [
                RoadButton('Πρότεινέ το', onPressed: _propose, busy: _busy),
              ]),
          ],
        ),
      ),
    );
  }
}
