// The controller of Pyro.Components.KeyboardHelp: the runtime of the
// page's commands (`:shortcut`, `Pyro.Keys.Extension`).
//
// A command is an element with `data-shortcut` (its id) and
// `data-shortcut-keys` (its default keys: `N`, `Mod+K | /`, `G B`). One
// `keydown` listener on `window` runs them: the first KeyboardHelp that
// mounts owns it. The user's keys stay in `localStorage` under
// `pyro-shortcuts`, `{ id: keys }` ("" turns a command off); a `storage`
// event for that key (another tab, or the app applying the user's saved
// keys) shows the new keys.
//
// A command activates its element: a control is clicked; a text field,
// or an element that is not a control (a search landmark), gets the focus
// (its first text field, else its first control).
//
// The list (`?`, or `pyro-keyboard-help` on `window`) is built from the
// hidden prototypes of the template (`[data-part~="prototypes"]`), so it
// has the component's look.
import type { Context } from "./keyboard-help.context";

const STORE = "pyro-shortcuts";
const SEQUENCE_MS = 1500;

interface Combo {
  key: string;
  mods: Set<string>;
}

interface Command {
  id: string;
  el: HTMLElement;
  label: string;
  keys: string;
  defaults: string;
  scope: string;
}

interface Session {
  root: HTMLElement;
  context: Context;
  pending: KeyboardEvent[];
  timer?: ReturnType<typeof setTimeout>;
  recording?: string;
  previous?: Element | null;
  onKey: (e: KeyboardEvent) => void;
  onOpen: () => void;
  onStorage: (e: StorageEvent) => void;
  observer?: MutationObserver;
}

const sessions = new WeakMap<HTMLElement, Session>();
let owner: Session | null = null;

const mac = (): boolean => /Mac|iP(hone|ad|od)/.test(navigator.platform);

const part = (root: ParentNode, name: string): HTMLElement | null =>
  root.querySelector<HTMLElement>(`[data-part~="${name}"]`);

// The user's keys -------------------------------------------------------------

function stored(): Record<string, string> {
  try {
    const value = JSON.parse(localStorage.getItem(STORE) ?? "{}");
    return value && typeof value === "object" ? value : {};
  } catch {
    return {};
  }
}

function store(all: Record<string, string>): void {
  try {
    if (Object.keys(all).length === 0) localStorage.removeItem(STORE);
    else localStorage.setItem(STORE, JSON.stringify(all));
  } catch {}
  window.dispatchEvent(
    new CustomEvent("pyro-preference", { detail: { key: STORE, value: Object.keys(all).length ? JSON.stringify(all) : "" } }),
  );
}

// Keys ------------------------------------------------------------------------

const NAMES: Record<string, string> = {
  Space: " ",
  Plus: "+",
  BlockStart: "ArrowUp",
  BlockEnd: "ArrowDown",
};

function combo(text: string): Combo {
  const parts = text.split("+");
  const key = parts.pop() ?? "";
  return { key, mods: new Set(parts.map((m) => m.toLowerCase())) };
}

/** The alternatives of keys, each a sequence of keys. */
function parse(keys: string): Combo[][] {
  return keys
    .split("|")
    .map((alt) => alt.trim())
    .filter(Boolean)
    .map((alt) => alt.split(/\s+/).map(combo));
}

function matches(e: KeyboardEvent, c: Combo): boolean {
  let key = NAMES[c.key] ?? c.key;
  if (c.key === "InlineStart" || c.key === "InlineEnd") {
    const rtl = getComputedStyle(e.target instanceof Element ? e.target : document.documentElement).direction === "rtl";
    key = (c.key === "InlineStart") !== rtl ? "ArrowLeft" : "ArrowRight";
  }
  const letter = /^[A-Z]$/.test(key);
  if (letter ? e.key.toLowerCase() !== key.toLowerCase() : e.key !== key) return false;
  const mod = c.mods.has("mod");
  const ctrl = mod && !mac() ? true : c.mods.has("ctrl");
  const meta = mod && mac() ? true : c.mods.has("meta");
  if (e.ctrlKey !== ctrl || e.metaKey !== meta || e.altKey !== c.mods.has("alt")) return false;
  // A character other than a letter ignores Shift unless the key names it.
  if (key.length === 1 && !letter && !c.mods.has("shift")) return true;
  return e.shiftKey === c.mods.has("shift");
}

