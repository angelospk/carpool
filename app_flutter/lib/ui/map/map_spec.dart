import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/geo.dart';

/// What a dot on the map means.
enum PinKind { car, pickup, dropoff, me, origin, destination }

/// What a road on the map means.
enum LineStyle { route, alternative, walk, detour, live }

/// One dot on the map.
class MapPin {
  const MapPin(this.at, this.kind, {this.label});

  final LatLon at;
  final PinKind kind;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is MapPin && other.at == at && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(at, kind, label);
}

/// One road on the map, in order.
class MapLine {
  const MapLine(this.points, this.style);

  final List<LatLon> points;
  final LineStyle style;

  @override
  bool operator ==(Object other) =>
      other is MapLine && listEquals(other.points, points) && other.style == style;

  @override
  int get hashCode => Object.hash(Object.hashAll(points), style);
}

/// Everything a screen wants drawn: roads first, dots over them.
class MapSpec {
  const MapSpec({this.lines = const [], this.pins = const []});

  final List<MapLine> lines;
  final List<MapPin> pins;

  @override
  bool operator ==(Object other) =>
      other is MapSpec && listEquals(other.lines, lines) && listEquals(other.pins, pins);

  @override
  int get hashCode => Object.hash(Object.hashAll(lines), Object.hashAll(pins));
}

/// A map of this spec, built by the screen that shows it.
typedef MapBuilder = Widget Function(BuildContext context, MapSpec spec);
