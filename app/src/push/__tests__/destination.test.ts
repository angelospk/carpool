import { destinationOf } from '../destination';

// The server puts the id of whatever a notification is about into its data,
// so a tap can open that rather than the front page.
test('a question for a driver opens the question', () => {
  expect(destinationOf({ ask_id: 'a-1', idempotency_key: 'k' })).toBe('/ask/a-1');
});

// A booking or an arrangement has no screen of its own; the home screen is
// where both are listed, and it refetches on focus.
test('anything else opens home', () => {
  expect(destinationOf({ booking_id: 'b-1' })).toBe('/(tabs)');
  expect(destinationOf({ arrangement_id: 'x' })).toBe('/(tabs)');
});

test('an id that is not a plain id goes nowhere odd', () => {
  expect(destinationOf({ ask_id: '../../admin' })).toBe('/(tabs)');
  expect(destinationOf({ ask_id: 42 })).toBe('/(tabs)');
  expect(destinationOf(undefined)).toBeNull();
});

// A nudge is about one of the driver's own departures, and the «Φεύγω» card
// is on that departure's screen.
test('a nudge opens the departure it is about', () => {
  expect(destinationOf({ occurrence_id: 'c0ffee-1' })).toBe('/trip/c0ffee-1');
  expect(destinationOf({ occurrence_id: '../x' })).toBe('/(tabs)');
});

// The four booking events carry every id, occurrence_id included. For the two
// that reach a passenger, that departure is somebody else's: /trip/<id> is the
// driver's own screen and 404s for them. They land on home, where the booking
// is listed, as they did before the ids were there.
test('a passenger notice opens home even though it names the departure', () => {
  const ids = { ask_id: '', booking_id: 'b-1', occurrence_id: 'c0ffee-1', request_id: 'r-1', trace_id: 'r-1' };
  expect(destinationOf({ ...ids, event: 'booking_cancelled_for_passenger' })).toBe('/(tabs)');
  expect(destinationOf({ ...ids, event: 'booking_confirmed' })).toBe('/(tabs)');
});

// The driver's side of the same events still opens the departure.
test('a driver notice that names the departure opens it', () => {
  const ids = { ask_id: '', booking_id: 'b-1', occurrence_id: 'c0ffee-1', request_id: 'r-1', trace_id: 'r-1' };
  expect(destinationOf({ ...ids, event: 'booking_cancelled_for_driver' })).toBe('/trip/c0ffee-1');
});
