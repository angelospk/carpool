import 'dart:io';

import 'package:carpool/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('API_URL', () {
    test('debugBuildRequiresExplicitApiUrl', () {
      // A build given no API_URL must not fall back to anything, least of all
      // the production server: it stops and says what to pass.
      for (final missing in ['', '   ']) {
        expect(
          () => resolveApiUrl(missing),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('--dart-define=API_URL='))),
        );
      }
    });

    test('a test build compiled without API_URL has none, and requireApiUrl refuses it', () {
      expect(apiUrl, isEmpty);
      expect(requireApiUrl, throwsStateError);
    });

    test('an address that is not http(s) with a host is refused', () {
      for (final bad in ['carpool.example', 'ftp://host', 'http://', '/just/a/path']) {
        expect(() => resolveApiUrl(bad), throwsStateError, reason: bad);
      }
    });

    test('an explicit address is used as given, minus a trailing slash', () {
      expect(resolveApiUrl('http://10.0.2.2:8080'), 'http://10.0.2.2:8080');
      expect(resolveApiUrl(' https://api.example.test/ '), 'https://api.example.test');
    });

    test('the production host appears nowhere in lib/config.dart', () {
      final source = File('lib/config.dart').readAsStringSync();
      expect(source, isNot(contains('haroldpoi.dev')));
    });

    test('the distribution build names the production server itself', () {
      final workflow = File('../.github/workflows/flutter-apk.yml').readAsStringSync();
      expect(workflow, contains('--dart-define=API_URL=https://carpool.haroldpoi.dev'));
    });
  });
}
