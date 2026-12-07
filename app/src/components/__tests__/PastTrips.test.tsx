import { render, screen, waitFor } from '@testing-library/react-native';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';

import { PastTrips } from '../PastTrips';
import { api } from '../../api/endpoints';

jest.mock('../../api/endpoints', () => ({
  api: { pastTrips: jest.fn(), again: jest.fn() },
}));
let mockStatus = 'loading';
let mockMe: { id: string } | null = { id: 'u1' };
jest.mock('../../state/session', () => ({
  useSession: (select: (s: unknown) => unknown) => select({ status: mockStatus, me: mockMe }),
}));

afterEach(() => jest.clearAllMocks());

function renderIt() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <PastTrips />
    </QueryClientProvider>,
  );
}

// Mounted in the tab list before the session has settled, a request goes out
// without a token and comes back 401.
test('asks for nothing until the session has settled', async () => {
  mockStatus = 'loading';
  (api.pastTrips as jest.Mock).mockResolvedValue({ trips: [] });
  renderIt();

  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(api.pastTrips).not.toHaveBeenCalled();
});

test('asks once signed in', async () => {
  mockStatus = 'signedIn';
  (api.pastTrips as jest.Mock).mockResolvedValue({ trips: [] });
  renderIt();

  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(api.pastTrips).toHaveBeenCalledTimes(1);
});

// Signed in offline, the profile is not known yet. History is the account's:
// nothing is asked, and nothing is shown, until the account is.
test('asks for nothing while the profile is unknown', async () => {
  mockStatus = 'signedIn';
  mockMe = null;
  (api.pastTrips as jest.Mock).mockResolvedValue({ trips: [] });
  renderIt();

  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(api.pastTrips).not.toHaveBeenCalled();
  mockMe = { id: 'u1' };
});

// One query cache serves whoever is signed in. A disabled query still returns
// what is cached under its key, so the key has to say whose history it is.
test('another account does not see the previous account’s trips', async () => {
  mockStatus = 'signedIn';
  mockMe = { id: 'u1' };
  const trip = {
    booking_id: 'bk-1',
    depart_earliest: '2026-07-21T04:30:00Z',
    status: 'completed',
    origin_label: 'Αλεξ/πολη',
    destination_label: 'Φέρες',
    price_eur: 0,
    seats: 1,
    driver_name: 'Γιάννης',
  };
  (api.pastTrips as jest.Mock).mockResolvedValueOnce({ trips: [trip] });
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  const tree = () => (
    <QueryClientProvider client={client}>
      <PastTrips />
    </QueryClientProvider>
  );
  const view = render(tree());
  await waitFor(() => expect(screen.getByTestId('past-trips')).toBeTruthy());

  mockMe = { id: 'u2' };
  (api.pastTrips as jest.Mock).mockReturnValue(new Promise(() => {}));
  view.rerender(tree());

  expect(screen.queryByTestId('past-trips')).toBeNull();
  mockMe = { id: 'u1' };
});
