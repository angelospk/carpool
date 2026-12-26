// A request nobody answers expires; «Ψάξε ξανά» keeps both ends and the window,
// and sends the same coordinates as a new request.
import 'package:carpool/core/athens_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'backends.dart';
import 'fixtures.dart';
import 'harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureAthensTime();
    initAthensTime();
  });

  testWidgets('no driver expires the request and retry preserves the search', (
    t,
  ) async {
    final e = E2E(t);
    e.backend.autoAsk = false;
    await e.startSignedIn('+306900000022', name: 'Γιώργος');

    await waitFor(t, find.text('Πού πας;'));
    await tapOn(t, find.text('Πού πας;'));
    await waitFor(t, find.text('Δες επιλογές'));
    await pickBothPlaces(t);
    await scrollAndTap(t, buttonWithText('Δες επιλογές'));
    await waitFor(t, find.text('Πες μου όταν βγει'));
    // The answer is lost on the way: the same request goes again.
    e.net.offline = (u) => u.path == '/v1/requests';
    await scrollAndTap(t, buttonWithText('Πες μου όταν βγει'));
    await waitFor(t, find.text('Το αίτημα δεν έφυγε'));
    e.net.offline = (_) => false;
    await tapOn(t, buttonWithText('Ξαναστείλ’ το'));
    await waitFor(t, find.text('Έφυγε'));
    await tapOn(t, find.textContaining('Δες '));
    await waitFor(t, find.text('Ψάχνουμε θέση'));
    final first = e.backend.requests.single;
    expect(first.status, 'open');
    final firstBody = Map<String, dynamic>.from(e.backend.requestPosts.first);
    expect(firstBody['origin_lon'], 25.8743);
    expect(firstBody['destination_lon'], 26.172);

    await beat(t);
    e.backend.expireRequest(first.id);
    await waitFor(
      t,
      find.text('Δεν βρέθηκε θέση'),
      timeout: const Duration(seconds: 30),
    );
    await waitFor(t, find.text('Ψάξε ξανά'));
    await scrollAndTap(t, buttonWithText('Ψάξε ξανά'));

    await waitFor(t, find.text('Δες επιλογές'));
    await waitFor(t, find.text('Αλεξανδρούπολη'));
    await waitFor(t, find.text('Φέρες'));
    await scrollAndTap(t, buttonWithText('Δες επιλογές'));
    await waitFor(t, find.text('Πες μου όταν βγει'));
    await scrollAndTap(t, buttonWithText('Πες μου όταν βγει'));
    await waitFor(t, find.text('Ακύρωσε το αίτημα'));
    expect(e.backend.requestPosts, hasLength(2));
    final retry = e.backend.requestPosts.last;
    expect(retry['origin_lon'], firstBody['origin_lon']);
    expect(retry['origin_lat'], firstBody['origin_lat']);
    expect(retry['destination_lon'], firstBody['destination_lon']);
    expect(retry['destination_lat'], firstBody['destination_lat']);
    expect(retry['window_start'], firstBody['window_start']);
    expect(retry['window_end'], firstBody['window_end']);
    expect(retry['seats'], firstBody['seats']);
    expect(e.backend.requests, hasLength(2));
    expect(e.backend.requests.last.status, 'open');
    expect(e.backend.requests.last.id, isNot(first.id));

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
