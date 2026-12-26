import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../data/api.dart';
import '../../platform/push.dart';
import '../circle/onion.dart';
import '../road/drawings.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// The phone's permissions the tour can ask for. Each answers whether it was
/// given.
abstract class TourPermissions {
  Future<bool> notifications();
  Future<bool> location();
}

class PhonePermissions implements TourPermissions {
  const PhonePermissions(this.api);

  final Api api;

  @override
  Future<bool> notifications() => Push.allow(api);

  @override
  Future<bool> location() async {
    try {
      final permission = await Geolocator.requestPermission();
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }
}

const List<(String, String)> _steps = [
  ('Πες πού πας', 'Κάποιος πάει ήδη εκεί.'),
  (
    'Εσύ ορίζεις ποιος σε βρίσκει',
    'Αγαπημένοι, ομάδες ή όλοι. Το αλλάζεις σε κάθε ταξίδι.',
  ),
  (
    'Ξέρεις ότι μπήκες στο σωστό αμάξι',
    'Λες μία λέξη, απαντά με τη δική του. Βλέπεις και την πινακίδα.',
  ),
  (
    'Τι μας επιτρέπεις;',
    'Αλλάζουν όποτε θες. Μικρόφωνο ζητάμε μόνο όταν το πατήσεις.',
  ),
];

/// Four steps on the first run. The car moves one stop at a time.
class TourScreen extends StatefulWidget {
  const TourScreen({
    super.key,
    required this.permissions,
    required this.onDone,
  });

  final TourPermissions permissions;

  /// «Παράλειψη» or «Πάμε».
  final VoidCallback onDone;

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> {
  int _step = 0;
  bool _notifications = false;
  bool _location = false;
  bool _asking = false;

  Future<void> _ask(
    Future<bool> Function() permission,
    void Function() granted,
  ) async {
    if (_asking) return;
    _asking = true;
    final yes = await permission();
    _asking = false;
    if (yes && mounted) setState(granted);
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final (title, text) = _steps[_step];
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        label: 'Βήμα ${_step + 1} από ${_steps.length}',
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: SizedBox(
                            height: 40,
                            child: LayoutBuilder(
                              builder: (context, box) => Stack(
                                children: [
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 4,
                                    height: 10,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: r.line,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                    ),
                                  ),
                                  AnimatedPositioned(
                                    duration: still
                                        ? Duration.zero
                                        : const Duration(milliseconds: 500),
                                    curve: const Cubic(.2, .8, .2, 1),
                                    left:
                                        (box.maxWidth - 46) *
                                        _step /
                                        (_steps.length - 1),
                                    bottom: 8,
                                    child: const CarSide(width: 46),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onDone,
                    style: TextButton.styleFrom(
                      foregroundColor: r.text2,
                      minimumSize: const Size(64, 44),
                    ),
                    child: const Text('Παράλειψη'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                children: [
                  _picture(),
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 32,
                        height: 1.12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    text,
                    style: TextStyle(
                      color: r.text2,
                      fontSize: 19,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            RoadFooter(
              children: [
                RoadButton(
                  _step == _steps.length - 1 ? 'Πάμε' : 'Επόμενο',
                  onPressed: _step == _steps.length - 1
                      ? widget.onDone
                      : () => setState(() => _step++),
                ),
                Visibility(
                  visible: _step > 0,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: TextButton(
                    onPressed: () => setState(() => _step--),
                    style: TextButton.styleFrom(
                      foregroundColor: r.ink,
                      minimumSize: const Size(64, 48),
                    ),
                    child: const Text('Πίσω'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _picture() => switch (_step) {
    0 => const Column(
      children: [
        RoadSign(place: 'Κομοτηνή', flat: true),
        SizedBox(height: 10),
        RoadSign(place: 'Ξάνθη', flat: true),
      ],
    ),
    1 => const Center(child: Onion(2, height: 190)),
    2 => const _Words(),
    _ => Column(
      children: [
        _toggle(
          'tour-notifications',
          'Bell',
          'Ειδοποιήσεις',
          'Όταν βρεθεί θέση ή αλλάξει η ώρα',
          _notifications,
          () => _ask(
            widget.permissions.notifications,
            () => _notifications = true,
          ),
        ),
        _toggle(
          'tour-location',
          'MapPin',
          'Τοποθεσία',
          'Για κοντινές διαδρομές και το σημείο',
          _location,
          () => _ask(widget.permissions.location, () => _location = true),
        ),
      ],
    ),
  };

  /// Off until the phone says yes. What was given is taken back only in the
  /// phone's settings, so an «on» stays on.
  Widget _toggle(
    String key,
    String icon,
    String title,
    String sub,
    bool on,
    VoidCallback ask,
  ) => MergeSemantics(
    child: RoadRow(
      icon: icon,
      title: title,
      sub: sub,
      trailing: Switch(
        key: Key(key),
        value: on,
        onChanged: on ? null : (_) => ask(),
      ),
    ),
  );
}

/// The two words that are said at the car door.
class _Words extends StatelessWidget {
  const _Words();

  @override
  Widget build(BuildContext context) {
    Widget bubble(String word, Color color, Color text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        word,
        style: TextStyle(
          color: text,
          fontSize: 28,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: bubble('γαλάζιο', const Color(0xFF0B4FB3), Colors.white),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: bubble(
            'καράβι',
            const Color(0xFFE7EFFB),
            const Color(0xFF0B4FB3),
          ),
        ),
      ],
    );
  }
}
