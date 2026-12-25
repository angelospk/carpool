import 'package:flutter/material.dart';

import '../road/widgets.dart';

/// The four circles, inner first, as the prototype names them.
const List<String> layerNames = [
  'Αγαπημένοι',
  'Οι ομάδες μου',
  'Όλοι στην εφαρμογή',
  'Και εκτός εφαρμογής',
];

/// «αγαπημένοι και ομάδες»: who is inside the circle that ends at [layer].
String layerPeople(int layer) => switch (layer) {
      1 => 'αγαπημένοι',
      2 => 'αγαπημένοι και ομάδες',
      3 => 'όλοι στην εφαρμογή',
      _ => 'όλοι, και εκτός εφαρμογής',
    };

/// The offer's row: who sees the car.
String seenLine(int layer) => switch (layer) {
      1 => 'Το βλέπουν αγαπημένοι',
      2 => 'Το βλέπουν αγαπημένοι και ομάδες',
      3 => 'Το βλέπουν όλοι στην εφαρμογή',
      _ => 'Το βλέπουν και εκτός εφαρμογής',
    };

/// The search's row: whose cars are looked at.
String findLine(int layer) => switch (layer) {
      1 => 'Ψάχνω σε αγαπημένους',
      2 => 'Ψάχνω σε αγαπημένους και ομάδες',
      3 => 'Ψάχνω σε όλους στην εφαρμογή',
      _ => 'Ψάχνω και σε οδηγούς επισκέπτες',
    };

const _fills = [Color(0xFF0B4FB3), Color(0xFF4A7FD0), Color(0xFFA9C4EC), Color(0xFFE7EFFB)];
const _scales = [.4, .6, .8, 1.0];

/// The onion, filled as far as [layer].
class Onion extends StatelessWidget {
  const Onion(this.layer, {super.key, this.height = 140});

  final int layer;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(height * 216 / 212, height),
          painter: _OnionPainter(layer),
        ),
      );
}

class _OnionPainter extends CustomPainter {
  const _OnionPainter(this.layer);

  final int layer;

  static final Path _shape = Path()
    ..moveTo(0, -112)
    ..cubicTo(6, -84, 36, -80, 66, -54)
    ..cubicTo(108, -16, 96, 58, 52, 82)
    ..quadraticBezierTo(0, 104, -52, 82)
    ..cubicTo(-96, 58, -108, -16, -66, -54)
    ..cubicTo(-36, -80, -6, -84, 0, -112)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.height / 212;
    canvas.translate(size.width / 2, 118 * unit);
    canvas.scale(unit);
    for (var k = 3; k >= 0; k--) {
      final open = k < layer;
      final path = _shape.transform(
          Matrix4.diagonal3Values(_scales[k], _scales[k], 1).storage);
      canvas.drawPath(path, Paint()..color = open ? _fills[k] : Colors.white);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 / unit
        ..color = open ? Colors.white : const Color(0xFFA9B5C6);
      if (open) {
        canvas.drawPath(path, stroke);
        continue;
      }
      for (final metric in path.computeMetrics()) {
        for (var at = 0.0; at < metric.length; at += 11 / unit) {
          canvas.drawPath(metric.extractPath(at, at + 5 / unit), stroke);
        }
      }
    }
    final white = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(0, -2), 7, white);
    canvas.drawPath(
      Path()
        ..moveTo(-12, 18)
        ..quadraticBezierTo(-12, 5, 0, 5)
        ..quadraticBezierTo(12, 5, 12, 18)
        ..close(),
      white,
    );
  }

  @override
  bool shouldRepaint(_OnionPainter old) => old.layer != layer;
}

/// A row that switches something, the whole row tappable.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    this.icon,
    required this.title,
    this.sub,
    required this.value,
    required this.onChanged,
  });

  final String? icon;
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: RoadRow(
            icon: icon,
            title: title,
            sub: sub,
            trailing: Switch(value: value, onChanged: onChanged),
          ),
        ),
      );
}
