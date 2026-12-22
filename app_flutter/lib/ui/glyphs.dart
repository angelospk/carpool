import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;

import 'theme.dart';

/// A car seat seen from the side, drawn from the mockup's 24×24 symbol. A
/// filled seat is taken; an empty one is free.
class SeatGlyph extends StatelessWidget {
  const SeatGlyph({super.key, this.filled = false, this.size = 24, this.color});

  final bool filled;
  final double size;

  /// The stroke; amber when filled and grey when empty, unless given.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final stroke = color ?? (filled ? Ink.amber : Ink.seatOff);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _SeatPainter(stroke, filled ? Ink.amberSoft : null)),
    );
  }
}

class _SeatPainter extends CustomPainter {
  const _SeatPainter(this.stroke, this.fill);

  final Color stroke;
  final Color? fill;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final back = Path()
      ..moveTo(7.5, 3.5)
      ..lineTo(10.7, 3.5)
      ..quadraticBezierTo(11.6, 3.5, 11.7, 4.4)
      ..lineTo(12.6, 13)
      ..lineTo(8.1, 13)
      ..close();
    final cushion = Path()
      ..moveTo(6.5, 13)
      ..lineTo(16, 13)
      ..quadraticBezierTo(18.5, 13, 18.5, 15.5)
      ..lineTo(18.5, 17)
      ..lineTo(6.5, 17)
      ..close();
    final f = fill;
    if (f != null) {
      final paint = Paint()..color = f;
      canvas.drawPath(back, paint);
      canvas.drawPath(cushion, paint);
    }
    final line = _stroke(stroke);
    canvas.drawPath(back, line);
    canvas.drawPath(cushion, line);
    canvas.drawLine(const Offset(8.5, 17), const Offset(8.5, 20.5), line);
    canvas.drawLine(const Offset(16.5, 17), const Offset(16.5, 20.5), line);
  }

  @override
  bool shouldRepaint(_SeatPainter old) => old.stroke != stroke || old.fill != fill;
}

/// A steering wheel, from the mockup's 24×24 symbol.
class WheelGlyph extends StatelessWidget {
  const WheelGlyph({super.key, this.size = 20, this.color = Ink.amber});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: size, child: CustomPaint(painter: _WheelPainter(color)));
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final line = _stroke(color);
    canvas.drawCircle(const Offset(12, 12), 9, line);
    canvas.drawCircle(const Offset(12, 12), 2.2, line);
    canvas.drawPath(
      Path()
        ..moveTo(3.3, 10.3)
        ..cubicTo(8, 9, 16, 9, 20.7, 10.3),
      line,
    );
    canvas.drawLine(const Offset(12, 14.2), const Offset(12, 21), line);
    canvas.drawLine(const Offset(10, 12.5), const Offset(4.5, 16), line);
    canvas.drawLine(const Offset(14, 12.5), const Offset(19.5, 16), line);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.color != color;
}

/// A car seen from the front, on the same 24×24 grid as [SeatGlyph]. A lit
/// car has its headlamps on, with a soft glow round each.
class CarGlyph extends StatelessWidget {
  const CarGlyph({super.key, this.size = 24, this.color = Ink.amber, this.lit = false});

  final double size;
  final Color color;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: size, child: CustomPaint(painter: _CarPainter(color, lit)));
  }
}

class _CarPainter extends CustomPainter {
  const _CarPainter(this.color, this.lit);

