// The app's one query cache, emptied whenever the credentials are cleared.

import { QueryClient } from '@tanstack/react-query';

import { onTokensCleared } from '../state/tokens';

export const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      // Reconcile on focus: push notifications only say "something changed",
      // so the app refetches rather than trusting a payload.
      refetchOnWindowFocus: true,
      staleTime: 30_000,
      retry: 2,
    },
  },
});

// Every cached answer belongs to the account that asked for it: after a
// sign-out nothing of it may show to the next account.
onTokensCleared(() => queryClient.clear());
