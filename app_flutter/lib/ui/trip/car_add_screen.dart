import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../driver_setup_screen.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'car_screen.dart';

/// «Βάλε την πινακίδα»: the registry fills in the rest; only the fuel is
/// asked.
class CarAddScreen extends StatefulWidget {
  const CarAddScreen({super.key, required this.api});

  final Api api;

  @override
  State<CarAddScreen> createState() => _CarAddScreenState();
}

class _CarAddScreenState extends State<CarAddScreen> {
  final _plate = TextEditingController();
  PlateInfo? _info;
  String _found = '';
  String? _fuel;
  bool _ac = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _plate.dispose();
    super.dispose();
  }

  Future<void> _lookUp() async {
    final plate = _plate.text.trim().toUpperCase();
    if (plate.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final info = await widget.api.lookUpPlate(plate);
      // Retyped meanwhile: this is another car's answer.
      if (!mounted || _plate.text.trim().toUpperCase() != plate) return;
      setState(() {
        _info = info;
        _found = plate;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = switch (e.code) {
          'plate_not_found' => 'Δεν τη βρήκαμε στο μητρώο.',
          'lookup_unavailable' => 'Το μητρώο δεν απαντά τώρα.',
          _ => failureText(e),
        },
      );
    } catch (e) {
      if (mounted) setState(() => _error = failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep(PlateInfo info) async {
    final fuel = _fuel;
    if (fuel == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.addCar(
        make: info.make ?? '',
        model: info.model ?? '',
        fuel: fuel,
        plate: _found,
        colour: info.colour ?? '',
        engineCc: info.engineCc,
        ac: _ac,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The form by hand, when the registry is wrong or silent.
  Future<void> _byHand() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => DriverSetupScreen(api: widget.api)),
    );
    if (saved == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final info = _info;
    final name = [info?.make, info?.model].whereType<String>().join(' ');
    Widget row(String icon, String title, [String? sub]) => RoadRow(
      icon: icon,
      title: title,
      sub: sub,
      trailing: RoadIcon('Check', color: r.link),
    );
    return MePage(
      title: 'Ποιο είναι το αμάξι;',
      error: _error,
      footer: RoadFooter(
        children: [
          if (info == null) ...[
            RoadButton('Βρες το', busy: _busy, onPressed: _lookUp),
            if (_error != null)
              TextButton(
                onPressed: _byHand,
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Γράψε τα στοιχεία'),
              ),
          ] else ...[
            RoadButton(
              'Αυτό είναι',
              busy: _busy,
              onPressed: _fuel == null ? null : () => _keep(info),
            ),
            TextButton(
              onPressed: _byHand,
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Κάτι δεν ταιριάζει'),
            ),
          ],
        ],
      ),
      children: [
        TextField(
          key: const Key('plate'),
          controller: _plate,
          autocorrect: false,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(
            fontFamily: Road.condensed,
            fontSize: 36,
            fontWeight: FontWeight.w700,
          ),
          onChanged: (_) {
            if (_info != null) setState(() => _info = null);
          },
          onSubmitted: (_) => _lookUp(),
          decoration: const InputDecoration(labelText: 'Πινακίδα'),
        ),
        if (info != null) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Τα βρήκαμε στο opencar.data.gov.gr',
              textAlign: TextAlign.center,
            ),
          ),
          if (name.isNotEmpty)
            row(
              'Car',
              name,
              [
                if (info.engineCc != null) '${info.engineCc} κυβικά',
                if (info.firstYear != null) 'από το ${info.firstYear}',
              ].join(', '),
            ),
          if (info.colour != null) row('Eye', info.colour!),
          if (info.insured == true)
            row('Shield', 'Ασφαλισμένο', 'Έλεγχος σήμερα'),
          if (info.insured == false)
            const RoadRow(icon: 'Shield', title: 'Ανασφάλιστο'),
          if (info.kteoUntil != null)
            row(
              'Check',
              'ΚΤΕΟ έως ${athensDayMonth(info.kteoUntil!).split(' ').skip(1).join(' ')} ${info.kteoUntil!.year}',
            ),
          const SizedBox(height: 18),
          const Text(
            'Τι καύσιμο καίει;',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final key in const ['petrol', 'diesel', 'petrol_hybrid'])
                RoadChip(
                  fuelNames[key]!,
                  on: _fuel == key,
                  onTap: () => setState(() => _fuel = key),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Κλιματισμός'),
            value: _ac,
            onChanged: (v) => setState(() => _ac = v),
          ),
        ],
      ],
    );
  }
}
