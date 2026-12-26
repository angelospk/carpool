import 'package:flutter/material.dart' hide Ink;
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/trip_models.dart';
import 'glyphs.dart';
import 'messages.dart';
import 'theme.dart';
import 'trip_ticket.dart';
import 'appearance.dart';

/// The car a driver describes, so that the server can price what it drinks.
///
/// Nothing here is a judgement the app makes: make, model, fuel and the
/// displacement are read off the άδεια κυκλοφορίας, and the consumption is
/// worked out from them. LPG is not offered because the server does not price
/// it: the dataset has no LPG figures whose unit is certain.
class DriverSetupScreen extends StatefulWidget {
  const DriverSetupScreen({super.key, required this.api, this.car, this.colour});

  final Api api;

  /// A car to start from, and the colour just picked for it.
  final GarageCar? car;
  final String? colour;

  @override
  State<DriverSetupScreen> createState() => _DriverSetupScreenState();
}

class _DriverSetupScreenState extends State<DriverSetupScreen> {
  final TextEditingController _make = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _engineCc = TextEditingController();
  final TextEditingController _colour = TextEditingController();
  final TextEditingController _plate = TextEditingController();

  String _fuel = 'petrol';
  bool _busy = false;
  String? _error;

  static const Map<String, String> _fuels = {
    'petrol': 'Βενζίνη',
    'diesel': 'Ντίζελ',
    'petrol_hybrid': 'Υβριδικό βενζίνης',
    'diesel_hybrid': 'Υβριδικό ντίζελ',
  };

  @override
  void initState() {
    super.initState();
    final car = widget.car;
    if (car == null) return;
    _make.text = car.make;
    _model.text = car.model;
    _plate.text = car.plate;
    _colour.text = widget.colour ?? car.colour;
    if (_fuels.containsKey(car.fuel)) _fuel = car.fuel;
  }

  @override
  void dispose() {
    _make.dispose();
    _model.dispose();
    _engineCc.dispose();
    _colour.dispose();
    _plate.dispose();
    super.dispose();
  }

  int get _cc => int.tryParse(_engineCc.text) ?? 0;

  bool get _ready =>
      _make.text.trim().isNotEmpty &&
      _model.text.trim().isNotEmpty &&
      _plate.text.trim().isNotEmpty &&
      _cc > 0 &&
      _cc < 10000 &&
      !_busy;

  /// Saves the car. The displacement goes with it: the server prices a car
  /// from make, model, fuel and cm³ and refuses one it cannot place.
  Future<void> _save() => widget.api.putDriver(
    make: _make.text.trim(),
    model: _model.text.trim(),
    fuel: _fuel,
    engineCc: _cc,
    colour: _colour.text.trim(),
    plate: _plate.text.trim(),
  );

  Future<void> _submit() async {
    if (!_ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _save();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _refusal(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A refused car is usually one the server cannot place: an unknown make, a
  /// model it has never seen and no displacement that is filled in.
  String _refusal(Object error) {
    if (error is ApiException && error.code == 'invalid_request') {
      final message = error.message;
      if (message.contains('make and a model')) {
        return 'Γράψε μάρκα και μοντέλο.';
      }
      if (message.contains('plate')) {
        return 'Χρειάζεται πινακίδα, για να βρει το αυτοκίνητο ο επιβάτης.';
      }
      if (message.contains('fuel')) return 'Διάλεξε καύσιμο από τη λίστα.';
      return 'Δεν μπορώ να υπολογίσω την κατανάλωση αυτού του αυτοκινήτου. '
          'Έλεγξε μάρκα, μοντέλο, καύσιμο και κυβικά.';
    }
    return failureText(error);
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Το αυτοκίνητό μου')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Ink.amberSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const WheelGlyph(size: 25),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Στοιχεία αυτοκινήτου',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Γράψε ό,τι λέει η άδεια κυκλοφορίας. Δεν ρωτάμε πόσο πίνει: το '
                        'βρίσκουμε εμείς, γι\' αυτό η συνεισφορά μένει κάτω από το κόστος.',
                        style: TextStyle(color: Ink.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _make,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Μάρκα',
                  hintText: 'Toyota',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _model,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Μοντέλο',
                  hintText: 'Yaris',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Καύσιμο',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in _fuels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _fuel == entry.key,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _fuel = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _engineCc,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Κυβικά',
                  hintText: '1329',
                  border: OutlineInputBorder(),
                  helperText: 'Από την άδεια κυκλοφορίας, όχι στρογγυλεμένα.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _colour,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Χρώμα',
                  hintText: 'λευκό',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _plate,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Πινακίδα',
                  hintText: 'ΑΒΓ-1234',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_plate.text.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: PlateChip(plate: _plate.text.trim().toUpperCase()),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Ink.redSoft,
                    borderRadius: BorderRadius.circular(Ink.radiusControl),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Ink.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _ready ? _submit : null,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Αποθήκευση'),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
