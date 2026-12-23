import 'package:flutter/material.dart' hide Ink;

import '../core/format.dart';
import '../core/geo.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'driver_setup_screen.dart';
import 'glyphs.dart';
import 'journey_fields.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'messages.dart';
import 'theme.dart';
import 'trip_ticket.dart';

/// Offer seats: two places, the road to pick, and when.
class PublishScreen extends StatefulWidget {
  const PublishScreen({
    super.key,
    required this.api,
    this.mapBuilder = carpoolMap,
    this.today,
    this.initialOrigin,
    this.initialDestination,
    this.editingRouteId,
    this.initialSeats,
    this.initialWeekdays,
    this.initialOneoffDate,
    this.initialDepartEarliest,
    this.initialDepartLatest,
    this.initialVia,
    this.onPublished,
  });

  final Api api;
  final MapBuilder mapBuilder;
  final DateTime? today;
  final Place? initialOrigin;
  final Place? initialDestination;
  final String? editingRouteId;
  final int? initialSeats;
  final List<int>? initialWeekdays;
  final String? initialOneoffDate;
  final String? initialDepartEarliest;
  final String? initialDepartLatest;
  final LatLon? initialVia;
  final void Function(PublishResult)? onPublished;

  @override
  State<PublishScreen> createState() => _PublishScreenState();
}

class _PublishScreenState extends State<PublishScreen> {
  Place? _origin;
  Place? _destination;
  List<RouteOption> _routes = const [];
  int _selected = 0;
  bool _routeChosen = false;
  bool _previewing = false;

  bool _weekly = false;
  late DateTime _today;
  late DateTime _oneoffDate;
  final Set<int> _weekdays = {DateTime.now().weekday};

  TimeOfDay _from = const TimeOfDay(hour: 7, minute: 30);
  TimeOfDay _to = const TimeOfDay(hour: 7, minute: 45);
  int _seats = 3;
  bool _busy = false;
  String? _errorMessage;

  /// The driver's cars: null until read, or when they could not be read.
  List<Vehicle>? _vehicles;

