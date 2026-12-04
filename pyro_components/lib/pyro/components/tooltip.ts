// The controller of Pyro.Components.Tooltip: the hint shows on hover and on
// focus. A browser with `interestfor` does it itself: the trigger gets the
// attribute, and the browser's delays and Escape apply. Elsewhere the hint
// is a popover that shows a moment after the pointer enters (at once on
// focus) and hides when the pointer or the focus leaves, and on Escape.
// Either way the trigger is the hint's anchor, as Popover's `anchor` is.
import type { Context } from "./tooltip.context";

// The delays before the hint shows on hover and hides after a leave.
const SHOW = 500;
const HIDE = 150;

interface Session {
  timer: ReturnType<typeof setTimeout> | undefined;
  listeners: Array<[string, (event: Event) => void]>;
}

const sessions = new WeakMap<HTMLElement, Session>();

const interest = (): boolean =>
  typeof HTMLButtonElement !== "undefined" && "interestForElement" in HTMLButtonElement.prototype;

/** Adds one declaration to an element's `style`, as Popover's controller does. */
function setStyle(el: Element, js: Context["js"], property: string, value: string): void {
  const kept = (el.getAttribute("style") ?? "")
    .split(";")
    .map((d) => d.trim())
    .filter((d) => d !== "" && !d.startsWith(`${property}:`));
  const text = [...kept, `${property}: ${value}`].join("; ");
  if (text !== (el.getAttribute("style") ?? "")) js.setAttribute(el, "style", text);
}

const parts = (root: HTMLElement): [HTMLElement, HTMLElement] | null => {
  const trigger = root.querySelector<HTMLElement>('[data-part~="trigger"]');
  const tip = root.querySelector<HTMLElement>('[data-part~="tip"]');
  return trigger && tip ? [trigger, tip] : null;
};

// Each render: the anchor (a patch may drop the styles), then the
// listeners, once. `placement` itself is CSS's.
export function update(root: HTMLElement, { js }: Context): void {
  const found = parts(root);
  if (!found) return;
  const [trigger, tip] = found;
  const name = `--pyro-tip-${tip.id}`;
  setStyle(trigger, js, "anchor-name", name);
  setStyle(tip, js, "position-anchor", name);
  if (interest()) {
    if (trigger.getAttribute("interestfor") !== tip.id) js.setAttribute(trigger, "interestfor", tip.id);
    return;
  }
  if (sessions.has(root)) return;

  const session: Session = { timer: undefined, listeners: [] };
  const later = (ms: number, open: boolean) => {
    clearTimeout(session.timer);
    session.timer = setTimeout(() => {
      if (!tip.isConnected) return;
      const shown = tip.matches(":popover-open");
      if (open && !shown) tip.showPopover();
      else if (!open && shown) tip.hidePopover();
    }, ms);
  };

  const on = (type: string, listener: (event: Event) => void) => {
    root.addEventListener(type, listener);
    session.listeners.push([type, listener]);
  };

  on("pointerenter", () => later(SHOW, true));
  on("pointerleave", () => later(HIDE, false));
  on("focusin", () => later(0, true));
  on("focusout", () => later(0, false));

  sessions.set(root, session);
}

// Escape on the trigger (the template's key, which lets the key go on):
// an open hint hides, and takes the key, so a dialog around it stays open.
// A browser with `interestfor` hides it itself.
export function hide(trigger: HTMLElement, event: KeyboardEvent, _context: Context): void {
  const root = trigger.parentElement;
  const tip = root ? parts(root)?.[1] : null;
  if (!root || !tip || interest() || !tip.matches(":popover-open")) return;
  event.preventDefault();
  event.stopPropagation();
  clearTimeout(sessions.get(root)?.timer);
  tip.hidePopover();
}

export function unmount(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  clearTimeout(session.timer);
  for (const [type, listener] of session.listeners) root.removeEventListener(type, listener);
  sessions.delete(root);
}
