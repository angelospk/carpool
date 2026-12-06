import { ApiError } from '../../api/client';
import { api } from '../../api/endpoints';
import { clearTokens, getTokens, resetTokenCache, setTokens } from '../tokens';
import { useSession } from '../session';

jest.mock('../../api/endpoints', () => ({
  api: { me: jest.fn(), logout: jest.fn() },
}));

const me = { id: 'u1', name: 'Test User' } as never;
const meMock = api.me as jest.Mock;

beforeEach(async () => {
  jest.clearAllMocks();
  resetTokenCache();
  await clearTokens();
  useSession.setState({ status: 'loading', me: null });
});

afterEach(() => {
  jest.useRealTimers();
});

// Opening the app with no signal must not look like being logged out: the
// router sends a signedOut user to the phone screen.
test('offline at launch keeps the user signed in and keeps the tokens', async () => {
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValue(new TypeError('Network request failed'));

  await useSession.getState().restore();

  expect(useSession.getState().status).toBe('signedIn');
  expect(await getTokens()).not.toBeNull();
});

test('a 5xx at launch keeps the user signed in', async () => {
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValue(new ApiError(503, 'unavailable', 'down'));

  await useSession.getState().restore();

  expect(useSession.getState().status).toBe('signedIn');
});

test('the profile is fetched again once the network is back', async () => {
  jest.useFakeTimers();
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValueOnce(new TypeError('Network request failed'));
  meMock.mockResolvedValue(me);

  await useSession.getState().restore();
  expect(useSession.getState().me).toBeNull();

  await jest.advanceTimersByTimeAsync(60_000);

  expect(useSession.getState().me).toEqual(me);
  expect(useSession.getState().status).toBe('signedIn');
});

test('a retry that finds the session rejected signs the user out', async () => {
  jest.useFakeTimers();
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValueOnce(new TypeError('Network request failed'));
  meMock.mockRejectedValue(new ApiError(401, 'unauthorized', 'no'));

  await useSession.getState().restore();
  await jest.advanceTimersByTimeAsync(60_000);

  expect(useSession.getState().status).toBe('signedOut');
  expect(await getTokens()).toBeNull();
});

test('signing out stops the retry', async () => {
  jest.useFakeTimers();
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValueOnce(new TypeError('Network request failed'));
  meMock.mockResolvedValue(me);

  await useSession.getState().restore();
  await useSession.getState().signOut();
  await jest.advanceTimersByTimeAsync(60_000);

  expect(useSession.getState().status).toBe('signedOut');
  expect(useSession.getState().me).toBeNull();
});

test('a rejected session at launch still signs out and clears the tokens', async () => {
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  meMock.mockRejectedValue(new ApiError(401, 'unauthorized', 'no'));

  await useSession.getState().restore();

  expect(useSession.getState().status).toBe('signedOut');
  expect(await getTokens()).toBeNull();
});
