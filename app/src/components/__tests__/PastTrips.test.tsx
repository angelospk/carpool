import { render } from '@testing-library/react-native';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';

import { PastTrips } from '../PastTrips';
import { api } from '../../api/endpoints';

jest.mock('../../api/endpoints', () => ({
  api: { pastTrips: jest.fn(), again: jest.fn() },
}));
let mockStatus = 'loading';
jest.mock('../../state/session', () => ({
  useSession: (select: (s: unknown) => unknown) => select({ status: mockStatus }),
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
