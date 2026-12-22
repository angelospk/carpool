import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;

import '../../core/geo.dart';
import '../glyphs.dart';
import '../theme.dart';
import 'map_spec.dart';

/// A drawn map of the spec, with no tiles and no network: faint streets, the
/// roads and the dots. A [MapBuilder], for places where a real map is not
/// wanted, and as the picture behind one that is still loading.
Widget schematicMap(BuildContext context, MapSpec spec) =>
    SchematicMap(spec: spec);

/// The widget behind [schematicMap].
class SchematicMap extends StatelessWidget {
  const SchematicMap({super.key, required this.spec});

  final MapSpec spec;

  static const double _pinSize = 30;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
          final project = _Projection.fit(spec, size);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SchematicPainter(spec, project),
                    isComplex: true,
                  ),
                ),
              ),
              for (final pin in spec.pins)
                if (pin.kind == PinKind.pickup) _pickup(project(pin.at)),
            ],
          );
        },
      ),
    );
  }

  /// The pickup: an amber pin standing on its point, with a soft halo under.
  Widget _pickup(Offset at) => Positioned(
    left: at.dx - _pinSize,
    top: at.dy - _pinSize * 1.5,
    width: _pinSize * 2,
    height: _pinSize * 2,
    child: Stack(
      children: [
        Positioned(
          left: _pinSize - 18,
          top: _pinSize * 1.5 - 18,
          width: 36,
          height: 36,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0x66F5A524), Color(0x00F5A524)],
              ),
            ),
          ),
        ),
        const Positioned(
          left: _pinSize / 2,
          top: _pinSize * 1.5 - _pinSize * 22 / 24,
          child: PinGlyph(
            size: _pinSize,
            color: Ink.amber,
            dot: Ink.night,
            outline: Colors.white,
          ),
        ),
      ],
    ),
  );
}

/// From a point on the earth to a point in the box, fitted so every road and
/// dot shows with a margin.
class _Projection {
  _Projection(this._origin, this._scale, this._offset, this._cos);

  final LatLon _origin;
  final double _scale;
  final Offset _offset;
  final double _cos;

  Offset call(LatLon p) => Offset(
    _offset.dx + (p.lon - _origin.lon) * _cos * _scale,
    _offset.dy - (p.lat - _origin.lat) * _scale,
  );

  static _Projection fit(MapSpec spec, Size size) {
    final points = [
      for (final line in spec.lines) ...line.points,
      for (final pin in spec.pins) pin.at,
    ];
    if (points.isEmpty) {
      return _Projection(const LatLon(0, 0), 1, size.center(Offset.zero), 1);
    }
    var minLat = points.first.lat, maxLat = minLat;
    var minLon = points.first.lon, maxLon = minLon;
    for (final p in points) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    final cos = math.cos((minLat + maxLat) / 2 * math.pi / 180);
    final spanX = (maxLon - minLon) * cos;
    final spanY = maxLat - minLat;
    // Room for the pin's head above its point, and for the tags at the edges.
    const pad = EdgeInsets.fromLTRB(30, 44, 30, 30);
    final room = pad.deflateSize(size);
    double scale;
    if (spanX < 1e-6 && spanY < 1e-6) {
      // One place: about a kilometre across the box.
      scale = math.max(room.width, 1) / 0.012;
    } else {
      scale = math.min(
        spanX < 1e-6 ? double.infinity : math.max(room.width, 1) / spanX,
        spanY < 1e-6 ? double.infinity : math.max(room.height, 1) / spanY,
      );
    }
    final center = Offset(pad.left + room.width / 2, pad.top + room.height / 2);
    final mid = LatLon((minLat + maxLat) / 2, (minLon + maxLon) / 2);
    return _Projection(mid, scale, center, cos);
  }
}

class _SchematicPainter extends CustomPainter {
  _SchematicPainter(this.spec, this.project);

