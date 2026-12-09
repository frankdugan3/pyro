/*! Built from assets/studio/app.ts by `mix assets.build`. Do not edit. */

// Pyro Studio UI client. Uses only the Phoenix and LiveView browser builds.
// Loaded as a module after the deferred Phoenix and LiveView scripts.
//
// The hooks are `Hooks.Name = { ... };` blocks; test/js/hooks.test.mjs reads
// them from the built app.js, so keep that shape.

import { annotationCrop, looksLikeViewport, outputSize, pickCropMethod, sourceRect, toPageRect } from "./capture-math.js";
import type { CropMethod, Rect, Size, SourceRect } from "./capture-math.js";
import { modifierMatches, normalizeKey } from "./annotate-core.js";
import type { Message } from "./annotate.js";
import { questionStep } from "./plan-nav.js";

const THEME_KEY = "pyro-studio:theme";
const ANNOTATE_KEY = "pyro-studio:annotate-key";
const THEME_MODES = ["system", "light", "dark"];

/** A hook object: lifecycle callbacks, plus methods that use `this` as `T`. */
type Hook<T = object, E extends HTMLElement = HTMLElement> = StudioHookCallbacks & ThisType<StudioViewHook<E> & T>;

// UI theme ------------------------------------------------------------------

function storedMode(): string {
  try {
    const mode = localStorage.getItem(THEME_KEY);
    return THEME_MODES.includes(mode!) ? mode! : "system";
  } catch {
    return "system";
  }
}

function applyMode(mode: string): void {
  if (!THEME_MODES.includes(mode)) mode = "system";
  document.documentElement.setAttribute("data-studio-theme", mode);
  try {
    localStorage.setItem(THEME_KEY, mode);
  } catch {
    // Private mode: the choice lasts for this page only.
  }
}

window.addEventListener("phx:studio:ui-theme", (event) => applyMode((event as CustomEvent<{ mode: string }>).detail.mode));

// Confirmations ---------------------------------------------------------------

// A click on an element with `data-confirm` asks first; a refusal stops the
// click before LiveView sees it (its listeners come later, at connect). This
// is what phoenix_html's JS does, which Studio does not load.
window.addEventListener(
  "click",
  (event) => {
    const el = (event.target as Element | null)?.closest?.("[data-confirm]");
    if (el && !window.confirm(el.getAttribute("data-confirm")!)) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  },
  true
);

// Helpers ---------------------------------------------------------------------

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));
const frame = (): Promise<void> => new Promise((resolve) => requestAnimationFrame(() => resolve()));

const withTimeout = <T>(promise: Promise<T>, ms: number, message: string): Promise<T> =>
  Promise.race([promise, sleep(ms).then(() => Promise.reject(new Error(message)))]);

/** A captured frame: an ImageBitmap from ImageCapture, or the capture video. */
type CaptureImage = ImageBitmap | HTMLVideoElement;

// Crops `source` (video-frame pixels) out of a frame into a PNG blob of size `out`.
async function encodeCrop(image: CaptureImage, source: SourceRect, out: Size): Promise<Blob> {
  const canvas = document.createElement("canvas");
  canvas.width = out.width;
  canvas.height = out.height;
  const ctx = canvas.getContext("2d")!;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(image, source.sx, source.sy, source.sw, source.sh, 0, 0, out.width, out.height);
  if ("close" in image && typeof image.close === "function") image.close();
  return new Promise((resolve, reject) =>
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("PNG encoding failed"))), "image/png")
  );
}

// Resolves with the first message from `win` that matches `test`.
function messageFrom(win: Window | null, test: (data: Message) => boolean, ms: number, message: string): Promise<Message> {
  let listener: (event: MessageEvent) => void;
  const promise = new Promise<Message>((resolve) => {
    listener = (event) => {
      if (event.source === win && event.origin === location.origin && event.data && test(event.data)) {
        resolve(event.data);
      }
    };
    window.addEventListener("message", listener);
  });
  return withTimeout(promise, ms, message).finally(() => window.removeEventListener("message", listener));
}

const csrfToken = (): string => document.querySelector("meta[name='csrf-token']")!.getAttribute("content")!;

const errorMessage = (error: unknown): string => (error as Error | null)?.message || String(error);

// Annotations -------------------------------------------------------------------
//
// The previews draw the annotate UI themselves (preview-client.js). This page
// tells them the annotate key, forwards modifier keys (an iframe without focus
// sees no key events), pushes the open annotations, takes the image of a
// selection with the shared tab track and posts each annotation to the server.

let annotateKey = (() => {
  try {
    return normalizeKey(localStorage.getItem(ANNOTATE_KEY));
  } catch {
    return normalizeKey(null);
  }
})();

