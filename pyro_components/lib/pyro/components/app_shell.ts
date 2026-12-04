// The controller of Pyro.Components.AppShell: the skip link moves the focus
// to the main content without changing the URL; a link in the phone menu
// closes it; and the menu closes when the window grows wider than a phone.
// The menu is a Drawer that the caller opens and closes (`menu_open`).
import type { Context } from "./app-shell.context";

// The width up to which the shell is a phone's: the CSS of the shell says the same.
const PHONE = "(width <= 40rem)";

interface Session {
  context: Context;
  query: MediaQueryList;
  listener: () => void;
}

const sessions = new WeakMap<HTMLElement, Session>();

// The caller's `menu_open`, as the menu button tells it.
const isOpen = (root: HTMLElement): boolean =>
  root.querySelector('[data-part~="menu"]')?.getAttribute("aria-expanded") === "true";

export function skip(link: HTMLElement, event: MouseEvent, _context: Context): void {
  const href = link.getAttribute("href") ?? "";
  const main = href.startsWith("#") ? document.getElementById(href.slice(1)) : null;
  if (!main) return;
  event.preventDefault();
  main.focus();
  main.scrollIntoView({ block: "start" });
}

// A link of the menu closes it (after the navigation starts).
export function navClick(_nav: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (event.target instanceof Element && event.target.closest("a[href]"))
    emit("close-menu", { reason: "navigate" });
}

export function mount(root: HTMLElement, context: Context): void {
  if (typeof window.matchMedia !== "function") return;
  const query = window.matchMedia(PHONE);
  const session: Session = {
    context,
    query,
    listener: () => {
      if (!query.matches && isOpen(root)) session.context.emit("close-menu", { reason: "resize" });
    },
  };
  query.addEventListener("change", session.listener);
  sessions.set(root, session);
}

export function update(root: HTMLElement, context: Context): void {
  const session = sessions.get(root);
  if (session) session.context = context;
}

export function unmount(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  session.query.removeEventListener("change", session.listener);
  sessions.delete(root);
}
