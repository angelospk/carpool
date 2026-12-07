import { act, render } from '@testing-library/react-native';

import RootLayout from '../_layout';
import { forgetOtherAccounts } from '../../src/drive/detection';
import { usePushRegistration } from '../../src/push/usePushRegistration';
import { useSession } from '../../src/state/session';

jest.mock('expo-router', () => {
  const Stack = ({ children }: { children?: unknown }) => children ?? null;
  Stack.Screen = () => null;
  return { Stack, useRouter: () => ({ replace: jest.fn() }), useSegments: () => ['(tabs)'], usePathname: () => '/' };
});
jest.mock('@expo-google-fonts/commissioner', () => ({
  useFonts: () => [true, null],
  Commissioner_400Regular: 1,
  Commissioner_600SemiBold: 1,
  Commissioner_800ExtraBold: 1,
  Commissioner_900Black: 1,
}));
jest.mock('../../src/push/usePushRegistration', () => ({ usePushRegistration: jest.fn() }));
jest.mock('../../src/push/useNotificationTaps', () => ({ useNotificationTaps: jest.fn() }));
jest.mock('../../src/push/categories', () => ({ registerCategories: jest.fn() }));
jest.mock('../../src/drive/tracking', () => ({}));
jest.mock('../../src/drive/detection', () => ({ forgetOtherAccounts: jest.fn() }));
jest.mock('../../src/i18n/language', () => ({ restoreLanguage: jest.fn() }));
jest.mock('../../src/components/AppHeader', () => ({ AppHeader: () => null }));
jest.mock('../../src/api/endpoints', () => ({ api: { me: jest.fn(), logout: jest.fn() } }));

const push = usePushRegistration as jest.Mock;
const forget = forgetOtherAccounts as jest.Mock;

beforeEach(() => {
  jest.clearAllMocks();
  useSession.setState({ status: 'loading', me: null, restore: jest.fn() });
});

// Launched offline, the session is signedIn before the profile has arrived.
// `me` being unknown is not "a different account": it must not delete the
// driving-detection consent, and a push token cannot be registered until the
// network is back, which is when the profile arrives.
test('an unknown profile neither forgets detection nor starts push registration', () => {
  useSession.setState({ status: 'signedIn', me: null });
  render(<RootLayout />);

  expect(forget).not.toHaveBeenCalled();
  expect(push).toHaveBeenLastCalledWith(false);
});

test('once the profile resolves, detection is checked and push registration starts', () => {
  useSession.setState({ status: 'signedIn', me: null });
  render(<RootLayout />);

  act(() => useSession.setState({ me: { id: 'u1', name: 'Test User' } as never }));

  expect(forget).toHaveBeenCalledWith('u1');
  expect(push).toHaveBeenLastCalledWith(true);
});