  @override
  void initState() {
    super.initState();
    _origin = widget.initialOrigin;
    _destination = widget.initialDestination;
    final today = widget.today ?? DateTime.now();
    _today = DateTime(today.year, today.month, today.day);
    final parsedDate = widget.initialOneoffDate == null
        ? null
        : DateTime.tryParse(widget.initialOneoffDate!);
    _oneoffDate = parsedDate == null
        ? DateTime(today.year, today.month, today.day + 1)
        : DateTime(parsedDate.year, parsedDate.month, parsedDate.day);
    if (widget.initialWeekdays != null && widget.initialWeekdays!.isNotEmpty) {
      _weekly = true;
      _weekdays
        ..clear()
        ..addAll(widget.initialWeekdays!);
    }
    _seats = widget.initialSeats ?? _seats;
    _from = _parseTime(widget.initialDepartEarliest, _from);
    _to = _parseTime(widget.initialDepartLatest, _to);
    if (_origin != null && _destination != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _preview());
    }
    _loadVehicles();
  }

  TimeOfDay _parseTime(String? value, TimeOfDay fallback) {
    if (value == null) return fallback;
    final parts = value.split(':');
    if (parts.length != 2) return fallback;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return fallback;
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> _loadVehicles() async {
    try {
      final vehicles = await widget.api.vehicles();
      if (!mounted) return;
      setState(() => _vehicles = vehicles);
    } catch (_) {
      // Unknown, not empty: the row stays away rather than asking for a car
      // the driver may already have.
    }
  }

  /// The car this trip goes in: the default one, else the first.
  Vehicle? get _car {
    final vehicles = _vehicles;
    if (vehicles == null || vehicles.isEmpty) return null;
    return vehicles.firstWhere(
      (v) => v.isDefault,
      orElse: () => vehicles.first,
    );
  }

  /// The car form, the first time or to change the car.
  Future<void> _editCar() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => DriverSetupScreen(api: widget.api),
      ),
    );
    if (mounted) await _loadVehicles();
  }

  /// Which preview is current. An answer for ends the driver has since
  /// changed would show, and publish, a road between the old ends.
  int _previewGeneration = 0;

  Future<void> _preview() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final generation = ++_previewGeneration;
    setState(() {
      _previewing = true;
      _routes = const [];
      _selected = 0;
      _routeChosen = false;
    });
    try {
      final routes = await widget.api.routePreview(
        origin.point,
        destination.point,
      );
      if (!mounted || generation != _previewGeneration) return;
      var selected = 0;
      final initialVia = widget.initialVia;
      if (widget.editingRouteId != null && initialVia != null) {
        final match = routes.indexWhere(
          (route) =>
              route.via != null &&
              (route.via!.lat - initialVia.lat).abs() < 1e-4 &&
              (route.via!.lon - initialVia.lon).abs() < 1e-4,
        );
        if (match >= 0) selected = match;
      }
      setState(() {
        _routes = routes;
        _selected = selected;
        _previewing = false;
      });
    } on ApiException catch (e) {
      if (!mounted || generation != _previewGeneration) return;
      setState(() => _previewing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(e))));
    } catch (_) {
      if (!mounted || generation != _previewGeneration) return;
      setState(() => _previewing = false);
    }
  }

  MapSpec _spec() {
    final lines = <MapLine>[];
    final pins = <MapPin>[];
    for (var i = 0; i < _routes.length; i++) {
      final route = _routes[i];
      if (route.line.length < 2) continue;
      lines.add(
        MapLine(
          route.line,
          i == _selected ? LineStyle.route : LineStyle.alternative,
        ),
      );
    }
    if (_origin != null) pins.add(MapPin(_origin!.point, PinKind.origin));
    if (_destination != null) {
      pins.add(MapPin(_destination!.point, PinKind.destination));
    }
    return MapSpec(lines: lines, pins: pins);
  }

  Future<void> _placesChanged(Place? origin, Place? destination) async {
    final changed = origin != _origin || destination != _destination;
    setState(() {
      _origin = origin;
      _destination = destination;
    });
    if (changed && _origin != null && _destination != null) await _preview();
  }

  String get _oneoffText {
    final date = _oneoffDate;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _hm(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  Future<void> _publish() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null || _busy) {
      if (origin == null || destination == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Διάλεξε αφετηρία και προορισμό')),
        );
      }
      return;
    }
    final selected = _routes.isEmpty ? null : _routes[_selected];
    final draft = RouteDraft(
      origin: origin,
      destination: destination,
      via: selected?.via,
      clearVia:
          widget.editingRouteId != null &&
          _routeChosen &&
          selected?.via == null,
      seats: _seats,
      oneoffDate: _weekly ? null : _oneoffText,
      weekdays: _weekly ? (_weekdays.toList()..sort()) : null,
      departEarliest: _hm(_from),
      departLatest: _hm(_to),
    );

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final result = widget.editingRouteId == null
          ? await widget.api.publishRoute(draft)
          : await widget.api.updateRoute(widget.editingRouteId!, draft);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.editingRouteId == null
                ? 'Δημοσιεύτηκε'
                : 'Η διαδρομή ενημερώθηκε',
          ),
        ),
      );
      widget.onPublished?.call(result);
      if (widget.editingRouteId != null && mounted) {
        Navigator.of(context).maybePop();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'no_driver_profile' || e.code == 'no_vehicle') {
        await _askForCar();
      } else if (e.code == 'route_via_changed') {
        setState(
          () => _errorMessage = 'Δεν αλλάζει ο δρόμος: υπάρχουν ήδη κρατήσεις ή εκκρεμή αιτήματα για μελλοντικά δρομολόγια.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Δεν αλλάζει ο δρόμος: υπάρχουν ήδη κρατήσεις ή εκκρεμή αιτήματα για μελλοντικά δρομολόγια.',
            ),
          ),
        );
      } else {
        setState(() => _errorMessage = failureText(e));
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      setState(() => _errorMessage = 'Κάτι πήγε στραβά');
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Κάτι πήγε στραβά')));
    }
  }

  Future<void> _askForCar() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Πρόσθεσε πρώτα το αυτοκίνητό σου'),
        content: const Text(
          'Χρειάζεται μάρκα, χρώμα και πινακίδα για να προσφέρεις θέσεις.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Όχι τώρα'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Πάμε'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await _editCar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: widget.mapBuilder(context, _spec())),
          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: Ink.ink),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ),
              ),
            ),
          ),
          DraggableScrollableSheet(
            initialChildSize: 0.55,
            minChildSize: 0.3,
            maxChildSize: 0.9,
            builder: (context, controller) => Container(
              decoration: const BoxDecoration(
                color: Ink.cream,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(Ink.radiusTile),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 16,
                    offset: Offset(0, -2),
                  ),
                ],
              ),
              child: ListView(
                controller: controller,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Ink.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text(
                    widget.editingRouteId == null
                        ? 'Έχω θέση'
                        : 'Αλλαγή διαδρομής',
                    style: const TextStyle(
                      color: Ink.ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  JourneyFields(
                    api: widget.api,
                    from: _origin,
                    to: _destination,
                    onPlacesChanged: _placesChanged,
                    today: _today,
                    lastDay: DateTime(
                      _today.year + 1,
                      _today.month,
                      _today.day,
                    ),
                    day: _oneoffDate,
                    onDayChanged: (day) => setState(() => _oneoffDate = day),
                    windowStart: _from,
                    windowEnd: _to,
                    onWindowChanged: (from, to) => setState(() {
                      _from = from;
                      _to = to;
                    }),
                    seats: _seats,
                    maxSeats: 8,
                    onSeatsChanged: (seats) => setState(() => _seats = seats),
                    betweenPlacesAndDay: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._routeRows(),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(
                              value: false,
                              label: Text('Μία φορά'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text('Κάθε εβδομάδα'),
                            ),
                          ],
                          selected: {_weekly},
                          showSelectedIcon: false,
                          onSelectionChanged: (values) =>
                              setState(() => _weekly = values.first),
                        ),
                      ],
                    ),
                    dayOverride: _weekly ? _weekdayChips() : null,
                  ),
                  if (_vehicles != null) ...[
                    const SizedBox(height: 12),
                    _carRow(),
                  ],
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : _publish,
                    child: IconLabel(
                      icon: WheelGlyph(color: _busy ? Ink.muted : Ink.amber),
                      label: widget.editingRouteId == null
                          ? 'Πρόσφερε θέση'
                          : 'Αποθήκευση αλλαγών',
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      style: const TextStyle(color: Ink.red, height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The car row: the saved car with its plate and «Αλλαγή», or the way to
  /// add the first one.
  Widget _carRow() {
    final car = _car;
    final description = car == null
        ? null
        : [
            car.name,
            car.colour,
          ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return Material(
      color: Ink.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        side: const BorderSide(color: Ink.line),
      ),
      child: InkWell(
        onTap: _busy ? null : _editCar,
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Ink.cream,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.directions_car_outlined,
                  size: 17,
                  color: Ink.night2,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Αυτοκίνητο',
                      style: TextStyle(
                        color: Ink.muted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      description ?? 'Πρόσθεσε το αυτοκίνητό σου',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (car?.plate != null) ...[
                      const SizedBox(height: 4),
                      PlateChip(plate: car!.plate!),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                car == null ? 'Πρόσθεσε' : 'Αλλαγή',
                style: const TextStyle(
                  color: Ink.night,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _routeRows() {
    if (_previewing) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ];
    }
    if (_routes.isEmpty) {
      if (_origin != null && _destination != null) {
        return [
          InkWell(
            onTap: _preview,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Δεν βρέθηκαν δρόμοι. Ξανά;',
                style: TextStyle(color: Ink.muted),
              ),
            ),
          ),
        ];
      }
      return const [];
    }
    return [
      for (var i = 0; i < _routes.length; i++)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: _routeRow(i)),
    ];
  }

  Widget _routeRow(int index) {
    final route = _routes[index];
    final selected = index == _selected;
    return InkWell(
      onTap: () => setState(() {
        _selected = index;
        _routeChosen = true;
      }),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? Ink.accent : Ink.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${route.minutes}$prime · ${kmText(route.km)}',
                    style: const TextStyle(
                      color: Ink.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    index == 0 ? 'Ο συντομότερος' : 'Εναλλακτική $index',
                    style: const TextStyle(color: Ink.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check, color: Ink.accent, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _weekdayChips() {
    const names = ['Δ', 'Τ', 'Τ', 'Π', 'Π', 'Σ', 'Κ'];
    return Wrap(
      spacing: 6,
      children: [
        for (var day = 1; day <= 7; day++)
          FilterChip(
            label: Text(names[day - 1]),
            selected: _weekdays.contains(day),
            onSelected: (on) => setState(() {
              if (on) {
                _weekdays.add(day);
              } else {
                _weekdays.remove(day);
              }
            }),
          ),
      ],
    );
  }
}
