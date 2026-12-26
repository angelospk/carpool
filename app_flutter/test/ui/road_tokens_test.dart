import 'package:carpool/ui/road/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  final hi = x > y ? x : y, lo = x > y ? y : x;
  return (hi + .05) / (lo + .05);
}

void main() {
  for (final (name, t) in [('light', Road.light), ('dark', Road.dark)]) {
    test('$name: every text colour reads on its surface', () {
      final body = {
        'ink on bg': (t.ink, t.bg),
        'text2 on bg': (t.text2, t.bg),
        'text2 on fill': (t.text2, t.fill),
        'ink on fill': (t.ink, t.fill),
        'ink on raise': (t.ink, t.raise),
        'link on bg': (t.link, t.bg),
        'link on raise': (t.link, t.raise),
        'bad on bg': (t.bad, t.bg),
        'white on blue': (Colors.white, t.blue),
        'ink on yellow': (Road.inkLight, Road.yellow),
        'white on night': (Colors.white, Road.night),
      };
      for (final e in body.entries) {
        expect(contrast(e.value.$1, e.value.$2), greaterThanOrEqualTo(4.5),
            reason: '$name ${e.key}');
      }
      // A sign's place name is at least 24 px bold: the large-text bar.
      expect(contrast(Road.yellow, t.blue), greaterThanOrEqualTo(3),
          reason: '$name yellow on a sign');
    });
  }

  test('the theme carries the tokens of its brightness', () {
    expect(roadTheme(Brightness.light).extension<Road>(), Road.light);
    expect(roadTheme(Brightness.dark).extension<Road>(), Road.dark);
    expect(roadTheme(Brightness.dark).brightness, Brightness.dark);
  });
}
