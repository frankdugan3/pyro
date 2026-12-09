// The controller of Pyro.Components.Comments: the composer. The comments
// and the people are the caller's; this keeps what the user writes: the
// mentioned people, the comment that a post answers or that it edits, and
// the list of people that match the `@name` before the caret. Each shows
// and hides through `hidden`, through `js`, so a LiveView patch keeps it.
//
// A comment's `body_html` (the caller's sanitized HTML) goes into its
// `body_html` part. Typing `@` and a name sends `search` with the name, once
// for each new name; the list shows the people whose name contains it.
//
// Post (or Ctrl+Enter) sends `post` (or `edit`) with the trimmed body and
// the ids of the mentioned people whose `@Name` is still in it, then
// clears the composer. Up and Down move in the list of people; Enter or
// Tab picks one; Escape closes the list, else leaves a reply or an edit.
//
// With a file button (the caller handles `attach`), the files chosen in
// its file dialog, dropped on the composer or pasted into the text go out
// as `attach`. A post takes the ids of the caller's `ready` pending files;
// while one uploads, it waits and the `waiting` notice shows.
import type { Context } from "./comments.context";

interface Session {
  context: Context;
  /** The people picked, by id: their names. */
  mentions: Map<string, string>;
  /** The comment that the next post answers. */
  replyTo: { id: string; author: string } | null;
  /** The comment being edited. */
  editing: string | null;
  /** The last name sent with `search`. */
  searched: string | null;
}

const sessions = new WeakMap<HTMLElement, Session>();

const rootOf = (el: Element): HTMLElement | null => el.closest<HTMLElement>(".pyro-comments");

const sessionOf = (el: Element): [HTMLElement, Session] | null => {
  const root = rootOf(el);
  const s = root && sessions.get(root);
  return root && s ? [root, s] : null;
};

const part = <T extends HTMLElement = HTMLElement>(root: ParentNode, name: string): T | null =>
  root.querySelector<T>(`[data-part~="${name}"]`);

const people = (root: HTMLElement): HTMLElement[] =>
  Array.from(root.querySelectorAll<HTMLElement>("[data-person]"));

function hide(s: Session, el: Element | null, hidden: boolean): void {
  if (!el || el.hasAttribute("hidden") === hidden) return;
  if (hidden) s.context.js.setAttribute(el, "hidden", "");
  else s.context.js.removeAttribute(el, "hidden");
}

function sync(root: HTMLElement, s: Session): void {
  hide(s, part(root, "replying"), s.replyTo === null);
  const name = part(root, "replying-name");
  if (name) name.textContent = s.replyTo?.author ?? "";
  hide(s, part(root, "editing"), s.editing === null);
  hide(s, part(root, "leave"), s.replyTo === null && s.editing === null);
  hide(s, part(root, "send-post"), s.editing !== null);
  hide(s, part(root, "send-save"), s.editing === null);
  // An edit takes no files.
  hide(s, part(root, "files"), s.editing !== null);
  if (!uploading(s)) hide(s, part(root, "waiting"), true);
}

const uploading = (s: Session): boolean => s.context.props.pendingFiles.some((f) => f.status === "uploading");

// The HTML bodies: each `body_html` part gets its comment's `body_html`.
function fillHtml(root: HTMLElement, s: Session): void {
  const byId = new Map(s.context.props.comments.map((c) => [c.id, c.bodyHtml ?? ""]));
  for (const el of Array.from(root.querySelectorAll<HTMLElement>("[data-html]"))) {
    const html = byId.get(el.dataset.html ?? "") ?? "";
    if (el.innerHTML !== html) el.innerHTML = html;
  }
}

export function mount(root: HTMLElement, context: Context): void {
  sessions.set(root, { context, mentions: new Map(), replyTo: null, editing: null, searched: null });
  const s = sessions.get(root)!;
  sync(root, s);
  fillHtml(root, s);
}

export function update(root: HTMLElement, context: Context): void {
  const s = sessions.get(root);
  if (!s) return;
  s.context = context;
  if (s.editing !== null && !context.props.comments.some((c) => c.id === s.editing)) s.editing = null;
  sync(root, s);
  fillHtml(root, s);
  // The people of a search came: the list shows them.
  const input = part<HTMLTextAreaElement>(root, "input");
  if (input && root.ownerDocument.activeElement === input && query(input) !== null) showPeople(root, s, input);
}

