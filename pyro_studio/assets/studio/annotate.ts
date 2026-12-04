/*! Built from assets/studio/annotate.ts by `mix assets.build`. Do not edit. */

// The annotate UI of a Studio preview page. preview-client.js installs it.
//
// Hold the annotate key (Alt by default; the Studio toolbar picks it) over the
// preview: the element under the pointer is outlined, also inside shadow roots.
// Click selects an element, drag selects a region, Escape cancels. On release the
// selection becomes a box with 8 handles that can be moved, resized or nudged
// with the arrow keys, and a popover asks for the comment. The picture of the
// final box is taken on Send. Numbered markers show the open annotations of this cell.
//
// Everything lives in one shadow root on a host outside #pyro-preview, so the
// preview CSS cannot reach it, snapshots never see it, and it hides while the
// image is grabbed.
//
// Messages with the Studio page (the parent):
//   in:  pyro:annotate-config { key }, pyro:annotate-keys { altKey, ..., key },
//        pyro:annotations { component, annotations }, pyro:annotate-capture-state { capture },
//        pyro:annotate-grabbed, pyro:annotate-sent
//   out: pyro:annotate-capture { id }, pyro:annotate-grab { id, rect } (on Send),
//        pyro:annotate-send { id, annotation },
//        pyro:annotate-cancel { id }, pyro:annotate-space { height }

import {
  HANDLES, STYLE_PROPS, boundPayload, center, clampRect, customProps, deepElementFromPoint, fracIn,
  hoverLabel, intersects, isClick, isShadowRoot, markerPosition, modifierMatches, moveRect, nearestHost,
  normalizeKey, nudgeRect, partOf, pathLabel, pathSteps, placePopover, rectFromPoints, resizeRect,
  resolveSteps, sameRect, shortPath, stylesOf, truncate,
} from "./annotate-core.js";
import type { Anchor, Modifiers, Point, Rect, Step } from "./annotate-core.js";

/** A message to or from the Studio page. */
export interface Message {
  type?: string;
  id?: string;
  [key: string]: unknown;
}

/** What the preview client passes in. */
export interface AnnotatorOptions {
  post: (message: Message) => void;
  prefix: string;
  preview: () => HTMLElement | null;
}

/** The annotator that the preview client drives. */
export interface Annotator {
  receive(msg: Message): void;
  suspend(): void;
}

/** One message of an annotation thread. */
interface ThreadMessage {
  role: string;
  text: string;
  status?: string;
}

/** An open annotation, as the Studio page sends it. */
interface Annotation {
  id: string;
  number: number;
  story: string | null;
  cell: string | null;
  status: string;
  question?: boolean;
  delivery?: string;
  comment?: string;
  thread?: ThreadMessage[];
  anchor?: Anchor | null;
  point?: Point | null;
}

interface Selection {
  kind: "element" | "region";
  rect: Rect;
  target: Element | null;
  point: Point;
}

interface ElementInfo {
  path: string;
  full_path: string;
  tag: string;
  id: string | undefined;
  part: string | undefined;
  host: { tag: string; props: Record<string, string> } | undefined;
  state: string | undefined;
  text: string | undefined;
  rect: Rect;
  styles: Record<string, string>;
  vars?: Record<string, string>;
}

interface Context {
  kind: Selection["kind"];
  rect: Rect;
  point: Point;
  anchor: (Anchor & { path: string; frac: Point; index: number }) | null;
  elements: ElementInfo[];
  nearby_text: string | null;
  selected_text: string | null;
  theme: string | null;
  modes: Record<string, string>;
  state: string | null;
  width: number;
  url: string;
}

type Mode = "idle" | "armed" | "drag" | "edit" | "view";

