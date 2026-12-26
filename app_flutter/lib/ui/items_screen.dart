import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import 'pet_screen.dart';
import 'road/drawings.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// Most of each thing one party brings.
const int _most = 4;

String _counted(int n, {required bool feminine}) => switch (n) {
      1 => feminine ? 'Μία' : 'Ένα',
      2 => 'Δύο',
      3 => feminine ? 'Τρεις' : 'Τρία',
      _ => feminine ? 'Τέσσερις' : 'Τέσσερα',
    };

/// «Μία βαλίτσα, ένα κατοικίδιο», or the question when nothing was said.
String thingsSummary(Things t) {
  final parts = <String>[
    if (t.pack > 0)
      '${_counted(t.pack, feminine: false)} ${t.pack == 1 ? 'σακίδιο' : 'σακίδια'}',
    if (t.carry > 0)
      '${_counted(t.carry, feminine: true)} ${t.carry == 1 ? 'χειραποσκευή' : 'χειραποσκευές'}',
    if (t.suitcase > 0)
      '${_counted(t.suitcase, feminine: true)} ${t.suitcase == 1 ? 'βαλίτσα' : 'βαλίτσες'}',
    if (t.bulky > 0)
      '${_counted(t.bulky, feminine: false)} ${t.bulky == 1 ? 'ογκώδες' : 'ογκώδη'}',
    if (t.pet) 'ένα κατοικίδιο',
    if (t.wheelchair) 'ένα αμαξίδιο',
  ];
  if (parts.isEmpty) return 'Τι κουβαλάς;';
  final all = parts.join(', ');
  return '${all[0].toUpperCase()}${all.substring(1)}';
}

/// «Τι κουβαλάς;»: tap for one more, hold to take one back.
class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key, required this.api, required this.initial});

  final Api api;
  final Things initial;

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  late Things _t = widget.initial;
  Pet? _pet;

  @override
  void initState() {
    super.initState();
    _readPet();
  }

  Future<void> _readPet() async {
    try {
      final pet = await widget.api.pet();
      if (mounted) setState(() => _pet = pet);
    } catch (_) {
      // The card is a convenience here: without it the row offers to fill it.
    }
  }

  Things _with({int? pack, int? carry, int? suitcase, int? bulky, bool? pet, bool? wheelchair}) =>
      Things(
        pack: pack ?? _t.pack,
        carry: carry ?? _t.carry,
        suitcase: suitcase ?? _t.suitcase,
        bulky: bulky ?? _t.bulky,
        pet: pet ?? _t.pet,
        wheelchair: wheelchair ?? _t.wheelchair,
      );

  /// The boot takes four things, whatever they are.
  void _bump(Things next) {
    if (next.bootCount > _most || next.pack > _most) return;
    if (next.carry < 0 || next.suitcase < 0 || next.bulky < 0 || next.pack < 0) return;
    setState(() => _t = next);
  }

  Future<void> _openPet() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PetScreen(api: widget.api, initial: _pet),
    ));
    await _readPet();
  }

  String get _petLine {
    final pet = _pet;
    if (pet == null) return 'Το κατοικίδιό μου';
    final kind = switch (pet.species) { 'dog' => 'σκύλος', 'cat' => 'γάτα', _ => 'ζώο' };
    final caged = pet.caged ? ' σε κλουβί' : '';
    return pet.name.isEmpty ? '${kind[0].toUpperCase()}${kind.substring(1)}$caged' : '${pet.name}, $kind$caged';
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget thing(String art, String name, int count, ValueChanged<int> set) =>
        _Tile(
          art: art,
          name: name,
          count: count,
          onTap: () => set(count + 1),
          onLongPress: () => set(count - 1),
        );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                children: [
                  const RoadHead('Τι κουβαλάς;'),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: thing('pack', 'Σακίδιο', _t.pack, (n) => _bump(_with(pack: n)))),
                    const SizedBox(width: 8),
                    Expanded(child: thing('carry', 'Χειραποσκευή', _t.carry, (n) => _bump(_with(carry: n)))),
                    const SizedBox(width: 8),
                    Expanded(child: thing('suit', 'Βαλίτσα', _t.suitcase, (n) => _bump(_with(suitcase: n)))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: thing('box', 'Ογκώδες', _t.bulky, (n) => _bump(_with(bulky: n)))),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: _Tile(
                        art: 'cage',
                        name: 'Κατοικίδιο',
                        count: _t.pet ? 1 : 0,
                        onTap: () => setState(() => _t = _with(pet: true)),
                        onLongPress: () => setState(() => _t = _with(pet: false)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  RoadRow(icon: 'PawPrint', title: _petLine, onTap: _openPet),
                  RoadRow(
                    icon: 'Accessibility',
                    title: 'Αναπηρικό αμαξίδιο',
                    onTap: () => setState(() => _t = _with(wheelchair: !_t.wheelchair)),
                    trailing: RoadIcon(_t.wheelchair ? 'Check' : 'Plus', color: _t.wheelchair ? r.link : r.text2),
                  ),
                ],
              ),
            ),
            RoadFooter(children: [
              Text(
                'Ρωτάμε μόνο οδηγούς που τα χωράνε και δέχονται ζώα',
                textAlign: TextAlign.center,
                style: TextStyle(color: r.text2, fontSize: 15),
              ),
              const SizedBox(height: 10),
              RoadButton('Έτοιμο', onPressed: () => Navigator.of(context).pop(_t)),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.art,
    required this.name,
    required this.count,
    required this.onTap,
    required this.onLongPress,
  });

  final String art;
  final String name;
  final int count;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final on = count > 0;
    return Semantics(
      button: true,
      label: '$name, $count',
      onTap: onTap,
      onLongPress: onLongPress,
      excludeSemantics: true,
      child: Material(
        color: on ? r.bg : r.fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: on ? BorderSide(color: r.blue, width: 2.5) : BorderSide.none,
        ),
        child: InkWell(
          key: Key('thing-$art'),
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 148),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(height: 96, child: Center(child: ThingPicture(art))),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(name,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
                if (on)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: r.blue,
                      child: Text('$count',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
