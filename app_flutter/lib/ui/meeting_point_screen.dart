import 'package:flutter/material.dart' hide Ink;
import 'package:url_launcher/url_launcher.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'messages.dart';
import 'theme.dart';

/// Opens a link outside the app; true when something took it.
typedef LinkLauncher = Future<bool> Function(Uri uri);

Future<bool> _launchExternally(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

/// Directions to [stop] in Google Maps: on foot for the passenger, by car for
/// the driver. The app does not navigate; Google Maps does.
Uri directionsUri(TripStop stop, TripRole role) {
  final point = stop.point!;
  final mode = role == TripRole.driver ? 'driving' : 'walking';
  return Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=${point.lat},${point.lon}&travelmode=$mode',
  );
}

/// The agreed pick-up on a full-screen map: the same pin, place and time for
/// the driver and the passenger. The map is drawn only once somebody asks
/// for this screen.
class MeetingPointScreen extends StatefulWidget {
  const MeetingPointScreen({
    super.key,
    required this.api,
    required this.tripId,
    this.trip,
    this.passengerId,
    this.mapBuilder = carpoolMap,
    this.launch = _launchExternally,
  });

  final Api api;
  final String tripId;

  /// The trip, when the screen that opens this one already read it.
  final TripDetail? trip;

  /// Whose pick-up, for a driver with more than one passenger.
  final String? passengerId;

  final MapBuilder mapBuilder;
  final LinkLauncher launch;

  @override
  State<MeetingPointScreen> createState() => _MeetingPointScreenState();
}

class _MeetingPointScreenState extends State<MeetingPointScreen> {
  TripDetail? _trip;
  String? _error;

  @override
  void initState() {
    super.initState();
    _trip = widget.trip;
    if (_trip == null) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final trip = await widget.api.trip(widget.tripId);
      if (!mounted) return;
      setState(() => _trip = trip);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = failureText(e));
    }
  }

  Future<void> _open(TripStop stop, TripRole role) async {
    var opened = false;
    try {
      opened = await widget.launch(directionsUri(stop, role));
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Δεν άνοιξαν οι Χάρτες Google')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final stop = trip?.meetingStop(passengerId: widget.passengerId);
    return Scaffold(
      appBar: AppBar(title: const Text('Σημείο συνάντησης')),
      body: trip == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Ink.muted)),
                          const SizedBox(height: 14),
                          OutlinedButton(onPressed: _load, child: const Text('Δοκίμασε ξανά')),
                        ],
                      ),
                    ),
            )
          : stop == null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Δεν υπάρχει ακόμα σημείο συνάντησης.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Ink.muted),
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: widget.mapBuilder(
                        context,
                        MapSpec(pins: [MapPin(stop.point!, PinKind.pickup, label: stop.label)]),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                          ? Duration.zero
                          : const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.04),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: _PointCard(
                        key: ValueKey<String>('${stop.label}|${stop.at}'),
                        stop: stop,
                        onDirections: () => _open(stop, trip.role),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _PointCard extends StatelessWidget {
  const _PointCard({super.key, required this.stop, required this.onDirections});

  final TripStop stop;
  final VoidCallback onDirections;

  @override
  Widget build(BuildContext context) {
    final at = stop.at;
    return Container(
      color: Ink.paper,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.place_outlined, color: Ink.amberIcon, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      stop.label ?? 'Σημείο παραλαβής',
                      key: const Key('meeting-label'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              if (at != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Περίπου ${athensHm(at)} · ${dayLine(at)}',
                  key: const Key('meeting-time'),
                  style: const TextStyle(color: Ink.muted, fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ],
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onDirections,
                child: const IconLabel(
                  icon: Icon(Icons.open_in_new_rounded, size: 18),
                  label: 'Άνοιξε στο Google Maps',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