let latestAnnotations: Record<string, unknown> = { component: null, annotations: [] };
const previewFrames = new Set<PreviewFrameHook>();
const pendingImages = new Map<string, Blob>();
let captureAgent: CaptureAgentHook | null = null;

const broadcastToFrames = (message: Message): void => {
  for (const hook of previewFrames) hook.postToFrame(message);
};

window.addEventListener("phx:studio:annotations", (event) => {
  latestAnnotations = (event as CustomEvent<Record<string, unknown>>).detail;
  broadcastToFrames({ type: "pyro:annotations", ...latestAnnotations });
});

const FORWARDED_KEYS = ["Alt", "AltGraph", "Shift", "Meta", "OS", "Control", "Escape"];

function forwardKeys(event: KeyboardEvent): void {
  if (!FORWARDED_KEYS.includes(event.key)) return;
  // Firefox opens the menu bar when Alt is released alone.
  if (event.type === "keyup" && event.key === "Alt" && annotateKey !== "meta") event.preventDefault();
  broadcastToFrames({
    type: "pyro:annotate-keys",
    key: event.type === "keydown" ? event.key : null,
    altKey: event.altKey,
    shiftKey: event.shiftKey,
    metaKey: event.metaKey,
    ctrlKey: event.ctrlKey,
    held: modifierMatches(annotateKey, event)
  });
}

window.addEventListener("keydown", forwardKeys, true);
window.addEventListener("keyup", forwardKeys, true);

// Hooks -------------------------------------------------------------------------

/** The state and methods of a PreviewFrame hook. */
interface PreviewFrame {
  height: number | null;
  space: number;
  onMessage: (event: MessageEvent) => void;
  applyHeight(): void;
  postToFrame(message: Message): void;
  grabForFrame(data: Message): Promise<void>;
  sendAnnotation(data: Message): Promise<void>;
}

type PreviewFrameHook = StudioViewHook<HTMLIFrameElement> & PreviewFrame;

/** A capture request from the LiveView. */
interface CaptureRequest {
  id: string;
  kind: string;
  component: string;
  story: string;
  cell: string;
  src: string;
  width?: number;
  parts?: unknown;
  properties?: unknown;
  theme?: string;
  state?: string;
  part?: string;
  crop?: string;
  padding?: number;
  scale?: string;
  // a11y: the URL of axe-core on the Studio server.
  script?: string;
  token: string;
  upload: string;
}

interface CaptureFeatures {
  getDisplayMedia: boolean;
  restrictionTarget: boolean;
  cropTarget: boolean;
  imageCapture: boolean;
  videoFrameCallback: boolean;
}

/** The state and methods of the CaptureAgent hook. */
interface CaptureAgent {
  stage: HTMLElement;
  panel: HTMLElement;
  viewport: HTMLElement;
  tick: HTMLElement;
  label: HTMLElement;
  track: MediaStreamTrack | null;
  video: HTMLVideoElement | null;
  method: CropMethod | null;
  busy: number;
  queue: Promise<unknown>;
  features: CaptureFeatures;
  status: string;
  report(status: string, extra?: Record<string, unknown>): void;
  showStage(): void;
  enable(): Promise<void>;
  applyCrop(track: MediaStreamTrack): Promise<CropMethod>;
  stop(status: string | null): void;
  run(request: CaptureRequest): Promise<void>;
  loadCell(request: CaptureRequest): Promise<HTMLIFrameElement>;
  ask(iframe: HTMLIFrameElement, message: Message, replyType: string, ms?: number): Promise<Message>;
  screenshot(request: CaptureRequest, iframe: HTMLIFrameElement): Promise<{ blob: Blob; meta: Record<string, unknown> }>;
  annotationImage(iframe: HTMLIFrameElement, rect: Rect): Promise<Blob>;
  grabAnnotation(iframe: HTMLIFrameElement, rect: Rect): Promise<Blob>;
  freshFrame(): Promise<CaptureImage>;
  sendResult(request: CaptureRequest, body: BodyInit, type: string, meta?: Record<string, unknown> | null): Promise<void>;
}

type CaptureAgentHook = StudioViewHook & CaptureAgent;

// Each hook is checked with `satisfies` where it is defined.
const Hooks: Record<string, object> = {};

// A textarea whose form submits with Ctrl+Enter or Cmd+Enter. Enter adds a line.
// With `data-submit-chord="alt"`, Alt+Enter submits instead (and only it), the
// chord of the plans reader's Alt+N and Alt+P.
Hooks.SubmitOnModEnter = {
  mounted() {
    const alt = this.el.dataset.submitChord === "alt";
    this.el.addEventListener("keydown", (e) => {
      if (e.key !== "Enter" || e.shiftKey || e.isComposing) return;
      const chord = alt ? e.altKey && !e.ctrlKey && !e.metaKey : (e.ctrlKey || e.metaKey) && !e.altKey;
      if (chord) {
        e.preventDefault();
        this.el.form?.requestSubmit();
      }
    });
  }
} satisfies Hook<object, HTMLTextAreaElement>;