export function unmount(root: HTMLElement): void {
  sessions.delete(root);
}

// The `@name` that ends right before the caret, or null. A name may have
// spaces ("@Ana Bre"): the people whose name contains it match.
function query(input: HTMLTextAreaElement): { at: number; text: string } | null {
  const before = input.value.slice(0, input.selectionStart ?? input.value.length);
  const match = /(^|\s)@([^\n@]{0,40})$/.exec(before);
  if (!match) return null;
  return { at: before.length - match[2].length - 1, text: match[2].toLowerCase() };
}

function showPeople(root: HTMLElement, s: Session, input: HTMLTextAreaElement): void {
  const q = query(input);
  const list = part(root, "people");
  let first = true;
  let any = false;
  for (const person of people(root)) {
    const name = (person.dataset.name ?? "").toLowerCase();
    const match = q !== null && name.includes(q.text);
    hide(s, person, !match);
    s.context.js.setAttribute(person, "aria-selected", match && first ? "true" : "false");
    if (match) {
      first = false;
      any = true;
    }
  }
  hide(s, list, !any);
}

function closePeople(root: HTMLElement, s: Session): void {
  hide(s, part(root, "people"), true);
}

export function typed(input: HTMLTextAreaElement, _event: Event, _context: Context): void {
  const found = sessionOf(input);
  if (!found) return;
  const [root, s] = found;
  const q = query(input);
  if (q !== null && q.text !== "" && q.text !== s.searched) {
    s.searched = q.text;
    s.context.emit("search", { query: input.value.slice(q.at + 1, q.at + 1 + q.text.length) });
  }
  showPeople(root, s, input);
}

function pickPerson(root: HTMLElement, s: Session, person: HTMLElement): void {
  const input = part<HTMLTextAreaElement>(root, "input");
  if (!input) return;
  const q = query(input);
  const name = person.dataset.name ?? "";
  const id = person.dataset.person ?? "";
  if (q) {
    const caret = input.selectionStart ?? input.value.length;
    const text = `@${name} `;
    input.value = input.value.slice(0, q.at) + text + input.value.slice(caret);
    const at = q.at + text.length;
    input.setSelectionRange(at, at);
  }
  s.mentions.set(id, name);
  closePeople(root, s);
  input.focus();
}

export function pick(person: HTMLElement, event: MouseEvent, _context: Context): void {
  const found = sessionOf(person);
  if (!found) return;
  // Before the textarea loses the focus.
  event.preventDefault();
  pickPerson(found[0], found[1], person);
}

const shown = (root: HTMLElement): HTMLElement[] => people(root).filter((p) => !p.hasAttribute("hidden"));

export function key(input: HTMLTextAreaElement, event: KeyboardEvent, _context: Context): void {
  const found = sessionOf(input);
  if (!found) return;
  const [root, s] = found;
  const list = part(root, "people");
  const open = list !== null && !list.hasAttribute("hidden");

  if (open && (event.key === "ArrowDown" || event.key === "ArrowUp")) {
    const items = shown(root);
    const at = items.findIndex((p) => p.getAttribute("aria-selected") === "true");
    const next = (at + (event.key === "ArrowDown" ? 1 : -1) + items.length) % items.length;
    items.forEach((p, i) => s.context.js.setAttribute(p, "aria-selected", i === next ? "true" : "false"));
    event.preventDefault();
  } else if (open && (event.key === "Enter" || event.key === "Tab")) {
    const person = shown(root).find((p) => p.getAttribute("aria-selected") === "true");
    if (person) {
      pickPerson(root, s, person);
      event.preventDefault();
    }
  } else if (event.key === "Escape") {
    if (open) closePeople(root, s);
    else leave(root, s, input);
    event.preventDefault();
  } else if (event.key === "Enter" && (event.ctrlKey || event.metaKey)) {
    submit(root, s);
    event.preventDefault();
  }
}

function leave(root: HTMLElement, s: Session, input: HTMLTextAreaElement | null): void {
  if (s.editing !== null && input) input.value = "";
  s.replyTo = null;
  s.editing = null;
  sync(root, s);
}

export function cancel(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  if (!found) return;
  leave(found[0], found[1], part<HTMLTextAreaElement>(found[0], "input"));
}

