import { render, screen, fireEvent, waitFor } from '@testing-library/react-native';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import type { ReactNode } from 'react';

import PublishScreen from '../(tabs)/publish';
import { athensDate, nextDate } from '../../src/design/when';
import { api } from '../../src/api/endpoints';
import i18n from 'i18next';
import el from '../../src/i18n/el.json';

const mockReplace = jest.fn();
jest.mock('expo-router', () => ({
  useRouter: () => ({ push: jest.fn(), replace: mockReplace }),
  // Focus is once, on mount, which is what a test screen gets.
  useFocusEffect: (effect: () => void) => require('react').useEffect(effect, []),
  useLocalSearchParams: () => ({}),
}));

jest.mock('../../src/api/endpoints', () => ({
  api: {
    myGroups: jest.fn(async () => ({ groups: [] })),
    publishRoute: jest.fn(),
    places: jest.fn(),
    meetingPoints: jest.fn(async () => []),
    vehicles: jest.fn(),
  },
  LUGGAGE_SIZES: ['none', 'cabin', 'suitcase', 'bulky'],
}));

const car = {
  id: 'v1',
  name: 'Toyota Yaris',
  label: '',
  make: 'Toyota',
  model: 'Yaris',
  fuel: 'petrol',
  colour: 'λευκό',
  plate: 'ΑΒΓ-1234',
  consumption_l_100km: 5.6,
  consumption_source: 'dataset' as const,
  consumption_capped: false,
  is_default: true,
};

function wrap(node: ReactNode) {
  const client = new QueryClient({
    defaultOptions: { mutations: { retry: false }, queries: { retry: false } },
  });
  return <QueryClientProvider client={client}>{node}</QueryClientProvider>;
}

const pin = (label: string, lon: number, lat: number) => ({
  id: `node/${label}`,
  area: 'Δοκιμής',
  kind: 'town' as const,
  name: label,
  lon,
  lat,
});

async function fillRoute(garage = [car]) {
  (api.places as jest.Mock).mockResolvedValue({ places: [pin('Αλεξανδρούπολη', 25.87, 40.84)] });
  (api.vehicles as jest.Mock).mockResolvedValue(garage);
  (api.publishRoute as jest.Mock).mockResolvedValue({
    template_id: 'r1',
    route_km: 31.2,
    ends_at_port: false,
  });

  render(wrap(<PublishScreen />));

  for (const field of ['publish-origin', 'publish-destination']) {
    fireEvent.changeText(screen.getByTestId(`${field}-input`), 'αλεξ');
    await waitFor(() => screen.getByTestId(`${field}-node/Αλεξανδρούπολη`));
    fireEvent.press(screen.getByTestId(`${field}-node/Αλεξανδρούπολη`));
  }
}

beforeEach(() => jest.clearAllMocks());

describe('the schedule is when the car goes, and nothing else', () => {
  // "Σάββατο στη Θεσσαλονίκη" had no way in: every route went out as a
  // recurring one, though the server has always taken a date.
  test('a one-off trip goes out with its date and no days', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('schedule-oneoff'));
    fireEvent.press(screen.getByTestId('oneoff-date-1'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.kind).toBe('oneoff');
    // Calendar arithmetic, not 24 hours: a day with a clock change is not 24 hours.
    expect(body.oneoff_date).toBe(nextDate(athensDate(new Date())));
    expect(body.weekdays).toBeUndefined();
  });

  test('switching back to every week sends the days again', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('schedule-oneoff'));
    fireEvent.press(screen.getByTestId('schedule-recurring'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.kind).toBe('recurring');
    expect(body.oneoff_date).toBeUndefined();
  });

  // Seats, bags and the fuel used to live in the schedule card, which made
  // "πρόγραμμα" the name of the box holding everything with no home.
  test('a preset replaces the days rather than adding to them', async () => {
    await fillRoute();
    fireEvent.press(screen.getByTestId('schedule-recurring'));

    fireEvent.press(screen.getByTestId('preset-presetWeekend'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    expect((api.publishRoute as jest.Mock).mock.calls[0][0].weekdays).toEqual([6, 7]);
  });

  test('the preset that matches the chosen days reads as chosen', async () => {
    await fillRoute();
    fireEvent.press(screen.getByTestId('schedule-recurring'));

    // Monday to Friday is the days a driver starts from once they pick every week.
    expect(screen.getByTestId('preset-presetWeekdays').props.accessibilityState?.selected).toBe(
      true,
    );
    expect(screen.getByTestId('preset-presetWeekend').props.accessibilityState?.selected).toBe(
      false,
    );
  });

  test('a day can still be dropped one at a time', async () => {
    await fillRoute();
    fireEvent.press(screen.getByTestId('schedule-recurring'));

    fireEvent.press(screen.getByTestId('weekday-3'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    expect((api.publishRoute as jest.Mock).mock.calls[0][0].weekdays).toEqual([1, 2, 4, 5]);
  });
});

describe('what the driver asks for', () => {
  test('the formula and the whole share are what an untouched form sends', async () => {
    await fillRoute();
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.pricing_mode).toBe('formula');
    expect(body.contribution_share).toBe(1);
  });

  // A fraction of nothing is nothing: an open contribution has no figure for a
  // share to be a share of, so none is sent.
  test('an open contribution sends no share beside it', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('publish-share-free'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.pricing_mode).toBe('free_contribution');
    expect(body).not.toHaveProperty('contribution_share');
  });

  // Switching away and back must not quietly put a driver who chose half back
  // on the whole share.
  test('a chosen fraction survives a trip through the open contribution', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('publish-share-50'));
    fireEvent.press(screen.getByTestId('publish-share-free'));
    fireEvent.press(screen.getByTestId('publish-share-auto'));
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    expect((api.publishRoute as jest.Mock).mock.calls[0][0].contribution_share).toBe(0.5);
  });
});

