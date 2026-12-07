import { Alert, Modal, Platform } from 'react-native';
import { act, fireEvent, render, screen } from '@testing-library/react-native';

import { ConfirmHost, choose, confirm } from '../confirm';
import { Button } from '../ui';

// In a browser the question is asked in the app's own dialog. The browser's
// confirm has only OK and Cancel, so a choice between two things took two
// dialogs in a row, and it looked like nothing else in the app.

const originalOS = Platform.OS;
beforeEach(() => {
  Object.defineProperty(Platform, 'OS', { value: 'web', configurable: true });
  (globalThis as { window?: unknown }).window = { confirm: jest.fn() };
});
afterEach(() => {
  Object.defineProperty(Platform, 'OS', { value: originalOS, configurable: true });
  jest.restoreAllMocks();
});

const ask = (onConfirm = jest.fn()) => {
  act(() =>
    confirm({
      title: 'Ακύρωση;',
      message: 'Δεν γυρίζει πίσω.',
      confirmLabel: 'Ναι, ακύρωση',
      cancelLabel: 'Όχι',
      destructive: true,
      onConfirm,
    }),
  );
  return onConfirm;
};

const browserConfirm = () => (globalThis as unknown as { window: { confirm: jest.Mock } }).window.confirm;

test('nothing is drawn until something asks', () => {
  render(<ConfirmHost />);
  expect(screen.queryByTestId('confirm-dialog')).toBeNull();
});

test('a question shows in the app, and yes acts once and closes it', () => {
  const alert = jest.spyOn(Alert, 'alert');
  render(<ConfirmHost />);
  const onConfirm = ask();

  expect(screen.getByText('Ακύρωση;')).toBeTruthy();
  expect(screen.getByText('Δεν γυρίζει πίσω.')).toBeTruthy();
  fireEvent.press(screen.getByText('Ναι, ακύρωση'));

  expect(onConfirm).toHaveBeenCalledTimes(1);
  expect(screen.queryByTestId('confirm-dialog')).toBeNull();
  expect(browserConfirm()).not.toHaveBeenCalled();
  expect(alert).not.toHaveBeenCalled();
});

test('no closes it and does nothing', () => {
  render(<ConfirmHost />);
  const onConfirm = ask();

  fireEvent.press(screen.getByText('Όχι'));

  expect(onConfirm).not.toHaveBeenCalled();
  expect(screen.queryByTestId('confirm-dialog')).toBeNull();
});

// Escape in a browser and the back button on Android both arrive as a request
// to close the modal. That is a no.
test('Escape or back is the same as no', () => {
  render(<ConfirmHost />);
  const onConfirm = ask();

  act(() => screen.UNSAFE_getByType(Modal).props.onRequestClose());

  expect(onConfirm).not.toHaveBeenCalled();
  expect(screen.queryByTestId('confirm-dialog')).toBeNull();
});

// A press can reach a button whose question has already been replaced (or
// answered: a second click before the dialog is gone). That press must not act
// on the old question, and must not close the new one.
test('a press on a replaced question does nothing and leaves the new one open', () => {
  render(<ConfirmHost />);
  const first = ask();
  const stale = screen.UNSAFE_getAllByType(Button)[0].props.onPress as () => void;

  const second = ask();
  act(() => stale());

  expect(first).not.toHaveBeenCalled();
  expect(second).not.toHaveBeenCalled();
  expect(screen.getByTestId('confirm-dialog')).toBeTruthy();
});

test('a second press on yes acts only once', () => {
  render(<ConfirmHost />);
  const onConfirm = ask();
  const yes = screen.UNSAFE_getAllByType(Button)[0].props.onPress as () => void;

  act(() => yes());
  act(() => yes());

  expect(onConfirm).toHaveBeenCalledTimes(1);
});

test('a choice of two is one dialog with both, and either can be taken', () => {
  render(<ConfirmHost />);
  const first = jest.fn();
  const second = jest.fn();
  const opts = {
    title: 'Ακύρωση',
    message: 'Ποιες μέρες;',
    cancelLabel: 'Κράτα το',
    first: { label: 'Μόνο αυτή', onPress: first },
    second: { label: 'Όλες', onPress: second },
  };

  act(() => choose(opts));
  expect(screen.getByText('Ποιες μέρες;')).toBeTruthy();
  expect(screen.getByText('Μόνο αυτή')).toBeTruthy();
  fireEvent.press(screen.getByText('Όλες'));
  expect(second).toHaveBeenCalledTimes(1);
  expect(first).not.toHaveBeenCalled();

  act(() => choose(opts));
  fireEvent.press(screen.getByText('Μόνο αυτή'));
  expect(first).toHaveBeenCalledTimes(1);

  act(() => choose(opts));
  fireEvent.press(screen.getByText('Κράτα το'));
  expect(first).toHaveBeenCalledTimes(1);
  expect(second).toHaveBeenCalledTimes(1);
  expect(browserConfirm()).not.toHaveBeenCalled();
});

test('on a phone the native dialog still asks, with all three choices', () => {
  Object.defineProperty(Platform, 'OS', { value: 'ios', configurable: true });
  const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
  render(<ConfirmHost />);

  act(() =>
    choose({
      title: 'T',
      message: 'M',
      cancelLabel: 'No',
      first: { label: 'One', onPress: jest.fn() },
      second: { label: 'All', onPress: jest.fn() },
    }),
  );

  expect(alert).toHaveBeenCalledWith('T', 'M', expect.any(Array));
  expect(alert.mock.calls[0][2]).toHaveLength(3);
  expect(screen.queryByTestId('confirm-dialog')).toBeNull();
});
