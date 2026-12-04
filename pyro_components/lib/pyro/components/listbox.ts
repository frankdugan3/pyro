// The controller of Pyro.Components.Listbox, a multi-select listbox whose
// selection is the caller's. The generated active descendant keeps the
// active option (the focus stays on the list): Up and Down, Home, End and
// a letter move it, and so does a click. The template's keys change the
// selection with these functions: Space and Enter toggle the active
// option, Shift with Up or Down also selects the option it reaches (the
// key goes on, and the active descendant moves), Ctrl or Cmd+A selects
// all (or none, when all are); a click toggles an option. A change sends
// `change` with the selected values in the order of the options; the list
// does not mark them itself. A read-only list (`data-read-only` on the
// root) moves but does not change.
import type { Context } from "./listbox.context";

const optionsOf = (list: HTMLElement): HTMLElement[] =>
  Array.from(list.querySelectorAll<HTMLElement>('[role="option"]'));

const selected = (option: HTMLElement): boolean => option.getAttribute("aria-selected") === "true";

const activeIndex = (options: HTMLElement[]): number => options.findIndex((o) => o.hasAttribute("data-active"));

/** The selected values after a change, in the order of the options. */
function send(list: HTMLElement, emit: Context["emit"], pick: (option: HTMLElement) => boolean): void {
  if (list.closest("[data-read-only]") !== null) return;
  emit("change", { value: optionsOf(list).filter(pick).map((o) => o.dataset.value ?? "") });
}

/** Selects the option `by` away from the active one, which the active descendant moves to next. */
function selectReached(list: HTMLElement, by: number, emit: Context["emit"]): void {
  const options = optionsOf(list);
  if (options.length === 0) return;
  const i = activeIndex(options);
  const reached = options[Math.min(options.length - 1, Math.max(0, i + by))];
  if (reached && !selected(reached)) send(list, emit, (o) => o === reached || selected(o));
}

export function selectNext(list: HTMLElement, _event: KeyboardEvent, { emit }: Context): void {
  selectReached(list, 1, emit);
}

export function selectPrevious(list: HTMLElement, _event: KeyboardEvent, { emit }: Context): void {
  selectReached(list, -1, emit);
}

export function toggle(list: HTMLElement, _event: KeyboardEvent, { emit }: Context): void {
  const options = optionsOf(list);
  const option = options[activeIndex(options)];
  if (option) send(list, emit, (o) => (o === option ? !selected(o) : selected(o)));
}

export function toggleAll(list: HTMLElement, _event: KeyboardEvent, { emit }: Context): void {
  const options = optionsOf(list);
  if (options.length === 0) return;
  const all = options.every(selected);
  send(list, emit, () => !all);
}

export function click(list: HTMLElement, event: MouseEvent, { emit }: Context): void {
  const option = event.target instanceof Element ? event.target.closest<HTMLElement>('[role="option"]') : null;
  if (!option || !list.contains(option)) return;
  send(list, emit, (o) => (o === option ? !selected(o) : selected(o)));
}
