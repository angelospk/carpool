import 'dart:async';

import 'package:flutter/material.dart' hide Ink;

import '../core/format.dart';
import '../core/geo.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'money/price_screen.dart';
import 'circle/notify_screen.dart';
import 'circle/onion.dart';
import 'circle/onion_screen.dart';
import 'driver_setup_screen.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'messages.dart';
import 'place_search.dart';
import 'road/place_field.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'trunk_screen.dart';

const List<String> _shortDays = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];

/// Offer seats: two places, the road to pick, when, and what fits.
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
    this.initialLuggage,
    this.keep = const {},
    this.onPublished,
  });

  final LuggageItems? initialLuggage;

  /// What an edit sends back unchanged, see [RouteDraft.keep].
  final Map<String, dynamic> keep;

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
  LuggageItems? _luggage;
  bool _seatsDown = false;
  bool _busy = false;
  String? _errorMessage;

  /// The driver's cars: null until read, or when they could not be read.
  List<Vehicle>? _vehicles;

  /// The price as picked here; the route's own when untouched.
  PriceChoice? _price;
  PriceChoice get _priceNow => _price ?? PriceChoice.fromTerms(widget.keep);

  /// What this drive costs in the driver's car; null until both are known.
  TripCost? _cost;

  Future<void> _loadCost() async {
    final origin = _origin;
    final destination = _destination;
    setState(() => _cost = null);
    if (origin == null || destination == null) return;
    try {
      final cost = await widget.api.myTripCost(origin, destination);
      if (mounted && origin == _origin && destination == _destination) {
        setState(() => _cost = cost);
      }
    } catch (_) {
      // No car yet, or no price on record: the screen says no figure.
    }
  }

  Future<void> _pickPrice() async {
    final picked = await Navigator.of(context).push<PriceChoice>(MaterialPageRoute(
      builder: (_) => PriceScreen(choice: _priceNow, cost: _cost),
    ));
    if (picked != null && mounted) setState(() => _price = picked);
  }

  @override
  void initState() {
    super.initState();
    _loadPrivacy();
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
    _luggage = widget.initialLuggage;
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
    if (mounted) await _loadCost();
  }

  /// Which preview is current. An answer for ends the driver has since
  /// changed would show, and publish, a road between the old ends.
  int _previewGeneration = 0;

  Future<void> _preview() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final generation = ++_previewGeneration;
    unawaited(_loadCost());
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
      luggage: _luggage,
      keep: {
        ..._price?.applyTo(widget.keep) ?? widget.keep,
        if (_circle != null) 'visibility': _circle!.toJson(),
      },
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.editingRouteId == null
                ? 'Δημοσιεύτηκε'
                : 'Η διαδρομή ενημερώθηκε',
          ),
        ),
      );
      if (widget.editingRouteId == null) {
        await offerNotify(context, widget.api, 'routes/${result.templateId}');
        if (!mounted) return;
      }
      // Busy until here: a second tap would publish the route twice.
      setState(() => _busy = false);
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
      } else {
        setState(() => _errorMessage = failureText(e));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = 'Κάτι πήγε στραβά';
      });
    }
  }

  /// The profile's circle, for the row; no row when it cannot be read.
  Privacy? _privacy;

  /// This route's own circle, once touched; else what an edit came with.
  RideVisibility? _circle;

  RideVisibility get _circleNow {
    final kept = widget.keep['visibility'];
    return _circle ??
        (kept is Map
            ? RideVisibility.fromJson(kept.cast<String, dynamic>())
            : const RideVisibility());
  }

  Future<void> _loadPrivacy() async {
    try {
      final privacy = await widget.api.privacy();
      if (mounted) setState(() => _privacy = privacy);
    } catch (_) {
      // Publishing works without the row.
    }
  }

  Future<void> _pickCircle() async {
    final picked = await Navigator.of(context).push<RideVisibility>(MaterialPageRoute(
      builder: (_) => OnionScreen(
          api: widget.api, ride: _circleNow, role: CircleRole.driver),
    ));
    if (picked == null || !mounted) return;
    setState(() => _circle = picked);
    await _loadPrivacy();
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

  Future<void> _pickPlace({required bool origin}) async {
    final place = await pickPlace(context, widget.api, title: origin ? 'Από' : 'Προς');
    if (place == null || !mounted) return;
    await _placesChanged(origin ? place : _origin, origin ? _destination : place);
  }

  Future<void> _openTrunk() async {
    final trunk = await Navigator.of(context).push<Trunk>(MaterialPageRoute(
      builder: (_) => TrunkScreen(initial: _luggage, seatsDown: _seatsDown),
    ));
    if (trunk == null || !mounted) return;
    setState(() {
      _luggage = trunk.items;
      _seatsDown = trunk.seatsDown;
      if (trunk.seatsDown) _seats = 1;
    });
  }

  /// «Καθημερινές στις 08:10».
  String get _whenLine {
    final at = _from == _to ? _hm(_from) : '${_hm(_from)} έως ${_hm(_to)}';
    if (!_weekly) {
      final days = _oneoffDate.difference(_today).inDays;
      final day = switch (days) {
        0 => 'Σήμερα',
        1 => 'Αύριο',
        _ => '${_shortDays[_oneoffDate.weekday - 1]} ${_oneoffDate.day}/${_oneoffDate.month}',
      };
      return '$day στις $at';
    }
    final days = _weekdays.toList()..sort();
    final name = switch (days.join()) {
      '1234567' => 'Κάθε μέρα',
      '12345' => 'Καθημερινές',
      '' => 'Διάλεξε μέρες',
      _ => days.map((d) => _shortDays[d - 1]).join(', '),
    };
    return '$name στις $at';
  }

  Future<void> _pickWhen() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => StatefulBuilder(
          builder: (context, redraw) {
            void change(VoidCallback apply) {
              setState(apply);
              redraw(() {});
            }

            final tomorrow = DateTime(_today.year, _today.month, _today.day + 1);
            final other = _oneoffDate != _today && _oneoffDate != tomorrow;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Μία φορά')),
                        ButtonSegment(value: true, label: Text('Κάθε εβδομάδα')),
                      ],
                      selected: {_weekly},
                      showSelectedIcon: false,
                      onSelectionChanged: (v) => change(() => _weekly = v.first),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _weekly
                          ? [
                              for (var day = 1; day <= 7; day++)
                                RoadChip(
                                  _shortDays[day - 1],
                                  on: _weekdays.contains(day),
                                  onTap: () => change(() => _weekdays.contains(day)
                                      ? _weekdays.remove(day)
                                      : _weekdays.add(day)),
                                ),
                            ]
                          : [
                              RoadChip('Σήμερα',
                                  key: const Key('journey-day-today'),
                                  on: _oneoffDate == _today,
                                  onTap: () => change(() => _oneoffDate = _today)),
                              RoadChip('Αύριο',
                                  key: const Key('journey-day-tomorrow'),
                                  on: _oneoffDate == tomorrow,
                                  onTap: () => change(() => _oneoffDate = tomorrow)),
                              RoadChip(
                                other ? '${_oneoffDate.day}/${_oneoffDate.month}' : 'Κι άλλες',
                                key: const Key('journey-day-other'),
                                on: other,
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _oneoffDate.isBefore(_today) ? _today : _oneoffDate,
                                    firstDate: _today,
                                    lastDate: DateTime(_today.year + 1, _today.month, _today.day),
                                    helpText: 'Πότε',
                                  );
                                  if (picked == null || !context.mounted) return;
                                  change(() => _oneoffDate =
                                      DateTime(picked.year, picked.month, picked.day));
                                },
                              ),
                            ],
                    ),
                    const SizedBox(height: 4),
                    RoadRow(
                      key: const Key('journey-window-times'),
                      icon: 'Clock',
                      title: 'Φεύγω ${_hm(_from)} έως ${_hm(_to)}',
                      onTap: () async {
                        final from = await showTimePicker(
                            context: context, initialTime: _from, helpText: 'Φεύγω από');
                        if (from == null || !context.mounted) return;
                        final to = await showTimePicker(
                            context: context, initialTime: _to, helpText: 'Έως');
                        if (!context.mounted) return;
                        change(() {
                          _from = from;
                          _to = to ?? _to;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    RoadButton('Έτοιμο', onPressed: () => Navigator.pop(context)),
                  ],
                ),
              ),
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final destination = _destination;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  RoadHead(widget.editingRouteId == null ? 'Προσφέρω θέση' : 'Αλλαγή διαδρομής'),
                  const SizedBox(height: 8),
                  PlaceField(
                    key: const Key('offer-from'),
                    icon: 'MapPin',
                    label: 'Από',
                    place: _origin,
                    onTap: () => _pickPlace(origin: true),
                  ),
                  const SizedBox(height: 8),
                  if (destination == null)
                    PlaceField(
                      key: const Key('offer-to'),
                      icon: 'Flag',
                      label: 'Προς',
                      place: null,
                      onTap: () => _pickPlace(origin: false),
                    )
                  else
                    RoadSign(
                      key: const Key('offer-to'),
                      place: destination.name,
                      flat: true,
                      onTap: () => _pickPlace(origin: false),
                    ),
                  if (_origin != null || _destination != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(height: 160, child: widget.mapBuilder(context, _spec())),
                    ),
                  ],
                  ..._routeRows(),
                  const SizedBox(height: 4),
                  RoadRow(
                    key: const Key('offer-when'),
                    icon: 'Repeat',
                    title: _whenLine,
                    onTap: _pickWhen,
                  ),
                  RoadRow(
                    icon: 'Users',
                    title: 'Θέσεις',
                    trailing: RoadStepper(
                      value: _seats,
                      min: 1,
                      // With the back seats down there is one to give.
                      max: _seatsDown ? 1 : 8,
                      less: 'Μία λιγότερη',
                      more: 'Μία περισσότερη',
                      onChanged: (seats) => setState(() => _seats = seats),
                    ),
                  ),
                  RoadRow(icon: 'Briefcase', title: trunkSummary(_luggage), onTap: _openTrunk),
                  RoadRow(
                    key: const Key('offer-price'),
                    icon: 'Coins',
                    title: priceLine(_priceNow, _cost),
                    onTap: _busy ? null : _pickPrice,
                  ),
                  if (_vehicles != null) _carRow(),
                  if (_privacy != null)
                    RoadRow(
                      icon: 'Eye',
                      title: seenLine(_circleNow.layer ?? _privacy!.seenLayer),
                      onTap: _busy ? null : _pickCircle,
                    ),
                ],
              ),
            ),
            RoadFooter(children: [
              if (_errorMessage != null) ...[
                Text(_errorMessage!, style: TextStyle(color: r.bad, height: 1.35)),
                const SizedBox(height: 8),
              ],
              RoadButton(
                widget.editingRouteId == null ? 'Δημοσίευσε' : 'Αποθήκευση αλλαγών',
                busy: _busy,
                onPressed: _publish,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  /// The car row: the saved car with its plate, or the way to add the first.
  Widget _carRow() {
    final car = _car;
    return RoadRow(
      icon: 'Car',
      title: car == null
          ? 'Πρόσθεσε το αυτοκίνητό σου'
          : [car.name, car.colour].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
      sub: car?.plate,
      onTap: _busy ? null : _editCar,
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
          TextButton(onPressed: _preview, child: const Text('Δεν βρέθηκαν δρόμοι. Ξανά;')),
        ];
      }
      return const [];
    }
    return [
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, route) in _routes.indexed)
            RoadChip(
              '${route.minutes}$prime · ${kmText(route.km)}',
              key: Key('road-$i'),
              on: i == _selected,
              onTap: () => setState(() {
                _selected = i;
                _routeChosen = true;
              }),
            ),
        ],
      ),
    ];
  }
}
