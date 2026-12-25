import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/widgets.dart';
import 'common.dart';

/// Whether there is a fetch to offer, or one to call off.
bool canFetch(Participant p) =>
    p.bookingId != null && (p.comeToYou || (p.toPointM ?? 0) >= 100);

/// «Έρχομαι εγώ σε σένα»: the passenger is short of the point, and the car
/// covers the walk instead.
class FetchScreen extends StatefulWidget {
  const FetchScreen({
    super.key,
    required this.api,
    required this.tripId,
    required this.passenger,
    this.launcher,
  });

  final Api api;
  final String tripId;
  final Participant passenger;
  final Launcher? launcher;

  @override
  State<FetchScreen> createState() => _FetchScreenState();
}

class _FetchScreenState extends State<FetchScreen> {
  late bool _coming = widget.passenger.comeToYou;
  ComeToYou? _walk;
  bool _busy = false;

  Future<void> _go(Future<void> Function(String booking) act) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await act(widget.passenger.bookingId!);
    } catch (e) {
      if (mounted) say(context, failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _yes() => _go((booking) async {
    final walk = await widget.api.comeToYou(booking);
    if (mounted) {
      setState(() {
        _walk = walk;
        _coming = true;
      });
    }
  });

  Future<void> _no() => _go((booking) async {
    await widget.api.cancelComeToYou(booking);
    if (mounted) setState(() => _coming = false);
  });

  /// Drives to where the passenger last said they are.
  Future<void> _drive() async {
    try {
      final live = await widget.api.live(widget.tripId);
      final at = live.positions
          .where((p) => p.userId == widget.passenger.id)
          .firstOrNull;
      if (!mounted) return;
      if (at == null) {
        say(context, 'Δεν μοιράζεται πού είναι.');
        return;
      }
      await open(
        context,
        widget.launcher,
        mapsUri(at.lat, at.lon, 'driving'),
        'Δεν άνοιξαν οι Χάρτες Google',
      );
    } catch (e) {
      if (mounted) say(context, failureText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = firstName(widget.passenger.name);
    final meters = widget.passenger.toPointM;
    final walk = _walk;
    return MePage(
      title: _coming
          ? '$name σε περιμένει εκεί'
          : meters == null
          ? name
          : '$name είναι $meters μέτρα από το σημείο',
      footer: RoadFooter(
        children: [
          if (_coming) ...[
            RoadButton('Οδήγησέ με', icon: 'Navigation', onPressed: _drive),
            TextButton(
              onPressed: _busy ? null : _no,
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Άκυρο, πάω στο σημείο'),
            ),
          ] else ...[
            RoadButton('Πάω εγώ', busy: _busy, onPressed: _yes),
            const SizedBox(height: 8),
            RoadButton(
              'Περιμένω',
              kind: RoadButtonKind.quiet,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
      children: [
        if (_coming && walk != null)
          Note('${walk.walkM} μέτρα, ${walk.walkMin}′ με τα πόδια'),
      ],
    );
  }
}