const STYLES = `
:host { all: initial; }
* { box-sizing: border-box; }
.glass { position: fixed; inset: 0; cursor: crosshair; pointer-events: auto; background: transparent; }
:host(.probing) * { pointer-events: none !important; }
.sel { position: fixed; pointer-events: auto; cursor: move; touch-action: none; border: 2px solid #c2410c; background: rgb(194 65 12 / .08); outline: none; }
.sel:focus-visible { box-shadow: 0 0 0 3px rgb(194 65 12 / .35); }
.handle { position: absolute; width: 10px; height: 10px; margin: -6px 0 0 -6px; background: #fff; border: 1.5px solid #c2410c; border-radius: 2px; }
.handle[data-handle=nw] { left: 0; top: 0; cursor: nwse-resize; }
.handle[data-handle=n] { left: 50%; top: 0; cursor: ns-resize; }
.handle[data-handle=ne] { left: 100%; top: 0; cursor: nesw-resize; }
.handle[data-handle=e] { left: 100%; top: 50%; cursor: ew-resize; }
.handle[data-handle=se] { left: 100%; top: 100%; cursor: nwse-resize; }
.handle[data-handle=s] { left: 50%; top: 100%; cursor: ns-resize; }
.handle[data-handle=sw] { left: 0; top: 100%; cursor: nesw-resize; }
.handle[data-handle=w] { left: 0; top: 50%; cursor: ew-resize; }
.outline { position: fixed; pointer-events: none; border: 2px solid #2563eb; background: rgb(37 99 235 / .08); border-radius: 2px; }
.outline.selected { border-color: #c2410c; background: rgb(194 65 12 / .08); }
.label { position: absolute; left: -2px; bottom: 100%; margin-bottom: 2px; white-space: nowrap; font: 11px/1.4 ui-monospace, monospace; color: #fff; background: #1d4ed8; padding: 0 5px; border-radius: 3px; }
.outline.below .label { bottom: auto; top: 100%; margin: 2px 0 0; }
.band { position: fixed; pointer-events: none; border: 1.5px dashed #c2410c; background: rgb(194 65 12 / .08); }
.markers { position: fixed; inset: 0; pointer-events: none; }
:host(.armed) .markers { display: none; }
.marker { position: absolute; transform: translate(-50%, -50%); pointer-events: auto; min-width: 20px; height: 20px; padding: 0 5px; border-radius: 10px; border: 2px solid #fff; font: 600 11px/16px system-ui, sans-serif; color: #fff; background: #d97706; cursor: pointer; box-shadow: 0 1px 4px rgb(0 0 0 / .35); }
.marker.acknowledged { background: #2563eb; }
.marker.queued { background: #6b7280; }
.marker.question { background: #dc2626; animation: pulse 1.2s ease-in-out infinite; }
.marker.lost { opacity: .6; border-style: dashed; }
@keyframes pulse { 50% { box-shadow: 0 0 0 5px rgb(220 38 38 / .35); } }
.card { position: fixed; width: 280px; max-width: calc(100vw - 8px); pointer-events: auto; font: 13px/1.4 system-ui, sans-serif; color: #1d1d1b; background: #fff; border: 1px solid #c8c8c0; border-radius: 6px; box-shadow: 0 4px 16px rgb(0 0 0 / .2); padding: 8px; color-scheme: light; }
/* Same rule as textarea in studio.css: grows with its content where field-sizing
   exists, else a 3-line box the user can resize. */
.card textarea { display: block; width: 100%; font: inherit; line-height: 1.4; padding: 4px 6px; border: 1px solid #c8c8c0; border-radius: 4px; field-sizing: content; min-block-size: 3lh; max-block-size: 20lh; overflow-y: auto; resize: vertical; }
.card .row { display: flex; gap: 6px; justify-content: flex-end; margin-top: 6px; align-items: center; }
.card .row .what { margin-right: auto; color: #6b6b66; font-size: 11px; font-family: ui-monospace, monospace; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.card button { font: inherit; padding: 2px 10px; border: 1px solid #c8c8c0; border-radius: 4px; background: #f6f6f4; color: inherit; cursor: pointer; }
.card button[type=submit] { background: #c2410c; border-color: #c2410c; color: #fff; }
.card button:disabled { opacity: .6; cursor: default; }
.hint { margin: 6px 0 0; font-size: 12px; color: #6b6b66; }
.hint.error { color: #b91c1c; }
.thread { margin: 6px 0 0; padding: 0; list-style: none; max-height: 220px; overflow: auto; }
.thread li { margin: 4px 0; white-space: pre-wrap; }
.thread .role { font-weight: 600; margin-right: 4px; }
.thread .question { color: #b91c1c; }
.head { display: flex; gap: 6px; align-items: baseline; font-size: 12px; color: #6b6b66; }
.head .close { margin-left: auto; padding: 0 6px; }
.comment { margin: 4px 0 0; white-space: pre-wrap; }
.toast { position: fixed; right: 6px; bottom: 6px; pointer-events: none; font: 12px/1.4 system-ui, sans-serif; color: #fff; background: #1d1d1b; padding: 3px 8px; border-radius: 4px; }
[hidden] { display: none !important; }
`

