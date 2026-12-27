/* eslint-env jest */

// The secure store is native. Tests use an in-memory stand-in so credential
// handling can be asserted without a device keychain.
jest.mock('expo-secure-store', () => {
  const store = new Map();
  return {
    getItemAsync: jest.fn(async (k) => (store.has(k) ? store.get(k) : null)),
    setItemAsync: jest.fn(async (k, v) => void store.set(k, v)),
    deleteItemAsync: jest.fn(async (k) => void store.delete(k)),
    __store: store,
  };
});

jest.mock('expo-constants', () => ({
  __esModule: true,
  default: { expoConfig: { extra: { apiUrl: 'http://test.local' } } },
}));

// Notifications are native and Expo Go warns on import that Android push was
// removed from it. Tests never speak to a real notification service, so a
// quiet stand-in keeps the import side-effect free; the tests that exercise
// notification behaviour replace this mock with their own.
jest.mock('expo-notifications', () => ({
  __esModule: true,
  DEFAULT_ACTION_IDENTIFIER: 'expo.modules.notifications.actions.DEFAULT',
  useLastNotificationResponse: () => null,
  clearLastNotificationResponse: jest.fn(),
  setNotificationCategoryAsync: jest.fn(async () => null),
  getPermissionsAsync: jest.fn(async () => ({ granted: false, canAskAgain: false })),
  requestPermissionsAsync: jest.fn(async () => ({ granted: false, canAskAgain: false })),
  getExpoPushTokenAsync: jest.fn(async () => {
    throw new Error('push is not configured in tests');
  }),
}));

// Silence the animation warning React Native emits in a jsdom environment.
global.__DEV__ = true;

// Expo installs fetch as a lazy global getter. Jest's teardown iterates every
// global to clear mocks, which forces that getter after the tests are done and
// makes expo-modules-core log where it cannot. Tests mock fetch where it
// matters; a plain offline stand-in keeps the global eager and never reaches
// the network by accident.
global.fetch = jest.fn(() => Promise.reject(new TypeError('Network request failed')));

// React Query batches observer notifications through setTimeout. A test that
// waits for a query with waitFor() is then updated after waitFor's act scope
// has closed, which React reports as an update outside act(). Wrapping the
// notification in act() is React Query's documented testing seam and keeps
// the update charged to the test that caused it.
{
  const { notifyManager } = require('@tanstack/react-query');
  const { act } = require('@testing-library/react-native');
  notifyManager.setNotifyFunction((fn) => {
    act(fn);
  });
}

// Screens render translated copy, so i18n has to be initialised or every label
// comes out as its key and assertions test nothing.
require('./src/i18n');

// Screens read the status bar inset (ui.tsx `Screen topInset`). The hook throws
// outside a provider rather than returning zeros, so without this every screen
// test fails on a value none of them assert.
jest.mock('react-native-safe-area-context', () =>
  require('react-native-safe-area-context/jest/mock').default,
);

// Ionicons loads its font asynchronously and re-renders when it arrives, which
// jest reports as an update outside act() in every screen that draws an icon.
// The stand-in renders the icon's name synchronously, so a test can still say
// which icon is where.
jest.mock('@expo/vector-icons/Ionicons', () => {
  const { Text } = require('react-native');
  const Ionicons = ({ name, ...rest }) => require('react').createElement(Text, { ...rest, name }, name);
  Ionicons.glyphMap = {};
  return { __esModule: true, default: Ionicons };
});