// An empty garage is the reason the server would refuse this, and the screen
// knows it before the button is pressed.
test('a driver with no car is stopped here rather than by the server', async () => {
  await fillRoute([]);

  await waitFor(() =>
    expect(screen.getByTestId('publish-submit').props.accessibilityState?.disabled).toBe(true),
  );
  expect(api.publishRoute).not.toHaveBeenCalled();
});

// What the driver is actually asked, and why there is arithmetic on the screen.
//
// luggage_capacity is compared by the matcher against what passengers have
// already booked (internal/match/gross.go) and against nothing else — the
// driver's own bags are not modelled anywhere. So the number has always had to
// mean "places left for passengers", and a driver reading "πόσες χωράνε" was
// being asked for the whole boot and over-promising by however much they were
// bringing themselves.
//
// The fix is the question, not the schema: the field is labelled as the places
// that remain, and a small calculator fills it in for a driver who would rather
// think in "boot minus my own". The two calculator inputs are not sent and not
// stored, so reopening a route and touching nothing cannot subtract twice.
describe('the boot, minus what the driver is bringing', () => {
  test('total minus own is what gets published', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('boot-total-4'));
    fireEvent.press(screen.getByTestId('boot-own-1'));

    expect(screen.getByTestId('publish-luggage-count-3').props.accessibilityState?.selected).toBe(
      true,
    );

    fireEvent.press(screen.getByTestId('publish-submit'));
    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    expect((api.publishRoute as jest.Mock).mock.calls[0][0].luggage_capacity).toBe(3);
  });

  // Zero places left is a real answer, but it is not one this field can carry:
  // the CHECK in migration 00026 pairs a capacity of zero with the size 'none'.
  // Saying so is better than quietly clamping the driver's own luggage down to
  // leave one place they did not say they had — and better than the earlier
  // behaviour, which said so on screen and then published the stale 3 anyway.
  test('taking the whole boot blocks publishing rather than sending the old number', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('boot-total-2'));
    fireEvent.press(screen.getByTestId('boot-own-2'));

    expect(screen.getByTestId('boot-nothing-left')).toBeTruthy();
    expect(screen.getByTestId('publish-submit')).toBeDisabled();
    fireEvent.press(screen.getByTestId('publish-submit'));
    await waitFor(() => expect(api.publishRoute).not.toHaveBeenCalled());
  });

  // Freeing a place again has to re-open the form: a guard that latches is a
  // driver stuck on a screen with no way forward and no message saying why.
  test('leaving a place free again lets the route go out, with the real number', async () => {
    await fillRoute();

    fireEvent.press(screen.getByTestId('boot-total-2'));
    fireEvent.press(screen.getByTestId('boot-own-2'));
    fireEvent.press(screen.getByTestId('boot-own-1'));

    fireEvent.press(screen.getByTestId('publish-submit'));
    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    expect((api.publishRoute as jest.Mock).mock.calls[0][0].luggage_capacity).toBe(1);
  });

  test('an untouched calculator changes nothing about what is sent', async () => {
    await fillRoute();
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.luggage_capacity).toBe(3);
    expect(body.luggage).toBe('suitcase');
  });
});

