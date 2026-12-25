import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../driver_setup_screen.dart';
import '../me/page.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../trunk_screen.dart';
import 'car_add_screen.dart';

const Map<String, (String, int)> carColours = {
  'Κόκκινο': ('#dc4238', 0xFFDC4238),
  'Άσπρο': ('#eef1f5', 0xFFEEF1F5),
  'Ασημί': ('#8c97a7', 0xFF8C97A7),
  'Μαύρο': ('#26303f', 0xFF26303F),
  'Μπλε': ('#2f62b0', 0xFF2F62B0),
  'Πράσινο': ('#3f7d5c', 0xFF3F7D5C),
};

const Map<String, String> fuelNames = {
  'petrol': 'Βενζίνη',
  'diesel': 'Ντίζελ',
  'petrol_hybrid': 'Υβριδικό',
  'diesel_hybrid': 'Υβριδικό ντίζελ',
};

/// The named swatch a free-text colour means, or null.
String? swatchOf(String colour) {
  final said = colour.trim().toLowerCase();
  const other = {'λευκό': 'Άσπρο', 'γκρι': 'Ασημί'};
  return carColours.keys.where((k) => k.toLowerCase() == said).firstOrNull ??
      other[said];
}

/// The car from behind, in its colour, with its own plate.
class CarRear extends StatelessWidget {
  const CarRear({super.key, required this.colour, required this.plate});

  final String colour;
  final String plate;

  @override
  Widget build(BuildContext context) {
    final body = carColours[swatchOf(colour)]?.$1 ?? '#8c97a7';
    return ExcludeSemantics(
      child: Center(
        child: SizedBox(
          width: 230,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SvgPicture.string(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 260 194">'
                '<ellipse cx="130" cy="184" rx="122" ry="9" fill="#b9c8dc"/>'
                '<rect x="28" y="150" width="38" height="36" rx="8" fill="#0e1726"/>'
                '<rect x="194" y="150" width="38" height="36" rx="8" fill="#0e1726"/>'
                '<path d="M52 76 72 20Q76 8 90 7q40-5 80 0 14 1 18 13l20 56z" fill="$body"/>'
                '<path d="M66 70 82 26q2-6 10-7 38-4 76 0 8 1 10 7l16 44z" fill="#25344f"/>'
                '<path d="M34 74q96-12 192 0 14 4 14 22v54q0 14-14 14H34q-14 0-14-14V96q0-18 14-22z" fill="$body"/>'
                '<path d="M24 88h36q4 11-4 22H22zM236 88h-36q-4 11 4 22h34z" fill="#8f1d16"/>'
                '<rect x="20" y="140" width="220" height="14" rx="6" fill="#00000040"/>'
                '<rect x="72" y="103" width="116" height="30" rx="5" fill="#fff" stroke="#0e1726" stroke-width="2"/></svg>',
                width: 230,
              ),
              // The plate, where the drawing has its holder.
              Positioned(
                top: 92,
                width: 96,
                height: 24,
                child: FittedBox(
                  child: Text(
                    plate,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                      fontFamily: Road.condensed,
                      fontWeight: FontWeight.w700,
                      color: Road.inkLight,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Το αμάξι μου».
class CarScreen extends StatefulWidget {
  const CarScreen({super.key, required this.api});

  final Api api;

  @override
  State<CarScreen> createState() => _CarScreenState();
}

class _CarScreenState extends State<CarScreen>
    with MeLoad<CarScreen, List<GarageCar>> {
  String? _picked;

  @override
  Future<List<GarageCar>> read() => widget.api.garage();

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<Object?>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await load();
  }

  Future<void> _save(GarageCar car) async {
    final colour = _picked;
    if (colour == null || colour == swatchOf(car.colour)) {
      Navigator.of(context).pop();
      return;
    }
    // Without the engine size a save would lose it: the form asks for it.
    if (car.engineCc == null) {
      return _open(
        DriverSetupScreen(api: widget.api, car: car, colour: colour),
      );
    }
    final done = await save(
      () => widget.api.putDriver(
        make: car.make,
        model: car.model,
        fuel: car.fuel,
        plate: car.plate,
        colour: colour,
        engineCc: car.engineCc,
      ),
    );
    if (done && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final cars = data;
    final car =
        cars?.where((c) => c.isDefault).firstOrNull ?? cars?.firstOrNull;
    final picked = _picked ?? (car == null ? null : swatchOf(car.colour));
    final count = car?.confirmations;
    return MePage(
      title: 'Το αμάξι μου',
      loading: cars == null,
      error: error,
      onRetry: load,
      footer: cars == null
          ? null
          : RoadFooter(
              children: [
                TextButton.icon(
                  onPressed: () => _open(CarAddScreen(api: widget.api)),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const RoadIcon('Plus'),
                  label: Text(
                    car == null ? 'Βάλε το αμάξι σου' : 'Κι άλλο αμάξι',
                  ),
                ),
                if (car != null)
                  RoadButton('Αποθήκευση', onPressed: () => _save(car)),
              ],
            ),
      children: [
        if (car != null) ...[
          CarRear(colour: picked ?? car.colour, plate: car.plate),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final entry in carColours.entries)
                Semantics(
                  button: true,
                  selected: picked == entry.key,
                  label: entry.key,
                  child: InkWell(
                    onTap: () => setState(() => _picked = entry.key),
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 46,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Color(entry.value.$2),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: picked == entry.key
                                  ? r.blue
                                  : const Color(0x330E1726),
                              width: picked == entry.key ? 4 : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          RoadRow(
            icon: 'Car',
            title: car.name,
            sub: car.engineCc == null ? null : '${car.engineCc} κυβικά',
            onTap: () => _open(CarAddScreen(api: widget.api)),
          ),
          if (car.badge)
            const RoadRow(icon: 'BadgeCheck', title: 'Η πινακίδα έχει το σήμα')
          else if (count != null)
            RoadRow(
              icon: 'BadgeCheck',
              title: 'Το είδαν $count από 3 επιβάτες',
              sub: 'Στον τρίτο παίρνει σήμα',
            ),
          if (fuelNames[car.fuel] != null)
            RoadRow(icon: 'Fuel', title: fuelNames[car.fuel]!),
          RoadRow(
            icon: 'Briefcase',
            title: 'Τι χωράει',
            onTap: () => _open(const TrunkScreen()),
          ),
          if (car.ac != null)
            RoadRow(
              icon: 'Snowflake',
              title: 'Κλιματισμός',
              sub: car.ac! ? 'Ναι' : 'Όχι',
            ),
        ],
      ],
    );
  }
}
