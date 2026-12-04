// The controller of Pyro.Components.Menu, a menu button: Down or Up on the
// trigger opens the menu on its first or last item; opening by a click
// focuses the first item; Tab closes it (the keys are the template's, which
// call these functions); choosing an item that is not
// disabled sends `select` and closes it. The browser closes it on Escape
// or a press outside, gives the focus back to the trigger, and derives the
// trigger's expanded state.
import type { Context } from "./menu.context";

// The items: actions, links and checkable items.
const ITEM = '[role="menuitem"], [role="menuitemcheckbox"], [role="menuitemradio"]';

const items = (menu: HTMLElement): HTMLElement[] => Array.from(menu.querySelectorAll<HTMLElement>(ITEM));

// The menu of the trigger: the popover that it targets.
const menuOf = (trigger: HTMLElement): HTMLElement | null => {
  const id = trigger.getAttribute("popovertarget");
  return id ? document.getElementById(id) : null;
};

/** Opens the menu on its first or last item, or moves there when it is open. */
function open(trigger: HTMLElement, at: "first" | "last"): void {
  const menu = menuOf(trigger);
  if (!menu) return;
  menu.dataset.focus = at;
  if (!menu.matches(":popover-open")) menu.showPopover();
  else focusItem(menu);
}

// Down and Up on the trigger (the template's keys).
export function openFirst(trigger: HTMLElement, _event: KeyboardEvent, _context: Context): void {
  open(trigger, "first");
}

export function openLast(trigger: HTMLElement, _event: KeyboardEvent, _context: Context): void {
  open(trigger, "last");
}

// Tab in the menu closes it; the key goes on, and the focus moves.
export function close(menu: HTMLElement, _event: KeyboardEvent, _context: Context): void {
  if (menu.matches(":popover-open")) menu.hidePopover();
}

export function toggled(menu: HTMLElement, event: ToggleEvent, _context: Context): void {
  if (event.newState === "open") focusItem(menu);
}

export function choose(menu: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (!(event.target instanceof Element)) return;
  const item = event.target.closest<HTMLElement>(ITEM);
  if (!item || !menu.contains(item) || item.getAttribute("aria-disabled") === "true") return;
  if (!(item instanceof HTMLAnchorElement)) emit("select", { id: item.dataset.value ?? "" });
  menu.hidePopover();
}

function focusItem(menu: HTMLElement): void {
  const list = items(menu);
  const item = menu.dataset.focus === "last" ? list[list.length - 1] : list[0];
  delete menu.dataset.focus;
  item?.focus();
}