// The annotate key select in the toolbar. The choice lives in localStorage.
Hooks.AnnotateKey = {
  mounted() {
    this.el.value = annotateKey;
    this.el.addEventListener("change", () => {
      annotateKey = normalizeKey(this.el.value);
      try {
        localStorage.setItem(ANNOTATE_KEY, annotateKey);
      } catch {
        // Private mode: the choice lasts for this page only.
      }
      broadcastToFrames({ type: "pyro:annotate-config", key: annotateKey });
    });
  }
} satisfies Hook<object, HTMLSelectElement>;

// One hook per preview iframe. It sizes the frame to its content, forwards
// console errors from the preview page to the LiveView, and serves the
// preview's annotate UI: config, open annotations, images and posting.
Hooks.PreviewFrame = {
  mounted() {
    this.height = null;
    this.space = 0;
    previewFrames.add(this);
    this.onMessage = (event) => {
      if (event.source !== this.el.contentWindow || event.origin !== location.origin || !event.data) return;
      const data = event.data as Message;
      if (data.type === "pyro:ready") {
        this.height = Math.max(48, (data.height as number) + 4);
        this.applyHeight();
        this.postToFrame({ type: "pyro:annotate-config", key: annotateKey });
        this.postToFrame({ type: "pyro:annotations", ...latestAnnotations });
      } else if (data.type === "pyro:size") {
        // The preview reports its height again when its content changes,
        // for example when a popover opens.
        this.height = Math.max(48, Math.min(4000, Number(data.height) || 0));
        this.applyHeight();
      } else if (data.type === "pyro:console-error") {
        this.pushEvent("console_error", {
          component: data.component,
          story: data.story,
          cell: data.cell,
          message: String(data.message).slice(0, 2000)
        });
      } else if (data.type === "pyro:annotate-capture") {
        const live = !!(captureAgent && captureAgent.track && captureAgent.track.readyState === "live");
        this.postToFrame({ type: "pyro:annotate-capture-state", id: data.id, capture: live ? "on" : "off" });
      } else if (data.type === "pyro:annotate-grab") {
        this.grabForFrame(data);
      } else if (data.type === "pyro:annotate-send") {
        this.sendAnnotation(data);
      } else if (data.type === "pyro:annotate-cancel") {
        pendingImages.delete(data.id!);
      } else if (data.type === "pyro:annotate-space") {
        this.space = Math.max(0, Math.min(2000, Number(data.height) || 0));
        this.applyHeight();
      }
    };
    window.addEventListener("message", this.onMessage);
  },
  updated() {
    this.applyHeight();
  },
  destroyed() {
    previewFrames.delete(this);
    window.removeEventListener("message", this.onMessage);
  },

  // The content height, or more while the annotate popover needs room.
  applyHeight() {
    const height = Math.max(this.height || 0, this.space);
    if (height) this.el.style.height = height + "px";
  },

  postToFrame(message) {
    if (this.el.contentWindow) this.el.contentWindow.postMessage(message, location.origin);
  },

  // Takes the image of the selection before the popover opens.
  async grabForFrame(data) {
    let reply: Record<string, unknown> = { capture: "off", image: false };
    if (captureAgent && captureAgent.track && captureAgent.track.readyState === "live") {
      try {
        const blob = await captureAgent.annotationImage(this.el, data.rect as Rect);
        pendingImages.set(data.id!, blob);
        setTimeout(() => pendingImages.delete(data.id!), 30 * 60 * 1000);
        reply = { capture: "on", image: true };
      } catch (error) {
        reply = { capture: "on", image: false, error: errorMessage(error) };
      }
    }
    this.postToFrame({ type: "pyro:annotate-grabbed", id: data.id, ...reply });
  },

  // Posts the annotation and its image to POST /annotations with the page's CSRF token.
  async sendAnnotation(data) {
    const reply = (fields: Record<string, unknown>) => this.postToFrame({ type: "pyro:annotate-sent", id: data.id, ...fields });
    try {
      const annotation = { ...(data.annotation as object), component: data.component, story: data.story, cell: data.cell };
      const form = new FormData();
      form.append("annotation", JSON.stringify(annotation));
      const blob = pendingImages.get(data.id!);
      if (blob) form.append("image", blob, "annotation.png");

      const response = await fetch("/annotations", {
        method: "POST",
        body: form,
        headers: { "x-csrf-token": csrfToken() },
        credentials: "same-origin"
      });
      const body: Record<string, unknown> = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error((body.error as string) || `the server answered ${response.status}`);
      pendingImages.delete(data.id!);
      reply({ ok: true, number: body.number, delivery: body.delivery, annotation_id: body.id });
    } catch (error) {
      reply({ ok: false, error: errorMessage(error) });
    }
  }
} satisfies Hook<PreviewFrame, HTMLIFrameElement> & Omit<PreviewFrame, "height" | "space" | "onMessage">;

