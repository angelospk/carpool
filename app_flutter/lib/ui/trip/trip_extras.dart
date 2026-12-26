import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../core/geo.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../road/widgets.dart';
import 'board_screen.dart';
import 'common.dart';
import 'fetch.dart';
import 'wallet_screen.dart';
import 'when.dart';

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

/// What the passenger does as the car comes: when to set off, the two words,
/// and the check.
List<Widget> passengerNow(
  BuildContext context, {
  required Api api,
  required TripDetail trip,
  required LatLon? me,
  required bool driverHere,
  required bool sharing,
  required VoidCallback onChat,
  required VoidCallback onBack,
}) {
  final leave = leaveInMinutes(trip, me);
  final name = firstName(trip.driver.name);
  final booking = trip.bookingId;
  return [
    if (leave != null) ...[
      const SizedBox(height: 12),
      Big(leave == 0 ? 'Ξεκίνα τώρα' : 'Ξεκίνα σε $leave′'),
      Note('$name φτάνει ${athensHm(pickupTime(trip))}.'),
    ],
    if (trip.comeToYou != null && nearPickup(trip))
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Big('$name έρχεται σε σένα, μείνε εκεί.', size: 22),
      ),
    if (sharing) const Note('Ο οδηγός βλέπει πόσο απέχεις από το σημείο.'),
    if (nearPickup(trip)) ...[
      const SizedBox(height: 10),
      RoadButton(
        'Είμαι εκεί',
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  BoardScreen(api: api, trip: trip, driverHere: driverHere),
            ),
          );
          onBack();
        },
      ),
      const SizedBox(height: 8),
      RoadButton('Αργώ 5′', kind: RoadButtonKind.quiet, onPressed: onChat),
    ],
    if (booking != null && trustWindow(trip))
      RoadRow(
        icon: 'BadgeCheck',
        title: 'Έλεγχος ταυτότητας',
        onTap: () => _push(
          context,
          WalletScreen(
            api: api,
            bookingId: booking,
            otherIsDriver: true,
            marked: trip.trustMarked,
          ),
        ),
      ),
  ];
}

/// The same, per passenger, under the driver's timeline.
List<Widget> driverNow(
  BuildContext context, {
  required Api api,
  required TripDetail trip,
  required Participant passenger,
  required VoidCallback onBack,
}) {
  final booking = passenger.bookingId;
  if (booking == null) return const [];
  Widget act(String label, Widget screen) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
    onPressed: () async {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));
      onBack();
    },
    child: Text(label),
  );
  final near = nearPickup(
    trip,
    trip.stops
        .where((s) => s.kind == 'pickup' && s.passengerId == passenger.id)
        .firstOrNull
        ?.at,
  );
  return [
    Wrap(
      spacing: 4,
      children: [
        if (near && passenger.board != null)
          act(
            'Επιβίβαση',
            BoardScreen(api: api, trip: trip, passenger: passenger),
          ),
        if (near && canFetch(passenger))
          act(
            'Έρχομαι εγώ',
            FetchScreen(api: api, tripId: trip.id, passenger: passenger),
          ),
        if (trustWindow(trip))
          act(
            'Έλεγχος ταυτότητας',
            WalletScreen(
              api: api,
              bookingId: booking,
              otherIsDriver: false,
              marked: passenger.trustMarked,
            ),
          ),
      ],
    ),
  ];
}
