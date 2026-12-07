/**
 * @jest-environment jsdom
 */
// The dialog as a browser runs it: react-native-web's Modal in a real DOM, with
// a real keyboard. Calling onRequestClose by hand proved nothing, because on
// the web Escape only reaches it once the modal has finished opening, and a
// fade made that wait on an animationend jsdom never fires.

import { act, type ReactNode } from 'react';

// react-dom ships without types here; this is the part of it the test uses.
type Root = { render(node: ReactNode): void; unmount(): void };
const { createRoot } = require('react-dom/client') as { createRoot(el: Element): Root };

jest.mock('react-native', () => jest.requireActual('react-native-web'));
// The shared stand-in reads native module tables react-native-web does not have.
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({ top: 0, bottom: 0, left: 0, right: 0 }),
}));

import { ConfirmHost, confirm } from '../confirm';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let root: Root;
let container: HTMLElement;
let opener: HTMLButtonElement;

beforeEach(() => {
  opener = document.createElement('button');
  opener.textContent = 'opener';
  document.body.appendChild(opener);
  container = document.createElement('div');
  document.body.appendChild(container);
  root = createRoot(container);
  act(() => root.render(<ConfirmHost route="/trip/1" />));
});

afterEach(() => {
  act(() => root.unmount());
  document.body.innerHTML = '';
});

// Async so the reduced-motion lookup each button makes on mount settles inside act.
const ask = async (onConfirm = jest.fn()) => {
  opener.focus();
  await act(async () =>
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

// jsdom has no keyboard of its own. These do what a browser does: Escape is a
// keyup on the focused element, and Tab moves focus to the next (or previous)
// tabbable element in document order, which is what the modal's trap reacts to.
const press = (key: string) =>
  act(() => {
    (document.activeElement ?? document.body).dispatchEvent(new KeyboardEvent('keyup', { key, bubbles: true }));
  });
const tab = (shift = false) =>
  act(() => {
    const all = Array.from(document.querySelectorAll<HTMLElement>('[tabindex], button, a[href]')).filter(
      (el) => el.tabIndex >= 0 && !el.hasAttribute('disabled'),
    );
    const from = document.activeElement ?? document.body;
    const side = shift ? Node.DOCUMENT_POSITION_PRECEDING : Node.DOCUMENT_POSITION_FOLLOWING;
    const ahead = all.filter((el) => el !== from && from.compareDocumentPosition(el) & side);
    const next = shift ? (ahead.at(-1) ?? all.at(-1)) : (ahead[0] ?? all[0]);
    next!.focus();
  });

const dialog = () => document.querySelector('[role="dialog"]');
const shown = () => document.body.textContent!.includes('Δεν γυρίζει πίσω.');
const buttons = () => Array.from(dialog()!.querySelectorAll<HTMLElement>('[role="button"]'));

test('the open dialog is named by its title and described by its message', async () => {
  await ask();
  const d = dialog();
  expect(d).not.toBeNull();
  expect(d!.getAttribute('aria-modal')).toBe('true');
  expect(document.getElementById(d!.getAttribute('aria-labelledby')!)?.textContent).toBe('Ακύρωση;');
  expect(document.getElementById(d!.getAttribute('aria-describedby')!)?.textContent).toBe('Δεν γυρίζει πίσω.');
});

test('Escape right after it opens is a no, and focus goes back to the opener', async () => {
  const onConfirm = await ask();
  expect(dialog()!.contains(document.activeElement)).toBe(true);

  press('Escape');

  expect(onConfirm).not.toHaveBeenCalled();
  expect(dialog()).toBeNull();
  expect(document.activeElement).toBe(opener);
});

test('Tab and Shift+Tab stay inside the dialog', async () => {
  await ask();
  const [yes, no] = buttons();

  tab();
  expect(document.activeElement).toBe(yes);
  tab();
  expect(document.activeElement).toBe(no);
  tab();
  expect(dialog()!.contains(document.activeElement)).toBe(true);

  act(() => yes.focus());
  tab(true);
  expect(dialog()!.contains(document.activeElement)).toBe(true);
  expect(document.activeElement).not.toBe(opener);
});

test('a question still open when the route changes is dropped as a no', async () => {
  const onConfirm = await ask();
  expect(shown()).toBe(true);
  act(() => root.render(<ConfirmHost route="/profile" />));

  expect(shown()).toBe(false);
  expect(onConfirm).not.toHaveBeenCalled();
});

test('browser Back on the same path drops an open question as a no', async () => {
  const onConfirm = await ask();
  expect(shown()).toBe(true);
  act(() => {
    window.dispatchEvent(new PopStateEvent('popstate'));
  });

  expect(shown()).toBe(false);
  expect(onConfirm).not.toHaveBeenCalled();
});

test('a question still open when the host goes away does not come back with it', async () => {
  const onConfirm = await ask();
  expect(shown()).toBe(true);
  act(() => root.unmount());
  root = createRoot(container);
  act(() => root.render(<ConfirmHost route="/trip/1" />));

  expect(shown()).toBe(false);
  expect(onConfirm).not.toHaveBeenCalled();
});
