import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../data/models.dart';
import 'guide/guide_screen.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// What the trunk screen answers: the places, and whether the back seats are
/// down, which leaves one seat for people.
class Trunk {
  const Trunk(this.items, {this.seatsDown = false});

  final LuggageItems items;
  final bool seatsDown;
}

/// The most places the server takes, over all sizes.
const int _mostPlaces = 8;

String _some(int n, {required bool feminine}) => switch (n) {
      1 => feminine ? 'Μία' : 'Ένα',
      2 => 'Δύο',
      3 => feminine ? 'Τρεις' : 'Τρία',
      4 => feminine ? 'Τέσσερις' : 'Τέσσερα',
      _ => '$n',
    };

/// «Μία βαλίτσα, δύο μικρές».
String trunkSummary(LuggageItems? i) {
  if (i == null) return 'Τι χωράει;';
  final parts = [
    if (i.suitcases > 0)
      '${_some(i.suitcases, feminine: true)} ${i.suitcases == 1 ? 'βαλίτσα' : 'βαλίτσες'}',
    if (i.cabins > 0)
      '${_some(i.cabins, feminine: true)} ${i.cabins == 1 ? 'μικρή' : 'μικρές'}',
    if (i.bulky > 0)
      '${_some(i.bulky, feminine: false)} ${i.bulky == 1 ? 'ογκώδες' : 'ογκώδη'}',
  ];
  if (parts.isEmpty) return 'Δεν χωράνε αποσκευές';
  final all = parts.join(', ');
  return '${all[0]}${all.substring(1).toLowerCase()}';
}

const Map<String, double> _width = {'s': 78, 'c': 56, 'b': 88};

const Map<String, String> _art = {
  's': '<path d="M28-82v-16h22v16" stroke="#0a1222" stroke-width="4" fill="none"/>'
      '<rect y="-84" width="78" height="84" rx="9" fill="#1f8a78"/>'
      '<path d="M18-74v64M39-74v64M60-74v64" stroke="#166b5d" stroke-width="4"/>',
  'c': '<rect y="-38" width="56" height="38" rx="7" fill="#e79a4c"/>'
      '<path d="M14-31v24M28-31v24M42-31v24" stroke="#c27a30" stroke-width="3.5"/>',
  'b': '<rect y="-76" width="88" height="76" rx="3" fill="#c99b68"/>'
      '<path d="M0-54h88" stroke="#a87c4b" stroke-width="3"/>'
      '<rect x="35" y="-76" width="18" height="34" fill="#e6c79f"/>',
};

/// Shelf packing: one row of boot, and a second behind it when the seats are
/// down. Null when the lid would not close.
List<List<(List<String>, double)>>? _pack(int s, int c, int b, bool down) {
  final columns = [
    for (var i = 0; i < s; i++) ['s'],
    for (var i = 0; i < b; i++) ['b'],
    for (var i = 0; i < c; i += 2) c - i > 1 ? ['c', 'c'] : ['c'],
  ];
  final rows = <List<(List<String>, double)>>[[], []];
  final used = [0.0, 0.0];
  for (final column in columns) {
    final w = _width[column.first]!;
    final row = used[0] + w <= 196 ? 0 : (down && used[1] + w <= 196 ? 1 : -1);
    if (row < 0) return null;
    rows[row].add((column, used[row]));
    used[row] += w + 4;
  }
  return rows;
}

String _car(List<List<(List<String>, double)>> rows, bool down) {
  String row(List<(List<String>, double)> columns) {
    if (columns.isEmpty) return '';
    final last = columns.last;
    final off = 160 - (last.$2 + _width[last.$1.first]!) / 2;
    return [
      for (final (column, x) in columns)
        for (final (level, kind) in column.indexed)
          '<g transform="translate(${off + x} ${204 - level * 39})">${_art[kind]}</g>',
    ].join();
  }

  final seats = down
      ? '<rect x="76" y="119" width="168" height="5" fill="#33456a"/>'
      : '<path d="M84 84h152l8 40H76z" fill="#33456a"/>'
          '<path d="M134 84v40M186 84v40" stroke="#16233c" stroke-width="4"/>';
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 -10 320 272">'
      '<ellipse cx="160" cy="252" rx="150" ry="9" fill="#b9c8dc"/>'
      '<rect x="34" y="212" width="44" height="42" rx="9" fill="#0e1726"/>'
      '<rect x="242" y="212" width="44" height="42" rx="9" fill="#0e1726"/>'
      '<path d="M58 70 42 128v42h236v-42l-16-58z" fill="#a8281f"/>'
      '<path d="M74 72h172l16 56v78H58v-78z" fill="#16233c"/>'
      '$seats'
      '<g transform="translate(40 6) scale(.75)">${row(rows[1])}</g>'
      '${row(rows[0])}'
      '<path d="M62 66l10 34M258 66l-10 34" stroke="#8794a8" stroke-width="5" stroke-linecap="round"/>'
      '<path d="M46 14q2-8 14-9 100-7 200 0 12 1 14 9l-10 54q-104-10-208 0z" fill="#dc4238"/>'
      '<path d="M74 17q86-7 172 0l-6 31q-80-7-160 0z" fill="#25344f"/>'
      '<path d="M30 128q0-10 12-10h16v86h204v-86h16q12 0 12 10v86q0 12-12 12H42q-12 0-12-12z" fill="#dc4238"/>'
      '<rect x="33" y="130" width="21" height="50" rx="7" fill="#8f1d16"/>'
      '<rect x="266" y="130" width="21" height="50" rx="7" fill="#8f1d16"/>'
      '<rect x="37" y="136" width="13" height="16" rx="5" fill="#ff8a7a"/>'
      '<rect x="270" y="136" width="13" height="16" rx="5" fill="#ff8a7a"/>'
      '<rect x="26" y="206" width="268" height="17" rx="6" fill="#a8281f"/>'
      '</svg>';
}

