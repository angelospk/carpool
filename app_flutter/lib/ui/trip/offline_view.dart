import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/trip_cache.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'common.dart';

const offlineMessage = 'Έρχομαι, δύο λεπτά';

/// «Χωρίς σήμα»: what is needed to get in, from the phone's own copy.
class OfflineView extends StatelessWidget {
  const OfflineView({
    super.key,
    required this.cached,
    required this.onQueue,
    required this.onBoard,
    required this.onRetry,
    this.launcher,
  });

  final CachedTrip cached;
  final VoidCallback onQueue;
  final VoidCallback onBoard;
  final VoidCallback onRetry;
  final Launcher? launcher;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final trip = cached.trip;
    final driver = trip.driver;
    final pickup = trip.myPickup;
    final words = trip.board;
    final at = pickup?.at ?? trip.pickupAt ?? trip.departEarliest;
    final where = [
      carLine(driver),
      if (pickup?.label != null) pickup!.label!,
    ].where((s) => s.isNotEmpty).join(', ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Note(
          'Ό,τι χρειάζεσαι για να μπεις είναι εδώ. '
          'Τελευταία νέα στις ${athensHm(cached.savedAt)}.',
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: r.blue, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Παραλαβή'),
                      Big(athensHm(at), size: 48),
                    ],
                  ),
                  if (driver.carPlate != null) PlateBadge(driver.carPlate!),
                ],
              ),
              if (where.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(where, style: const TextStyle(fontSize: 17)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (words != null)
          RoadRow(
            icon: 'MessageCircle',
            title: 'Πες «${words.say}»',
            sub: 'Απαντά «${words.answer}»',
          ),
        if (driver.phone != null)
          RoadRow(
            icon: 'Phone',
            title: 'Πάρε τηλέφωνο',
            sub:
                '${firstName(driver.name)}. Η κλήση δουλεύει και χωρίς ίντερνετ',
            onTap: () => open(
              context,
              launcher,
              Uri(scheme: 'tel', path: driver.phone),
              'Δεν μπόρεσα να ανοίξω την κλήση',
            ),
          ),
        RoadRow(
          icon: cached.queued.contains(offlineMessage) ? 'Check' : 'Clock',
          title: '«$offlineMessage»',
          sub: 'Θα φύγει μόλις βρεθεί σήμα',
          onTap: cached.queued.contains(offlineMessage) ? null : onQueue,
        ),
        const SizedBox(height: 16),
        RoadButton('Είμαι εκεί', onPressed: onBoard),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Δοκίμασε ξανά'),
        ),
      ],
    );
  }
}
