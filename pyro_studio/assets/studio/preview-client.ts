/*! Built from assets/studio/preview-client.ts by `mix assets.build`. Do not edit. */

// Pyro Studio preview client, the module script of every preview page.
//
// 1. Adds the library's stylesheets (`components.css`, `icons.css`) with the
//    forced-state style transform, so `data-pyro-force="hover"` shows the
//    hover style.
// 2. Waits until the cell is rendered: the LiveView preview comes rendered
//    from the server, the Solid preview renders in the page; both resolve
//    `window.__pyroRenderedPromise` (with an error, or null). Then it waits
//    until fonts are ready and two frames have passed, posts `pyro:ready` to
//    the parent and sets `data-pyro-ready` on <html> (empty, or the error),
//    for the browser specs.
// 3. Answers the Studio capture stage:
//      { type: "pyro:prepare", id, theme, state, part, crop, padding }
//        -> { type: "pyro:prepared", id, rect, viewport, dpr, consoleErrors } or { error }
//      { type: "pyro:snapshot", id, parts, properties }
//        -> { type: "pyro:snapshot-result", id, snapshot } or { error }
//      { type: "pyro:a11y", id, script, theme, state, part }
//        -> { type: "pyro:a11y-result", id, audit } or { error }
//    For an audit it loads axe-core from `script` into this frame first.
// 4. Runs the annotate UI (annotate.js): hold the annotate key, click or drag,
//    comment. Its messages start with "pyro:annotat".

import { FORCE_ATTRIBUTE, forceStates, forceTokens } from "./force-states.js";
import { padRect } from "./capture-math.js";
import type { Rect } from "./capture-math.js";
import { isCentered, neededHeight } from "./preview-size.js";
import type { Layer } from "./preview-size.js";
import { installAnnotator } from "./annotate.js";
import { AXE_OPTIONS, compactResults } from "./a11y-core.js";
import type { Message } from "./annotate.js";

/** A `pyro:prepare` request of the capture stage. */
interface PrepareRequest extends Message {
  theme?: string;
  state?: string;
  part?: string;
  crop?: string;
  padding?: unknown;
}

/** A `pyro:snapshot` request of the capture stage. */
interface SnapshotRequest extends Message {
  parts?: unknown;
  properties?: unknown;
}

/** A `pyro:a11y` request of the capture stage: the cell options and the axe-core URL. */
interface A11yRequest extends PrepareRequest {
  script?: unknown;
}

const root = document.documentElement;
const prefix = (root.getAttribute("data-pyro-prefix") || "pyro") + "-";

const DEFAULT_PROPERTIES = [
  "display", "position", "box-sizing", "width", "height", "margin", "padding",
  "color", "background-color", "border", "border-radius", "box-shadow", "outline", "opacity",
  "font-family", "font-size", "font-weight", "line-height", "letter-spacing", "text-align",
  "gap", "cursor", "transform", "transition",
];

const post = (message: Message): void => {
  if (window.parent && window.parent !== window) {
    message.component = root.getAttribute("data-pyro-component");
    message.story = root.getAttribute("data-pyro-story");
    message.cell = root.getAttribute("data-pyro-cell");
    window.parent.postMessage(message, location.origin);
  }
};

const describe = (e: unknown): string => ((e && (e as Error).message) as string) || String(e);

const timeout = <T>(promise: Promise<T>, ms: number, message: string): Promise<T> =>
  Promise.race([promise, new Promise<never>((_, reject) => setTimeout(() => reject(new Error(message)), ms))]);

// One animation frame, or 200 ms where frames are throttled (a hidden tab).
const frame = (): Promise<void> =>
  new Promise((resolve) => {
    let done = false;
    const finish = () => {
      if (!done) {
        done = true;
        resolve();
      }
    };
    requestAnimationFrame(finish);
    setTimeout(finish, 200);
  });

// The library's stylesheets, with the forced-state transform. Both targets
// use them, so both look the same.
async function load(): Promise<void> {
  for (const href of ["/dist/css/components.css", "/dist/css/icons.css"]) {
    try {
      const response = await fetch(href, { cache: "no-store" });
      if (!response.ok) throw new Error(`${response.status}`);
      const style = document.createElement("style");
      style.dataset.pyroSheet = href;
      style.textContent = forceStates(await response.text());
      document.head.append(style);
    } catch (error) {
      console.error(`Pyro Studio: cannot load ${href}:`, error);
    }
  }
}

