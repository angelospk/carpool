import 'package:carpool/core/geo.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const a = LatLon(40.85, 25.9);
  const b = LatLon(40.86, 25.91);

  test('MapPin compares all fields by value', () {
    const first = MapPin(a, PinKind.pickup, label: 'Λιμάνι');
    const same = MapPin(a, PinKind.pickup, label: 'Λιμάνι');
    const different = MapPin(a, PinKind.dropoff, label: 'Λιμάνι');

    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(different));
  });

  test('MapLine compares points deeply and includes style', () {
    final first = MapLine([a, b], LineStyle.route);
    final same = MapLine([const LatLon(40.85, 25.9), const LatLon(40.86, 25.91)], LineStyle.route);
    final different = MapLine([a, b], LineStyle.walk);

    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(different));
  });

  test('MapSpec compares lines and pins deeply', () {
    final first = MapSpec(
      lines: [MapLine([a, b], LineStyle.route)],
      pins: [const MapPin(a, PinKind.pickup, label: 'Λιμάνι')],
    );
    final same = MapSpec(
      lines: [MapLine([const LatLon(40.85, 25.9), const LatLon(40.86, 25.91)], LineStyle.route)],
      pins: [const MapPin(LatLon(40.85, 25.9), PinKind.pickup, label: 'Λιμάνι')],
    );
    final different = MapSpec(lines: first.lines, pins: const []);

    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(different));
  });
}
