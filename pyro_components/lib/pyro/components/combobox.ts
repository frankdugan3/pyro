// The controller of Pyro.Components.Combobox. The caller searches and
// owns the choice: typing sends `search` with the text 200 ms after the
// last key, the caller sets `options` (with `loading` and `failed`), and
// a choice sends `change` with the new `selected` list, which the caller
// sets. This keeps what is the user's while they work: the open list
// (a manual popover under the control), its active option
// (`aria-activedescendant`, `data-active`) and the typed text.
//
// With `free_text` the options are suggestions: the typed text is the
// value, which Enter or leaving the input commits (one more value of
// `multiple`, as a tag input).
//
// Keys: Down opens or moves, Up moves, Alt+Up closes, Enter chooses (or,
// with `free_text`, adds the typed text), Escape closes (or restores the
// label), Tab chooses the active option after arrow keys, Backspace in an
// empty `multiple` input removes the last chip. Leaving the combobox
// closes it and restores the label. Attributes go through `js`, so a
// LiveView patch keeps them. The generated popover (`popover` in the DSL)
// sets the input's `aria-expanded` from the list's popover.
interface Option {
  value: string;
  label: string;
}

import type { Context } from "./combobox.context";

interface Session {
  context: Context;
  timer: ReturnType<typeof setTimeout> | undefined;
  active: string | null;
  /** The active option comes from the arrow keys (Tab chooses it). */
  navigated: boolean;
  observer: MutationObserver;
  root: HTMLElement;
}

const DEBOUNCE = 200;
const sessions = new WeakMap<HTMLElement, Session>();

const part = <T extends HTMLElement>(root: HTMLElement, name: string): T | null =>
  root.querySelector<T>(`[data-part~="${name}"]`);

const inputOf = (root: HTMLElement): HTMLInputElement | null => part<HTMLInputElement>(root, "input");
const popupOf = (root: HTMLElement): HTMLElement | null => part(root, "popup");

const optionsOf = (root: HTMLElement): HTMLElement[] =>
  Array.from(root.querySelectorAll<HTMLElement>('[role="option"]'));

const optionOf = (el: HTMLElement): Option => ({ value: el.dataset.value ?? "", label: el.dataset.label ?? "" });

const rootOf = (el: Element): HTMLElement | null => el.closest<HTMLElement>(".pyro-combobox");

const selectedOf = (s: Session): Option[] => s.context.props.selected ?? [];
const labelOf = (s: Session): string => (s.context.props.multiple ? "" : (selectedOf(s)[0]?.label ?? ""));
const inactive = (s: Session): boolean => s.context.props.disabled === true || s.context.props.readOnly === true;
const isOpen = (root: HTMLElement): boolean => popupOf(root)?.matches(":popover-open") ?? false;

/** Gives the options their ids and marks the active one. */
function mark(root: HTMLElement, s: Session, reveal: boolean): void {
  const input = inputOf(root);
  const list = part(root, "listbox");
  if (!input || !list) return;
  const options = optionsOf(root);
  if (s.active !== null && !options.some((o) => o.dataset.value === s.active)) s.active = null;
  let current: HTMLElement | undefined;

  options.forEach((option, i) => {
    const id = `${list.id}-${i + 1}`;
    if (option.id !== id) s.context.js.setAttribute(option, "id", id);
    const on = option.dataset.value === s.active;
    if (on) current = option;
    if (on && !option.hasAttribute("data-active")) s.context.js.setAttribute(option, "data-active", "");
    if (!on && option.hasAttribute("data-active")) s.context.js.removeAttribute(option, "data-active");
  });

  if (current && isOpen(root)) s.context.js.setAttribute(input, "aria-activedescendant", current.id);
  else s.context.js.removeAttribute(input, "aria-activedescendant");
  if (current && reveal) current.scrollIntoView({ block: "nearest" });
}

function open(root: HTMLElement, s: Session): void {
  const popup = popupOf(root);
  const input = inputOf(root);
  if (!popup || !input || inactive(s) || isOpen(root)) return;
  popup.showPopover();
  search(root, s, input.value === labelOf(s) ? "" : input.value, 0);
}