const printable = (c: Combo): boolean =>
  (c.key.length === 1 || c.key === "Space" || c.key === "Plus") && ![...c.mods].some((m) => m !== "shift");

/** The keys of a key press, as a command writes them (`Mod+Shift+K`). */
function pressed(e: KeyboardEvent): string | null {
  if (["Shift", "Control", "Alt", "Meta", "CapsLock", "Dead"].includes(e.key)) return null;
  let key = e.key === " " ? "Space" : e.key === "+" ? "Plus" : e.key;
  if (key.length === 1) key = key.toUpperCase();
  const mods: string[] = [];
  if (mac() ? e.metaKey : e.ctrlKey) mods.push("Mod");
  if (mac() ? e.ctrlKey : e.metaKey) mods.push(mac() ? "Ctrl" : "Meta");
  if (e.altKey) mods.push("Alt");
  const letter = /^[A-Z]$/.test(key);
  if (e.shiftKey && (letter || key.length > 1)) mods.push("Shift");
  return [...mods, key].join("+");
}

/** Keys as they show: `Mod` is ⌘ on a Mac, Ctrl elsewhere. */
function shown(c: string): string {
  return c.replace(/(^|\+)Mod(?=\+)/, (_, lead) => `${lead}${mac() ? "⌘" : "Ctrl"}`).replace(/^⌘\+/, "⌘");
}

// Commands --------------------------------------------------------------------

function textField(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  if (target.isContentEditable) return true;
  if (target instanceof HTMLTextAreaElement || target instanceof HTMLSelectElement) return true;
  return target instanceof HTMLInputElement && !["checkbox", "radio", "button", "submit", "reset", "range", "color", "file"].includes(target.type);
}

function scopeOf(el: HTMLElement, root: HTMLElement): string {
  const scope = el.closest<HTMLElement>("[data-shortcut-scope]");
  if (scope) return scope.dataset.shortcutScope ?? "";
  const dialog = el.closest("dialog");
  if (dialog) {
    const named = dialog.getAttribute("aria-label") ?? document.getElementById(dialog.getAttribute("aria-labelledby") ?? "")?.textContent;
    if (named) return named.trim();
  }
  return root.dataset.pageLabel ?? "";
}

function labelOf(el: HTMLElement): string {
  if (el.dataset.shortcutLabel) return el.dataset.shortcutLabel;
  const named = el.getAttribute("aria-label");
  if (named) return named;
  const label = el.querySelector<HTMLElement>('[data-part~="label"]');
  return (label ?? el).textContent?.trim().replace(/\s+/g, " ") ?? "";
}

/** The commands that can run now: shown, enabled, in the open modal dialog if there is one. */
function commands(root: HTMLElement, all = false): Command[] {
  const user = stored();
  const modal = [...document.querySelectorAll("dialog[open]")].filter((d) => d.matches(":modal") && !root.contains(d)).pop();
  return [...document.querySelectorAll<HTMLElement>("[data-shortcut]")]
    .filter((el) => !root.contains(el))
    .filter((el) => all || ((!modal || modal.contains(el)) && el.checkVisibility() && !el.matches(":disabled")))
    .map((el) => {
      const id = el.dataset.shortcut ?? "";
      const defaults = el.dataset.shortcutKeys ?? "";
      return { id, el, label: labelOf(el), defaults, keys: id in user ? user[id] : defaults, scope: scopeOf(el, root) };
    });
}