declare global {
  interface Window {
    __pyroRenderedPromise?: Promise<string | null>;
  }
}

const preview = (): HTMLElement | null => document.getElementById("pyro-preview");

const annotator = installAnnotator({ post, prefix, preview });

// The component roots in the preview: their classes start with the prefix.
function pyroTags(): string[] {
  const tags = new Set<string>();
  for (const el of preview()?.querySelectorAll("*") || []) {
    for (const c of el.classList) if (c.startsWith(prefix)) tags.add(c);
  }
  return [...tags];
}

async function whenReady(): Promise<void> {
  await load();
  const error = await timeout(
    window.__pyroRenderedPromise || Promise.resolve(null),
    15000,
    `the ${root.getAttribute("data-pyro-target") || "live_view"} preview did not render in 15s`
  );
  if (error) throw new Error(error);
  if (document.fonts) await document.fonts.ready;
  await frame();
  await frame();
}

const ready = whenReady().then(
  () => null,
  (error) => describe(error)
);

ready.then((error) => {
  root.setAttribute("data-pyro-ready", error || "");
  const rect = preview()?.getBoundingClientRect() || { width: 0, height: 0 };
  post({
    type: "pyro:ready",
    width: Math.ceil(rect.width),
    height: Math.ceil(rect.height),
    docHeight: Math.ceil(root.scrollHeight),
    tags: pyroTags(),
    error,
  });
  watchSize();
});

// Size reporting ----------------------------------------------------------------
// The frame follows its content after load too: open popovers and dialogs,
// slots that grow, stories that change. See preview-size.js for the rule.

function shadowRoots(root: ParentNode, out: ShadowRoot[] = []): ShadowRoot[] {
  for (const el of root.querySelectorAll("*")) {
    if (el.shadowRoot) {
      out.push(el.shadowRoot);
      shadowRoots(el.shadowRoot, out);
    }
  }
  return out;
}

function topLayerBoxes(): Layer[] {
  const scopes: ParentNode[] = [document, ...shadowRoots(document)];
  const boxes: Layer[] = [];

  for (const scope of scopes) {
    let open: NodeListOf<Element> | Element[] = [];
    try {
      open = scope.querySelectorAll(":popover-open, dialog[open]");
    } catch {
      open = scope.querySelectorAll("dialog[open]");
    }

    for (const el of open) {
      if (el.hasAttribute("data-pyro-studio-annotate")) continue;
      const rect = el.getBoundingClientRect();
      if (rect.width === 0 && rect.height === 0) continue;
      boxes.push({ bottom: rect.bottom + scrollY, height: rect.height, centered: isCentered(getComputedStyle(el)) });
    }
  }

  return boxes;
}

let lastHeight = 0;
let sizeQueued = false;

function reportSize(): void {
  if (sizeQueued) return;
  sizeQueued = true;

  requestAnimationFrame(() => {
    sizeQueued = false;
    const main = preview();
    if (!main) return;
    const height = neededHeight(main.getBoundingClientRect().bottom + scrollY, topLayerBoxes(), innerHeight);

    if (Math.abs(height - lastHeight) > 1) {
      lastHeight = height;
      post({ type: "pyro:size", height });
    }
  });
}

function watchSize(): void {
  const main = preview();
  if (!main) return;

  const resize = new ResizeObserver(reportSize);
  resize.observe(main);
  for (const host of main.querySelectorAll("*")) if (host.shadowRoot) resize.observe(host);

  new MutationObserver(reportSize).observe(main, { subtree: true, childList: true, attributes: true, characterData: true });
  // Popovers and dialogs inside shadow roots send no events that reach the
  // document, so a slow poll catches them.
  document.addEventListener("toggle", reportSize, true);
  setInterval(reportSize, 500);
  reportSize();
}

