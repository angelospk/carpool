import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The rich drawings, kept as the SVG of the prototype. Only objects of the
/// trip get one: a car, a bag, a place.
String _carSideSvg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 60 28">'
    '<path d="M3 20q0-8 9-9l8-8q2-2 5-2h13q3 0 5 2l7 8q8 1 8 6v3q0 2-2 2H5q-2 0-2-2z" fill="$body"/>'
    '<path d="M17 11l5-6h8v6zM33 5h5l6 6H33z" fill="#25344f"/>'
    '<circle cx="15" cy="22" r="5" fill="#0e1726"/><circle cx="46" cy="22" r="5" fill="#0e1726"/>'
    '<circle cx="15" cy="22" r="2" fill="#c9d2df"/><circle cx="46" cy="22" r="2" fill="#c9d2df"/></svg>';

class CarSide extends StatelessWidget {
  const CarSide({super.key, this.width = 60, this.color = '#dc4238'});

  final double width;
  final String color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SvgPicture.string(_carSideSvg(color), width: width),
      );
}

const String _roadScene =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 390 400" preserveAspectRatio="xMidYMin slice">'
    '<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">'
    '<stop offset="0" stop-color="#14305f"/><stop offset="0.45" stop-color="#4a6aa6"/>'
    '<stop offset="0.8" stop-color="#f0b48a"/><stop offset="1" stop-color="#ffd9a0"/></linearGradient></defs>'
    '<rect width="390" height="290" fill="url(#sky)"/>'
    '<path d="M0 238l52-24 46 16 62-34 54 32 58-24 58 28 60-24v92H0z" fill="#5a6c97"/>'
    '<path d="M0 262c70-22 130-6 200-8s120-16 190-2v148H0z" fill="#2c4470"/>'
    '<path d="M0 286c90-18 170-20 236-22 64 2 114 8 154 16v120H0z" fill="#1c3057"/>'
    '<path d="M262 262h10l148 138H110z" fill="#0f1c36"/>'
    '<g fill="#fff" opacity="0.85"><path d="M266 272h2l1 8h-4z"/><path d="M265 292h4l2 14h-8z"/><path d="M262 326h10l4 22h-18z"/><path d="M258 372h18l6 28h-30z"/></g>'
    '<g transform="translate(292 312)"><path d="M6 14l6-12q1-2 4-2h22q3 0 4 2l6 12z" fill="#cfdcf0"/>'
    '<rect x="1" y="13" width="52" height="21" rx="6" fill="#fff"/>'
    '<rect x="4" y="18" width="10" height="6" rx="2" fill="#e5352b"/><rect x="40" y="18" width="10" height="6" rx="2" fill="#e5352b"/>'
    '<rect x="19" y="21" width="16" height="6" rx="1" fill="#b9c6da"/>'
    '<rect x="5" y="32" width="9" height="7" rx="2" fill="#070d1a"/><rect x="40" y="32" width="9" height="7" rx="2" fill="#070d1a"/></g></svg>';

/// Dusk over the road, behind the home sheet.
class RoadSky extends StatelessWidget {
  const RoadSky({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SvgPicture.string(_roadScene, fit: BoxFit.cover, alignment: const Alignment(0, .35)),
      );
}