  final Color color;
  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final line = _stroke(color);
    // The cabin and windscreen.
    canvas.drawPath(
      Path()
        ..moveTo(6.2, 11)
        ..lineTo(7.9, 6.6)
        ..quadraticBezierTo(8.3, 5.5, 9.5, 5.5)
        ..lineTo(14.5, 5.5)
        ..quadraticBezierTo(15.7, 5.5, 16.1, 6.6)
        ..lineTo(17.8, 11),
      line,
    );
    // The body.
    canvas.drawRRect(
      RRect.fromLTRBR(3.5, 11, 20.5, 17, const Radius.circular(2.2)),
      line,
    );
    // The wheels.
    canvas.drawLine(const Offset(6.5, 17), const Offset(6.5, 19.5), line);
    canvas.drawLine(const Offset(17.5, 17), const Offset(17.5, 19.5), line);
    // The grille.
    canvas.drawLine(const Offset(10.2, 14.4), const Offset(13.8, 14.4), line);
    // The headlamps.
    for (final x in const [7.0, 17.0]) {
      final lamp = Offset(x, 14);
      if (lit) {
        canvas.drawCircle(
          lamp,
          4,
          Paint()
            ..shader = RadialGradient(colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: lamp, radius: 4)),
        );
        canvas.drawCircle(lamp, 1.5, Paint()..color = const Color(0xFFFFE6A8));
      } else {
        canvas.drawCircle(lamp, 1.1, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_CarPainter old) => old.color != color || old.lit != lit;
}

/// A five-pointed star for ratings, on the 24×24 grid. The UI face has no ★.
class StarGlyph extends StatelessWidget {
  const StarGlyph({super.key, this.size = 24, this.color = Ink.amber, this.filled = true});

  final double size;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: size, child: CustomPaint(painter: _StarPainter(color, filled)));
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter(this.color, this.filled);

  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    const center = Offset(12, 12.8);
    const outer = 9.2;
    const inner = 4.1;
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? outer : inner;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    if (filled) canvas.drawPath(star, Paint()..color = color);
    canvas.drawPath(star, _stroke(color));
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.color != color || old.filled != filled;
}

/// A map pin, its tip at the bottom centre of the 24×24 grid.
class PinGlyph extends StatelessWidget {
  const PinGlyph({
    super.key,
    this.size = 24,
    this.color = Ink.amber,
    this.filled = true,
    this.dot = Ink.night,
    this.outline,
  });

  final double size;
  final Color color;
  final bool filled;

  /// The hole in the middle of a filled pin.
  final Color dot;

  /// The edge of a filled pin; [color] when not given.
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _PinPainter(color, filled, dot, outline ?? color)),
    );
  }
}

/// The pin's outline on the 24×24 grid: a round head over a point at (12, 22).
Path pinPath() => Path()
  ..moveTo(12, 22)
  ..cubicTo(12, 22, 5, 15.2, 5, 9.8)
  ..arcToPoint(const Offset(19, 9.8), radius: const Radius.circular(7))
  ..cubicTo(19, 15.2, 12, 22, 12, 22)
  ..close();

class _PinPainter extends CustomPainter {
  const _PinPainter(this.color, this.filled, this.dot, this.outline);

  final Color color;
  final bool filled;
  final Color dot;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final pin = pinPath();
    if (filled) {
      canvas.drawPath(pin, Paint()..color = color);
      canvas.drawPath(pin, _stroke(outline));
      canvas.drawCircle(const Offset(12, 9.8), 2.6, Paint()..color = dot);
    } else {
      final line = _stroke(color);
      canvas.drawPath(pin, line);
      canvas.drawCircle(const Offset(12, 9.8), 2.4, line);
    }
  }

  @override
  bool shouldRepaint(_PinPainter old) =>
      old.color != color || old.filled != filled || old.dot != dot || old.outline != outline;
}

/// A road from a ring to a dot, turning twice: «Διαδρομές μου».
class RouteGlyph extends StatelessWidget {
  const RouteGlyph({super.key, this.size = 24, this.color = Ink.night, this.filled = false});

  final double size;
  final Color color;

  /// The destination as a solid dot rather than a ring.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: size, child: CustomPaint(painter: _RoutePainter(color, filled)));
  }
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.color, this.filled);

  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final line = _stroke(color);
    canvas.drawCircle(const Offset(6, 5.5), 2.3, line);
    canvas.drawPath(
      Path()
        ..moveTo(6, 7.8)
        ..lineTo(6, 9.6)
        ..quadraticBezierTo(6, 12, 8.4, 12)
        ..lineTo(15.6, 12)
        ..quadraticBezierTo(18, 12, 18, 14.4)
        ..lineTo(18, 16.2),
      line,
    );
    if (filled) canvas.drawCircle(const Offset(18, 18.5), 2.9, Paint()..color = color);
    canvas.drawCircle(const Offset(18, 18.5), 2.3, line);
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.color != color || old.filled != filled;
}

Paint _stroke(Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = 1.8
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
