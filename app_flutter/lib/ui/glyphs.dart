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

Paint _stroke(Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = 1.8
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
