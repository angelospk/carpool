import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const _island = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 390 200">'
    '<rect width="390" height="200" fill="#bfe0f5"/><circle cx="314" cy="52" r="26" fill="#fff"/>'
    '<path d="M40 130l72-62 38 18 56-62 46 46 34-12 74 72z" fill="#47705f"/>'
    '<path d="M206 24l46 46 34-12 74 72H220z" fill="#355a4b"/>'
    '<rect y="128" width="390" height="72" fill="#2b7fb8"/>'
    '<path d="M24 154h72M150 146h64M282 158h70M80 180h80M226 178h74" stroke="#8cc4e6" stroke-width="4" stroke-linecap="round"/>'
    '</svg>';

/// The needle searches, stops, and the place shows behind it.
class RadarScene extends StatelessWidget {
  const RadarScene({super.key});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 390 / 200,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SvgPicture.string(_island, fit: BoxFit.cover),
              Align(
                alignment: const Alignment(-.6, -.35),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: still ? 1 : 0, end: 1),
                  duration: still ? Duration.zero : const Duration(milliseconds: 1500),
                  builder: (context, t, _) => CustomPaint(
                    size: const Size.square(68),
                    painter: _Compass(
                        (42 + (1 - t) * (1 - t) * -420 + math.sin(t * 14) * 26 * (1 - t)) *
                            math.pi /
                            180),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Compass extends CustomPainter {
  const _Compass(this.angle);

  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width / 2, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      size.width / 2 - 6,
      Paint()
        ..color = const Color(0xFF0E1726)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.drawPath(Path()..addPolygon(const [Offset(0, -22), Offset(7, 0), Offset(-7, 0)], true),
        Paint()..color = const Color(0xFFDC4238));
    canvas.drawPath(Path()..addPolygon(const [Offset(0, 22), Offset(7, 0), Offset(-7, 0)], true),
        Paint()..color = const Color(0xFF0E1726));
  }

  @override
  bool shouldRepaint(_Compass old) => old.angle != angle;
}
