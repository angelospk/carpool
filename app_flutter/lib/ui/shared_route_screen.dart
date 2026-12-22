import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'search_screen.dart';
import 'theme.dart';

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

  String _schedule(SharedRoute route) {
    if (route.kind == 'oneoff') return route.oneoffDate ?? 'Μία φορά';
    const names = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];
    final days = [
      for (final day in route.weekdays)
        if (day >= 1 && day <= 7) names[day - 1],
    ];
    if (days.length == 5 &&
        route.weekdays.toSet().containsAll([1, 2, 3, 4, 5])) {
      return 'Καθημερινές';
    }
    if (days.length == 7) return 'Κάθε μέρα';
    return days.join(' · ');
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
    final route = _route;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Διαδρομή')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (!_loading && error != null) ...[
              _messageCard(
                error.code == 'route_retired'
                    ? 'Αυτή η διαδρομή δεν προσφέρεται πια.'
                    : error.code == 'not_found'
                    ? 'Αυτός ο σύνδεσμος δεν οδηγεί σε κάποια διαδρομή.'
                    : 'Η διαδρομή δεν φόρτωσε.',
              ),
              if (error.code != 'route_retired' &&
                  error.code != 'not_found') ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _load,
                  child: const Text('Δοκίμασε ξανά'),
                ),
              ],
            ],
            if (route != null) ...[
              _routeCard(route),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _searching ? null : () => _requestSeat(route),
                style: FilledButton.styleFrom(
                  backgroundColor: Ink.amber,
                  foregroundColor: Ink.night,
                ),
                child: _searching
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const IconLabel(
                        icon: SeatGlyph(size: 20, color: Ink.night),
                        label: 'Ζήτησε θέση',
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _routeCard(SharedRoute route) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Ο οδηγός γράφει:',
            style: TextStyle(color: Ink.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.trip_origin, color: Ink.green, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  route.originLabel,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(left: 9),
            child: SizedBox(
              height: 22,
              child: VerticalDivider(color: Ink.line, thickness: 2),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.flag_rounded, color: Ink.amberIcon, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  route.destinationLabel,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          Text(
            '${_schedule(route)} · ${route.departEarliest}–${route.departLatest}',
            style: monoStyle(size: 14, color: Ink.night),
          ),
          const SizedBox(height: 8),
          Text(
            '${route.seats} ${route.seats == 1 ? 'θέση' : 'θέσεις'} προσφέρονται',
            style: const TextStyle(color: Ink.muted),
          ),
          if (route.forGroup) ...[
            const SizedBox(height: 8),
            const Text(
              'Προσφέρεται μόνο στα μέλη μιας ομάδας.',
              style: TextStyle(color: Ink.muted),
            ),
          ],
          const SizedBox(height: 14),
          const Text(
            'Ο οδηγός μοιράζεται τα έξοδα, δεν πουλάει διαδρομή.',
            style: TextStyle(color: Ink.muted, height: 1.4),
          ),
        ],
      ),
    ),
  );

  Widget _messageCard(String message) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        message,
        style: const TextStyle(color: Ink.muted, fontSize: 16),
      ),
    ),
  );
}
