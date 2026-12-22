import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;

import 'theme.dart';

enum SceneMood { night, dawn }

/// A deterministic road illustration drawn in a 360×200 design box.
class RoadScene extends StatelessWidget {
  const RoadScene({
    super.key,
    this.mood = SceneMood.dawn,
    this.car = false,
    this.aspect = 360 / 200,
  });

  final SceneMood mood;
  final bool car;
  final double aspect;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: aspect,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: RoadScenePainter(mood: mood, car: car),
          isComplex: true,
          willChange: false,
        ),
      ),
    ),
  );
}

class RoadScenePainter extends CustomPainter {
  const RoadScenePainter({this.mood = SceneMood.dawn, this.car = false});

  final SceneMood mood;
  final bool car;
  static const double _width = 360;
  static const double _height = 200;
  static const double _horizon = 118;

  bool get _isDawn => mood == SceneMood.dawn;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = math.min(size.width / _width, size.height / _height);
    final offset = Offset(
      (size.width - _width * scale) / 2,
      (size.height - _height * scale) / 2,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    _sky(canvas);
    _stars(canvas);
    if (_isDawn) {
      _dawnLight(canvas);
    } else {
      _moon(canvas);
    }
    _ridge(canvas, far: true);
    if (_isDawn) _haze(canvas);
    _ridge(canvas, far: false);
    _road(canvas);
    if (car) _car(canvas);
    canvas.restore();
  }

