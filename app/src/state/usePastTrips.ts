// The rides already taken, as the signed-in account's own query.

import { useQuery } from '@tanstack/react-query';

import { api } from '../api/endpoints';
import { useSession } from './session';

/**
 * One query cache serves whoever is signed in, and a disabled query still
 * returns what is cached under its key. So the key carries the account, and
 * nothing is asked (or shown) until the account is known: signed in offline,
 * the profile arrives later than the status does.
 */
export function usePastTrips() {
  const account = useSession((s) => (s.status === 'signedIn' ? s.me?.id : undefined));
  return useQuery({
    queryKey: ['trips', 'past', account],
    queryFn: () => api.pastTrips(),
    enabled: !!account,
  });
}
