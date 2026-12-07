// Asks before doing something that cannot be taken back.
//
// Alert.alert is a no-op in react-native-web: the dialog never appears and the
// button behind it does nothing at all. So in a browser, cancelling a trip,
// retiring a route, leaving a group and replacing its code were all dead
// buttons. The browser's own confirm answered that, but it has only OK and
// Cancel, so a choice between two things took two dialogs in a row, and it
// looked like nothing else in the app. In a browser the question is now asked
// in the app's own dialog (ConfirmHost, mounted once at the root); a phone
// keeps its native one.

import { useEffect, useRef } from 'react';
import { Alert, Modal, Platform, StyleSheet, Text, View } from 'react-native';
import { create } from 'zustand';

import { Button } from './ui';
import { border, colors, radius, space, type } from '../design/tokens';

type Choice = { label: string; variant: 'primary' | 'secondary' | 'danger'; onPress?: () => void };
type Question = { title: string; message: string; choices: Choice[] };

// One question at a time. A second one replaces the first, which is then
// treated as answered no.
const useQuestion = create<{ open: Question | null }>(() => ({ open: null }));

function ask(q: Question) {
  useQuestion.setState({ open: q });
}

export function confirm(opts: {
  title: string;
  message: string;
  confirmLabel: string;
  cancelLabel: string;
  destructive?: boolean;
  onConfirm: () => void;
}): void {
  if (Platform.OS === 'web') {
    return ask({
      title: opts.title,
      message: opts.message,
      choices: [
        { label: opts.confirmLabel, variant: opts.destructive ? 'danger' : 'primary', onPress: opts.onConfirm },
        { label: opts.cancelLabel, variant: 'secondary' },
      ],
    });
  }
  Alert.alert(opts.title, opts.message, [
    { text: opts.cancelLabel, style: 'cancel' },
    {
      text: opts.confirmLabel,
      style: opts.destructive ? 'destructive' : 'default',
      onPress: opts.onConfirm,
    },
  ]);
}

/** Asks which of two things to do, or neither. */
export function choose(opts: {
  title: string;
  message: string;
  cancelLabel: string;
  first: { label: string; onPress: () => void };
  second: { label: string; onPress: () => void };
}): void {
  if (Platform.OS === 'web') {
    return ask({
      title: opts.title,
      message: opts.message,
      choices: [
        { label: opts.first.label, variant: 'danger', onPress: opts.first.onPress },
        { label: opts.second.label, variant: 'danger', onPress: opts.second.onPress },
        { label: opts.cancelLabel, variant: 'secondary' },
      ],
    });
  }
  Alert.alert(opts.title, opts.message, [
    { text: opts.cancelLabel, style: 'cancel' },
    { text: opts.first.label, style: 'destructive', onPress: opts.first.onPress },
    { text: opts.second.label, style: 'destructive', onPress: opts.second.onPress },
  ]);
}

/**
 * Draws the question confirm and choose ask in a browser. Escape (and the back
 * button, were it ever shown on a phone) closes it as a no. The dialog takes
 * focus when it opens, so a keyboard starts inside it, and the modal keeps it
 * there until it closes. No open animation: react-native-web turns on Escape
 * and the focus trap only once the modal has finished opening.
 *
 * A question belongs to the screen that asked it. A new `route` (the browser's
 * Back, say) or the host going away drops it as a no, so it can never be
 * answered over a screen it is not about.
 */
export function ConfirmHost({ route }: { route?: string }) {
  const q = useQuestion((s) => s.open);
  const card = useRef<View>(null);

  useEffect(() => {
    if (q && Platform.OS === 'web') (card.current as unknown as { focus?: () => void } | null)?.focus?.();
  }, [q]);

  useEffect(() => () => useQuestion.setState({ open: null }), [route]);
  // Back/Forward between two history entries of the same path keeps `route`:
  // the question still belongs to the entry that asked it.
  useEffect(() => {
    if (Platform.OS !== 'web' || typeof window?.addEventListener !== 'function') return;
    const drop = () => useQuestion.setState({ open: null });
    window.addEventListener('popstate', drop);
    return () => window.removeEventListener('popstate', drop);
  }, []);

  const close = () => useQuestion.setState({ open: null });
  // Only the question on screen can be answered. A press that arrives for one
  // already answered or replaced (a double click, a newer question) does
  // nothing.
  const answer = (asked: Question, c: Choice) => {
    if (useQuestion.getState().open !== asked) return;
    close();
    c.onPress?.();
  };

  return (
    <Modal
      visible={!!q}
      transparent
      onRequestClose={close}
      aria-labelledby={TITLE_ID}
      aria-describedby={MESSAGE_ID}
    >
      {q ? (
        <View style={styles.scrim}>
          <View ref={card} testID="confirm-dialog" tabIndex={-1} accessibilityViewIsModal style={styles.card}>
            <Text nativeID={TITLE_ID} accessibilityRole="header" style={styles.title}>
              {q.title}
            </Text>
            <Text nativeID={MESSAGE_ID} style={styles.message}>
              {q.message}
            </Text>
            <View style={styles.choices}>
              {q.choices.map((c, i) => (
                <Button key={i} label={c.label} variant={c.variant} onPress={() => answer(q, c)} />
              ))}
            </View>
          </View>
        </View>
      ) : null}
    </Modal>
  );
}

// The host is mounted once, so fixed ids are unique on the page.
const TITLE_ID = 'confirm-title';
const MESSAGE_ID = 'confirm-message';

const styles = StyleSheet.create({
  // The one place a tint covers the screen: a question that has to be answered
  // before anything behind it can be touched.
  scrim: {
    flex: 1,
    justifyContent: 'center',
    alignItems: 'center',
    padding: space.gutter,
    backgroundColor: 'rgba(0,0,0,0.45)',
  },
  card: {
    width: '100%',
    maxWidth: 420,
    backgroundColor: colors.paper,
    borderColor: colors.ink,
    borderWidth: border.rest,
    borderRadius: radius.card,
    padding: space.xl,
    gap: space.md,
  },
  title: { ...type.title, color: colors.ink },
  message: { ...type.body, color: colors.ink },
  choices: { gap: space.sm, marginTop: space.sm },
});
