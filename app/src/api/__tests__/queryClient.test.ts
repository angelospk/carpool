import { queryClient } from '../queryClient';
import { clearTokens, resetTokenCache, setTokens } from '../../state/tokens';

test('signing out empties the query cache, so the next account sees none of it', async () => {
  resetTokenCache();
  await setTokens({ accessToken: 'a', refreshToken: 'r' } as never);
  queryClient.setQueryData(['trips', 'upcoming'], [{ id: 't1' }]);
  queryClient.setQueryData(['trips', 'past', 'u1'], [{ id: 't0' }]);
  await clearTokens();
  expect(queryClient.getQueryData(['trips', 'upcoming'])).toBeUndefined();
  expect(queryClient.getQueryCache().getAll()).toHaveLength(0);
});
