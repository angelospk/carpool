import '../../core/athens_time.dart';
import '../../core/geo.dart';
import '../../data/models.dart';

bool _live(TripDetail trip) =>
    trip.status != 'cancelled' && trip.status != 'completed';

bool _within(DateTime from, DateTime to) {
  final now = clock().toUtc();
  return !now.isBefore(from.toUtc()) && !now.isAfter(to.toUtc());
}

DateTime pickupTime(TripDetail trip) =>
    trip.myPickup?.at ?? trip.pickupAt ?? trip.departEarliest;

/// From an hour before the car comes until two hours after: boarding time.
/// [pickup] is one passenger's, for the driver's list.
bool nearPickup(TripDetail trip, [DateTime? pickup]) {
  final at = pickup ?? pickupTime(trip);
  return _live(trip) &&
      _within(
        at.subtract(const Duration(hours: 1)),
        at.add(const Duration(hours: 2)),
      );
}

/// The server takes a check from an hour before leaving to a day after.
bool trustWindow(TripDetail trip) =>
    trip.status != 'cancelled' &&
    _within(
      trip.departEarliest.subtract(const Duration(hours: 1)),
      trip.departEarliest.add(const Duration(hours: 24)),
    );

/// Minutes until it is time to set off on foot, or null when the phone does
/// not say where it is, or it is not soon.
int? leaveInMinutes(TripDetail trip, LatLon? me) {
  final point = trip.myPickup?.point;
  if (me == null || point == null || !nearPickup(trip)) return null;
  final left =
      pickupTime(trip).toUtc().difference(clock().toUtc()).inMinutes -
      walkMinutes(metersBetween(me, point));
  return left >= 0 && left <= 60 ? left : null;
}
