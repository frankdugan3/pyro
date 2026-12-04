/*! Built from assets/studio/preview-client.ts by `mix assets.build`. Do not edit. */
import { FORCE_ATTRIBUTE, forceStates, forceTokens } from "./force-states.js";
import { padRect } from "./capture-math.js";
import { isCentered, neededHeight } from "./preview-size.js";
import { installAnnotator } from "./annotate.js";
import { AXE_OPTIONS, compactResults } from "./a11y-core.js";
const root = document.documentElement;
const prefix = (root.getAttribute("data-pyro-prefix") || "pyro") + "-";
const DEFAULT_PROPERTIES = [
  "display",
  "position",
  "box-sizing",
  "width",
  "height",
  "margin",
  "padding",
  "color",
  "background-color",
  "border",
  "border-radius",
  "box-shadow",
  "outline",
  "opacity",
  "font-family",
  "font-size",
  "font-weight",
  "line-height",
  "letter-spacing",
  "text-align",
  "gap",
  "cursor",
  "transform",
  "transition"
];
const post = (message) => {
  if (window.parent && window.parent !== window) {
    message.component = root.getAttribute("data-pyro-component");
    message.story = root.getAttribute("data-pyro-story");
    message.cell = root.getAttribute("data-pyro-cell");
    window.parent.postMessage(message, location.origin);
  }
};
const describe = (e) => e && e.message || String(e);
const timeout = (promise, ms, message) => Promise.race([promise, new Promise((_, reject) => setTimeout(() => reject(new Error(message)), ms))]);
const frame = () => new Promise((resolve) => {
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
async function load() {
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
const preview = () => document.getElementById("pyro-preview");
const annotator = installAnnotator({ post, prefix, preview });
function pyroTags() {
  const tags = /* @__PURE__ */ new Set();
  for (const el of preview()?.querySelectorAll("*") || []) {
    for (const c of el.classList) if (c.startsWith(prefix)) tags.add(c);
  }
  return [...tags];
}
async function whenReady() {
  await load();
  const error = await timeout(
    window.__pyroRenderedPromise || Promise.resolve(null),
    15e3,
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
    error
  });
  watchSize();
});
function shadowRoots(root2, out = []) {
  for (const el of root2.querySelectorAll("*")) {
    if (el.shadowRoot) {
      out.push(el.shadowRoot);
      shadowRoots(el.shadowRoot, out);
    }
  }
  return out;
}
function topLayerBoxes() {
  const scopes = [document, ...shadowRoots(document)];
  const boxes = [];
  for (const scope of scopes) {
    let open = [];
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
function reportSize() {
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
function watchSize() {
  const main = preview();
  if (!main) return;
  const resize = new ResizeObserver(reportSize);
  resize.observe(main);
  for (const host of main.querySelectorAll("*")) if (host.shadowRoot) resize.observe(host);
  new MutationObserver(reportSize).observe(main, { subtree: true, childList: true, attributes: true, characterData: true });
  document.addEventListener("toggle", reportSize, true);
  setInterval(reportSize, 500);
  reportSize();
}
function findHost() {
  const tag = root.getAttribute("data-pyro-tag");
  const main = preview();
  if (!main) return null;
  return tag && main.querySelector(`.${CSS.escape(tag)}`) || main.firstElementChild;
}
function findPart(host, part) {
  const scope = host.shadowRoot || host;
  const attr = host.shadowRoot ? "part" : "data-part";
  return scope.querySelector(`[${attr}~="${CSS.escape(part)}"]`);
}
const FOCUSABLE = "button, input, select, textarea, a[href], [tabindex]";
function firstPart(host) {
  const scope = host.shadowRoot || host;
  const attr = host.shadowRoot ? "part" : "data-part";
  const parts = [...scope.querySelectorAll(`[${attr}]`)];
  return parts.find((el) => el.matches(FOCUSABLE)) || parts[0] || null;
}
function addTokens(el, tokens) {
  if (!el || tokens.length === 0) return;
  const now = new Set((el.getAttribute(FORCE_ATTRIBUTE) || "").split(/\s+/).filter(Boolean));
  for (const t of tokens) now.add(t);
  el.setAttribute(FORCE_ATTRIBUTE, [...now].join(" "));
}
function clearForced() {
  for (const el of document.querySelectorAll(`[${FORCE_ATTRIBUTE}]`)) el.removeAttribute(FORCE_ATTRIBUTE);
  for (const el of document.querySelectorAll("*")) {
    for (const forced of el.shadowRoot?.querySelectorAll(`[${FORCE_ATTRIBUTE}]`) || []) {
      forced.removeAttribute(FORCE_ATTRIBUTE);
    }
  }
}
const rectOf = (el) => {
  const r = el.getBoundingClientRect();
  return { x: r.x, y: r.y, width: r.width, height: r.height };
};
async function applyCell(msg) {
  const error = await ready;
  if (error) throw new Error(error);
  if (msg.theme) root.setAttribute("data-pyro-theme", msg.theme);
  annotator.suspend();
  clearForced();
  const host = findHost();
  if (!host) throw new Error("host element not found in #pyro-preview");
  const part = msg.part ? findPart(host, msg.part) : null;
  if (msg.part && !part) throw new Error(`part "${msg.part}" not found in <${host.localName}>`);
  const tokens = forceTokens(msg.state);
  const target = part || firstPart(host) || host;
  addTokens(target, tokens.target);
  if (target !== host) addTokens(host, tokens.host);
  await frame();
  await frame();
  return { host, part, tokens, target };
}
async function prepare(msg) {
  const { host, part, tokens, target } = await applyCell(msg);
  const viewport = { x: 0, y: 0, width: innerWidth, height: innerHeight };
  const element = msg.crop === "part" && part ? part : host;
  const padding = Number.isFinite(msg.padding) ? msg.padding : 16;
  return {
    rect: padRect(rectOf(element), padding, viewport),
    element: element === host ? host.localName : `${host.localName}::part(${msg.part})`,
    forced: { target: tokens.target, host: target !== host ? tokens.host : [] },
    viewport,
    dpr: devicePixelRatio,
    consoleErrors: (window.__pyroErrors || []).slice(-20)
  };
}
async function snapshot(msg) {
  const error = await ready;
  if (error) throw new Error(error);
  annotator.suspend();
  const host = findHost();
  if (!host) throw new Error("host element not found in #pyro-preview");
  const wanted = Array.isArray(msg.parts) && msg.parts.length ? msg.parts.map(String) : null;
  const props = Array.isArray(msg.properties) && msg.properties.length ? msg.properties.map(String) : DEFAULT_PROPERTIES;
  const attrs = (el) => Object.fromEntries([...el.attributes].map((a) => [a.name, a.value]));
  const styles = (el) => {
    const cs = getComputedStyle(el);
    return Object.fromEntries(props.map((p) => [p, cs.getPropertyValue(p)]));
  };
  const shadow = host.shadowRoot;
  const attr = shadow ? "part" : "data-part";
  const parts = {};
  for (const el of (shadow || host).querySelectorAll(`[${attr}]`)) {
    for (const name of el.getAttribute(attr).split(/\s+/).filter(Boolean)) {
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
    console_errors: window.__pyroErrors || []
  };
}
let axeLoading = null;
async function scriptError(src) {
  try {
    const response = await fetch(src);
    const text = response.ok ? "" : (await response.text()).slice(0, 500);
    return `cannot load ${src}: ${response.status} ${text}`.trim();
  } catch (error) {
    return `cannot load ${src}: ${describe(error)}`;
  }
}
function loadAxe(src) {
  if (window.axe) return Promise.resolve(window.axe);
  if (!src.startsWith("/vendor/axe-core/")) return Promise.reject(new Error(`refused to load ${src}`));
  if (!axeLoading) {
    const loading = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = src;
      script.addEventListener(
        "load",
        () => window.axe ? resolve(window.axe) : reject(new Error(`${src} did not define window.axe`))
      );
      script.addEventListener("error", () => scriptError(src).then((message) => reject(new Error(message))));
      document.head.append(script);
    });
    axeLoading = loading;
    loading.catch(() => {
      if (axeLoading === loading) axeLoading = null;
    });
  }
  return timeout(axeLoading, 3e4, `axe-core did not load from ${src} within 30s`);
}
async function audit(msg) {
  await applyCell(msg);
  const axe = await loadAxe(String(msg.script || ""));
  const main = preview();
  if (!main) throw new Error("#pyro-preview not found");
  const results = await axe.run(main, AXE_OPTIONS);
  return compactResults(results, axe.version);
}
window.addEventListener("message", async (event) => {
  if (event.source !== window.parent || event.origin !== location.origin) return;
  const msg = event.data || {};
  const reply = (data) => window.parent.postMessage({ id: msg.id, ...data }, location.origin);
  if (typeof msg.type === "string" && msg.type.startsWith("pyro:annotat")) {
    annotator.receive(msg);
  } else if (msg.type === "pyro:prepare") {
    try {
      reply({ type: "pyro:prepared", ...await prepare(msg) });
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
