import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'identity.dart';
import 'phone_screen.dart';

/// The first screen with nobody signed in: two roads becoming one.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.api,
    this.identity = appIdentity,
  });

  final Api api;
  final IdentitySource identity;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ride = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ride.value = 1;
    } else if (!_started) {
      _ride.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _ride.dispose();
    super.dispose();
  }

  void _start() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PhoneScreen(api: widget.api, identity: widget.identity),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF0B4FB3);
    return Theme(
      data: roadTheme(Brightness.light).copyWith(scaffoldBackgroundColor: blue),
      child: Scaffold(
        body: SafeArea(
          child: Container(
            margin: const EdgeInsets.all(10),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 4),
              borderRadius: BorderRadius.circular(31),
            ),
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        children: [
                          const SizedBox(height: 24),
                          ExcludeSemantics(
                            child: SizedBox(
                              height: (box.maxHeight * .46).clamp(180, 326),
                              child: FittedBox(
                                child: CustomPaint(
                                  size: const Size(322, 326),
                                  painter: _Merge(_ride),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Κάποιος πάει ήδη εκεί που πας',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 36,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            RoadButton(
                              'Ξεκίνα',
                              kind: RoadButtonKind.white,
                              onPressed: _start,
                            ),
                            TextButton(
                              onPressed: _start,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size(64, 48),
                                textStyle: const TextStyle(
                                  fontFamily: Road.sans,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: const Text('Έχω λογαριασμό'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The prototype's drawing: the car and the person go up their own roads, the
/// person gets in, and the car goes on. In the SVG's `-11 4 322 326` box.
class _Merge extends CustomPainter {
  _Merge(this.ride) : super(repaint: ride);

  final Animation<double> ride;

  static final Path _arrow = Path()
    ..moveTo(150, 4)
    ..relativeLineTo(56, 70)
    ..relativeLineTo(-34, 0)
    ..relativeLineTo(0, 76)
    ..relativeCubicTo(0, 56, 90, 64, 90, 146)
    ..relativeLineTo(0, 34)
    ..relativeLineTo(-44, 0)
    ..relativeLineTo(0, -34)
    ..relativeCubicTo(0, -46, -46, -58, -68, -88)
    ..relativeCubicTo(-22, 30, -68, 42, -68, 88)
    ..relativeLineTo(0, 34)
    ..lineTo(38, 330)
    ..relativeLineTo(0, -34)
    ..relativeCubicTo(0, -82, 90, -90, 90, -146)
    ..lineTo(128, 74)
    ..lineTo(94, 74)
    ..close();

  static Path _lane(double fromX) => Path()
    ..moveTo(fromX, 300)
    ..cubicTo(fromX, 225, 150, 215, 150, 150)
    ..lineTo(150, 96);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(11, -4);
    canvas.drawPath(_arrow, Paint()..color = Colors.white);

    // 300 ms still, 1200 ms up to the meeting, then 700 ms on together.
    final ms = ride.value * 2200;
    final meet = Curves.easeInOut.transform(((ms - 300) / 1200).clamp(0, 1));
    final on = Curves.easeInOut.transform(((ms - 1500) / 700).clamp(0, 1));
    final aboard = ((meet - .82) / .18).clamp(0.0, 1.0);
    final a = _lane(60).computeMetrics().first;
    final b = _lane(240).computeMetrics().first;

    if (aboard < 1) {
      final at = _at(b, .02 + meet * .5);
      canvas.save();
      canvas.translate(at.position.dx, at.position.dy);
      final person = Paint()
        ..color = Road.inkLight.withValues(alpha: 1 - aboard);
      canvas.drawCircle(const Offset(0, -8), 8, person);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          -13,
          -1,
          13,
          16,
          topLeft: const Radius.circular(12),
          topRight: const Radius.circular(12),
        ),
        person,
      );
      canvas.restore();
    }

    final at = _at(a, ms > 1500 ? .52 + on * .42 : .02 + meet * .5);
    canvas.save();
    canvas.translate(at.position.dx, at.position.dy);
    canvas.rotate(at.turn);
    void box(double x, double y, double w, double h, double r, Color c) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          Paint()..color = c,
        );
    box(-16, -27, 32, 54, 10, Road.inkLight);
    box(-11, -14, 22, 11, 3, const Color(0xFF9FB8DD));
    box(-11, 11, 22, 7, 3, const Color(0xFF9FB8DD));
    box(-13, -26, 8, 6, 3, Road.yellow);
    box(5, -26, 8, 6, 3, Road.yellow);
    canvas.drawCircle(
      const Offset(0, 4),
      4.5,
      Paint()..color = Road.yellow.withValues(alpha: aboard),
    );
    canvas.restore();
  }

  /// The point a share [t] of the way along, and the turn of a car drawn
  /// nose up.
  static ({Offset position, double turn}) _at(PathMetric path, double t) {
    final tangent = path.getTangentForOffset(path.length * t)!;
    return (
      position: tangent.position,
      turn: tangent.vector.direction + 1.5707963267948966,
    );
  }

  @override
  bool shouldRepaint(_Merge old) => false;
}
