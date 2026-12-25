import '../../core/athens_time.dart';
import '../../data/models.dart';

/// What the safety contact reads. No article before a name, as which one is
/// right would say a gender.
String safetyMessage({
  required String me,
  required TripDetail trip,
  required bool passenger,
  String? link,
}) {
  String first(String name) => name.trim().split(RegExp(r'\s+')).first;
  final driver = trip.driver;
  final car = [driver.carColor, driver.carModel, driver.carPlate]
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .join(' ');
  final minutes = trip.routeMin;
  final departs = trip.summary.departEarliest;
  return [
    '${first(me)} πάει ${trip.summary.destinationLabel}'
        '${passenger ? ' με ${first(driver.name)}' : ''}'
        '${car.isEmpty ? '' : ', $car'}.',
    if (minutes != null) 'Φτάνει ${athensHm(departs.add(Duration(minutes: minutes)))}.',
    if (link != null && link.isNotEmpty) 'Δες πού είναι: $link',
  ].join(' ');
}
