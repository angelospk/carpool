// The real API client over a mocked fetch: the session must tell a dead
// session from a refresh endpoint that cannot be reached.

import { configure } from '../../api/client';
import { getTokens, resetTokenCache, clearTokens, setTokens } from '../tokens';
import { useSession } from '../session';

const json = (status: number, body: unknown) =>
  Promise.resolve(
    new Response(JSON.stringify(body), {
      status,
      headers: { 'Content-Type': 'application/json' },
    }),
  );

beforeEach(async () => {
  configure('http://test.local');
  resetTokenCache();
  await clearTokens();
  useSession.setState({ status: 'loading', me: null });
});

afterEach(() => {
  jest.useRealTimers();
});

// Expired access token, refresh endpoint down: /me answers 401, the refresh
// fails. The refresh token is still good.
test('an expired access token with the refresh endpoint down keeps the session', async () => {
  jest.useFakeTimers();
  await setTokens({ accessToken: 'stale', refreshToken: 'refresh-1' });
  global.fetch = jest.fn((url: string) =>
    String(url).endsWith('/v1/auth/refresh')
      ? json(503, { error: { code: 'unavailable' } })
      : json(401, { error: { code: 'unauthorized' } }),
  ) as unknown as typeof fetch;

  await useSession.getState().restore();
  expect(useSession.getState().status).toBe('signedIn');
  expect(await getTokens()).not.toBeNull();

  // The background retry meets the same outage: still nothing is cleared.
  await jest.advanceTimersByTimeAsync(16_000);
  expect(useSession.getState().status).toBe('signedIn');
  expect(await getTokens()).not.toBeNull();
});

test('a refresh the server rejects still ends the session', async () => {
  await setTokens({ accessToken: 'stale', refreshToken: 'dead' });
  global.fetch = jest.fn((url: string) =>
    String(url).endsWith('/v1/auth/refresh')
      ? json(401, { error: { code: 'invalid_token' } })
      : json(401, { error: { code: 'unauthorized' } }),
  ) as unknown as typeof fetch;

  await useSession.getState().restore();

  expect(useSession.getState().status).toBe('signedOut');
  expect(await getTokens()).toBeNull();
});