// The element that shares the deepest ancestor with the focus: the row of
// the focused control before another row's.
function nearest(found: Command[]): Command {
  const focus = document.activeElement;
  let best = found[0];
  let depth = -1;
  for (const c of found) {
    let node: Node | null = c.el;
    while (node && !(focus && node.contains(focus))) node = node.parentNode;
    const shared = node ? depthOf(node) : 0;
    if (shared > depth) {
      depth = shared;
      best = c;
    }
  }
  return best;
}

function depthOf(node: Node): number {
  let d = 0;
  for (let n: Node | null = node; n; n = n.parentNode) d++;
  return d;
}

function onKey(session: Session, e: KeyboardEvent): void {
  const root = session.root;
  const panel = part(root, "panel") as HTMLDialogElement | null;

  if (session.recording !== undefined && panel?.open) {
    record(session, e);
    return;
  }
  if (e.defaultPrevented || e.isComposing || panel?.open) return;
  if (["Shift", "Control", "Alt", "Meta"].includes(e.key)) return;

  const typing = textField(e.target);
  if (!typing && e.key === "?" && !e.ctrlKey && !e.metaKey && !e.altKey && root.dataset.helpKey !== "off") {
    e.preventDefault();
    open(session);
    return;
  }

  const sequence = [...session.pending, e];
  if (!run(session, sequence, typing, e) && session.pending.length > 0) {
    session.pending = [];
    run(session, [e], typing, e);
  }
}

// Runs the command whose keys are the sequence; keeps a sequence that a
// command starts with. True when the sequence was taken.
function run(session: Session, sequence: KeyboardEvent[], typing: boolean, e: KeyboardEvent): boolean {
  const full: Command[] = [];
  let partial = false;

  for (const c of commands(session.root)) {
    for (const alt of parse(c.keys)) {
      if (alt.length < sequence.length) continue;
      if (typing && alt.some(printable)) continue;
      if (!sequence.every((ev, i) => matches(ev, alt[i]))) continue;
      if (alt.length === sequence.length) full.push(c);
      else partial = true;
    }
  }

  clearTimeout(session.timer);
  if (full.length > 0) {
    e.preventDefault();
    session.pending = [];
    activate(nearest(full).el);
    return true;
  }
  if (partial) {
    e.preventDefault();
    session.pending = sequence;
    session.timer = setTimeout(() => (session.pending = []), SEQUENCE_MS);
    return true;
  }
  session.pending = [];
  return false;
}

const CONTROL = 'button, a[href], input, select, textarea, summary, [role~="button"], [role~="tab"], [role~="link"], [role~="menuitem"], [role~="checkbox"], [role~="switch"]';
const TEXT_FIELD = 'input:not([type="checkbox"], [type="radio"], [type="button"], [type="submit"], [type="reset"], [type="range"], [type="color"], [type="file"], [type="hidden"]), textarea, [contenteditable=""], [contenteditable="true"]';

function activate(el: HTMLElement): void {
  if (textField(el)) {
    el.focus();
    return;
  }
  if (el.matches(CONTROL)) {
    el.click();
    return;
  }
  const inner = [...el.querySelectorAll<HTMLElement>(TEXT_FIELD), ...el.querySelectorAll<HTMLElement>(CONTROL)].find(
    (c) => c.checkVisibility() && !c.matches(":disabled"),
  );
  if (inner) inner.focus();
  else el.click();
}

// Shows each command's keys on its element (Button's `shortcut`).
function label(root: HTMLElement): void {
  for (const c of commands(root, true)) {
    const first = parse(c.keys)[0];
    const text = first ? first.map((k) => shown([...k.mods].map(cap).concat(k.key).join("+"))).join(" ") : "";
    const kbd = c.el.querySelector<HTMLElement>(':scope > [data-part~="shortcut"]');
    if (kbd && kbd.textContent !== text) kbd.textContent = text;
    if (kbd) kbd.hidden = text === "";
    const aria = parse(c.keys).filter((alt) => alt.length === 1).map((alt) => aria1(alt[0])).join(" ");
    if (aria) c.el.setAttribute("aria-keyshortcuts", aria);
    else c.el.removeAttribute("aria-keyshortcuts");
  }
}

