import 'package:carpool/ui/road/latin.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('places read as the road signs write them', () {
    expect(latin('Κομοτηνή'), 'Komotini');
    expect(latin('Ξάνθη'), 'Xanthi');
    expect(latin('Αλεξανδρούπολη'), 'Alexandroupoli');
    expect(latin('Καβάλα'), 'Kavala');
    expect(latin('Άγιος Νικόλαος'), 'Agios Nikolaos');
    expect(latin('Lidl Κομοτηνής'), 'Lidl Komotinis');
  });
}