function close(root: HTMLElement, s: Session): void {
  clearTimeout(s.timer);
  s.timer = undefined;
  s.active = null;
  s.navigated = false;
  const popup = popupOf(root);
  if (popup && isOpen(root)) popup.hidePopover();
  mark(root, s, false);
}

function send(s: Session, name: "search" | "change", detail: object): void {
  s.context.emit(name, detail);
}

function search(_root: HTMLElement, s: Session, text: string, delay: number): void {
  clearTimeout(s.timer);
  const run = (): void => {
    s.timer = undefined;
    send(s, "search", { text });
  };
  if (delay > 0) s.timer = setTimeout(run, delay);
  else run();
}

function setText(root: HTMLElement, text: string): void {
  const input = inputOf(root);
  if (input && input.value !== text) input.value = text;
}

function commit(s: Session, next: Option[]): void {
  send(s, "change", { value: next });
}

function choose(root: HTMLElement, s: Session, option: Option): void {
  const selected = selectedOf(s);
  if (s.context.props.multiple) {
    const has = selected.some((o) => o.value === option.value);
    commit(s, has ? selected.filter((o) => o.value !== option.value) : [...selected, option]);
    setText(root, "");
  } else {
    commit(s, [option]);
    setText(root, option.label);
    close(root, s);
  }
}

function move(root: HTMLElement, s: Session, delta: number): void {
  const options = optionsOf(root);
  if (options.length === 0) return;
  const i = options.findIndex((o) => o.dataset.value === s.active);
  const j = i < 0 ? (delta > 0 ? 0 : options.length - 1) : Math.max(0, Math.min(options.length - 1, i + delta));
  s.active = options[j]?.dataset.value ?? null;
  s.navigated = true;
  mark(root, s, true);
}

/**
 * Leaving the combobox. A single choice: the text goes back to its label.
 * Free text: the typed text is the value (one value, or one more of
 * `multiple`), and an emptied single input clears it.
 */
function settle(root: HTMLElement, s: Session): void {
  const input = inputOf(root);
  if (!input) return;
  const text = input.value.trim();
  const selected = selectedOf(s);

  if (s.context.props.freeText && s.context.props.multiple) {
    if (text !== "" && !selected.some((o) => o.value === text)) commit(s, [...selected, { value: text, label: text }]);
    if (text !== "") setText(root, "");
  } else if (s.context.props.freeText) {
    const current = selected[0];
    if (text === "" && current) commit(s, []);
    else if (text !== "" && current?.label !== text) commit(s, [{ value: text, label: text }]);
  } else if (!s.context.props.multiple) {
    if (text === "" && selected.length > 0) commit(s, []);
    else setText(root, labelOf(s));
  }
}

export function mount(root: HTMLElement, context: Context): void {
  // New options make the first one active, unless free text is typed.
  const observer = new MutationObserver((records) => {
    const s = sessions.get(root);
    if (!s || !records.some((r) => r.type === "childList")) return;
    const first = optionsOf(root)[0];
    if (!s.navigated) s.active = isOpen(root) && first && !s.context.props.freeText ? (first.dataset.value ?? null) : null;
    mark(root, s, false);
  });
  const list = part(root, "listbox");
  if (list) observer.observe(list, { childList: true, subtree: true });
  const s: Session = { context, timer: undefined, active: null, navigated: false, observer, root };
  sessions.set(root, s);
  setText(root, labelOf(s));
  mark(root, s, false);
}

export function update(root: HTMLElement, context: Context): void {
  const s = sessions.get(root);
  if (!s) return;
  const before = labelOf(s);
  s.context = context;
  // A new choice of the caller shows its label, unless the user is typing.
  if (labelOf(s) !== before || document.activeElement !== inputOf(root)) setText(root, labelOf(s));
  mark(root, s, false);
}

export function unmount(root: HTMLElement): void {
  const s = sessions.get(root);
  if (!s) return;
  clearTimeout(s.timer);
  s.observer.disconnect();
  sessions.delete(root);
}

export function typed(input: HTMLInputElement, _event: Event, _context: Context): void {
  const root = rootOf(input);
  const s = root && sessions.get(root);
  if (!root || !s) return;
  s.navigated = false;
  if (!isOpen(root)) open(root, s);
  search(root, s, input.value, DEBOUNCE);
}

