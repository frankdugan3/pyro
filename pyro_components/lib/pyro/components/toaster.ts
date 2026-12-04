// The controller of Pyro.Components.Toaster. The toasts are the `<li>`s
// with a `data-duration` that the caller renders in the list, oldest
// first. Each has a timer that sends `dismiss` with its `data-value` when
// the time runs out; it stops while the pointer is over the toast or the
// focus is in it (the style stops the bar of the time left at the same
// moments). Only the newest `max` toasts show: the older ones are hidden
// at once and get one `dismiss`. A click on a toast's Dismiss button sends
// `dismiss`; on its action, `toast-action` and then `dismiss`. A
// MutationObserver sees the caller add and remove toasts.
import type { Context } from "./toaster.context";

interface Timer {
  remaining: number;
  startedAt: number;
  handle: ReturnType<typeof setTimeout> | undefined;
  hovered: boolean;
  focused: boolean;
}

interface Session {
  context: Context;
  timers: Map<string, Timer>;
  pushed: Set<string>;
  observer: MutationObserver;
}

const sessions = new WeakMap<HTMLElement, Session>();

const toastsOf = (root: HTMLElement): HTMLElement[] =>
  Array.from(root.querySelectorAll<HTMLElement>("li[data-duration]"));

const valueOf = (el: Element): string => el.getAttribute("data-value") ?? "";

const toastOf = (event: Event): HTMLElement | null =>
  event.target instanceof Element ? event.target.closest<HTMLElement>("li[data-duration]") : null;

function run(session: Session, id: string, timer: Timer): void {
  const held = timer.hovered || timer.focused;
  const running = timer.handle !== undefined;

  if (held && running) {
    clearTimeout(timer.handle);
    timer.handle = undefined;
    timer.remaining = Math.max(0, timer.remaining - (Date.now() - timer.startedAt));
  } else if (!held && !running && timer.remaining > 0) {
    timer.startedAt = Date.now();
    timer.handle = setTimeout(() => {
      timer.handle = undefined;
      timer.remaining = 0;
      session.context.emit("dismiss", { id });
    }, timer.remaining);
  }
}

function sync(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  const { context, timers, pushed } = session;
  const all = toastsOf(root);
  const max = context.props.max ?? 4;
  const cut = max > 0 ? Math.max(0, all.length - max) : 0;
  const shown = all.slice(cut);
  const ids = new Set(shown.map(valueOf));

  // The older toasts are pushed out: hidden at once, and the caller
  // removes them on `dismiss`.
  const present = new Set(all.map(valueOf));
  for (const id of pushed) if (!present.has(id)) pushed.delete(id);
  for (const el of all.slice(0, cut)) {
    context.js.setAttribute(el, "data-pushed", "");
    const id = valueOf(el);
    if (pushed.has(id)) continue;
    pushed.add(id);
    context.emit("dismiss", { id });
  }
  for (const el of shown) if (el.hasAttribute("data-pushed")) context.js.removeAttribute(el, "data-pushed");

  for (const [id, timer] of timers) {
    if (ids.has(id)) continue;
    clearTimeout(timer.handle);
    timers.delete(id);
  }

  for (const el of shown) {
    const id = valueOf(el);
    if (timers.has(id)) continue;
    const timer: Timer = {
      remaining: Number(el.dataset.duration) || 5000,
      startedAt: 0,
      handle: undefined,
      hovered: false,
      focused: false,
    };
    timers.set(id, timer);
    run(session, id, timer);
  }
}

export function mount(root: HTMLElement, context: Context): void {
  const observer = new MutationObserver((records) => {
    if (records.some((r) => r.type === "childList")) sync(root);
  });
  observer.observe(root, { childList: true, subtree: true });
  sessions.set(root, { context, timers: new Map(), pushed: new Set(), observer });
  sync(root);
}

export function update(root: HTMLElement, context: Context): void {
  const session = sessions.get(root);
  if (!session) return;
  session.context = context;
  sync(root);
}

export function unmount(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  session.observer.disconnect();
  for (const timer of session.timers.values()) clearTimeout(timer.handle);
  sessions.delete(root);
}

function hold(root: HTMLElement, event: Event, key: "hovered" | "focused", on: boolean): void {
  const session = sessions.get(root);
  const el = toastOf(event);
  if (!session || !el) return;
  // Moving within the toast keeps it held.
  const related = event instanceof MouseEvent || event instanceof FocusEvent ? event.relatedTarget : null;
  if (!on && related instanceof Node && el.contains(related)) return;
  const id = valueOf(el);
  const timer = session.timers.get(id);
  if (!timer) return;
  timer[key] = on;
  run(session, id, timer);
}

export function enter(root: HTMLElement, event: MouseEvent, _context: Context): void {
  hold(root, event, "hovered", true);
}

export function leave(root: HTMLElement, event: MouseEvent, _context: Context): void {
  hold(root, event, "hovered", false);
}

export function focused(root: HTMLElement, event: FocusEvent, _context: Context): void {
  hold(root, event, "focused", true);
}

export function blurred(root: HTMLElement, event: FocusEvent, _context: Context): void {
  hold(root, event, "focused", false);
}

export function choose(root: HTMLElement, event: MouseEvent, { emit }: Context): void {
  const el = toastOf(event);
  if (!el || !(event.target instanceof Element)) return;
  const id = valueOf(el);
  if (event.target.closest('[data-part~="action"]')) {
    emit("toast-action", { id });
    emit("dismiss", { id });
  } else if (event.target.closest('[data-part~="dismiss"]')) {
    emit("dismiss", { id });
  }
}
