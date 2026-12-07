import { photoSource } from '../images';
import { clearTokens, resetTokenCache, setTokens } from '../../state/tokens';

jest.mock('../client', () => ({
  currentBaseUrl: () => 'https://api.example',
  refreshOnce: jest.fn(),
}));

const fetchMock = jest.fn();
const realFetch = global.fetch;
const realReader = global.FileReader;

// Reads any blob as the same data URL, which is all the cache needs.
class FakeReader {
  result: string | null = null;
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  readAsDataURL() {
    this.result = 'data:image/jpeg;base64,eA==';
    this.onload?.();
  }
}

beforeEach(async () => {
  jest.clearAllMocks();
  resetTokenCache();
  await clearTokens();
  fetchMock.mockImplementation(async () => ({
    ok: true,
    status: 200,
    blob: async () => new Blob(['x']),
  }));
  global.fetch = fetchMock as unknown as typeof fetch;
  global.FileReader = FakeReader as unknown as typeof FileReader;
});
afterAll(() => {
  global.fetch = realFetch;
  global.FileReader = realReader;
});

// The cache holds pictures fetched with one account's token. Whoever signs in
// next on the same device must not be handed them from memory.
test('signing out empties the photo cache', async () => {
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  await photoSource('/v1/users/u1/photo');
  await photoSource('/v1/users/u1/photo');
  expect(fetchMock).toHaveBeenCalledTimes(1);

  await clearTokens();
  await setTokens({ accessToken: 'b', refreshToken: 's' });
  await photoSource('/v1/users/u1/photo');

  expect(fetchMock).toHaveBeenCalledTimes(2);
});

// The server says no-store, but a browser may already hold the picture from the
// days it was allowed to keep it; the request itself must go to the server.
test('a photo is fetched past the HTTP cache', async () => {
  await setTokens({ accessToken: 'a', refreshToken: 'r' });
  await photoSource('/v1/users/u9/photo');

  expect(fetchMock.mock.calls[0][1]).toMatchObject({ cache: 'no-store' });
});