  final MapSpec spec;
  final _Projection project;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Ink.map);
    _streets(canvas, size);
    for (final line in spec.lines) {
      if (line.points.length >= 2) _line(canvas, line);
    }
    for (final pin in spec.pins) {
      if (pin.kind != PinKind.pickup) _dot(canvas, pin);
    }
  }

  /// A faint street grid, the same for every map of the same size.
  void _streets(Canvas canvas, Size size) {
    var seed = 0x51A7E;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed / 0x7FFFFFFF;
    }

    final minor = Paint()
      ..color = const Color(0xFFF7F9FC)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final major = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.18);
    final reach = size.longestSide;
    for (var x = -reach; x < reach; x += 26 + next() * 22) {
      canvas.drawLine(
        Offset(x, -reach),
        Offset(x + (next() - 0.5) * 30, reach),
        minor,
      );
    }
    for (var y = -reach; y < reach; y += 24 + next() * 20) {
      canvas.drawLine(
        Offset(-reach, y),
        Offset(reach, y + (next() - 0.5) * 24),
        minor,
      );
    }
    canvas.restore();

    // Two wider roads crossing the town.
    canvas.drawPath(
      Path()
        ..moveTo(-10, size.height * 0.72)
        ..cubicTo(
          size.width * 0.3,
          size.height * 0.58,
          size.width * 0.6,
          size.height * 0.86,
          size.width + 10,
          size.height * 0.62,
        ),
      major,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width * 0.34, -10)
        ..cubicTo(
          size.width * 0.42,
          size.height * 0.4,
          size.width * 0.26,
          size.height * 0.7,
          size.width * 0.4,
          size.height + 10,
        ),
      major,
    );
  }

  Path _path(List<LatLon> points) {
    final first = project(points.first);
    final path = Path()..moveTo(first.dx, first.dy);
    for (final p in points.skip(1)) {
      final o = project(p);
      path.lineTo(o.dx, o.dy);
    }
    return path;
  }

  void _line(Canvas canvas, MapLine line) {
    final path = _path(line.points);
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (line.style) {
      case LineStyle.route:
        canvas.drawPath(path, stroke(Colors.white, 9));
        canvas.drawPath(path, stroke(Ink.accent, 5));
      case LineStyle.alternative:
        canvas.drawPath(path, stroke(Colors.white, 7));
        canvas.drawPath(path, stroke(Ink.alternative, 4));
      case LineStyle.live:
        canvas.drawPath(path, stroke(Ink.accent.withValues(alpha: 0.7), 2.5));
      case LineStyle.walk:
        _dashed(canvas, path, stroke(Ink.ink, 3));
      case LineStyle.detour:
        _dashed(canvas, path, stroke(Ink.accent, 3));
    }
  }

  /// Round dots along the path, like the real map's `[1, 2]` dash array.
  void _dashed(Canvas canvas, Path path, Paint paint) {
    final w = paint.strokeWidth;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += w * 3) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + w, metric.length)),
          paint,
        );
      }
    }
  }

  void _dot(Canvas canvas, MapPin pin) {
    final at = project(pin.at);
    final white = Paint()..color = Colors.white;
    switch (pin.kind) {
      case PinKind.car:
        canvas.drawCircle(at, 11, white);
        canvas.drawCircle(at, 9, Paint()..color = Ink.ink);
      case PinKind.me:
        canvas.drawCircle(
          at,
          14,
          Paint()..color = Ink.me.withValues(alpha: 0.18),
        );
        canvas.drawCircle(at, 8, white);
        canvas.drawCircle(at, 6, Paint()..color = Ink.me);
      case PinKind.origin:
        canvas.drawCircle(at, 7, Paint()..color = Ink.ink);
        canvas.drawCircle(at, 5, white);
      case PinKind.dropoff:
      case PinKind.destination:
        canvas.drawCircle(at, 8, white);
        canvas.drawCircle(at, 6, Paint()..color = Ink.ink);
      case PinKind.pickup:
        break;
    }
  }

  @override
  bool shouldRepaint(_SchematicPainter old) => old.spec != spec;
}