// The component's root: the element with its class, else the first element.
function findHost(): Element | null {
  const tag = root.getAttribute("data-pyro-tag");
  const main = preview();
  if (!main) return null;
  return (tag && main.querySelector(`.${CSS.escape(tag)}`)) || main.firstElementChild;
}

function findPart(host: Element, part: string): Element | null {
  const scope = host.shadowRoot || host;
  const attr = host.shadowRoot ? "part" : "data-part";
  return scope.querySelector(`[${attr}~="${CSS.escape(part)}"]`);
}

const FOCUSABLE = "button, input, select, textarea, a[href], [tabindex]";

// The default state target: the first focusable part (the native control), else the first part.
function firstPart(host: Element): Element | null {
  const scope = host.shadowRoot || host;
  const attr = host.shadowRoot ? "part" : "data-part";
  const parts = [...scope.querySelectorAll(`[${attr}]`)];
  return parts.find((el) => el.matches(FOCUSABLE)) || parts[0] || null;
}

function addTokens(el: Element | null, tokens: string[]): void {
  if (!el || tokens.length === 0) return;
  const now = new Set((el.getAttribute(FORCE_ATTRIBUTE) || "").split(/\s+/).filter(Boolean));
  for (const t of tokens) now.add(t);
  el.setAttribute(FORCE_ATTRIBUTE, [...now].join(" "));
}

function clearForced(): void {
  for (const el of document.querySelectorAll(`[${FORCE_ATTRIBUTE}]`)) el.removeAttribute(FORCE_ATTRIBUTE);
  for (const el of document.querySelectorAll("*")) {
    for (const forced of el.shadowRoot?.querySelectorAll(`[${FORCE_ATTRIBUTE}]`) || []) {
      forced.removeAttribute(FORCE_ATTRIBUTE);
    }
  }
}

const rectOf = (el: Element): Rect => {
  const r = el.getBoundingClientRect();
  return { x: r.x, y: r.y, width: r.width, height: r.height };
};

// Sets the theme and forces the state on the part, or on the host and its first part.
async function applyCell(msg: PrepareRequest) {
  const error = await ready;
  if (error) throw new Error(error);

  if (msg.theme) root.setAttribute("data-pyro-theme", msg.theme);
  annotator.suspend();
  clearForced();

  const host = findHost();
  if (!host) throw new Error("host element not found in #pyro-preview");

  const part = msg.part ? findPart(host, msg.part) : null;
  if (msg.part && !part) throw new Error(`part "${msg.part}" not found in <${host.localName}>`);

  // Without a part, the state goes to the host and its first focusable part (usually
  // "base" or "input"), as a pointer over the component would hover both.
  const tokens = forceTokens(msg.state);
  const target = part || firstPart(host) || host;
  addTokens(target, tokens.target);
  if (target !== host) addTokens(host, tokens.host);

  await frame();
  await frame();
  return { host, part, tokens, target };
}

async function prepare(msg: PrepareRequest) {
  const { host, part, tokens, target } = await applyCell(msg);

  const viewport = { x: 0, y: 0, width: innerWidth, height: innerHeight };
  const element = msg.crop === "part" && part ? part : host;
  const padding = Number.isFinite(msg.padding) ? (msg.padding as number) : 16;

  return {
    rect: padRect(rectOf(element), padding, viewport),
    element: element === host ? host.localName : `${host.localName}::part(${msg.part})`,
    forced: { target: tokens.target, host: target !== host ? tokens.host : [] },
    viewport,
    dpr: devicePixelRatio,
    consoleErrors: (window.__pyroErrors || []).slice(-20),
  };
}

interface PartSnapshot {
  tag: string;
  attributes: Record<string, string>;
  styles: Record<string, string>;
}