/// «Τι χωράει σήμερα;»: the boot fills as the numbers go up, and says when the
/// lid would not close.
class TrunkScreen extends StatefulWidget {
  const TrunkScreen({super.key, this.initial, this.seatsDown = false});

  final LuggageItems? initial;
  final bool seatsDown;

  @override
  State<TrunkScreen> createState() => _TrunkScreenState();
}

class _TrunkScreenState extends State<TrunkScreen> {
  late int _s = widget.initial?.suitcases ?? 1;
  late int _c = widget.initial?.cabins ?? 2;
  late int _b = widget.initial?.bulky ?? 0;
  late bool _down = widget.seatsDown;
  String? _refused;

  /// What the drawing shows: a route may hold more than it can draw.
  List<List<(List<String>, double)>> get _rows =>
      _pack(_s, _c, _b, _down) ?? _pack(_s, _c, _b, true) ?? const [[], []];

  void _set(int s, int c, int b, String name) {
    final grows = s + c + b > _s + _c + _b;
    if (grows && (s + c + b > _mostPlaces || _pack(s, c, b, _down) == null)) {
      setState(() => _refused = 'Δεν χωράει $name'
          '${_down ? '' : '. Με τα καθίσματα κάτω ίσως χωρέσει'}');
      return;
    }
    setState(() {
      _s = s;
      _c = c;
      _b = b;
      _refused = null;
    });
  }

  void _fold(bool down) {
    if (!down && _pack(_s, _c, _b, false) == null) {
      setState(() => _refused = 'Βγάλε κάτι πρώτα, για να σηκωθούν');
      return;
    }
    setState(() {
      _down = down;
      _refused = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget line(String title, int value, String less, String more, ValueChanged<int> set) =>
        RoadRow(
          title: title,
          trailing: RoadStepper(
            value: value,
            min: 0,
            max: _mostPlaces,
            less: less,
            more: more,
            onChanged: set,
          ),
        );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                children: [
                  const RoadHead('Τι χωράει σήμερα;', trailing: HelpButton(GuideChapter.trunk)),
                  Container(
                    height: 240,
                    margin: const EdgeInsets.only(top: 4, bottom: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDFE9F7),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: ExcludeSemantics(child: SvgPicture.string(_car(_rows, _down))),
                  ),
                  line('Βαλίτσες', _s, 'Μία βαλίτσα λιγότερη', 'Μία βαλίτσα περισσότερη',
                      (n) => _set(n, _c, _b, 'η βαλίτσα')),
                  line('Χειραποσκευές', _c, 'Μία χειραποσκευή λιγότερη',
                      'Μία χειραποσκευή περισσότερη', (n) => _set(_s, n, _b, 'η χειραποσκευή')),
                  line('Ογκώδη', _b, 'Ένα ογκώδες λιγότερο', 'Ένα ογκώδες περισσότερο',
                      (n) => _set(_s, _c, n, 'το ογκώδες')),
                  RoadRow(
                    title: 'Πίσω καθίσματα κάτω',
                    sub: _down ? 'Δίνεις 1 θέση' : null,
                    trailing: Switch(value: _down, onChanged: _fold),
                  ),
                ],
              ),
            ),
            RoadFooter(children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  _refused ?? 'Το καπάκι κλείνει',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: _refused == null ? r.ink : r.bad),
                ),
              ),
              const SizedBox(height: 10),
              RoadButton('Τόσα χωράνε',
                  onPressed: () => Navigator.of(context).pop(Trunk(
                        LuggageItems(suitcases: _s, cabins: _c, bulky: _b),
                        seatsDown: _down,
                      ))),
            ]),
          ],
        ),
      ),
    );
  }
}
