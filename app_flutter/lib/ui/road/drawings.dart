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

/// The things of a trip, as the prototype draws them.
const Map<String, String> thingSvg = {
  'pack':
      '<svg xmlns="http://www.w3.org/2000/svg" width="44" height="52" viewBox="0 0 44 52"><path d="M15 9V6q0-5 7-5t7 5v3" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="4" y="7" width="36" height="44" rx="13" fill="#4a7fd0"/><rect x="9" y="28" width="26" height="17" rx="5" fill="#0b4fb3"/><rect x="14" y="17" width="16" height="3" rx="1.500" fill="#fff"/></svg>',
  'carry':
      '<svg xmlns="http://www.w3.org/2000/svg" width="46" height="68" viewBox="0 0 46 68"><path d="M14 16V2h18v14" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="2" y="14" width="42" height="48" rx="7" fill="#e79a4c"/><path d="M13 21v34M23 21v34M33 21v34" stroke="#c27a30" stroke-width="3"/><circle cx="10" cy="64" r="4" fill="#0e1726"/><circle cx="36" cy="64" r="4" fill="#0e1726"/></svg>',
  'suit':
      '<svg xmlns="http://www.w3.org/2000/svg" width="60" height="92" viewBox="0 0 60 92"><path d="M19 18V2h22v16" stroke="#0e1726" stroke-width="3.500" fill="none"/><rect x="2" y="16" width="56" height="69" rx="8" fill="#1f8a78"/><path d="M15 25v51M30 25v51M45 25v51" stroke="#166b5d" stroke-width="3.500"/><circle cx="12" cy="87" r="5" fill="#0e1726"/><circle cx="48" cy="87" r="5" fill="#0e1726"/></svg>',
  'box':
      '<svg xmlns="http://www.w3.org/2000/svg" width="84" height="80" viewBox="0 0 84 80"><rect x="2" y="2" width="80" height="78" rx="3" fill="#c99b68"/><path d="M2 24h80" stroke="#a87c4b" stroke-width="3"/><rect x="33" y="2" width="18" height="34" fill="#e6c79f"/></svg>',
  'cage':
      '<svg xmlns="http://www.w3.org/2000/svg" width="66" height="50" viewBox="0 0 66 50"><path d="M24 9V3h18v6" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="2" y="8" width="62" height="40" rx="9" fill="#8a97ab"/><rect x="11" y="16" width="44" height="25" rx="5" fill="#0e1726"/><path d="M23 41V26l4-6 4 5h5l4-5 4 6v15z" fill="#e79a4c"/><circle cx="30" cy="31" r="1.800" fill="#0e1726"/><circle cx="38" cy="31" r="1.800" fill="#0e1726"/><path d="M19 16v25M48 16v25" stroke="#c9d2df" stroke-width="2"/></svg>',
  'dog':
      '<svg xmlns="http://www.w3.org/2000/svg" width="84" height="68" viewBox="0 0 84 68"><path d="M10 30q-8-6-5-16" stroke="#8a5a34" stroke-width="6" stroke-linecap="round" fill="none"/><path d="M8 30q0-6 8-6h34l6-16q2-5 8-4l10 5q8 2 7 8-1 5-11 5l-4 16v28h-9V46H24v20h-9V46q-7-6-7-16z" fill="#8a5a34"/><path d="M58 5q-8 2-6 15l7-3z" fill="#5f3b1f"/><circle cx="68" cy="12" r="2" fill="#0e1726"/><circle cx="80" cy="14" r="2.500" fill="#0e1726"/></svg>',
  'cat':
      '<svg xmlns="http://www.w3.org/2000/svg" width="60" height="68" viewBox="0 0 60 68"><path d="M46 60q14-4 10-22" stroke="#e79a4c" stroke-width="6" stroke-linecap="round" fill="none"/><path d="M12 6l9 7q7-2 14 0l9-7v18q0 7-6 11 10 9 10 29H8q0-20 10-29-6-4-6-11z" fill="#e79a4c"/><circle cx="22" cy="22" r="2" fill="#0e1726"/><circle cx="34" cy="22" r="2" fill="#0e1726"/><path d="M26 28h4" stroke="#0e1726" stroke-width="2" stroke-linecap="round"/></svg>',
};

class ThingPicture extends StatelessWidget {
  const ThingPicture(this.name, {super.key, this.scale = 1});

  final String name;
  final double scale;

  static const Map<String, double> _width = {
    'pack': 44, 'carry': 46, 'suit': 60, 'box': 84, 'cage': 66, 'dog': 84, 'cat': 60,
  };

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SvgPicture.string(thingSvg[name]!, width: _width[name]! * scale),
      );
}