  void _sky(Canvas canvas) {
    final rect = const Rect.fromLTWH(0, 0, _width, _horizon);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _isDawn
              ? const [Ink.night2, Color(0xFF6B5A6E), Color(0xFFF3B65A)]
              : const [Ink.night, Ink.night2, Color(0xFF2A3550)],
          stops: const [0, .55, 1],
        ).createShader(rect),
    );
  }

  void _stars(Canvas canvas) {
    // Fixed values keep screenshots and reduced-motion frames stable.
    const stars = <(double, double, double, double)>[
      (18, 19, .8, .70),
      (43, 48, 1.1, .58),
      (72, 15, .55, .82),
      (101, 34, .9, .48),
      (128, 9, .65, .75),
      (151, 56, .8, .42),
      (177, 24, .55, .74),
      (206, 44, 1.0, .58),
      (228, 12, .65, .8),
      (251, 61, .8, .45),
      (278, 26, .95, .63),
      (304, 53, .65, .55),
      (333, 17, .8, .72),
      (347, 69, .55, .40),
    ];
    final paint = Paint();
    for (final (x, y, radius, alpha) in stars) {
      paint.color = Colors.white.withValues(alpha: alpha * (_isDawn ? .72 : 1));
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  void _dawnLight(Canvas canvas) {
    const center = Offset(180, 118);
    final glow = Rect.fromCircle(center: center, radius: 90);
    canvas.drawCircle(
      center,
      90,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x66FFD58A), Color(0x25FFD58A), Color(0x00FFD58A)],
          stops: [0, .48, 1],
        ).createShader(glow),
    );
    canvas.drawCircle(center, 26, Paint()..color = const Color(0xFFFFD58A));
  }

  void _moon(Canvas canvas) {
    const center = Offset(292, 38);
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: center, radius: 14)),
      Path()..addOval(
        Rect.fromCircle(center: center + const Offset(6, -4), radius: 13),
      ),
    );
    canvas.drawPath(moon, Paint()..color = const Color(0xFFF6E7C1));
  }

  void _ridge(Canvas canvas, {required bool far}) {
    final path = Path()..moveTo(0, far ? 108 : 113);
    final points = far
        ? const [
            (0.13, 98.0),
            (0.28, 109.0),
            (0.43, 93.0),
            (0.58, 105.0),
            (0.74, 96.0),
            (0.9, 109.0),
            (1.0, 101.0),
          ]
        : const [
            (0.0, 111.0),
            (0.14, 104.0),
            (0.3, 113.0),
            (0.47, 106.0),
            (0.64, 112.0),
            (0.8, 103.0),
            (1.0, 112.0),
          ];
    for (final (fraction, y) in points) {
      path.quadraticBezierTo(
        fraction * _width - 16,
        y,
        fraction * _width,
        y + 2,
      );
    }
    path
      ..lineTo(_width, _horizon)
      ..lineTo(0, _horizon)
      ..close();
    final color = far
        ? (_isDawn ? const Color(0xFF2A3550) : const Color(0xFF16233A))
        : (_isDawn ? const Color(0xFF1A2740) : Ink.night);
    canvas.drawPath(path, Paint()..color = color);
  }

  void _haze(Canvas canvas) {
    const rect = Rect.fromLTWH(0, 106, _width, 18);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00F5A524), Color(0x33F5A524), Color(0x00F5A524)],
        ).createShader(rect),
    );
  }

  void _road(Canvas canvas) {
    canvas.drawRect(
      const Rect.fromLTWH(0, _horizon, _width, _height - _horizon),
      Paint()..color = Ink.night,
    );
    final road = Path()
      ..moveTo(177, _horizon)
      ..lineTo(183, _horizon)
      ..lineTo(290, _height)
      ..lineTo(70, _height)
      ..close();
    final rect = const Rect.fromLTWH(70, _horizon, 220, _height - _horizon);
    canvas.drawPath(
      road,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF26395A), Ink.night2],
        ).createShader(rect),
    );
    final edge = Paint()
      ..color = const Color(0x2EFFFFFF)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      const Offset(177, _horizon),
      const Offset(70, _height),
      edge,
    );
    canvas.drawLine(
      const Offset(183, _horizon),
      const Offset(290, _height),
      edge,
    );
    final dash = Paint()
      ..color = const Color(0xCFF5A524)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final t = (i + 1) / 8;
      final y = _horizon + 82 * math.pow(t, 1.6).toDouble();
      final length = 2.0 + 8.0 * t;
      dash.strokeWidth = 1.0 + 1.5 * t;
      canvas.drawLine(Offset(180, y), Offset(180, y + length), dash);
    }
  }

  void _car(Canvas canvas) {
    const bottom = 187.0;
    final body = Paint()..color = Ink.night;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(180, 190), width: 42, height: 7),
      Paint()..color = const Color(0x66000000),
    );
    final cone = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [Color(0x59FFE6A8), Color(0x00FFE6A8)],
      ).createShader(const Rect.fromLTWH(154, 118, 52, 62));
    final beams = Path()
      ..moveTo(164, 179)
      ..lineTo(196, 179)
      ..lineTo(184, 120)
      ..lineTo(180, 120)
      ..close();
    canvas.drawPath(beams, cone);
    canvas.drawRRect(
      RRect.fromLTRBR(155, 172, 205, bottom, const Radius.circular(5)),
      body,
    );
    canvas.drawPath(
      Path()
        ..moveTo(163, 172)
        ..lineTo(168, 160)
        ..quadraticBezierTo(169, 158, 172, 158)
        ..lineTo(188, 158)
        ..quadraticBezierTo(191, 158, 192, 160)
        ..lineTo(197, 172)
        ..close(),
      body,
    );
    canvas.drawPath(
      Path()
        ..moveTo(168, 170)
        ..lineTo(171, 161)
        ..lineTo(189, 161)
        ..lineTo(192, 170)
        ..close(),
      Paint()..color = const Color(0xFF2A3D5E),
    );
    final glow = Paint()
      ..color = const Color(0x99FF5A4E)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final tail = Paint()..color = const Color(0xFFFF5A4E);
    for (final x in const [168.0, 192.0]) {
      canvas.drawRRect(
        RRect.fromLTRBR(x - 5, 173, x + 5, 177, const Radius.circular(1.5)),
        glow,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(x - 4, 173, x + 4, 177, const Radius.circular(1.5)),
        tail,
      );
    }
  }

  @override
  bool shouldRepaint(RoadScenePainter old) =>
      old.mood != mood || old.car != car;
}