async function snapshot(msg: SnapshotRequest) {
  const error = await ready;
  if (error) throw new Error(error);

  annotator.suspend();
  const host = findHost();
  if (!host) throw new Error("host element not found in #pyro-preview");

  const wanted = Array.isArray(msg.parts) && msg.parts.length ? msg.parts.map(String) : null;
  const props = Array.isArray(msg.properties) && msg.properties.length ? msg.properties.map(String) : DEFAULT_PROPERTIES;
  const attrs = (el: Element): Record<string, string> => Object.fromEntries([...el.attributes].map((a) => [a.name, a.value]));
  const styles = (el: Element): Record<string, string> => {
    const cs = getComputedStyle(el);
    return Object.fromEntries(props.map((p) => [p, cs.getPropertyValue(p)]));
  };

  const shadow = host.shadowRoot;
  const attr = shadow ? "part" : "data-part";
  const parts: Record<string, PartSnapshot[]> = {};
  for (const el of (shadow || host).querySelectorAll(`[${attr}]`)) {
    for (const name of el.getAttribute(attr)!.split(/\s+/).filter(Boolean)) {
      if (wanted && !wanted.includes(name)) continue;
      (parts[name] ||= []).push({ tag: el.localName, attributes: attrs(el), styles: styles(el) });
    }
  }

  return {
    tag: host.localName,
    theme: root.getAttribute("data-pyro-theme"),
    attributes: attrs(host),
    host_styles: styles(host),
    shadow_mode: shadow ? shadow.mode : null,
    shadow_html: shadow ? shadow.innerHTML : null,
    light_html: host.innerHTML,
    adopted_stylesheets: shadow && shadow.adoptedStyleSheets ? shadow.adoptedStyleSheets.length : 0,
    parts,
    console_errors: window.__pyroErrors || [],
  };
}

// Accessibility audit -------------------------------------------------------------
// axe-core is loaded into this frame only when an audit asks for it. Studio
// serves it at /vendor/axe-core/axe.min.js.

let axeLoading: Promise<StudioAxe> | null = null;

async function scriptError(src: string): Promise<string> {
  try {
    const response = await fetch(src);
    const text = response.ok ? "" : (await response.text()).slice(0, 500);
    return `cannot load ${src}: ${response.status} ${text}`.trim();
  } catch (error) {
    return `cannot load ${src}: ${describe(error)}`;
  }
}

function loadAxe(src: string): Promise<StudioAxe> {
  if (window.axe) return Promise.resolve(window.axe);
  if (!src.startsWith("/vendor/axe-core/")) return Promise.reject(new Error(`refused to load ${src}`));

  if (!axeLoading) {
    const loading = new Promise<StudioAxe>((resolve, reject) => {
      const script = document.createElement("script");
      script.src = src;
      script.addEventListener("load", () =>
        window.axe ? resolve(window.axe) : reject(new Error(`${src} did not define window.axe`))
      );
      script.addEventListener("error", () => scriptError(src).then((message) => reject(new Error(message))));
      document.head.append(script);
    });
    axeLoading = loading;
    loading.catch(() => {
      if (axeLoading === loading) axeLoading = null;
    });
  }

  return timeout(axeLoading, 30000, `axe-core did not load from ${src} within 30s`);
}

async function audit(msg: A11yRequest) {
  await applyCell(msg);
  const axe = await loadAxe(String(msg.script || ""));
  const main = preview();
  if (!main) throw new Error("#pyro-preview not found");

  const results = await axe.run(main, AXE_OPTIONS);
  return compactResults(results, axe.version);
}

window.addEventListener("message", async (event: MessageEvent<Message | null | undefined>) => {
  if (event.source !== window.parent || event.origin !== location.origin) return;
  const msg = event.data || {};
  const reply = (data: Message) => window.parent.postMessage({ id: msg.id, ...data }, location.origin);

  if (typeof msg.type === "string" && msg.type.startsWith("pyro:annotat")) {
    annotator.receive(msg);
  } else if (msg.type === "pyro:prepare") {
    try {
      reply({ type: "pyro:prepared", ...(await prepare(msg)) });
    } catch (error) {
      reply({ type: "pyro:prepared", error: describe(error) });
    }
  } else if (msg.type === "pyro:snapshot") {
    try {
      reply({ type: "pyro:snapshot-result", snapshot: await snapshot(msg) });
    } catch (error) {
      reply({ type: "pyro:snapshot-result", error: describe(error) });
    }
  } else if (msg.type === "pyro:a11y") {
    try {
      reply({ type: "pyro:a11y-result", audit: await audit(msg) });
    } catch (error) {
      reply({ type: "pyro:a11y-result", error: describe(error) });
    }
  }
});