const cap = (m: string): string => m.charAt(0).toUpperCase() + m.slice(1);

function aria1(c: Combo): string {
  const names: Record<string, string> = { mod: "Control", ctrl: "Control", meta: "Meta", alt: "Alt", shift: "Shift" };
  const key = c.key === "Plus" ? "+" : c.key === "InlineStart" ? "ArrowLeft" : c.key === "InlineEnd" ? "ArrowRight" : (NAMES[c.key] && c.key !== "Space" ? NAMES[c.key] : c.key);
  return [...new Set([...c.mods].map((m) => names[m]))].concat(key).join("+");
}

// The list --------------------------------------------------------------------

function open(session: Session): void {
  const panel = part(session.root, "panel") as HTMLDialogElement | null;
  if (!panel || panel.open) return;
  session.previous = document.activeElement;
  render(session);
  panel.showModal();
}

export function close(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const root = button.closest<HTMLElement>(".pyro-keyboard-help");
  const session = root && sessions.get(root);
  if (session) shut(session);
}

function shut(session: Session): void {
  const panel = part(session.root, "panel") as HTMLDialogElement | null;
  session.recording = undefined;
  if (panel?.open) panel.close();
}

function status(session: Session, text: string): void {
  const el = part(session.root, "status");
  if (el) el.textContent = text;
}

function render(session: Session): void {
  const root = session.root;
  const body = part(root, "body");
  const proto = part(root, "prototypes");
  if (!body || !proto) return;
  body.replaceChildren();

  // The keys of the control that had the focus, and of the parts around it.
  const here: { keys: string; help: string }[] = [];
  for (let el = session.previous instanceof HTMLElement ? session.previous : null; el; el = el.parentElement) {
    if (el.dataset.keysHelp) {
      try {
        here.push(...JSON.parse(el.dataset.keysHelp));
      } catch {}
    }
  }
  if (here.length > 0) body.append(group(proto, root.dataset.hereLabel ?? "", here.map((h) => row(session, proto, h.help, h.keys))));

  const byScope = new Map<string, Command[]>();
  const seen = new Set<string>();
  for (const c of commands(root, true)) {
    if (seen.has(c.id) || !c.el.checkVisibility()) continue;
    seen.add(c.id);
    byScope.set(c.scope, [...(byScope.get(c.scope) ?? []), c]);
  }
  for (const [scope, list] of byScope) body.append(group(proto, scope, list.map((c) => row(session, proto, c.label, c.keys, c))));

  if (body.childElementCount === 0) {
    const none = document.createElement("p");
    none.textContent = root.dataset.noneLabel ?? "";
    body.append(none);
  }
}

function group(proto: HTMLElement, heading: string, rows: HTMLElement[]): HTMLElement {
  const g = part(proto, "group")!.cloneNode(false) as HTMLElement;
  const h = part(proto, "group-heading")!.cloneNode(false) as HTMLElement;
  h.textContent = heading;
  const list = part(proto, "rows")!.cloneNode(false) as HTMLElement;
  list.append(...rows);
  g.append(h, list);
  return g;
}

