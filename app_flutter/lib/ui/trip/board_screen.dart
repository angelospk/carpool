import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../messages.dart';
import '../me/page.dart';
import '../road/drawings.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'common.dart';
import 'safety_screen.dart';

/// «Επιβίβαση»: two words and the plate, before anybody gets in. With
/// [passenger] it is the driver's side of the same words.
class BoardScreen extends StatefulWidget {
  const BoardScreen({
    super.key,
    required this.api,
    required this.trip,
    this.passenger,
    this.driverHere = false,
  });

  final Api api;
  final TripDetail trip;

  /// The passenger being met, when the driver opens this.
  final Participant? passenger;

  /// The car's last position is at the point.
  final bool driverHere;

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  bool _said = false;
  bool _busy = false;

  bool get _driving => widget.passenger != null;
  WordPair? get _words =>
      _driving ? widget.passenger!.board : widget.trip.board;

  void _safety() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SafetyScreen(api: widget.api, trip: widget.trip),
    ),
  );

  /// Records what the passenger saw on the plate. «Όχι» opens safety even
  /// when the answer could not be sent.
  Future<void> _plate(bool matches) async {
    final booking = widget.trip.bookingId;
    if (booking == null || _busy) return;
    setState(() => _busy = true);
    String? failed;
    try {
      await widget.api.confirmPlate(booking, matches: matches);
    } on ApiException catch (e) {
      // Said once already for this plate: nothing to add.
      if (e.status != 409) failed = failureText(e);
    } catch (e) {
      failed = failureText(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (failed != null) say(context, failed);
    if (!matches) {
      _safety();
    } else if (failed == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final driver = widget.trip.driver;
    final words = _words;
    final plate = driver.carPlate;
    final car = carLine(driver);
    final where = widget.trip.myPickup?.label;
    final ask = !_driving && plate != null && !widget.trip.plateConfirmed;
    return MePage(
      title: widget.driverHere && !_driving
          ? '${firstName(driver.name)} είναι εδώ'
          : 'Επιβίβαση',
      trailing: IconButton(
        onPressed: _safety,
        tooltip: 'Ασφάλεια',
        icon: const RoadIcon('Shield'),
      ),
      footer: RoadFooter(
        children: [
          if (!_said && words != null) ...[
            RoadButton(
              'Το είπε',
              onPressed: () => setState(() => _said = true),
            ),
            TextButton(
              onPressed: _safety,
              style: TextButton.styleFrom(
                foregroundColor: r.bad,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Είπε κάτι άλλο'),
            ),
          ] else if (_driving) ...[
            RoadButton('Έτοιμο', onPressed: () => Navigator.of(context).pop()),
          ] else ...[
            if (ask)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    const Text(
                      'Γράφει',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    PlateBadge(plate),
                    const Text(
                      ';',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            RoadButton(
              'Ναι, μπήκα',
              busy: _busy,
              onPressed: ask
                  ? () => _plate(true)
                  : () => Navigator.of(context).pop(),
            ),
            if (ask)
              TextButton(
                onPressed: _busy ? null : () => _plate(false),
                style: TextButton.styleFrom(
                  foregroundColor: r.bad,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Άλλη πινακίδα'),
              ),
          ],
        ],
      ),
      children: [
        if (!_driving) ...[
          const Center(child: CarSide(width: 200)),
          if (car.isNotEmpty || where != null)
            Text(
              [if (car.isNotEmpty) car, ?where].join(', '),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          if (plate != null && !ask)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: PlateBadge(plate),
              ),
            ),
        ] else
          Big(widget.passenger!.name),
        const SizedBox(height: 24),
        if (words != null)
          if (_said)
            _card(context, null, '${words.say} ${words.answer}', filled: true)
          else ...[
            _card(
              context,
              _driving ? 'Λέει' : 'Εσύ λες',
              words.say,
              filled: !_driving,
            ),
            const SizedBox(height: 8),
            _card(
              context,
              _driving ? 'Απαντάς' : 'Απαντά',
              words.answer,
              filled: _driving,
            ),
          ],
      ],
    );
  }

  Widget _card(
    BuildContext context,
    String? who,
    String word, {
    required bool filled,
  }) {
    final r = Road.of(context);
    final color = filled ? Colors.white : r.ink;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: filled ? r.blue : null,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: r.blue, width: 2.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (who != null)
            Text(who, style: TextStyle(color: color, fontSize: 17)),
          Text(
            word,
            textAlign: who == null ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: color,
              fontSize: 32,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
