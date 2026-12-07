// Fetching an image that needs a session.
//
// Profile photos are behind the same authentication as everything else, and an
// <Image source={{uri}}> does not carry the Authorization header. On a device
// the header could be passed in the source; on web react-native-web drops it.
// Rather than have avatars work on one platform and silently not on the other,
// they are fetched here with the session and handed on as a data URL.
//
// The cache is what makes that affordable: a list of trips shows the same few
// faces over and over, and the address of a photo changes when the photo does,
// so an entry can never be stale.

import { currentBaseUrl, refreshOnce } from './client';
import { getTokens, onTokensCleared } from '../state/tokens';

const cache = new Map<string, Promise<string | null>>();

// Pictures fetched with one account's token are not for the next account on
// this device.
onTokensCleared(() => cache.clear());

// Bounded because this holds decoded images. Far more than a pilot's worth of
// distinct faces, and small enough that it cannot quietly become the largest
// thing in the process.
const MAX_ENTRIES = 60;

export function photoSource(path: string | null | undefined): Promise<string | null> {
  if (!path) return Promise.resolve(null);
  // Anything absolute is a legacy photo_url from before uploads existed, and
  // needs no session.
  if (!path.startsWith('/')) return Promise.resolve(path);

  const hit = cache.get(path);
  if (hit) return hit;

  const pending = load(path).catch(() => null);

  // A failure is not cached. The address of a photo changes when the photo
  // does, so a successful entry can never be stale; a failed one is a moment in
  // time — an expired token, a lost connection — and keeping it means the face
  // never appears again for the rest of the session.
  void pending.then((result) => {
    if (result === null && cache.get(path) === pending) cache.delete(path);
  });

  if (cache.size >= MAX_ENTRIES) {
    // Oldest first, which for avatars is close enough to least-used and costs
    // nothing to maintain.
    const oldest = cache.keys().next().value;
    if (oldest !== undefined) cache.delete(oldest);
  }
  cache.set(path, pending);
  return pending;
}

async function load(path: string): Promise<string | null> {
  const fetchOnce = async () => {
    const tokens = await getTokens();
    if (!tokens?.accessToken) return null;
    return await fetch(`${currentBaseUrl()}${path}`, {
      headers: { Authorization: `Bearer ${tokens.accessToken}` },
      // The server sends no-store; this also skips what a browser stored back
      // when it was allowed to keep a photo for a day.
      cache: 'no-store',
    });
  };

  let res = await fetchOnce();
  // Shares the client's single in-flight refresh, so a screen full of avatars
  // whose token has just expired asks for one refresh rather than one each.
  if (res?.status === 401 && (await refreshOnce())) {
    res = await fetchOnce();
  }
  if (!res || !res.ok) return null;

  const blob = await res.blob();
  return await new Promise<string | null>((resolve) => {
    const reader = new FileReader();
    reader.onerror = () => resolve(null);
    reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : null);
    reader.readAsDataURL(blob);
  });
}

/** Drops a photo from the cache, for when the person replaces their own. */
export function forgetPhoto(path: string | null | undefined) {
  if (path) cache.delete(path);
}