export function key(input: HTMLInputElement, event: KeyboardEvent, _context: Context): void {
  const root = rootOf(input);
  const s = root && sessions.get(root);
  if (!root || !s || inactive(s)) return;
  const active = optionsOf(root).find((o) => o.dataset.value === s.active);

  switch (event.key) {
    case "ArrowDown":
      event.preventDefault();
      if (!isOpen(root)) open(root, s);
      else move(root, s, 1);
      break;
    case "ArrowUp":
      event.preventDefault();
      if (event.altKey) close(root, s);
      else if (isOpen(root)) move(root, s, -1);
      else open(root, s);
      break;
    case "Enter":
      if (isOpen(root) && active) {
        event.preventDefault();
        choose(root, s, optionOf(active));
      } else if (s.context.props.freeText && input.value.trim() !== "") {
        event.preventDefault();
        const text = input.value.trim();
        const selected = selectedOf(s);
        if (s.context.props.multiple) {
          if (!selected.some((o) => o.value === text)) commit(s, [...selected, { value: text, label: text }]);
          setText(root, "");
        } else {
          commit(s, [{ value: text, label: text }]);
          close(root, s);
        }
      } else if (isOpen(root)) {
        event.preventDefault();
        close(root, s);
      }
      break;
    case "Escape":
      if (isOpen(root)) {
        event.preventDefault();
        close(root, s);
      } else if (input.value !== labelOf(s)) {
        event.preventDefault();
        setText(root, labelOf(s));
      }
      break;
    case "Tab":
      if (isOpen(root) && active && s.navigated) choose(root, s, optionOf(active));
      close(root, s);
      break;
    case "Backspace": {
      const selected = selectedOf(s);
      const last = selected[selected.length - 1];
      if (s.context.props.multiple && input.value === "" && last) {
        event.preventDefault();
        commit(s, selected.slice(0, -1));
      }
      break;
    }
  }
}

export function leave(root: HTMLElement, event: FocusEvent, _context: Context): void {
  const s = sessions.get(root);
  if (!s) return;
  if (event.relatedTarget instanceof Node && root.contains(event.relatedTarget)) return;
  close(root, s);
  settle(root, s);
}

// A press on the control (not on a button) focuses the input; a press in
// the list keeps the focus in it.
export function press(el: HTMLElement, event: MouseEvent, _context: Context): void {
  const root = rootOf(el);
  if (!root || !(event.target instanceof Element)) return;
  if (event.target.closest("button, [role=option]")) event.preventDefault();
  else if (event.target !== inputOf(root)) {
    event.preventDefault();
    inputOf(root)?.focus();
  }
}

export function toggle(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const root = rootOf(button);
  const s = root && sessions.get(root);
  if (!root || !s) return;
  if (isOpen(root)) close(root, s);
  else open(root, s);
  inputOf(root)?.focus();
}

export function clear(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const root = rootOf(button);
  const s = root && sessions.get(root);
  if (!root || !s) return;
  commit(s, []);
  setText(root, "");
  inputOf(root)?.focus();
}

export function remove(_chips: HTMLElement, event: MouseEvent, _context: Context): void {
  const button = event.target instanceof Element ? event.target.closest<HTMLElement>("[data-value]") : null;
  const root = button && rootOf(button);
  const s = root && sessions.get(root);
  if (!button || !root || !s) return;
  commit(s, selectedOf(s).filter((o) => o.value !== button.dataset.value));
  inputOf(root)?.focus();
}

export function hover(_list: HTMLElement, event: PointerEvent, _context: Context): void {
  const option = event.target instanceof Element ? event.target.closest<HTMLElement>('[role="option"]') : null;
  const root = option && rootOf(option);
  const s = root && sessions.get(root);
  if (!option || !root || !s || option.dataset.value === s.active) return;
  s.active = option.dataset.value ?? null;
  s.navigated = false;
  mark(root, s, false);
}

export function pick(_list: HTMLElement, event: MouseEvent, _context: Context): void {
  const option = event.target instanceof Element ? event.target.closest<HTMLElement>('[role="option"]') : null;
  const root = option && rootOf(option);
  const s = root && sessions.get(root);
  if (option && root && s) choose(root, s, optionOf(option));
}