const MAX_ELEMENTS = 12;
const MAX_NODES = 3000;

const uid = (): string => `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
const nextFrame = (): Promise<void> => new Promise((resolve) => {
  let done = false;
  const finish = () => { if (!done) { done = true; resolve(); } };
  requestAnimationFrame(finish);
  setTimeout(finish, 120);
});

const rectOf = (el: Element): Rect => {
  const r = el.getBoundingClientRect();
  return { x: r.x, y: r.y, width: r.width, height: r.height };
};

const el = <K extends keyof HTMLElementTagNameMap>(
  tag: K,
  attrs: Record<string, string> = {},
  text: string | null = null,
): HTMLElementTagNameMap[K] => {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  if (text != null) node.textContent = text;
  return node;
};

// The design modes the preview forces (`data-pyro-modes` on <html>, set by
// the preview page), such as { density: "compact" }; empty for the defaults.
function forcedModes(): Record<string, string> {
  try {
    const modes: unknown = JSON.parse(document.documentElement.getAttribute("data-pyro-modes") || "{}");
    return modes && typeof modes === "object" ? (modes as Record<string, string>) : {};
  } catch {
    return {};
  }
}

export function installAnnotator({ post, prefix, preview }: AnnotatorOptions): Annotator {
  const root = document.documentElement;
  const host = document.createElement("div");
  host.setAttribute("data-pyro-studio-annotate", "");
  host.style.cssText = "all: initial; position: fixed; inset: 0; z-index: 2147483647; pointer-events: none;";
  // A manual popover, so the overlay can enter the top layer: open dialogs and
  // popovers of the component are there, above any z-index. raise() puts it
  // above the ones that opened since.
  host.popover = "manual";
  const shadow = host.attachShadow({ mode: "open" });
  const style = document.createElement("style");
  style.textContent = STYLES;
  const glass = el("div", { class: "glass", hidden: "" });
  const outline = el("div", { class: "outline", hidden: "" });
  const label = el("span", { class: "label" });
  outline.append(label);
  const band = el("div", { class: "band", hidden: "" });
  const markers = el("div", { class: "markers" });
  const card = el("div", { class: "card", hidden: "" });
  const toast = el("div", { class: "toast", hidden: "" });
  const selBox = el("div", { class: "sel", hidden: "", tabindex: "-1", "aria-label": "Selection" });
  for (const handle of HANDLES) selBox.append(el("span", { class: "handle", "data-handle": handle }));
  shadow.append(style, markers, glass, outline, band, selBox, card, toast);

  const raise = (): void => {
    if (!host.isConnected || typeof host.showPopover !== "function") return;
    try {
      if (host.matches(":popover-open")) host.hidePopover();
      host.showPopover();
    } catch {
      // A browser without popovers keeps the z-index.
    }
  };
  // A modal dialog makes everything outside it inert, the overlay too. While
  // one is open, the overlay lives inside the topmost one (the last open
  // modal in document order, through shadow roots), else in <body>.
  const topModal = (scope: ParentNode = document): Element | null => {
    let found: Element | null = null;
    for (const el of scope.querySelectorAll("*")) {
      if (el !== host && el.tagName === "DIALOG" && el.matches(":modal")) found = el;
      if (el.shadowRoot) found = topModal(el.shadowRoot) || found;
    }
    return found;
  };
  const place = (): void => {
    if (host.hasAttribute("data-suspended") || !document.body) return;
    const parent = topModal() || document.body;
    if (host.parentNode !== parent) {
      parent.append(host);
      raise();
    } else if (!host.matches(":popover-open")) {
      raise();
    }
  };
  const mount = () => place();
  if (document.body) mount();
  else document.addEventListener("DOMContentLoaded", mount, { once: true });

  const me = {
    component: root.getAttribute("data-pyro-component"),
    story: root.getAttribute("data-pyro-story"),
    cell: root.getAttribute("data-pyro-cell"),
  };

  let key = normalizeKey(null);
  let mode: Mode = "idle";
  let pointer: Point | null = null;
  let inside = false;
  let start: Point | null = null;
  let selectedText: string | null = null;
  let suspended = false;
  let annotations: Annotation[] = [];
  let viewing: string | null = null;
  let probeQueued = false;
  const waiting = new Map<string, (msg: Message) => void>();

  // Messages ------------------------------------------------------------------

  function ask(type: string, data: Message, replyType: string, ms: number): Promise<Message> {
    const id = data.id;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        waiting.delete(replyType + id);
        reject(new Error(`Studio did not answer (${replyType})`));
      }, ms);
      waiting.set(replyType + id, (msg) => {
        clearTimeout(timer);
        resolve(msg);
      });
      post({ type, ...data });
    });
  }

  function receive(msg: Message): void {
    if (msg.type === "pyro:annotate-config") {
      key = normalizeKey(msg.key);
    } else if (msg.type === "pyro:annotate-keys") {
      if (msg.key === "Escape") cancel();
      else setHeld(modifierMatches(key, msg as Modifiers));
    } else if (msg.type === "pyro:annotations") {
      annotations = msg.component === me.component
        ? ((msg.annotations as Annotation[] | undefined) || []).filter((a) => a.story === me.story && a.cell === me.cell)
        : [];
      renderMarkers();
      if (viewing) {
        const a = annotations.find((x) => x.id === viewing);
        if (a) showThread(a);
        else closeCard();
      }
    } else if (waiting.has(msg.type! + msg.id)) {
      const done = waiting.get(msg.type! + msg.id)!;
      waiting.delete(msg.type! + msg.id);
      done(msg);
    }
  }

  // Arming --------------------------------------------------------------------

  function setHeld(held: boolean): void {
    if (suspended) return;
    if (held && mode === "idle") arm();
    else if (held && mode === "view") { closeCard(); arm(); }
    else if (!held && mode === "armed") disarm();
  }

  function arm(): void {
    mode = "armed";
    const sel = window.getSelection && String(window.getSelection() || "").trim();
    selectedText = sel ? truncate(sel, 1000) : null;
    host.classList.add("armed");
    place();
    raise();
    glass.hidden = false;
    probeSoon();
  }

  function disarm(): void {
    mode = "idle";
    start = null;
    host.classList.remove("armed");
    glass.hidden = true;
    outline.hidden = true;
    band.hidden = true;
  }

  function cancel(): void {
    if (mode === "armed" || mode === "drag") disarm();
    else if (mode === "edit") cancelEdit();
    else if (mode === "view") closeCard();
  }

  const isOverlay = (node: Element): boolean => node === host;

  function inPreview(node: Node): boolean {
    const main = preview();
    for (let n: Node | null = node, i = 0; n && i < 64; i++) {
      if (n === main) return true;
      n = n.parentNode && isShadowRoot(n.parentNode) ? n.parentNode.host : n.parentNode;
    }
    return false;
  }

  function hit(x: number, y: number): Element | null {
    // Every overlay element (glass, selection box, popover) lets the probe through.
    host.classList.add("probing");
    try {
      const found = deepElementFromPoint(document, x, y, isOverlay);
      return found && found !== preview() && inPreview(found) ? found : null;
    } finally {
      host.classList.remove("probing");
    }
  }

  function probeSoon(): void {
    if (probeQueued) return;
    probeQueued = true;
    requestAnimationFrame(() => {
      probeQueued = false;
      if (mode !== "armed" || !pointer || !inside) {
        if (mode === "armed") outline.hidden = true;
        return;
      }
      const target = hit(pointer.x, pointer.y);
      if (target) showOutline(rectOf(target), hoverLabel(target, nearestHost(target, prefix)), false);
      else outline.hidden = true;
    });
  }

  function showOutline(r: Rect, text: string, selected: boolean): void {
    outline.hidden = false;
    outline.classList.toggle("selected", selected);
    outline.classList.toggle("below", r.y < 18);
    Object.assign(outline.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.width}px`, height: `${r.height}px` });
    label.textContent = text;
    label.hidden = !text;
  }

  const mods = (e: Modifiers): Modifiers => ({ altKey: e.altKey, shiftKey: e.shiftKey, metaKey: e.metaKey, ctrlKey: e.ctrlKey });

  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      if (mode !== "idle") cancel();
      return;
    }
    if (mode === "edit") {
      nudge(e);
      return;
    }
    setHeld(modifierMatches(key, mods(e)));
  }, true);

  window.addEventListener("keyup", (e) => {
    if (e.key === "Alt" && key !== "meta" && mode !== "edit") e.preventDefault();
    if (mode === "edit") return;
    setHeld(modifierMatches(key, mods(e)));
  }, true);

  window.addEventListener("blur", () => {
    if (mode === "armed") disarm();
  });

  document.addEventListener("pointermove", (e) => {
    pointer = { x: e.clientX, y: e.clientY };
    inside = true;
    if (mode === "idle" || mode === "armed") setHeld(modifierMatches(key, mods(e)));
    if (mode === "armed") probeSoon();
  }, true);

  window.addEventListener("mouseout", (e) => {
    if (!e.relatedTarget) {
      inside = false;
      if (mode === "armed") outline.hidden = true;
    }
  });

  // Gestures --------------------------------------------------------------------

  glass.addEventListener("pointerdown", (e) => {
    if (mode !== "armed" || e.button !== 0) return;
    e.preventDefault();
    e.stopPropagation();
    glass.setPointerCapture(e.pointerId);
    start = { x: e.clientX, y: e.clientY };
    mode = "drag";
  });

  glass.addEventListener("pointermove", (e) => {
    if (mode !== "drag" || !start) return;
    const now = { x: e.clientX, y: e.clientY };
    if (isClick(start, now)) {
      band.hidden = true;
      return;
    }
    outline.hidden = true;
    const r = rectFromPoints(start, now);
    band.hidden = false;
    Object.assign(band.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.width}px`, height: `${r.height}px` });
  });

  glass.addEventListener("pointerup", (e) => {
    if (mode !== "drag" || !start) return;
    e.preventDefault();
    // The glass hides now; the click that follows must not reach the component below.
    swallowClicksUntil = performance.now() + 400;
    const end = { x: e.clientX, y: e.clientY };
    const from = start;
    start = null;
    band.hidden = true;

    let selection: Selection;
    if (isClick(from, end)) {
      const target = hit(end.x, end.y);
      if (!target) return disarm();
      selection = { kind: "element", rect: rectOf(target), target, point: end };
    } else {
      const rect = rectFromPoints(from, end);
      const mid = center(rect);
      selection = { kind: "region", rect, target: hit(mid.x, mid.y), point: mid };
    }
    begin(selection);
  });

  glass.addEventListener("click", (e) => {
    e.preventDefault();
    e.stopPropagation();
  });
  glass.addEventListener("contextmenu", (e) => e.preventDefault());

  let swallowClicksUntil = 0;
  for (const type of ["click", "auxclick", "dblclick"]) {
    window.addEventListener(type, (e) => {
      if (performance.now() < swallowClicksUntil && !e.composedPath().includes(card)) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
    }, true);
  }

  // The selection, its adjustment and the popover ----------------------------------
  //
  // After the gesture the selection is a box with 8 handles. Drag the box to move
  // it, a handle to resize it, or use the arrow keys (Shift: 10 px) while focus is
  // not in the textarea. A changed box becomes a region, and its element context
  // is collected again from the final rectangle (debounced). The picture is taken
  // on Send, of the final rectangle, with the annotate UI hidden.

  const viewportBounds = (): Rect => ({ x: 0, y: 0, width: innerWidth, height: innerHeight });
  let current: { id: string; rect: Rect; context: Context } | null = null;
  let recomputeTimer: ReturnType<typeof setTimeout> | undefined = undefined;
  let editorTextarea: HTMLTextAreaElement | null = null;
  let sending = false;
  let dragging: { handle: string | null; x: number; y: number; rect: Rect } | null = null;

  function begin(selection: Selection): void {
    mode = "edit";
    host.classList.remove("armed");
    glass.hidden = true;
    outline.hidden = true;
    current = {
      id: uid(),
      rect: clampRect(selection.rect, viewportBounds()),
      context: collect(selection),
    };
    showSelection();
    openEditor();
  }

  function showSelection(): void {
    const r = current!.rect;
    selBox.hidden = false;
    Object.assign(selBox.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.width}px`, height: `${r.height}px` });
  }

  function adjust(rect: Rect): void {
    if (!current || sending || sameRect(rect, current.rect)) return;
    current.rect = rect;
    showSelection();
    placeCard(rect);
    clearTimeout(recomputeTimer);
    recomputeTimer = setTimeout(recompute, 200);
  }

  function recompute(): void {
    recomputeTimer = undefined;
    if (!current) return;
    const mid = center(current.rect);
    current.context = collect({ kind: "region", rect: current.rect, target: hit(mid.x, mid.y), point: mid });
    const what = card.querySelector(".what");
    if (what) what.textContent = whatLabel(current.context);
  }

  const whatLabel = (context: Context): string => (context.elements[0] ? context.elements[0].path : context.kind);

  selBox.addEventListener("pointerdown", (e) => {
    if (mode !== "edit" || sending || e.button !== 0) return;
    e.preventDefault();
    e.stopPropagation();
    selBox.focus({ preventScroll: true });
    selBox.setPointerCapture(e.pointerId);
    const target = e.target as HTMLElement | null;
    const handle = target && target.dataset ? target.dataset.handle || null : null;
    dragging = { handle, x: e.clientX, y: e.clientY, rect: current!.rect };
  });

  selBox.addEventListener("pointermove", (e) => {
    if (!dragging || !current) return;
    const dx = e.clientX - dragging.x, dy = e.clientY - dragging.y;
    const bounds = viewportBounds();
    adjust(dragging.handle
      ? resizeRect(dragging.rect, dragging.handle, dx, dy, bounds)
      : moveRect(dragging.rect, dx, dy, bounds));
  });

  for (const type of ["pointerup", "pointercancel"]) selBox.addEventListener(type, () => (dragging = null));

  // Arrow keys nudge the box while the popover is open and the textarea has no focus.
  function nudge(e: KeyboardEvent): boolean {
    if (!current || sending || shadow.activeElement === editorTextarea) return false;
    const rect = nudgeRect(current.rect, e.key, e.shiftKey, viewportBounds());
    if (!rect) return false;
    e.preventDefault();
    adjust(rect);
    return true;
  }

  function setPictureHint(hintEl: HTMLElement, capture: unknown): void {
    hintEl.className = "hint";
    hintEl.textContent = capture === "on"
      ? "A picture of the selection is attached when you send."
      : "Enable capture to attach a picture.";
  }

  function openEditor(): void {
    const id = current!.id;
    card.replaceChildren();
    const form = el("form");
    const textarea = el("textarea", { rows: "3", placeholder: "What do you want changed here?", "aria-label": "Comment" });
    editorTextarea = textarea;
    const hintEl = el("p", { class: "hint" }, "");
    const help = el("p", { class: "hint" }, "Drag the box or its handles to adjust it. Arrow keys move it (Shift: 10 px).");
    const send = el("button", { type: "submit" }, "Send");
    const cancelBtn = el("button", { type: "button" }, "Cancel");
    const what = el("span", { class: "what" }, whatLabel(current!.context));
    const row = el("div", { class: "row" });
    row.append(what, cancelBtn, send);
    form.append(textarea, hintEl, help, row);
    card.append(form);
    card.dataset.id = id;
    placeCard(current!.rect);

    // Whether a picture will be attached: the Studio page knows the capture state.
    ask("pyro:annotate-capture", { id }, "pyro:annotate-capture-state", 3000).then(
      (msg) => {
        if (card.dataset.id === id && !sending) setPictureHint(hintEl, msg.capture);
      },
      () => {}
    );

    textarea.addEventListener("keydown", (e) => {
      e.stopPropagation();
      if (e.key === "Enter" && !e.shiftKey && !e.isComposing) {
        e.preventDefault();
        form.requestSubmit();
      } else if (e.key === "Escape") {
        e.preventDefault();
        cancelEdit();
      }
    });
    cancelBtn.addEventListener("click", () => cancelEdit());

    form.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (sending || !current) return;
      const comment = textarea.value.trim();
      if (!comment) return textarea.focus();
      sending = true;
      send.disabled = true;
      textarea.disabled = true;
      hintEl.className = "hint";
      hintEl.textContent = "Sending…";
      if (recomputeTimer) {
        clearTimeout(recomputeTimer);
        recompute();
      }
      const rect = current.rect;

      // The picture: hide the annotate UI, wait for a fresh frame, grab, restore.
      let grabbed: Message;
      host.style.visibility = "hidden";
      try {
        await nextFrame();
        await nextFrame();
        grabbed = await ask("pyro:annotate-grab", { id, rect }, "pyro:annotate-grabbed", 15000);
      } catch (error) {
        grabbed = { capture: "on", image: false, error: (error as Error).message };
      } finally {
        host.style.visibility = "";
      }

      try {
        const annotation = boundPayload({ ...current!.context, rect, comment });
        const reply = await ask("pyro:annotate-send", { id, annotation }, "pyro:annotate-sent", 20000);
        if (!reply.ok) throw new Error((reply.error as string) || "not saved");
        finishEdit();
        const picture = grabbed.capture === "on" && !grabbed.image ? ` No picture: ${grabbed.error || "the grab failed"}.` : "";
        flash((reply.delivery === "queued"
          ? `Saved #${reply.number}. Queued until a Claude session listens.`
          : `Sent #${reply.number} to Claude.`) + picture);
      } catch (error) {
        sending = false;
        send.disabled = false;
        textarea.disabled = false;
        hintEl.className = "hint error";
        hintEl.textContent = `Not sent: ${(error as Error).message}`;
      }
    });

    textarea.focus();
  }

  function finishEdit(): void {
    clearTimeout(recomputeTimer);
    recomputeTimer = undefined;
    current = null;
    editorTextarea = null;
    sending = false;
    dragging = null;
    selBox.hidden = true;
    closeCard();
    mode = "idle";
    outline.hidden = true;
  }

  function cancelEdit(): void {
    if (sending) return;
    const id = card.dataset.id;
    if (id) post({ type: "pyro:annotate-cancel", id });
    finishEdit();
  }

  // The card changes height after it opens: the capture hint arrives later,
  // and the textarea grows with its text. So the card is placed again, and
  // asks for room again, on every size change while it is open.
  let cardAnchor: Rect | null = null;
  const cardResize = typeof ResizeObserver === "function"
    ? new ResizeObserver(() => { if (!card.hidden && cardAnchor) placeCard(cardAnchor); })
    : null;
  if (cardResize) cardResize.observe(card);

  function placeCard(anchorRect: Rect): void {
    cardAnchor = anchorRect;
    card.hidden = false;
    const size = { width: card.offsetWidth || 280, height: card.offsetHeight || 140 };
    const spot = placePopover(anchorRect, size, { width: innerWidth, height: innerHeight });
    Object.assign(card.style, { left: `${spot.x}px`, top: `${spot.y}px` });
    // Always ask for the full height while the card is open. Studio takes the
    // larger of this and the content height, so the frame never shrinks under it.
    post({ type: "pyro:annotate-space", height: spot.needHeight });
  }

  function closeCard(): void {
    if (card.hidden) return;
    card.hidden = true;
    cardAnchor = null;
    card.replaceChildren();
    delete card.dataset.id;
    viewing = null;
    if (mode === "view") mode = "idle";
    post({ type: "pyro:annotate-space", height: 0 });
  }

  let toastTimer: ReturnType<typeof setTimeout> | undefined = undefined;
  function flash(text: string): void {
    toast.textContent = text;
    toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => (toast.hidden = true), 3000);
  }

  // Context ---------------------------------------------------------------------------

  const isPreviewRoot = (node: Element): boolean => node === preview() || node === document.body || node === root;

  function* deepElements(start: Element): Generator<Element> {
    const stack = [start];
    let count = 0;
    while (stack.length && count < MAX_NODES) {
      const node = stack.pop()!;
      count++;
      yield node;
      const kids = [...(node.children || [])];
      if (node.shadowRoot) kids.push(...node.shadowRoot.children);
      for (let i = kids.length - 1; i >= 0; i--) stack.push(kids[i]!);
    }
  }

  const isPyroNode = (node: Element): boolean => node.localName.startsWith(prefix) || !!partOf(node);

  function describe(target: Element, rootStyle: CSSStyleDeclaration): ElementInfo {
    const steps = pathSteps(target, isPreviewRoot);
    const h = nearestHost(target, prefix);
    const cs = getComputedStyle(target);
    const props: Record<string, string> = {};
    if (h) for (const a of h.attributes) if (!["style", "data-pyro-force"].includes(a.name)) props[a.name] = a.value;
    const info: ElementInfo = {
      path: shortPath(steps),
      full_path: pathLabel(steps),
      tag: target.localName,
      id: target.id || undefined,
      part: partOf(target) || undefined,
      host: h ? { tag: h.localName, props } : undefined,
      state: h && h.getAttribute("data-state") ? h.getAttribute("data-state")! : undefined,
      text: truncate(target.textContent || "", 120) || undefined,
      rect: rectOf(target),
      styles: stylesOf(cs, STYLE_PROPS),
    };
    const vars = customProps(cs, rootStyle);
    if (Object.keys(vars).length) info.vars = vars;
    return info;
  }

  function collect(selection: Selection): Context {
    const main = preview();
    const rootStyle = getComputedStyle(root);
    const targets = selection.target ? [selection.target] : [];

    if (selection.kind === "region" && main) {
      for (const node of deepElements(main)) {
        if (targets.length >= MAX_ELEMENTS) break;
        if (node === main || targets.includes(node) || !isPyroNode(node)) continue;
        if (intersects(rectOf(node), selection.rect)) targets.push(node);
      }
    }

    let anchor: Context["anchor"] = null;
    if (selection.target && main) {
      const steps: Step[] = pathSteps(selection.target, isPreviewRoot);
      anchor = {
        steps,
        path: shortPath(steps),
        frac: fracIn(rectOf(selection.target), selection.point),
        index: Math.max(0, resolveSteps(main, steps).indexOf(selection.target)),
      };
    }

    const near = selection.target ? nearestHost(selection.target, prefix) || main : main;

    return {
      kind: selection.kind,
      rect: selection.rect,
      point: selection.point,
      anchor,
      elements: targets.map((t) => describe(t, rootStyle)),
      nearby_text: near ? truncate(near.textContent || "", 300) : null,
      selected_text: selectedText,
      theme: root.getAttribute("data-pyro-theme"),
      modes: forcedModes(),
      state: root.getAttribute("data-pyro-state"),
      width: innerWidth,
      url: location.href,
    };
  }

  // Markers ---------------------------------------------------------------------------

  function renderMarkers(): void {
    markers.replaceChildren();
    for (const a of annotations) {
      const classes = ["marker", a.status];
      if (a.question) classes.push("question");
      if (a.delivery === "queued") classes.push("queued");
      const button = el("button", { type: "button", class: classes.join(" "), title: a.comment || "" }, String(a.number));
      button.dataset.id = a.id;
      button.addEventListener("click", (e) => {
        e.stopPropagation();
        if (viewing === a.id) return closeCard();
        const current = annotations.find((x) => x.id === a.id);
        if (current) showThread(current, button);
      });
      markers.append(button);
    }
    placeMarkers();
  }

  function placeMarkers(): void {
    const main = preview();
    if (!main) return;
    for (const button of markers.children as HTMLCollectionOf<HTMLElement>) {
      const a = annotations.find((x) => x.id === button.dataset.id);
      const spot = a && markerPosition(main, a, rectOf);
      button.hidden = !spot;
      if (!spot) continue;
      button.classList.toggle("lost", !spot.located);
      Object.assign(button.style, { left: `${spot.x}px`, top: `${spot.y}px` });
    }
  }

  function showThread(a: Annotation, button: HTMLElement | null = null): void {
    if (mode !== "idle" && mode !== "view") return;
    mode = "view";
    viewing = a.id;
    card.replaceChildren();
    const head = el("div", { class: "head" });
    const close = el("button", { type: "button", class: "close", "aria-label": "Close" }, "×");
    close.addEventListener("click", () => closeCard());
    head.append(el("strong", {}, `#${a.number}`), el("span", {}, a.delivery === "queued" ? "queued" : a.status), close);
    const list = el("ul", { class: "thread" });
    for (const m of a.thread || []) {
      if (m.role === "developer" && m.text === "Reopened.") continue;
      const item = el("li", m.status === "question" ? { class: "question" } : {});
      item.append(el("span", { class: "role" }, m.role === "claude" ? "Claude" : m.role), document.createTextNode(m.text));
      list.append(item);
    }
    if (!list.children.length) list.append(el("li", { class: "hint" }, a.delivery === "queued" ? "Waiting for a Claude session." : "No reply yet."));
    card.append(head, el("p", { class: "comment" }, a.comment || ""), list);
    const b = button || markers.querySelector(`[data-id="${CSS_escape(a.id)}"]`);
    const r = b ? rectOf(b) : { x: 8, y: 8, width: 0, height: 0 };
    placeCard(r);
  }

  const CSS_escape = (s: string): string => (window.CSS && window.CSS.escape ? window.CSS.escape(s) : s);

  document.addEventListener("pointerdown", (e) => {
    if (mode === "view" && !e.composedPath().includes(host)) closeCard();
  }, true);

  window.addEventListener("resize", placeMarkers);
  window.addEventListener("scroll", placeMarkers, true);
  setInterval(() => {
    // A dialog that opened or closed, or a re-render that dropped the overlay.
    if (mode === "idle" || mode === "view") place();
    if (annotations.length) placeMarkers();
  }, 500);

  return {
    receive,
    // The capture stage loads disposable previews: no annotate UI there.
    suspend() {
      suspended = true;
      host.setAttribute("data-suspended", "");
      disarm();
      closeCard();
      host.remove();
    },
  };
}