// "Παράκαμψη έως" sat at the bottom, under the price, and nobody found it
// (QA 2026-10-16). It is a question about the road, so it is under the road.
test('the detour is asked right after the road', async () => {
  await fillRoute();

  const json = JSON.stringify(screen.toJSON());
  const at = (key: string) => json.indexOf(i18n.t(key));
  expect(at('publish.route')).toBeGreaterThan(-1);
  expect(at('publish.detour')).toBeGreaterThan(at('publish.route'));
  expect(at('publish.detour')).toBeLessThan(at('publish.schedule'));
});

// QA F9: a hasty publish used to create a weekly Monday-to-Friday route.
test('an untouched form is a one-off, not a weekly route', async () => {
  await fillRoute();

  expect(screen.getByTestId('schedule-oneoff').props.accessibilityState?.selected).toBe(true);
  expect(screen.getByTestId('schedule-recurring').props.accessibilityState?.selected).toBe(false);
  fireEvent.press(screen.getByTestId('publish-submit'));

  await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
  const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
  expect(body.kind).toBe('oneoff');
  expect(body.weekdays).toBeUndefined();
});

// QA F9: the result was a small grey line over a disabled button.
test('a published route is confirmed with a way to share it and a way home', async () => {
  await fillRoute();
  fireEvent.press(screen.getByTestId('publish-submit'));

  const done = await screen.findByTestId('publish-done');
  expect(done).toBeTruthy();
  expect(screen.getByText(el.publish.published)).toBeTruthy();
  expect(screen.getByText(/31,2/)).toBeTruthy();
  expect(screen.getByTestId('publish-share-route')).toBeTruthy();

  fireEvent.press(screen.getByTestId('publish-done-home'));
  expect(mockReplace).toHaveBeenCalledWith('/(tabs)');
});

test('an empty From/To says why the button is shut', async () => {
  (api.vehicles as jest.Mock).mockResolvedValue([car]);
  render(wrap(<PublishScreen />));

  await waitFor(() =>
    expect(screen.getByTestId('publish-submit').props.accessibilityState?.disabled).toBe(true),
  );
  expect(screen.getByTestId('publish-needs-places')).toBeTruthy();
  expect(screen.getByText(el.publish.needPlaces)).toBeTruthy();
});

// QA F10: the stepper showed a bare number.
test('the detour field names its unit', async () => {
  await fillRoute();
  fireEvent.press(screen.getByTestId('detour-override'));

  expect(screen.getByText('Παράκαμψη έως (χλμ)')).toBeTruthy();
});

// QA F11: the time fields were plain text, so typing appended to the old value.
describe('departure times', () => {
  const blurWith = async (id: string, text: string) => {
    fireEvent(screen.getByTestId(id), 'focus');
    fireEvent.changeText(screen.getByTestId(id), text);
    fireEvent(screen.getByTestId(id), 'blur');
  };

  test('typing replaces the value, on a numeric keyboard', async () => {
    await fillRoute();
    const input = screen.getByTestId('depart-earliest');
    expect(input.props.selectTextOnFocus).toBe(true);
    expect(input.props.keyboardType).toBe('number-pad');
  });

  test.each([
    ['0745', '07:45'],
    ['7:45', '07:45'],
    ['745', '07:45'],
    ['07:45', '07:45'],
  ])('%s becomes %s on blur', async (typed, shown) => {
    await fillRoute();
    await blurWith('depart-earliest', typed);

    expect(screen.getByTestId('depart-earliest').props.value).toBe(shown);
    expect(screen.queryByTestId('depart-earliest-error')).toBeNull();
  });

  test('a normalised time is what is sent', async () => {
    await fillRoute();
    await blurWith('depart-earliest', '0745');
    await blurWith('depart-latest', '9:05');
    fireEvent.press(screen.getByTestId('publish-submit'));

    await waitFor(() => expect(api.publishRoute).toHaveBeenCalled());
    const body = (api.publishRoute as jest.Mock).mock.calls[0][0];
    expect(body.depart_earliest).toBe('07:45');
    expect(body.depart_latest).toBe('09:05');
  });

  test('an impossible time is flagged and stops publishing', async () => {
    await fillRoute();
    await blurWith('depart-latest', '25:99');

    expect(screen.getByTestId('depart-latest-error')).toBeTruthy();
    expect(screen.getByText(el.publish.timeInvalid)).toBeTruthy();
    expect(screen.getByTestId('publish-submit').props.accessibilityState?.disabled).toBe(true);
  });
});