// Copies a diagnostic location such as /path/lib/button.ex:12:5 to the clipboard.
/** The state and methods of the PlanBlocks hook. */
interface PlanBlocks {
  path: string | undefined;
  onKey: (event: KeyboardEvent) => void;
  stepQuestion(dir: 1 | -1): void;
}

// The plans reader: a click on a block opens its editor. Clicks on links,
// controls and the block tools keep their own meaning, a click that ends a
// text selection does nothing, and an open editor stays the only one.
// Alt+N and Alt+P move to the next and previous question and focus its
// answer (not inside the block editor); Alt+Enter saves the answer. A newly selected plan starts at the
// top of the page.
Hooks.PlanBlocks = {
  mounted() {
    this.path = this.el.dataset.path;
    this.el.addEventListener("click", (event) => {
      const target = event.target as Element | null;
      if (!target || this.el.dataset.editing) return;
      if (target.closest("a, button, input, textarea, select, label, summary, form, .plan-block-tools")) return;
      if ((window.getSelection()?.toString() ?? "") !== "") return;

      const block = target.closest<HTMLElement>(".plan-block[data-index]");
      if (block) this.pushEvent("edit_block", { index: block.dataset.index });
    });

    this.onKey = (event) => {
      // Alt+N and Alt+P only. By the physical key, so Option+N on a Mac (a
      // dead key) works too.
      if (!event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
      const key = event.code === "KeyN" ? "n" : event.code === "KeyP" ? "p" : null;
      if (!key) return;
      // The block editor keeps its keys.
      if ((event.target as Element | null)?.closest?.(".block-editor")) return;
      // Caught first (capture on window) and kept from every other handler.
      event.preventDefault();
      event.stopImmediatePropagation();
      this.stepQuestion(key === "n" ? 1 : -1);
    };
    window.addEventListener("keydown", this.onKey, true);
  },
  updated() {
    if (this.el.dataset.path === this.path) return;
    this.path = this.el.dataset.path;
    if (!location.hash) window.scrollTo({ top: 0 });
  },
  destroyed() {
    window.removeEventListener("keydown", this.onKey, true);
  },

  stepQuestion(dir) {
    const questions = [...this.el.querySelectorAll<HTMLElement>(".plan-question")];
    if (questions.length === 0) return;
    const focused = document.activeElement?.closest(".plan-question");
    const current = focused ? questions.indexOf(focused as HTMLElement) : -1;
    const line = parseFloat(getComputedStyle(questions[0]).scrollMarginTop) || 0;
    const tops = questions.map((q) => q.getBoundingClientRect().top);
    const index = questionStep(tops, current === -1 ? null : current, dir, line);
    if (index === null) return;

    const question = questions[index];
    question.scrollIntoView({ block: "start" });
    question.querySelector<HTMLTextAreaElement>("textarea")?.focus({ preventScroll: true });
  }
} satisfies Hook<PlanBlocks> & Omit<PlanBlocks, "path" | "onKey">;

// The table editor of the plans reader (a form). Enter in a cell moves to
// the cell below and Shift+Enter to the one above, instead of submitting;
// Ctrl+Enter (or Cmd+Enter) saves and Escape cancels. After a row or column
// is added or removed, the server names the cell to focus.
Hooks.PlanTable = {
  mounted() {
    this.el.addEventListener("keydown", (event) => {
      if (event.isComposing) return;
      if (event.key === "Escape") {
        event.preventDefault();
        this.pushEvent("cancel_edit", {});
        return;
      }
      if (event.key !== "Enter") return;
      if ((event.ctrlKey || event.metaKey) && !event.altKey) {
        event.preventDefault();
        this.el.requestSubmit();
        return;
      }
      const cell = event.target as HTMLElement;
      if (!(cell instanceof HTMLInputElement)) return;
      // Enter on an alignment radio does not submit the form either.
      event.preventDefault();
      if (event.altKey || event.ctrlKey || event.metaKey || cell.dataset.row === undefined) return;
      const row = Number(cell.dataset.row) + (event.shiftKey ? -1 : 1);
      this.el.querySelector<HTMLInputElement>(`input[data-row="${row}"][data-col="${cell.dataset.col}"]`)?.focus();
    });
    this.handleEvent("plan-table-focus", ({ id }: { id: string }) => {
      const cell = document.getElementById(id);
      if (cell && this.el.contains(cell)) (cell as HTMLInputElement).focus();
    });
  }
} satisfies Hook<object, HTMLFormElement>;

/** The state and methods of the DesignSortable hook. */
interface DesignSortable {
  dragged: HTMLElement | null;
  focusIndex: number | null;
  items(): HTMLElement[];
  ownItem(target: EventTarget | null): HTMLElement | null;
  clearMarks(): void;
  end(): void;
  move(from: number, to: number): void;
}

// The design page's lists: an item moves by drag and drop on its handle
// (`[data-drag-handle]`), or by Alt+Up and Alt+Down on the handle. Lists
// nest, so each hook handles only its own items and stops the events. The
// hook sends `move` with the list's path, `from` and `to`.
Hooks.DesignSortable = {
  mounted() {
    this.dragged = null;
    this.focusIndex = null;

    // An item is draggable only while the pointer is down on its handle, so
    // text in its inputs can still be selected.
    this.el.addEventListener("pointerdown", (event) => {
      const handle = (event.target as Element).closest("[data-drag-handle]");
      const item = handle && this.ownItem(handle);
      if (item) item.draggable = true;
    });
    this.el.addEventListener("pointerup", () => {
      if (!this.dragged) for (const item of this.items()) item.draggable = false;
    });

    this.el.addEventListener("dragstart", (event) => {
      const item = this.ownItem(event.target);
      if (!item || !item.draggable || event.target !== item) return;
      event.stopPropagation();
      this.dragged = item;
      item.classList.add("dragging");
      event.dataTransfer!.effectAllowed = "move";
      event.dataTransfer!.setData("text/plain", item.dataset.index!);
    });

    this.el.addEventListener("dragover", (event) => {
      if (!this.dragged) return;
      const item = this.ownItem(event.target);
      if (!item) return;
      event.preventDefault();
      event.stopPropagation();
      event.dataTransfer!.dropEffect = "move";
      const rect = item.getBoundingClientRect();
      const after = event.clientY > rect.top + rect.height / 2;
      this.clearMarks();
      if (item !== this.dragged) item.classList.add(after ? "drop-after" : "drop-before");
    });

    this.el.addEventListener("drop", (event) => {
      if (!this.dragged) return;
      event.preventDefault();
      event.stopPropagation();
      const target = this.items().find((i) => i.classList.contains("drop-before") || i.classList.contains("drop-after"));
      const from = Number(this.dragged.dataset.index);

      if (target) {
        let to = Number(target.dataset.index) + (target.classList.contains("drop-after") ? 1 : 0);
        if (to > from) to -= 1;
        if (to !== from) this.move(from, to);
      }
      this.end();
    });

    this.el.addEventListener("dragend", () => this.end());

    this.el.addEventListener("keydown", (event) => {
      if (!event.altKey || (event.key !== "ArrowUp" && event.key !== "ArrowDown")) return;
      const handle = (event.target as Element).closest("[data-drag-handle]");
      const item = handle && this.ownItem(handle);
      if (!item) return;
      event.preventDefault();
      event.stopPropagation();
      const from = Number(item.dataset.index);
      const to = from + (event.key === "ArrowUp" ? -1 : 1);
      if (to < 0 || to >= this.items().length) return;
      this.focusIndex = to;
      this.move(from, to);
    });
  },
  updated() {
    if (this.focusIndex === null) return;
    const item = this.items()[this.focusIndex];
    this.focusIndex = null;
    item?.querySelector<HTMLElement>(":scope > header [data-drag-handle]")?.focus();
  },

  items() {
    return [...this.el.querySelectorAll<HTMLElement>(":scope > [data-sort-item]")];
  },
  // The item of this list that holds `target`: items of nested lists belong
  // to their own hook.
  ownItem(target) {
    let item = target instanceof Element ? target.closest<HTMLElement>("[data-sort-item]") : null;
    while (item && item.parentElement !== this.el) {
      item = item.parentElement?.closest<HTMLElement>("[data-sort-item]") ?? null;
    }
    return item;
  },
  clearMarks() {
    for (const item of this.items()) item.classList.remove("drop-before", "drop-after");
  },
  end() {
    this.clearMarks();
    if (this.dragged) this.dragged.classList.remove("dragging");
    this.dragged = null;
    for (const item of this.items()) item.draggable = false;
  },
  move(from, to) {
    this.pushEvent("move", { path: this.el.dataset.path, from, to });
  }
} satisfies Hook<DesignSortable> & Omit<DesignSortable, "dragged" | "focusIndex">;

Hooks.CopyLocation = {
  mounted() {
    this.el.addEventListener("click", () => {
      const text = this.el.getAttribute("data-location")!;
      if (navigator.clipboard) {
        navigator.clipboard.writeText(text).then(() => {
          this.el.classList.add("copied");
          setTimeout(() => this.el.classList.remove("copied"), 900);
        });
      }
    });
  }
} satisfies Hook;

// The capture agent. It owns the shared tab track and the capture stage, runs
// capture requests from the LiveView one at a time and uploads each result.
Hooks.CaptureAgent = {
  mounted() {
    this.stage = document.getElementById("capture-stage")!;
    this.panel = this.stage.querySelector("[data-stage]")!;
    this.viewport = this.stage.querySelector("[data-stage-viewport]")!;
    this.tick = this.stage.querySelector("[data-stage-tick]")!;
    this.label = this.stage.querySelector("[data-stage-label]")!;
    this.track = null;
    this.video = null;
    this.method = null;
    this.busy = 0;
    this.queue = Promise.resolve();
    captureAgent = this;

    this.el.addEventListener("click", (event) => {
      const target = event.target as Element;
      if (target.closest("[data-capture-enable]")) this.enable();
      if (target.closest("[data-capture-stop]")) this.stop("off");
    });

    this.handleEvent<CaptureRequest>("pyro:capture", (request) => {
      this.queue = this.queue.then(() => this.run(request));
    });

    this.features = {
      getDisplayMedia: !!(navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia),
      restrictionTarget: "RestrictionTarget" in window,
      cropTarget: "CropTarget" in window,
      imageCapture: "ImageCapture" in window,
      videoFrameCallback: "requestVideoFrameCallback" in HTMLVideoElement.prototype
    };
    this.report("off");
  },

  // After a reconnect the server has a new LiveView process, registered as "off".
  reconnected() {
    this.report(this.track && this.track.readyState === "live" ? "on" : this.status === "ended" ? "ended" : "off");
  },

  destroyed() {
    this.stop(null);
    if (captureAgent === this) captureAgent = null;
  },

  report(status, extra = {}) {
    this.status = status;
    this.showStage();
    this.pushEvent("capture_status", {
      status,
      method: this.method,
      dpr: window.devicePixelRatio,
      features: this.features,
      ...extra
    });
  },

  showStage() {
    const state = this.busy > 0 ? "busy" : this.status === "on" ? "on" : "off";
    this.panel.setAttribute("data-state", state);
  },

  async enable() {
    if (!this.features.getDisplayMedia) {
      this.report("off", { error: "This browser has no navigator.mediaDevices.getDisplayMedia." });
      return;
    }

    this.stop(null);

    let stream: MediaStream;
    try {
      stream = await navigator.mediaDevices.getDisplayMedia({
        video: { displaySurface: "browser" },
        audio: false,
        preferCurrentTab: true,
        selfBrowserSurface: "include",
        surfaceSwitching: "exclude"
      });
    } catch (error) {
      this.report("off", { error: `Capture was not allowed: ${(error as Error | null)?.message || error}` });
      return;
    }

    const track = stream.getVideoTracks()[0]!;
    this.track = track;
    track.addEventListener("ended", () => {
      if (this.track === track) {
        this.track = null;
        this.method = null;
        this.report("ended");
      }
    });

    // Show the stage before cropping, so the crop target is rendered.
    this.status = "on";
    this.showStage();
    await frame();

    this.method = await this.applyCrop(track);

    const video = document.createElement("video");
    video.muted = true;
    video.playsInline = true;
    video.srcObject = new MediaStream([track]);
    try {
      await video.play();
    } catch {
      // Frames still arrive through ImageCapture where it exists.
    }
    this.video = video;

    const settings: MediaTrackSettings = track.getSettings ? track.getSettings() : {};
    this.report("on", { surface: settings.displaySurface || null });
  },

  // Element Capture, then Region Capture, then a canvas crop of the full tab.
  async applyCrop(track) {
    const method = pickCropMethod({
      restrictionTarget: this.features.restrictionTarget,
      restrictTo: typeof track.restrictTo === "function",
      cropTarget: this.features.cropTarget,
      cropTo: typeof track.cropTo === "function"
    });

    if (method === "element") {
      try {
        const target = await window.RestrictionTarget.fromElement(this.viewport);
        await track.restrictTo!(target);
        return "element";
      } catch (error) {
        console.warn("Pyro Studio: Element Capture failed, trying Region Capture.", error);
      }
    }

    if (method !== "canvas" && this.features.cropTarget && typeof track.cropTo === "function") {
      try {
        const target = await window.CropTarget.fromElement(this.viewport);
        await track.cropTo(target);
        return "region";
      } catch (error) {
        console.warn("Pyro Studio: Region Capture failed, cropping the full tab.", error);
      }
    }

    return "canvas";
  },

  stop(status) {
    if (this.track) {
      const track = this.track;
      this.track = null;
      track.stop();
    }
    if (this.video) {
      this.video.srcObject = null;
      this.video = null;
    }
    this.method = null;
    if (status) this.report(status);
  },

  async run(request) {
    this.busy++;
    this.showStage();
    this.label.textContent = `${request.kind}: ${request.component} / ${request.story} / ${request.cell}`;

    try {
      const iframe = await this.loadCell(request);

      if (request.kind === "snapshot") {
        const reply = await this.ask(iframe, { type: "pyro:snapshot", parts: request.parts, properties: request.properties }, "pyro:snapshot-result");
        if (reply.error) throw new Error(reply.error as string);
        await this.sendResult(request, JSON.stringify({ snapshot: reply.snapshot }), "application/json");
      } else if (request.kind === "a11y") {
        // The preview loads axe-core into its own frame and audits the cell. No screen capture.
        const reply = await this.ask(
          iframe,
          { type: "pyro:a11y", script: request.script, theme: request.theme, state: request.state, part: request.part },
          "pyro:a11y-result",
          45000
        );
        if (reply.error) throw new Error(reply.error as string);
        await this.sendResult(request, JSON.stringify({ a11y: reply.audit }), "application/json");
      } else {
        const { blob, meta } = await this.screenshot(request, iframe);
        await this.sendResult(request, blob, "image/png", meta);
      }
    } catch (error) {
      try {
        await this.sendResult(request, JSON.stringify({ error: errorMessage(error) }), "application/json");
      } catch (uploadError) {
        console.error("Pyro Studio: capture upload failed.", uploadError);
      }
    } finally {
      this.busy--;
      this.label.textContent = "idle";
      this.showStage();
      this.pushEvent("capture_done", { id: request.id });
    }
  },

  // Loads the cell into a fresh iframe in the stage and waits for `pyro:ready`.
  async loadCell(request) {
    this.viewport.querySelector("iframe")?.remove();

    const iframe = document.createElement("iframe");
    iframe.title = "Capture stage";
    iframe.style.width = `${request.width || 800}px`;
    iframe.style.height = "120px";
    iframe.src = request.src;

    const wait = new Promise<{ docHeight?: number; height: number }>((resolve, reject) => {
      const onMessage = (event: MessageEvent) => {
        if (event.source === iframe.contentWindow && event.origin === location.origin && event.data?.type === "pyro:ready") {
          window.removeEventListener("message", onMessage);
          if (event.data.error) reject(new Error(event.data.error));
          else resolve(event.data);
        }
      };
      window.addEventListener("message", onMessage);
      setTimeout(() => {
        window.removeEventListener("message", onMessage);
        reject(new Error("the preview did not become ready within 15s"));
      }, 15000);
    });

    this.viewport.append(iframe);
    const info = await wait;
    iframe.style.height = `${Math.max(48, info.docHeight || info.height + 32)}px`;
    await frame();
    await frame();
    return iframe;
  },

  ask(iframe, message, replyType, ms = 10000) {
    const id = `${Date.now()}-${Math.random().toString(36).slice(2)}`;
    const reply = messageFrom(iframe.contentWindow, (d) => d.type === replyType && d.id === id, ms, `no ${replyType} from the preview`);
    iframe.contentWindow!.postMessage({ ...message, id }, location.origin);
    return reply;
  },

  async screenshot(request, iframe) {
    if (!this.track || this.track.readyState !== "live") {
      throw new Error("Screen capture is off. Click Enable capture in the Studio header.");
    }

    const prepared = await this.ask(
      iframe,
      { type: "pyro:prepare", theme: request.theme, state: request.state, part: request.part, crop: request.crop, padding: request.padding },
      "pyro:prepared"
    );
    if (prepared.error) throw new Error(prepared.error as string);

    const image = await this.freshFrame();
    const frameSize = frameSizeOf(image);
    if (!frameSize.width || !frameSize.height) throw new Error("the capture track gave an empty frame");

    const box = iframe.getBoundingClientRect();
    const target = toPageRect(prepared.rect as Rect, { x: box.x, y: box.y, clientLeft: iframe.clientLeft, clientTop: iframe.clientTop });

    let origin: Rect;
    if (this.method === "canvas") {
      origin = { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight };
      if (!looksLikeViewport(frameSize, origin)) {
        throw new Error("The shared surface is not this tab. Click Enable capture again and share this Studio tab.");
      }
    } else {
      const r = this.viewport.getBoundingClientRect();
      origin = { x: r.x, y: r.y, width: r.width, height: r.height };
    }

    const source = sourceRect(target, origin, frameSize);
    if (source.sw < 1 || source.sh < 1) throw new Error("the component is outside the visible capture stage");

    const scale = request.scale === "native" ? "native" : "1x";
    const blob = await encodeCrop(image, source, outputSize(source, scale));

    return {
      blob,
      meta: {
        crop: this.method,
        dpr: window.devicePixelRatio,
        frame_scale: Math.round(source.scaleX * 1000) / 1000,
        scale,
        frame: frameSize,
        source: { x: source.sx, y: source.sy, width: source.sw, height: source.sh },
        clipped: source.clipped,
        element: prepared.element,
        forced: prepared.forced,
        console_errors: prepared.consoleErrors || []
      }
    };
  },

  // The image of an annotation: the selection in a story iframe plus 8 px, at 1x.
  // The iframe is on the page, not in the capture stage, so Element or Region
  // Capture (which show only the stage) is lifted for this grab, the full-tab
  // frame is cropped on a canvas, and the stage crop is restored afterwards.
  // Grabs share the queue with agent captures, so they never overlap.
  annotationImage(iframe, rect) {
    const job = this.queue.then(() => this.grabAnnotation(iframe, rect));
    this.queue = job.catch(() => null);
    return job;
  },

  async grabAnnotation(iframe, rect) {
    if (!this.track || this.track.readyState !== "live") throw new Error("capture is off");
    const track = this.track;
    const lifted = this.method === "element" || this.method === "region";
    // The stage floats over the page; keep it out of the picture.
    this.panel.style.visibility = "hidden";
    try {
      if (this.method === "element") await track.restrictTo!(null);
      if (this.method === "region") await track.cropTo!(null);
      if (lifted) await sleep(120);

      const image = await this.freshFrame();
      const frameSize = frameSizeOf(image);
      if (!frameSize.width || !frameSize.height) throw new Error("the capture track gave an empty frame");

      const viewport = { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight };
      if (!looksLikeViewport(frameSize, viewport)) {
        throw new Error("the shared surface is not this tab");
      }

      const box = iframe.getBoundingClientRect();
      const target = annotationCrop(rect, {
        x: box.x,
        y: box.y,
        clientLeft: iframe.clientLeft,
        clientTop: iframe.clientTop,
        clientWidth: iframe.clientWidth,
        clientHeight: iframe.clientHeight
      });
      const source = sourceRect(target, viewport, frameSize);
      if (source.sw < 1 || source.sh < 1) throw new Error("the selection is outside the visible page");
      return await encodeCrop(image, source, outputSize(source, "1x"));
    } finally {
      this.panel.style.visibility = "";
      if (lifted && this.track === track && track.readyState === "live") {
        await frame();
        const method = await this.applyCrop(track);
        if (method !== this.method) {
          this.method = method;
          this.report("on");
        }
      }
    }
  },

  // A frame taken after the stage changed. A 2 px tick in the stage corner flips first,
  // so the capture pipeline has a change to deliver even for a static component.
  async freshFrame() {
    this.tick.toggleAttribute("data-on");
    await frame();
    await frame();

    if (this.features.imageCapture) {
      try {
        const capture = new window.ImageCapture(this.track!);
        await withTimeout(capture.grabFrame(), 1500, "grabFrame timed out").then((b) => b.close?.());
        return await withTimeout(capture.grabFrame(), 1500, "grabFrame timed out");
      } catch (error) {
        console.warn("Pyro Studio: ImageCapture.grabFrame failed, using the video element.", error);
      }
    }

    const video = this.video;
    if (!video) throw new Error("no capture video");
    if (this.features.videoFrameCallback) {
      for (let i = 0; i < 2; i++) {
        await withTimeout(new Promise<void>((resolve) => video.requestVideoFrameCallback(() => resolve())), 1500, "no video frame").catch(() => null);
      }
    } else {
      await sleep(250);
    }
    return video;
  },

  async sendResult(request, body, type, meta = null) {
    const headers: Record<string, string> = { "content-type": type, "x-pyro-capture-token": request.token };
    if (meta) headers["x-pyro-capture-meta"] = encodeURIComponent(JSON.stringify(meta));
    const response = await fetch(request.upload, { method: "POST", headers, body, credentials: "same-origin" });
    if (!response.ok) throw new Error(`upload failed: ${response.status} ${await response.text()}`);
  }
} satisfies Hook<CaptureAgent> & Omit<CaptureAgent, keyof CaptureAgentState>;

/** The fields of CaptureAgent that `mounted` sets. */
type CaptureAgentState = Pick<
  CaptureAgent,
  "stage" | "panel" | "viewport" | "tick" | "label" | "track" | "video" | "method" | "busy" | "queue" | "features" | "status"
>;

// The size of a captured frame: an ImageBitmap has width and height, a video
// has videoWidth and videoHeight.
function frameSizeOf(image: CaptureImage): Size {
  const i = image as Partial<ImageBitmap & HTMLVideoElement>;
  return { width: i.width || i.videoWidth!, height: i.height || i.videoHeight! };
}

const token = document.querySelector("meta[name='csrf-token']")!.getAttribute("content");
const liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
  params: { _csrf_token: token, ui_theme: storedMode() },
  hooks: Hooks
});
liveSocket.connect();
window.liveSocket = liveSocket;
