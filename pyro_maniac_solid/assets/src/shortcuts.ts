// The built-in commands of PyroManiac: keyboard shortcuts on the controls
// that the runtime and the lowering render (record Previous and Next, a
// form's Save, the next and the previous view of a `:pm-bind` switcher; the
// filter is FilterBar's own, `Pyro.Components.FilterBar:filter`). They
// are Pyro commands, as `:shortcut` lowers them:
// `data-shortcut` (the stable id that the user's keys are kept by),
// `data-shortcut-keys` (the default keys), `aria-keyshortcuts` and
// `data-shortcut-label` (the text of the help). KeyboardHelp runs them,
// lists them, and lets the user change or turn them off (`pyro-shortcuts`,
// kept in `PyroManiac.Preferences`).

import type { MessageKey } from './messages';

export interface ShortcutCommand {
  /** The id of the command, which the user's keys are kept by. */
  id: string;
  /** The default keys, as `:shortcut` writes them (`J`, `Mod+S`). */
  keys: string;
  /** The `aria-keyshortcuts` of the keys (`Mod` is `Control`). */
  aria: string;
  /** The text of the help, a string of the runtime. */
  label: MessageKey;
}

const command = (name: string, keys: string, aria: string, label: MessageKey): ShortcutCommand => ({
  id: `PyroManiac:${name}`,
  keys,
  aria,
  label,
});

/** The built-in commands. */
export const COMMANDS = {
  recordPrevious: command('record_previous', 'K', 'K', 'previousRecord'),
  recordNext: command('record_next', 'J', 'J', 'nextRecord'),
  save: command('save', 'Mod+S', 'Control+S', 'save'),
  viewPrevious: command('view_previous', 'Shift+V', 'Shift+V', 'previousView'),
  viewNext: command('view_next', 'V', 'V', 'nextView'),
} satisfies Record<string, ShortcutCommand>;

/** The attributes of a command on its element, as the `:shortcut` lowering writes them. */
export interface ShortcutAttributes {
  id?: string;
  keys?: string;
  aria?: string;
  label?: string;
}

/** The attributes of `command`, its label in the locale (`m`). */
export function commandAttributes(command: ShortcutCommand, m: (key: MessageKey) => string): ShortcutAttributes {
  return { id: command.id, keys: command.keys, aria: command.aria, label: m(command.label) };
}

/** The keys as a button shows them: the first alternative, `Mod` as `Ctrl` (KeyboardHelp shows ⌘ on a Mac). */
export function shownKeys(command: ShortcutCommand): string {
  return command.keys.split('|')[0].trim().replace(/(^|\+)Mod\+/, '$1Ctrl+');
}

/**
 * A `ref` that makes the element a command: for a control of the app's
 * components (`ButtonProps.ref`, the native control), whose props take no
 * attributes. The help names it by its accessible name (its label).
 */
export function commandRef(command: ShortcutCommand): (element: HTMLElement) => void {
  return (element) => {
    element.setAttribute('data-shortcut', command.id);
    element.setAttribute('data-shortcut-keys', command.keys);
    element.setAttribute('aria-keyshortcuts', command.aria);
  };
}

const SUBMIT = 'button[type="submit"], input[type="submit"]';

/**
 * A `<form>`'s ref, or a Card's (`:pm-form` lowers it): while the focus is in the form, its
 * submit buttons are the Save command (`COMMANDS.save`, Mod+S), so the
 * focused form saves and no other. KeyboardHelp runs it, in the open modal
 * dialog when there is one.
 */
export function formSaveCommand(form: HTMLElement): void {
  const mark = commandRef(COMMANDS.save);
  const buttons = () => [...form.querySelectorAll<HTMLElement>(SUBMIT)];
  const unmark = () => {
    for (const button of buttons()) {
      if (button.getAttribute('data-shortcut') !== COMMANDS.save.id) continue;
      for (const name of ['data-shortcut', 'data-shortcut-keys', 'aria-keyshortcuts']) button.removeAttribute(name);
    }
  };
  form.addEventListener('focusin', () => {
    for (const button of buttons()) mark(button);
  });
  form.addEventListener('focusout', (event) => {
    const next = event.relatedTarget;
    if (!(next instanceof Node && form.contains(next))) unmark();
  });
}
