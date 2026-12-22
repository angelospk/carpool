import 'package:flutter/material.dart' hide Ink;

import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'messages.dart';
import 'publish_screen.dart';
import 'theme.dart';

/// The weekday names the list uses, ISO 1 = Monday.
const List<String> _dayNames = [
  'Δευ',
  'Τρί',
  'Τετ',
  'Πέμ',
  'Παρ',
  'Σάβ',
  'Κυρ',
];

/// The routes the caller published, each with the nudge switch and the way to
/// retire it.
class MyRoutesScreen extends StatefulWidget {
  const MyRoutesScreen({super.key, required this.api});

  final Api api;

  @override
  State<MyRoutesScreen> createState() => _MyRoutesScreenState();
}

class _MyRoutesScreenState extends State<MyRoutesScreen> {
  List<MyRoute> _routes = const [];
  final Set<String> _nudging = {};
  bool _loading = true;
  String? _error;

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
      final routes = await widget.api.myRoutes();
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = failureText(error);
        _loading = false;
      });
    }
  }

  Future<void> _setNudge(MyRoute route, bool on) async {
    final index = _routes.indexWhere((r) => r.id == route.id);
    if (index < 0 || _nudging.contains(route.id)) return;
    final before = route.nudgeWhenLeaving;
    setState(() {
      _nudging.add(route.id);
      _routes = [
        for (final r in _routes) r.id == route.id ? r.withNudge(on) : r,
      ];
    });
    try {
      await widget.api.setNudge(route.id, on);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _routes = [
          for (final r in _routes) r.id == route.id ? r.withNudge(before) : r,
        ];
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    } finally {
      if (mounted) setState(() => _nudging.remove(route.id));
    }
  }

  Future<void> _retire(MyRoute route) async {
    final kept = route.keptTrips;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Απόσυρση διαδρομής;'),
        content: Text(
          kept > 0
              ? 'Η διαδρομή δεν θα προσφέρεται πια και τα άδεια δρομολόγιά της '
                    'ακυρώνονται. Μένουν $kept με επιβάτες: ακύρωσέ τα από το '
                    'καθένα αν χρειάζεται, για να ειδοποιηθούν.'
              : 'Η διαδρομή δεν θα προσφέρεται πια και τα προγραμματισμένα '
                    'δρομολόγιά της ακυρώνονται.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Απόσυρση'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.retireRoute(route.id);
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    }
  }

  Future<void> _edit(MyRoute route) async {
    final origin = Place(
      id: 'route-${route.id}-origin',
      name: route.originLabel,
      area: '',
      lat: route.origin.lat,
      lon: route.origin.lon,
      kind: 'place',
    );
    final destination = Place(
      id: 'route-${route.id}-destination',
      name: route.destinationLabel,
      area: '',
      lat: route.destination.lat,
      lon: route.destination.lon,
      kind: 'place',
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PublishScreen(
          api: widget.api,
          initialOrigin: origin,
          initialDestination: destination,
          editingRouteId: route.id,
          initialSeats: route.seats,
          initialWeekdays: route.weekdays,
          initialOneoffDate: route.oneoffDate,
          initialDepartEarliest: route.departEarliest,
          initialDepartLatest: route.departLatest,
          onPublished: (_) => _load(),
        ),
      ),
    );
    if (mounted) await _load();
  }

  String _when(MyRoute route) {
    final days = [
      for (final day in route.weekdays)
        if (day >= 1 && day <= 7) _dayNames[day - 1],
    ];
    if (days.isNotEmpty) return days.join(', ');
    final date = route.oneoffDate;
    if (date != null) {
      final parts = date.split('-');
      if (parts.length == 3) {
        final year = int.tryParse(parts[0]);
        final month = int.tryParse(parts[1]);
        final day = int.tryParse(parts[2]);
        if (year != null && month != null && day != null) {
          final when = DateTime.utc(year, month, day);
          return '${_dayNames[when.weekday - 1]} $day/$month';
        }
      }
      return date;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Οι προσφορές μου')),
      body: SafeArea(
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Φόρτωση…'),
              )
            : _error != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Δοκίμασε ξανά'),
                    ),
                  ],
                ),
              )
            : _routes.isEmpty
            ? const Padding(
                padding: EdgeInsets.fromLTRB(24, 32, 24, 24),
                child: Text(
                  'Δεν έχεις δημοσιεύσει διαδρομές',
                  textAlign: TextAlign.center,
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [for (final route in _routes) _card(theme, route)],
              ),
      ),
    );
  }

  Widget _card(ThemeData theme, MyRoute route) {
    final when = _when(route);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${route.originLabel} → ${route.destinationLabel}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${route.departEarliest}–${route.departLatest}',
                  style: monoStyle(size: 15, color: Ink.night),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (route.weekdays.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final day in route.weekdays)
                    if (day >= 1 && day <= 7) _weekdayChip(_dayNames[day - 1]),
                ],
              )
            else if (when.isNotEmpty)
              _weekdayChip(when),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SeatGlyph(filled: route.seats > 0, size: 23),
                    const SizedBox(width: 7),
                    Text(
                      '${route.seats} θέσεις',
                      style: const TextStyle(color: Ink.muted, fontSize: 13),
                    ),
                  ],
                ),
                Text(
                  '${kmTextNumber(route.routeKm)} χλμ',
                  style: const TextStyle(color: Ink.muted, fontSize: 13),
                ),
              ],
            ),
            if (route.upcomingTrips > 0) ...[
              const SizedBox(height: 10),
              _infoLine(
                route.upcomingTrips == 1
                    ? '${route.upcomingTrips} προγραμματισμένο δρομολόγιο'
                    : '${route.upcomingTrips} προγραμματισμένα δρομολόγια',
                Ink.night,
              ),
            ],
            if (route.linkOpens > 0) ...[
              const SizedBox(height: 5),
              _infoLine(
                route.linkOpens == 1
                    ? 'Ο σύνδεσμος άνοιξε ${route.linkOpens} φορά'
                    : 'Ο σύνδεσμος άνοιξε ${route.linkOpens} φορές',
                Ink.muted,
              ),
            ],
            const Divider(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Πες μου όταν κάποιος στον δρόμο μου περιμένει',
                        style: TextStyle(fontSize: 13.5),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Λίγο πριν φύγεις, αν έχεις ελεύθερη θέση.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: route.nudgeWhenLeaving,
                  onChanged: _nudging.contains(route.id)
                      ? null
                      : (on) => _setNudge(route, on),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => _edit(route),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Επεξεργασία'),
                  ),
                  TextButton.icon(
                    onPressed: () => _retire(route),
                    icon: const Icon(Icons.archive_outlined, size: 18),
                    label: const Text('Απόσυρση'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _weekdayChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Ink.amberSoft,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Ink.amberInk,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _infoLine(String label, Color color) => Text(
    label,
    style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600),
  );
}