function row(session: Session, proto: HTMLElement, text: string, keys: string, command?: Command): HTMLElement {
  const r = part(proto, "row")!.cloneNode(false) as HTMLElement;
  const label = part(proto, "label")!.cloneNode(false) as HTMLElement;
  label.textContent = text;
  const cell = part(proto, "keys")!.cloneNode(false) as HTMLElement;
  const alts = parse(keys);
  if (alts.length === 0) cell.textContent = session.root.dataset.offLabel ?? "";
  alts.forEach((alt, i) => {
    if (i > 0) cell.append(" / ");
    alt.forEach((k, j) => {
      if (j > 0) cell.append(" ");
      const kbd = part(proto, "key")!.cloneNode(false) as HTMLElement;
      kbd.textContent = shown([...k.mods].map(cap).concat(k.key).join("+"));
      cell.append(kbd);
    });
  });
  r.append(label, cell);

  if (command) {
    const actions = part(proto, "row-actions")!.cloneNode(false) as HTMLElement;
    const change = part(proto, "change")!.cloneNode(true) as HTMLButtonElement;
    change.setAttribute("aria-label", `${change.textContent?.trim()}: ${text}`);
    change.addEventListener("click", () => {
      session.recording = command.id;
      status(session, session.root.dataset.recordLabel ?? "");
      change.setAttribute("aria-pressed", "true");
    });
    actions.append(change);
    const changed = keys !== command.defaults;
    const other = part(proto, changed ? "reset" : "turn-off")!.cloneNode(true) as HTMLButtonElement;
    other.setAttribute("aria-label", `${other.textContent?.trim()}: ${text}`);
    other.addEventListener("click", () => save(session, command.id, changed ? null : ""));
    if (changed || keys !== "") actions.append(other);
    r.append(actions);
  }
  return r;
}

function record(session: Session, e: KeyboardEvent): void {
  if (e.key === "Escape") {
    e.preventDefault();
    session.recording = undefined;
    status(session, "");
    render(session);
    return;
  }
  if (e.key === "Tab") return;
  const keys = pressed(e);
  if (!keys) return;
  e.preventDefault();
  const id = session.recording!;
  const taken = commands(session.root, true).some(
    (c) => c.id !== id && parse(c.keys).some((alt) => alt.length === 1 && keysOf(alt[0]) === keys),
  );
  if (taken) {
    status(session, session.root.dataset.takenLabel ?? "");
    return;
  }
  save(session, id, keys);
}

const keysOf = (c: Combo): string => [...c.mods].map(cap).concat(c.key).join("+");

// Saves a command's keys ("" turns it off, null resets it).
function save(session: Session, id: string, keys: string | null): void {
  const all = stored();
  if (keys === null) delete all[id];
  else all[id] = keys;
  store(all);
  session.recording = undefined;
  const command = commands(session.root, true).find((c) => c.id === id);
  session.context.emit("change", { id, keys: keys ?? command?.defaults ?? "" });
  status(session, session.root.dataset.savedLabel ?? "");
  label(session.root);
  render(session);
  part(session.root, "panel")?.querySelector<HTMLElement>(`[data-part~="change"]`)?.focus();
}

// Lifecycle -------------------------------------------------------------------

export function mount(root: HTMLElement, context: Context): void {
  const session: Session = {
    root,
    context,
    pending: [],
    onKey: (e) => onKey(session, e),
    onOpen: () => open(session),
    onStorage: (e) => {
      if (e.key !== STORE && e.key !== null) return;
      label(root);
      if ((part(root, "panel") as HTMLDialogElement | null)?.open) render(session);
    },
  };
  sessions.set(root, session);
  if (owner) return;
  owner = session;
  window.addEventListener("keydown", session.onKey);
  window.addEventListener("pyro-keyboard-help", session.onOpen);
  window.addEventListener("storage", session.onStorage);
  part(root, "panel")?.addEventListener("close", () => {
    session.recording = undefined;
    status(session, "");
    if (session.previous instanceof HTMLElement && session.previous.isConnected) session.previous.focus();
  });
  let queued = false;
  session.observer = new MutationObserver(() => {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => {
      queued = false;
      label(root);
    });
  });
  session.observer.observe(document.body, { childList: true, subtree: true });
  label(root);
}

export function update(root: HTMLElement, context: Context): void {
  const session = sessions.get(root);
  if (session) session.context = context;
}

export function unmount(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  sessions.delete(root);
  if (owner !== session) return;
  owner = null;
  clearTimeout(session.timer);
  session.observer?.disconnect();
  window.removeEventListener("keydown", session.onKey);
  window.removeEventListener("pyro-keyboard-help", session.onOpen);
  window.removeEventListener("storage", session.onStorage);
}