function submit(root: HTMLElement, s: Session): void {
  const input = part<HTMLTextAreaElement>(root, "input");
  if (!input) return;
  const body = input.value.trim();
  if (body === "") {
    input.focus();
    return;
  }
  const mentions = [...s.mentions].filter(([, name]) => body.includes(`@${name}`)).map(([id]) => id);
  if (s.editing !== null) {
    s.context.emit("edit", { id: s.editing, body, mentions });
  } else if (uploading(s)) {
    // The text keeps the focus (and, in LiveView, its value through a patch).
    hide(s, part(root, "waiting"), false);
    input.focus();
    return;
  } else {
    const files = s.context.props.pendingFiles.filter((f) => f.status === "ready").map((f) => f.id);
    s.context.emit("post", { body, mentions, reply_to: s.replyTo?.id ?? "", files });
  }
  input.value = "";
  s.mentions.clear();
  s.searched = null;
  s.replyTo = null;
  s.editing = null;
  closePeople(root, s);
  sync(root, s);
}

export function send(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  if (found) submit(found[0], found[1]);
}

const commentOf = (el: Element): HTMLElement | null => el.closest<HTMLElement>("[data-comment]");

export function reply(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  const comment = commentOf(button);
  if (!found || !comment) return;
  const [root, s] = found;
  s.editing = null;
  s.replyTo = { id: comment.dataset.comment ?? "", author: comment.dataset.author ?? "" };
  sync(root, s);
  part(root, "input")?.focus();
}

export function startEdit(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  const comment = commentOf(button);
  if (!found || !comment) return;
  const [root, s] = found;
  const id = comment.dataset.comment ?? "";
  const own = s.context.props.comments.find((c) => c.id === id);
  const input = part<HTMLTextAreaElement>(root, "input");
  if (!own || !input) return;
  s.replyTo = null;
  s.editing = id;
  input.value = own.body ?? "";
  // The people already mentioned stay mentioned while their names stay.
  for (const person of [...(own.mentioned ?? []), ...s.context.props.people]) {
    if (input.value.includes(`@${person.name}`)) s.mentions.set(person.id, person.name);
  }
  sync(root, s);
  input.focus();
}

// The files of the next post: the caller uploads them.
function attach(root: HTMLElement, s: Session, files: File[]): void {
  // Without a file button nobody takes them; an edit takes none.
  if (files.length === 0 || !part(root, "attach") || s.editing !== null) return;
  s.context.emit("attach", { files });
}

export function browse(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  if (found) part<HTMLInputElement>(found[0], "file-input")?.click();
}

export function chosen(input: HTMLInputElement, _event: Event, _context: Context): void {
  const found = sessionOf(input);
  if (!found) return;
  attach(found[0], found[1], Array.from(input.files ?? []));
  // The same file may be chosen again.
  input.value = "";
  part(found[0], "attach")?.focus();
}

export function pasted(input: HTMLTextAreaElement, event: ClipboardEvent, _context: Context): void {
  const found = sessionOf(input);
  const files = Array.from(event.clipboardData?.files ?? []);
  if (!found || files.length === 0 || !part(found[0], "attach")) return;
  event.preventDefault();
  attach(found[0], found[1], files);
}

const carriesFiles = (event: DragEvent): boolean => Array.from(event.dataTransfer?.types ?? []).includes("Files");

export function over(composer: HTMLElement, event: DragEvent, { js }: Context): void {
  if (!carriesFiles(event) || !part(composer, "attach")) return;
  event.preventDefault();
  if (!composer.hasAttribute("data-over")) js.setAttribute(composer, "data-over", "");
}

export function out(composer: HTMLElement, event: DragEvent, { js }: Context): void {
  if (event.relatedTarget instanceof Node && composer.contains(event.relatedTarget)) return;
  js.removeAttribute(composer, "data-over");
}

export function dropped(composer: HTMLElement, event: DragEvent, { js }: Context): void {
  js.removeAttribute(composer, "data-over");
  const found = sessionOf(composer);
  if (!found || !carriesFiles(event) || !part(composer, "attach")) return;
  event.preventDefault();
  attach(found[0], found[1], Array.from(event.dataTransfer?.files ?? []));
}

export function remove(button: HTMLElement, _event: MouseEvent, _context: Context): void {
  const found = sessionOf(button);
  const id = commentOf(button)?.dataset.comment;
  if (found && id) found[1].context.emit("delete", { id });
}
